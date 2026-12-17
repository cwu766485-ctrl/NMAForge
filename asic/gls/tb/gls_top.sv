`timescale 1ns/1ps

// V1.9 Gate-Level Simulation & RTL Reference Top-Level Testbench for ai_accel_top.
// Supports Gate 1-5 tests (+GLS_TEST=<name>), seeded randomization (+GLS_SEED=<n>),
// optional SDF annotation (+SDF_FILE=<path>), and RTL-vs-GLS trace logging (+TRACE_FILE=<path>).
module gls_top;
    // Register offsets (aligned with sw/include/cimforge_regs.h)
    localparam [31:0] REG_CTRL            = 32'h0000_0000;
    localparam [31:0] REG_STATUS          = 32'h0000_0004;
    localparam [31:0] REG_OP_MODE         = 32'h0000_0008;
    localparam [31:0] REG_SRC0_BASE       = 32'h0000_000c;
    localparam [31:0] REG_SRC1_BASE       = 32'h0000_0010;
    localparam [31:0] REG_DST_BASE        = 32'h0000_0014;
    localparam [31:0] REG_LENGTH          = 32'h0000_0018;
    localparam [31:0] REG_M_SIZE          = 32'h0000_001c;
    localparam [31:0] REG_N_SIZE          = 32'h0000_0020;
    localparam [31:0] REG_K_WORDS         = 32'h0000_0024;
    localparam [31:0] REG_QUANT_ACT       = 32'h0000_0028;
    localparam [31:0] REG_RESULT          = 32'h0000_002c;
    localparam [31:0] REG_ERROR_CODE      = 32'h0000_0030;
    localparam [31:0] REG_CYCLES          = 32'h0000_0034;
    localparam [31:0] REG_ELEMENTS        = 32'h0000_0038;
    localparam [31:0] REG_IRQ_STATUS      = 32'h0000_003c;
    localparam [31:0] REG_IRQ_ENABLE      = 32'h0000_0040;
    localparam [31:0] REG_VERSION         = 32'h0000_0044;
    localparam [31:0] REG_CAP             = 32'h0000_0048;
    localparam [31:0] REG_CMDQ_BASE_LO    = 32'h0000_0080;
    localparam [31:0] REG_CMDQ_BASE_HI    = 32'h0000_0084;
    localparam [31:0] REG_CMDQ_SIZE       = 32'h0000_0088;
    localparam [31:0] REG_CMDQ_HEAD       = 32'h0000_008c;
    localparam [31:0] REG_CPLQ_BASE_LO    = 32'h0000_0090;
    localparam [31:0] REG_CPLQ_BASE_HI    = 32'h0000_0094;
    localparam [31:0] REG_CPLQ_SIZE       = 32'h0000_0098;
    localparam [31:0] REG_CPLQ_TAIL       = 32'h0000_009c;
    localparam [31:0] REG_DOORBELL        = 32'h0000_00a0;
    localparam [31:0] REG_ABORT           = 32'h0000_00a4;
    localparam [31:0] REG_WATCHDOG        = 32'h0000_00a8;
    localparam [31:0] REG_CMD_CTRL        = 32'h0000_00ac;
    localparam [31:0] REG_DMA_CTRL        = 32'h0000_00b0;
    localparam [31:0] REG_DMA_STATUS      = 32'h0000_00b4;
    localparam [31:0] REG_DMA_EXT         = 32'h0000_00b8;
    localparam [31:0] REG_DMA_SPAD        = 32'h0000_00bc;
    localparam [31:0] REG_DMA_LEN         = 32'h0000_00c0;
    localparam [31:0] REG_DMA_ERROR       = 32'h0000_00c4;
    localparam [31:0] REG_CMDQ_TAIL       = 32'h0000_00c8;
    localparam [31:0] REG_CPLQ_HEAD       = 32'h0000_00cc;
    localparam [31:0] REG_QUEUE_STATUS    = 32'h0000_00d0;
    localparam [31:0] REG_BIAS_BASE       = 32'h0000_0114;
    localparam [31:0] REG_POST_CTRL       = 32'h0000_0118;
    localparam [31:0] REG_SPAD_INFO       = 32'h0000_0164;
    localparam [31:0] REG_EVENT_STATUS    = 32'h0000_0168;
    localparam [31:0] REG_DMA_CFG         = 32'h0000_016c;
    localparam [31:0] REG_DMA_EXT_HI      = 32'h0000_019c;
    localparam [31:0] REG_ABI_INFO        = 32'h0000_01a0;
    localparam [31:0] REG_ERROR_INFO      = 32'h0000_01a4;
    localparam [31:0] REG_CAP2            = 32'h0000_01a8;
    localparam [31:0] SPAD_BASE           = 32'h0001_0000;

    localparam [31:0] EXPECTED_VERSION    = 32'h1000_000a;
    localparam [31:0] EXPECTED_CAP2       = 32'h0000_07ff;
    localparam [31:0] EXPECTED_SPAD_BYTES = 32'h0008_0000;

    real aclk_period_ns = 2.5;
    logic aclk = 1'b0;
    logic aresetn = 1'b0;
    int unsigned sim_cycles = 0;
    int unsigned max_cycles = 300000;
    int unsigned gls_seed   = 1;
    string gls_test         = "g1_reset_csr";
    string trace_path       = "";
    integer trace_fd        = 0;

    initial begin
        void'($value$plusargs("ACLK_PERIOD_NS=%f", aclk_period_ns));
        void'($value$plusargs("MAX_CYCLES=%d", max_cycles));
        void'($value$plusargs("GLS_SEED=%d", gls_seed));
        void'($value$plusargs("GLS_TEST=%s", gls_test));
        if ($value$plusargs("TRACE_FILE=%s", trace_path)) begin
            trace_fd = $fopen(trace_path, "w");
            if (trace_fd == 0) begin
                $display("GLS_FAIL: cannot open TRACE_FILE=%s", trace_path);
                $finish(1);
            end
        end
        forever #(aclk_period_ns / 2.0) aclk = ~aclk;
    end

    always @(posedge aclk) begin
        sim_cycles <= sim_cycles + 1;
        if (sim_cycles >= max_cycles) begin
            $display("GLS_FAIL: global watchdog timeout at cycle=%0d test=%s", sim_cycles, gls_test);
            if (trace_fd != 0) $fclose(trace_fd);
            $finish(1);
        end
    end

    // AXI-Lite slave signals
    logic [31:0] s_axi_awaddr  = 32'd0;
    logic        s_axi_awvalid = 1'b0;
    wire         s_axi_awready;
    logic [31:0] s_axi_wdata   = 32'd0;
    logic [3:0]  s_axi_wstrb   = 4'hf;
    logic        s_axi_wvalid  = 1'b0;
    wire         s_axi_wready;
    wire  [1:0]  s_axi_bresp;
    wire         s_axi_bvalid;
    logic        s_axi_bready  = 1'b0;
    logic [31:0] s_axi_araddr  = 32'd0;
    logic        s_axi_arvalid = 1'b0;
    wire         s_axi_arready;
    wire  [31:0] s_axi_rdata;
    wire  [1:0]  s_axi_rresp;
    wire         s_axi_rvalid;
    logic        s_axi_rready  = 1'b0;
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

`ifdef GLS_RTL_REF
    ai_accel_top #(
        .ENABLE_CNM(0),
        .ENABLE_MATRIX_B_CACHE(0),
        .DMA_MAX_BURST_BEATS(32),
        .SPAD_WORDS_PER_BANK(32768)
    ) dut (
`else
    ai_accel_top dut (
`endif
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

    axi_memory_model #(.WORDS(16384), .ADDR_WIDTH(64)) mem_u (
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

`ifdef GLS_BIND_ICG
    gls_icg_probe #(.NAME("matrix_ctrl")) icg_matrix_ctrl (
        .aresetn(aresetn),
        .CLK(dut.compute_cluster_u.tensor_matrix_u.clk_gate_state_r_reg.CLK),
        .EN(dut.compute_cluster_u.tensor_matrix_u.clk_gate_state_r_reg.EN),
        .ENCLK(dut.compute_cluster_u.tensor_matrix_u.clk_gate_state_r_reg.ENCLK),
        .TE(dut.compute_cluster_u.tensor_matrix_u.clk_gate_state_r_reg.TE)
    );
    gls_icg_probe #(.NAME("matrix_acc")) icg_matrix_acc (
        .aresetn(aresetn),
        .CLK(dut.compute_cluster_u.tensor_matrix_u.clk_gate_acc_old_r_reg.CLK),
        .EN(dut.compute_cluster_u.tensor_matrix_u.clk_gate_acc_old_r_reg.EN),
        .ENCLK(dut.compute_cluster_u.tensor_matrix_u.clk_gate_acc_old_r_reg.ENCLK),
        .TE(dut.compute_cluster_u.tensor_matrix_u.clk_gate_acc_old_r_reg.TE)
    );
    gls_icg_probe #(.NAME("scalar_int8")) icg_scalar_int8 (
        .aresetn(aresetn),
        .CLK(dut.compute_cluster_u.core_u.clk_gate_state_r_reg.CLK),
        .EN(dut.compute_cluster_u.core_u.clk_gate_state_r_reg.EN),
        .ENCLK(dut.compute_cluster_u.core_u.clk_gate_state_r_reg.ENCLK),
        .TE(dut.compute_cluster_u.core_u.clk_gate_state_r_reg.TE)
    );
    gls_icg_probe #(.NAME("fpu_dot")) icg_fpu_dot (
        .aresetn(aresetn),
        .CLK(dut.compute_cluster_u.mixed_precision_dot_core_u.clk_gate_state_r_reg.CLK),
        .EN(dut.compute_cluster_u.mixed_precision_dot_core_u.clk_gate_state_r_reg.EN),
        .ENCLK(dut.compute_cluster_u.mixed_precision_dot_core_u.clk_gate_state_r_reg.ENCLK),
        .TE(dut.compute_cluster_u.mixed_precision_dot_core_u.clk_gate_state_r_reg.TE)
    );
    gls_icg_probe #(.NAME("sfu")) icg_sfu (
        .aresetn(aresetn),
        .CLK(dut.compute_cluster_u.tensor_sfu_u.stream_u.clk_gate_wr_addr_r_reg.CLK),
        .EN(dut.compute_cluster_u.tensor_sfu_u.stream_u.clk_gate_wr_addr_r_reg.EN),
        .ENCLK(dut.compute_cluster_u.tensor_sfu_u.stream_u.clk_gate_wr_addr_r_reg.ENCLK),
        .TE(dut.compute_cluster_u.tensor_sfu_u.stream_u.clk_gate_wr_addr_r_reg.TE)
    );
    gls_icg_probe #(.NAME("cnn_lb")) icg_cnn_lb (
        .aresetn(aresetn),
        .CLK(dut.compute_cluster_u.conv_linebuffer_u.clk_gate_state_r_reg.CLK),
        .EN(dut.compute_cluster_u.conv_linebuffer_u.clk_gate_state_r_reg.EN),
        .ENCLK(dut.compute_cluster_u.conv_linebuffer_u.clk_gate_state_r_reg.ENCLK),
        .TE(dut.compute_cluster_u.conv_linebuffer_u.clk_gate_state_r_reg.TE)
    );
    gls_icg_probe #(.NAME("kv_cache")) icg_kv_cache (
        .aresetn(aresetn),
        .CLK(dut.compute_cluster_u.kv_cache_u.clk_gate_state_r_reg.CLK),
        .EN(dut.compute_cluster_u.kv_cache_u.clk_gate_state_r_reg.EN),
        .ENCLK(dut.compute_cluster_u.kv_cache_u.clk_gate_state_r_reg.ENCLK),
        .TE(dut.compute_cluster_u.kv_cache_u.clk_gate_state_r_reg.TE)
    );
`endif

`ifdef GLS_SDF_TIMING
    initial begin
        string sdf_file;
        if ($value$plusargs("SDF_FILE=%s", sdf_file)) begin
            $display("GLS_SDF_ANNOTATE file=%s", sdf_file);
            $sdf_annotate(sdf_file, dut, , "sdf_annotate.log", "MAXIMUM");
        end
    end
`endif

    // ---- Core Utility Tasks ------------------------------------------------
    task automatic fail(input string msg);
        $display("GLS_FAIL: [test=%s seed=%0d] %s", gls_test, gls_seed, msg);
        if (trace_fd != 0) $fclose(trace_fd);
        $finish(1);
    endtask

    task automatic record_trace(
        input [7:0]  op,
        input [15:0] tid,
        input [31:0] st_word,
        input [31:0] res_word,
        input [31:0] elems_word,
        input [31:0] csum_word
    );
        if (trace_fd != 0) begin
            $fwrite(trace_fd, "TRACE op=%02x tid=%04x st=%08x res=%08x elems=%0d csum=%08x\n",
                    op, tid, st_word, res_word, elems_word, csum_word);
        end
    endtask

    task automatic hard_reset(input int unsigned cycles);
        s_axi_awvalid <= 1'b0;
        s_axi_wvalid  <= 1'b0;
        s_axi_bready  <= 1'b0;
        s_axi_arvalid <= 1'b0;
        s_axi_rready  <= 1'b0;
        aresetn = 1'b0;
        repeat (cycles) @(posedge aclk);
        aresetn = 1'b1;
        repeat (10) @(posedge aclk);
    endtask

    task automatic config_axi_stress(
        input int ar_gap,
        input int aw_gap,
        input int w_gap,
        input int r_gap,
        input int ooo_en
    );
        mem_u.arready_gap_cfg           = ar_gap;
        mem_u.awready_gap_cfg           = aw_gap;
        mem_u.ready_gap_cfg             = w_gap;
        mem_u.read_gap_cfg              = r_gap;
        mem_u.ooo_read_enable           = ooo_en;
        mem_u.transaction_jitter_enable = (ar_gap > 0 || w_gap > 0 || r_gap > 0) ? 1 : 0;
    endtask

    task automatic axil_write_strb(input [31:0] addr, input [31:0] data, input [3:0] strb);
        int unsigned guard = 0;
        bit aw_done = 1'b0, w_done = 1'b0;
        @(posedge aclk);
        s_axi_awaddr  <= addr;
        s_axi_awvalid <= 1'b1;
        s_axi_wdata   <= data;
        s_axi_wstrb   <= strb;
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
            if (++guard > 5000) fail($sformatf("axil_write timeout @0x%08h", addr));
        end
        guard = 0;
        while (!s_axi_bvalid) begin
            @(posedge aclk);
            if (++guard > 5000) fail($sformatf("axil_bvalid timeout @0x%08h", addr));
        end
        if (s_axi_bresp !== 2'b00)
            fail($sformatf("axil_write bresp=%0b @0x%08h", s_axi_bresp, addr));
        @(posedge aclk);
        s_axi_bready <= 1'b0;
    endtask

    task automatic axil_write(input [31:0] addr, input [31:0] data);
        axil_write_strb(addr, data, 4'hf);
    endtask

    task automatic axil_read(input [31:0] addr, output [31:0] data);
        int unsigned guard = 0;
        @(posedge aclk);
        s_axi_araddr  <= addr;
        s_axi_arvalid <= 1'b1;
        s_axi_rready  <= 1'b1;
        while (!(s_axi_arvalid && s_axi_arready)) begin
            @(posedge aclk);
            if (++guard > 5000) fail($sformatf("axil_ar timeout @0x%08h", addr));
        end
        s_axi_arvalid <= 1'b0;
        guard = 0;
        while (!s_axi_rvalid) begin
            @(posedge aclk);
            if (++guard > 5000) fail($sformatf("axil_rvalid timeout @0x%08h", addr));
        end
        data = s_axi_rdata;
        if (s_axi_rresp !== 2'b00)
            fail($sformatf("axil_read rresp=%0b @0x%08h", s_axi_rresp, addr));
        @(posedge aclk);
        s_axi_rready <= 1'b0;
    endtask

    task automatic spad_write(input [31:0] spad_addr, input [31:0] data);
        axil_write(SPAD_BASE + spad_addr, data);
    endtask

    task automatic spad_write_strb(input [31:0] spad_addr, input [31:0] data, input [3:0] strb);
        axil_write_strb(SPAD_BASE + spad_addr, data, strb);
    endtask

    task automatic spad_read(input [31:0] spad_addr, output [31:0] data);
        axil_read(SPAD_BASE + spad_addr, data);
    endtask

    task automatic spad_checksum(
        input [31:0] base_addr,
        input int unsigned words,
        output [31:0] csum
    );
        logic [31:0] w;
        csum = 32'd0;
        for (int unsigned i = 0; i < words; i++) begin
            spad_read(base_addr + (i * 4), w);
            csum = csum ^ ((w << (i % 13)) | (w >> (32 - (i % 13))));
            csum = csum + w + i;
        end
    endtask

    task automatic dma_reg_xfer(
        input bit is_store,
        input [63:0] ext_addr,
        input [31:0] spad_addr,
        input [31:0] words
    );
        logic [31:0] dmast;
        int unsigned guard = 0;
        axil_write(REG_DMA_EXT_HI, ext_addr[63:32]);
        axil_write(REG_DMA_EXT, ext_addr[31:0]);
        axil_write(REG_DMA_SPAD, spad_addr);
        axil_write(REG_DMA_LEN, words);
        axil_write(REG_DMA_CTRL, is_store ? 32'd3 : 32'd1);
        do begin
            repeat (5) @(posedge aclk);
            axil_read(REG_DMA_STATUS, dmast);
            if (++guard > 20000) fail("dma_reg_xfer timeout");
        end while (dmast[0] === 1'b1 || dmast[1] !== 1'b1);
        if (dmast[2] !== 1'b0)
            fail($sformatf("dma_reg_xfer error status=0x%08h", dmast));
    endtask

    task automatic run_direct_cmd(
        input [7:0]  op,
        input [31:0] src0,
        input [31:0] src1,
        input [31:0] dst,
        input [31:0] len,
        input [31:0] m_sz,
        input [31:0] n_sz,
        input [31:0] k_w,
        input [31:0] quant_act,
        input [31:0] bias_base,
        input [31:0] post_ctrl,
        output [31:0] res_out,
        output [31:0] st_out
    );
        logic [31:0] err;
        int unsigned guard = 0;
        axil_write(REG_STATUS, 32'h0000_0006);
        axil_write(REG_IRQ_STATUS, 32'h1);
        axil_write(REG_OP_MODE, {24'd0, op});
        axil_write(REG_SRC0_BASE, src0);
        axil_write(REG_SRC1_BASE, src1);
        axil_write(REG_DST_BASE, dst);
        axil_write(REG_LENGTH, len);
        axil_write(REG_M_SIZE, m_sz);
        axil_write(REG_N_SIZE, n_sz);
        axil_write(REG_K_WORDS, k_w);
        axil_write(REG_QUANT_ACT, quant_act);
        axil_write(REG_BIAS_BASE, bias_base);
        axil_write(REG_POST_CTRL, post_ctrl);
        axil_write(REG_CTRL, 32'd1);
        do begin
            repeat (5) @(posedge aclk);
            axil_read(REG_STATUS, st_out);
            if (++guard > 40000) fail($sformatf("direct_cmd op=0x%02x timeout", op));
        end while (st_out[0] === 1'b1 || st_out[1] !== 1'b1);
        if (st_out[2] !== 1'b0) begin
            axil_read(REG_ERROR_CODE, err);
            fail($sformatf("direct_cmd op=0x%02x error st=0x%08h err=0x%08h", op, st_out, err));
        end
        axil_read(REG_RESULT, res_out);
    endtask

    // ---- ABI-v7 CMDQ Helpers -----------------------------------------------
    logic [31:0] g_cmdq_base = 32'h0004_0000;
    logic [31:0] g_cplq_base = 32'h0004_4000;
    int unsigned g_cmdq_slots = 32;
    int unsigned g_cplq_slots = 32;
    int unsigned g_cmd_tail_idx = 0;
    int unsigned g_cpl_head_idx = 0;

    task automatic cmdq_init(
        input [31:0] cmdq_base,
        input int unsigned cmdq_slots,
        input [31:0] cplq_base,
        input int unsigned cplq_slots,
        input [31:0] cmd_ctrl_val
    );
        g_cmdq_base    = cmdq_base;
        g_cplq_base    = cplq_base;
        g_cmdq_slots   = cmdq_slots;
        g_cplq_slots   = cplq_slots;
        g_cmd_tail_idx = 0;
        g_cpl_head_idx = 0;
        axil_write(REG_STATUS, 32'h0000_0006);
        axil_write(REG_IRQ_STATUS, 32'h1);
        axil_write(REG_CMDQ_SIZE, 32'd0);
        axil_write(REG_CPLQ_SIZE, 32'd0);
        axil_write(REG_CMD_CTRL, cmd_ctrl_val);
        axil_write(REG_CMDQ_BASE_HI, 32'd0);
        axil_write(REG_CMDQ_BASE_LO, cmdq_base);
        axil_write(REG_CMDQ_SIZE, cmdq_slots);
        axil_write(REG_CMDQ_HEAD, 32'd0);
        axil_write(REG_CMDQ_TAIL, 32'd0);
        axil_write(REG_CPLQ_BASE_HI, 32'd0);
        axil_write(REG_CPLQ_BASE_LO, cplq_base);
        axil_write(REG_CPLQ_SIZE, cplq_slots);
        axil_write(REG_CPLQ_HEAD, 32'd0);
        axil_write(REG_CPLQ_TAIL, 32'd0);
    endtask

    task automatic cmdq_write_desc_v7(
        input [15:0] task_id,
        input [7:0]  op,
        input [31:0] src0,
        input [31:0] src1,
        input [31:0] bias_base,
        input [31:0] dst,
        input [15:0] m_size,
        input [15:0] n_size,
        input [31:0] extent,
        input [7:0]  flags,
        input [31:0] aux0,
        input [4:0]  shift,
        input [1:0]  act,
        input [31:0] src0_stride,
        input [31:0] src1_stride,
        input [31:0] dst_stride,
        input [15:0] batch_cnt,
        input [15:0] head_cnt,
        input [15:0] wait_mask,
        input [15:0] sig_mask,
        input [15:0] clr_mask
    );
        logic [31:0] base;
        base = g_cmdq_base + ((g_cmd_tail_idx % g_cmdq_slots) * 64);
        spad_write(base + 32'h00, {task_id, 8'd0, op});
        spad_write(base + 32'h04, src0);
        spad_write(base + 32'h08, src1);
        spad_write(base + 32'h0c, bias_base);
        spad_write(base + 32'h10, dst);
        spad_write(base + 32'h14, {n_size, m_size});
        spad_write(base + 32'h18, extent);
        spad_write(base + 32'h1c, {24'd0, flags});
        spad_write(base + 32'h20, aux0);
        spad_write(base + 32'h24, {25'd0, act, shift});
        spad_write(base + 32'h28, src0_stride);
        spad_write(base + 32'h2c, src1_stride);
        spad_write(base + 32'h30, dst_stride);
        spad_write(base + 32'h34, {head_cnt, batch_cnt});
        spad_write(base + 32'h38, {sig_mask, wait_mask});
        spad_write(base + 32'h3c, {clr_mask, 16'd7});
        g_cmd_tail_idx = (g_cmd_tail_idx + 1) % g_cmdq_slots;
    endtask

    task automatic cmdq_submit_and_wait(
        input int unsigned count,
        input bit allow_errors,
        output [31:0] last_status,
        output [31:0] last_result,
        output [31:0] last_elems
    );
        logic [31:0] cpl_tail, st, cbase;
        logic [31:0] c_tid, c_st, c_res, c_elem;
        int unsigned guard = 0;
        int unsigned expected_tail;
        axil_write(REG_CMDQ_TAIL, g_cmd_tail_idx);
        axil_write(REG_DOORBELL, 32'd1);
        expected_tail = (g_cpl_head_idx + count) % g_cplq_slots;
        do begin
            repeat (10) @(posedge aclk);
            axil_read(REG_CPLQ_TAIL, cpl_tail);
            if (++guard > 40000) fail("cmdq_submit_and_wait timeout");
        end while (cpl_tail !== expected_tail);
        guard = 0;
        do begin
            axil_read(REG_STATUS, st);
            if (++guard > 5000) fail("cmdq idle wait timeout");
        end while (st[0] === 1'b1);

        for (int unsigned i = 0; i < count; i++) begin
            cbase = g_cplq_base + (((g_cpl_head_idx + i) % g_cplq_slots) * 16);
            spad_read(cbase + 32'h00, c_tid);
            spad_read(cbase + 32'h04, c_st);
            spad_read(cbase + 32'h08, c_res);
            spad_read(cbase + 32'h0c, c_elem);
            if (!allow_errors && (c_st[7:4] !== 4'd0 || c_st[2] === 1'b1)) begin
                fail($sformatf("CMDQ completion[%0d] error tid=0x%04x st=0x%08h res=0x%08h",
                              i, c_tid[15:0], c_st, c_res));
            end
            last_status = c_st;
            last_result = c_res;
            last_elems  = c_elem;
        end
        g_cpl_head_idx = expected_tail;
        axil_write(REG_CPLQ_HEAD, g_cpl_head_idx);
    endtask

    // ---- Bit-Exact Golden Math Functions -----------------------------------
    function automatic signed [31:0] golden_dot4(input [31:0] a, input [31:0] b);
        logic signed [7:0] a0, a1, a2, a3, b0, b1, b2, b3;
        a0 = a[7:0];   a1 = a[15:8];  a2 = a[23:16]; a3 = a[31:24];
        b0 = b[7:0];   b1 = b[15:8];  b2 = b[23:16]; b3 = b[31:24];
        return ($signed(a0) * $signed(b0)) + ($signed(a1) * $signed(b1)) +
               ($signed(a2) * $signed(b2)) + ($signed(a3) * $signed(b3));
    endfunction

    function automatic [31:0] golden_postprocess_i32(
        input signed [63:0] acc,
        input [4:0] shift,
        input [1:0] act
    );
        logic signed [63:0] v;
        v = acc >>> shift;
        if (act == 2'd1 && v < 0) v = 64'sd0;
        else if (act == 2'd2) begin
            if (v < 0) v = 64'sd0;
            else if (v > 64'sd6) v = 64'sd6;
        end
        if (v > 64'sh0000_0000_7fff_ffff) return 32'h7fff_ffff;
        if (v < -64'sd2147483648) return 32'h8000_0000;
        return v[31:0];
    endfunction

    function automatic [31:0] golden_fp16_mul_fp32(input [15:0] a, input [15:0] b);
        logic [4:0] ae, be;
        logic [9:0] af, bf;
        logic [10:0] asig, bsig;
        logic [21:0] prod;
        logic [31:0] norm;
        logic rsign;
        int ascale, bscale, pscale, pmsb, rexp;
        logic [7:0] expf;
        ae = a[14:10]; be = b[14:10]; af = a[9:0]; bf = b[9:0];
        rsign = a[15] ^ b[15];
        if ((ae == 5'h1f && af != 0) || (be == 5'h1f && bf != 0) ||
            (ae == 5'h1f && be == 5'h00 && bf == 0) || (be == 5'h1f && ae == 5'h00 && af == 0))
            return 32'h7fc0_0000;
        if (ae == 5'h1f || be == 5'h1f)
            return {rsign, 8'hff, 23'b0};
        asig = (ae == 0) ? {1'b0, af} : {1'b1, af};
        ascale = (ae == 0) ? -24 : (int'(ae) - 25);
        bsig = (be == 0) ? {1'b0, bf} : {1'b1, bf};
        bscale = (be == 0) ? -24 : (int'(be) - 25);
        if (asig == 0 || bsig == 0) return {rsign, 31'b0};
        prod = asig * bsig;
        pscale = ascale + bscale;
        pmsb = 0;
        for (int i = 0; i < 22; i++) if (prod[i]) pmsb = i;
        rexp = pscale + pmsb;
        norm = {10'b0, prod} << (23 - pmsb);
        expf = rexp + 127;
        return {rsign, expf, norm[22:0]};
    endfunction

    function automatic [31:0] golden_bf16_mul_fp32(input [15:0] a, input [15:0] b);
        logic [7:0] ae, be, expf;
        logic [6:0] af, bf;
        logic [7:0] asig, bsig;
        logic [15:0] prod;
        logic [31:0] norm;
        logic rsign;
        int ascale, bscale, pscale, pmsb, rexp;
        ae = a[14:7]; be = b[14:7]; af = a[6:0]; bf = b[6:0];
        rsign = a[15] ^ b[15];
        if ((ae == 8'hff && af != 0) || (be == 8'hff && bf != 0) ||
            (ae == 8'hff && be == 8'h00 && bf == 0) || (be == 8'hff && ae == 8'h00 && af == 0))
            return 32'h7fc0_0000;
        if (ae == 8'hff || be == 8'hff)
            return {rsign, 8'hff, 23'b0};
        asig = (ae == 0) ? {1'b0, af} : {1'b1, af};
        ascale = (ae == 0) ? -133 : (int'(ae) - 134);
        bsig = (be == 0) ? {1'b0, bf} : {1'b1, bf};
        bscale = (be == 0) ? -133 : (int'(be) - 134);
        if (asig == 0 || bsig == 0) return {rsign, 31'b0};
        prod = {8'b0, asig} * {8'b0, bsig};
        pscale = ascale + bscale;
        pmsb = 0;
        for (int i = 0; i < 16; i++) if (prod[i]) pmsb = i;
        rexp = pscale + pmsb;
        if (rexp > 127) return {rsign, 8'hff, 23'b0};
        norm = {16'b0, prod} << (23 - pmsb);
        expf = rexp + 127;
        return {rsign, expf, norm[22:0]};
    endfunction

    function automatic [27:0] fp32_shift_right_jam(input [27:0] val, input int amt);
        logic jam;
        logic [27:0] sh;
        jam = 1'b0;
        if (amt >= 28) begin
            jam = |val;
            sh = 28'b0;
        end else if (amt <= 0) begin
            sh = val;
        end else begin
            sh = val >> amt;
            for (int k = 0; k < 28; k++) if (k < amt) jam = jam | val[k];
        end
        sh[0] = sh[0] | jam;
        return sh;
    endfunction

    function automatic [31:0] golden_fp32_add(input [31:0] a, input [31:0] b);
        logic sa, sb, rs, anan, bnan, ainf, binf, azero, bzero, rinc;
        logic [7:0] eaf, ebf, rexp;
        logic [22:0] fa, fb;
        logic [23:0] siga, sigb;
        logic [27:0] lext, sraw, sext, aext, dext, wnorm, wext;
        logic [24:0] rsig;
        int ea, eb, lexp, sexp, enorm, ework, eovf, samt, nshift;
        sa = a[31]; sb = b[31]; eaf = a[30:23]; ebf = b[30:23]; fa = a[22:0]; fb = b[22:0];
        anan = (&eaf) && (|fa); bnan = (&ebf) && (|fb);
        ainf = (&eaf) && !(|fa); binf = (&ebf) && !(|fb);
        azero = !(|eaf) && !(|fa); bzero = !(|ebf) && !(|fb);
        if (anan || bnan || (ainf && binf && (sa != sb))) return 32'h7fc0_0000;
        if (ainf) return {sa, 8'hff, 23'b0};
        if (binf) return {sb, 8'hff, 23'b0};
        if (azero && bzero) return {sa & sb, 31'b0};
        if (azero) return b;
        if (bzero) return a;
        siga = {|eaf, fa}; sigb = {|ebf, fb};
        ea = (eaf == 0) ? -126 : (int'(eaf) - 127);
        eb = (ebf == 0) ? -126 : (int'(ebf) - 127);
        if ((ea > eb) || ((ea == eb) && (siga >= sigb))) begin
            lext = {1'b0, siga, 3'b000}; sraw = {1'b0, sigb, 3'b000};
            lexp = ea; sexp = eb; rs = sa;
        end else begin
            lext = {1'b0, sigb, 3'b000}; sraw = {1'b0, siga, 3'b000};
            lexp = eb; sexp = ea; rs = sb;
        end
        samt = lexp - sexp;
        sext = fp32_shift_right_jam(sraw, samt);
        aext = lext + sext;
        dext = lext - sext;
        if (sa == sb) begin
            if (aext[27]) begin wnorm = fp32_shift_right_jam(aext, 1); enorm = lexp + 1; end
            else begin wnorm = aext; enorm = lexp; end
        end else begin
            if (dext == 28'd0) return 32'b0;
            nshift = 0;
            for (int k = 26; k >= 0; k--) begin
                if (dext[k]) begin nshift = 26 - k; break; end
            end
            wnorm = dext << nshift;
            enorm = lexp - nshift;
        end
        if (enorm < -126) begin wext = fp32_shift_right_jam(wnorm, -126 - enorm); ework = -126; end
        else begin wext = wnorm; ework = enorm; end
        rinc = wext[2] && (wext[1] || wext[0] || wext[3]);
        rsig = {1'b0, wext[26:3]} + {24'b0, rinc};
        eovf = ework + 1;
        if (rsig[23] && (ework == -126)) begin
            rexp = 8'd1; return {rs, rexp, rsig[22:0]};
        end else if (rsig[24]) begin
            if (eovf > 127) return {rs, 8'hff, 23'b0};
            rexp = eovf + 127; return {rs, rexp, 23'b0};
        end else if (ework > 127) begin
            return {rs, 8'hff, 23'b0};
        end else if ((ework == -126) && !rsig[23]) begin
            return {rs, 8'b0, rsig[22:0]};
        end else begin
            rexp = ework + 127; return {rs, rexp, rsig[22:0]};
        end
    endfunction

    // ---- Test Suite Includes (Gates 1-5) -----------------------------------
    `include "smoke/gls_smoke_tests.svh"
    `include "compute/gls_compute_tests.svh"
    `include "integration/gls_icg_integration_tests.svh"
    `include "random/gls_random_tests.svh"

    task automatic check_monitors_and_finish();
        if (dut.u_gls_top_monitor.xz_violations > 0)
            fail($sformatf("post-reset X/Z violations=%0d", dut.u_gls_top_monitor.xz_violations));
        if (dut.u_gls_top_monitor.proto_violations > 0)
            fail($sformatf("AXI protocol violations=%0d", dut.u_gls_top_monitor.proto_violations));
`ifdef GLS_BIND_ICG
        icg_matrix_ctrl.print_stats();
        icg_matrix_acc.print_stats();
        icg_scalar_int8.print_stats();
        icg_fpu_dot.print_stats();
        icg_sfu.print_stats();
        icg_cnn_lb.print_stats();
        icg_kv_cache.print_stats();
        if (icg_matrix_ctrl.glitch_events > 0 || icg_matrix_acc.glitch_events > 0 ||
            icg_scalar_int8.glitch_events > 0 || icg_fpu_dot.glitch_events > 0 ||
            icg_sfu.glitch_events > 0 || icg_cnn_lb.glitch_events > 0 ||
            icg_kv_cache.glitch_events > 0)
            fail("ICG glitch event detected");
        if (icg_matrix_ctrl.en_xz_cycles > 0 || icg_matrix_acc.en_xz_cycles > 0 ||
            icg_scalar_int8.en_xz_cycles > 0 || icg_fpu_dot.en_xz_cycles > 0 ||
            icg_sfu.en_xz_cycles > 0 || icg_cnn_lb.en_xz_cycles > 0 ||
            icg_kv_cache.en_xz_cycles > 0)
            fail("ICG EN X/Z detected");
`endif
        $display("GLS_PASS test=%s seed=%0d cycles=%0d xz_viol=0 proto_viol=0",
                 gls_test, gls_seed, sim_cycles);
        if (trace_fd != 0) $fclose(trace_fd);
        $finish;
    endtask

    initial begin
        hard_reset(20);
        case (gls_test)
            "g1_reset_csr":                  test_g1_reset_csr();
            "g1_spad_dma":                   test_g1_spad_dma();
            "g1_xz_sram_init":               test_g1_xz_sram_init();
            "g2_scalar_int8":                test_g2_scalar_int8();
            "g2_matrix_array":               test_g2_matrix_array();
            "g2_fpu_fp16_bf16":              test_g2_fpu_fp16_bf16();
            "g2_sfu":                        test_g2_sfu();
            "g2_cnn":                        test_g2_cnn();
            "g2_kv_cache":                   test_g2_kv_cache();
            "g3_icg_lifecycle":              test_g3_icg_lifecycle();
            "g4_e2e_dma_backpressure":       test_g4_e2e_dma_backpressure();
            "g4_multi_engine_bank_conflict": test_g4_multi_engine_bank_conflict();
            "g4_mid_compute_reset":          test_g4_mid_compute_reset();
            "g4_gpt2_vision_subgraphs":      test_g4_gpt2_vision_subgraphs();
            "g5_random_mixed":               test_g5_random_mixed();
            "g5_random_reset_fault":         test_g5_random_reset_fault();
            default: fail($sformatf("Unknown +GLS_TEST=%s", gls_test));
        endcase
        check_monitors_and_finish();
    end
endmodule
