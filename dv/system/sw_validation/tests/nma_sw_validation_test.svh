class nma_sw_validation_test extends uvm_test;
    `uvm_component_utils(nma_sw_validation_test)

    nma_sw_validation_env env;

    function new(string name = "nma_sw_validation_test", uvm_component parent = null);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        env = nma_sw_validation_env::type_id::create("env", this);
        uvm_config_db#(uvm_active_passive_enum)::set(this, "env.axi4_agent", "is_active", UVM_PASSIVE);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        nma_sw_dpi_pkg::g_env = env;
    endfunction

    task run_phase(uvm_phase phase);
        nma_sw_dpi_vseq seq;
        phase.raise_objection(this);
        seq = nma_sw_dpi_vseq::type_id::create("sw_dpi_vseq");
        seq.start(env.vsqr);
        phase.drop_objection(this);
    endtask
endclass
