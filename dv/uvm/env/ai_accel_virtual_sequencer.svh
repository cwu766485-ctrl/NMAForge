// Top-level virtual sequencer coordinating AXI-Lite control, Reactive AXI4
// slave responder policies, UVM RAL register model, and system reset/IRQ control.
class ai_accel_virtual_sequencer extends uvm_sequencer;
    `uvm_component_utils(ai_accel_virtual_sequencer)

    ai_axil_sequencer        axil_sqr;
    ai_axi4_slave_sequencer  axi4_slave_sqr;
    ai_reset_fault_sequencer reset_fault_sqr;
    ai_accel_reg_block       reg_model;
    virtual ai_sys_ctrl_if   sys_vif;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction
endclass
