// P1 system-level functional coverage collector:
// Tracks fault x engine x recovery cross matrix and protocol/queue/DMA
// boundary events across top-level virtual sequences.
`uvm_analysis_imp_decl(_stress_axil)
`uvm_analysis_imp_decl(_stress_axi4)
`uvm_analysis_imp_decl(_stress_compute)
`uvm_analysis_imp_decl(_stress_rf)

typedef enum int {
    P1_FAULT_NONE           = 0,
    P1_FAULT_ILLEGAL_OP     = 1,
    P1_FAULT_PROT_VIOLATION = 2,
    P1_FAULT_AXI_SLVERR     = 3,
    P1_FAULT_AXI_DECERR     = 4,
    P1_FAULT_WATCHDOG       = 5,
    P1_FAULT_SW_ABORT       = 6,
    P1_FAULT_PARITY_ERROR   = 7
} p1_fault_e;

typedef enum int {
    P1_ENG_SCALAR = 0,
    P1_ENG_FP     = 1,
    P1_ENG_CNM    = 2,
    P1_ENG_MATRIX = 3,
    P1_ENG_SFU    = 4,
    P1_ENG_CNN    = 5,
    P1_ENG_KV     = 6,
    P1_ENG_DMA    = 7,
    P1_ENG_FETCH  = 8
} p1_engine_e;

typedef enum int {
    P1_REC_W1C_CONTINUE = 0,
    P1_REC_SW_ABORT     = 1,
    P1_REC_WARM_RESET   = 2
} p1_recovery_e;

class ai_system_stress_coverage extends uvm_component;
    `uvm_component_utils(ai_system_stress_coverage)

    uvm_analysis_imp_stress_axil #(ai_axil_item, ai_system_stress_coverage) axil_imp;
    uvm_analysis_imp_stress_axi4 #(ai_axi4_observed_item, ai_system_stress_coverage) axi4_imp;
    uvm_analysis_imp_stress_compute #(ai_compute_cluster_obs, ai_system_stress_coverage) compute_imp;
    uvm_analysis_imp_stress_rf #(ai_reset_fault_item, ai_system_stress_coverage) rf_imp;

    int unsigned fault_samples;
    int unsigned boundary_samples;
    int unsigned crv_launch_samples;
    int unsigned reset_phase_samples;
    bit observed_status_error;
    bit observed_axi_error;
    bit [6:0] observed_engine_error;
    bit [6:0] observed_engine_launch;
    bit observed_abort;
    bit observed_status_clear;
    bit observed_reset;
    bit observed_ext_cmdq;
    bit observed_cmdq_wrap;
    bit observed_cplq_wrap;
    bit observed_cplq_full;
    bit observed_dma_4k_split;
    bit observed_dma_narrow;
    bit observed_ooo_rid;
    bit observed_irq_w1c;
    bit observed_partial_wstrb;
    bit cmdq_tail_valid;
    bit cplq_tail_valid;
    bit axi_read_address_valid;
    bit axi_write_address_valid;
    bit [31:0] last_cmdq_tail;
    bit [31:0] last_cplq_tail;
    bit cpl_write_addr_valid;
    bit [31:0] last_cpl_write_addr;
    bit [63:0] last_axi_read_end;
    bit [63:0] last_axi_write_end;
    bit [3:0] read_id_order[$];
    bit fault_case_active;
    bit fault_case_sampled;
    p1_fault_e expected_fault;
    p1_engine_e expected_engine;
    p1_recovery_e expected_recovery;
    bit observed_fault_valid;
    p1_fault_e observed_fault_kind;
    bit [3:0] observed_error_code;
    bit [15:0] observed_task_id;
    int unsigned observed_epoch;
    bit reset_prev;
    bit observed_engine_valid;
    p1_engine_e observed_engine_kind;
    bit observed_recovery_valid;
    p1_recovery_e observed_recovery_kind;

    covergroup p1_fault_recovery_cg with function sample(
        p1_fault_e    fault_k,
        p1_engine_e   eng_k,
        p1_recovery_e rec_k
    );
        option.per_instance = 1;
        cp_fault: coverpoint fault_k {
            bins illegal_op     = {P1_FAULT_ILLEGAL_OP};
            bins prot_violation = {P1_FAULT_PROT_VIOLATION};
            bins axi_slverr     = {P1_FAULT_AXI_SLVERR};
            bins axi_decerr     = {P1_FAULT_AXI_DECERR};
            bins watchdog       = {P1_FAULT_WATCHDOG};
            bins sw_abort       = {P1_FAULT_SW_ABORT};
            bins parity_error   = {P1_FAULT_PARITY_ERROR};
        }
        cp_engine: coverpoint eng_k {
            bins scalar = {P1_ENG_SCALAR};
            bins fp     = {P1_ENG_FP};
            bins cnm    = {P1_ENG_CNM};
            bins matrix = {P1_ENG_MATRIX};
            bins sfu    = {P1_ENG_SFU};
            bins cnn    = {P1_ENG_CNN};
            bins kv     = {P1_ENG_KV};
            bins dma    = {P1_ENG_DMA};
            bins fetch  = {P1_ENG_FETCH};
        }
        cp_recovery: coverpoint rec_k {
            bins w1c_continue = {P1_REC_W1C_CONTINUE};
            bins sw_abort     = {P1_REC_SW_ABORT};
            bins warm_reset   = {P1_REC_WARM_RESET};
        }
        // P1-2: SPEC-backed legal cross matrix excluding architecturally impossible
        // fault x engine x recovery combinations.
        cx_fault_engine_recovery: cross cp_fault, cp_engine, cp_recovery {
            ignore_bins na_decerr_abort      = binsof(cp_fault.axi_decerr) && binsof(cp_recovery.sw_abort);
            ignore_bins na_ill_abort         = binsof(cp_fault.illegal_op) && binsof(cp_recovery.sw_abort);
            ignore_bins na_slverr_abort      = binsof(cp_fault.axi_slverr) && binsof(cp_recovery.sw_abort);
            // AXI SLVERR/DECERR only occur on AXI4 master paths (dma, fetch), never SPAD compute engines
            ignore_bins na_axi_err_compute   = (binsof(cp_fault.axi_slverr) || binsof(cp_fault.axi_decerr)) &&
                                               (binsof(cp_engine.scalar) || binsof(cp_engine.fp) ||
                                                binsof(cp_engine.cnm) || binsof(cp_engine.matrix) ||
                                                binsof(cp_engine.sfu) || binsof(cp_engine.cnn) ||
                                                binsof(cp_engine.kv));
            // Illegal opcode is rejected at command decoder (scalar domain) before engine dispatch
            ignore_bins na_ill_non_scalar    = binsof(cp_fault.illegal_op) && !binsof(cp_engine.scalar);
            // Compute watchdog applies to compute engines, not DMA or descriptor fetch
            ignore_bins na_wdog_non_compute  = binsof(cp_fault.watchdog) &&
                                               (binsof(cp_engine.dma) || binsof(cp_engine.fetch));
            // SPAD protection and parity faults cannot originate from external DDR fetch
            ignore_bins na_spad_fault_fetch  = (binsof(cp_fault.prot_violation) || binsof(cp_fault.parity_error)) &&
                                               binsof(cp_engine.fetch);
            // SW abort applies to running engines/DMA, not single descriptor fetch
            ignore_bins na_abort_fetch       = binsof(cp_fault.sw_abort) && binsof(cp_engine.fetch);
        }
    endgroup

    // P1-2: Structured semantic coverage for randomized compute workloads (passive Monitor-driven)
    covergroup crv_workload_cg with function sample(
        bit [7:0]  op,
        bit [15:0] k_val,
        bit [15:0] m_val,
        bit [4:0]  shift_val,
        bit [1:0]  act_val,
        bit        bias_val
    );
        option.per_instance = 1;
        cp_opcode: coverpoint op {
            bins int8_vdot = {8'h10};
            bins int8_gemv = {8'h11};
            bins cnm_vdot  = {8'h20};
            bins bf16_dot  = {8'h50};
            bins fp16_dot  = {8'h51};
            bins kv_cache  = {8'h43};
        }
        cp_k_bucket: coverpoint k_val {
            bins k_one   = {16'd1};
            bins k_small = {[16'd2:16'd3]};
            bins k_large = {[16'd4:16'd16]};
        }
        cp_m_bucket: coverpoint m_val {
            bins m_single = {16'd1};
            bins m_multi  = {[16'd2:16'd16]};
        }
        cp_shift: coverpoint (shift_val != 5'd0) {
            bins zero    = {1'b0};
            bins nonzero = {1'b1};
        }
        cp_act: coverpoint act_val {
            bins none  = {2'd0};
            bins relu  = {2'd1};
            bins relu6 = {2'd2};
        }
        cp_bias: coverpoint bias_val {
            bins off = {1'b0};
            bins on  = {1'b1};
        }
        cx_op_k: cross cp_opcode, cp_k_bucket;
        cx_gemv_m: cross cp_opcode, cp_m_bucket {
            ignore_bins non_gemv_multi = !binsof(cp_opcode.int8_gemv) && binsof(cp_m_bucket.m_multi);
        }
    endgroup

    // P1-2: Structured coverage for event-triggered reset phases
    covergroup reset_phase_cg with function sample(
        ai_rf_cmd_e     cmd_k,
        ai_rf_trigger_e trig_k,
        bit             ev_fired
    );
        option.per_instance = 1;
        cp_cmd: coverpoint cmd_k {
            bins warm_reset = {RF_WARM_RESET};
            bins cold_reset = {RF_COLD_RESET};
        }
        cp_trig_phase: coverpoint trig_k {
            bins immediate     = {RF_TRIG_IMMEDIATE};
            bins desc_fetch    = {RF_TRIG_DESC_FETCH};
            bins engine_launch = {RF_TRIG_ENGINE_LAUNCH};
            bins spad_read     = {RF_TRIG_SPAD_READ};
            bins result_wb     = {RF_TRIG_RESULT_WB};
            bins cpl_word      = {RF_TRIG_CPL_WORD};
            bins engine_busy   = {RF_TRIG_ENGINE_BUSY};
        }
        cp_ev_fired: coverpoint ev_fired {
            bins immediate_or_timeout = {1'b0};
            bins monitor_event_fired  = {1'b1};
        }
    endgroup

    covergroup p1_boundary_cg with function sample(
        bit ext_cmdq,
        bit cmdq_wrap,
        bit cplq_wrap,
        bit cplq_full_bp,
        bit dma_4k_cross,
        bit dma_narrow,
        bit ooo_rid,
        bit irq_w1c,
        bit partial_wstrb
    );
        option.per_instance = 1;
        cp_ext_cmdq:      coverpoint ext_cmdq      { bins hit = {1'b1}; }
        cp_cmdq_wrap:     coverpoint cmdq_wrap     { bins hit = {1'b1}; }
        cp_cplq_wrap:     coverpoint cplq_wrap     { bins hit = {1'b1}; }
        cp_cplq_full_bp:  coverpoint cplq_full_bp  { bins hit = {1'b1}; }
        cp_dma_4k_cross:  coverpoint dma_4k_cross  { bins hit = {1'b1}; }
        cp_dma_narrow:    coverpoint dma_narrow    { bins hit = {1'b1}; }
        cp_ooo_rid:       coverpoint ooo_rid       { bins hit = {1'b1}; }
        cp_irq_w1c:       coverpoint irq_w1c       { bins hit = {1'b1}; }
        cp_partial_wstrb: coverpoint partial_wstrb { bins hit = {1'b1}; }
    endgroup

    function new(string name, uvm_component parent);
        super.new(name, parent);
        p1_fault_recovery_cg = new();
        p1_boundary_cg       = new();
        crv_workload_cg      = new();
        reset_phase_cg       = new();
        axil_imp             = new("axil_imp", this);
        axi4_imp             = new("axi4_imp", this);
        compute_imp          = new("compute_imp", this);
        rf_imp               = new("rf_imp", this);
    endfunction

    function void write_stress_rf(ai_reset_fault_item tr);
        if (tr == null) return;
        if (tr.cmd inside {RF_WARM_RESET, RF_COLD_RESET}) begin
            reset_phase_samples++;
            reset_phase_cg.sample(tr.cmd, tr.trig_kind, tr.triggered_by_event);
        end
    endfunction

    function void write_stress_axil(ai_axil_item tr);
        if (tr.is_write && tr.addr == CIMFORGE_REG_CMDQ_TAIL) begin
            if (cmdq_tail_valid && tr.data < last_cmdq_tail)
                observed_cmdq_wrap = 1'b1;
            last_cmdq_tail = tr.data;
            cmdq_tail_valid = 1'b1;
        end
        if (!tr.is_write && tr.addr == CIMFORGE_REG_CPLQ_TAIL) begin
            if (cplq_tail_valid && tr.rdata < last_cplq_tail)
                observed_cplq_wrap = 1'b1;
            last_cplq_tail = tr.rdata;
            cplq_tail_valid = 1'b1;
        end
        if (!tr.is_write && tr.addr == CIMFORGE_REG_QUEUE_STATUS && tr.rdata[2])
            observed_cplq_full = 1'b1;
        if (tr.is_write && tr.addr == CIMFORGE_REG_IRQ_STATUS && tr.data[0])
            observed_irq_w1c = 1'b1;
        if (tr.is_write && tr.addr >= CIMFORGE_SPAD_BASE && tr.strb != 4'hf)
            observed_partial_wstrb = 1'b1;
        if (tr.is_write && tr.addr == CIMFORGE_REG_STATUS && (tr.data[2] || tr.data[1])) begin
            observed_status_clear = 1'b1;
            if (!observed_recovery_valid) begin
                observed_recovery_valid = 1'b1;
                observed_recovery_kind = P1_REC_W1C_CONTINUE;
            end
        end
        if (!tr.is_write && tr.addr == CIMFORGE_REG_STATUS && tr.rdata[2])
            observed_status_error = 1'b1;
        if (tr.is_write && tr.addr == CIMFORGE_REG_ABORT && tr.data[0]) begin
            observed_abort = 1'b1;
            observed_recovery_valid = 1'b1;
            observed_recovery_kind = P1_REC_SW_ABORT;
        end
        sample_observed_boundary();
        try_sample_fault_case();
    endfunction

    function void write_stress_axi4(ai_axi4_observed_item tr);
        bit [63:0] transfer_end;
        if ((tr.kind == AXI_AR) || (tr.kind == AXI_AW)) begin
            transfer_end = tr.addr + ((64'(tr.len) + 1) << tr.size);
            if (tr.kind == AXI_AR) begin
                if (tr.id == 0 && tr.addr < 64'h0000_0000_0000_1000)
                    observed_ext_cmdq = 1'b1;
                if (tr.size == 3'd2) observed_dma_narrow = 1'b1;
                if (axi_read_address_valid && last_axi_read_end[11:0] == 0 &&
                    tr.addr == last_axi_read_end)
                    observed_dma_4k_split = 1'b1;
                last_axi_read_end = transfer_end;
                axi_read_address_valid = 1'b1;
                if (tr.id inside {[4'd1:4'd4]}) read_id_order.push_back(tr.id);
            end else begin
                if (tr.size == 3'd2) observed_dma_narrow = 1'b1;
                if (axi_write_address_valid && last_axi_write_end[11:0] == 0 &&
                    tr.addr == last_axi_write_end)
                    observed_dma_4k_split = 1'b1;
                last_axi_write_end = transfer_end;
                axi_write_address_valid = 1'b1;
            end
        end
        if (tr.kind == AXI_R && tr.last && tr.id inside {[4'd1:4'd4]}) begin
            if (read_id_order.size() != 0) begin
                if (tr.id != read_id_order[0]) observed_ooo_rid = 1'b1;
                foreach (read_id_order[index]) begin
                    if (read_id_order[index] == tr.id) begin
                        read_id_order.delete(index);
                        break;
                    end
                end
            end
        end
        if (((tr.kind == AXI_R) || (tr.kind == AXI_B)) && tr.resp != 2'b00) begin
            observed_axi_error = 1'b1;
            if (tr.resp == 2'b10) begin
                observed_fault_valid = 1'b1;
                observed_fault_kind = P1_FAULT_AXI_SLVERR;
            end else if (tr.resp == 2'b11) begin
                observed_fault_valid = 1'b1;
                observed_fault_kind = P1_FAULT_AXI_DECERR;
            end
            if (tr.id == 4'd0) begin
                observed_engine_valid = 1'b1;
                observed_engine_kind = P1_ENG_FETCH;
            end else if (tr.id inside {[4'd1:4'd4]}) begin
                observed_engine_valid = 1'b1;
                observed_engine_kind = P1_ENG_DMA;
            end
        end
        sample_observed_boundary();
        try_sample_fault_case();
    endfunction

    protected function automatic p1_fault_e decode_error_code(
        bit [3:0] code,
        bit       engine_launched
    );
        case (code)
            4'd2: return P1_FAULT_ILLEGAL_OP;
            4'd3: return P1_FAULT_SW_ABORT;
            4'd4: return P1_FAULT_WATCHDOG;
            4'd5: return P1_FAULT_PARITY_ERROR;
            4'd6: return observed_axi_error ? P1_FAULT_NONE : P1_FAULT_PROT_VIOLATION;
            4'd7: return engine_launched ? P1_FAULT_PROT_VIOLATION : P1_FAULT_ILLEGAL_OP;
            4'd10: return P1_FAULT_PROT_VIOLATION;
            default: return P1_FAULT_NONE;
        endcase
    endfunction

    function void write_stress_compute(ai_compute_cluster_obs obs);
        p1_fault_e decoded_fault;
        if (obs.reset_active && !reset_prev)
            observed_epoch++;
        reset_prev = obs.reset_active;

        observed_engine_error |= obs.engine_error & (obs.engine_busy | obs.engine_done);
        if (obs.launch_valid) begin
            observed_task_id = obs.launch_task_id;
            if (obs.launch_op inside {8'h10, 8'h11, 8'h20, 8'h50, 8'h51, 8'h43}) begin
                crv_launch_samples++;
                crv_workload_cg.sample(
                    obs.launch_op,
                    (obs.launch_op == 8'h11) ? obs.launch_k : obs.launch_length,
                    obs.launch_m,
                    obs.launch_shift,
                    obs.launch_activation,
                    obs.launch_bias_enable
                );
            end
            case (obs.launch_op)
                8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15: begin
                    observed_engine_launch[0] = 1'b1;
                    observed_engine_valid = 1'b1;
                    observed_engine_kind = P1_ENG_SCALAR;
                end
                8'h50, 8'h51: begin
                    observed_engine_launch[1] = 1'b1;
                    observed_engine_valid = 1'b1;
                    observed_engine_kind = P1_ENG_FP;
                end
                8'h20, 8'h21: begin
                    observed_engine_launch[2] = 1'b1;
                    observed_engine_valid = 1'b1;
                    observed_engine_kind = P1_ENG_CNM;
                end
                8'h30, 8'h31: begin
                    observed_engine_launch[3] = 1'b1;
                    observed_engine_valid = 1'b1;
                    observed_engine_kind = P1_ENG_MATRIX;
                end
                8'h32, 8'h33, 8'h34, 8'h35, 8'h36, 8'h37, 8'h38, 8'h39: begin
                    observed_engine_launch[4] = 1'b1;
                    observed_engine_valid = 1'b1;
                    observed_engine_kind = P1_ENG_SFU;
                end
                8'h16, 8'h17: begin
                    observed_engine_launch[5] = 1'b1;
                    observed_engine_valid = 1'b1;
                    observed_engine_kind = P1_ENG_CNN;
                end
                8'h43, 8'h44: begin
                    observed_engine_launch[6] = 1'b1;
                    observed_engine_valid = 1'b1;
                    observed_engine_kind = P1_ENG_KV;
                end
                default: begin end
            endcase
        end
        if (obs.event_valid && obs.event_error && obs.event_error_code != 4'd0) begin
            decoded_fault = decode_error_code(obs.event_error_code, |observed_engine_launch);
            if (decoded_fault != P1_FAULT_NONE) begin
                observed_error_code = obs.event_error_code;
                observed_fault_valid = 1'b1;
                observed_fault_kind = decoded_fault;
                if (decoded_fault == P1_FAULT_ILLEGAL_OP && !observed_engine_valid) begin
                    observed_engine_valid = 1'b1;
                    observed_engine_kind = P1_ENG_SCALAR;
                end
            end
        end
        if (obs.completion_start && obs.completion_error_code != 4'd0) begin
            observed_task_id = obs.completion_task_id;
            decoded_fault = decode_error_code(obs.completion_error_code, |observed_engine_launch);
            if (decoded_fault != P1_FAULT_NONE) begin
                observed_error_code = obs.completion_error_code;
                observed_fault_valid = 1'b1;
                observed_fault_kind = decoded_fault;
                if (decoded_fault == P1_FAULT_ILLEGAL_OP && !observed_engine_valid) begin
                    observed_engine_valid = 1'b1;
                    observed_engine_kind = P1_ENG_SCALAR;
                end
            end
        end
        if (obs.reset_active) begin
            observed_reset = 1'b1;
            observed_recovery_valid = 1'b1;
            observed_recovery_kind = P1_REC_WARM_RESET;
        end
        if (obs.request_client == 3'd1 && obs.selected_spad_valid &&
            obs.selected_spad_write && obs.selected_spad_ready) begin
            if (cpl_write_addr_valid &&
                obs.selected_spad_addr[31:6] == last_cpl_write_addr[31:6] &&
                last_cpl_write_addr[5:0] >= 6'h3c && obs.selected_spad_addr[5:0] == 0)
                observed_cplq_wrap = 1'b1;
            last_cpl_write_addr = obs.selected_spad_addr;
            cpl_write_addr_valid = 1'b1;
        end
        sample_observed_boundary();
        try_sample_fault_case();
    endfunction

    function void begin_fault_case(
        p1_fault_e fault_k,
        p1_engine_e eng_k,
        p1_recovery_e rec_k
    );
        if (fault_case_active && !fault_case_sampled)
            `uvm_error("P1_MONITOR_COVERAGE", "previous fault case ended without observed fault and recovery")
        expected_fault = fault_k;
        expected_engine = eng_k;
        expected_recovery = rec_k;
        fault_case_active = 1'b1;
        fault_case_sampled = 1'b0;
        observed_status_error = 1'b0;
        observed_axi_error = 1'b0;
        observed_engine_error = '0;
        observed_engine_launch = '0;
        observed_abort = 1'b0;
        observed_status_clear = 1'b0;
        observed_reset = 1'b0;
        observed_fault_valid = 1'b0;
        observed_fault_kind = P1_FAULT_NONE;
        observed_error_code = 4'd0;
        observed_task_id = 16'd0;
        observed_engine_valid = 1'b0;
        observed_engine_kind = P1_ENG_SCALAR;
        observed_recovery_valid = 1'b0;
        observed_recovery_kind = P1_REC_W1C_CONTINUE;
    endfunction

    function void try_sample_fault_case();
        if (!fault_case_active || fault_case_sampled) return;
        // Require monitor-decoded (fault, engine, recovery) to match the active
        // fault scenario before sampling — never substitute expected_* for observed_*.
        if (observed_fault_valid && observed_engine_valid && observed_recovery_valid &&
            observed_fault_kind == expected_fault &&
            observed_engine_kind == expected_engine &&
            observed_recovery_kind == expected_recovery) begin
            fault_samples++;
            p1_fault_recovery_cg.sample(observed_fault_kind, observed_engine_kind, observed_recovery_kind);
            fault_case_sampled = 1'b1;
        end
    endfunction

    function void finish_fault_case();
        if (!fault_case_active || !fault_case_sampled)
            `uvm_error("P1_FAULT_ORACLE_MISMATCH", $sformatf(
                "epoch=%0d task_id=0x%04h fault case did not match monitor observations: exp=(%0d,%0d,%0d) obs=(%0d[v=%0b,code=%0d],%0d[v=%0b],%0d[v=%0b])",
                observed_epoch, observed_task_id,
                expected_fault, expected_engine, expected_recovery,
                observed_fault_kind, observed_fault_valid, observed_error_code,
                observed_engine_kind, observed_engine_valid,
                observed_recovery_kind, observed_recovery_valid))
        fault_case_active = 1'b0;
        observed_status_error = 1'b0;
        observed_axi_error = 1'b0;
        observed_engine_error = '0;
        observed_engine_launch = '0;
        observed_abort = 1'b0;
        observed_status_clear = 1'b0;
        observed_reset = 1'b0;
        observed_fault_valid = 1'b0;
        observed_fault_kind = P1_FAULT_NONE;
        observed_error_code = 4'd0;
        observed_engine_valid = 1'b0;
        observed_recovery_valid = 1'b0;
    endfunction

    function void sample_observed_boundary();
        if (observed_ext_cmdq || observed_cmdq_wrap || observed_cplq_wrap ||
            observed_cplq_full || observed_dma_4k_split || observed_dma_narrow ||
            observed_ooo_rid || observed_irq_w1c || observed_partial_wstrb) begin
            boundary_samples++;
            p1_boundary_cg.sample(observed_ext_cmdq, observed_cmdq_wrap,
                observed_cplq_wrap, observed_cplq_full, observed_dma_4k_split,
                observed_dma_narrow, observed_ooo_rid, observed_irq_w1c,
                observed_partial_wstrb);
        end
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        if (fault_samples > 0 || boundary_samples > 0 || crv_launch_samples > 0 || reset_phase_samples > 0) begin
            `uvm_info("P1_STRESS_COVERAGE", $sformatf(
                "fault_samples=%0d boundary_samples=%0d crv_launches=%0d reset_phases=%0d | fault_cg=%.1f%% cross_3d=%.2f%% boundary=%.1f%% crv_workload=%.1f%% reset_phase=%.1f%%",
                fault_samples, boundary_samples, crv_launch_samples, reset_phase_samples,
                p1_fault_recovery_cg.get_inst_coverage(),
                p1_fault_recovery_cg.cx_fault_engine_recovery.get_inst_coverage(),
                p1_boundary_cg.get_inst_coverage(),
                crv_workload_cg.get_inst_coverage(),
                reset_phase_cg.get_inst_coverage()), UVM_LOW)
        end
    endfunction
endclass
