// P1-9: Passive IRQ Monitor, IRQ/CSR Side-Effect Checker, and RAL Reset Synchronizer.
// - Passively monitors DUT irq output on every clock + checks $isunknown(irq) (Item 13).
// - Tracks IRQ_ENABLE mask and IRQ_STATUS W1C writes.
// - Verifies IRQ never asserts while IRQ_ENABLE == 0 (masked-IRQ invariant).
// - Automatically synchronizes reg_model.reset() on hardware aresetn assertion.
`uvm_analysis_imp_decl(_irqsb_axil)

class ai_irq_monitor_scoreboard extends uvm_component;
    `uvm_component_utils(ai_irq_monitor_scoreboard)

    uvm_analysis_imp_irqsb_axil #(ai_axil_item, ai_irq_monitor_scoreboard) axil_imp;
    virtual ai_sys_ctrl_if sys_vif;
    ai_accel_reg_block     reg_model;

    bit          irq_enable_shadow;
    bit          irq_prev;
    bit          reset_prev;
    int unsigned irq_assertions;
    int unsigned irq_deassertions;
    int unsigned irq_w1c_clears;
    int unsigned ral_auto_resets;
    int unsigned irq_xz_checks;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        axil_imp = new("axil_imp", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        void'(uvm_config_db#(virtual ai_sys_ctrl_if)::get(this, "", "sys_vif", sys_vif));
    endfunction

    function void write_irqsb_axil(ai_axil_item tr);
        if (tr == null || !tr.is_write || tr.resp != 2'b00) return;
        if (tr.addr == CIMFORGE_REG_IRQ_ENABLE) begin
            irq_enable_shadow = tr.data[0];
        end else if (tr.addr == CIMFORGE_REG_IRQ_STATUS && tr.data[0]) begin
            irq_w1c_clears++;
        end
    endfunction

    task run_phase(uvm_phase phase);
        if (sys_vif == null) return;
        forever begin
            @(posedge sys_vif.aclk);
            if (sys_vif.aresetn !== 1'b1) begin
                if (!reset_prev) begin
                    irq_enable_shadow = 1'b0;
                    irq_prev          = 1'b0;
                    if (reg_model != null) begin
                        reg_model.reset();
                        ral_auto_resets++;
                    end
                end
                reset_prev = 1'b1;
            end else begin
                reset_prev = 1'b0;
                irq_xz_checks++;
                if ($isunknown(sys_vif.irq)) begin
                    `uvm_error("IRQ_XZ_CHECK", "X/Z detected on DUT irq output after reset release")
                end else begin
                    if (sys_vif.irq && !irq_prev) begin
                        irq_assertions++;
                        if (!irq_enable_shadow) begin
                            `uvm_error("IRQ_ASSERT_WHILE_MASKED",
                                "DUT asserted irq while shadowed IRQ_ENABLE == 0")
                        end
                    end else if (!sys_vif.irq && irq_prev) begin
                        irq_deassertions++;
                    end
                    irq_prev = sys_vif.irq;
                end
            end
        end
    endtask

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("IRQ_MONITOR_SUMMARY", $sformatf(
            "irq_assertions=%0d irq_deassertions=%0d w1c_clears=%0d ral_auto_resets=%0d xz_checks=%0d",
            irq_assertions, irq_deassertions, irq_w1c_clears, ral_auto_resets, irq_xz_checks), UVM_LOW)
    endfunction
endclass
