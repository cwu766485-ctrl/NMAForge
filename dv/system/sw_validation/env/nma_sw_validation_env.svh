class nma_sw_validation_env extends ai_accel_env;
    `uvm_component_utils(nma_sw_validation_env)

    nma_sw_validation_checker  sw_checker;
    nma_sw_validation_coverage sw_cov;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sw_checker = nma_sw_validation_checker::type_id::create("sw_checker", this);
        sw_cov     = nma_sw_validation_coverage::type_id::create("sw_cov", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        axil_agent.monitor.ap.connect(sw_checker.axil_imp);
        axi4_agent.monitor.ap.connect(sw_checker.axi4_imp);
        compute_monitor.ap.connect(sw_checker.compute_imp);

        axil_agent.monitor.ap.connect(sw_cov.axil_imp);
        axi4_agent.monitor.ap.connect(sw_cov.axi4_imp);
        compute_monitor.ap.connect(sw_cov.compute_imp);
    endfunction
endclass
