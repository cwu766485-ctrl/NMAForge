// Gate 1: Basic Functionality, Reset, X/Z, and SRAM Initialization Tests (G01-G07)

task automatic test_g1_reset_csr();
    logic [31:0] rd, st, res, elems;
    int unsigned s;
    s = gls_seed;

    // G01/G02/G03: Version, CAP2, SPAD_INFO, ABI_INFO, IRQ mask R/W
    axil_read(REG_VERSION, rd);
    if (rd !== EXPECTED_VERSION)
        fail($sformatf("REG_VERSION mismatch: 0x%08h != 0x%08h", rd, EXPECTED_VERSION));
    axil_read(REG_CAP2, rd);
    if (rd !== EXPECTED_CAP2)
        fail($sformatf("REG_CAP2 mismatch: 0x%08h != 0x%08h", rd, EXPECTED_CAP2));
    axil_read(REG_SPAD_INFO, rd);
    if (rd !== EXPECTED_SPAD_BYTES)
        fail($sformatf("REG_SPAD_INFO mismatch: 0x%08h != 0x%08h", rd, EXPECTED_SPAD_BYTES));
    axil_read(REG_ABI_INFO, rd);
    if ($isunknown(rd) || rd == 32'd0)
        fail($sformatf("REG_ABI_INFO invalid: 0x%08h", rd));

    axil_write(REG_IRQ_ENABLE, 32'h1);
    axil_read(REG_IRQ_ENABLE, rd);
    if (rd[0] !== 1'b1) fail("REG_IRQ_ENABLE write/read failed");
    axil_write(REG_WATCHDOG, 32'h0001_0000 + (s & 32'hff));
    axil_read(REG_WATCHDOG, rd);
    if (rd !== (32'h0001_0000 + (s & 32'hff)))
        fail($sformatf("REG_WATCHDOG mismatch: 0x%08h", rd));
    axil_write(REG_WATCHDOG, 32'd0);

    // Negative check: CNM disabled in ASIC product config (0x20/0x21 -> ERR_OP=2)
    cmdq_init(32'h0004_0000, 16, 32'h0004_4000, 16, 32'd0);
    cmdq_write_desc_v7(16'h0101, 8'h20, 32'h1000, 32'h1100, 32'd0, 32'h1200,
                       16'd0, 16'd0, 32'd4, 8'd0, 32'd0, 5'd0, 2'd0,
                       32'd0, 32'd0, 32'd0, 16'd0, 16'd0, 16'd0, 16'd0, 16'd0);
    cmdq_submit_and_wait(1, 1'b1, st, res, elems);
    if (st[7:4] !== 4'd2)
        fail($sformatf("Disabled CNM 0x20 expected ERR_OP(2), got st=0x%08h", st));
    record_trace(8'h20, 16'h0101, st, res, elems, 32'd0);
    axil_write(REG_CMDQ_SIZE, 32'd0);
    axil_write(REG_CPLQ_SIZE, 32'd0);
endtask

task automatic test_g1_spad_dma();
    logic [31:0] rd, pat, csum;
    logic [31:0] bank_addrs [0:3];
    int unsigned s;
    s = gls_seed;

    // G04: Multi-bank SPAD R/W across all 4 banks and high slice
    bank_addrs[0] = 32'h0000_0100;
    bank_addrs[1] = 32'h0000_0104;
    bank_addrs[2] = 32'h0001_0008;
    bank_addrs[3] = 32'h0007_000c;
    for (int i = 0; i < 4; i++) begin
        pat = 32'hA55A_0000 ^ (s * 32'h0101_0101) ^ (i * 32'h1111_1111);
        spad_write(bank_addrs[i], pat);
    end
    for (int i = 0; i < 4; i++) begin
        pat = 32'hA55A_0000 ^ (s * 32'h0101_0101) ^ (i * 32'h1111_1111);
        spad_read(bank_addrs[i], rd);
        if (rd !== pat)
            fail($sformatf("SPAD bank[%0d] @0x%08h mismatch: got 0x%08h exp 0x%08h",
                          i, bank_addrs[i], rd, pat));
    end

    // G05: DMA DDR -> SPAD -> DDR round-trip (32 words = 8 x 128-bit beats)
    for (int i = 0; i < 32; i++) begin
        mem_u.mem[256 + i] = 32'h1000_0000 + (s * 37) + i * 32'h0102_0304;
    end
    dma_reg_xfer(1'b0, 64'd1024, 32'h0000_2000, 32'd32);
    for (int i = 0; i < 32; i++) begin
        spad_read(32'h0000_2000 + (i * 4), rd);
        if (rd !== mem_u.mem[256 + i])
            fail($sformatf("DMA load word[%0d] mismatch: 0x%08h != 0x%08h", i, rd, mem_u.mem[256 + i]));
    end
    dma_reg_xfer(1'b1, 64'd2048, 32'h0000_2000, 32'd32);
    for (int i = 0; i < 32; i++) begin
        if (mem_u.mem[512 + i] !== mem_u.mem[256 + i])
            fail($sformatf("DMA store word[%0d] mismatch: 0x%08h != 0x%08h",
                          i, mem_u.mem[512 + i], mem_u.mem[256 + i]));
    end
    spad_checksum(32'h0000_2000, 32, csum);
    record_trace(8'h05, 16'h0001, 32'h0000_0002, csum, 32'd32, csum);
endtask

task automatic test_g1_xz_sram_init();
    logic [31:0] rd, st, res, base_val, exp_val;
    int unsigned s;
    s = gls_seed;

    // G06: Check zero post-reset X/Z violations so far
    if (dut.u_gls_top_monitor.xz_violations > 0)
        fail($sformatf("Post-reset X/Z violations=%0d", dut.u_gls_top_monitor.xz_violations));

    // G07: SRAM full-word initialization followed by partial-byte writes (wstrb)
    // and compute consumption to verify parity-RAM and byte-enable integrity.
    base_val = 32'h0403_0201 ^ ((s & 32'h7) << 24);
    spad_write(32'h0000_3000, base_val);
    spad_write(32'h0000_3004, 32'h0101_0101);

    // Partial byte writes on 0x3000
    spad_write_strb(32'h0000_3000, 32'h0000_0005, 4'b0001);
    spad_write_strb(32'h0000_3000, 32'h0000_0600, 4'b0010);
    spad_write_strb(32'h0000_3000, 32'h0708_0000, 4'b1100);
    exp_val = 32'h0708_0605;
    spad_read(32'h0000_3000, rd);
    if (rd !== exp_val)
        fail($sformatf("Partial-byte write mismatch: got 0x%08h exp 0x%08h", rd, exp_val));

    // Consume partial-written SRAM word in Scalar VDOT (5+6+8+7 = 26)
    run_direct_cmd(8'h10, 32'h0000_3000, 32'h0000_3004, 32'h0000_3020,
                   32'd1, 32'd0, 32'd0, 32'd1, 32'd0, 32'd0, 32'd0, res, st);
    spad_read(32'h0000_3020, rd);
    if ($test$plusargs("GLS_INJECT_DATA_ERR")) rd = rd ^ 32'h1;
    if (rd !== 32'd26)
        fail($sformatf("Post-partial-write VDOT mismatch: got %0d exp 26", rd));
    record_trace(8'h10, 16'h0007, st, rd, 32'd1, rd);
endtask
