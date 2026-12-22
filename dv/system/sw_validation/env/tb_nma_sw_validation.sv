`timescale 1ns/1ps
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
    import nma_sw_dpi_pkg::*;
    import nma_sw_validation_tests_pkg::*;

    logic aclk, aresetn, ddr_resetn, irq;
    logic allow_m_axi_error;
    logic sys_aresetn_drv, sys_ddr_resetn_drv, sys_allow_err_drv;

    ai_axil_if     axil(aclk, aresetn);
    ai_axi4_if     axi4(aclk, aresetn);
    ai_sys_ctrl_if sys_ctrl(aclk, irq, sys_aresetn_drv, sys_ddr_resetn_drv, sys_allow_err_drv);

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

    // Hold the first payload address request for 100 cycles. Both sides
    // of the DDR model see the same handshake; no transfer is fabricated.
    string sw_test;
    int unsigned sw_case;
    int unsigned ar_hold_cycles = 0, aw_hold_cycles = 0;
    bit hold_ar_test, hold_aw_test, hold_arb_test;
    wire mem_arready, mem_awready;
    initial begin
        if ($value$plusargs("SW_TEST=%s", sw_test) && sw_test == "phase8" &&
            $value$plusargs("SW_CASE=%d", sw_case)) begin
            hold_arb_test = sw_case == 0 || (sw_case >= 100 && sw_case % 10 == 1);
            hold_ar_test = hold_arb_test || sw_case == 1 ||
                           (sw_case >= 100 && sw_case % 10 == 0 && (sw_case / 10) % 2 == 0);
            hold_aw_test = sw_case == 2 ||
                           (sw_case >= 100 && sw_case % 10 == 0 && (sw_case / 10) % 2 == 1);
        end
    end
    wire hold_ar = hold_ar_test && ar_hold_cycles < (hold_arb_test ? 500 : 100) &&
                   (ar_hold_cycles != 0 || (axi4.arvalid && axi4.arid != 0));
    wire hold_aw = hold_aw_test && aw_hold_cycles < 100 &&
                   (aw_hold_cycles != 0 || axi4.awvalid);
    always @(posedge aclk) begin
        if (hold_ar) ar_hold_cycles <= ar_hold_cycles + 1;
        if (hold_aw) aw_hold_cycles <= aw_hold_cycles + 1;
    end
    assign axi4.arready = mem_arready && !hold_ar;
    assign axi4.awready = mem_awready && !hold_aw;

    // Check all stalled address phases, including abort and arbitration.
    assert property (@(posedge aclk) disable iff (!aresetn)
        axi4.arvalid && !axi4.arready |=> axi4.arvalid &&
        $stable({axi4.arid, axi4.araddr, axi4.arlen, axi4.arsize, axi4.arburst}))
        else `uvm_error("PHASE8_AR_STABILITY", "AR changed while stalled")
    assert property (@(posedge aclk) disable iff (!aresetn)
        axi4.awvalid && !axi4.awready |=> axi4.awvalid &&
        $stable({axi4.awid, axi4.awaddr, axi4.awlen, axi4.awsize, axi4.awburst}))
        else `uvm_error("PHASE8_AW_STABILITY", "AW changed while stalled")
    assert property (@(posedge aclk) disable iff (!aresetn)
        dut.dma_m_axi_arvalid |-> dut.dma_u.plan_words_comb != 0)
        else `uvm_error("PHASE8_DMA_PROGRESS", "Non-empty DMA planned zero words")

    int unsigned arb_collision_cycles, abort_ar_cycles, abort_aw_cycles, abort_outstanding_cycles;
    always @(posedge aclk) if (aresetn) begin
        if (axi4.arvalid && !axi4.arready && axi4.arid != 0 && dut.axi_desc_m_axi_arvalid)
            arb_collision_cycles++;
        if (dut.core_abort && axi4.arvalid && !axi4.arready) abort_ar_cycles++;
        if (dut.core_abort && axi4.awvalid && !axi4.awready) abort_aw_cycles++;
        if (dut.core_abort && dut.dma_u.rd_outstanding != 0) abort_outstanding_cycles++;
    end
    final begin
        $display("[PHASE8_PROTOCOL_HITS] arbitration=%0d abort_ar=%0d abort_aw=%0d abort_outstanding=%0d",
                 arb_collision_cycles, abort_ar_cycles, abort_aw_cycles, abort_outstanding_cycles);
    end
    cover property (@(posedge aclk) disable iff (!aresetn)
        axi4.arvalid && !axi4.arready && axi4.arid != 0 && dut.axi_desc_m_axi_arvalid);
    cover property (@(posedge aclk) disable iff (!aresetn)
        dut.core_abort && axi4.arvalid && !axi4.arready);
    cover property (@(posedge aclk) disable iff (!aresetn)
        dut.core_abort && axi4.awvalid && !axi4.awready);
    cover property (@(posedge aclk) disable iff (!aresetn)
        dut.core_abort && dut.dma_u.rd_outstanding != 0);

    // Passive cycle/AXI observations for Phase 11. Host DDR writes are
    // outside AXI4 DMA accounting; a read beat is counted at its AxSIZE.
    logic [2:0] obs_rsize[16], obs_wsize;
    wire [31:0] obs_depth = (dut.cmdq_tail >= dut.processor_cmdq_head) ?
        dut.cmdq_tail - dut.processor_cmdq_head :
        dut.cmdq_size - dut.processor_cmdq_head + dut.cmdq_tail;
    always @(posedge aclk) if (aresetn && sys_ctrl.perf_observe) begin
        sys_ctrl.obs_cycles++;
        sys_ctrl.obs_queue_sum += obs_depth;
        if (obs_depth > sys_ctrl.obs_queue_peak) sys_ctrl.obs_queue_peak = obs_depth;
        if (dut.desc_done) sys_ctrl.obs_desc++;
        if (dut.cpl_done) sys_ctrl.obs_cpl++;
        if (dut.dma_busy && dut.core_busy) sys_ctrl.obs_overlap++;
        if (dut.dma_busy && dut.matrix_busy) sys_ctrl.obs_matrix_overlap++;
        if ((axi4.arvalid && axi4.arid != 0 && !axi4.arready) ||
            (axi4.awvalid && !axi4.awready) ||
            (axi4.rvalid && axi4.rid != 0 && !axi4.rready) ||
            (axi4.wvalid && !axi4.wready)) sys_ctrl.obs_dma_stall++;
        if ((dut.dma_spad_valid || dut.dma_spad_line_valid) &&
            (dut.banked_read_valid || dut.matrix_line_valid ||
             (dut.core_spad_valid && (dut.dma_spad_line_valid ||
              dut.core_spad_addr[3:2] == dut.dma_spad_addr_o[3:2]))))
            sys_ctrl.obs_spad_contention++;
        if (dut.spad_subsystem_u.scratchpad_u.host_conflict) sys_ctrl.obs_host_conflict++;
        if (axi4.arvalid && axi4.arready) obs_rsize[axi4.arid] = axi4.arsize;
        if (axi4.awvalid && axi4.awready) obs_wsize = axi4.awsize;
        if (axi4.rvalid && axi4.rready && axi4.rid != 0)
            sys_ctrl.obs_read_bus += 64'd1 << obs_rsize[axi4.rid];
        if (axi4.wvalid && axi4.wready) begin
            sys_ctrl.obs_write_bus += 64'd1 << obs_wsize;
            sys_ctrl.obs_write_valid += $countones(axi4.wstrb);
        end
    end

    // 512 KiB DDR model (131072 x 32-bit words) with high-addr alias for 64-bit pointer tests
    axi_memory_model #(
        .WORDS(131072),
        .ALLOW_HIGH_ADDR_ALIAS(1'b1)
    ) axi_mem_u (
        .clk(aclk), .resetn(ddr_resetn),
        .arvalid(axi4.arvalid && !hold_ar), .arid(axi4.arid), .araddr(axi4.araddr), .arlen(axi4.arlen), .arsize(axi4.arsize), .arburst(axi4.arburst), .arready(mem_arready),
        .rid(axi4.rid), .rdata(axi4.rdata), .rresp(axi4.rresp), .rlast(axi4.rlast), .rvalid(axi4.rvalid), .rready(axi4.rready),
        .awvalid(axi4.awvalid && !hold_aw), .awid(axi4.awid), .awaddr(axi4.awaddr), .awlen(axi4.awlen), .awsize(axi4.awsize), .awburst(axi4.awburst), .awready(mem_awready),
        .wvalid(axi4.wvalid), .wdata(axi4.wdata), .wstrb(axi4.wstrb), .wlast(axi4.wlast), .wready(axi4.wready),
        .bresp(axi4.bresp), .bid(axi4.bid), .bvalid(axi4.bvalid), .bready(axi4.bready)
    );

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

    always @(sys_aresetn_drv)    aresetn           = sys_aresetn_drv;
    always @(sys_ddr_resetn_drv) ddr_resetn        = sys_ddr_resetn_drv;
    always @(sys_allow_err_drv)  allow_m_axi_error = sys_allow_err_drv;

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
        uvm_config_db#(int unsigned)::set(null, "*", "dma_max_burst_beats", `AI_DMA_MAX_BURST_BEATS);
        run_test();
    end
    assign sys_ctrl.r5_phase[0]=dut.matrix_busy &&
        dut.compute_cluster_u.tensor_matrix_u.col_tile_r==3 &&
        dut.compute_cluster_u.tensor_matrix_u.output_write_accepted;
    assign sys_ctrl.r5_phase[1]=dut.sfu_busy &&
        dut.compute_cluster_u.tensor_sfu_u.stream_u.is_residual &&
        dut.compute_cluster_u.tensor_sfu_u.stream_u.wr_fire;
    assign sys_ctrl.r5_phase[2]=dut.sfu_busy &&
        dut.compute_cluster_u.tensor_sfu_u.stream_u.is_ln &&
        dut.compute_cluster_u.tensor_sfu_u.stream_u.spad_valid &&
        !dut.compute_cluster_u.tensor_sfu_u.stream_u.spad_write &&
        dut.compute_cluster_u.tensor_sfu_u.stream_u.spad_ready;
    // R5 passive extension. Original checker and assertions stay intact.
    bit r5_trace_enabled;
    initial r5_trace_enabled=$test$plusargs("R5_TRACE");
    always @(posedge aclk) if (aresetn && r5_trace_enabled) begin
        if (dut.launch_valid)
            $display("[R5_DUT_LAUNCH] tick=%0d op=%0d id=%0d shift=%0d act=%0d",
                $time/10,dut.launch_op,dut.parallel_compute_dispatcher_u.launch_task_id,
                dut.launch_shift,dut.launch_activation);
        if (dut.core_abort)
            $display("[R5_DUT_ABORT] tick=%0d matrix=%0d col=%0d sfu=%0d ew=%0d op=%0d",
                $time/10,dut.matrix_busy,dut.compute_cluster_u.tensor_matrix_u.col_tile_r,
                dut.sfu_busy,dut.compute_cluster_u.tensor_sfu_u.stream_u.ew_elem_r,
                dut.compute_cluster_u.tensor_sfu_u.stream_u.op_r);
    end
endmodule
