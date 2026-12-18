class ai_compute_cluster_monitor extends uvm_component;
    `uvm_component_utils(ai_compute_cluster_monitor)
    virtual ai_compute_cluster_if vif;
    uvm_analysis_port #(ai_compute_cluster_obs) ap;
    string mutation_kind;
    bit mutation_injected;
    bit [6:0] missing_done_pending;
    bit [6:0] duplicate_done_pending;
    int mutation_engine;
    bit cplq_tail_seen;
    bit [31:0] last_cplq_tail;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual ai_compute_cluster_if)::get(this, "", "compute_vif", vif))
            `uvm_fatal("NOCOMPUTEVIF", "compute-cluster monitor requires compute_vif")
        mutation_kind = "";
        mutation_injected = 1'b0;
        missing_done_pending = '0;
        duplicate_done_pending = '0;
        mutation_engine = 0;
        cplq_tail_seen = 1'b0;
        last_cplq_tail = '0;
        void'($value$plusargs("CL_MUTATION=%s", mutation_kind));
        void'($value$plusargs("CL_MUTATION_ENGINE=%d", mutation_engine));
    endfunction

    task run_phase(uvm_phase phase);
        ai_compute_cluster_obs obs;
        int lane;
        bit flush_missing_done;
        bit [6:0] sampled_engine_done;
        bit cplq_tail_changed;
        forever begin
            @(posedge vif.aclk);
            flush_missing_done = (missing_done_pending != 0);
            sampled_engine_done = vif.engine_done;
            cplq_tail_changed = !cplq_tail_seen ||
                                (vif.cplq_tail !== last_cplq_tail);
            if (cplq_tail_changed) begin
                last_cplq_tail = vif.cplq_tail;
                cplq_tail_seen = 1'b1;
            end
            if (!vif.aresetn || vif.host_valid || vif.selected_spad_valid ||
                vif.selected_line_valid || vif.selected_banked_valid ||
                (|vif.selected_cnm_valid) || vif.launch_valid || (|vif.engine_busy) ||
                vif.cplq_full || vif.dma_busy || vif.dut_abort_active || vif.axi_backpressure ||
                vif.cpl_valid || vif.descriptor_done || vif.completion_start ||
                vif.completion_done || vif.event_valid || cplq_tail_changed ||
                (|vif.engine_done) || (|vif.engine_req_valid) ||
                vif.core_spad_valid || vif.banked_valid ||
                (|vif.cnm_valid) || vif.rsp_valid || vif.matrix_rsp_valid ||
                (|vif.cnm_rsp_valid) || (|vif.read_accept_mask) ||
                vif.matrix_prefetch_active || vif.matrix_a_cache_hit ||
                (missing_done_pending != 0) || (duplicate_done_pending != 0)) begin
                obs = ai_compute_cluster_obs::type_id::create("obs");
                obs.reset_active = !vif.aresetn;
                obs.core_busy = vif.core_busy;
                obs.cplq_full = vif.cplq_full;
                obs.processor_busy = vif.processor_busy;
                obs.dma_busy = vif.dma_busy;
                obs.abort_active = vif.dut_abort_active;
                obs.axi_backpressure = vif.axi_backpressure;
                obs.cmdq_depth = vif.cmdq_depth;
                obs.launch_valid = vif.launch_valid;
                obs.launch_op = vif.launch_op;
                obs.launch_src0 = vif.launch_src0;
                obs.launch_src1 = vif.launch_src1;
                obs.launch_dst = vif.launch_dst;
                obs.launch_length = vif.launch_length;
                obs.launch_m = vif.launch_m;
                obs.launch_n = vif.launch_n;
                obs.launch_k = vif.launch_k;
                obs.launch_shift = vif.launch_shift;
                obs.launch_activation = vif.launch_activation;
                obs.launch_bias_base = vif.launch_bias_base;
                obs.launch_bias_enable = vif.launch_bias_enable;
                obs.launch_flags = vif.launch_flags;
                obs.launch_aux0 = vif.launch_aux0;
                obs.launch_src0_stride = vif.launch_src0_stride;
                obs.launch_src1_stride = vif.launch_src1_stride;
                obs.descriptor_done = vif.descriptor_done;
                obs.descriptor_error = vif.descriptor_error;
                obs.macro_child_fetch = vif.macro_child_fetch;
                obs.legacy_queue_active = vif.legacy_queue_active;
                obs.descriptor_op = vif.descriptor_op;
                obs.descriptor_task_id = vif.descriptor_task_id;
                obs.launch_task_id = vif.launch_task_id;
                obs.event_valid = vif.event_valid;
                obs.event_error = vif.event_error;
                obs.event_error_code = vif.event_error_code;
                obs.completion_start = vif.completion_start;
                obs.completion_done = vif.completion_done;
                obs.completion_base = vif.completion_base;
                obs.completion_index = vif.completion_index;
                obs.completion_task_id = vif.completion_task_id;
                obs.completion_status = vif.completion_status;
                obs.completion_error_code = vif.completion_error_code;
                obs.completion_result = vif.completion_result;
                obs.completion_elements = vif.completion_elements;
                obs.cplq_size = vif.cplq_size;
                obs.cplq_tail = vif.cplq_tail;
                obs.engine_busy = vif.engine_busy;
                obs.engine_done = vif.engine_done;
                obs.engine_error = vif.engine_error;
                obs.engine_req_valid = vif.engine_req_valid;
                obs.engine_req_ready = vif.engine_req_ready;
                obs.engine_backpressure = |(vif.engine_req_valid & ~vif.engine_req_ready);
                obs.multi_engine_abort = (vif.dut_abort_active &&
                                          ($countones(vif.engine_busy) > 1));
                obs.core_spad_valid = vif.core_spad_valid;
                obs.banked_valid = vif.banked_valid;
                obs.cnm_valid = vif.cnm_valid;
                obs.matrix_prefetch_active = vif.matrix_prefetch_active;
                obs.matrix_a_cache_hit = vif.matrix_a_cache_hit;
                obs.rsp_valid = vif.rsp_valid;
                obs.rsp_client = vif.rsp_client;
                obs.request_client = vif.request_client;
                obs.matrix_rsp_valid = vif.matrix_rsp_valid;
                obs.cnm_rsp_valid = vif.cnm_rsp_valid;
                obs.cnm_accept_mask = vif.cnm_accept_mask;
                obs.read_accept_mask = vif.read_accept_mask;
                obs.host_valid = vif.host_valid;
                obs.host_write = vif.host_write;
                obs.host_access_ok = vif.host_access_ok;
                obs.host_addr = vif.host_addr;
                obs.host_wdata = vif.host_wdata;
                obs.host_wstrb = vif.host_wstrb;
                obs.selected_spad_valid = vif.selected_spad_valid;
                obs.selected_spad_write = vif.selected_spad_write;
                obs.selected_spad_ready = vif.selected_spad_ready;
                obs.selected_spad_access_ok = vif.selected_spad_access_ok;
                obs.selected_spad_addr = vif.selected_spad_addr;
                obs.selected_spad_wdata = vif.selected_spad_wdata;
                obs.selected_line_valid = vif.selected_line_valid;
                obs.selected_line_write = vif.selected_line_write;
                obs.selected_line_ready = vif.selected_line_ready;
                obs.selected_line_access_ok = vif.selected_line_access_ok;
                obs.selected_line_addr = vif.selected_line_addr;
                obs.selected_line_wdata = vif.selected_line_wdata;
                obs.selected_line_wstrb = vif.selected_line_wstrb;
                obs.selected_line_rdata = vif.selected_line_rdata;
                obs.selected_banked_valid = vif.selected_banked_valid;
                obs.selected_banked_ready = vif.selected_banked_ready;
                obs.selected_banked_access_ok = vif.selected_banked_access_ok;
                obs.selected_banked_addr = vif.selected_banked_addr;
                obs.matrix_banked_req_addr = vif.matrix_banked_req_addr;
                obs.selected_cnm_valid = vif.selected_cnm_valid;
                obs.selected_cnm_ready = vif.selected_cnm_ready;
                obs.selected_cnm_access_ok = vif.selected_cnm_access_ok;
                for (lane = 0; lane < 4; lane++) begin
                    obs.banked_rdata[lane] = vif.banked_rdata[lane];
                    obs.selected_cnm_addr[lane] = vif.selected_cnm_addr[lane];
                    obs.cnm_rdata[lane] = vif.cnm_rdata[lane];
                end
                obs.selected_rsp_is_line = vif.selected_rsp_is_line;
                obs.selected_rsp_error = vif.selected_rsp_error;
                obs.selected_rsp_rdata = vif.selected_rsp_rdata;

                // Checker-sensitivity mutations alter only the passive
                // transaction copy. The DUT, memory, and sequence drivers are
                // never changed. Each campaign run injects one mutation.
                if (!mutation_injected) begin
                    case (mutation_kind)
                        "address": if (obs.selected_banked_valid && obs.selected_banked_ready) begin
                            obs.selected_banked_addr = obs.selected_banked_addr + 32'd4;
                            mutation_injected = 1'b1;
                        end
                        "data": if (obs.rsp_valid && obs.rsp_client == 3'd3) begin
                            obs.banked_rdata[0] = obs.banked_rdata[0] ^ 32'd1;
                            mutation_injected = 1'b1;
                        end
                        "owner": if (obs.rsp_valid && obs.rsp_client == 3'd3) begin
                            obs.rsp_client = 3'd5;
                            mutation_injected = 1'b1;
                        end
                        "wstrb": if (obs.selected_line_valid && obs.selected_line_ready &&
                                     obs.selected_line_write && obs.request_client == 3'd2) begin
                            obs.selected_line_wstrb[0] = ~obs.selected_line_wstrb[0];
                            mutation_injected = 1'b1;
                        end
                        "completion_owner": if (obs.completion_start) begin
                            obs.completion_task_id = obs.completion_task_id ^ 16'h0001;
                            mutation_injected = 1'b1;
                        end
                        "completion_data": if (obs.request_client == 3'd1 &&
                                               obs.selected_spad_valid &&
                                               obs.selected_spad_ready &&
                                               obs.selected_spad_write) begin
                            obs.selected_spad_wdata = obs.selected_spad_wdata ^ 32'd1;
                            mutation_injected = 1'b1;
                        end
                        "done": if ((obs.engine_busy == 7'd0) &&
                                    (obs.engine_done == 7'd0) &&
                                    (obs.engine_error == 7'd0) && !obs.reset_active) begin
                            obs.engine_done[mutation_engine] = 1'b1;
                            mutation_injected = 1'b1;
                        end
                        "missing_done": if (obs.engine_done[mutation_engine] && !obs.reset_active) begin
                            missing_done_pending[mutation_engine] = 1'b1;
                            obs.engine_done[mutation_engine] = 1'b0;
                            mutation_injected = 1'b1;
                        end
                        "duplicate_done": if ((duplicate_done_pending != 0) &&
                                               !(|(duplicate_done_pending & obs.engine_busy)) &&
                                               !obs.reset_active) begin
                            obs.engine_done = obs.engine_done | duplicate_done_pending;
                            duplicate_done_pending = '0;
                            mutation_injected = 1'b1;
                        end
                        default: begin end
                    endcase
                    if (mutation_injected)
                        `uvm_info("CLUSTER_MUTATION_INJECTED", $sformatf(
                            "testbench observation mutation=%s engine=%0d",
                            mutation_kind, mutation_engine), UVM_LOW)
                end
                ap.write(obs);
                if ((mutation_kind == "duplicate_done") && !mutation_injected &&
                    sampled_engine_done[mutation_engine] && vif.aresetn)
                    duplicate_done_pending[mutation_engine] = 1'b1;
                if (flush_missing_done)
                    missing_done_pending = '0;
            end
        end
    endtask
endclass
