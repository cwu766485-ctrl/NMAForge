// Top-level UVM E2E test for NMAForge v1.7 Matrix (0x30/0x31/0x52/0x53),
// Queued DMA (0x60 + expand_i4 + Store WDATA check), and SFU streaming/core
// operators (0x32/0x39/0x33/0x38/0x35/0x37) in strict_golden_mode.
class ai_v17_matrix_sfu_qdma_e2e_test extends ai_base_test;
    `uvm_component_utils(ai_v17_matrix_sfu_qdma_e2e_test)

    function new(string name = "ai_v17_matrix_sfu_qdma_e2e_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "env.axi4_agent", "is_active", UVM_ACTIVE);
        uvm_config_db#(bit)::set(this, "env.compute_scoreboard", "strict_golden_mode", 1'b1);
    endfunction

    task run_phase(uvm_phase phase);
        ai_v17_matrix_sfu_qdma_e2e_seq seq;
        phase.raise_objection(this, "run v1.7 Matrix + SFU + Queued DMA E2E test");
        seq = ai_v17_matrix_sfu_qdma_e2e_seq::type_id::create("v17_matrix_sfu_qdma_e2e_seq");
        seq.start(env.vsqr);
        phase.drop_objection(this, "v1.7 Matrix + SFU + Queued DMA E2E test completed");
    endtask
endclass
