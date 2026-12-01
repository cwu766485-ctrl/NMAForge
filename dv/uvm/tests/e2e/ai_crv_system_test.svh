// Sprint 3 system-level Constrained Random Verification (CRV) test.
class ai_crv_system_test extends ai_base_test;
    `uvm_component_utils(ai_crv_system_test)

    function new(string name = "ai_crv_system_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "env.axi4_agent", "is_active", UVM_ACTIVE);
        uvm_config_db#(bit)::set(this, "env.compute_scoreboard", "strict_golden_mode", 1'b1);
    endfunction

    task run_phase(uvm_phase phase);
        ai_crv_workload_seq seq;
        phase.raise_objection(this);
        seq = ai_crv_workload_seq::type_id::create("crv_seq");
        seq.start(env.vsqr);
        phase.drop_objection(this);
    endtask
endclass
