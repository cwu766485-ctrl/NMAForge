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

    // KV_WRITE (0x43) append modes, legal geometry only (the RTL rejects the
    // rest with ERR_CONFIG before any write; sequences force that code).
    //   flags=8'h01 (SPEC): Matrix-B token append. Feature i is byte i%4 of the
    //     Matrix-A word src0 + (i/4)*16; it replaces byte lane token%4 of the
    //     Matrix-B word dst + head*span + ((i/4)*(cap/4) + token/4)*16 + (i%4)*4.
    //   flags=8'h02 (RTL contract, research): QK-compatible append. Word g of
    //     the token row (src0 + g*16) goes whole to word index
    //     ((token/4)*(len/4) + g)*4 + token%4 after dst + head*span.
    // span = src1_stride, cap = span/length, aux0 = {head, token}.
    protected function automatic ai_expected_result predict_kv_append(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [31:0] src0, dst,
        input bit [15:0] length,
        input bit [7:0]  flags,
        input bit [31:0] aux0, src1_stride
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_kv_append");
        ai_expected_mem_write_t wr;
        bit [31:0] sw, dw, base, addr;
        int unsigned i, cap, tok;
        exp.task_id = task_id;
        exp.expected_status = 4'd1;
        tok = aux0[15:0];
        cap = (length != 0) ? src1_stride / length : 0;
        base = dst + aux0[31:16] * src1_stride;
        if (length < 4 || length > 16 || length[1:0] != 0 || cap < 4 || cap > 16 ||
            cap[1:0] != 0 || cap * length != src1_stride || tok >= cap) begin
            exp.skip_reason = "KV_APPEND_ILLEGAL_GEOMETRY"; return exp;
        end
        if (flags == 8'h01) begin
            for (i = 0; i < length; i++) begin
                addr = base + (((i / 4) * (cap / 4) + tok / 4) << 4) + (i % 4) * 4;
                if (!read_mem_word(mem, src0 + (i / 4) * 16, sw) ||
                    !read_mem_word(mem, addr, dw)) begin
                    exp.skip_reason = "MISSING_KV_APPEND_INPUT"; return exp;
                end
                dw[(tok % 4) * 8 +: 8] = sw[(i % 4) * 8 +: 8];
                wr = '{addr: addr, data: dw, strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = dw;
            end
        end else begin
            for (i = 0; i < length / 4; i++) begin
                addr = base + ((((tok / 4) * (length / 4) + i) << 2) + tok % 4) * 4;
                if (!read_mem_word(mem, src0 + i * 16, sw)) begin
                    exp.skip_reason = "MISSING_KV_APPEND_INPUT"; return exp;
                end
                wr = '{addr: addr, data: sw, strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = sw;
            end
        end
        exp.element_count = {16'd0, length};
        exp.supported     = 1'b1;
        return exp;
    endfunction

    // SFU INT8-output modes (SPEC 4 / Round 35): 0x36 REQUANT with flags[4]
    // linear INT8 packing, flags[5] PACK_I8_TILE_A (needs flags[4], M,N
    // nonzero multiples of 4, length = M*N) and flags[7] round-to-nearest;
    // 0x35 with flags[7] = programmable LUT activation (256 signed INT8 at
    // src1, code = sat8((x + 2^(shift-1)) >> shift), out = LUT[code+128]).
    // Config errors predicted per SPEC/RTL: illegal pack/tile combinations,
    // misaligned bases, and for flags[7] (stream path only) a destination
    // that partly overlaps src0 (any overlap when packed) or overlaps the LUT.
    protected function automatic ai_expected_result predict_sfu_byte_mode(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [7:0]  op,
        input bit [31:0] src0, src1, dst,
        input bit [15:0] length, m_size, n_size,
        input bit [4:0]  shift,
        input bit [7:0]  flags
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_sfu_byte");
        ai_expected_mem_write_t wr;
        bit lut = (op == 8'h35) && flags[7];
        bit rnd = flags[7];
        bit pack = flags[4], tile = flags[5];
        bit cfg;
        bit [7:0] lut_tab[256];
        bit [7:0] bytes[];
        bit [31:0] w;
        longint unsigned dst_bytes, d0, d1, s0, s1;
        longint signed v;
        int unsigned i, word, r, k;
        exp.task_id = task_id;
        exp.expected_status = 4'd1;
        if (length == 0) begin exp.skip_reason = "ZERO_SFU_LEN"; return exp; end
        dst_bytes = pack ? ((longint'(length) + 3) & ~64'd3) : 4 * longint'(length);
        d0 = dst; d1 = d0 + dst_bytes; s0 = src0; s1 = s0 + 4 * longint'(length);
        cfg = (src0[1:0] != 0) || (dst[1:0] != 0) ||
              (tile && ((op != 8'h36 && !lut) || !pack || m_size == 0 || n_size == 0 ||
                        m_size[1:0] != 0 || n_size[1:0] != 0 ||
                        32'(m_size) * 32'(n_size) != 32'(length))) ||
              (pack && !tile && op == 8'h35 && !flags[7]);
        if (!cfg && rnd) begin
            // flags[7] modes run only on the stream path
            if (!((d0 == s0 && !pack) || d1 <= s0 || s1 <= d0)) cfg = 1'b1;
            if (lut && (src1[1:0] != 0 ||
                        !(d1 <= longint'(src1) || longint'(src1) + 256 <= d0))) cfg = 1'b1;
        end
        if (cfg) begin
            exp.expected_error = 4'd1;
            exp.element_count = 0;
            exp.supported = 1'b1;
            return exp;
        end
        if (lut) for (i = 0; i < 256; i++) begin
            if (!mem.exists(longint'(src1) + i)) begin
                exp.skip_reason = "MISSING_SFU_LUT"; return exp;
            end
            lut_tab[i] = mem[longint'(src1) + i];
        end
        bytes = new[length];
        for (i = 0; i < length; i++) begin
            if (!read_mem_word(mem, src0 + i*4, w)) begin
                exp.skip_reason = "MISSING_SFU_REQUANT_INPUT"; return exp;
            end
            v = longint'($signed(w));
            if (rnd && shift != 0) v = v + (64'sd1 <<< (shift - 1));
            v = v >>> shift;
            bytes[i] = (v > 127) ? 8'h7f : (v < -128) ? 8'h80 : v[7:0];
            if (lut) bytes[i] = lut_tab[{~bytes[i][7], bytes[i][6:0]}];
        end
        if (!pack) begin
            for (i = 0; i < length; i++) begin
                wr = '{addr: dst + i*4, data: {{24{bytes[i][7]}}, bytes[i]}, strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = wr.data;
            end
        end else begin
            for (i = 0; i < length; i += 4) begin
                w = 32'd0;
                for (int j = 0; j < 4 && i + j < length; j++) w[j*8 +: 8] = bytes[i + j];
                if (tile) begin
                    r = i / n_size; k = i % n_size;
                    word = (((r / 4) * (n_size / 4) + k / 4) * 4) + (r % 4);
                end else word = i / 4;
                wr = '{addr: dst + word * 4, data: w, strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = w;
            end
        end
        exp.element_count = {16'd0, length};
        exp.supported = 1'b1;
        return exp;
    endfunction

    // CNN 3x3 Linebuffer (0x16 Conv3x3, 0x17 DWConv3x3) full-tensor predictor:
    // Inputs: signed INT8 pixels in bits[7:0] of src0 + (r*width + c)*4,
    //         signed INT8 3x3 weights in bits[7:0] of src1 + idx*4 (idx=0..8).
    // Output: valid (no-pad, stride-1) INT32 at dst + (orow*(width-2) + ocol)*4.
    protected function automatic ai_expected_result predict_cnn_conv3x3(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [31:0] src0, input bit [31:0] src1, input bit [31:0] dst,
        input bit [15:0] height, input bit [15:0] width
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_cnn_conv3x3");
        ai_expected_mem_write_t wr;
        bit signed [7:0] weights[0:8];
        bit [31:0] w_word, p_word;
        int unsigned i, orow, ocol, kr, kc, out_h, out_w;
        int signed acc, px;
        exp.task_id         = task_id;
        exp.expected_status = 4'd1;
        if (height < 16'd3 || width < 16'd3 || width > 16'd128) begin
            exp.skip_reason = "INVALID_CNN_DIMS"; return exp;
        end
        for (i = 0; i < 9; i++) begin
            if (!read_mem_word(mem, src1 + i * 4, w_word)) begin
                exp.skip_reason = "MISSING_CNN_WEIGHT"; return exp;
            end
            weights[i] = $signed(w_word[7:0]);
        end
        out_h = height - 16'd2;
        out_w = width  - 16'd2;
        for (orow = 0; orow < out_h; orow++) begin
            for (ocol = 0; ocol < out_w; ocol++) begin
                acc = 32'sd0;
                for (kr = 0; kr < 3; kr++) begin
                    for (kc = 0; kc < 3; kc++) begin
                        if (!read_mem_word(mem, src0 + ((orow + kr) * width + (ocol + kc)) * 4, p_word)) begin
                            exp.skip_reason = "MISSING_CNN_PIXEL"; return exp;
                        end
                        px   = $signed(p_word[7:0]);
                        acc += px * int'(weights[kr * 3 + kc]);
                    end
                end
                wr = '{addr: dst + (orow * out_w + ocol) * 4, data: acc[31:0], strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = acc[31:0];
            end
        end
        exp.element_count = 32'(out_h * out_w);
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

    // ------------------------------------------------------------------
    // Shared exact fixed-point helpers for Matrix & SFU (bit-exact w/ RTL)
    // ------------------------------------------------------------------
    static function automatic bit signed [7:0] matrix_tile_elem(
        input bit [31:0] w0, input bit [31:0] w1,
        input bit [31:0] w2, input bit [31:0] w3,
        input bit [1:0]  major, input bit [1:0] lane_idx, input bit transpose
    );
        bit [1:0] word_idx = transpose ? lane_idx : major;
        bit [1:0] byte_idx = transpose ? major : lane_idx;
        bit [31:0] sel;
        case (word_idx)
            2'd0: sel = w0;
            2'd1: sel = w1;
            2'd2: sel = w2;
            default: sel = w3;
        endcase
        return $signed(sel[byte_idx*8 +: 8]);
    endfunction

    static function automatic bit [31:0] matrix_post_process(
        input longint signed acc,
        input int signed     bias_val,
        input bit [4:0]      shift,
        input bit [1:0]      act
    );
        longint signed biased = acc + longint'(bias_val);
        longint signed shifted = biased >>> shift;
        longint signed activated;
        if (act == 2'd1)
            activated = (shifted < 0) ? 64'sd0 : shifted;
        else if (act == 2'd2)
            activated = (shifted < 0) ? 64'sd0 : ((shifted > 64'sd6) ? 64'sd6 : shifted);
        else
            activated = shifted;
        if (activated > 64'sh0000_0000_7fff_ffff) return 32'h7fff_ffff;
        if (activated < -64'sd2147483648)         return 32'h8000_0000;
        return activated[31:0];
    endfunction

    static function automatic bit [7:0] matrix_requant_i8(
        input int signed val,
        input bit [4:0]  rshift
    );
        int signed s = val >>> rshift;
        if (s > 127)  return 8'h7f;
        if (s < -128) return 8'h80;
        return s[7:0];
    endfunction

    static function automatic bit [31:0] sfu_exp2_q15(input int signed delta_q8_8);
        int unsigned mag;
        bit [7:0] ipart, fpart;
        int unsigned base_v, next_v;
        if (delta_q8_8 >= 0) return 32'd32768;
        mag   = -delta_q8_8;
        ipart = mag[15:8];
        fpart = mag[7:0];
        if (ipart >= 8'd15) return 32'd0;
        base_v = 32'd32768 >> ipart;
        next_v = base_v >> 1;
        return base_v - (((base_v - next_v) * int'(fpart)) >> 8);
    endfunction

    static function automatic bit [31:0] sfu_clamp_i32(input longint signed v);
        if (v > 64'sh0000_0000_7fff_ffff) return 32'h7fff_ffff;
        if (v < -64'sd2147483648)         return 32'h8000_0000;
        return v[31:0];
    endfunction

    static function automatic bit [31:0] isqrt64(input longint unsigned x);
        longint unsigned rem = 64'd0;
        longint unsigned root = 64'd0;
        longint unsigned tmp;
        for (int b = 31; b >= 0; b--) begin
            rem  = (rem << 2) | ((x >> (2*b)) & 64'd3);
            root = root << 1;
            tmp  = (root << 1) | 64'd1;
            if (rem >= tmp) begin
                rem  = rem - tmp;
                root = root | 64'd1;
            end
        end
        return root[31:0];
    endfunction

    // ------------------------------------------------------------------
    // Matrix Golden Models: 0x30 GEMM, 0x31 Batch GEMM, 0x52 GEMV K-fold, 0x53 Fused Requant
    // ------------------------------------------------------------------
    protected function automatic ai_expected_result predict_matrix_gemm(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [7:0]  op,
        input bit [31:0] src0, input bit [31:0] src1, input bit [31:0] dst,
        input bit [31:0] bias_base,
        input bit [15:0] m_size, input bit [15:0] n_size, input bit [15:0] k_words,
        input bit [4:0]  shift, input bit [1:0] activation, input bit bias_enable,
        input bit [7:0]  flags, input bit [31:0] aux0,
        input bit [31:0] src0_stride, input bit [31:0] src1_stride, input bit [31:0] dst_stride,
        input bit [31:0] instance_count = 32'd1
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_matrix_gemm");
        bit transpose_a = flags[1];
        bit transpose_b = flags[2];
        bit fused_out   = (op == 8'h53);
        bit fused_lin   = fused_out && aux0[7];
        bit [4:0] req_shift = aux0[4:0];
        int unsigned instances = (op == 8'h31 && instance_count != 32'd0) ? instance_count : 32'd1;
        bit [31:0] a_bstride = (src0_stride == 32'd0) ? ((32'(m_size) >> 2) * 32'(k_words) * 32'd16) : src0_stride;
        bit [31:0] b_bstride = (src1_stride == 32'd0) ? ((32'(n_size) >> 2) * 32'(k_words) * 32'd16) : src1_stride;
        bit [31:0] d_bstride = (dst_stride  == 32'd0) ? (32'(m_size) * 32'(n_size) * (fused_out ? 32'd1 : 32'd4)) : dst_stride;
        bit [31:0] a0, a1, a2, a3, b0, b1, b2, b3, bw, res_w;
        int signed bias_val;
        longint signed acc;
        ai_expected_mem_write_t wr;
        bit [7:0] q_bytes[];
        int unsigned inst, r, c, kg, lane, rg, cg, ri, ci;
        exp.task_id = task_id;
        if (m_size == 0 || n_size == 0 || k_words == 0 || (m_size[1:0] != 0) || (n_size[1:0] != 0)) begin
            exp.skip_reason = "INVALID_MATRIX_DIMS"; return exp;
        end
        // SPEC GEMM accumulate epilogue: flags[7] on 0x30/0x31 stores
        // C = sat32(C_old + R) with C_old read from the snapshot. It stays
        // reserved on 0x52/0x53, and dst must be 16-byte aligned.
        if (flags[7] && (fused_out || op == 8'h52 || dst[3:0] != 4'd0 ||
                         (instances > 1 && d_bstride[3:0] != 4'd0))) begin
            // the Matrix core rejects these at start (SPEC: ERR_CONFIG)
            exp.expected_error = 4'd1; exp.element_count = 0; exp.supported = 1'b1; return exp;
        end
        if (fused_out) q_bytes = new[m_size * n_size];

        for (inst = 0; inst < instances; inst++) begin
            bit [31:0] a_base = src0 + inst * a_bstride;
            bit [31:0] b_base = src1 + inst * b_bstride;
            bit [31:0] d_base = dst  + inst * d_bstride;
            for (r = 0; r < m_size; r++) begin
                for (c = 0; c < n_size; c++) begin
                    rg = r >> 2;
                    cg = c >> 2;
                    acc = 64'sd0;
                    for (kg = 0; kg < k_words; kg++) begin
                        bit [31:0] a_tile_addr = a_base + (rg * k_words + kg) * 16;
                        bit [31:0] b_tile_addr = b_base + (cg * k_words + kg) * 16;
                        if (!read_mem_word(mem, a_tile_addr + 0, a0) ||
                            !read_mem_word(mem, a_tile_addr + 4, a1) ||
                            !read_mem_word(mem, a_tile_addr + 8, a2) ||
                            !read_mem_word(mem, a_tile_addr + 12, a3) ||
                            !read_mem_word(mem, b_tile_addr + 0, b0) ||
                            !read_mem_word(mem, b_tile_addr + 4, b1) ||
                            !read_mem_word(mem, b_tile_addr + 8, b2) ||
                            !read_mem_word(mem, b_tile_addr + 12, b3)) begin
                            exp.skip_reason = "MISSING_MATRIX_TILE_INPUT"; return exp;
                        end
                        for (lane = 0; lane < 4; lane++) begin
                            acc += longint'(matrix_tile_elem(a0, a1, a2, a3, r[1:0], lane[1:0], transpose_a)) *
                                   longint'(matrix_tile_elem(b0, b1, b2, b3, c[1:0], lane[1:0], transpose_b));
                        end
                    end
                    bias_val = 0;
                    if (bias_enable) begin
                        if (!read_mem_word(mem, bias_base + c * 4, bw)) begin
                            exp.skip_reason = "MISSING_MATRIX_BIAS"; return exp;
                        end
                        bias_val = $signed(bw);
                    end
                    res_w = matrix_post_process(acc, bias_val, shift, activation);
                    if (fused_out) begin
                        q_bytes[r * n_size + c] = matrix_requant_i8($signed(res_w), req_shift);
                    end else begin
                        // SPEC: the completion result word is R of the last
                        // word, before the accumulate epilogue (F6).
                        bit [31:0] r_w = res_w;
                        if (flags[7]) begin
                            bit [31:0] old_w;
                            longint signed sum;
                            if (!read_mem_word(mem, d_base + (r * n_size + c) * 4, old_w)) begin
                                exp.skip_reason = "MISSING_MATRIX_ACCUMULATE_INPUT"; return exp;
                            end
                            sum = longint'($signed(old_w)) + longint'($signed(res_w));
                            res_w = (sum > 64'sd2147483647) ? 32'h7fff_ffff :
                                    (sum < -64'sd2147483648) ? 32'h8000_0000 : sum[31:0];
                        end
                        wr = '{addr: d_base + (r * n_size + c) * 4, data: res_w, strb: 4'hF};
                        exp.expected_writes.push_back(wr);
                        exp.completion_result = r_w;
                    end
                end
            end
            if (fused_out) begin
                if (fused_lin) begin
                    // NPU v2 SPEC 3.2: one 128-bit line per output row at
                    // dst + 16*r. N=16 fills the line with the row; N=4 puts
                    // the row in the low word and zeroes the upper 96 bits.
                    for (r = 0; r < m_size; r++) begin
                        for (cg = 0; cg < 4; cg++) begin
                            bit [31:0] pw = 32'd0;
                            if (cg < (n_size >> 2))
                                pw = {
                                    q_bytes[r * n_size + cg*4 + 3],
                                    q_bytes[r * n_size + cg*4 + 2],
                                    q_bytes[r * n_size + cg*4 + 1],
                                    q_bytes[r * n_size + cg*4 + 0]
                                };
                            wr = '{addr: d_base + r * 16 + cg * 4, data: pw, strb: 4'hF};
                            exp.expected_writes.push_back(wr);
                            if (cg < (n_size >> 2)) exp.completion_result = {{24{pw[31]}}, pw[31:24]};
                        end
                    end
                end else begin
                    // 4x4 Matrix-A tile order: for each 4-row band and 4-col group, 4 words (16B)
                    for (rg = 0; rg < (m_size >> 2); rg++) begin
                        for (cg = 0; cg < (n_size >> 2); cg++) begin
                            for (ri = 0; ri < 4; ri++) begin
                                bit [31:0] pw = {
                                    q_bytes[(rg*4 + ri) * n_size + cg*4 + 3],
                                    q_bytes[(rg*4 + ri) * n_size + cg*4 + 2],
                                    q_bytes[(rg*4 + ri) * n_size + cg*4 + 1],
                                    q_bytes[(rg*4 + ri) * n_size + cg*4 + 0]
                                };
                                bit [31:0] taddr = d_base + (rg * (n_size >> 2) + cg) * 16 + ri * 4;
                                wr = '{addr: taddr, data: pw, strb: 4'hF};
                                exp.expected_writes.push_back(wr);
                                exp.completion_result = {{24{pw[31]}}, pw[31:24]};
                            end
                        end
                    end
                end
            end
        end
        // linearized output counts the four words of every row line
        exp.element_count = fused_lin
            ? (instances * 32'(m_size) * 32'd4)
            : (instances * 32'(m_size) * 32'(n_size));
        exp.supported     = 1'b1;
        return exp;
    endfunction

    protected function automatic ai_expected_result predict_matrix_gemv_kfold(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit [31:0] src0, input bit [31:0] src1, input bit [31:0] dst,
        input bit [31:0] bias_base,
        input bit [15:0] m_size, input bit [15:0] n_size, input bit [15:0] k_elems,
        input bit [4:0]  shift, input bit [1:0] activation, input bit bias_enable
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_matrix_gemv_kfold");
        int unsigned a_stride = (32'(k_elems) + 32'd15) & 32'hffff_fff0;
        int unsigned b_stride = (32'(n_size)  + 32'd15) & 32'hffff_fff0;
        int unsigned r, c, k;
        bit [31:0] bw, res_w;
        int signed bias_val;
        longint signed acc;
        ai_expected_mem_write_t wr;
        exp.task_id = task_id;
        if (m_size == 0 || n_size == 0 || k_elems == 0) begin
            exp.skip_reason = "INVALID_GEMV_KFOLD_DIMS"; return exp;
        end
        for (r = 0; r < m_size; r++) begin
            for (c = 0; c < n_size; c++) begin
                acc = 64'sd0;
                for (k = 0; k < k_elems; k++) begin
                    longint unsigned a_addr = longint'(src0) + r * a_stride + k;
                    longint unsigned b_addr = longint'(src1) + k * b_stride + c;
                    if (!mem.exists(a_addr) || !mem.exists(b_addr)) begin
                        exp.skip_reason = "MISSING_GEMV_KFOLD_INPUT"; return exp;
                    end
                    acc += longint'($signed(mem[a_addr])) * longint'($signed(mem[b_addr]));
                end
                bias_val = 0;
                if (bias_enable) begin
                    if (!read_mem_word(mem, bias_base + c * 4, bw)) begin
                        exp.skip_reason = "MISSING_GEMV_KFOLD_BIAS"; return exp;
                    end
                    bias_val = $signed(bw);
                end
                res_w = matrix_post_process(acc, bias_val, shift, activation);
                wr = '{addr: dst + (r * n_size + c) * 4, data: res_w, strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = res_w;
            end
        end
        exp.element_count = 32'(m_size) * 32'(n_size);
        exp.supported     = 1'b1;
        return exp;
    endfunction

    // ------------------------------------------------------------------
    // SFU Golden Models: 0x32 Softmax, 0x39 Causal Softmax, 0x33 RMSNorm,
    //                    0x38 LayerNorm, 0x35 GELU, 0x37 SiLU
    // ------------------------------------------------------------------
    protected function automatic ai_expected_result predict_sfu_softmax(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit        is_causal,
        input bit [31:0] src0, input bit [31:0] dst,
        input bit [15:0] length, input bit [31:0] aux0
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_sfu_softmax");
        int signed x_vals[];
        int signed max_v;
        bit max_init;
        longint unsigned sum_exp;
        bit [31:0] w, exp_v, out_w;
        longint unsigned q;
        ai_expected_mem_write_t wr;
        int unsigned i;
        exp.task_id = task_id;
        if (length == 0) begin exp.skip_reason = "ZERO_SFU_LEN"; return exp; end
        x_vals = new[length];
        max_v = -32'sd2147483648;
        max_init = 1'b0;
        for (i = 0; i < length; i++) begin
            if (!read_mem_word(mem, src0 + i*4, w)) begin
                exp.skip_reason = "MISSING_SOFTMAX_INPUT"; return exp;
            end
            x_vals[i] = $signed(w);
            if (!(is_causal && (i > aux0[15:0]))) begin
                if (!max_init || x_vals[i] > max_v) begin
                    max_v = x_vals[i];
                    max_init = 1'b1;
                end
            end
        end
        sum_exp = 64'd0;
        for (i = 0; i < length; i++) begin
            if (!(is_causal && (i > aux0[15:0])))
                sum_exp += longint'(sfu_exp2_q15(x_vals[i] - max_v));
        end
        if (sum_exp == 64'd0) begin exp.skip_reason = "SOFTMAX_ZERO_SUM"; return exp; end
        for (i = 0; i < length; i++) begin
            if (is_causal && (i > aux0[15:0])) begin
                out_w = 32'd0;
            end else begin
                exp_v = sfu_exp2_q15(x_vals[i] - max_v);
                q = ({17'd0, exp_v, 15'd0}) / sum_exp;
                out_w = (q > 64'd32768) ? 32'd32768 : q[31:0];
            end
            wr = '{addr: dst + i*4, data: out_w, strb: 4'hF};
            exp.expected_writes.push_back(wr);
            exp.completion_result = out_w;
        end
        exp.element_count = 32'(length);
        exp.supported     = 1'b1;
        return exp;
    endfunction

    protected function automatic ai_expected_result predict_sfu_norm(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit        is_layernorm,
        input bit [31:0] src0, input bit [31:0] src1,
        input bit [31:0] beta_base, input bit [31:0] dst,
        input bit [15:0] length, input bit beta_enable,
        input bit [31:0] aux0
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_sfu_norm");
        int signed x_vals[];
        longint signed sum_x;
        int signed mean_v, centered, g_val, b_val;
        longint unsigned sum_sq, mean_sq, abs_sum_x;
        bit [31:0] eps_v, root_v, inv_rms, w, gs_w, out_w;
        longint signed prod_sq, norm_s;
        ai_expected_mem_write_t wr;
        int unsigned i;
        exp.task_id = task_id;
        if (length == 0) begin exp.skip_reason = "ZERO_NORM_LEN"; return exp; end
        x_vals = new[length];
        sum_x = 64'sd0;
        for (i = 0; i < length; i++) begin
            if (!read_mem_word(mem, src0 + i*4, w)) begin
                exp.skip_reason = "MISSING_NORM_INPUT"; return exp;
            end
            x_vals[i] = $signed(w);
            sum_x += longint'(x_vals[i]);
        end
        if (is_layernorm) begin
            abs_sum_x = (sum_x < 0) ? longint'(-sum_x) : longint'(sum_x);
            mean_v = (sum_x < 0) ? -$signed(32'(abs_sum_x / longint'(length)))
                                 :  $signed(32'(abs_sum_x / longint'(length)));
        end else begin
            mean_v = 0;
        end
        sum_sq = 64'd0;
        for (i = 0; i < length; i++) begin
            centered = is_layernorm ? (x_vals[i] - mean_v) : x_vals[i];
            prod_sq  = longint'(centered) * longint'(centered);
            sum_sq  += 64'(prod_sq);
        end
        mean_sq = sum_sq / longint'(length);
        eps_v   = (aux0 == 32'd0) ? 32'd1 : aux0;
        root_v  = isqrt64(mean_sq + longint'(eps_v));
        if (root_v == 32'd0) begin exp.skip_reason = "NORM_ZERO_ROOT"; return exp; end
        inv_rms = 32'(64'h0000_0000_4000_0000 / longint'(root_v));
        for (i = 0; i < length; i++) begin
            centered = is_layernorm ? (x_vals[i] - mean_v) : x_vals[i];
            if (src1 == 32'd0) begin
                g_val = 32'sd32768;
            end else begin
                if (!read_mem_word(mem, src1 + i*4, w)) begin
                    exp.skip_reason = "MISSING_NORM_GAMMA"; return exp;
                end
                g_val = $signed(w);
            end
            b_val = 0;
            if (is_layernorm && beta_enable) begin
                if (!read_mem_word(mem, beta_base + i*4, w)) begin
                    exp.skip_reason = "MISSING_NORM_BETA"; return exp;
                end
                b_val = $signed(w);
            end
            gs_w   = sfu_clamp_i32((longint'(centered) * longint'(g_val)) >>> 15);
            norm_s = (longint'($signed(gs_w)) * longint'($signed(inv_rms))) >>> 30;
            out_w  = sfu_clamp_i32(is_layernorm ? (norm_s + longint'(b_val)) : norm_s);
            wr = '{addr: dst + i*4, data: out_w, strb: 4'hF};
            exp.expected_writes.push_back(wr);
            exp.completion_result = out_w;
        end
        exp.element_count = 32'(length);
        exp.supported     = 1'b1;
        return exp;
    endfunction

    protected function automatic ai_expected_result predict_sfu_activation(
        ref bit [7:0] mem[longint unsigned],
        input bit [15:0] task_id,
        input bit        is_silu,
        input bit [31:0] src0, input bit [31:0] dst,
        input bit [15:0] length, input bit [7:0] flags
    );
        ai_expected_result exp = ai_expected_result::type_id::create("exp_sfu_act");
        bit [31:0] w, out_w;
        int signed xv;
        longint signed prod;
        ai_expected_mem_write_t wr;
        int unsigned i;
        exp.task_id = task_id;
        if (length == 0 || (!is_silu && flags[7])) begin
            exp.skip_reason = "SFU_ACT_UNSUPPORTED_MODE"; return exp;
        end
        for (i = 0; i < length; i++) begin
            if (!read_mem_word(mem, src0 + i*4, w)) begin
                exp.skip_reason = "MISSING_SFU_ACT_INPUT"; return exp;
            end
            xv = $signed(w);
            if (!is_silu) begin
                if (xv <= -32'sd512)      out_w = 32'd0;
                else if (xv >= 32'sd512)  out_w = w;
                else begin
                    prod  = longint'(xv) * longint'(xv + 32'sd512);
                    out_w = sfu_clamp_i32(prod >>> 10);
                end
            end else begin
                if (xv <= -32'sd768)      out_w = 32'd0;
                else if (xv >= 32'sd768)  out_w = w;
                else begin
                    prod  = longint'(xv) * longint'(xv + 32'sd768);
                    out_w = sfu_clamp_i32(prod / 64'sd1536);
                end
            end
            wr = '{addr: dst + i*4, data: out_w, strb: 4'hF};
            exp.expected_writes.push_back(wr);
            exp.completion_result = out_w;
        end
        exp.element_count = 32'(length);
        exp.supported     = 1'b1;
        return exp;
    endfunction

    function automatic string family_for_opcode(input bit [7:0] op);
        case (op)
            8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15: return "INT8_SCALAR";
            8'h16, 8'h17:                             return "CNN";
            8'h20, 8'h21:                             return "CNM";
            8'h30, 8'h31, 8'h52, 8'h53:               return "MATRIX";
            8'h32, 8'h33, 8'h34, 8'h35,
            8'h36, 8'h37, 8'h38, 8'h39,
            8'h3c:               return "SFU";
            8'h40, 8'h41, 8'h42:                      return "MACRO";
            8'h43, 8'h44:                             return "KV";
            8'h50, 8'h51:                             return "FP16_BF16";
            8'h60:                                    return "QDMA";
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
        input bit [31:0] src1_stride = 32'd0,
        input bit [31:0] dst_stride = 32'd0,
        input bit [31:0] instance_count = 32'd1
    );
        string fam = family_for_opcode(op);
        if (!dispatch_hits.exists(fam)) dispatch_hits[fam] = 0;
        dispatch_hits[fam]++;

        if (op == 8'h43 && (flags == 8'h01 || flags == 8'h02))
            return predict_kv_append(mem, task_id, src0, dst, length, flags, aux0, src1_stride);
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
            8'h16, 8'h17: begin
                return predict_cnn_conv3x3(
                    mem, task_id, src0, src1, dst, m_size, n_size);
            end
            8'h21: begin
                return predict_cnm_gemv(
                    mem, task_id, src0, src1, dst,
                    m_size, length, shift, activation);
            end
            8'h30, 8'h31, 8'h53: begin
                return predict_matrix_gemm(
                    mem, task_id, op, src0, src1, dst, bias_base,
                    m_size, n_size, k_words, shift, activation, bias_enable,
                    flags, aux0, src0_stride, src1_stride, dst_stride, instance_count);
            end
            8'h52: begin
                return predict_matrix_gemv_kfold(
                    mem, task_id, src0, src1, dst, bias_base,
                    m_size, n_size, k_words, shift, activation, bias_enable);
            end
            8'h32, 8'h39: begin
                return predict_sfu_softmax(
                    mem, task_id, (op == 8'h39), src0, dst, length, aux0);
            end
            8'h33, 8'h38: begin
                return predict_sfu_norm(
                    mem, task_id, (op == 8'h38), src0, src1, bias_base, dst,
                    length, bias_enable, aux0);
            end
            8'h34: begin
                return predict_sfu_residual(
                    mem, task_id, src0, src1, dst, length, shift);
            end
            8'h35, 8'h37: begin
                if (op == 8'h35 && (flags[7] || flags[4] || flags[5]))
                    return predict_sfu_byte_mode(
                        mem, task_id, op, src0, src1, dst, length, m_size, n_size, shift, flags);
                return predict_sfu_activation(
                    mem, task_id, (op == 8'h37), src0, dst, length, flags);
            end
            8'h3c: begin
                bit [7:0] local_mem[longint unsigned];
                ai_expected_result gelu;
                longint unsigned pos;
                for (int i = 0; i < 4*int'(length); i++) begin
                    pos = longint'(src0)+i;
                    if(mem.exists(pos)) local_mem[pos]=mem[pos];
                end
                gelu=predict_sfu_activation(local_mem,task_id,0,src0,src0,length,0);
                if(!gelu.supported) return gelu;
                foreach(gelu.expected_writes[i]) begin
                    for(int j=0;j<4;j++)
                        local_mem[longint'(gelu.expected_writes[i].addr)+j] =
                            gelu.expected_writes[i].data[j*8+:8];
                end
                return predict_sfu_byte_mode(local_mem,task_id,8'h36,src0,0,dst,
                    length,m_size,n_size,shift,flags);
            end
            8'h36: begin
                return predict_sfu_byte_mode(
                    mem, task_id, op, src0, src1, dst, length, m_size, n_size, shift, flags);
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
