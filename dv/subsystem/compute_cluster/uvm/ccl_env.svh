class ccl_env extends uvm_env;
    `uvm_component_utils(ccl_env)
    ccl_launch_agent agent;
    ccl_scoreboard   sb;
    ccl_coverage     cov;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
        agent = ccl_launch_agent::type_id::create("agent", this);
        sb = ccl_scoreboard::type_id::create("sb", this);
        cov = ccl_coverage::type_id::create("cov", this);
    endfunction
    function void connect_phase(uvm_phase phase);
        agent.mon.launch_ap.connect(sb.launch_imp);
        agent.mon.done_ap.connect(sb.done_imp);
        agent.mon.abort_ap.connect(sb.abort_imp);
        agent.mon.reset_ap.connect(sb.reset_imp);
        agent.mon.launch_ap.connect(cov.analysis_export);
        agent.mon.done_ap.connect(cov.done_imp);
    endfunction
endclass
