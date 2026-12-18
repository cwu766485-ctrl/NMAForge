`timescale 1ns/1ps
// Standalone RTL whitebox probe bound to ai_accel_top.
// Keeps tb_ai_accel_uvm strictly on the standard chip-IP port boundary so
// gate-level netlist simulations can compile cleanly with +define+GATE_SIM.
`ifndef GATE_SIM
module ai_accel_whitebox_probe #(parameter integer ENABLE_CNM = 1, DMA_MAX_BURST_BEATS = 16) (
    input logic aclk,
    input logic aresetn
);
    import uvm_pkg::*;

    ai_compute_cluster_if compute_obs(aclk);

    assign compute_obs.aresetn = aresetn;
    assign compute_obs.core_busy = ai_accel_top.core_busy;
    assign compute_obs.processor_busy = ai_accel_top.processor_busy;
    assign compute_obs.cplq_full = ai_accel_top.regs_u.cpl_full;
    assign compute_obs.dma_busy = ai_accel_top.dma_busy;
    assign compute_obs.axi_backpressure =
        (ai_accel_top.m_axi_arvalid && !ai_accel_top.m_axi_arready) ||
        (ai_accel_top.m_axi_awvalid && !ai_accel_top.m_axi_awready) ||
        (ai_accel_top.m_axi_wvalid && !ai_accel_top.m_axi_wready);
    assign compute_obs.cmdq_depth =
        (ai_accel_top.cmdq_tail >= ai_accel_top.processor_cmdq_head) ?
        ai_accel_top.cmdq_tail - ai_accel_top.processor_cmdq_head :
        ai_accel_top.cmdq_size - ai_accel_top.processor_cmdq_head + ai_accel_top.cmdq_tail;
    assign compute_obs.launch_valid = ai_accel_top.launch_valid;
    assign compute_obs.launch_op = ai_accel_top.launch_op;
    assign compute_obs.launch_src0 = ai_accel_top.launch_src0;
    assign compute_obs.launch_src1 = ai_accel_top.launch_src1;
    assign compute_obs.launch_dst = ai_accel_top.launch_dst;
    assign compute_obs.launch_length = ai_accel_top.launch_length;
    assign compute_obs.launch_m = ai_accel_top.launch_m;
    assign compute_obs.launch_n = ai_accel_top.launch_n;
    assign compute_obs.launch_k = ai_accel_top.launch_k;
    assign compute_obs.launch_shift = ai_accel_top.launch_shift;
    assign compute_obs.launch_activation = ai_accel_top.launch_activation;
    assign compute_obs.launch_bias_base = ai_accel_top.launch_bias_base;
    assign compute_obs.launch_bias_enable = ai_accel_top.launch_bias_enable;
    assign compute_obs.launch_flags = ai_accel_top.launch_flags;
    assign compute_obs.launch_aux0 = ai_accel_top.launch_aux0;
    assign compute_obs.launch_src0_stride = ai_accel_top.launch_src0_stride;
    assign compute_obs.launch_src1_stride = ai_accel_top.launch_src1_stride;
    assign compute_obs.launch_dst_stride = ai_accel_top.launch_dst_stride;
    assign compute_obs.engine_busy = ai_accel_top.engine_busy;
    assign compute_obs.engine_done = ai_accel_top.engine_done;
    assign compute_obs.engine_error = ai_accel_top.engine_error;
    assign compute_obs.dut_abort_active = ai_accel_top.core_abort;
    assign compute_obs.engine_req_valid = ai_accel_top.compute_engine_req_valid;
    assign compute_obs.engine_req_ready = ai_accel_top.compute_engine_ready;
    assign compute_obs.engine_req_write = ai_accel_top.compute_engine_req_write;
    assign compute_obs.engine_req_addr = ai_accel_top.compute_engine_req_addr;
    assign compute_obs.engine_req_wdata = ai_accel_top.compute_engine_req_wdata;
    assign compute_obs.core_spad_valid = ai_accel_top.core_spad_valid;
    assign compute_obs.core_spad_addr = ai_accel_top.core_spad_addr;
    assign compute_obs.banked_valid = ai_accel_top.arb_banked_valid;
    assign compute_obs.cnm_valid = ai_accel_top.arb_cnm_valid;
    assign compute_obs.core_ready = ai_accel_top.arb_core_ready;
    assign compute_obs.banked_ready = ai_accel_top.arb_banked_ready;
    assign compute_obs.cnm_ready = ai_accel_top.arb_cnm_ready;
    assign compute_obs.rsp_valid = ai_accel_top.arb_rsp_valid;
    assign compute_obs.rsp_client = ai_accel_top.arb_rsp_client;
    assign compute_obs.request_client = ai_accel_top.arb_request_client;
    assign compute_obs.matrix_rsp_valid = ai_accel_top.banked_rsp_valid;
    assign compute_obs.cnm_rsp_valid = ai_accel_top.cnm_rsp_valid;
    assign compute_obs.cnm_request_valid = ai_accel_top.cnm_read_valid;
    assign compute_obs.cnm_request_ready = ai_accel_top.arb_cnm_ready;
    assign compute_obs.matrix_request_valid = ai_accel_top.banked_read_valid;
    if (ENABLE_CNM) begin : cnm_state_probe
        assign compute_obs.cnm_core_state = ai_accel_top.compute_cluster_u.g_cnm.banked_core_u.state_r;
        assign compute_obs.cnm_lane_state = {
            ai_accel_top.compute_cluster_u.g_cnm.banked_core_u.lc3.state_r,
            ai_accel_top.compute_cluster_u.g_cnm.banked_core_u.lc2.state_r,
            ai_accel_top.compute_cluster_u.g_cnm.banked_core_u.lc1.state_r,
            ai_accel_top.compute_cluster_u.g_cnm.banked_core_u.lc0.state_r
        };
    end else begin : no_cnm_state_probe
        assign compute_obs.cnm_core_state = 0;
        assign compute_obs.cnm_lane_state = 0;
    end
    assign compute_obs.matrix_banked_req_addr = ai_accel_top.banked_read_addr;
    assign compute_obs.cnm_req_addr[0] = ai_accel_top.cnm_read_addr0;
    assign compute_obs.cnm_req_addr[1] = ai_accel_top.cnm_read_addr1;
    assign compute_obs.cnm_req_addr[2] = ai_accel_top.cnm_read_addr2;
    assign compute_obs.cnm_req_addr[3] = ai_accel_top.cnm_read_addr3;
    assign compute_obs.parallel_queue_mode = ai_accel_top.parallel_queue_mode_r;
    assign compute_obs.desc_valid = ai_accel_top.desc_spad_valid;
    assign compute_obs.desc_ready = ai_accel_top.arb_desc_ready;
    assign compute_obs.descriptor_done = ai_accel_top.desc_done;
    assign compute_obs.descriptor_error = ai_accel_top.desc_error;
    assign compute_obs.descriptor_op = ai_accel_top.desc_op;
    assign compute_obs.descriptor_task_id = ai_accel_top.desc_task_id;
    assign compute_obs.launch_task_id = ai_accel_top.parallel_queue_mode_r ?
        ai_accel_top.parallel_compute_dispatcher_u.launch_task_id :
        ai_accel_top.command_processor_u.launch_task_id;
    assign compute_obs.event_valid = ai_accel_top.processor_event_valid;
    assign compute_obs.event_error = ai_accel_top.processor_event_error;
    assign compute_obs.event_error_code = ai_accel_top.processor_event_error_code;
    assign compute_obs.macro_child_fetch = ai_accel_top.command_processor_u.macro_child_fetch_r;
    assign compute_obs.legacy_queue_active = ai_accel_top.legacy_queue_active_r;
    assign compute_obs.cpl_valid = ai_accel_top.cpl_spad_valid;
    assign compute_obs.cpl_write = ai_accel_top.cpl_spad_write;
    assign compute_obs.cpl_ready = ai_accel_top.arb_cpl_ready;
    assign compute_obs.completion_start = ai_accel_top.cpl_start;
    assign compute_obs.completion_done = ai_accel_top.cpl_done;
    assign compute_obs.completion_base = ai_accel_top.cpl_base;
    assign compute_obs.completion_index = ai_accel_top.cpl_index;
    assign compute_obs.completion_task_id = ai_accel_top.cpl_task_id;
    assign compute_obs.completion_status = ai_accel_top.cpl_status;
    assign compute_obs.completion_error_code = ai_accel_top.cpl_error_code;
    assign compute_obs.completion_result = ai_accel_top.cpl_result;
    assign compute_obs.completion_elements = ai_accel_top.cpl_element_count;
    assign compute_obs.cplq_size = ai_accel_top.cplq_size;
    assign compute_obs.cplq_tail = ai_accel_top.processor_cplq_tail;
    assign compute_obs.core_spad_write = ai_accel_top.core_spad_write;
    assign compute_obs.matrix_line_valid = ai_accel_top.matrix_line_valid;
    assign compute_obs.matrix_line_write = ai_accel_top.matrix_line_write;
    assign compute_obs.matrix_line_ready = ai_accel_top.arb_core_line_ready;
    assign compute_obs.matrix_line_addr = ai_accel_top.matrix_line_addr;
    assign compute_obs.matrix_line_wdata = ai_accel_top.matrix_line_wdata;
    assign compute_obs.matrix_line_wstrb = ai_accel_top.matrix_line_wstrb;
    assign compute_obs.matrix_prefetch_active =
        ai_accel_top.compute_cluster_u.tensor_matrix_u.prefetch_active;
    assign compute_obs.matrix_a_cache_hit =
        ai_accel_top.compute_cluster_u.tensor_matrix_u.a_cache_initial_copy ||
        ai_accel_top.compute_cluster_u.tensor_matrix_u.a_cache_prefetch_copy;
    assign compute_obs.matrix_a_cache_hits =
        ai_accel_top.compute_cluster_u.tensor_matrix_u.perf_a_tile_cache_hits;
    assign compute_obs.matrix_prefetch_overlap_cycles =
        ai_accel_top.compute_cluster_u.tensor_matrix_u.perf_prefetch_overlap_cycles;
    assign compute_obs.host_valid = ai_accel_top.spad_req_valid;
    assign compute_obs.host_write = ai_accel_top.reg_req_write_raw;
    assign compute_obs.host_addr = ai_accel_top.reg_req_addr_local - 32'h0001_0000;
    assign compute_obs.host_wdata = ai_accel_top.reg_req_wdata_raw;
    assign compute_obs.host_wstrb = ai_accel_top.reg_req_wstrb_raw;
    assign compute_obs.host_access_ok =
        ai_accel_top.spad_subsystem_u.scratchpad_u.host_access_ok &&
        ai_accel_top.spad_subsystem_u.host_prot_allow;
    assign compute_obs.selected_spad_valid = ai_accel_top.spad_compute_valid_mux;
    assign compute_obs.selected_spad_write = ai_accel_top.spad_compute_write_mux;
    assign compute_obs.selected_spad_addr = ai_accel_top.spad_compute_addr_mux;
    assign compute_obs.selected_spad_wdata = ai_accel_top.spad_compute_wdata_mux;
    assign compute_obs.selected_spad_ready =
        (ai_accel_top.arb_request_client == 3'd0) ? ai_accel_top.arb_desc_ready :
        (ai_accel_top.arb_request_client == 3'd1) ? ai_accel_top.arb_cpl_ready :
        (ai_accel_top.arb_request_client == 3'd2) ? ai_accel_top.arb_core_ready :
        (ai_accel_top.arb_request_client == 3'd4) ? ai_accel_top.arb_dma_ready : 1'b0;
    assign compute_obs.selected_spad_access_ok =
        ai_accel_top.spad_subsystem_u.scratchpad_u.compute_access_ok &&
        ai_accel_top.spad_subsystem_u.compute_prot_allow;
    assign compute_obs.selected_line_valid = ai_accel_top.spad_line_valid;
    assign compute_obs.selected_line_write = ai_accel_top.spad_line_write;
    assign compute_obs.selected_line_addr = ai_accel_top.spad_line_addr;
    assign compute_obs.selected_line_wdata = ai_accel_top.spad_line_wdata;
    assign compute_obs.selected_line_wstrb = ai_accel_top.spad_line_wstrb;
    assign compute_obs.selected_line_ready =
        (ai_accel_top.arb_request_client == 3'd2) ? ai_accel_top.arb_core_line_ready :
        (ai_accel_top.arb_request_client == 3'd4) ? ai_accel_top.arb_dma_line_ready : 1'b0;
    assign compute_obs.selected_line_access_ok =
        ai_accel_top.spad_subsystem_u.scratchpad_u.line_access_ok &&
        ai_accel_top.spad_subsystem_u.line_prot_allow;
    assign compute_obs.selected_line_rdata = ai_accel_top.spad_line_rdata;
    assign compute_obs.selected_banked_valid = ai_accel_top.arb_banked_valid;
    assign compute_obs.selected_banked_addr = ai_accel_top.arb_banked_addr;
    assign compute_obs.selected_banked_ready = ai_accel_top.arb_banked_ready;
    assign compute_obs.selected_banked_access_ok =
        ai_accel_top.spad_subsystem_u.scratchpad_u.banked_access_ok;
    assign compute_obs.banked_rdata[0] = ai_accel_top.banked_data0;
    assign compute_obs.banked_rdata[1] = ai_accel_top.banked_data1;
    assign compute_obs.banked_rdata[2] = ai_accel_top.banked_data2;
    assign compute_obs.banked_rdata[3] = ai_accel_top.banked_data3;
    assign compute_obs.selected_cnm_valid = ai_accel_top.arb_cnm_valid;
    assign compute_obs.selected_cnm_ready = ai_accel_top.arb_cnm_ready;
    assign compute_obs.selected_cnm_addr[0] = ai_accel_top.arb_cnm_addr0;
    assign compute_obs.selected_cnm_addr[1] = ai_accel_top.arb_cnm_addr1;
    assign compute_obs.selected_cnm_addr[2] = ai_accel_top.arb_cnm_addr2;
    assign compute_obs.selected_cnm_addr[3] = ai_accel_top.arb_cnm_addr3;
    assign compute_obs.selected_cnm_access_ok[0] =
        ai_accel_top.spad_subsystem_u.scratchpad_u.cnm_lane_access0;
    assign compute_obs.selected_cnm_access_ok[1] =
        ai_accel_top.spad_subsystem_u.scratchpad_u.cnm_lane_access1;
    assign compute_obs.selected_cnm_access_ok[2] =
        ai_accel_top.spad_subsystem_u.scratchpad_u.cnm_lane_access2;
    assign compute_obs.selected_cnm_access_ok[3] =
        ai_accel_top.spad_subsystem_u.scratchpad_u.cnm_lane_access3;
    assign compute_obs.cnm_rdata[0] = ai_accel_top.cnm_data0;
    assign compute_obs.cnm_rdata[1] = ai_accel_top.cnm_data1;
    assign compute_obs.cnm_rdata[2] = ai_accel_top.cnm_data2;
    assign compute_obs.cnm_rdata[3] = ai_accel_top.cnm_data3;
    assign compute_obs.selected_rsp_is_line = ai_accel_top.arb_rsp_is_line;
    assign compute_obs.selected_rsp_error = ai_accel_top.arb_rsp_error;
    assign compute_obs.selected_rsp_rdata = ai_accel_top.arb_rsp_rdata;
    assign compute_obs.dma_valid = ai_accel_top.dma_spad_valid;
    assign compute_obs.dma_write = ai_accel_top.dma_spad_write;
    assign compute_obs.dma_ready = ai_accel_top.arb_dma_ready;
    assign compute_obs.dma_line_valid = ai_accel_top.dma_spad_line_valid;
    assign compute_obs.dma_line_write = ai_accel_top.dma_spad_line_write;
    assign compute_obs.dma_line_ready = ai_accel_top.arb_dma_line_ready;

    // Protocol checker bound inside DUT hierarchy so top TB has zero internal taps.
    ai_accel_sva top_protocol_sva_u (
        .clk(aclk), .resetn(aresetn),
        .s_axi_awaddr(ai_accel_top.s_axi_awaddr), .s_axi_awvalid(ai_accel_top.s_axi_awvalid), .s_axi_awready(ai_accel_top.s_axi_awready),
        .s_axi_wdata(ai_accel_top.s_axi_wdata), .s_axi_wstrb(ai_accel_top.s_axi_wstrb), .s_axi_wvalid(ai_accel_top.s_axi_wvalid), .s_axi_wready(ai_accel_top.s_axi_wready),
        .s_axi_bresp(ai_accel_top.s_axi_bresp), .s_axi_bvalid(ai_accel_top.s_axi_bvalid), .s_axi_bready(ai_accel_top.s_axi_bready),
        .s_axi_araddr(ai_accel_top.s_axi_araddr), .s_axi_arvalid(ai_accel_top.s_axi_arvalid), .s_axi_arready(ai_accel_top.s_axi_arready),
        .s_axi_rdata(ai_accel_top.s_axi_rdata), .s_axi_rresp(ai_accel_top.s_axi_rresp), .s_axi_rvalid(ai_accel_top.s_axi_rvalid), .s_axi_rready(ai_accel_top.s_axi_rready),
        .m_axi_araddr(ai_accel_top.m_axi_araddr), .m_axi_arlen(ai_accel_top.m_axi_arlen), .m_axi_arsize(ai_accel_top.m_axi_arsize), .m_axi_arburst(ai_accel_top.m_axi_arburst),
        .m_axi_arvalid(ai_accel_top.m_axi_arvalid), .m_axi_arready(ai_accel_top.m_axi_arready), .m_axi_rresp(ai_accel_top.m_axi_rresp),
        .m_axi_rvalid(ai_accel_top.m_axi_rvalid), .m_axi_rlast(ai_accel_top.m_axi_rlast), .m_axi_rready(ai_accel_top.m_axi_rready),
        .m_axi_arid(ai_accel_top.m_axi_arid), .m_axi_rid(ai_accel_top.m_axi_rid),
        .m_axi_awaddr(ai_accel_top.m_axi_awaddr), .m_axi_awlen(ai_accel_top.m_axi_awlen), .m_axi_awvalid(ai_accel_top.m_axi_awvalid), .m_axi_awready(ai_accel_top.m_axi_awready),
        .m_axi_wdata(ai_accel_top.m_axi_wdata), .m_axi_wstrb(ai_accel_top.m_axi_wstrb), .m_axi_wlast(ai_accel_top.m_axi_wlast),
        .m_axi_wvalid(ai_accel_top.m_axi_wvalid), .m_axi_wready(ai_accel_top.m_axi_wready), .m_axi_bresp(ai_accel_top.m_axi_bresp),
        .m_axi_bvalid(ai_accel_top.m_axi_bvalid), .m_axi_bready(ai_accel_top.m_axi_bready),
        .dma_read_outstanding_cfg(ai_accel_top.dma_read_outstanding_mux),
        .allow_m_axi_error(tb_ai_accel_uvm.allow_m_axi_error),
        .doorbell_pulse(ai_accel_top.submit), .desc_busy(ai_accel_top.spad_desc_busy),
        .desc_base(ai_accel_top.fetch_base[31:0]), .host_valid(ai_accel_top.spad_req_valid),
        .host_write(ai_accel_top.reg_req_write_raw), .host_addr(ai_accel_top.reg_req_addr_raw - ai_accel_top.SPAD_BASE),
        .core_busy(ai_accel_top.core_busy), .core_done(ai_accel_top.core_done), .core_error(ai_accel_top.core_error),
        .engine_busy(ai_accel_top.engine_busy), .engine_done(ai_accel_top.engine_done),
        .processor_event_valid(ai_accel_top.processor_event_valid)
    );

    ai_compute_activity_sva scalar_activity_sva (
        .clk(aclk), .resetn(aresetn),
        .wake(ai_accel_top.core_start && !ai_accel_top.banked_op && !ai_accel_top.tensor_matrix_op &&
              !ai_accel_top.tensor_sfu_op && !ai_accel_top.conv_linebuffer_op && !ai_accel_top.kv_cache_op),
        .busy(ai_accel_top.scalar_busy), .done(ai_accel_top.compute_cluster_u.core_u.done),
        .error(ai_accel_top.compute_cluster_u.core_u.error), .spad_valid(ai_accel_top.scalar_spad_valid),
        .cycle_count(ai_accel_top.compute_cluster_u.core_u.cycle_count),
        .element_count(ai_accel_top.compute_cluster_u.core_u.element_count)
    );

    if (ENABLE_CNM) begin : cnm_activity_probe
        ai_compute_activity_sva banked_cnm_activity_sva (
            .clk(aclk), .resetn(aresetn), .wake(ai_accel_top.core_start && ai_accel_top.banked_op),
            .busy(ai_accel_top.banked_busy), .done(ai_accel_top.compute_cluster_u.g_cnm.banked_core_u.done),
            .error(ai_accel_top.compute_cluster_u.g_cnm.banked_core_u.error),
            .spad_valid(ai_accel_top.banked_spad_valid || (|ai_accel_top.cnm_read_valid)),
            .cycle_count(ai_accel_top.compute_cluster_u.g_cnm.banked_core_u.cycle_count),
            .element_count(ai_accel_top.compute_cluster_u.g_cnm.banked_core_u.element_count)
        );

    end
    ai_compute_activity_sva matrix_activity_sva (
        .clk(aclk), .resetn(aresetn), .wake(ai_accel_top.core_start && ai_accel_top.tensor_matrix_op),
        .busy(ai_accel_top.matrix_busy), .done(ai_accel_top.compute_cluster_u.tensor_matrix_u.done),
        .error(ai_accel_top.compute_cluster_u.tensor_matrix_u.error),
        .spad_valid(ai_accel_top.matrix_spad_valid || ai_accel_top.matrix_banked_read_valid || ai_accel_top.matrix_line_valid),
        .cycle_count(ai_accel_top.compute_cluster_u.tensor_matrix_u.cycle_count),
        .element_count(ai_accel_top.compute_cluster_u.tensor_matrix_u.element_count)
    );

    ai_compute_activity_sva sfu_activity_sva (
        .clk(aclk), .resetn(aresetn), .wake(ai_accel_top.core_start && ai_accel_top.tensor_sfu_op),
        .busy(ai_accel_top.sfu_busy), .done(ai_accel_top.compute_cluster_u.tensor_sfu_u.done),
        .error(ai_accel_top.compute_cluster_u.tensor_sfu_u.error), .spad_valid(ai_accel_top.sfu_spad_valid),
        .cycle_count(ai_accel_top.compute_cluster_u.tensor_sfu_u.cycle_count),
        .element_count(ai_accel_top.compute_cluster_u.tensor_sfu_u.element_count)
    );

    ai_compute_activity_sva cnn_activity_sva (
        .clk(aclk), .resetn(aresetn), .wake(ai_accel_top.core_start && ai_accel_top.conv_linebuffer_op),
        .busy(ai_accel_top.conv_busy), .done(ai_accel_top.compute_cluster_u.conv_linebuffer_u.done),
        .error(ai_accel_top.compute_cluster_u.conv_linebuffer_u.error), .spad_valid(ai_accel_top.conv_spad_valid),
        .cycle_count(ai_accel_top.compute_cluster_u.conv_linebuffer_u.cycle_count),
        .element_count(ai_accel_top.compute_cluster_u.conv_linebuffer_u.element_count)
    );

    ai_compute_activity_sva kv_activity_sva (
        .clk(aclk), .resetn(aresetn), .wake(ai_accel_top.core_start && ai_accel_top.kv_cache_op),
        .busy(ai_accel_top.kv_busy), .done(ai_accel_top.compute_cluster_u.kv_cache_u.done),
        .error(ai_accel_top.compute_cluster_u.kv_cache_u.error), .spad_valid(ai_accel_top.kv_spad_valid),
        .cycle_count(ai_accel_top.compute_cluster_u.kv_cache_u.cycle_count),
        .element_count(ai_accel_top.compute_cluster_u.kv_cache_u.element_count)
    );

    ai_compute_activity_sva fp_activity_sva (
        .clk(aclk), .resetn(aresetn),
        .wake(ai_accel_top.core_start && ((ai_accel_top.launch_op == 8'h50) || (ai_accel_top.launch_op == 8'h51))),
        .busy(ai_accel_top.fp_busy), .done(ai_accel_top.compute_cluster_u.fp_done),
        .error(ai_accel_top.compute_cluster_u.fp_error), .spad_valid(ai_accel_top.fp_spad_valid),
        .cycle_count(ai_accel_top.compute_cluster_u.fp_cycle_count),
        .element_count(ai_accel_top.compute_cluster_u.fp_element_count)
    );

    initial begin
        uvm_config_db#(int unsigned)::set(null, "*", "dma_max_burst_beats", DMA_MAX_BURST_BEATS);
        uvm_config_db#(bit)::set(null, "*", "cnm_enabled", ENABLE_CNM != 0);
        uvm_config_db#(virtual ai_compute_cluster_if)::set(null, "*", "compute_vif", compute_obs);
    end
endmodule

bind ai_accel_top ai_accel_whitebox_probe #(.ENABLE_CNM(ENABLE_CNM), .DMA_MAX_BURST_BEATS(DMA_MAX_BURST_BEATS)) u_whitebox_probe(
    .aclk(aclk),
    .aresetn(aresetn)
);
`endif
