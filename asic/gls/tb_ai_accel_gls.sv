`timescale 1ns/1ps

// Pure port-level gate-level simulation testbench for ai_accel_top.
// No DUT parameter overrides and no hierarchical references into DUT internals.
// Supports both functional GLS (+nospecify +notimingchecks) and optional
// SDF-annotated GLS (+SDF_FILE=<path>).
module tb_ai_accel_gls;
    localparam [31:0] REG_CTRL       = 32'h0000_0000;
    localparam [31:0] REG_STATUS     = 32'h0000_0004;
    localparam [31:0] REG_OP_MODE    = 32'h0000_0008;
    localparam [31:0] REG_SRC0_BASE  = 32'h0000_000c;
    localparam [31:0] REG_SRC1_BASE  = 32'h0000_0010;
    localparam [31:0] REG_DST_BASE   = 32'h0000_0014;
    localparam [31:0] REG_LENGTH     = 32'h0000_0018;
    localparam [31:0] REG_M_SIZE     = 32'h0000_001c;
    localparam [31:0] REG_N_SIZE     = 32'h0000_0020;
    localparam [31:0] REG_K_WORDS    = 32'h0000_0024;
    localparam [31:0] REG_QUANT_ACT  = 32'h0000_0028;
    localparam [31:0] REG_RESULT     = 32'h0000_002c;
    localparam [31:0] REG_ERROR_CODE = 32'h0000_0030;
    localparam [31:0] REG_IRQ_STATUS = 32'h0000_003c;
    localparam [31:0] REG_IRQ_ENABLE = 32'h0000_0040;
    localparam [31:0] REG_VERSION    = 32'h0000_0044;
    localparam [31:0] REG_DMA_CTRL   = 32'h0000_00b0;
    localparam [31:0] REG_DMA_STATUS = 32'h0000_00b4;
    localparam [31:0] REG_DMA_EXT    = 32'h0000_00b8;
    localparam [31:0] REG_DMA_SPAD   = 32'h0000_00bc;
    localparam [31:0] REG_DMA_LEN    = 32'h0000_00c0;
    localparam [31:0] REG_DMA_EXT_HI = 32'h0000_019c;
    localparam [31:0] REG_CAP2       = 32'h0000_01a8;
    localparam [31:0] SPAD_BASE      = 32'h0001_0000;

    real aclk_period_ns = 2.5;
    logic aclk = 1'b0;
    logic aresetn = 1'b0;

    initial begin
        void'($value$plusargs("ACLK_PERIOD_NS=%f", aclk_period_ns));
        forever #(aclk_period_ns / 2.0) aclk = ~aclk;
    end

    // AXI-Lite slave signals
    logic [31:0] s_axi_awaddr = 32'd0;
    logic        s_axi_awvalid = 1'b0;
    wire         s_axi_awready;
    logic [31:0] s_axi_wdata = 32'd0;
    logic [3:0]  s_axi_wstrb = 4'hf;
    logic        s_axi_wvalid = 1'b0;
    wire         s_axi_wready;
    wire  [1:0]  s_axi_bresp;
    wire         s_axi_bvalid;
    logic        s_axi_bready = 1'b0;
    logic [31:0] s_axi_araddr = 32'd0;
    logic        s_axi_arvalid = 1'b0;
    wire         s_axi_arready;
    wire  [31:0] s_axi_rdata;
    wire  [1:0]  s_axi_rresp;
    wire         s_axi_rvalid;
    logic        s_axi_rready = 1'b0;
    wire         irq;

    // AXI4 master signals
    wire         m_axi_arvalid;
    wire  [3:0]  m_axi_arid;
    wire  [63:0] m_axi_araddr;
    wire  [7:0]  m_axi_arlen;
    wire  [2:0]  m_axi_arsize;
    wire  [1:0]  m_axi_arburst;
    wire  [3:0]  m_axi_arcache;
    wire  [2:0]  m_axi_arprot;
    wire  [3:0]  m_axi_arqos;
    wire         m_axi_arlock;
    wire         m_axi_arready;
    wire  [3:0]  m_axi_rid;
    wire  [127:0] m_axi_rdata;
    wire  [1:0]  m_axi_rresp;
    wire         m_axi_rvalid;
    wire         m_axi_rlast;
    wire         m_axi_rready;
    wire         m_axi_awvalid;
    wire  [3:0]  m_axi_awid;
    wire  [63:0] m_axi_awaddr;
    wire  [7:0]  m_axi_awlen;
    wire  [2:0]  m_axi_awsize;
    wire  [1:0]  m_axi_awburst;
    wire  [3:0]  m_axi_awcache;
    wire  [2:0]  m_axi_awprot;
    wire  [3:0]  m_axi_awqos;
    wire         m_axi_awlock;
    wire         m_axi_awready;
    wire         m_axi_wvalid;
    wire  [127:0] m_axi_wdata;
    wire  [15:0] m_axi_wstrb;
    wire         m_axi_wlast;
    wire         m_axi_wready;
    wire  [3:0]  m_axi_bid;
    wire  [1:0]  m_axi_bresp;
    wire         m_axi_bvalid;
    wire         m_axi_bready;

    ai_accel_top dut (
        .aclk(aclk), .aresetn(aresetn),
        .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
        .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
        .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
        .irq(irq),
        .m_axi_arvalid(m_axi_arvalid), .m_axi_arid(m_axi_arid), .m_axi_araddr(m_axi_araddr),
        .m_axi_arlen(m_axi_arlen), .m_axi_arsize(m_axi_arsize), .m_axi_arburst(m_axi_arburst),
        .m_axi_arcache(m_axi_arcache), .m_axi_arprot(m_axi_arprot), .m_axi_arqos(m_axi_arqos),
        .m_axi_arlock(m_axi_arlock), .m_axi_arready(m_axi_arready),
        .m_axi_rid(m_axi_rid), .m_axi_rdata(m_axi_rdata), .m_axi_rresp(m_axi_rresp),
        .m_axi_rvalid(m_axi_rvalid), .m_axi_rlast(m_axi_rlast), .m_axi_rready(m_axi_rready),
        .m_axi_awvalid(m_axi_awvalid), .m_axi_awid(m_axi_awid), .m_axi_awaddr(m_axi_awaddr),
        .m_axi_awlen(m_axi_awlen), .m_axi_awsize(m_axi_awsize), .m_axi_awburst(m_axi_awburst),
        .m_axi_awcache(m_axi_awcache), .m_axi_awprot(m_axi_awprot), .m_axi_awqos(m_axi_awqos),
        .m_axi_awlock(m_axi_awlock), .m_axi_awready(m_axi_awready),
        .m_axi_wvalid(m_axi_wvalid), .m_axi_wdata(m_axi_wdata), .m_axi_wstrb(m_axi_wstrb),
        .m_axi_wlast(m_axi_wlast), .m_axi_wready(m_axi_wready),
        .m_axi_bid(m_axi_bid), .m_axi_bresp(m_axi_bresp), .m_axi_bvalid(m_axi_bvalid), .m_axi_bready(m_axi_bready)
    );

    axi_memory_model #(.WORDS(4096), .ADDR_WIDTH(64)) mem_u (
        .clk(aclk), .resetn(aresetn),
        .arvalid(m_axi_arvalid), .arid(m_axi_arid), .araddr(m_axi_araddr),
        .arlen(m_axi_arlen), .arsize(m_axi_arsize), .arburst(m_axi_arburst), .arready(m_axi_arready),
        .rid(m_axi_rid), .rdata(m_axi_rdata), .rresp(m_axi_rresp),
        .rvalid(m_axi_rvalid), .rlast(m_axi_rlast), .rready(m_axi_rready),
        .awvalid(m_axi_awvalid), .awid(m_axi_awid), .awaddr(m_axi_awaddr),
        .awlen(m_axi_awlen), .awsize(m_axi_awsize), .awburst(m_axi_awburst), .awready(m_axi_awready),
        .wvalid(m_axi_wvalid), .wdata(m_axi_wdata), .wstrb(m_axi_wstrb), .wlast(m_axi_wlast), .wready(m_axi_wready),
        .bresp(m_axi_bresp), .bid(m_axi_bid), .bvalid(m_axi_bvalid), .bready(m_axi_bready)
    );

    initial begin
        string sdf_file;
        if ($value$plusargs("SDF_FILE=%s", sdf_file)) begin
            $display("GLS_SDF_ANNOTATE file=%s", sdf_file);
            $sdf_annotate(sdf_file, dut, , "sdf_annotate.log", "MAXIMUM");
        end
    end

    task automatic fail(input string msg);
        $display("GLS_FAIL: %s", msg);
        $finish(1);
    endtask

    task automatic axil_write(input [31:0] addr, input [31:0] data);
        int unsigned guard = 0;
        bit aw_done = 1'b0, w_done = 1'b0;
        @(posedge aclk);
        s_axi_awaddr  <= addr;
        s_axi_awvalid <= 1'b1;
        s_axi_wdata   <= data;
        s_axi_wstrb   <= 4'hf;
        s_axi_wvalid  <= 1'b1;
        s_axi_bready  <= 1'b1;
        while (!(aw_done && w_done)) begin
            @(posedge aclk);
            if (s_axi_awvalid && s_axi_awready) begin
                s_axi_awvalid <= 1'b0;
                aw_done = 1'b1;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                s_axi_wvalid <= 1'b0;
                w_done = 1'b1;
            end
            if (++guard > 2000) fail($sformatf("axil_write timeout @0x%08h", addr));
        end
        guard = 0;
        while (!s_axi_bvalid) begin
            @(posedge aclk);
            if (++guard > 2000) fail($sformatf("axil_bvalid timeout @0x%08h", addr));
        end
        if (s_axi_bresp !== 2'b00) fail($sformatf("axil_write bresp=%0b @0x%08h", s_axi_bresp, addr));
        @(posedge aclk);
        s_axi_bready <= 1'b0;
    endtask

    task automatic axil_read(input [31:0] addr, output [31:0] data);
        int unsigned guard = 0;
        @(posedge aclk);
        s_axi_araddr  <= addr;
        s_axi_arvalid <= 1'b1;
        s_axi_rready  <= 1'b1;
        while (!(s_axi_arvalid && s_axi_arready)) begin
            @(posedge aclk);
            if (++guard > 2000) fail($sformatf("axil_ar timeout @0x%08h", addr));
        end
        s_axi_arvalid <= 1'b0;
        guard = 0;
        while (!s_axi_rvalid) begin
            @(posedge aclk);
            if (++guard > 2000) fail($sformatf("axil_rvalid timeout @0x%08h", addr));
        end
        data = s_axi_rdata;
        if (s_axi_rresp !== 2'b00) fail($sformatf("axil_read rresp=%0b @0x%08h", s_axi_rresp, addr));
        @(posedge aclk);
        s_axi_rready <= 1'b0;
    endtask

    task automatic run_scalar_vdot(input [31:0] s0, input [31:0] s1, input [31:0] dst, input [31:0] words, output [31:0] got_res);
        logic [31:0] st, err;
        int unsigned guard = 0;
        axil_write(REG_STATUS, 32'h0000_0006); // clear done/error
        axil_write(REG_IRQ_STATUS, 32'h1);
        axil_write(REG_OP_MODE, 32'h0000_0010); // scalar VDOT
        axil_write(REG_SRC0_BASE, s0);
        axil_write(REG_SRC1_BASE, s1);
        axil_write(REG_DST_BASE, dst);
        axil_write(REG_LENGTH, words);
        axil_write(REG_K_WORDS, words);
        axil_write(REG_QUANT_ACT, 32'd0);
        axil_write(REG_CTRL, 32'd1);
        do begin
            repeat (5) @(posedge aclk);
            axil_read(REG_STATUS, st);
            if (++guard > 5000) fail("scalar_vdot timeout");
        end while (st[0] === 1'b1 || st[1] !== 1'b1);
        if (st[2] !== 1'b0) begin
            axil_read(REG_ERROR_CODE, err);
            fail($sformatf("scalar_vdot error status=%08h code=%08h", st, err));
        end
        axil_read(SPAD_BASE + dst, got_res);
    endtask

    initial begin
        logic [31:0] rd, dmast;
        int unsigned guard;

        aresetn = 1'b0;
        repeat (20) @(posedge aclk);
        aresetn = 1'b1;
        repeat (10) @(posedge aclk);

        // 1. Register sanity check
        axil_read(REG_VERSION, rd);
        if (rd !== 32'h1000_000a)
            fail($sformatf("REG_VERSION mismatch: got 0x%08h expected 0x1000000a", rd));
        axil_read(REG_CAP2, rd);
        $display("GLS_INFO version=0x%08h cap2=0x%08h", 32'h1000_000a, rd);

        // 2. Scratchpad host-window read/write check
        axil_write(SPAD_BASE + 32'h0100, 32'h0403_0201);
        axil_write(SPAD_BASE + 32'h0104, 32'h0101_0101);
        axil_read(SPAD_BASE + 32'h0100, rd);
        if (rd !== 32'h0403_0201) fail($sformatf("SPAD R/W mismatch: 0x%08h", rd));

        // 3. DMA DDR -> SPAD check
        mem_u.mem[0] = 32'h0403_0201; // bytes: 1,2,3,4
        mem_u.mem[1] = 32'h0202_0202; // bytes: 2,2,2,2
        axil_write(REG_DMA_EXT_HI, 32'd0);
        axil_write(REG_DMA_EXT, 32'h0000_0000);
        axil_write(REG_DMA_SPAD, 32'h0000_0200);
        axil_write(REG_DMA_LEN, 32'd2);
        axil_write(REG_DMA_CTRL, 32'd1);
        guard = 0;
        do begin
            repeat (5) @(posedge aclk);
            axil_read(REG_DMA_STATUS, dmast);
            if (++guard > 5000) fail("DMA load timeout");
        end while (dmast[0] === 1'b1 || dmast[1] !== 1'b1);
        if (dmast[2] !== 1'b0) fail($sformatf("DMA load error status=0x%08h", dmast));
        axil_read(SPAD_BASE + 32'h0200, rd);
        if (rd !== 32'h0403_0201) fail($sformatf("DMA SPAD[0x200]=0x%08h expected 0x04030201", rd));

        // 4. First compute (dot([1,2,3,4], [2,2,2,2]) = 20)
        axil_write(REG_IRQ_ENABLE, 32'h1);
        run_scalar_vdot(32'h0000_0200, 32'h0000_0204, 32'h0000_0400, 32'd1, rd);
        if (rd !== 32'd20) fail($sformatf("VDOT1 result=%0d expected 20", rd));

        // 5. Idle window (allow ICG clock-gating sleep), then wake up for second compute
        repeat (200) @(posedge aclk);
        axil_write(SPAD_BASE + 32'h0208, 32'h0101_0101); // [1,1,1,1]
        run_scalar_vdot(32'h0000_0200, 32'h0000_0208, 32'h0000_0404, 32'd1, rd);
        if (rd !== 32'd10) fail($sformatf("VDOT2 wakeup result=%0d expected 10", rd));

        // 6. DMA SPAD -> DDR store check
        axil_write(REG_DMA_EXT_HI, 32'd0);
        axil_write(REG_DMA_EXT, 32'h0000_0040);
        axil_write(REG_DMA_SPAD, 32'h0000_0400);
        axil_write(REG_DMA_LEN, 32'd2);
        axil_write(REG_DMA_CTRL, 32'd3); // bit0=start, bit1=store (SPAD->DDR)
        guard = 0;
        do begin
            repeat (5) @(posedge aclk);
            axil_read(REG_DMA_STATUS, dmast);
            if (++guard > 5000) fail("DMA store timeout");
        end while (dmast[0] === 1'b1 || dmast[1] !== 1'b1);
        if (mem_u.mem[16] !== 32'd20 || mem_u.mem[17] !== 32'd10)
            fail($sformatf("DMA store DDR mismatch: mem[16]=%0d mem[17]=%0d", mem_u.mem[16], mem_u.mem[17]));

        // 7. 4x4 Matrix GEMM (0x30, M=4, N=4, K_words=1) on gate-level netlist
        //    A = [[1,0,0,0],[0,2,0,0],[0,0,3,0],[0,0,0,4]] (tile-major: 4 words)
        //    B = [[1,1,1,1],[1,1,1,1],[1,1,1,1],[1,1,1,1]] (tile-major: 4 words)
        axil_write(SPAD_BASE + 32'h0800, 32'h0000_0001);
        axil_write(SPAD_BASE + 32'h0804, 32'h0000_0200);
        axil_write(SPAD_BASE + 32'h0808, 32'h0003_0000);
        axil_write(SPAD_BASE + 32'h080c, 32'h0400_0000);
        axil_write(SPAD_BASE + 32'h0810, 32'h0101_0101);
        axil_write(SPAD_BASE + 32'h0814, 32'h0101_0101);
        axil_write(SPAD_BASE + 32'h0818, 32'h0101_0101);
        axil_write(SPAD_BASE + 32'h081c, 32'h0101_0101);
        axil_write(REG_STATUS, 32'h0000_0006);
        axil_write(REG_IRQ_STATUS, 32'h1);
        axil_write(REG_OP_MODE, 32'h0000_0030);
        axil_write(REG_SRC0_BASE, 32'h0000_0800);
        axil_write(REG_SRC1_BASE, 32'h0000_0810);
        axil_write(REG_DST_BASE, 32'h0000_0900);
        axil_write(REG_LENGTH, 32'd1);
        axil_write(REG_M_SIZE, 32'd4);
        axil_write(REG_N_SIZE, 32'd4);
        axil_write(REG_K_WORDS, 32'd1);
        axil_write(REG_QUANT_ACT, 32'd0);
        axil_write(REG_CTRL, 32'd1);
        guard = 0;
        do begin
            repeat (5) @(posedge aclk);
            axil_read(REG_STATUS, rd);
            if (++guard > 5000) fail("matrix_gemm timeout");
        end while (rd[0] === 1'b1 || rd[1] !== 1'b1);
        if (rd[2] !== 1'b0) fail($sformatf("matrix_gemm error status=%08h", rd));
        for (int r = 0; r < 4; r++) begin
            for (int c = 0; c < 4; c++) begin
                axil_read(SPAD_BASE + 32'h0900 + ((r * 4 + c) * 4), rd);
                if (rd !== (r + 1))
                    fail($sformatf("GEMM[%0d,%0d]=%0d expected %0d", r, c, rd, r + 1));
            end
        end
        $display("GLS_MATRIX_4X4_PASS");

        // 8. Mid-run hard reset recovery check
        aresetn = 1'b0;
        repeat (10) @(posedge aclk);
        aresetn = 1'b1;
        repeat (10) @(posedge aclk);
        axil_read(REG_VERSION, rd);
        if (rd !== 32'h1000_000a)
            fail($sformatf("post-reset REG_VERSION mismatch: 0x%08h", rd));
        axil_write(SPAD_BASE + 32'h0a00, 32'h0403_0201);
        axil_write(SPAD_BASE + 32'h0a04, 32'h0101_0101);
        run_scalar_vdot(32'h0000_0a00, 32'h0000_0a04, 32'h0000_0a20, 32'd1, rd);
        if (rd !== 32'd10) fail($sformatf("post-reset VDOT result=%0d expected 10", rd));
        $display("GLS_RESET_RECOVERY_PASS");

        $display("GLS_PASS");
        $finish;
    end
endmodule
