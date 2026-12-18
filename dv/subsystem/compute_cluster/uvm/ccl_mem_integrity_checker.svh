`uvm_analysis_imp_decl(_mem_launch)
`uvm_analysis_imp_decl(_mem_done)
`uvm_analysis_imp_decl(_mem_reset)

// Level 2 (Memory Preload Integrity) + Level 3 (Read Response Integrity)
// Checker for NMAForge CCL UVM v1.8.1.
class ccl_mem_integrity_checker extends uvm_component;
    `uvm_component_utils(ccl_mem_integrity_checker)
    uvm_analysis_imp_mem_launch #(ccl_launch_item, ccl_mem_integrity_checker) launch_imp;
    uvm_analysis_imp_mem_done   #(ccl_done_item, ccl_mem_integrity_checker)   done_imp;
    uvm_analysis_imp_mem_reset  #(ccl_done_item, ccl_mem_integrity_checker)   reset_imp;

    int unsigned regions_checked = 0;
    int unsigned bytes_checked = 0;
    int unsigned preload_errors = 0;
    int unsigned rsp_errors = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        launch_imp = new("launch_imp", this);
        done_imp   = new("done_imp", this);
        reset_imp  = new("reset_imp", this);
    endfunction

    // Level 2: Verify intended_mem == actual mem for all newly preloaded regions
    function void write_mem_launch(ccl_launch_item it);
        foreach (ccl_mem_pkg::preload_regions[idx]) begin
            if (!ccl_mem_pkg::preload_regions[idx].checked) begin
                longint unsigned base = ccl_mem_pkg::preload_regions[idx].base_addr;
                int unsigned sz = ccl_mem_pkg::preload_regions[idx].region_size;
                bit [31:0] act_crc = 32'hFFFF_FFFF;
                int unsigned bad = 0;
                regions_checked++;
                for (int unsigned i = 0; i < sz; i++) begin
                    longint unsigned a = base + i;
                    bit [7:0] exp_b = ccl_mem_pkg::intended_mem.exists(a) ? ccl_mem_pkg::intended_mem[a] : 8'h00;
                    bit [7:0] act_b = ccl_mem_pkg::mem.exists(a) ? ccl_mem_pkg::mem[a] : 8'h00;
                    act_crc = ccl_mem_pkg::crc32_step(act_crc, act_b);
                    bytes_checked++;
                    if (!ccl_mem_pkg::mem.exists(a) || act_b !== exp_b) begin
                        if (bad < 4)
                            `uvm_error("CCL_MEM_PRELOAD", $sformatf(
                                "preload mismatch @0x%08h: intended=0x%02h actual=0x%02h (exists=%0b)",
                                a, exp_b, act_b, ccl_mem_pkg::mem.exists(a)))
                        bad++;
                    end
                end
                act_crc ^= 32'hFFFF_FFFF;
                if (act_crc !== ccl_mem_pkg::preload_regions[idx].crc32 && bad == 0) begin
                    bad++;
                    `uvm_error("CCL_MEM_PRELOAD", $sformatf(
                        "preload CRC32 mismatch @0x%08h: expected=0x%08h actual=0x%08h",
                        base, ccl_mem_pkg::preload_regions[idx].crc32, act_crc))
                end
                if (bad != 0) preload_errors++;
                ccl_mem_pkg::preload_regions[idx].checked = 1'b1;
            end
        end
    endfunction

    function int unsigned errors();
        return preload_errors + rsp_errors +
               ccl_mem_pkg::rd_rsp_data_errors + ccl_mem_pkg::rd_rsp_orphan_errors +
               ccl_mem_pkg::rd_rsp_order_errors + ccl_mem_pkg::rd_rsp_drop_errors +
               ccl_mem_pkg::txn_integrity_errors;
    endfunction

    function void check_engine_wr_txns(int e);
        bit [31:0] exp_wr[bit [31:0]];
        bit [3:0]  exp_strb[bit [31:0]];
        if (e < 0 || e >= 7 || ccl_mem_pkg::spad_wr_txn[e].size() == 0) return;
        foreach (ccl_mem_pkg::spad_wr_txn[e][i]) begin
            ccl_mem_pkg::ccl_spad_transaction_t wt = ccl_mem_pkg::spad_wr_txn[e][i];
            bit [31:0] prev = exp_wr.exists(wt.addr) ? exp_wr[wt.addr] : 32'd0;
            bit [3:0]  pstrb = exp_strb.exists(wt.addr) ? exp_strb[wt.addr] : 4'd0;
            for (int b = 0; b < 4; b++) if (wt.strb[b]) begin
                prev[b*8 +: 8] = wt.data[b*8 +: 8];
                pstrb[b] = 1'b1;
            end
            exp_wr[wt.addr] = prev;
            exp_strb[wt.addr] = pstrb;
        end
        foreach (exp_wr[a]) begin
            bit [31:0] act = ccl_mem_pkg::read_word(a);
            bit [31:0] mask = '0;
            for (int b = 0; b < 4; b++) mask[b*8 +: 8] = {8{exp_strb[a][b]}};
            if ((act & mask) !== (exp_wr[a] & mask)) begin
                ccl_mem_pkg::txn_integrity_errors++;
                `uvm_error("CCL_TXN_INTEGRITY", $sformatf(
                    "engine %0d wire write @0x%08h=0x%08h (strb %b) != SPAD mem 0x%08h",
                    e, a, exp_wr[a], exp_strb[a], act))
            end
        end
        ccl_mem_pkg::spad_wr_txn[e].delete();
    endfunction

    function void write_mem_done(ccl_done_item d);
        check_engine_wr_txns(d.engine);
    endfunction

    function void write_mem_reset(ccl_done_item d);
        for (int e = 0; e < 7; e++) check_engine_wr_txns(e);
    endfunction

    function void check_phase(uvm_phase phase);
        for (int e = 0; e < 7; e++) begin
            if (ccl_mem_pkg::word_rd_shadow[e].size() != 0) begin
                ccl_mem_pkg::rd_rsp_drop_errors += ccl_mem_pkg::word_rd_shadow[e].size();
                `uvm_error("CCL_MEM_RSP_DROP", $sformatf("engine %0d has %0d unanswered word read requests",
                    e, ccl_mem_pkg::word_rd_shadow[e].size()))
            end
        end
        if (ccl_mem_pkg::banked_rd_shadow.size() != 0) begin
            ccl_mem_pkg::rd_rsp_drop_errors += ccl_mem_pkg::banked_rd_shadow.size();
            `uvm_error("CCL_MEM_RSP_DROP", $sformatf("%0d unanswered banked read requests",
                ccl_mem_pkg::banked_rd_shadow.size()))
        end
        if (ccl_mem_pkg::cnm_rd_shadow.size() != 0) begin
            ccl_mem_pkg::rd_rsp_drop_errors += ccl_mem_pkg::cnm_rd_shadow.size();
            `uvm_error("CCL_MEM_RSP_DROP", $sformatf("%0d unanswered CNM read requests",
                ccl_mem_pkg::cnm_rd_shadow.size()))
        end
        if (ccl_mem_pkg::rd_rsp_data_errors != 0 || ccl_mem_pkg::rd_rsp_orphan_errors != 0 ||
            ccl_mem_pkg::rd_rsp_order_errors != 0) begin
            rsp_errors += ccl_mem_pkg::rd_rsp_data_errors +
                          ccl_mem_pkg::rd_rsp_orphan_errors +
                          ccl_mem_pkg::rd_rsp_order_errors;
            `uvm_error("CCL_MEM_RSP_ERR", $sformatf(
                "read response integrity failed: data=%0d orphan=%0d order=%0d",
                ccl_mem_pkg::rd_rsp_data_errors, ccl_mem_pkg::rd_rsp_orphan_errors,
                ccl_mem_pkg::rd_rsp_order_errors))
        end
        // Phase 3: Cross-check remaining wire-observed write transactions against SPAD image
        for (int e = 0; e < 7; e++) check_engine_wr_txns(e);
        foreach (ccl_mem_pkg::spad_txn_log[i]) begin
            ccl_mem_pkg::ccl_spad_transaction_t t = ccl_mem_pkg::spad_txn_log[i];
            if (t.engine < 0 || t.engine >= 7 || (!t.write && t.response_cycle < t.accept_cycle)) begin
                ccl_mem_pkg::txn_integrity_errors++;
                `uvm_error("CCL_TXN_INTEGRITY", $sformatf("invalid spad_txn_log[%0d] eng=%0d wr=%0b acc=%0d rsp=%0d",
                    i, t.engine, t.write, t.accept_cycle, t.response_cycle))
            end
        end
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("CCL_MEM_INTEGRITY_SUMMARY", $sformatf(
            "preload_txns=%0d regions=%0d bytes=%0d preload_errors=%0d rsp_checked=%0d rsp_data_err=%0d rsp_orphan=%0d rsp_order=%0d rsp_drop=%0d txn_total=%0d txn_errors=%0d",
            ccl_mem_pkg::preload_txn_count, regions_checked, bytes_checked, preload_errors,
            ccl_mem_pkg::rd_rsp_checked, ccl_mem_pkg::rd_rsp_data_errors,
            ccl_mem_pkg::rd_rsp_orphan_errors, ccl_mem_pkg::rd_rsp_order_errors,
            ccl_mem_pkg::rd_rsp_drop_errors, ccl_mem_pkg::spad_txn_log.size(),
            ccl_mem_pkg::txn_integrity_errors), UVM_LOW)
    endfunction
endclass
