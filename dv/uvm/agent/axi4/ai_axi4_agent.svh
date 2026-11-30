class ai_axi4_agent extends uvm_agent;
    `uvm_component_utils(ai_axi4_agent)
    ai_axi4_monitor         monitor;
    ai_axi4_slave_sequencer slave_sequencer;
    ai_axi4_slave_driver    slave_driver;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(uvm_active_passive_enum)::get(this, "", "is_active", is_active))
            is_active = UVM_ACTIVE;
        monitor = ai_axi4_monitor::type_id::create("monitor", this);
        if (is_active == UVM_ACTIVE) begin
            slave_sequencer = ai_axi4_slave_sequencer::type_id::create("slave_sequencer", this);
            slave_driver    = ai_axi4_slave_driver::type_id::create("slave_driver", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        super.connect_phase(phase);
        if (is_active == UVM_ACTIVE)
            slave_driver.seq_item_port.connect(slave_sequencer.seq_item_export);
    endfunction
endclass
