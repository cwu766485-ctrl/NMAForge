typedef struct packed {
    bit        supported;
    bit [31:0] result;
    bit [31:0] elements;
} ai_golden_pred_t;

class ai_accel_reference_model extends uvm_object;
    `uvm_object_utils(ai_accel_reference_model)
    function new(string name="ai_accel_reference_model"); super.new(name); endfunction
    function bit descriptor_is_structurally_valid(ai_descriptor d); return (d.version==8'd7)&&(d.opcode!=0)&&(d.dst[1:0]==0)&&(d.src0[1:0]==0); endfunction

    // Exact-integer oracle for the randomized top-level slice: each input is
    // an integer in [1, 7], so products and the FP32 sum are exact.
    function automatic bit [31:0] predict_small_integer_dot(
        input int unsigned a0,
        input int unsigned a1,
        input int unsigned a2,
        input int unsigned a3,
        input int unsigned b0,
        input int unsigned b1,
        input int unsigned b2,
        input int unsigned b3,
        input int unsigned length
    );
        int unsigned result;
        int unsigned exponent;
        int unsigned base;
        bit [31:0] encoded;

        result = a0 * b0;
        if (length > 1)
            result += a1 * b1;
        if (length > 2)
            result += a2 * b2;
        if (length > 3)
            result += a3 * b3;
        if (result == 0)
            return 32'b0;

        exponent = 0;
        base = 1;
        while ((base << 1) <= result) begin
            base = base << 1;
            exponent++;
        end

        encoded = '0;
        encoded[30:23] = 127 + exponent;
        encoded[22:0] = (result - base) << (23 - exponent);
        return encoded;
    endfunction

    // Signed INT8 four-lane dot product.  The packed return value is the
    // 32-bit two's-complement sum, independent of the FP reference path.
    function automatic bit [31:0] predict_int8_dot4(
        input bit signed [7:0] a0,
        input bit signed [7:0] a1,
        input bit signed [7:0] a2,
        input bit signed [7:0] a3,
        input bit signed [7:0] b0,
        input bit signed [7:0] b1,
        input bit signed [7:0] b2,
        input bit signed [7:0] b3
    );
        int signed result;

        result = $signed(a0) * $signed(b0);
        result += $signed(a1) * $signed(b1);
        result += $signed(a2) * $signed(b2);
        result += $signed(a3) * $signed(b3);
        return result[31:0];
    endfunction

    function ai_completion predict_rejected_completion(ai_descriptor d, bit [3:0] error_code);
        ai_completion c=ai_completion::type_id::create("rejected_completion"); c.task_id=d.task_id; c.status=4'hf; c.error_code=error_code; c.result='0; c.element_count='0; return c;
    endfunction

    // ----------------------------------------------------------------------
    // Sprint 2: Unified Opcode-Dispatched Golden Model (Shadow SPAD -> Result)
    // ----------------------------------------------------------------------
    protected function automatic bit read_spad_word(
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

    protected function automatic bit [31:0] post_op_int8(
        input longint signed acc,
        input bit [4:0]      shift,
        input bit [1:0]      activation
    );
        longint signed shifted;
        longint signed activated;
        shifted = acc >>> shift;
        if (activation == 2'd1)
            activated = (shifted < 0) ? 64'sd0 : shifted;
        else if (activation == 2'd2)
            activated = (shifted < 0) ? 64'sd0 : ((shifted > 64'sd6) ? 64'sd6 : shifted);
        else
            activated = shifted;
        if (activated > 64'sd2147483647)       return 32'h7fff_ffff;
        else if (activated < -64'sd2147483648) return 32'h8000_0000;
        else                                   return activated[31:0];
    endfunction

    protected function automatic bit [31:0] fp16_to_fp32_bits(input bit [15:0] h);
        bit        s;
        bit [4:0]  e;
        bit [9:0]  f;
        int        exp32;
        bit [9:0]  mant;
        s = h[15];
        e = h[14:10];
        f = h[9:0];
        if (e == 5'd0) begin
            if (f == 10'd0) return {s, 31'd0};
            // Subnormal normalization
            exp32 = 127 - 14;
            mant  = f;
            while (!mant[9]) begin
                mant  = mant << 1;
                exp32 = exp32 - 1;
            end
            return {s, exp32[7:0], mant[8:0], 14'd0};
        end else if (e == 5'h1f) begin
            return {s, 8'hff, f, 13'd0};
        end else begin
            exp32 = int'(e) - 15 + 127;
            return {s, exp32[7:0], f, 13'd0};
        end
    endfunction

    protected function automatic bit [31:0] bf16_to_fp32_bits(input bit [15:0] b);
        return {b, 16'd0};
    endfunction

    function automatic ai_golden_pred_t predict_from_spad(
        ref bit [7:0]    mem[longint unsigned],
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
        input bit [7:0]  flags
    );
        ai_golden_pred_t pred;
        bit [31:0] wa, wb, wbias;
        longint signed acc;
        int unsigned row, k, idx;
        int unsigned total_words;
        shortreal f_acc, f_a, f_b;
        bit [15:0] ha, hb;
        bit [31:0] fa_bits, fb_bits;

        pred = '0;
        case (op)
            // INT8 VDOT (0x10): k_words packed 4xINT8 words -> 1 result
            8'h10: begin
                if (k_words == 0) return pred;
                acc = 64'sd0;
                if (bias_enable) begin
                    if (!read_spad_word(mem, bias_base, wbias)) return pred;
                    acc = longint'($signed(wbias));
                end
                for (k = 0; k < k_words; k++) begin
                    if (!read_spad_word(mem, src0 + k*4, wa)) return pred;
                    if (!read_spad_word(mem, src1 + k*4, wb)) return pred;
                    acc += longint'($signed(predict_int8_dot4(
                        wa[7:0], wa[15:8], wa[23:16], wa[31:24],
                        wb[7:0], wb[15:8], wb[23:16], wb[31:24])));
                end
                pred.supported = 1'b1;
                pred.result    = post_op_int8(acc, shift, activation);
                pred.elements  = 32'd1;
            end

            // INT8 GEMV (0x11): m_size rows x k_words -> last row result, elements=m_size
            8'h11: begin
                if (m_size == 0 || k_words == 0) return pred;
                for (row = 0; row < m_size; row++) begin
                    acc = 64'sd0;
                    if (bias_enable) begin
                        if (!read_spad_word(mem, bias_base + row*4, wbias)) return pred;
                        acc = longint'($signed(wbias));
                    end
                    for (k = 0; k < k_words; k++) begin
                        if (!read_spad_word(mem, src0 + k*4, wa)) return pred;
                        if (!read_spad_word(mem, src1 + (row*k_words + k)*4, wb)) return pred;
                        acc += longint'($signed(predict_int8_dot4(
                            wa[7:0], wa[15:8], wa[23:16], wa[31:24],
                            wb[7:0], wb[15:8], wb[23:16], wb[31:24])));
                    end
                    pred.result = post_op_int8(acc, shift, activation);
                end
                pred.supported = 1'b1;
                pred.elements  = {16'd0, m_size};
            end

            // CNM Banked VDOT (0x20): 4 banks x k_words words each (4*k_words total),
            // no bias port, and ACT_RELU only (activation==1).
            8'h20: begin
                if (k_words == 0) return pred;
                total_words = int'(k_words) * 4;
                acc = 64'sd0;
                for (k = 0; k < total_words; k++) begin
                    if (!read_spad_word(mem, src0 + k*4, wa)) return pred;
                    if (!read_spad_word(mem, src1 + k*4, wb)) return pred;
                    acc += longint'($signed(predict_int8_dot4(
                        wa[7:0], wa[15:8], wa[23:16], wa[31:24],
                        wb[7:0], wb[15:8], wb[23:16], wb[31:24])));
                end
                pred.supported = 1'b1;
                pred.result    = post_op_int8(acc, shift, (activation == 2'd1) ? 2'd1 : 2'd0);
                pred.elements  = 32'd1;
            end

            // BF16 Dot (0x50) and FP16 Dot (0x51): length elements packed 2/word -> FP32 result
            8'h50, 8'h51: begin
                if (length == 0) return pred;
                f_acc = 0.0;
                for (idx = 0; idx < length; idx++) begin
                    if (!read_spad_word(mem, src0 + (idx >> 1)*4, wa)) return pred;
                    if (!read_spad_word(mem, src1 + (idx >> 1)*4, wb)) return pred;
                    ha = idx[0] ? wa[31:16] : wa[15:0];
                    hb = idx[0] ? wb[31:16] : wb[15:0];
                    fa_bits = (op == 8'h51) ? fp16_to_fp32_bits(ha) : bf16_to_fp32_bits(ha);
                    fb_bits = (op == 8'h51) ? fp16_to_fp32_bits(hb) : bf16_to_fp32_bits(hb);
                    // Skip NaN/Inf/subnormal corner cases where hardware FTZ differs from host shortreal
                    if (fa_bits[30:23] == 8'hff || fb_bits[30:23] == 8'hff ||
                        (fa_bits[30:23] == 8'h00 && fa_bits[22:0] != 0) ||
                        (fb_bits[30:23] == 8'h00 && fb_bits[22:0] != 0))
                        return pred;
                    f_a = $bitstoshortreal(fa_bits);
                    f_b = $bitstoshortreal(fb_bits);
                    f_acc = f_acc + (f_a * f_b);
                end
                pred.supported = 1'b1;
                pred.result    = $shortrealtobits(f_acc);
                pred.elements  = {16'd0, length};
            end

            // KV Cache Copy/Append (0x43): length words from src0 -> last word in result
            8'h43: begin
                if (length == 0) return pred;
                if (!read_spad_word(mem, src0 + (length - 1)*4, wa)) return pred;
                pred.supported = 1'b1;
                pred.result    = wa;
                pred.elements  = {16'd0, length};
            end

            default: begin
                pred.supported = 1'b0;
            end
        endcase
        return pred;
    endfunction
endclass
