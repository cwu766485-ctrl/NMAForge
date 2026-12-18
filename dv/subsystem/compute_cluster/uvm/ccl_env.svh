class ccl_env extends uvm_env;
    `uvm_component_utils(ccl_env)
    ccl_launch_agent          agent;
    ccl_stimulus_checker      stim_chk;
    ccl_mem_integrity_checker mem_chk;
    ccl_scoreboard            sb;
    ccl_coverage              cov;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
        agent    = ccl_launch_agent::type_id::create("agent", this);
        stim_chk = ccl_stimulus_checker::type_id::create("stim_chk", this);
        mem_chk  = ccl_mem_integrity_checker::type_id::create("mem_chk", this);
        sb       = ccl_scoreboard::type_id::create("sb", this);
        cov      = ccl_coverage::type_id::create("cov", this);
    endfunction
    function void connect_phase(uvm_phase phase);
        agent.drv.driver_item_ap.connect(stim_chk.drv_imp);
        agent.mon.attempt_ap.connect(stim_chk.attempt_imp);
        agent.mon.reset_ap.connect(stim_chk.reset_imp);
        agent.mon.launch_ap.connect(mem_chk.launch_imp);
        agent.mon.done_ap.connect(mem_chk.done_imp);
        agent.mon.reset_ap.connect(mem_chk.reset_imp);
        agent.mon.launch_ap.connect(sb.launch_imp);
        agent.mon.done_ap.connect(sb.done_imp);
        agent.mon.abort_ap.connect(sb.abort_imp);
        agent.mon.reset_ap.connect(sb.reset_imp);
        agent.mon.launch_ap.connect(cov.analysis_export);
        agent.mon.done_ap.connect(cov.done_imp);
    endfunction
endclass
