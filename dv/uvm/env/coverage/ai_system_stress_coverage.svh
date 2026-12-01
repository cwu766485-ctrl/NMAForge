// P1 system-level functional coverage collector:
// Tracks fault x engine x recovery cross matrix and protocol/queue/DMA
// boundary events across top-level virtual sequences.
`uvm_analysis_imp_decl(_stress_axil)
`uvm_analysis_imp_decl(_stress_axi4)
`uvm_analysis_imp_decl(_stress_compute)

typedef enum int {
    P1_FAULT_NONE           = 0,
    P1_FAULT_ILLEGAL_OP     = 1,
    P1_FAULT_PROT_VIOLATION = 2,
    P1_FAULT_AXI_SLVERR     = 3,
    P1_FAULT_AXI_DECERR     = 4,
    P1_FAULT_WATCHDOG       = 5,
    P1_FAULT_SW_ABORT       = 6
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

    int unsigned fault_samples;
    int unsigned boundary_samples;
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
        cx_fault_engine_recovery: cross cp_fault, cp_engine, cp_recovery {
            ignore_bins na_decerr_abort = binsof(cp_fault.axi_decerr) && binsof(cp_recovery.sw_abort);
            ignore_bins na_ill_abort    = binsof(cp_fault.illegal_op) && binsof(cp_recovery.sw_abort);
            ignore_bins na_slverr_abort = binsof(cp_fault.axi_slverr) && binsof(cp_recovery.sw_abort);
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
        axil_imp             = new("axil_imp", this);
        axi4_imp             = new("axi4_imp", this);
        compute_imp          = new("compute_imp", this);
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
        if (tr.is_write && tr.addr == CIMFORGE_REG_STATUS && (tr.data[2] || tr.data[1]))
            observed_status_clear = 1'b1;
        if (!tr.is_write && tr.addr == CIMFORGE_REG_STATUS && tr.rdata[2])
            observed_status_error = 1'b1;
        if (tr.is_write && tr.addr == CIMFORGE_REG_ABORT && tr.data[0])
            observed_abort = 1'b1;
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
        if (((tr.kind == AXI_R) || (tr.kind == AXI_B)) && tr.resp != 2'b00)
            observed_axi_error = 1'b1;
        sample_observed_boundary();
        try_sample_fault_case();
    endfunction

    function void write_stress_compute(ai_compute_cluster_obs obs);
        observed_engine_error |= obs.engine_error & (obs.engine_busy | obs.engine_done);
        if (obs.launch_valid) begin
            case (obs.launch_op)
                8'h10, 8'h11, 8'h12, 8'h13, 8'h14, 8'h15: observed_engine_launch[0] = 1'b1;
                8'h50, 8'h51: observed_engine_launch[1] = 1'b1;
                8'h20, 8'h21: observed_engine_launch[2] = 1'b1;
                8'h30, 8'h31: observed_engine_launch[3] = 1'b1;
                8'h32, 8'h33, 8'h34, 8'h35, 8'h36, 8'h37, 8'h38, 8'h39:
                    observed_engine_launch[4] = 1'b1;
                8'h16, 8'h17: observed_engine_launch[5] = 1'b1;
                8'h43, 8'h44: observed_engine_launch[6] = 1'b1;
                default: begin end
            endcase
        end
        observed_reset |= obs.reset_active;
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
    endfunction

    function void try_sample_fault_case();
        bit fault_seen;
        bit recovery_seen;
        bit engine_seen;
        if (!fault_case_active || fault_case_sampled) return;
        fault_seen = observed_status_error || observed_axi_error || (|observed_engine_error);
        engine_seen = 1'b1;
        if (expected_engine <= P1_ENG_KV) begin
            if (expected_engine == P1_ENG_SCALAR && expected_fault == P1_FAULT_ILLEGAL_OP)
                engine_seen = observed_status_error;
            else
                engine_seen = observed_engine_launch[expected_engine];
        end
        if (expected_engine == P1_ENG_DMA || expected_engine == P1_ENG_FETCH)
            engine_seen = observed_axi_error;
        case (expected_recovery)
            P1_REC_W1C_CONTINUE: recovery_seen = observed_status_clear;
            P1_REC_SW_ABORT: recovery_seen = observed_abort;
            P1_REC_WARM_RESET: recovery_seen = observed_reset;
            default: recovery_seen = 1'b0;
        endcase
        if (fault_seen && engine_seen && recovery_seen) begin
            fault_samples++;
            p1_fault_recovery_cg.sample(expected_fault, expected_engine, expected_recovery);
            fault_case_sampled = 1'b1;
        end
    endfunction

    function void finish_fault_case();
        if (!fault_case_active || !fault_case_sampled)
            `uvm_error("P1_MONITOR_COVERAGE", $sformatf(
                "fault case was not sampled from monitor events fault=%0d engine=%0d recovery=%0d status_error=%0b axi_error=%0b engine_error=%07b abort=%0b status_clear=%0b reset=%0b",
                expected_fault, expected_engine, expected_recovery, observed_status_error,
                observed_axi_error, observed_engine_error, observed_abort,
                observed_status_clear, observed_reset))
        fault_case_active = 1'b0;
        observed_status_error = 1'b0;
        observed_axi_error = 1'b0;
        observed_engine_error = '0;
        observed_engine_launch = '0;
        observed_abort = 1'b0;
        observed_status_clear = 1'b0;
        observed_reset = 1'b0;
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
        if (fault_samples > 0 || boundary_samples > 0) begin
            `uvm_info("P1_STRESS_COVERAGE", $sformatf(
                "monitor_validated_fault_samples=%0d boundary_samples=%0d fault_engine_recovery_cov=%.1f%% boundary_cov=%.1f%%",
                fault_samples, boundary_samples,
                p1_fault_recovery_cg.get_inst_coverage(),
                p1_boundary_cg.get_inst_coverage()), UVM_LOW)
        end
    endfunction
endclass
