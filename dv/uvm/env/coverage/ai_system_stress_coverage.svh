// P1 system-level functional coverage collector:
// Tracks fault x engine x recovery cross matrix and protocol/queue/DMA
// boundary events across top-level virtual sequences.
typedef enum int {
    P1_FAULT_NONE           = 0,
    P1_FAULT_ILLEGAL_OP     = 1,
    P1_FAULT_PROT_VIOLATION = 2,
    P1_FAULT_AXI_SLVERR     = 3,
    P1_FAULT_AXI_DECERR     = 4,
    P1_FAULT_WATCHDOG       = 5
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

    int unsigned fault_samples;
    int unsigned boundary_samples;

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
        cx_fault_rec: cross cp_fault, cp_recovery {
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
    endfunction

    function void sample_fault(p1_fault_e fault_k, p1_engine_e eng_k, p1_recovery_e rec_k);
        fault_samples++;
        p1_fault_recovery_cg.sample(fault_k, eng_k, rec_k);
    endfunction

    function void sample_boundary(
        bit ext_cmdq      = 1'b0,
        bit cmdq_wrap     = 1'b0,
        bit cplq_wrap     = 1'b0,
        bit cplq_full_bp  = 1'b0,
        bit dma_4k_cross  = 1'b0,
        bit dma_narrow    = 1'b0,
        bit ooo_rid       = 1'b0,
        bit irq_w1c       = 1'b0,
        bit partial_wstrb = 1'b0
    );
        boundary_samples++;
        p1_boundary_cg.sample(ext_cmdq, cmdq_wrap, cplq_wrap, cplq_full_bp,
                              dma_4k_cross, dma_narrow, ooo_rid, irq_w1c, partial_wstrb);
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        if (fault_samples > 0 || boundary_samples > 0) begin
            `uvm_info("P1_STRESS_COVERAGE", $sformatf(
                "fault_samples=%0d boundary_samples=%0d fault_rec_cov=%.1f%% boundary_cov=%.1f%%",
                fault_samples, boundary_samples,
                p1_fault_recovery_cg.get_inst_coverage(),
                p1_boundary_cg.get_inst_coverage()), UVM_LOW)
        end
    endfunction
endclass
