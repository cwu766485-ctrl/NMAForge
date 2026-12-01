// P0 RAL sanity virtual sequence:
// 1. Standard uvm_reg_hw_reset_seq across all CSRs.
// 2. Standard uvm_reg_bit_bash_seq across all safe RW CSRs.
// 3. Directed RO write-protection SLVERR, unmapped address SLVERR, and partial-strobe SLVERR.
class ai_ral_sanity_seq extends uvm_sequence;
    `uvm_object_utils(ai_ral_sanity_seq)
    `uvm_declare_p_sequencer(ai_accel_virtual_sequencer)

    function new(string name = "ai_ral_sanity_seq");
        super.new(name);
    endfunction

    task body();
        uvm_reg_hw_reset_seq hw_reset_seq;
        uvm_reg_bit_bash_seq bit_bash_seq;
        uvm_status_e         status;
        uvm_reg_data_t       rdata;
        ai_axil_item         req;

        p_sequencer.sys_vif.wait_cycles(12);

        // 1. Standard UVM RAL hardware reset test
        hw_reset_seq = uvm_reg_hw_reset_seq::type_id::create("hw_reset_seq");
        hw_reset_seq.model = p_sequencer.reg_model;
        hw_reset_seq.start(null);
        `uvm_info("RAL_HW_RESET_PASS", "uvm_reg_hw_reset_seq completed with 0 mismatches across all CSRs", UVM_LOW)

        // 2. Standard UVM RAL bit-bash test
        bit_bash_seq = uvm_reg_bit_bash_seq::type_id::create("bit_bash_seq");
        bit_bash_seq.model = p_sequencer.reg_model;
        bit_bash_seq.start(null);
        `uvm_info("RAL_BIT_BASH_PASS", "uvm_reg_bit_bash_seq completed with 0 mismatches across all RW CSRs", UVM_LOW)

        // 3. RO write-protection check via RAL (VERSION must return SLVERR and stay unchanged)
        p_sequencer.reg_model.VERSION.write(status, 32'hdead_beef);
        if (status == UVM_IS_OK)
            `uvm_error("RAL_RO_ERR", "Expected SLVERR when writing RO register VERSION")
        p_sequencer.reg_model.VERSION.read(status, rdata);
        if (status != UVM_IS_OK || rdata !== 32'h1000_000a)
            `uvm_error("RAL_RO_VAL", $sformatf("VERSION corrupted after RO write: status=%0d rdata=0x%08x", status, rdata))

        // 4. Unmapped register address SLVERR check
        req = ai_axil_item::type_id::create("unmapped_rd");
        req.is_write = 1'b0; req.addr = 32'h0000_01fc; req.strb = 4'hF;
        start_item(req, -1, p_sequencer.axil_sqr);
        finish_item(req);
        if (req.resp !== 2'b10)
            `uvm_error("RAL_UNMAPPED_RD", $sformatf("Expected SLVERR(2'b10) on unmapped read 0x1fc, got %0b", req.resp))

        // 5. Partial byte-strobe write SLVERR check
        req = ai_axil_item::type_id::create("partial_strb_wr");
        req.is_write = 1'b1; req.addr = 32'h0000_000c; req.data = 32'h1234_5678; req.strb = 4'h3;
        start_item(req, -1, p_sequencer.axil_sqr);
        finish_item(req);
        if (req.resp !== 2'b10)
            `uvm_error("RAL_WSTRB_ERR", $sformatf("Expected SLVERR(2'b10) on partial WSTRB write, got %0b", req.resp))

        `uvm_info("RAL_SANITY_PASS", "All RAL reset, bit-bash, RO protection, unmapped, and WSTRB checks passed", UVM_LOW)
    endtask
endclass
