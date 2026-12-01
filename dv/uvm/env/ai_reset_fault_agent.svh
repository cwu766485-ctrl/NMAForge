// Standalone Event-Triggered Reset / Fault Agent (Figure 6 Sprint 3 + P0-5).
// Decouples asynchronous reset and event-phased fault/abort injection from
// virtual sequences, listens to compute_monitor.ap for real RTL lifecycle events,
// and broadcasts every injected action via TLM analysis_port.
typedef enum int {
    RF_WAIT_CYCLES = 0,
    RF_WARM_RESET  = 1,
    RF_COLD_RESET  = 2
} ai_rf_cmd_e;

typedef enum int {
    RF_TRIG_IMMEDIATE     = 0,
    RF_TRIG_DESC_FETCH    = 1,
    RF_TRIG_ENGINE_LAUNCH = 2,
    RF_TRIG_SPAD_READ     = 3,
    RF_TRIG_RESULT_WB     = 4,
    RF_TRIG_CPL_WORD      = 5,
    RF_TRIG_ENGINE_BUSY   = 6
} ai_rf_trigger_e;

class ai_reset_fault_item extends uvm_sequence_item;
    rand ai_rf_cmd_e     cmd;
    rand ai_rf_trigger_e trig_kind;
    rand int unsigned    trig_count;
    rand int unsigned    delay_cycles;
    rand int unsigned    reset_cycles;
    rand bit             clear_ddr;
    int unsigned         timeout_cycles;
    bit                  strict_trigger;
    bit                  triggered_by_event;
    bit                  timed_out;
    bit                  aborted_on_miss;

    constraint c_reasonable {
        trig_count inside {[1:4]};
        delay_cycles inside {[0:32]};
        reset_cycles inside {[4:16]};
    }

    `uvm_object_utils_begin(ai_reset_fault_item)
        `uvm_field_enum(ai_rf_cmd_e, cmd, UVM_DEFAULT)
        `uvm_field_enum(ai_rf_trigger_e, trig_kind, UVM_DEFAULT)
        `uvm_field_int(trig_count, UVM_DEFAULT)
        `uvm_field_int(delay_cycles, UVM_DEFAULT)
        `uvm_field_int(reset_cycles, UVM_DEFAULT)
        `uvm_field_int(clear_ddr, UVM_DEFAULT)
        `uvm_field_int(triggered_by_event, UVM_DEFAULT)
        `uvm_field_int(timed_out, UVM_DEFAULT)
    `uvm_object_utils_end

    function new(string name = "ai_reset_fault_item");
        super.new(name);
        cmd                = RF_WAIT_CYCLES;
        trig_kind          = RF_TRIG_IMMEDIATE;
        trig_count         = 1;
        delay_cycles       = 0;
        reset_cycles       = 8;
        clear_ddr          = 1'b0;
        timeout_cycles     = 20000;
        strict_trigger     = 1'b1;
        triggered_by_event = 1'b0;
        timed_out          = 1'b0;
        aborted_on_miss    = 1'b0;
    endfunction
endclass

class ai_reset_fault_sequencer extends uvm_sequencer #(ai_reset_fault_item);
    `uvm_component_utils(ai_reset_fault_sequencer)
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
endclass

class ai_reset_fault_driver extends uvm_driver #(ai_reset_fault_item);
    `uvm_component_utils(ai_reset_fault_driver)
    virtual ai_sys_ctrl_if sys_vif;
    uvm_analysis_port #(ai_reset_fault_item) ap;
    uvm_analysis_imp #(ai_compute_cluster_obs, ai_reset_fault_driver) compute_imp;

    int unsigned    resets_driven;
    int unsigned    event_triggered_resets;
    bit             armed;
    ai_rf_trigger_e armed_trig;
    int unsigned    armed_target_count;
    int unsigned    armed_hit_count;
    uvm_event       trig_ev;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap          = new("ap", this);
        compute_imp = new("compute_imp", this);
        trig_ev     = new("trig_ev");
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        void'(uvm_config_db#(virtual ai_sys_ctrl_if)::get(this, "", "sys_vif", sys_vif));
    endfunction

    function void write(ai_compute_cluster_obs obs);
        bit matched;
        if (!armed || obs == null || obs.reset_active) return;
        matched = 1'b0;
        case (armed_trig)
            RF_TRIG_DESC_FETCH:    matched = obs.descriptor_done;
            RF_TRIG_ENGINE_LAUNCH: matched = obs.launch_valid;
            RF_TRIG_SPAD_READ:     matched = (obs.selected_spad_valid && !obs.selected_spad_write &&
                                              obs.selected_spad_ready && obs.request_client == 3'd2);
            RF_TRIG_RESULT_WB:     matched = (obs.selected_spad_valid && obs.selected_spad_write &&
                                              obs.selected_spad_ready && obs.request_client == 3'd2);
            RF_TRIG_CPL_WORD:      matched = (obs.selected_spad_valid && obs.selected_spad_write &&
                                              obs.selected_spad_ready && obs.request_client == 3'd1);
            RF_TRIG_ENGINE_BUSY:   matched = (|obs.engine_busy);
            default:               matched = 1'b0;
        endcase
        if (matched) begin
            armed_hit_count++;
            if (armed_hit_count >= armed_target_count) begin
                armed = 1'b0;
                trig_ev.trigger();
            end
        end
    endfunction

    task run_phase(uvm_phase phase);
        ai_reset_fault_item req, cloned;
        forever begin
            seq_item_port.get_next_item(req);
            req.triggered_by_event = 1'b0;
            req.timed_out          = 1'b0;
            if (sys_vif != null) begin
                if (req.trig_kind != RF_TRIG_IMMEDIATE) begin
                    armed_trig         = req.trig_kind;
                    armed_target_count = (req.trig_count == 0) ? 1 : req.trig_count;
                    armed_hit_count    = 0;
                    trig_ev.reset();
                    armed              = 1'b1;
                    fork
                        begin
                            trig_ev.wait_trigger();
                            req.triggered_by_event = 1'b1;
                        end
                        begin
                            sys_vif.wait_cycles(req.timeout_cycles > 0 ? req.timeout_cycles : 20000);
                            req.timed_out = 1'b1;
                        end
                    join_any
                    disable fork;
                    armed = 1'b0;
                    if (req.timed_out) begin
                        if (req.strict_trigger) begin
                            req.aborted_on_miss = 1'b1;
                            `uvm_error("RF_STRICT_TRIGGER_MISS", $sformatf(
                                "Strict event trigger %s (count=%0d) timed out after %0d cycles; aborting %s injection (no arbitrary-time fallback)",
                                req.trig_kind.name(), armed_target_count, req.timeout_cycles, req.cmd.name()))
                        end else begin
                            `uvm_warning("RF_TRIGGER_TIMEOUT", $sformatf(
                                "Non-strict event trigger %s (count=%0d) timed out after %0d cycles",
                                req.trig_kind.name(), armed_target_count, req.timeout_cycles))
                        end
                    end else begin
                        `uvm_info("RF_EVENT_TRIGGER", $sformatf(
                            "Event trigger %s fired (hit=%0d), executing %s after %0d cycles",
                            req.trig_kind.name(), armed_hit_count, req.cmd.name(), req.delay_cycles), UVM_LOW)
                    end
                end
                if (!req.aborted_on_miss) begin
                    case (req.cmd)
                        RF_WAIT_CYCLES: if (req.delay_cycles > 0) sys_vif.wait_cycles(req.delay_cycles);
                        RF_WARM_RESET: begin
                            if (req.delay_cycles > 0) sys_vif.wait_cycles(req.delay_cycles);
                            sys_vif.pulse_dut_reset(req.reset_cycles, 1'b0);
                            resets_driven++;
                            if (req.triggered_by_event) event_triggered_resets++;
                        end
                        RF_COLD_RESET: begin
                            if (req.delay_cycles > 0) sys_vif.wait_cycles(req.delay_cycles);
                            sys_vif.pulse_dut_reset(req.reset_cycles, 1'b1);
                            resets_driven++;
                            if (req.triggered_by_event) event_triggered_resets++;
                        end
                        default: begin end
                    endcase
                end
            end
            $cast(cloned, req.clone());
            ap.write(cloned);
            seq_item_port.item_done();
        end
    endtask

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        if (resets_driven > 0) begin
            `uvm_info("RF_AGENT_SUMMARY", $sformatf(
                "resets_driven=%0d event_triggered_resets=%0d",
                resets_driven, event_triggered_resets), UVM_LOW)
        end
    endfunction
endclass

class ai_reset_fault_agent extends uvm_agent;
    `uvm_component_utils(ai_reset_fault_agent)
    ai_reset_fault_sequencer sequencer;
    ai_reset_fault_driver    driver;
    uvm_analysis_port #(ai_reset_fault_item) ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        sequencer = ai_reset_fault_sequencer::type_id::create("sequencer", this);
        driver    = ai_reset_fault_driver::type_id::create("driver", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        driver.seq_item_port.connect(sequencer.seq_item_export);
        ap = driver.ap;
    endfunction
endclass
