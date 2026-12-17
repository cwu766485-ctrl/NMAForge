// Gate 5: Constrained Random GLS (Mixed Ops, AXI Stress, ICG Idle Windows, Fault & Reset Recovery)
// Deterministic per +GLS_SEED=<n> so RTL reference and GLS netlist produce bit-exact traces,
// with independent architectural golden verification on every single randomized transaction.

function automatic [31:0] prng_next(inout [31:0] state);
    state = state ^ (state << 13);
    state = state ^ (state >> 17);
    state = state ^ (state << 5);
    if (state == 32'd0) state = 32'h9e37_79b9;
    return state;
endfunction

task automatic test_g5_random_mixed();
    logic [31:0] rng, st, res, elems, rd, csum;
    logic [31:0] a_w, b_w, exp_fp, prod_fp;
    logic signed [63:0] acc;
    logic [15:0] fp16_pool [0:3];
    logic [15:0] bf16_pool [0:3];
    int unsigned n_ops, op_pick;
    rng = (gls_seed == 0) ? 32'h1234_5678 : (gls_seed * 32'h9e37_79b9);

    fp16_pool[0] = 16'h3c00; fp16_pool[1] = 16'hbe00; fp16_pool[2] = 16'h4000; fp16_pool[3] = 16'h3800;
    bf16_pool[0] = 16'h3f80; bf16_pool[1] = 16'hc000; bf16_pool[2] = 16'h4000; bf16_pool[3] = 16'h3f00;

    // Randomize AXI4 backpressure & OOO mode
    config_axi_stress(int'(rng[1:0] & 2'd1), int'(rng[3:2] & 2'd1),
                      int'(rng[5:4] & 2'd1), int'(rng[7:6] & 2'd1), int'(rng[8]));

    // Seed SPAD and DDR regions
    for (int i = 0; i < 64; i++) begin
        logic [31:0] v = prng_next(rng);
        mem_u.mem[2048 + i] = v;
        spad_write(32'h0000_1000 + i*4, {8'(v[31:24] % 9), 8'(v[23:16] % 9),
                                          8'(v[15:8] % 9), 8'(v[7:0] % 9)});
        spad_write(32'h0000_1200 + i*4, {8'(v[27:24] % 5 - 2), 8'(v[19:16] % 5 - 2),
                                          8'(v[11:8] % 5 - 2), 8'(v[3:0] % 5 - 2)});
        spad_write(32'h0000_1400 + i*4, {fp16_pool[v[3:2]], fp16_pool[v[1:0]]});
        spad_write(32'h0000_1600 + i*4, {bf16_pool[v[7:6]], bf16_pool[v[5:4]]});
        spad_write(32'h0000_1800 + i*4, $signed(v[9:0]) - 512);
    end

    cmdq_init(32'h0004_0000, 32, 32'h0004_4000, 32, 32'd0);
    n_ops = 6 + (prng_next(rng) % 5); // 6..10 randomized ops

    for (int unsigned step = 0; step < n_ops; step++) begin
        logic [31:0] rval = prng_next(rng);
        op_pick = rval % 8;
        case (op_pick)
            0: begin // 0x10 Scalar VDOT + independent golden check
                int kw = 1 + (rval[9:8]);
                cmdq_write_desc_v7(16'h1000 + step, 8'h10, 32'h1000, 32'h1200, 32'd0, 32'h3000,
                                   16'd0, 16'd0, kw, 8'd0, 32'd0, rval[12:10], rval[14:13] % 3,
                                   32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
                cmdq_submit_and_wait(1, 1'b0, st, res, elems);
                acc = 64'sd0;
                for (int k = 0; k < kw; k++) begin
                    spad_read(32'h0000_1000 + k*4, a_w);
                    spad_read(32'h0000_1200 + k*4, b_w);
                    acc += golden_dot4(a_w, b_w);
                end
                spad_read(32'h0000_3000, rd);
                if (rd !== golden_postprocess_i32(acc, rval[12:10], rval[14:13] % 3))
                    fail($sformatf("Rand VDOT step=%0d mismatch: 0x%08h", step, rd));
                record_trace(8'h10, 16'h1000 + step, st, rd, elems, rd);
            end
            1: begin // 0x30 Matrix 4x4 or 8x8 GEMM + independent golden check
                int sz = rval[8] ? 8 : 4;
                int kw = 1 + rval[9];
                int nt_cnt = sz / 4;
                cmdq_write_desc_v7(16'h1000 + step, 8'h30, 32'h1000, 32'h1200, 32'd0, 32'h3200,
                                   sz, sz, kw, 8'd0, 32'd0, rval[11:10], 2'd0,
                                   32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
                cmdq_submit_and_wait(1, 1'b0, st, res, elems);
                for (int r = 0; r < sz; r++) begin
                    for (int c = 0; c < sz; c++) begin
                        acc = 64'sd0;
                        for (int kt = 0; kt < kw; kt++) begin
                            spad_read(32'h0000_1000 + (((r/4)*kw + kt)*4 + (r%4))*4, a_w);
                            spad_read(32'h0000_1200 + (((c/4)*kw + kt)*4 + (c%4))*4, b_w);
                            acc += golden_dot4(a_w, b_w);
                        end
                        spad_read(32'h0000_3200 + (r*sz + c)*4, rd);
                        if (rd !== golden_postprocess_i32(acc, rval[11:10], 2'd0))
                            fail($sformatf("Rand GEMM[%0d,%0d] step=%0d mismatch: 0x%08h", r, c, step, rd));
                    end
                end
                spad_checksum(32'h0000_3200, sz * sz, csum);
                record_trace(8'h30, 16'h1000 + step, st, res, elems, csum);
            end
            2: begin // 0x51 FP16 Dot + independent golden check
                int len = 1 + (rval[10:8]);
                cmdq_write_desc_v7(16'h1000 + step, 8'h51, 32'h1400, 32'h1400, 32'd0, 32'h3400,
                                   16'd1, 16'd1, len, 8'd0, 32'd0, 5'd0, 2'd0,
                                   32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
                cmdq_submit_and_wait(1, 1'b0, st, res, elems);
                exp_fp = 32'd0;
                for (int k = 0; k < len; k++) begin
                    spad_read(32'h0000_1400 + (k/2)*4, a_w);
                    prod_fp = golden_fp16_mul_fp32(k[0] ? a_w[31:16] : a_w[15:0],
                                                   k[0] ? a_w[31:16] : a_w[15:0]);
                    exp_fp = golden_fp32_add(exp_fp, prod_fp);
                end
                spad_read(32'h0000_3400, rd);
                if (rd !== exp_fp)
                    fail($sformatf("Rand FP16 step=%0d mismatch: 0x%08h != 0x%08h", step, rd, exp_fp));
                record_trace(8'h51, 16'h1000 + step, st, rd, elems, rd);
            end
            3: begin // 0x50 BF16 Dot + independent golden check
                int len = 1 + (rval[10:8]);
                cmdq_write_desc_v7(16'h1000 + step, 8'h50, 32'h1600, 32'h1600, 32'd0, 32'h3500,
                                   16'd1, 16'd1, len, 8'd0, 32'd0, 5'd0, 2'd0,
                                   32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
                cmdq_submit_and_wait(1, 1'b0, st, res, elems);
                exp_fp = 32'd0;
                for (int k = 0; k < len; k++) begin
                    spad_read(32'h0000_1600 + (k/2)*4, a_w);
                    prod_fp = golden_bf16_mul_fp32(k[0] ? a_w[31:16] : a_w[15:0],
                                                   k[0] ? a_w[31:16] : a_w[15:0]);
                    exp_fp = golden_fp32_add(exp_fp, prod_fp);
                end
                spad_read(32'h0000_3500, rd);
                if (rd !== exp_fp)
                    fail($sformatf("Rand BF16 step=%0d mismatch: 0x%08h != 0x%08h", step, rd, exp_fp));
                record_trace(8'h50, 16'h1000 + step, st, rd, elems, rd);
            end
            4: begin // 0x35 GELU or 0x37 SiLU + independent golden check
                logic [7:0] sop = rval[8] ? 8'h35 : 8'h37;
                int len = 4 + (rval[10:9] * 4);
                cmdq_write_desc_v7(16'h1000 + step, sop, 32'h1800, 32'd0, 32'd0, 32'h3600,
                                   16'd0, 16'd0, len, 8'd0, 32'd0, 5'd0, 2'd0,
                                   32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
                cmdq_submit_and_wait(1, 1'b0, st, res, elems);
                for (int i = 0; i < len; i++) begin
                    logic signed [31:0] xv;
                    logic signed [63:0] exp_s;
                    spad_read(32'h0000_1800 + i*4, xv);
                    if (sop == 8'h35) begin
                        if (xv <= -512) exp_s = 0;
                        else if (xv >= 512) exp_s = xv;
                        else exp_s = (64'(xv) * (64'(xv) + 64'sd512)) >>> 10;
                    end else begin
                        if (xv <= -768) exp_s = 0;
                        else if (xv >= 768) exp_s = xv;
                        else exp_s = (64'(xv) * (64'(xv) + 64'sd768)) / 64'sd1536;
                    end
                    spad_read(32'h0000_3600 + i*4, rd);
                    if (rd !== exp_s[31:0])
                        fail($sformatf("Rand SFU op=0x%02x[%0d] mismatch: %0d != %0d",
                                      sop, i, $signed(rd), exp_s[31:0]));
                end
                spad_checksum(32'h0000_3600, len, csum);
                record_trace(sop, 16'h1000 + step, st, res, elems, csum);
            end
            5: begin // 0x16 Conv3x3 Line-Buffer + independent golden check
                int h = 4 + rval[8];
                int w = 4 + rval[9];
                cmdq_write_desc_v7(16'h1000 + step, 8'h16, 32'h1800, 32'h1000, 32'd0, 32'h3700,
                                   h, w, (h - 2)*(w - 2), 8'd0, 32'd0, 5'd0, 2'd0,
                                   32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
                cmdq_submit_and_wait(1, 1'b0, st, res, elems);
                for (int orow = 0; orow < h - 2; orow++) begin
                    for (int ocol = 0; ocol < w - 2; ocol++) begin
                        logic signed [31:0] conv_acc = 0;
                        for (int kr = 0; kr < 3; kr++) begin
                            for (int kc = 0; kc < 3; kc++) begin
                                logic [31:0] pw, ww;
                                logic signed [7:0] pb, wb;
                                spad_read(32'h0000_1800 + ((orow+kr)*w + (ocol+kc))*4, pw);
                                spad_read(32'h0000_1000 + (kr*3 + kc)*4, ww);
                                pb = pw[7:0]; wb = ww[7:0];
                                conv_acc += $signed(pb) * $signed(wb);
                            end
                        end
                        spad_read(32'h0000_3700 + (orow*(w - 2) + ocol)*4, rd);
                        if (rd !== conv_acc)
                            fail($sformatf("Rand Conv3x3[%0d,%0d] mismatch: %0d != %0d",
                                          orow, ocol, $signed(rd), conv_acc));
                    end
                end
                spad_checksum(32'h0000_3700, (h - 2)*(w - 2), csum);
                record_trace(8'h16, 16'h1000 + step, st, res, elems, csum);
            end
            6: begin // 0x43 KV Write + independent readback check
                int hd = int'(rval[9:8]);
                cmdq_write_desc_v7(16'h1000 + step, 8'h43, 32'h1800, 32'd0, 32'd0, 32'h3800,
                                   16'd0, 16'd0, 32'd4, 8'd0, {14'd0, rval[9:8], 16'd0}, 5'd0, 2'd0,
                                   32'd16, 32'd64, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
                cmdq_submit_and_wait(1, 1'b0, st, res, elems);
                for (int i = 0; i < 4; i++) begin
                    spad_read(32'h0000_1800 + i*4, a_w);
                    spad_read(32'h0000_3800 + hd * 64 + i*4, rd);
                    if (rd !== a_w)
                        fail($sformatf("Rand KV[%0d] mismatch: 0x%08h != 0x%08h", i, rd, a_w));
                end
                spad_checksum(32'h0000_3800 + hd * 64, 4, csum);
                record_trace(8'h43, 16'h1000 + step, st, res, elems, csum);
            end
            default: begin // 0x60 Queued DMA Load + independent DDR check
                int words = 4 + (rval[9:8] * 4);
                cmdq_write_desc_v7(16'h1000 + step, 8'h60, 32'h2000, 32'd0, 32'd0, 32'h3a00,
                                   16'd0, 16'd0, words, 8'h00, 32'd0, 5'd0, 2'd0,
                                   32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
                cmdq_submit_and_wait(1, 1'b0, st, res, elems);
                for (int i = 0; i < words; i++) begin
                    spad_read(32'h0000_3a00 + i*4, rd);
                    if (rd !== mem_u.mem[2048 + i])
                        fail($sformatf("Rand QDMA[%0d] mismatch: 0x%08h != 0x%08h",
                                      i, rd, mem_u.mem[2048 + i]));
                end
                spad_checksum(32'h0000_3a00, words, csum);
                record_trace(8'h60, 16'h1000 + step, st, res, elems, csum);
            end
        endcase

        // Randomized ICG idle window every few ops
        if (rval[15]) repeat (40 + int'(rval[21:16])) @(posedge aclk);
    end

    config_axi_stress(0, 0, 0, 0, 0);
    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g5_random_reset_fault();
    logic [31:0] rng, st, res, elems, rd, csum;
    rng = (gls_seed == 0) ? 32'h8765_4321 : (gls_seed * 32'h85eb_ca6b);

    for (int i = 0; i < 16; i++) begin
        spad_write(32'h0000_1000 + i*4, 32'h0101_0101);
        spad_write(32'h0000_1100 + i*4, 32'h0202_0202);
    end

    // 1. Legal Matrix op, then illegal opcode / disabled CNM fault check
    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);
    cmdq_write_desc_v7(16'h2001, 8'h30, 32'h1000, 32'h1100, 32'd0, 32'h2000,
                       16'd4, 16'd4, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h2002, (rng[0] ? 8'h21 : 8'hff), 32'h1000, 32'h1100, 32'd0, 32'h2100,
                       16'd4, 16'd1, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(2, 1'b1, st, res, elems);
    if (st[7:4] == 4'd0) fail("Expected fault completion on illegal/disabled opcode");
    record_trace(8'hff, 16'h2002, st, res, elems, 32'd0);

    // 2. Randomized hard reset recovery
    hard_reset(10 + int'(rng[3:0]));
    axil_read(REG_VERSION, rd);
    if (rd !== EXPECTED_VERSION) fail("Random reset recovery REG_VERSION mismatch");
    spad_write(32'h0000_1000, 32'h0403_0201);
    spad_write(32'h0000_1100, 32'h0101_0101);
    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);
    cmdq_write_desc_v7(16'h2003, 8'h10, 32'h1000, 32'h1100, 32'd0, 32'h2200,
                       16'd0, 16'd0, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    spad_read(32'h0000_2200, rd);
    if (rd !== 32'd10) fail($sformatf("Random post-reset VDOT mismatch: %0d != 10", rd));
    spad_checksum(32'h0000_2200, 1, csum);
    record_trace(8'h10, 16'h2003, st, rd, elems, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask
