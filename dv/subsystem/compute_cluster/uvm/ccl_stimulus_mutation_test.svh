// Phase 4 Stimulus Integrity Mutation Qualification Test (M01-M12)
// for NMAForge CCL UVM v1.8.1.
// Run with: +UVM_TESTNAME=ccl_stimulus_mutation_test +CCL_STIM_MUT=M01..M12
class ccl_stimulus_mutation_test extends ccl_base_test;
    `uvm_component_utils(ccl_stimulus_mutation_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        stim_mut_id = "";
        void'($value$plusargs("CCL_STIM_MUT=%s", stim_mut_id));
        if (stim_mut_id == "M07") ccl_mem_pkg::mut_preload_corrupt = 1'b1;
        if (stim_mut_id == "M08") ccl_mem_pkg::mut_preload_drop_byte = 1'b1;
        if (stim_mut_id == "M09") ccl_mem_pkg::mut_cnm_lane_swap = 1'b1;
        if (stim_mut_id == "M10") ccl_mem_pkg::mut_rsp_corrupt = 1'b1;
        if (stim_mut_id == "M11") ccl_mem_pkg::mut_wr_addr_off = 1'b1;
        if (stim_mut_id == "M12") ccl_mem_pkg::mut_wr_data_corrupt = 1'b1;
    endfunction

    task run_seq();
        ccl_smoke_seq s = ccl_smoke_seq::type_id::create("stim_mut_smoke");
        s.start(env.agent.sqr);
    endtask

    function void report_phase(uvm_phase phase);
        bit killed = 1'b0;
        string chk_name = "NONE";
        case (stim_mut_id)
            "M01", "M02", "M03", "M04", "M05", "M06": begin
                chk_name = "CommandChecker";
                killed = (env.stim_chk.errors() > 0);
            end
            "M07", "M08": begin
                chk_name = "MemoryChecker";
                killed = (env.mem_chk.preload_errors > 0);
            end
            "M09", "M10": begin
                chk_name = "ResponseChecker";
                killed = (ccl_mem_pkg::rd_rsp_data_errors > 0);
            end
            "M11", "M12": begin
                chk_name = "TransactionChecker";
                killed = (ccl_mem_pkg::txn_integrity_errors > 0) ||
                         (env.sb.ledger_errors > 0) ||
                         (env.sb.mismatches > 0);
            end
            default: begin
                `uvm_error("CCL_STIM_MUT", $sformatf("unknown +CCL_STIM_MUT=%s", stim_mut_id))
            end
        endcase
        if (killed)
            `uvm_info("CCL_STIM_MUT_KILLED", $sformatf("id=%s checker=%s", stim_mut_id, chk_name), UVM_NONE)
        else
            `uvm_error("CCL_STIM_MUT_SURVIVED", $sformatf("id=%s checker=%s did not catch fault", stim_mut_id, chk_name))
    endfunction
endclass
