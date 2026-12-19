// Combinational IEEE-754 binary32 addition with gradual underflow and RNE.
// NaNs are canonicalized and no exception flags are generated.
module ai_fp32_add (
    input  wire [31:0] a_bits,
    input  wire [31:0] b_bits,
    output reg  [31:0] result_bits
);
    localparam [31:0] CANONICAL_QNAN = 32'h7fc00000;

    reg sign_a, sign_b;
    reg [7:0] exp_a_field, exp_b_field;
    reg [22:0] frac_a, frac_b;
    reg [23:0] sig_a, sig_b;
    reg [27:0] large_ext, small_raw_ext, small_ext, add_ext, diff_ext, work_norm_ext, work_ext;
    reg [24:0] rounded_sig;
    reg round_inc;
    reg [22:0] result_frac;
    reg [7:0] result_exp;
    reg result_sign;
    // Use effective biased exponents (1..254) for finite operands.
    // Signed ten-bit normalization covers cancellation and overflow,
    // without subtracting and re-adding the IEEE exponent bias.
    reg signed [9:0] exp_a, exp_b, large_exp, small_exp, exp_norm, exp_work, exp_ovf;
    reg signed [9:0] shift_amount;
    reg [4:0] norm_shift;
    reg a_nan, b_nan, a_inf, b_inf, a_zero, b_zero;

    function [27:0] shift_right_jam;
        input [27:0] value;
        input signed [9:0] amount;
        reg [27:0] shifted;
        begin
            shifted = value;
            if (amount >= 10'sd28) begin
                shifted = {27'b0, |value};
            end else if (amount > 10'sd0) begin
                if (amount[0]) shifted = {1'b0,shifted[27:2],|shifted[1:0]};
                if (amount[1]) shifted = {2'b0,shifted[27:3],|shifted[2:0]};
                if (amount[2]) shifted = {4'b0,shifted[27:5],|shifted[4:0]};
                if (amount[3]) shifted = {8'b0,shifted[27:9],|shifted[8:0]};
                if (amount[4]) shifted = {16'b0,shifted[27:17],|shifted[16:0]};
            end
            shift_right_jam = shifted;
        end
    endfunction

    // Binary leading-zero search. The 27-bit value is aligned to the MSB;
    // a zero difference is handled separately as exact cancellation.
    function [4:0] leading_zeros_27;
        input [26:0] value;
        reg [31:0] bits;
        reg [4:0] count;
        begin
            bits = {value,5'b0};
            count = 5'd0;
            if (bits[31:16] == 0) begin
                count[4] = 1'b1;
                bits = bits << 16;
            end
            if (bits[31:24] == 0) begin
                count[3] = 1'b1;
                bits = bits << 8;
            end
            if (bits[31:28] == 0) begin
                count[2] = 1'b1;
                bits = bits << 4;
            end
            if (bits[31:30] == 0) begin
                count[1] = 1'b1;
                bits = bits << 2;
            end
            if (!bits[31]) count[0] = 1'b1;
            leading_zeros_27 = (value == 0) ? 5'd0 : count;
        end
    endfunction

    always @* begin
        sign_a = a_bits[31];
        sign_b = b_bits[31];
        exp_a_field = a_bits[30:23];
        exp_b_field = b_bits[30:23];
        frac_a = a_bits[22:0];
        frac_b = b_bits[22:0];
        a_nan = (&exp_a_field) && (|frac_a);
        b_nan = (&exp_b_field) && (|frac_b);
        a_inf = (&exp_a_field) && !(|frac_a);
        b_inf = (&exp_b_field) && !(|frac_b);
        a_zero = !(|exp_a_field) && !(|frac_a);
        b_zero = !(|exp_b_field) && !(|frac_b);

        sig_a = {|exp_a_field, frac_a};
        sig_b = {|exp_b_field, frac_b};
        exp_a = (exp_a_field == 8'd0) ? 10'sd1 : $signed({2'b0,exp_a_field});
        exp_b = (exp_b_field == 8'd0) ? 10'sd1 : $signed({2'b0,exp_b_field});

        result_bits = 32'b0;
        result_sign = 1'b0;
        result_exp = 8'b0;
        result_frac = 23'b0;
        large_ext = 28'b0;
        small_raw_ext = 28'b0;
        small_ext = 28'b0;
        add_ext = 28'b0;
        diff_ext = 28'b0;
        work_norm_ext = 28'b0;
        work_ext = 28'b0;
        rounded_sig = 25'b0;
        round_inc = 1'b0;
        large_exp = 0;
        small_exp = 0;
        exp_norm = 0;
        exp_work = 0;
        exp_ovf = 0;
        shift_amount = 0;
        norm_shift = 0;

        if (a_nan || b_nan || (a_inf && b_inf && (sign_a != sign_b))) begin
            result_bits = CANONICAL_QNAN;
        end else if (a_inf) begin
            result_bits = {sign_a, 8'hff, 23'b0};
        end else if (b_inf) begin
            result_bits = {sign_b, 8'hff, 23'b0};
        end else if (a_zero && b_zero) begin
            // Under RNE, exact zero is negative only when both operands are -0.
            result_bits = {sign_a & sign_b, 31'b0};
        end else if (a_zero) begin
            result_bits = b_bits;
        end else if (b_zero) begin
            result_bits = a_bits;
        end else begin
            // Put the larger magnitude first; this also makes subtraction nonnegative.
            if ((exp_a > exp_b) || ((exp_a == exp_b) && (sig_a >= sig_b))) begin
                large_ext = {1'b0, sig_a, 3'b000};
                small_raw_ext = {1'b0, sig_b, 3'b000};
                large_exp = exp_a;
                small_exp = exp_b;
                result_sign = sign_a;
            end else begin
                large_ext = {1'b0, sig_b, 3'b000};
                small_raw_ext = {1'b0, sig_a, 3'b000};
                large_exp = exp_b;
                small_exp = exp_a;
                result_sign = sign_b;
            end

            shift_amount = large_exp - small_exp;
            small_ext = shift_right_jam(small_raw_ext, shift_amount);
            add_ext = large_ext + small_ext;
            diff_ext = large_ext - small_ext;

            if (sign_a == sign_b) begin
                if (add_ext[27]) begin
                    work_norm_ext = shift_right_jam(add_ext, 1);
                    exp_norm = large_exp + 1;
                end else begin
                    work_norm_ext = add_ext;
                    exp_norm = large_exp;
                end
            end else begin
                norm_shift = leading_zeros_27(diff_ext[26:0]);
                work_norm_ext = diff_ext << norm_shift;
                exp_norm = large_exp - $signed({5'b0,norm_shift});
            end

            if ((sign_a != sign_b) && (diff_ext == 28'd0)) begin
                result_bits = 32'b0; // exact nonzero cancellation is +0
            end else begin
                // Shift into the subnormal exponent range before rounding.
                if (exp_norm < 10'sd1) begin
                    work_ext = shift_right_jam(work_norm_ext, 10'sd1 - exp_norm);
                    exp_work = 10'sd1;
                end else begin
                    work_ext = work_norm_ext;
                    exp_work = exp_norm;
                end

                // Three low bits are guard, round, sticky. Ties go to even.
                round_inc = work_ext[2] && (work_ext[1] || work_ext[0] || work_ext[3]);
                rounded_sig = {1'b0, work_ext[26:3]} + {24'b0, round_inc};
                exp_ovf = exp_work + 1;

                if (rounded_sig[23] && (exp_work == 10'sd1)) begin
                    // This covers a subnormal rounding up to the least normal.
                    result_exp = 8'd1;
                    result_frac = rounded_sig[22:0];
                    result_bits = {result_sign, result_exp, result_frac};
                end else if (rounded_sig[24]) begin
                    if (exp_ovf > 10'sd254)
                        result_bits = {result_sign, 8'hff, 23'b0};
                    else begin
                        result_exp = exp_ovf[7:0];
                        result_bits = {result_sign, result_exp, 23'b0};
                    end
                end else if (exp_work > 10'sd254) begin
                    result_bits = {result_sign, 8'hff, 23'b0};
                end else if ((exp_work == 10'sd1) && !rounded_sig[23]) begin
                    result_bits = {result_sign, 8'b0, rounded_sig[22:0]};
                end else begin
                    result_exp = exp_work[7:0];
                    result_bits = {result_sign, result_exp, rounded_sig[22:0]};
                end
            end
        end
    end
endmodule
