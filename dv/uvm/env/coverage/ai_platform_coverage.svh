// P1-12: Full 12-Covergroup Structured Functional Coverage Infrastructure.
// Passively subscribed to the Unified Semantic Transaction Event Layer
// (ai_semantic_event_translator.ap), providing independent per-group visibility
// across all 12 architectural dimensions without relaxing or deleting groups.
class ai_platform_coverage extends uvm_subscriber #(ai_semantic_event);
    `uvm_component_utils(ai_platform_coverage)

    int unsigned samples_total;

    // 1. Descriptor coverage
    covergroup descriptor_cg with function sample(bit [7:0] op, bit is_err);
        option.per_instance = 1;
        cp_op_family: coverpoint op {
            bins int8_scalar = {8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15};
            bins cnn         = {8'h16, 8'h17};
            bins cnm         = {8'h20, 8'h21};
            bins matrix      = {8'h30, 8'h31};
            bins sfu         = {[8'h32:8'h39]};
            bins macro_op    = {8'h40, 8'h41, 8'h42};
            bins kv          = {8'h43, 8'h44};
            bins fp_bf16     = {8'h50, 8'h51};
            bins illegal     = default;
        }
        cp_desc_legality: coverpoint is_err {
            bins legal   = {1'b0};
            bins illegal = {1'b1};
        }
    endgroup

    // 2. Numeric & post-op coverage
    covergroup numeric_cg with function sample(bit [7:0] op, bit [4:0] shift, bit [1:0] act, bit bias_en);
        option.per_instance = 1;
        cp_dtype: coverpoint op {
            bins int8 = {8'h10, 8'h11, 8'h12, 8'h20, 8'h21, 8'h30, 8'h31};
            bins bf16 = {8'h50};
            bins fp16 = {8'h51};
            bins raw  = {8'h43, 8'h44};
        }
        cp_shift_nz: coverpoint (shift != 5'd0) { bins zero = {0}; bins nonzero = {1}; }
        cp_act:      coverpoint act             { bins none = {0}; bins relu = {1}; bins relu6 = {2}; }
        cp_bias:     coverpoint bias_en         { bins off = {0}; bins on = {1}; }
        cx_dtype_x_act: cross cp_dtype, cp_act {
            ignore_bins non_int8_act = !binsof(cp_dtype.int8) && !binsof(cp_act.none);
        }
    endgroup

    // 3. Tensor shape coverage
    covergroup tensor_shape_cg with function sample(bit [15:0] m_sz, bit [15:0] n_sz, bit [15:0] k_len);
        option.per_instance = 1;
        cp_m: coverpoint m_sz  { bins m_one = {1}; bins m_multi = {[2:64]}; }
        cp_n: coverpoint n_sz  { bins n_one = {1}; bins n_multi = {[2:64]}; }
        cp_k: coverpoint k_len { bins k_one = {1}; bins k_small = {[2:4]}; bins k_med = {[5:64]}; }
    endgroup

    // 4. Dispatch & concurrency coverage
    covergroup dispatch_cg with function sample(bit [7:0] op, int unsigned busy_cnt);
        option.per_instance = 1;
        cp_engine_busy_cnt: coverpoint busy_cnt {
            bins idle_or_single = {[0:1]};
            bins parallel_multi = {[2:7]};
        }
        cp_launch_op: coverpoint op {
            bins scalar = {8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15};
            bins cnm    = {8'h20, 8'h21};
            bins matrix = {8'h30, 8'h31, 8'h52, 8'h53};
            bins fp     = {8'h50, 8'h51};
            bins kv     = {8'h43, 8'h44};
            bins qdma   = {8'h60};
            bins other  = default;
        }
        cx_op_x_parallel: cross cp_launch_op, cp_engine_busy_cnt {
            ignore_bins other_op = binsof(cp_launch_op.other);
        }
    endgroup

    // 5. SPAD arbiter / bank / requester coverage
    covergroup spad_cg with function sample(bit [2:0] client, bit [1:0] bank, bit is_wr);
        option.per_instance = 1;
        cp_client: coverpoint client {
            bins desc_client = {3'd0};
            bins cpl_client  = {3'd1};
            bins core_client = {3'd2};
            bins dma_client  = {3'd4};
        }
        cp_bank: coverpoint bank  { bins b0 = {0}; bins b1 = {1}; bins b2 = {2}; bins b3 = {3}; }
        cp_rw:   coverpoint is_wr { bins rd = {0}; bins wr = {1}; }
        cx_client_x_rw: cross cp_client, cp_rw {
            ignore_bins desc_no_wr = binsof(cp_client.desc_client) && binsof(cp_rw.wr);
            ignore_bins cpl_no_rd  = binsof(cp_client.cpl_client)  && binsof(cp_rw.rd);
        }
        cx_bank_x_rw: cross cp_bank, cp_rw;
    endgroup

    // 6. DMA coverage
    covergroup dma_cg with function sample(bit is_store);
        option.per_instance = 1;
        cp_dir: coverpoint is_store { bins load_ddr_to_spad = {0}; bins store_spad_to_ddr = {1}; }
    endgroup

    // 7. AXI4 protocol coverage
    covergroup axi_protocol_cg with function sample(ai_axi_event_e kind, bit [3:0] id, bit [1:0] resp);
        option.per_instance = 1;
        cp_chan: coverpoint kind {
            bins ar = {AXI_AR}; bins r = {AXI_R}; bins aw = {AXI_AW}; bins w = {AXI_W}; bins b = {AXI_B};
        }
        cp_id_grp: coverpoint (id == 4'd0) { bins desc_id0 = {1}; bins dma_id_nz = {0}; }
        cp_resp:   coverpoint resp         { bins okay = {2'b00}; bins slverr = {2'b10}; bins decerr = {2'b11}; }
        cx_chan_x_resp: cross cp_chan, cp_resp {
            ignore_bins non_resp_err = (binsof(cp_chan.ar) || binsof(cp_chan.aw) || binsof(cp_chan.w)) &&
                                       !binsof(cp_resp.okay);
        }
    endgroup

    // 8. Queue coverage
    covergroup queue_cg with function sample(bit [11:0] reg_off, bit is_wr);
        option.per_instance = 1;
        cp_qreg: coverpoint reg_off {
            bins cmd_tail = {12'h0c8};
            bins cmd_head = {12'h08c};
            bins cpl_tail = {12'h09c};
            bins cpl_head = {12'h0cc};
            bins doorbell = {12'h0a0};
            bins qstatus  = {12'h0d0};
        }
        cp_dir: coverpoint is_wr { bins rd = {0}; bins wr = {1}; }
    endgroup

    // 9. Fault coverage
    covergroup fault_cg with function sample(bit [3:0] err_code);
        option.per_instance = 1;
        cp_err_code: coverpoint err_code {
            bins err_op       = {4'd2};
            bins err_abort    = {4'd3};
            bins err_watchdog = {4'd4};
            bins err_parity   = {4'd5};
            bins err_fetch    = {4'd6};
            bins err_desc     = {4'd7};
            bins err_cpl      = {4'd9};
            bins err_prot     = {4'd10};
        }
    endgroup

    // 10. Reset coverage
    covergroup reset_cg with function sample(int unsigned ep, bit any_busy);
        option.per_instance = 1;
        cp_epoch:  coverpoint (ep > 1)  { bins initial_rst = {0}; bins warm_or_cold_rst = {1}; }
        cp_active: coverpoint any_busy  { bins idle_reset = {0}; bins inflight_reset = {1}; }
    endgroup

    // 11. CSR & IRQ coverage
    covergroup csr_irq_cg with function sample(bit is_irq_ev, bit irq_lvl, bit is_wr, bit [1:0] resp);
        option.per_instance = 1;
        cp_csr_rw:  coverpoint is_wr     { bins rd = {0}; bins wr = {1}; }
        cp_csr_rsp: coverpoint resp      { bins okay = {2'b00}; bins slverr = {2'b10}; }
        cp_irq_lvl: coverpoint irq_lvl iff (is_irq_ev) { bins deassert = {0}; bins assert_hi = {1}; }
    endgroup

    // 12. Performance & contention coverage
    covergroup performance_cg with function sample(int unsigned active_engines);
        option.per_instance = 1;
        cp_parallelism: coverpoint active_engines {
            bins single_engine = {1};
            bins multi_engine  = {[2:7]};
        }
    endgroup

    function new(string name, uvm_component parent);
        super.new(name, parent);
        descriptor_cg   = new();
        numeric_cg      = new();
        tensor_shape_cg = new();
        dispatch_cg     = new();
        spad_cg         = new();
        dma_cg          = new();
        axi_protocol_cg = new();
        queue_cg        = new();
        fault_cg        = new();
        reset_cg        = new();
        csr_irq_cg      = new();
        performance_cg  = new();
    endfunction

    function void write(ai_semantic_event t);
        int unsigned busy_n;
        if (t == null) return;
        samples_total++;
        case (t.kind)
            SEM_DESC_FETCH: begin
                descriptor_cg.sample(t.opcode, (t.error_code != 4'd0));
            end
            SEM_LAUNCH: begin
                busy_n = $countones(t.engine_busy);
                numeric_cg.sample(t.opcode, t.shift, t.activation, t.bias_enable);
                tensor_shape_cg.sample(t.m_size, t.n_size, t.k_or_len);
                dispatch_cg.sample(t.opcode, busy_n);
                performance_cg.sample(busy_n > 0 ? busy_n : 1);
            end
            SEM_SPAD_READ, SEM_SPAD_WRITE: begin
                spad_cg.sample(t.owner_client, t.addr[3:2], t.is_write);
            end
            SEM_DMA_START: begin
                dma_cg.sample(t.is_write);
            end
            SEM_AXI_TXN: begin
                axi_protocol_cg.sample(t.axi_kind, t.axi_id, t.axi_resp);
            end
            SEM_CSR_ACCESS: begin
                csr_irq_cg.sample(1'b0, 1'b0, t.is_write, t.axi_resp);
                if (t.addr < CIMFORGE_SPAD_BASE &&
                    t.addr[11:0] inside {12'h0c8, 12'h08c, 12'h09c, 12'h0cc, 12'h0a0, 12'h0d0})
                    queue_cg.sample(t.addr[11:0], t.is_write);
            end
            SEM_IRQ: begin
                csr_irq_cg.sample(1'b1, t.irq_level, 1'b0, 2'b00);
            end
            SEM_FAULT: begin
                if (t.error_code != 4'd0) fault_cg.sample(t.error_code);
            end
            SEM_RESET: begin
                reset_cg.sample(t.epoch, (|t.engine_busy));
            end
            default: begin end
        endcase
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        if (samples_total > 0) begin
            `uvm_info("PLATFORM_COV_SUMMARY", $sformatf(
                "samples=%0d | desc=%.1f%% num=%.1f%% shape=%.1f%% disp=%.1f%% spad=%.1f%% dma=%.1f%% axi=%.1f%% q=%.1f%% fault=%.1f%% rst=%.1f%% csr_irq=%.1f%% perf=%.1f%%",
                samples_total,
                descriptor_cg.get_inst_coverage(),
                numeric_cg.get_inst_coverage(),
                tensor_shape_cg.get_inst_coverage(),
                dispatch_cg.get_inst_coverage(),
                spad_cg.get_inst_coverage(),
                dma_cg.get_inst_coverage(),
                axi_protocol_cg.get_inst_coverage(),
                queue_cg.get_inst_coverage(),
                fault_cg.get_inst_coverage(),
                reset_cg.get_inst_coverage(),
                csr_irq_cg.get_inst_coverage(),
                performance_cg.get_inst_coverage()), UVM_LOW)
        end
    endfunction
endclass
