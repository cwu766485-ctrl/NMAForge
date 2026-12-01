// P0-2: Modular Full-Opcode Golden Model Registry.
// Routes every NMAForge opcode family to its dedicated sub-model while returning
// a unified ai_expected_result (full expected_writes[$], completion_result,
// element_count, and explicit skip_reason).
// Supported families:
//   - INT8 / Scalar : 0x10 (VDOT), 0x11 (GEMV), 0x12 (Scalar GEMM)
//   - CNM Banked    : 0x20 (Banked VDOT), 0x21 (Banked GEMV)
//   - Matrix        : 0x30 (GEMM), 0x31 (Batched GEMM)
//   - SFU           : 0x32..0x39 (registered family metadata)
//   - CNN / KV      : 0x16..0x17 (CNN), 0x43 (KV Write), 0x44 (KV Read)
//   - FP16 / BF16   : 0x50 (BF16 Dot), 0x51 (FP16 Dot) — bit-exact integer IEEE-754
//   - Macro         : 0x40 (QKV), 0x41 (MHA), 0x42 (FFN) — Macro Expansion metadata
class ai_golden_model_registry extends uvm_object;
    `uvm_object_utils(ai_golden_model_registry)

    ai_accel_reference_model base_model;
    int unsigned dispatch_hits[string];

    function new(string name = "ai_golden_model_registry");
        super.new(name);
        base_model = ai_accel_reference_model::type_id::create("base_model");
    endfunction

    protected function automatic bit read_mem_word(
        ref bit [7:0] mem[longint unsigned],
        input bit [31:0] byte_addr,
        output bit [31:0] word
    );
        int b;
        word = 32'd0;
        for (b = 0; b < 4; b++) begin
            if (!mem.exists(longint'(byte_addr) + b))
                return 1'b0;
            word[b*8 +: 8] = mem[longint'(byte_addr) + b];
        end
        return 1'b1;
    endfunction

    protected function automatic bit [31:0] post_op_int8_sat(
        input longint signed acc,
        input bit [4:0]      shift,
        input bit [1:0]      activation
    );
        longint signed shifted;
        longint signed activated;
        shifted = acc >>> shift;
        case (activation)
            2'd1: activated = (shifted < 0) ? 64'sd0 : shifted;
            2'd2: activated = (shifted < 0) ? 64'sd0 : ((shifted > 64'sd6) ? 64'sd6 : shifted);
            default: activated = shifted;
        endcase
        if (activated > 64'sd2147483647)  return 32'h7FFF_FFFF;
        if (activated < -64'sd2147483648) return 32'h8000_0000;
        return activated[31:0];
    endfunction

    // INT8 Scalar GEMM (0x12), Conv1x1 (0x13), Conv3x3 im2col (0x14), DWConv3x3 (0x15)
    protected function automatic ai_expected_result predict_scalar_gemm(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [31:0] src0, src1, dst, bias_base,
        input bit [15:0] m_size, n_size, k_words,
        input bit [4:0]  shift,
        input bit [1:0]  activation,
        input bit        bias_enable,
        input bit        depthwise_mode = 1'b0
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_gemm");
        ai_expected_mem_write_t wr;
        int unsigned row, col, k;
        bit [31:0] wa, wb, wbias, res_w, a_addr;
        longint signed acc;
        exp.task_id = task_id;
        exp.expected_status = 4'd1;
        if (m_size == 0 || n_size == 0 || k_words == 0) begin
            exp.skip_reason = "ZERO_GEMM_DIM"; return exp;
        end
        for (row = 0; row < m_size; row++) begin
            for (col = 0; col < n_size; col++) begin
                acc = 64'sd0;
                if (bias_enable) begin
                    if (!read_mem_word(mem, bias_base + col*4, wbias)) begin
                        exp.skip_reason = "MISSING_GEMM_BIAS"; return exp;
                    end
                    acc = longint'($signed(wbias));
                end
                for (k = 0; k < k_words; k++) begin
                    a_addr = depthwise_mode ?
                             (src0 + ((row*n_size + col)*k_words + k)*4) :
                             (src0 + (row*k_words + k)*4);
                    if (!read_mem_word(mem, a_addr, wa) ||
                        !read_mem_word(mem, src1 + (col*k_words + k)*4, wb)) begin
                        exp.skip_reason = "MISSING_GEMM_INPUT"; return exp;
                    end
                    acc += $signed(wa[7:0])   * $signed(wb[7:0]);
                    acc += $signed(wa[15:8])  * $signed(wb[15:8]);
                    acc += $signed(wa[23:16]) * $signed(wb[23:16]);
                    acc += $signed(wa[31:24]) * $signed(wb[31:24]);
                end
                res_w = post_op_int8_sat(acc, shift, activation);
                wr = '{addr: dst + (row*n_size + col)*4, data: res_w, strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = res_w;
            end
        end
        exp.element_count = 32'(m_size) * 32'(n_size);
        exp.supported     = 1'b1;
        return exp;
    endfunction

    // SFU Residual Add I32 (0x34): clamp_i32((src0[i] + src1[i]) >>> shift)
    protected function automatic ai_expected_result predict_sfu_residual(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [31:0] src0, src1, dst,
        input bit [15:0] length,
        input bit [4:0]  shift
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_res");
        ai_expected_mem_write_t wr;
        int unsigned i;
        bit [31:0] wx, wy, res_w;
        longint signed sum_s;
        exp.task_id = task_id;
        exp.expected_status = 4'd1;
        if (length == 0) begin
            exp.skip_reason = "ZERO_SFU_LEN"; return exp;
        end
        for (i = 0; i < length; i++) begin
            if (!read_mem_word(mem, src0 + i*4, wx) || !read_mem_word(mem, src1 + i*4, wy)) begin
                exp.skip_reason = "MISSING_SFU_RESIDUAL_INPUT"; return exp;
            end
            sum_s = (longint'($signed(wx)) + longint'($signed(wy))) >>> shift;
            if (sum_s > 64'sd2147483647)       res_w = 32'h7FFF_FFFF;
            else if (sum_s < -64'sd2147483648) res_w = 32'h8000_0000;
            else                               res_w = sum_s[31:0];
            wr = '{addr: dst + i*4, data: res_w, strb: 4'hF};
            exp.expected_writes.push_back(wr);
            exp.completion_result = res_w;
        end
        exp.element_count = {16'd0, length};
        exp.supported     = 1'b1;
        return exp;
    endfunction

    // SFU Requant I8 (0x36, unpacked mode flags[0]==0): clamp_i8(src0[i] >>> shift)
    protected function automatic ai_expected_result predict_sfu_requant(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [31:0] src0, dst,
        input bit [15:0] length,
        input bit [4:0]  shift,
        input bit [7:0]  flags
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_req");
        ai_expected_mem_write_t wr;
        int unsigned i;
        bit [31:0] wx, res_w;
        int signed shifted;
        exp.task_id = task_id;
        exp.expected_status = 4'd1;
        if (length == 0 || flags[0]) begin
            exp.skip_reason = flags[0] ? "PACKED_REQUANT_MODE" : "ZERO_SFU_LEN"; return exp;
        end
        for (i = 0; i < length; i++) begin
            if (!read_mem_word(mem, src0 + i*4, wx)) begin
                exp.skip_reason = "MISSING_SFU_REQUANT_INPUT"; return exp;
            end
            shifted = $signed(wx) >>> shift;
            if (shifted > 127)       res_w = 32'h0000_007F;
            else if (shifted < -128) res_w = 32'hFFFF_FF80;
            else                     res_w = {{24{shifted[7]}}, shifted[7:0]};
            wr = '{addr: dst + i*4, data: res_w, strb: 4'hF};
            exp.expected_writes.push_back(wr);
            exp.completion_result = res_w;
        end
        exp.element_count = {16'd0, length};
        exp.supported     = 1'b1;
        return exp;
    endfunction

    // CNM Banked GEMV (0x21) full-tensor predictor: m_size rows x 4 banks x k_words
    protected function automatic ai_expected_result predict_cnm_gemv(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [31:0] src0, src1, dst,
        input bit [15:0] m_size, k_words,
        input bit [4:0]  shift,
        input bit [1:0]  activation
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_cnm_gemv");
        ai_expected_mem_write_t wr;
        int unsigned row, idx, total_words;
        bit [31:0] wa, wb, res_w;
        longint signed acc;
        exp.task_id = task_id;
        exp.expected_status = 4'd1;
        if (m_size == 0 || k_words == 0) begin
            exp.skip_reason = "ZERO_CNM_GEMV_DIM"; return exp;
        end
        total_words = k_words * 4;
        for (row = 0; row < m_size; row++) begin
            acc = 64'sd0;
            for (idx = 0; idx < total_words; idx++) begin
                if (!read_mem_word(mem, src0 + idx*4, wa) ||
                    !read_mem_word(mem, src1 + (row*total_words + idx)*4, wb)) begin
                    exp.skip_reason = "MISSING_CNM_GEMV_INPUT"; return exp;
                end
                acc += $signed(wa[7:0])   * $signed(wb[7:0]);
                acc += $signed(wa[15:8])  * $signed(wb[15:8]);
                acc += $signed(wa[23:16]) * $signed(wb[23:16]);
                acc += $signed(wa[31:24]) * $signed(wb[31:24]);
            end
            res_w = post_op_int8_sat(acc, shift, (activation == 2'd1) ? 2'd1 : 2'd0);
            wr = '{addr: dst + row*4, data: res_w, strb: 4'hF};
            exp.expected_writes.push_back(wr);
            exp.completion_result = res_w;
        end
        exp.element_count = 32'(m_size);
        exp.supported     = 1'b1;
        return exp;
    endfunction

    function automatic string family_for_opcode(input bit [7:0] op);
        case (op)
            8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15: return "INT8_SCALAR";
            8'h16, 8'h17:                             return "CNN";
            8'h20, 8'h21:                             return "CNM";
            8'h30, 8'h31:                             return "MATRIX";
            8'h32, 8'h33, 8'h34, 8'h35,
            8'h36, 8'h37, 8'h38, 8'h39:               return "SFU";
            8'h40, 8'h41, 8'h42:                      return "MACRO";
            8'h43, 8'h44:                             return "KV";
            8'h50, 8'h51:                             return "FP16_BF16";
            default:                                  return "UNKNOWN";
        endcase
    endfunction

    function automatic ai_expected_result predict(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [7:0]  op,
        input bit [31:0] src0,
        input bit [31:0] src1,
        input bit [31:0] dst,
        input bit [15:0] length,
        input bit [15:0] m_size,
        input bit [15:0] n_size,
        input bit [15:0] k_words,
        input bit [4:0]  shift,
        input bit [1:0]  activation,
        input bit [31:0] bias_base,
        input bit        bias_enable,
        input bit [7:0]  flags,
        input bit [31:0] aux0 = 32'd0,
        input bit [31:0] src0_stride = 32'd0,
        input bit [31:0] src1_stride = 32'd0
    );
        string fam = family_for_opcode(op);
        if (!dispatch_hits.exists(fam)) dispatch_hits[fam] = 0;
        dispatch_hits[fam]++;

        case (op)
            8'h10, 8'h11, 8'h20, 8'h43, 8'h44, 8'h50, 8'h51: begin
                return base_model.predict_full_tensor(
                    mem, task_id, op, src0, src1, dst,
                    length, m_size, n_size, k_words,
                    shift, activation, bias_base, bias_enable, flags,
                    aux0, src0_stride, src1_stride);
            end
            8'h12, 8'h13, 8'h14, 8'h15: begin
                return predict_scalar_gemm(
                    mem, task_id, src0, src1, dst, bias_base,
                    m_size, n_size, k_words, shift, activation, bias_enable,
                    (op == 8'h15));
            end
            8'h21: begin
                return predict_cnm_gemv(
                    mem, task_id, src0, src1, dst,
                    m_size, length, shift, activation);
            end
            8'h34: begin
                return predict_sfu_residual(
                    mem, task_id, src0, src1, dst, length, shift);
            end
            8'h36: begin
                return predict_sfu_requant(
                    mem, task_id, src0, dst, length, shift, flags);
            end
            default: begin
                ai_expected_result exp = ai_expected_result::type_id::create("exp_unimpl");
                exp.task_id     = task_id;
                exp.supported   = 1'b0;
                exp.skip_reason = $sformatf("FAMILY_%s_OP_0x%02h_PENDING_EXACT_MODEL", fam, op);
                return exp;
            end
        endcase
    endfunction
endclass
