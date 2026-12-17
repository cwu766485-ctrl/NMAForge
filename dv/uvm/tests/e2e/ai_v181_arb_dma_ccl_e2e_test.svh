// P2 Top-level UVM E2E test for real ai_spad_arbiter + DMA + Compute Cluster
// integration (NMAForge CCL UVM v1.8.1).
class ai_v181_arb_dma_ccl_e2e_test extends ai_base_test;
    `uvm_component_utils(ai_v181_arb_dma_ccl_e2e_test)

    function new(string name = "ai_v181_arb_dma_ccl_e2e_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "env.axi4_agent", "is_active", UVM_ACTIVE);
        uvm_config_db#(bit)::set(this, "env.compute_scoreboard", "strict_golden_mode", 1'b1);
    endfunction

    task run_phase(uvm_phase phase);
        ai_v181_arb_dma_ccl_e2e_seq seq;
        phase.raise_objection(this, "run v1.8.1 real arbiter + DMA + CCL E2E test");
        seq = ai_v181_arb_dma_ccl_e2e_seq::type_id::create("v181_arb_dma_ccl_e2e_seq");
        seq.start(env.vsqr);
        phase.drop_objection(this, "v1.8.1 real arbiter + DMA + CCL E2E test completed");
    endtask
endclass
