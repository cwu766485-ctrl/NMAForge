typedef struct packed {
    bit [31:0] addr;
    bit [31:0] data;
    bit [3:0]  strb;
} ai_expected_mem_write_t;

class ai_expected_result extends uvm_object;
    bit        supported;
    string     skip_reason;
    bit [15:0] task_id;
    bit [31:0] completion_result;
    bit [31:0] element_count;
    bit [3:0]  expected_error;
    bit [3:0]  expected_status;
    ai_expected_mem_write_t expected_writes[$];

    `uvm_object_utils(ai_expected_result)
    function new(string name = "ai_expected_result");
        super.new(name);
        supported   = 1'b0;
        skip_reason = "";
    endfunction
endclass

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

    // Signed INT8 four-lane dot product.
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
    // P1-1: Pure Integer-Arithmetic Bit-Exact IEEE-754 FP16/BF16 -> FP32 RNE
    // Matches dv/block/compute/fp/model/fp_reference.py and RTL FP cores
    // (canonical qNaN 0x7FC0_0000, signed zero, Inf, subnormal/gradual underflow,
    // round-to-nearest-even, non-fused sequential multiply then add).
    // ----------------------------------------------------------------------
    localparam bit [31:0] FP32_QNAN = 32'h7FC0_0000;

    protected function automatic bit [31:0] fp16_to_fp32_exact(input bit [15:0] h);
        bit       s;
        bit [4:0] e;
        bit [9:0] f;
        int       exp32;
        bit [9:0] mant;
        s = h[15]; e = h[14:10]; f = h[9:0];
        if (e == 5'd0) begin
            if (f == 10'd0) return {s, 31'd0};
            // f * 2**-24 = (f / 2**9) * 2**-15: with bit 9 as the leading one
            // the unbiased exponent is -15, one lower per normalizing shift.
            exp32 = 127 - 15;
            mant  = f;
            while (!mant[9]) begin
                mant  = mant << 1;
                exp32 = exp32 - 1;
            end
            return {s, exp32[7:0], mant[8:0], 14'd0};
        end else if (e == 5'h1f) begin
            return (f == 10'd0) ? {s, 8'hff, 23'd0} : FP32_QNAN;
        end else begin
            exp32 = int'(e) - 15 + 127;
            return {s, exp32[7:0], f, 13'd0};
        end
    endfunction

    protected function automatic bit [31:0] bf16_to_fp32_exact(input bit [15:0] b);
        if (b[14:7] == 8'hff && b[6:0] != 7'd0)
            return FP32_QNAN;
        return {b, 16'd0};
    endfunction

    protected function automatic bit [31:0] pack_fp32_rne(
        input bit           sign,
        input int           exp_unbiased,
        input bit [63:0]    sig,        // binary point below bit 26 (bit 26 = 1.0, bits 25:3 = frac, 2=G, 1=R, 0=S)
        input bit           sticky_in
    );
        bit [63:0] m;
        int        e;
        int        rshift;
        bit        guard, round_b, sticky, lsb, round_up;
        bit [24:0] mant25;
        bit [63:0] lost_mask;

        if (sig == 64'd0)
            return {sign, 31'd0};

        m = sig;
        e = exp_unbiased;
        sticky = sticky_in;

        // Normalize right if >= 2.0 (bits above bit 26 set)
        while ((m >> 27) != 64'd0) begin
            sticky = sticky | m[0];
            m = m >> 1;
            e = e + 1;
        end
        // Normalize left if < 1.0
        while (m[26] == 1'b0 && m != 64'd0) begin
            m = m << 1;
            e = e - 1;
        end

        // Gradual underflow (subnormal) if e < -126
        if (e < -126) begin
            rshift = -126 - e;
            if (rshift >= 63) begin
                sticky = sticky | (m != 64'd0);
                m = 64'd0;
            end else begin
                lost_mask = (64'd1 << rshift) - 64'd1;
                sticky = sticky | ((m & lost_mask) != 64'd0);
                m = m >> rshift;
            end
            e = -127; // subnormal biased exponent 0
        end

        guard   = m[2];
        round_b = m[1];
        sticky  = sticky | m[0];
        lsb     = m[3];
        round_up = guard && (round_b || sticky || lsb);
        mant25  = m[27:3] + (round_up ? 25'd1 : 25'd0);

        if (e == -127) begin
            if (mant25[23])
                return {sign, 8'd1, mant25[22:0]};
            return {sign, 8'd0, mant25[22:0]};
        end

        if (mant25[24]) begin
            mant25 = mant25 >> 1;
            e = e + 1;
        end
        if (e > 127)
            return {sign, 8'hff, 23'd0};
        return {sign, 8'(e + 127), mant25[22:0]};
    endfunction

    protected function automatic bit [31:0] fp32_mul_exact(input bit [31:0] a, input bit [31:0] b);
        bit sa, sb, sr;
        bit [7:0] ea, eb;
        bit [22:0] fa, fb;
        bit a_nan, b_nan, a_inf, b_inf, a_zero, b_zero;
        bit [23:0] ma, mb;
        int exp_a, exp_b, exp_r;
        bit [47:0] prod;
        bit [63:0] sig64;
        bit sticky;

        sa = a[31]; ea = a[30:23]; fa = a[22:0];
        sb = b[31]; eb = b[30:23]; fb = b[22:0];
        sr = sa ^ sb;

        a_nan  = (ea == 8'hff) && (fa != 23'd0);
        b_nan  = (eb == 8'hff) && (fb != 23'd0);
        a_inf  = (ea == 8'hff) && (fa == 23'd0);
        b_inf  = (eb == 8'hff) && (fb == 23'd0);
        a_zero = (ea == 8'd0)  && (fa == 23'd0);
        b_zero = (eb == 8'd0)  && (fb == 23'd0);

        if (a_nan || b_nan || (a_inf && b_zero) || (b_inf && a_zero))
            return FP32_QNAN;
        if (a_inf || b_inf)
            return {sr, 8'hff, 23'd0};
        if (a_zero || b_zero)
            return {sr, 31'd0};

        ma    = (ea == 8'd0) ? {1'b0, fa} : {1'b1, fa};
        mb    = (eb == 8'd0) ? {1'b0, fb} : {1'b1, fb};
        exp_a = (ea == 8'd0) ? -126 : (int'(ea) - 127);
        exp_b = (eb == 8'd0) ? -126 : (int'(eb) - 127);
        prod  = 48'(ma) * 48'(mb); // binary point below bit 46 (23+23)
        exp_r = exp_a + exp_b;

        // Place bit 46 at bit 26 => right shift by 20, keeping bits [19:0] in sticky
        sticky = (prod[19:0] != 20'd0);
        sig64  = {36'd0, prod[47:20]};
        return pack_fp32_rne(sr, exp_r, sig64, sticky);
    endfunction

    protected function automatic bit [31:0] fp32_add_exact(input bit [31:0] a, input bit [31:0] b);
        bit sa, sb, s_hi, s_lo;
        bit [7:0] ea, eb;
        bit [22:0] fa, fb;
        bit a_nan, b_nan, a_inf, b_inf, a_zero, b_zero;
        bit [23:0] ma, mb, m_hi, m_lo;
        int exp_a, exp_b, e_hi, e_lo, diff;
        bit [63:0] sig_hi, sig_lo, sig_res;
        bit sticky;
        bit [63:0] lost_mask;

        sa = a[31]; ea = a[30:23]; fa = a[22:0];
        sb = b[31]; eb = b[30:23]; fb = b[22:0];

        a_nan  = (ea == 8'hff) && (fa != 23'd0);
        b_nan  = (eb == 8'hff) && (fb != 23'd0);
        a_inf  = (ea == 8'hff) && (fa == 23'd0);
        b_inf  = (eb == 8'hff) && (fb == 23'd0);
        a_zero = (ea == 8'd0)  && (fa == 23'd0);
        b_zero = (eb == 8'd0)  && (fb == 23'd0);

        if (a_nan || b_nan) return FP32_QNAN;
        if (a_inf && b_inf) return (sa == sb) ? a : FP32_QNAN;
        if (a_inf) return a;
        if (b_inf) return b;
        if (a_zero && b_zero) return {(sa & sb), 31'd0};
        if (a_zero) return b;
        if (b_zero) return a;

        ma    = (ea == 8'd0) ? {1'b0, fa} : {1'b1, fa};
        mb    = (eb == 8'd0) ? {1'b0, fb} : {1'b1, fb};
        exp_a = (ea == 8'd0) ? -126 : (int'(ea) - 127);
        exp_b = (eb == 8'd0) ? -126 : (int'(eb) - 127);

        if ((exp_a > exp_b) || (exp_a == exp_b && ma >= mb)) begin
            s_hi = sa; e_hi = exp_a; m_hi = ma;
            s_lo = sb; e_lo = exp_b; m_lo = mb;
        end else begin
            s_hi = sb; e_hi = exp_b; m_hi = mb;
            s_lo = sa; e_lo = exp_a; m_lo = ma;
        end

        diff   = e_hi - e_lo;
        sig_hi = {37'd0, m_hi, 3'b000};
        sig_lo = {37'd0, m_lo, 3'b000};
        sticky = 1'b0;
        if (diff >= 60) begin
            sticky = (sig_lo != 64'd0);
            sig_lo = 64'd0;
        end else if (diff > 0) begin
            lost_mask = (64'd1 << diff) - 64'd1;
            sticky = ((sig_lo & lost_mask) != 64'd0);
            sig_lo = sig_lo >> diff;
        end

        if (s_hi == s_lo) begin
            sig_res = sig_hi + sig_lo;
            return pack_fp32_rne(s_hi, e_hi, sig_res, sticky);
        end else begin
            if (sig_hi == sig_lo && !sticky)
                return 32'd0; // IEEE-754 RNE: exact cancellation -> +0.0
            if (sticky) begin
                // Borrow 1 ulp below bit 0 when subtracting a nonzero sticky tail
                sig_res = sig_hi - sig_lo - 64'd1;
                return pack_fp32_rne(s_hi, e_hi, sig_res, 1'b1);
            end else begin
                sig_res = sig_hi - sig_lo;
                return pack_fp32_rne(s_hi, e_hi, sig_res, 1'b0);
            end
        end
    endfunction

    // ----------------------------------------------------------------------
    // P0-1: Full-Tensor Opcode-Dispatched Golden Model
    // Reads exclusively from independent Expected Memory (never DUT writes).
    // Returns completion_result, element_count, and ALL expected_writes[$].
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

    function automatic ai_expected_result predict_full_tensor(
        ref bit [7:0]    mem[longint unsigned],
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
        ai_expected_result exp;
        ai_expected_mem_write_t wr;
        bit [31:0] wa, wb, wbias, res_w;
        bit [31:0] kv_cache_offset;
        longint signed acc;
        int unsigned row, k, idx;
        int unsigned total_words;
        bit [15:0] ha, hb;
        bit [31:0] fa_bits, fb_bits, prod_bits, f_acc_bits;

        exp = ai_expected_result::type_id::create("exp_res");
        exp.task_id         = task_id;
        exp.expected_error  = 4'd0;
        exp.expected_status = 4'd1;

        case (op)
            // INT8 VDOT (0x10): 1 output word at dst
            8'h10: begin
                if (k_words == 0) begin
                    exp.skip_reason = "ZERO_K_WORDS"; return exp;
                end
                acc = 64'sd0;
                if (bias_enable) begin
                    if (!read_spad_word(mem, bias_base, wbias)) begin
                        exp.skip_reason = "MISSING_BIAS_INPUT"; return exp;
                    end
                    acc = longint'($signed(wbias));
                end
                for (k = 0; k < k_words; k++) begin
                    if (!read_spad_word(mem, src0 + k*4, wa) ||
                        !read_spad_word(mem, src1 + k*4, wb)) begin
                        exp.skip_reason = "MISSING_SRC_INPUT"; return exp;
                    end
                    acc += longint'($signed(predict_int8_dot4(
                        wa[7:0], wa[15:8], wa[23:16], wa[31:24],
                        wb[7:0], wb[15:8], wb[23:16], wb[31:24])));
                end
                res_w = post_op_int8(acc, shift, activation);
                wr = '{addr: dst, data: res_w, strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = res_w;
                exp.element_count     = 32'd1;
                exp.supported         = 1'b1;
            end

            // INT8 GEMV (0x11): ALL m_size output rows at dst + row*4
            8'h11: begin
                if (m_size == 0 || k_words == 0) begin
                    exp.skip_reason = "ZERO_GEMV_DIM"; return exp;
                end
                for (row = 0; row < m_size; row++) begin
                    acc = 64'sd0;
                    if (bias_enable) begin
                        if (!read_spad_word(mem, bias_base + row*4, wbias)) begin
                            exp.skip_reason = "MISSING_BIAS_INPUT"; return exp;
                        end
                        acc = longint'($signed(wbias));
                    end
                    for (k = 0; k < k_words; k++) begin
                        if (!read_spad_word(mem, src0 + k*4, wa) ||
                            !read_spad_word(mem, src1 + (row*k_words + k)*4, wb)) begin
                            exp.skip_reason = "MISSING_SRC_INPUT"; return exp;
                        end
                        acc += longint'($signed(predict_int8_dot4(
                            wa[7:0], wa[15:8], wa[23:16], wa[31:24],
                            wb[7:0], wb[15:8], wb[23:16], wb[31:24])));
                    end
                    res_w = post_op_int8(acc, shift, activation);
                    wr = '{addr: dst + row*4, data: res_w, strb: 4'hF};
                    exp.expected_writes.push_back(wr);
                    exp.completion_result = res_w;
                end
                exp.element_count = {16'd0, m_size};
                exp.supported     = 1'b1;
            end

            // CNM Banked VDOT (0x20): 4 banks x k_words words each, ACT_RELU only
            8'h20: begin
                if (k_words == 0) begin
                    exp.skip_reason = "ZERO_CNM_LEN"; return exp;
                end
                total_words = int'(k_words) * 4;
                acc = 64'sd0;
                for (k = 0; k < total_words; k++) begin
                    if (!read_spad_word(mem, src0 + k*4, wa) ||
                        !read_spad_word(mem, src1 + k*4, wb)) begin
                        exp.skip_reason = "MISSING_CNM_INPUT"; return exp;
                    end
                    acc += longint'($signed(predict_int8_dot4(
                        wa[7:0], wa[15:8], wa[23:16], wa[31:24],
                        wb[7:0], wb[15:8], wb[23:16], wb[31:24])));
                end
                res_w = post_op_int8(acc, shift, (activation == 2'd1) ? 2'd1 : 2'd0);
                wr = '{addr: dst, data: res_w, strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = res_w;
                exp.element_count     = 32'd1;
                exp.supported         = 1'b1;
            end

            // BF16 Dot (0x50) and FP16 Dot (0x51): bit-exact IEEE-754 RNE
            8'h50, 8'h51: begin
                if (length == 0) begin
                    exp.skip_reason = "ZERO_FP_LEN"; return exp;
                end
                f_acc_bits = 32'd0;
                for (idx = 0; idx < length; idx++) begin
                    if (!read_spad_word(mem, src0 + (idx >> 1)*4, wa) ||
                        !read_spad_word(mem, src1 + (idx >> 1)*4, wb)) begin
                        exp.skip_reason = "MISSING_FP_INPUT"; return exp;
                    end
                    ha = idx[0] ? wa[31:16] : wa[15:0];
                    hb = idx[0] ? wb[31:16] : wb[15:0];
                    fa_bits    = (op == 8'h51) ? fp16_to_fp32_exact(ha) : bf16_to_fp32_exact(ha);
                    fb_bits    = (op == 8'h51) ? fp16_to_fp32_exact(hb) : bf16_to_fp32_exact(hb);
                    prod_bits  = fp32_mul_exact(fa_bits, fb_bits);
                    f_acc_bits = fp32_add_exact(f_acc_bits, prod_bits);
                end
                wr = '{addr: dst, data: f_acc_bits, strb: 4'hF};
                exp.expected_writes.push_back(wr);
                exp.completion_result = f_acc_bits;
                exp.element_count     = {16'd0, length};
                exp.supported         = 1'b1;
            end

            // KV Cache Write/Append (0x43): ALL length words at dst + cache_offset + idx*4
            8'h43: begin
                if (length == 0) begin
                    exp.skip_reason = "ZERO_KV_LEN"; return exp;
                end
                kv_cache_offset = ({16'd0, aux0[15:0]} * src0_stride) +
                                  ({16'd0, aux0[31:16]} * src1_stride);
                for (idx = 0; idx < length; idx++) begin
                    if (!read_spad_word(mem, src0 + idx*4, wa)) begin
                        exp.skip_reason = "MISSING_KV_INPUT"; return exp;
                    end
                    wr = '{addr: dst + kv_cache_offset + idx*4, data: wa, strb: 4'hF};
                    exp.expected_writes.push_back(wr);
                    exp.completion_result = wa;
                end
                exp.element_count = {16'd0, length};
                exp.supported     = 1'b1;
            end

            // KV Cache Read (0x44): ALL length words from src0 + cache_offset + idx*4 to dst + idx*4
            8'h44: begin
                if (length == 0) begin
                    exp.skip_reason = "ZERO_KV_LEN"; return exp;
                end
                kv_cache_offset = ({16'd0, aux0[15:0]} * src0_stride) +
                                  ({16'd0, aux0[31:16]} * src1_stride);
                for (idx = 0; idx < length; idx++) begin
                    if (!read_spad_word(mem, src0 + kv_cache_offset + idx*4, wa)) begin
                        exp.skip_reason = "MISSING_KV_CACHE_INPUT"; return exp;
                    end
                    wr = '{addr: dst + idx*4, data: wa, strb: 4'hF};
                    exp.expected_writes.push_back(wr);
                    exp.completion_result = wa;
                end
                exp.element_count = {16'd0, length};
                exp.supported     = 1'b1;
            end

            default: begin
                exp.skip_reason = $sformatf("UNSUPPORTED_OPCODE_0x%02h", op);
                exp.supported   = 1'b0;
            end
        endcase
        return exp;
    endfunction
endclass
