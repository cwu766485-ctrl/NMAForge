class ai_ral_sanity_test extends ai_base_test;
    `uvm_component_utils(ai_ral_sanity_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        uvm_config_db#(bit)::set(this, "env.scoreboard", "allow_error_responses", 1'b1);
        super.build_phase(phase);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        // Register-only test does not exercise compute-cluster SPAD traffic.
        env.compute_scoreboard.require_memory_traffic = 1'b0;
    endfunction

    task run_phase(uvm_phase phase);
        ai_ral_sanity_seq seq;
        phase.raise_objection(this);
        seq = ai_ral_sanity_seq::type_id::create("seq");
        seq.start(env.vsqr);
        phase.drop_objection(this);
    endtask
endclass
