// Standalone Reset / Fault Agent (Figure 6 Sprint 3).
// Decouples asynchronous reset and cycle-phased fault/abort injection from
// virtual sequences and broadcasts every injected action via TLM analysis_port.
typedef enum int {
    RF_WAIT_CYCLES = 0,
    RF_WARM_RESET  = 1,
    RF_COLD_RESET  = 2
} ai_rf_cmd_e;

class ai_reset_fault_item extends uvm_sequence_item;
    rand ai_rf_cmd_e  cmd;
    rand int unsigned delay_cycles;
    rand int unsigned reset_cycles;
    rand bit          clear_ddr;

    constraint c_reasonable {
        delay_cycles inside {[1:32]};
        reset_cycles inside {[4:16]};
    }

    `uvm_object_utils_begin(ai_reset_fault_item)
        `uvm_field_enum(ai_rf_cmd_e, cmd, UVM_DEFAULT)
        `uvm_field_int(delay_cycles, UVM_DEFAULT)
        `uvm_field_int(reset_cycles, UVM_DEFAULT)
        `uvm_field_int(clear_ddr, UVM_DEFAULT)
    `uvm_object_utils_end

    function new(string name = "ai_reset_fault_item");
        super.new(name);
        cmd          = RF_WAIT_CYCLES;
        delay_cycles = 4;
        reset_cycles = 8;
        clear_ddr    = 1'b0;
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
    int unsigned resets_driven;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        void'(uvm_config_db#(virtual ai_sys_ctrl_if)::get(this, "", "sys_vif", sys_vif));
    endfunction

    task run_phase(uvm_phase phase);
        ai_reset_fault_item req, cloned;
        forever begin
            seq_item_port.get_next_item(req);
            if (sys_vif != null) begin
                case (req.cmd)
                    RF_WAIT_CYCLES: sys_vif.wait_cycles(req.delay_cycles);
                    RF_WARM_RESET: begin
                        if (req.delay_cycles > 0) sys_vif.wait_cycles(req.delay_cycles);
                        sys_vif.pulse_dut_reset(req.reset_cycles, 1'b0);
                        resets_driven++;
                    end
                    RF_COLD_RESET: begin
                        if (req.delay_cycles > 0) sys_vif.wait_cycles(req.delay_cycles);
                        sys_vif.pulse_dut_reset(req.reset_cycles, 1'b1);
                        resets_driven++;
                    end
                    default: begin end
                endcase
            end
            $cast(cloned, req.clone());
            ap.write(cloned);
            seq_item_port.item_done();
        end
    endtask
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
