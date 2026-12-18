`timescale 1ns/1ps
`ifdef NMA_USE_BUILD_CONFIG
`include "nma_build_config.svh"
`ifndef AI_SPAD_WORDS_PER_BANK
  `define AI_SPAD_WORDS_PER_BANK `NMA_SPAD_WORDS_PER_BANK
`endif
`ifndef AI_ENABLE_CNM
  `define AI_ENABLE_CNM `NMA_ENABLE_CNM
`endif
`ifndef AI_ENABLE_MATRIX_B_CACHE
  `define AI_ENABLE_MATRIX_B_CACHE `NMA_ENABLE_MATRIX_B_CACHE
`endif
`ifndef AI_DMA_MAX_BURST_BEATS
  `define AI_DMA_MAX_BURST_BEATS `NMA_DMA_MAX_BURST_BEATS
`endif
`endif
`ifndef AI_SPAD_WORDS_PER_BANK
`define AI_SPAD_WORDS_PER_BANK 32768
`endif
`ifndef AI_ENABLE_CNM
`define AI_ENABLE_CNM 1
`endif
`ifndef AI_ENABLE_MATRIX_B_CACHE
`define AI_ENABLE_MATRIX_B_CACHE 1
`endif
`ifndef AI_DMA_MAX_BURST_BEATS
`define AI_DMA_MAX_BURST_BEATS 16
`endif
module tb_ai_accel_uvm;
    import uvm_pkg::*;
    import ai_accel_uvm_types_pkg::*;
    import ai_accel_tests_pkg::*;

    logic aclk, aresetn, ddr_resetn, irq;
    logic allow_m_axi_error;
    logic sys_aresetn_drv, sys_ddr_resetn_drv, sys_allow_err_drv;

    ai_axil_if     axil(aclk, aresetn);
    ai_axi4_if     axi4(aclk, aresetn);
    ai_sys_ctrl_if sys_ctrl(aclk, irq, sys_aresetn_drv, sys_ddr_resetn_drv, sys_allow_err_drv);

    // Pure chip-IP port boundary instantiation (no internal whitebox taps here;
    // RTL whitebox probes are attached via dv/uvm/tb/ai_accel_whitebox_bind.sv).
    ai_accel_top #(
        .SPAD_WORDS_PER_BANK(`AI_SPAD_WORDS_PER_BANK),
        .DMA_MAX_BURST_BEATS(`AI_DMA_MAX_BURST_BEATS),
        .ENABLE_CNM(`AI_ENABLE_CNM),
        .ENABLE_MATRIX_B_CACHE(`AI_ENABLE_MATRIX_B_CACHE)
    ) dut (
        .aclk(aclk), .aresetn(aresetn),
        .s_axi_awaddr(axil.awaddr), .s_axi_awvalid(axil.awvalid), .s_axi_awready(axil.awready),
        .s_axi_wdata(axil.wdata), .s_axi_wstrb(axil.wstrb), .s_axi_wvalid(axil.wvalid), .s_axi_wready(axil.wready),
        .s_axi_bresp(axil.bresp), .s_axi_bvalid(axil.bvalid), .s_axi_bready(axil.bready),
        .s_axi_araddr(axil.araddr), .s_axi_arvalid(axil.arvalid), .s_axi_arready(axil.arready),
        .s_axi_rdata(axil.rdata), .s_axi_rresp(axil.rresp), .s_axi_rvalid(axil.rvalid), .s_axi_rready(axil.rready),
        .irq(irq),
        .m_axi_arvalid(axi4.arvalid), .m_axi_arid(axi4.arid), .m_axi_araddr(axi4.araddr), .m_axi_arlen(axi4.arlen), .m_axi_arsize(axi4.arsize), .m_axi_arburst(axi4.arburst),
        .m_axi_arcache(axi4.arcache), .m_axi_arprot(axi4.arprot), .m_axi_arqos(axi4.arqos), .m_axi_arlock(axi4.arlock), .m_axi_arready(axi4.arready),
        .m_axi_rid(axi4.rid), .m_axi_rdata(axi4.rdata), .m_axi_rresp(axi4.rresp), .m_axi_rlast(axi4.rlast), .m_axi_rvalid(axi4.rvalid), .m_axi_rready(axi4.rready),
        .m_axi_awvalid(axi4.awvalid), .m_axi_awid(axi4.awid), .m_axi_awaddr(axi4.awaddr), .m_axi_awlen(axi4.awlen), .m_axi_awsize(axi4.awsize), .m_axi_awburst(axi4.awburst),
        .m_axi_awcache(axi4.awcache), .m_axi_awprot(axi4.awprot), .m_axi_awqos(axi4.awqos), .m_axi_awlock(axi4.awlock), .m_axi_awready(axi4.awready),
        .m_axi_wdata(axi4.wdata), .m_axi_wstrb(axi4.wstrb), .m_axi_wlast(axi4.wlast), .m_axi_wvalid(axi4.wvalid), .m_axi_wready(axi4.wready),
        .m_axi_bid(axi4.bid), .m_axi_bresp(axi4.bresp), .m_axi_bvalid(axi4.bvalid), .m_axi_bready(axi4.bready)
    );

    // The small top-level DDR model can alias a high 64-bit address window
    // onto the same low-word backing array. This is enabled only here to test
    // v7 external macro child-list pointers with nonzero src1; the model's
    // default remains strict for standalone DMA block tests.
    axi_memory_model #(.ALLOW_HIGH_ADDR_ALIAS(1'b1)) axi_mem_u (
        .clk(aclk), .resetn(ddr_resetn),
        .arvalid(axi4.arvalid), .arid(axi4.arid), .araddr(axi4.araddr), .arlen(axi4.arlen), .arsize(axi4.arsize), .arburst(axi4.arburst), .arready(axi4.arready),
        .rid(axi4.rid), .rdata(axi4.rdata), .rresp(axi4.rresp), .rlast(axi4.rlast), .rvalid(axi4.rvalid), .rready(axi4.rready),
        .awvalid(axi4.awvalid), .awid(axi4.awid), .awaddr(axi4.awaddr), .awlen(axi4.awlen), .awsize(axi4.awsize), .awburst(axi4.awburst), .awready(axi4.awready),
        .wvalid(axi4.wvalid), .wdata(axi4.wdata), .wstrb(axi4.wstrb), .wlast(axi4.wlast), .wready(axi4.wready),
        .bresp(axi4.bresp), .bid(axi4.bid), .bvalid(axi4.bvalid), .bready(axi4.bready)
    );

    // Standard port-level AXI4 master protocol checker (valid for both RTL and gate-level).
    ai_axi_master_protocol_sva top_axi_master_protocol_sva_u (
        .clk(aclk), .resetn(aresetn),
        .arid(axi4.arid), .araddr(axi4.araddr), .arlen(axi4.arlen),
        .arsize(axi4.arsize), .arburst(axi4.arburst), .arcache(axi4.arcache),
        .arprot(axi4.arprot), .arqos(axi4.arqos), .arlock(axi4.arlock),
        .arvalid(axi4.arvalid), .arready(axi4.arready),
        .awid(axi4.awid), .awaddr(axi4.awaddr), .awlen(axi4.awlen),
        .awsize(axi4.awsize), .awburst(axi4.awburst), .awcache(axi4.awcache),
        .awprot(axi4.awprot), .awqos(axi4.awqos), .awlock(axi4.awlock),
        .awvalid(axi4.awvalid), .awready(axi4.awready),
        .wdata(axi4.wdata), .wstrb(axi4.wstrb), .wlast(axi4.wlast),
        .wvalid(axi4.wvalid), .wready(axi4.wready)
    );

    // Mirror Reactive AXI4 slave driver commands from sys_ctrl into axi_mem_u.
    always @(posedge aclk) begin
        if (sys_ctrl.slave_cfg_valid) begin
            axi_mem_u.arready_gap_cfg           <= sys_ctrl.arready_gap;
            axi_mem_u.awready_gap_cfg           <= sys_ctrl.awready_gap;
            axi_mem_u.read_gap_cfg              <= sys_ctrl.read_gap;
            axi_mem_u.ready_gap_cfg             <= sys_ctrl.wready_gap;
            axi_mem_u.transaction_jitter_enable <= sys_ctrl.jitter_enable ? 1 : 0;
            axi_mem_u.ooo_read_enable           <= sys_ctrl.ooo_read_enable ? 1 : 0;
            axi_mem_u.inject_read_error_word    <= sys_ctrl.inject_read_error_word;
            axi_mem_u.inject_write_error_word   <= sys_ctrl.inject_write_error_word;
            axi_mem_u.inject_read_error_id      <= sys_ctrl.inject_read_error_id;
            axi_mem_u.inject_read_resp_code     <= sys_ctrl.inject_read_resp_code;
            axi_mem_u.inject_write_resp_code    <= sys_ctrl.inject_write_resp_code;
        end
        if (sys_ctrl.ddr_wr_valid) begin
            axi_mem_u.mem[sys_ctrl.ddr_word_addr] <= sys_ctrl.ddr_wdata;
        end
    end

    assign sys_ctrl.ddr_rdata          = axi_mem_u.mem[sys_ctrl.ddr_word_addr];
    assign sys_ctrl.ooo_read_swaps_obs = axi_mem_u.ooo_read_swaps;

    // Forward sys_ctrl reset/error-allow updates while keeping aresetn/ddr_resetn
    // plain logic variables so legacy uvm_hdl_deposit sequences stay compatible.
    always @(sys_aresetn_drv)   aresetn           = sys_aresetn_drv;
    always @(sys_ddr_resetn_drv) ddr_resetn       = sys_ddr_resetn_drv;
    always @(sys_allow_err_drv) allow_m_axi_error = sys_allow_err_drv;

    initial begin aclk = 0; forever #5 aclk = ~aclk; end
    initial begin
        aresetn = 0;
        ddr_resetn = 0;
        allow_m_axi_error = 1'b0;
        repeat (8) @(posedge aclk);
        aresetn = 1;
        ddr_resetn = 1;
        sys_ctrl.aresetn = 1'b1;
        sys_ctrl.ddr_resetn = 1'b1;
    end
    initial begin
        uvm_config_db#(virtual ai_axil_if)::set(null, "*", "axil_vif", axil);
        uvm_config_db#(virtual ai_axi4_if)::set(null, "*", "axi4_vif", axi4);
        uvm_config_db#(virtual ai_sys_ctrl_if)::set(null, "*", "sys_vif", sys_ctrl);
        uvm_config_db#(int unsigned)::set(null, "*", "spad_words_per_bank", `AI_SPAD_WORDS_PER_BANK);
        run_test();
    end
endmodule
