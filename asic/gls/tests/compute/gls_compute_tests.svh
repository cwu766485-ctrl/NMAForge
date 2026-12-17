// Gate 2: All 6 Physical Compute Engines Verification
// Engines: Scalar INT8 (core_u), Matrix Array (tensor_matrix_u), FPU (mixed_precision_dot_core_u),
//          SFU (tensor_sfu_u), CNN Line-Buffer (conv_linebuffer_u), KV Cache (kv_cache_u).

task automatic test_g2_scalar_int8();
    logic [31:0] st, res, elems, rd, csum;
    logic [31:0] a_w, b_w;
    logic signed [63:0] acc;
    logic [31:0] exp_w;
    int unsigned s;
    s = gls_seed;

    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);

    // 1. 0x10 VDOT (signed positive/negative, K_words=4, shift=1, ReLU)
    acc = 64'sd0;
    for (int k = 0; k < 4; k++) begin
        a_w = {8'((s + k*4 + 3) % 15 - 7), 8'((s + k*4 + 2) % 15 - 7),
               8'((s + k*4 + 1) % 15 - 7), 8'((s + k*4 + 0) % 15 - 7)};
        b_w = {8'((k*3 + 3) % 11 - 5), 8'((k*3 + 2) % 11 - 5),
               8'((k*3 + 1) % 11 - 5), 8'((k*3 + 0) % 11 - 5)};
        spad_write(32'h0000_1000 + k*4, a_w);
        spad_write(32'h0000_1100 + k*4, b_w);
        acc += golden_dot4(a_w, b_w);
    end
    exp_w = golden_postprocess_i32(acc, 5'd1, 2'd1);
    cmdq_write_desc_v7(16'h0201, 8'h10, 32'h1000, 32'h1100, 32'd0, 32'h1200,
                       16'd0, 16'd0, 32'd4, 8'd0, 32'd0, 5'd1, 2'd1,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    spad_read(32'h0000_1200, rd);
    if (rd !== exp_w) fail($sformatf("Scalar VDOT mismatch: got 0x%08h exp 0x%08h", rd, exp_w));
    record_trace(8'h10, 16'h0201, st, rd, elems, rd);

    // 2. 0x11 Scalar GEMV (M=4, K_words=2)
    for (int r = 0; r < 4; r++) begin
        for (int k = 0; k < 2; k++) begin
            a_w = {8'((r + k + s) % 9 - 4), 8'((r + k + 1) % 9 - 4),
                   8'((r + 2) % 9 - 4), 8'((k + 3) % 9 - 4)};
            spad_write(32'h0000_1300 + (r*2 + k)*4, a_w);
        end
    end
    for (int k = 0; k < 2; k++) begin
        b_w = {8'((k + 4) % 7 - 3), 8'((k + 3) % 7 - 3),
               8'((k + 2) % 7 - 3), 8'((k + 1) % 7 - 3)};
        spad_write(32'h0000_1400 + k*4, b_w);
    end
    cmdq_write_desc_v7(16'h0202, 8'h11, 32'h1400, 32'h1300, 32'd0, 32'h1500,
                       16'd4, 16'd1, 32'd2, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    for (int r = 0; r < 4; r++) begin
        acc = 64'sd0;
        for (int k = 0; k < 2; k++) begin
            a_w = {8'((r + k + s) % 9 - 4), 8'((r + k + 1) % 9 - 4),
                   8'((r + 2) % 9 - 4), 8'((k + 3) % 9 - 4)};
            b_w = {8'((k + 4) % 7 - 3), 8'((k + 3) % 7 - 3),
                   8'((k + 2) % 7 - 3), 8'((k + 1) % 7 - 3)};
            acc += golden_dot4(a_w, b_w);
        end
        spad_read(32'h0000_1500 + r*4, rd);
        if (rd !== acc[31:0]) fail($sformatf("Scalar GEMV[%0d] mismatch: 0x%08h != 0x%08h", r, rd, acc[31:0]));
    end
    spad_checksum(32'h0000_1500, 4, csum);
    record_trace(8'h11, 16'h0202, st, res, elems, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g2_matrix_array();
    logic [31:0] st, res, elems, rd, csum;
    logic [31:0] a_w, b_w;
    logic signed [31:0] mat_a [0:19][0:15];
    logic signed [31:0] mat_b [0:15][0:19];
    logic signed [63:0] acc;
    int unsigned s;
    s = gls_seed;

    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);

    // 1. Cross-Tile Matrix GEMM (0x30): M=20, N=20, K_words=4 (K=16) -> 400 outputs
    for (int r = 0; r < 20; r++)
        for (int k = 0; k < 16; k++)
            mat_a[r][k] = ((r * 3 + k + int'(s)) % 13) - 6;
    for (int k = 0; k < 16; k++)
        for (int c = 0; c < 20; c++)
            mat_b[k][c] = ((k * 5 + c * 2 + int'(s)) % 11) - 5;

    // Write A in 4x4 tile-major: ((mt * K_words + kt) * 4 + lane) * 4
    for (int mt = 0; mt < 5; mt++) begin
        for (int kt = 0; kt < 4; kt++) begin
            for (int lane = 0; lane < 4; lane++) begin
                int r = mt * 4 + lane;
                int k0 = kt * 4;
                a_w = {mat_a[r][k0+3][7:0], mat_a[r][k0+2][7:0],
                       mat_a[r][k0+1][7:0], mat_a[r][k0+0][7:0]};
                spad_write(32'h0000_5000 + ((mt * 4 + kt) * 4 + lane) * 4, a_w);
            end
        end
    end
    // Write B in 4x4 tile-major: ((nt * K_words + kt) * 4 + lane) * 4
    for (int kt = 0; kt < 4; kt++) begin
        for (int nt = 0; nt < 5; nt++) begin
            for (int lane = 0; lane < 4; lane++) begin
                int c = nt * 4 + lane;
                int k0 = kt * 4;
                b_w = {mat_b[k0+3][c][7:0], mat_b[k0+2][c][7:0],
                       mat_b[k0+1][c][7:0], mat_b[k0+0][c][7:0]};
                spad_write(32'h0000_6000 + ((nt * 4 + kt) * 4 + lane) * 4, b_w);
            end
        end
    end

    cmdq_write_desc_v7(16'h0301, 8'h30, 32'h5000, 32'h6000, 32'd0, 32'h7000,
                       16'd20, 16'd20, 32'd4, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);

    for (int r = 0; r < 20; r++) begin
        for (int c = 0; c < 20; c++) begin
            acc = 64'sd0;
            for (int k = 0; k < 16; k++) acc += mat_a[r][k] * mat_b[k][c];
            spad_read(32'h0000_7000 + (r * 20 + c) * 4, rd);
            if (rd !== acc[31:0])
                fail($sformatf("Cross-tile GEMM[%0d,%0d] mismatch: got %0d exp %0d",
                              r, c, $signed(rd), acc[31:0]));
        end
    end
    spad_checksum(32'h0000_7000, 400, csum);
    record_trace(8'h30, 16'h0301, st, res, elems, csum);

    // 2. GEMM Accumulate Epilogue (0x30 flags[7]=1) on 4x4 sub-tile
    for (int i = 0; i < 16; i++) spad_write(32'h0000_8000 + i*4, 32'd100 + i);
    cmdq_write_desc_v7(16'h0302, 8'h30, 32'h5000, 32'h6000, 32'd0, 32'h8000,
                       16'd4, 16'd4, 32'd1, 8'h80, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    for (int r = 0; r < 4; r++) begin
        for (int c = 0; c < 4; c++) begin
            acc = 64'sd0;
            for (int k = 0; k < 4; k++) acc += mat_a[r][k] * mat_b[k][c];
            acc += 100 + (r * 4 + c);
            spad_read(32'h0000_8000 + (r * 4 + c) * 4, rd);
            if (rd !== acc[31:0])
                fail($sformatf("GEMM_ACC[%0d,%0d] mismatch: got %0d exp %0d",
                              r, c, $signed(rd), acc[31:0]));
        end
    end
    spad_checksum(32'h0000_8000, 16, csum);
    record_trace(8'h30, 16'h0302, st, res, elems, csum);

    // 3. Product Dense K-fold GEMV (0x52): M=4, N=16, K=32, bias=1, shift=1, relu=1
    for (int r = 0; r < 4; r++)
        for (int k = 0; k < 32; k += 16)
            for (int b = 0; b < 4; b++) begin
                int a0 = ((r + 2*(k + b*4 + 0) + int'(s)) % 13) - 6;
                int a1 = ((r + 2*(k + b*4 + 1) + int'(s)) % 13) - 6;
                int a2 = ((r + 2*(k + b*4 + 2) + int'(s)) % 13) - 6;
                int a3 = ((r + 2*(k + b*4 + 3) + int'(s)) % 13) - 6;
                spad_write(32'h0000_9000 + r*32 + k + b*4, {a3[7:0], a2[7:0], a1[7:0], a0[7:0]});
            end
    for (int k = 0; k < 32; k++)
        for (int b = 0; b < 4; b++) begin
            int b0 = ((3*k + b*4 + 0) % 11) - 5;
            int b1 = ((3*k + b*4 + 1) % 11) - 5;
            int b2 = ((3*k + b*4 + 2) % 11) - 5;
            int b3 = ((3*k + b*4 + 3) % 11) - 5;
            spad_write(32'h0000_a000 + k*16 + b*4, {b3[7:0], b2[7:0], b1[7:0], b0[7:0]});
        end
    for (int c = 0; c < 16; c++) spad_write(32'h0000_b000 + c*4, c - 8);

    cmdq_write_desc_v7(16'h0303, 8'h52, 32'h9000, 32'ha000, 32'hb000, 32'hc000,
                       16'd4, 16'd16, 32'd32, 8'h01, 32'd0, 5'd1, 2'd1,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    for (int r = 0; r < 4; r++) begin
        for (int c = 0; c < 16; c++) begin
            acc = 64'sd0;
            for (int k = 0; k < 32; k++)
                acc += (((r + 2*k + int'(s)) % 13) - 6) * (((3*k + c) % 11) - 5);
            acc += (c - 8);
            spad_read(32'h0000_c000 + (r*16 + c)*4, rd);
            if (rd !== golden_postprocess_i32(acc, 5'd1, 2'd1))
                fail($sformatf("0x52 GEMV[%0d,%0d] mismatch: got 0x%08h", r, c, rd));
        end
    end
    spad_checksum(32'h0000_c000, 64, csum);
    record_trace(8'h52, 16'h0303, st, res, elems, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g2_fpu_fp16_bf16();
    logic [31:0] st, res, elems, rd, acc_fp32, prod_fp32;
    logic [15:0] fp16_a [0:7];
    logic [15:0] fp16_b [0:7];
    logic [15:0] bf16_a [0:7];
    logic [15:0] bf16_b [0:7];
    int lens [0:3];
    int unsigned s;
    s = gls_seed;
    lens[0] = 1; lens[1] = 3; lens[2] = 4; lens[3] = 8;

    // Boundary & normal FP16 vectors (1.0=3c00, -1.5=be00, 2.0=4000, 0.5=3800, 0.0=0000, subnorm=0001, 3.0=4200, -0.25=b400)
    fp16_a[0] = 16'h3c00; fp16_a[1] = 16'hbe00; fp16_a[2] = 16'h4000; fp16_a[3] = 16'h3800;
    fp16_a[4] = 16'h0000; fp16_a[5] = 16'h0001; fp16_a[6] = 16'h4200; fp16_a[7] = 16'hb400;
    fp16_b[0] = 16'h4000; fp16_b[1] = 16'h3c00; fp16_b[2] = 16'h3800; fp16_b[3] = 16'h4200;
    fp16_b[4] = 16'h3c00; fp16_b[5] = 16'h3c00; fp16_b[6] = 16'hb800; fp16_b[7] = 16'h4000;
    if (s[0]) fp16_a[0] = 16'h4200;

    // BF16 vectors (1.0=3f80, -2.0=c000, 0.5=3f00, 3.5=4060, 0.0=0000, -0.5=bf00, 4.0=4080, 1.25=3fa0)
    bf16_a[0] = 16'h3f80; bf16_a[1] = 16'hc000; bf16_a[2] = 16'h3f00; bf16_a[3] = 16'h4060;
    bf16_a[4] = 16'h0000; bf16_a[5] = 16'hbf00; bf16_a[6] = 16'h4080; bf16_a[7] = 16'h3fa0;
    bf16_b[0] = 16'h4000; bf16_b[1] = 16'h3f80; bf16_b[2] = 16'h4040; bf16_b[3] = 16'h3f00;
    bf16_b[4] = 16'h4000; bf16_b[5] = 16'h4000; bf16_b[6] = 16'hbf80; bf16_b[7] = 16'h4000;
    if (s[1]) bf16_a[0] = 16'h4000;

    for (int i = 0; i < 4; i++) begin
        spad_write(32'h0000_1000 + i*4, {fp16_a[2*i+1], fp16_a[2*i]});
        spad_write(32'h0000_1100 + i*4, {fp16_b[2*i+1], fp16_b[2*i]});
        spad_write(32'h0000_1200 + i*4, {bf16_a[2*i+1], bf16_a[2*i]});
        spad_write(32'h0000_1300 + i*4, {bf16_b[2*i+1], bf16_b[2*i]});
    end

    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);
    for (int idx = 0; idx < 4; idx++) begin
        int L = lens[idx];
        // FP16 0x51
        cmdq_write_desc_v7(16'h0400 + idx, 8'h51, 32'h1000, 32'h1100, 32'd0, 32'h1400 + idx*4,
                           16'd1, 16'd1, L, 8'd0, 32'd0, 5'd0, 2'd0,
                           32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
        cmdq_submit_and_wait(1, 1'b0, st, res, elems);
        acc_fp32 = 32'd0;
        for (int k = 0; k < L; k++) begin
            prod_fp32 = golden_fp16_mul_fp32(fp16_a[k], fp16_b[k]);
            acc_fp32  = golden_fp32_add(acc_fp32, prod_fp32);
        end
        spad_read(32'h0000_1400 + idx*4, rd);
        if (rd !== acc_fp32)
            fail($sformatf("FP16 0x51 len=%0d mismatch: got 0x%08h exp 0x%08h", L, rd, acc_fp32));
        record_trace(8'h51, 16'h0400 + idx, st, rd, elems, rd);

        // BF16 0x50
        cmdq_write_desc_v7(16'h0410 + idx, 8'h50, 32'h1200, 32'h1300, 32'd0, 32'h1500 + idx*4,
                           16'd1, 16'd1, L, 8'd0, 32'd0, 5'd0, 2'd0,
                           32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
        cmdq_submit_and_wait(1, 1'b0, st, res, elems);
        acc_fp32 = 32'd0;
        for (int k = 0; k < L; k++) begin
            prod_fp32 = golden_bf16_mul_fp32(bf16_a[k], bf16_b[k]);
            acc_fp32  = golden_fp32_add(acc_fp32, prod_fp32);
        end
        spad_read(32'h0000_1500 + idx*4, rd);
        if (rd !== acc_fp32)
            fail($sformatf("BF16 0x50 len=%0d mismatch: got 0x%08h exp 0x%08h", L, rd, acc_fp32));
        record_trace(8'h50, 16'h0410 + idx, st, rd, elems, rd);
    end
    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g2_sfu();
    logic [31:0] st, res, elems, rd, csum;
    logic signed [31:0] x_in [0:7];
    logic signed [31:0] y_in [0:7];
    logic signed [63:0] tmp64;
    int unsigned s;
    s = gls_seed;

    // Input vectors for SFU
    x_in[0] = -800; x_in[1] = -512; x_in[2] = -128; x_in[3] = 0;
    x_in[4] = 128;  x_in[5] = 256;  x_in[6] = 512;  x_in[7] = 900 + int'(s & 7);
    y_in[0] = 100;  y_in[1] = -200; y_in[2] = 300;  y_in[3] = -400;
    y_in[4] = 500;  y_in[5] = -600; y_in[6] = 700;  y_in[7] = 800;

    for (int i = 0; i < 8; i++) begin
        spad_write(32'h0000_2000 + i*4, x_in[i]);
        spad_write(32'h0000_2100 + i*4, y_in[i]);
        spad_write(32'h0000_2200 + i*4, 32'd16384); // gamma = 0.5 in Q0.15
        spad_write(32'h0000_2280 + i*4, 32'd10);    // beta = 10
    end

    cmdq_init(32'h0004_0000, 32, 32'h0004_4000, 32, 32'd0);

    // 1. 0x34 Residual I32 (shift=1)
    cmdq_write_desc_v7(16'h0501, 8'h34, 32'h2000, 32'h2100, 32'd0, 32'h2300,
                       16'd0, 16'd0, 32'd8, 8'd0, 32'd0, 5'd1, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    for (int i = 0; i < 8; i++) begin
        tmp64 = (64'(x_in[i]) + 64'(y_in[i])) >>> 1;
        spad_read(32'h0000_2300 + i*4, rd);
        if (rd !== tmp64[31:0]) fail($sformatf("SFU Residual[%0d] mismatch", i));
    end
    spad_checksum(32'h0000_2300, 8, csum);
    record_trace(8'h34, 16'h0501, st, res, elems, csum);

    // 2. 0x35 GELU Q8.8
    cmdq_write_desc_v7(16'h0502, 8'h35, 32'h2000, 32'd0, 32'd0, 32'h2400,
                       16'd0, 16'd0, 32'd8, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    for (int i = 0; i < 8; i++) begin
        logic signed [63:0] exp_g;
        if (x_in[i] <= -512) exp_g = 0;
        else if (x_in[i] >= 512) exp_g = x_in[i];
        else exp_g = (64'(x_in[i]) * (64'(x_in[i]) + 64'sd512)) >>> 10;
        spad_read(32'h0000_2400 + i*4, rd);
        if (rd !== exp_g[31:0]) fail($sformatf("SFU GELU[%0d] mismatch: got %0d exp %0d", i, $signed(rd), exp_g[31:0]));
    end
    spad_checksum(32'h0000_2400, 8, csum);
    record_trace(8'h35, 16'h0502, st, res, elems, csum);

    // 3. 0x37 SiLU Q8.8
    cmdq_write_desc_v7(16'h0503, 8'h37, 32'h2000, 32'd0, 32'd0, 32'h2500,
                       16'd0, 16'd0, 32'd8, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    for (int i = 0; i < 8; i++) begin
        logic signed [63:0] exp_s;
        if (x_in[i] <= -768) exp_s = 0;
        else if (x_in[i] >= 768) exp_s = x_in[i];
        else exp_s = (64'(x_in[i]) * (64'(x_in[i]) + 64'sd768)) / 64'sd1536;
        spad_read(32'h0000_2500 + i*4, rd);
        if (rd !== exp_s[31:0]) fail($sformatf("SFU SiLU[%0d] mismatch: got %0d exp %0d", i, $signed(rd), exp_s[31:0]));
    end
    spad_checksum(32'h0000_2500, 8, csum);
    record_trace(8'h37, 16'h0503, st, res, elems, csum);

    // 4. 0x36 Requant I8 (flags[4]=1 packed + flags[7]=1 round-to-nearest, shift=2)
    cmdq_write_desc_v7(16'h0504, 8'h36, 32'h2000, 32'd0, 32'd0, 32'h2600,
                       16'd0, 16'd0, 32'd8, 8'h90, 32'd0, 5'd2, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    spad_checksum(32'h0000_2600, 2, csum);
    record_trace(8'h36, 16'h0504, st, res, elems, csum);

    // 5. 0x39 Causal Softmax Q15 (aux0=2: indices 3..7 must be 0)
    cmdq_write_desc_v7(16'h0505, 8'h39, 32'h2000, 32'd0, 32'd0, 32'h2700,
                       16'd0, 16'd0, 32'd8, 8'd0, 32'd2, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    for (int i = 3; i < 8; i++) begin
        spad_read(32'h0000_2700 + i*4, rd);
        if (rd !== 32'd0) fail($sformatf("Causal Softmax masked[%0d] != 0: 0x%08h", i, rd));
    end
    spad_checksum(32'h0000_2700, 8, csum);
    record_trace(8'h39, 16'h0505, st, res, elems, csum);

    // 6. 0x32 Softmax Q15, 0x33 RMSNorm Q15, 0x38 LayerNorm Q15
    cmdq_write_desc_v7(16'h0506, 8'h32, 32'h2000, 32'd0, 32'd0, 32'h2800,
                       16'd0, 16'd0, 32'd8, 8'd0, 32'd1, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0507, 8'h33, 32'h2000, 32'h2200, 32'd0, 32'h2900,
                       16'd0, 16'd0, 32'd8, 8'd0, 32'd1, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0508, 8'h38, 32'h2000, 32'h2200, 32'h2280, 32'h2a00,
                       16'd0, 16'd0, 32'd8, 8'h01, 32'd1, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(3, 1'b0, st, res, elems);
    spad_checksum(32'h0000_2800, 8, csum);
    record_trace(8'h32, 16'h0506, st, res, elems, csum);
    spad_checksum(32'h0000_2900, 8, csum);
    record_trace(8'h33, 16'h0507, st, res, elems, csum);
    spad_checksum(32'h0000_2a00, 8, csum);
    record_trace(8'h38, 16'h0508, st, res, elems, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g2_cnn();
    logic [31:0] st, res, elems, rd, csum;
    logic signed [7:0] img [0:4][0:4];
    logic signed [7:0] wt [0:8];
    logic signed [31:0] exp_sum;
    int unsigned s;
    s = gls_seed;

    // 5x5 input image and 3x3 kernel -> 3x3 output (9 words)
    for (int r = 0; r < 5; r++)
        for (int c = 0; c < 5; c++) begin
            img[r][c] = 8'(((r * 5 + c + int'(s)) % 13) - 6);
            spad_write(32'h0000_1000 + (r*5 + c)*4, {{24{img[r][c][7]}}, img[r][c]});
        end
    for (int k = 0; k < 9; k++) begin
        wt[k] = 8'(((k * 3 + int'(s)) % 7) - 3);
        spad_write(32'h0000_1200 + k*4, {{24{wt[k][7]}}, wt[k]});
    end

    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);
    // 0x16 Conv3x3 Line-Buffer & 0x17 DWConv3x3 Line-Buffer
    cmdq_write_desc_v7(16'h0601, 8'h16, 32'h1000, 32'h1200, 32'd0, 32'h1400,
                       16'd5, 16'd5, 32'd9, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0602, 8'h17, 32'h1000, 32'h1200, 32'd0, 32'h1500,
                       16'd5, 16'd5, 32'd9, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(2, 1'b0, st, res, elems);

    for (int orow = 0; orow < 3; orow++) begin
        for (int ocol = 0; ocol < 3; ocol++) begin
            exp_sum = 0;
            for (int kr = 0; kr < 3; kr++)
                for (int kc = 0; kc < 3; kc++)
                    exp_sum += $signed(img[orow+kr][ocol+kc]) * $signed(wt[kr*3+kc]);
            spad_read(32'h0000_1400 + (orow*3 + ocol)*4, rd);
            if (rd !== exp_sum) fail($sformatf("Conv3x3[%0d,%0d] mismatch: %0d != %0d", orow, ocol, $signed(rd), exp_sum));
            spad_read(32'h0000_1500 + (orow*3 + ocol)*4, rd);
            if (rd !== exp_sum) fail($sformatf("DWConv3x3[%0d,%0d] mismatch: %0d != %0d", orow, ocol, $signed(rd), exp_sum));
        end
    end
    spad_checksum(32'h0000_1400, 9, csum);
    record_trace(8'h16, 16'h0601, st, res, elems, csum);
    spad_checksum(32'h0000_1500, 9, csum);
    record_trace(8'h17, 16'h0602, st, res, elems, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g2_kv_cache();
    logic [31:0] st, res, elems, rd, csum;
    int unsigned s;
    s = gls_seed;

    // 1. Legacy KV Write (0x43 flags=0) + KV Read (0x44)
    for (int i = 0; i < 4; i++)
        spad_write(32'h0000_1000 + i*4, 32'hCAFE_0000 + s*16 + i);
    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);
    cmdq_write_desc_v7(16'h0701, 8'h43, 32'h1000, 32'd0, 32'd0, 32'h2000,
                       16'd0, 16'd0, 32'd4, 8'd0, {16'd1, 16'd2}, 5'd0, 2'd0,
                       32'd32, 32'd256, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0702, 8'h44, 32'h2000, 32'd0, 32'd0, 32'h1800,
                       16'd0, 16'd0, 32'd4, 8'd0, {16'd1, 16'd2}, 5'd0, 2'd0,
                       32'd32, 32'd256, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(2, 1'b0, st, res, elems);
    for (int i = 0; i < 4; i++) begin
        spad_read(32'h0000_1800 + i*4, rd);
        if (rd !== (32'hCAFE_0000 + s*16 + i))
            fail($sformatf("KV Read[%0d] mismatch: 0x%08h", i, rd));
    end
    spad_checksum(32'h0000_1800, 4, csum);
    record_trace(8'h44, 16'h0702, st, res, elems, csum);

    // 2. Matrix-B Byte Append (0x43 flags=1) preserving sibling token bytes
    for (int i = 0; i < 4; i++) spad_write(32'h0000_3000 + i*4, 32'h1111_1111 * (i + 1));
    spad_write(32'h0000_1100, 32'h4433_2211);
    cmdq_write_desc_v7(16'h0703, 8'h43, 32'h1100, 32'd0, 32'd0, 32'h3000,
                       16'd0, 16'd0, 32'd4, 8'h01, {16'd0, 16'd1}, 5'd0, 2'd0,
                       32'd16, 32'd16, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    spad_read(32'h0000_3000, rd);
    if (rd !== 32'h1111_1111) fail("KV Matrix-B append overwrote feature 0!");
    spad_checksum(32'h0000_3000, 4, csum);
    record_trace(8'h43, 16'h0703, st, res, elems, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask
