class ai_axi4_slave_sequencer extends uvm_sequencer #(ai_axi4_slave_item);
    `uvm_component_utils(ai_axi4_slave_sequencer)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
endclass
