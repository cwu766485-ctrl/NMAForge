// Gate 3: Clock Gating (ICG) Lifecycle Verification
// Gate 4: Full-NPU System-Level Integration (DMA Backpressure, Bank Conflict, Mid-Compute Reset, Subgraphs)

task automatic test_g3_icg_lifecycle();
    logic [31:0] st, res, elems, rd, csum;
    int unsigned s;
    s = gls_seed;

    // 1. Idle -> Sleep across all 6 compute engines
    repeat (120 + (s % 40)) @(posedge aclk);
`ifdef GLS_BIND_ICG
    if (icg_matrix_ctrl.sleep_cycles == 0 || icg_scalar_int8.sleep_cycles == 0 ||
        icg_fpu_dot.sleep_cycles == 0 || icg_sfu.sleep_cycles == 0 ||
        icg_cnn_lb.sleep_cycles == 0 || icg_kv_cache.sleep_cycles == 0)
        fail("Gate 3 Idle->Sleep: one or more compute engines failed to gate clock during idle");
`endif

    // Prepare operands for all 6 engines
    spad_write(32'h0000_1000, 32'h0403_0201); // Scalar & FPU
    spad_write(32'h0000_1004, 32'h0101_0101);
    spad_write(32'h0000_1100, {16'h4000, 16'h3c00}); // FP16 [1.0, 2.0]
    spad_write(32'h0000_1104, {16'h3c00, 16'h4000}); // FP16 [2.0, 1.0]
    for (int i = 0; i < 4; i++) begin
        spad_write(32'h0000_1200 + i*4, 32'h0000_0001 << (i*8)); // Matrix A diag
        spad_write(32'h0000_1300 + i*4, 32'h0101_0101);          // Matrix B ones
        spad_write(32'h0000_1400 + i*4, 32'd100 * (i + 1));      // SFU input
        spad_write(32'h0000_1500 + i*4, 32'hdead_0000 + i);      // KV src
    end
    spad_write(32'h0000_1200, 32'h0000_0001);
    spad_write(32'h0000_1204, 32'h0000_0200);
    spad_write(32'h0000_1208, 32'h0003_0000);
    spad_write(32'h0000_120c, 32'h0400_0000);
    for (int i = 0; i < 9; i++) begin
        spad_write(32'h0000_1600 + i*4, 32'd1); // CNN 3x3 image
        spad_write(32'h0000_1700 + i*4, 32'd1); // CNN weights
    end

    // 2. Sleep -> Wakeup (multi-engine concurrent launch) & Active -> Idle
    cmdq_init(32'h0004_0000, 32, 32'h0004_4000, 32, 32'd0);
    cmdq_write_desc_v7(16'h0801, 8'h10, 32'h1000, 32'h1004, 32'd0, 32'h2000,
                       16'd0, 16'd0, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0802, 8'h30, 32'h1200, 32'h1300, 32'd0, 32'h2100,
                       16'd4, 16'd4, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0803, 8'h51, 32'h1100, 32'h1104, 32'd0, 32'h2200,
                       16'd1, 16'd1, 32'd2, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0804, 8'h35, 32'h1400, 32'd0, 32'd0, 32'h2300,
                       16'd0, 16'd0, 32'd4, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0805, 8'h16, 32'h1600, 32'h1700, 32'd0, 32'h2400,
                       16'd3, 16'd3, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0806, 8'h43, 32'h1500, 32'd0, 32'd0, 32'h2500,
                       16'd0, 16'd0, 32'd4, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd16, 32'd64, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(6, 1'b0, st, res, elems);

    // 3. Active -> Idle window
    repeat (100) @(posedge aclk);
`ifdef GLS_BIND_ICG
    if (icg_matrix_ctrl.sleep_to_wake_edges == 0 || icg_scalar_int8.sleep_to_wake_edges == 0 ||
        icg_fpu_dot.sleep_to_wake_edges == 0 || icg_sfu.sleep_to_wake_edges == 0 ||
        icg_cnn_lb.sleep_to_wake_edges == 0 || icg_kv_cache.sleep_to_wake_edges == 0)
        fail("Gate 3 Sleep->Wakeup: one or more compute engines failed to wake up");
    if (icg_matrix_ctrl.wake_to_sleep_edges == 0 || icg_scalar_int8.wake_to_sleep_edges == 0 ||
        icg_fpu_dot.wake_to_sleep_edges == 0 || icg_sfu.wake_to_sleep_edges == 0 ||
        icg_cnn_lb.wake_to_sleep_edges == 0 || icg_kv_cache.wake_to_sleep_edges == 0)
        fail("Gate 3 Active->Idle: one or more compute engines failed to re-gate");
    if (icg_matrix_ctrl.te_high_cycles != 0 || icg_scalar_int8.te_high_cycles != 0)
        fail("Gate 3 TE audit: unexpected TE!=0 in functional mode");
`endif

    // 4. Consecutive jobs (8 back-to-back Scalar/Matrix jobs)
    for (int j = 0; j < 8; j++) begin
        cmdq_write_desc_v7(16'h0810 + j, (j[0] ? 8'h30 : 8'h10),
                           (j[0] ? 32'h1200 : 32'h1000),
                           (j[0] ? 32'h1300 : 32'h1004),
                           32'd0, 32'h2800 + j*64,
                           (j[0] ? 16'd4 : 16'd0), (j[0] ? 16'd4 : 16'd0),
                           32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                           32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    end
    cmdq_submit_and_wait(8, 1'b0, st, res, elems);
    spad_read(32'h0000_2800, rd);
    if (rd !== 32'd10) fail($sformatf("Gate 3 consecutive VDOT mismatch: %0d", rd));
    spad_read(32'h0000_2840 + 3*16, rd);
    if (rd !== 32'd4) fail($sformatf("Gate 3 consecutive Matrix mismatch: %0d", rd));

    // 5. Sleep During Reset -> immediate post-reset wakeup compute
    repeat (100) @(posedge aclk);
    hard_reset(12);
    axil_read(REG_VERSION, rd);
    if (rd !== EXPECTED_VERSION) fail("Gate 3 Sleep-During-Reset REG_VERSION mismatch");
    spad_write(32'h0000_1000, 32'h0403_0201);
    spad_write(32'h0000_1004, 32'h0202_0202);
    run_direct_cmd(8'h10, 32'h0000_1000, 32'h0000_1004, 32'h0000_2900,
                   32'd1, 32'd0, 32'd0, 32'd1, 32'd0, 32'd0, 32'd0, res, st);
    spad_read(32'h0000_2900, rd);
    if (rd !== 32'd20) fail("Gate 3 post-sleep-reset VDOT mismatch");
    spad_checksum(32'h0000_2900, 1, csum);
    record_trace(8'h10, 16'h08ff, st, rd, 32'd1, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g4_e2e_dma_backpressure();
    logic [31:0] st, res, elems, csum;
    int unsigned s;
    s = gls_seed;

    config_axi_stress(2, 2, 2, 2, 1);

    // Populate DDR: 4x4 A at 0x0000, 4x4 B at 0x0040
    mem_u.mem[0] = 32'h0000_0001; mem_u.mem[1] = 32'h0000_0200;
    mem_u.mem[2] = 32'h0003_0000; mem_u.mem[3] = 32'h0400_0000;
    for (int i = 0; i < 4; i++) mem_u.mem[16 + i] = 32'h0101_0101 + ((s & 1) ? 32'h0101_0101 : 32'd0);

    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'h2); // event-on-complete
    // Queued DMA load A (sig=1), load B (sig=2), Matrix GEMM (wait=3, sig=4), SFU Requant (wait=4, sig=8), DMA store (wait=8)
    cmdq_write_desc_v7(16'h0901, 8'h60, 32'h0000, 32'h0000, 32'd0, 32'h1000,
                       16'd0, 16'd0, 32'd4, 8'h00, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd1, 16'd0);
    cmdq_write_desc_v7(16'h0902, 8'h60, 32'h0040, 32'h0000, 32'd0, 32'h1100,
                       16'd0, 16'd0, 32'd4, 8'h00, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd2, 16'd0);
    cmdq_write_desc_v7(16'h0903, 8'h30, 32'h1000, 32'h1100, 32'd0, 32'h1200,
                       16'd4, 16'd4, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd3, 16'd4, 16'd0);
    cmdq_write_desc_v7(16'h0904, 8'h36, 32'h1200, 32'd0, 32'd0, 32'h1300,
                       16'd0, 16'd0, 32'd16, 8'h10, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd4, 16'd8, 16'd0);
    cmdq_write_desc_v7(16'h0905, 8'h60, 32'h0400, 32'h0000, 32'd0, 32'h1300,
                       16'd0, 16'd0, 32'd4, 8'h01, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd8, 16'd0, 16'd0);
    cmdq_submit_and_wait(5, 1'b0, st, res, elems);

    for (int r = 0; r < 4; r++) begin
        logic [7:0] exp_b = (s & 1) ? 8'((r + 1) * 2) : 8'(r + 1);
        logic [31:0] exp_w = {4{exp_b}};
        if (mem_u.mem[256 + r] !== exp_w)
            fail($sformatf("E2E DMA store[%0d] mismatch: 0x%08h != 0x%08h", r, mem_u.mem[256 + r], exp_w));
    end
    spad_checksum(32'h0000_1300, 4, csum);
    record_trace(8'h60, 16'h0905, st, res, elems, csum);

    config_axi_stress(0, 0, 0, 0, 0);
    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g4_multi_engine_bank_conflict();
    logic [31:0] st, res, elems, rd, csum;
    int unsigned s;
    logic [31:0] vdot_exp;
    s = gls_seed;
    // Place inputs/outputs across all 4 banks simultaneously for 6 concurrent engines + 0x60 DMA
    for (int i = 0; i < 16; i++) begin
        mem_u.mem[512 + i] = 32'h0101_0101 + i + s;
        spad_write(32'h0000_1000 + i*4, (s[0] ? 32'h0202_0202 : 32'h0101_0101));
        spad_write(32'h0000_1100 + i*4, 32'h0202_0202);
        spad_write(32'h0000_1200 + i*4, 32'd10 + i + (s & 7));
        spad_write(32'h0000_1300 + i*4, {16'h3c00, 16'h3c00});
    end

    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);
    // Launch 7 independent engines simultaneously (no wait masks -> maximum arbiter contention)
    cmdq_write_desc_v7(16'h0a01, 8'h60, 32'h0800, 32'd0, 32'd0, 32'h2000,
                       16'd0, 16'd0, 32'd16, 8'h00, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0a02, 8'h30, 32'h1000, 32'h1100, 32'd0, 32'h2100,
                       16'd4, 16'd4, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0a03, 8'h10, 32'h1000, 32'h1100, 32'd0, 32'h2200,
                       16'd0, 16'd0, 32'd4, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0a04, 8'h51, 32'h1300, 32'h1300, 32'd0, 32'h2300,
                       16'd1, 16'd1, 32'd4, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0a05, 8'h34, 32'h1200, 32'h1200, 32'd0, 32'h2400,
                       16'd0, 16'd0, 32'd8, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0a06, 8'h16, 32'h1200, 32'h1000, 32'd0, 32'h2500,
                       16'd4, 16'd4, 32'd4, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_write_desc_v7(16'h0a07, 8'h43, 32'h1200, 32'd0, 32'd0, 32'h2600,
                       16'd0, 16'd0, 32'd4, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd16, 32'd64, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(7, 1'b0, st, res, elems);

    vdot_exp = s[0] ? 32'd64 : 32'd32;
    spad_read(32'h0000_2200, rd);
    if (rd !== vdot_exp) fail($sformatf("Bank-conflict VDOT mismatch: %0d != %0d", rd, vdot_exp));
    spad_read(32'h0000_2300, rd);
    if (rd !== 32'h4080_0000) fail($sformatf("Bank-conflict FP16 mismatch: 0x%08h != 0x40800000", rd));
    spad_checksum(32'h0000_2100, 16, csum);
    record_trace(8'h30, 16'h0a02, st, res, elems, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g4_mid_compute_reset();
    logic [31:0] rd, st, res, elems, csum;
    int unsigned s;
    s = gls_seed;
    for (int i = 0; i < 64; i++) begin
        spad_write(32'h0000_1000 + i*4, 32'h0101_0101);
        spad_write(32'h0000_1200 + i*4, 32'h0101_0101);
    end

    // Launch a 16x16xK16 Matrix GEMM and assert hard reset mid-compute
    axil_write(REG_STATUS, 32'h0000_0006);
    axil_write(REG_OP_MODE, 32'h0000_0030);
    axil_write(REG_SRC0_BASE, 32'h0000_1000);
    axil_write(REG_SRC1_BASE, 32'h0000_1200);
    axil_write(REG_DST_BASE, 32'h0000_3000);
    axil_write(REG_LENGTH, 32'd4);
    axil_write(REG_M_SIZE, 32'd16);
    axil_write(REG_N_SIZE, 32'd16);
    axil_write(REG_K_WORDS, 32'd4);
    axil_write(REG_QUANT_ACT, 32'd0);
    axil_write(REG_CTRL, 32'd1);

    repeat (20 + (s % 15)) @(posedge aclk);
    hard_reset(12 + (s % 8));

    // Post-reset recovery verification
    axil_read(REG_VERSION, rd);
    if (rd !== EXPECTED_VERSION) fail("Mid-compute reset REG_VERSION mismatch");
    spad_write(32'h0000_1000, 32'h0403_0201);
    spad_write(32'h0000_1004, 32'h0101_0101);
    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);
    cmdq_write_desc_v7(16'h0b01, 8'h10, 32'h1000, 32'h1004, 32'd0, 32'h2000,
                       16'd0, 16'd0, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b0, st, res, elems);
    spad_read(32'h0000_2000, rd);
    if (rd !== 32'd10) fail($sformatf("Post-mid-reset VDOT mismatch: %0d != 10", rd));
    spad_checksum(32'h0000_2000, 1, csum);
    record_trace(8'h10, 16'h0b01, st, rd, elems, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g4_gpt2_vision_subgraphs();
    logic [31:0] st, res, elems, csum;
    int unsigned s;
    s = gls_seed;
    // 1. Representative Tiny GPT-2 Subgraph:
    //    DMA load -> 0x30 QK^T GEMM -> 0x43 KV Write -> 0x39 Causal Softmax -> 0x34 Residual -> 0x33 RMSNorm -> 0x35 GELU -> 0x36 Requant -> DMA store
    for (int i = 0; i < 16; i++) begin
        mem_u.mem[1024 + i] = 32'h0101_0101 + (((i + s) & 3) << 8);
        mem_u.mem[1040 + i] = 32'h0101_0101;
        spad_write(32'h0000_3400 + i*4, 32'd16384); // RMSNorm gamma = 0.5
    end
    cmdq_init(32'h0004_0000, 32, 32'h0004_4000, 32, 32'h2);
    cmdq_write_desc_v7(16'h0c01, 8'h60, 32'h1000, 32'd0, 32'd0, 32'h3000,
                       16'd0, 16'd0, 32'd16, 8'h00, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd1, 16'd0);
    cmdq_write_desc_v7(16'h0c02, 8'h60, 32'h1040, 32'd0, 32'd0, 32'h3100,
                       16'd0, 16'd0, 32'd16, 8'h00, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd2, 16'd0);
    cmdq_write_desc_v7(16'h0c03, 8'h30, 32'h3000, 32'h3100, 32'd0, 32'h3200,
                       16'd4, 16'd4, 32'd1, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd3, 16'd4, 16'd0);
    cmdq_write_desc_v7(16'h0c04, 8'h43, 32'h3200, 32'd0, 32'd0, 32'h3300,
                       16'd0, 16'd0, 32'd4, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd16, 32'd64, 32'd0, 16'd0, 16'd0, 16'd4, 16'd8, 16'd0);
    cmdq_write_desc_v7(16'h0c05, 8'h39, 32'h3200, 32'd0, 32'd0, 32'h3500,
                       16'd0, 16'd0, 32'd16, 8'd0, 32'd3, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd4, 16'd16, 16'd0);
    cmdq_write_desc_v7(16'h0c06, 8'h33, 32'h3500, 32'h3400, 32'd0, 32'h3600,
                       16'd0, 16'd0, 32'd16, 8'd0, 32'd1, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd16, 16'd32, 16'd0);
    cmdq_write_desc_v7(16'h0c07, 8'h35, 32'h3600, 32'd0, 32'd0, 32'h3700,
                       16'd0, 16'd0, 32'd16, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd32, 16'd64, 16'd0);
    cmdq_write_desc_v7(16'h0c08, 8'h36, 32'h3700, 32'd0, 32'd0, 32'h3800,
                       16'd0, 16'd0, 32'd16, 8'h10, 32'd0, 5'd4, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd64, 16'd128, 16'd0);
    cmdq_write_desc_v7(16'h0c09, 8'h60, 32'h2000, 32'd0, 32'd0, 32'h3800,
                       16'd0, 16'd0, 32'd4, 8'h01, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd128, 16'd0, 16'd0);
    cmdq_submit_and_wait(9, 1'b0, st, res, elems);
    spad_checksum(32'h0000_3800, 4, csum);
    record_trace(8'h36, 16'h0c08, st, res, elems, csum);

    // 2. Representative Vision/CNN Subgraph:
    //    0x16 Conv3x3 -> 0x17 DWConv3x3 -> 0x36 Requant
    for (int i = 0; i < 25; i++) spad_write(32'h0000_5000 + i*4, i - 12);
    for (int i = 0; i < 9; i++)  spad_write(32'h0000_5100 + i*4, (i & 1) ? 32'd1 : -32'sd1);
    cmdq_write_desc_v7(16'h0c10, 8'h16, 32'h5000, 32'h5100, 32'd0, 32'h5200,
                       16'd5, 16'd5, 32'd9, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd256, 16'd0);
    cmdq_write_desc_v7(16'h0c11, 8'h17, 32'h5000, 32'h5100, 32'd0, 32'h5300,
                       16'd5, 16'd5, 32'd9, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd512, 16'd0);
    cmdq_write_desc_v7(16'h0c12, 8'h36, 32'h5200, 32'd0, 32'd0, 32'h5400,
                       16'd0, 16'd0, 32'd8, 8'h10, 32'd0, 5'd1, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd768, 16'd0, 16'd0);
    cmdq_submit_and_wait(3, 1'b0, st, res, elems);
    spad_checksum(32'h0000_5400, 2, csum);
    record_trace(8'h16, 16'h0c10, st, res, elems, csum);

    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask
