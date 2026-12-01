class ai_p0_vseq_reactive_test extends ai_base_test;
    `uvm_component_utils(ai_p0_vseq_reactive_test)

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        uvm_config_db#(bit)::set(this, "env.scoreboard", "allow_error_responses", 1'b1);
        super.build_phase(phase);
    endfunction

    task run_phase(uvm_phase phase);
        ai_p0_vseq_reactive_seq seq;
        phase.raise_objection(this);
        seq = ai_p0_vseq_reactive_seq::type_id::create("seq");
        seq.start(env.vsqr);
        phase.drop_objection(this);
    endtask
endclass
