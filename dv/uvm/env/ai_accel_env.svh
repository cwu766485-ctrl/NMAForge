class ai_accel_env extends uvm_env;
    `uvm_component_utils(ai_accel_env)
    ai_axil_agent                axil_agent;
    ai_axi4_agent                axi4_agent;
    ai_reset_fault_agent         reset_fault_agent;
    ai_accel_scoreboard          scoreboard;
    ai_axi4_ledger               axi4_ledger;
    ai_axil_coverage             axil_cov;
    ai_axi4_coverage             axi4_cov;
    ai_compute_cluster_monitor   compute_monitor;
    ai_compute_cluster_scoreboard compute_scoreboard;
    ai_compute_cluster_coverage  compute_coverage;
    ai_system_stress_coverage    stress_cov;

    // P0: UVM RAL + Virtual Sequencer
    ai_accel_reg_block                reg_model;
    ai_axil_reg_adapter               reg_adapter;
    uvm_reg_predictor #(ai_axil_item) reg_predictor;
    ai_accel_virtual_sequencer        vsqr;
    virtual ai_sys_ctrl_if            sys_vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        int unsigned spad_words_per_bank;
        super.build_phase(phase);
        axil_agent         = ai_axil_agent::type_id::create("axil_agent", this);
        axi4_agent         = ai_axi4_agent::type_id::create("axi4_agent", this);
        reset_fault_agent  = ai_reset_fault_agent::type_id::create("reset_fault_agent", this);
        scoreboard         = ai_accel_scoreboard::type_id::create("scoreboard", this);
        axi4_ledger        = ai_axi4_ledger::type_id::create("axi4_ledger", this);
        axil_cov           = ai_axil_coverage::type_id::create("axil_cov", this);
        axi4_cov           = ai_axi4_coverage::type_id::create("axi4_cov", this);
        compute_monitor    = ai_compute_cluster_monitor::type_id::create("compute_monitor", this);
        compute_scoreboard = ai_compute_cluster_scoreboard::type_id::create("compute_scoreboard", this);
        compute_coverage   = ai_compute_cluster_coverage::type_id::create("compute_coverage", this);
        stress_cov         = ai_system_stress_coverage::type_id::create("stress_cov", this);

        reg_model     = ai_accel_reg_block::type_id::create("reg_model");
        spad_words_per_bank = 32768;
        void'(uvm_config_db#(int unsigned)::get(this, "", "spad_words_per_bank", spad_words_per_bank));
        reg_model.spad_bytes_cfg = spad_words_per_bank * 16;
        reg_model.build();
        reg_adapter   = ai_axil_reg_adapter::type_id::create("reg_adapter");
        reg_predictor = uvm_reg_predictor#(ai_axil_item)::type_id::create("reg_predictor", this);
        vsqr          = ai_accel_virtual_sequencer::type_id::create("vsqr", this);
        void'(uvm_config_db#(virtual ai_sys_ctrl_if)::get(this, "", "sys_vif", sys_vif));
    endfunction

    function void connect_phase(uvm_phase phase);
        axil_agent.monitor.ap.connect(scoreboard.axil_imp);
        axil_agent.monitor.ap.connect(axil_cov.analysis_export);
        axi4_agent.monitor.ap.connect(scoreboard.axi4_imp);
        axi4_agent.monitor.ap.connect(axi4_ledger.axi4_imp);
        axi4_agent.monitor.ap.connect(axi4_cov.analysis_export);
        compute_monitor.ap.connect(compute_scoreboard.analysis_export);
        compute_monitor.ap.connect(axi4_ledger.compute_imp);
        compute_monitor.ap.connect(compute_coverage.analysis_export);
        compute_monitor.ap.connect(reset_fault_agent.driver.compute_imp);
        axi4_ledger.legacy_expect_dma_read_error = scoreboard.expect_dma_read_error;
        axil_agent.monitor.ap.connect(stress_cov.axil_imp);
        axi4_agent.monitor.ap.connect(stress_cov.axi4_imp);
        compute_monitor.ap.connect(stress_cov.compute_imp);
        reset_fault_agent.ap.connect(stress_cov.rf_imp);

        // Connect RAL frontdoor + explicit predictor
        reg_model.axil_map.set_sequencer(axil_agent.sequencer, reg_adapter);
        reg_model.axil_map.set_auto_predict(1'b0);
        reg_predictor.map     = reg_model.axil_map;
        reg_predictor.adapter = reg_adapter;
        axil_agent.monitor.ap.connect(reg_predictor.bus_in);

        // Wire virtual sequencer handles
        vsqr.axil_sqr        = axil_agent.sequencer;
        vsqr.axi4_slave_sqr  = (axi4_agent.is_active == UVM_ACTIVE) ? axi4_agent.slave_sequencer : null;
        vsqr.reset_fault_sqr = reset_fault_agent.sequencer;
        vsqr.reg_model       = reg_model;
        vsqr.sys_vif         = sys_vif;
    endfunction
endclass
