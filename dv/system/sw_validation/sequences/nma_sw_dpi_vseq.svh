class nma_sw_dpi_vseq extends uvm_sequence;
    `uvm_object_utils(nma_sw_dpi_vseq)
    `uvm_declare_p_sequencer(ai_accel_virtual_sequencer)

    string       test_name = "smoke";
    int unsigned seed      = 20261218;
    int unsigned case_id   = 0;

    function new(string name = "nma_sw_dpi_vseq");
        super.new(name);
    endfunction

    task body();
        int rc;
        nma_sw_dpi_pkg::g_vsqr = p_sequencer;

        void'($value$plusargs("SW_TEST=%s", test_name));
        void'($value$plusargs("SW_SEED=%d", seed));
        void'($value$plusargs("SW_CASE=%d", case_id));

        p_sequencer.sys_vif.wait_cycles(12);
        `uvm_info("SW_DPI_VSEQ",
            $sformatf("Starting C test_name=%s seed=%0d case_id=%0d",
                      test_name, seed, case_id),
            UVM_LOW)

        nma_sw_dpi_pkg::run_c_test(test_name, seed, case_id, rc);
        p_sequencer.sys_vif.wait_cycles(8);

        if (rc != 0) begin
            `uvm_error("SW_DPI_FAIL",
                $sformatf("C test %s (case=%0d seed=%0d) failed with rc=%0d",
                          test_name, case_id, seed, rc))
        end else begin
            `uvm_info("SW_DPI_PASS",
                $sformatf("[SW_VAL_PASS] test=%s case=%0d seed=%0d",
                          test_name, case_id, seed),
                UVM_LOW)
        end
    endtask
endclass
