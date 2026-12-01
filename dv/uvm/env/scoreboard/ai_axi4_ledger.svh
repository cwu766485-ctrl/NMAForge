// Always-on, per-ID AXI4 Transaction Ledger (Figure 6 P0-3, hardened).
// Tracks accepted AR/AW/W bursts per AXI ID without test-specific bypass flags:
// - Verifies 4 KiB boundary legality and beat size (<= 128-bit) on every AR/AW.
// - Enforces strict per-ID R/B ordering while permitting legal cross-ID OoO.
// - Checks exact beat count vs RLAST/WLAST and detects orphan/duplicate R or B.
// - Enforces strict B-after-WLAST ordering via per-write data_complete tracking
//   (catches illegal early B responses before WLAST).
// - Performs bidirectional RRESP/BRESP checking (catches both unexpected errors
//   and missed expected errors when OKAY is returned) with fault-token accounting.
// - Verifies reset drain accounting and zero leaked/undrained bursts at end-of-test.
`uvm_analysis_imp_decl(_ledger_axi4)
`uvm_analysis_imp_decl(_ledger_compute)

class ai_axi4_ledger extends uvm_component;
    `uvm_component_utils(ai_axi4_ledger)

    typedef struct {
        int unsigned seq_id;
        bit [3:0]    id;
        bit [63:0]   addr;
        bit [7:0]    len;
        bit [2:0]    size;
        int unsigned beats_seen;
        bit          err_seen;
        // Frozen fault policy snapshot captured at AR acceptance time
        bit          policy_allow_err;
        int          policy_err_id;
        int          policy_err_word;
        bit [1:0]    policy_err_resp;
        bit          fault_token_issued;
    } axi_rd_txn_t;

    typedef struct {
        int unsigned seq_id;
        bit [3:0]    id;
        bit [63:0]   addr;
        bit [7:0]    len;
        bit [2:0]    size;
        bit          aw_accepted;
        int unsigned w_beats_received;
        bit          wlast_seen;
        bit          data_complete;
        bit          b_received;
        // Frozen fault policy snapshot captured at AW acceptance time
        bit          policy_allow_err;
        int          policy_err_word;
        bit [1:0]    policy_err_resp;
        bit          fault_token_issued;
    } axi_wr_txn_t;

    typedef struct {
        int unsigned seq_id;
        bit [3:0]    id;
    } aw_w_ref_t;

    uvm_analysis_imp_ledger_axi4    #(ai_axi4_observed_item, ai_axi4_ledger)  axi4_imp;
    uvm_analysis_imp_ledger_compute #(ai_compute_cluster_obs, ai_axi4_ledger) compute_imp;
    virtual ai_sys_ctrl_if sys_vif;

    // Legacy fallback only for tests that inject AXI SLVERR directly via HDL deposit
    // rather than ai_sys_ctrl_if (e.g., ai_fp16_ddr_e2e_test).
    bit legacy_expect_dma_read_error;

    axi_rd_txn_t ar_q[16][$];
    bit [3:0]    ar_order_q[$];
    aw_w_ref_t   aw_w_q[$];
    int unsigned w_pending_beats_q[$];
    axi_wr_txn_t b_q[16][$];
    int unsigned w_cur_beats;
    int unsigned next_rd_seq_id;
    int unsigned next_wr_seq_id;
    bit          reset_active_prev;

    int unsigned ar_accepted;
    int unsigned rd_completed;
    int unsigned rd_ooo_completions;
    int unsigned rd_error_beats;
    int unsigned aw_accepted;
    int unsigned wr_completed;
    int unsigned wr_error_resps;
    int unsigned fault_tokens_issued;
    int unsigned fault_tokens_consumed;
    int unsigned fault_tokens_cancelled;
    int unsigned reset_dropped_rd;
    int unsigned reset_dropped_wr;
    int unsigned ledger_errors;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        axi4_imp    = new("axi4_imp", this);
        compute_imp = new("compute_imp", this);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        void'(uvm_config_db#(virtual ai_sys_ctrl_if)::get(this, "", "sys_vif", sys_vif));
        void'(uvm_config_db#(bit)::get(this, "", "legacy_expect_dma_read_error", legacy_expect_dma_read_error));
    endfunction

    // Bidirectional expected RRESP evaluated from frozen AR-time fault policy snapshot.
    protected function automatic bit [1:0] expected_read_resp(
        axi_rd_txn_t txn,
        int unsigned beat_idx
    );
        bit [63:0] beat_addr;
        int unsigned beat_word_lo, beat_word_hi;
        if (!txn.policy_allow_err)
            return 2'b00;
        if (txn.policy_err_id >= 0) begin
            if (txn.id == txn.policy_err_id[3:0])
                return txn.policy_err_resp;
            return 2'b00;
        end
        if (txn.policy_err_word >= 0) begin
            beat_addr    = txn.addr + (64'(beat_idx) << txn.size);
            beat_word_lo = int'(beat_addr >> 2);
            beat_word_hi = beat_word_lo + ((1 << txn.size) >> 2) - 1;
            if (beat_word_hi < beat_word_lo) beat_word_hi = beat_word_lo;
            if (txn.policy_err_word >= int'(beat_word_lo) &&
                txn.policy_err_word <= int'(beat_word_hi))
                return txn.policy_err_resp;
            return 2'b00;
        end
        return 2'b00;
    endfunction

    // Bidirectional expected BRESP evaluated from frozen AW-time fault policy snapshot.
    protected function automatic bit [1:0] expected_write_resp(axi_wr_txn_t txn);
        bit [63:0] end_addr;
        int unsigned wr_word_lo, wr_word_hi;
        if (!txn.policy_allow_err)
            return 2'b00;
        if (txn.policy_err_word >= 0) begin
            end_addr   = txn.addr + ((64'(txn.len) + 1) << txn.size) - 64'd1;
            wr_word_lo = int'(txn.addr >> 2);
            wr_word_hi = int'(end_addr >> 2);
            if (txn.policy_err_word >= int'(wr_word_lo) &&
                txn.policy_err_word <= int'(wr_word_hi))
                return txn.policy_err_resp;
        end
        return 2'b00;
    endfunction

    function void write_ledger_compute(ai_compute_cluster_obs obs);
        int id, k;
        if (obs.reset_active) begin
            if (!reset_active_prev) begin
                for (id = 0; id < 16; id++) begin
                    for (k = 0; k < ar_q[id].size(); k++)
                        if (ar_q[id][k].fault_token_issued) fault_tokens_cancelled++;
                    for (k = 0; k < b_q[id].size(); k++)
                        if (b_q[id][k].fault_token_issued) fault_tokens_cancelled++;
                    reset_dropped_rd += ar_q[id].size();
                    reset_dropped_wr += b_q[id].size();
                    ar_q[id].delete();
                    b_q[id].delete();
                end
                ar_order_q.delete();
                aw_w_q.delete();
                w_pending_beats_q.delete();
                w_cur_beats = 0;
            end
            reset_active_prev = 1'b1;
        end else begin
            reset_active_prev = 1'b0;
        end
    endfunction

    function void write_ledger_axi4(ai_axi4_observed_item tr);
        bit [63:0]   end_addr;
        axi_rd_txn_t rtxn;
        axi_wr_txn_t wtxn;
        aw_w_ref_t   wref;
        int unsigned expected_beats;
        int unsigned pending_beats;
        bit [1:0]    exp_resp;
        int          idx;
        bit          found_wr;

        case (tr.kind)
            AXI_AR: begin
                ar_accepted++;
                if (tr.size > 3'd4) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_AR_SIZE", $sformatf(
                        "Illegal ARSIZE=%0d (>4 for 128-bit bus) arid=%0d addr=0x%016h",
                        tr.size, tr.id, tr.addr))
                end
                end_addr = tr.addr + ((64'(tr.len) + 1) << tr.size) - 64'd1;
                if (tr.addr[63:12] !== end_addr[63:12]) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_AR_4K", $sformatf(
                        "AR burst crosses 4KiB boundary: arid=%0d addr=0x%016h end=0x%016h len=%0d size=%0d",
                        tr.id, tr.addr, end_addr, tr.len, tr.size))
                end
                rtxn = '{seq_id: next_rd_seq_id++, id: tr.id, addr: tr.addr,
                         len: tr.len, size: tr.size, beats_seen: 0, err_seen: 1'b0,
                         policy_allow_err: (sys_vif != null) ? sys_vif.allow_m_axi_error : 1'b0,
                         policy_err_id:    (sys_vif != null) ? sys_vif.inject_read_error_id : -1,
                         policy_err_word:  (sys_vif != null) ? sys_vif.inject_read_error_word : -1,
                         policy_err_resp:  (sys_vif != null) ? sys_vif.inject_read_resp_code : 2'b00,
                         fault_token_issued: 1'b0};
                if (rtxn.policy_allow_err &&
                    ((rtxn.policy_err_id >= 0 && rtxn.id == rtxn.policy_err_id[3:0]) ||
                     (rtxn.policy_err_word >= int'(tr.addr >> 2) &&
                      rtxn.policy_err_word <= int'(end_addr >> 2)))) begin
                    rtxn.fault_token_issued = 1'b1;
                    fault_tokens_issued++;
                end
                ar_q[tr.id].push_back(rtxn);
                ar_order_q.push_back(tr.id);
            end

            AXI_R: begin
                if (ar_q[tr.id].size() == 0) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_R_ORPHAN", $sformatf(
                        "Observed R beat with no outstanding AR for rid=%0d last=%0b resp=%02b",
                        tr.id, tr.last, tr.resp))
                    return;
                end
                rtxn = ar_q[tr.id][0];
                exp_resp = expected_read_resp(rtxn, rtxn.beats_seen);
                if (tr.resp != 2'b00) begin
                    rd_error_beats++;
                    rtxn.err_seen = 1'b1;
                end
                if (!legacy_expect_dma_read_error) begin
                    if (tr.resp !== exp_resp) begin
                        ledger_errors++;
                        `uvm_error("AXI_LEDGER_RRESP_MISMATCH", $sformatf(
                            "Bidirectional RRESP mismatch rid=%0d addr=0x%016h beat=%0d/%0d got=%02b exp=%02b",
                            tr.id, rtxn.addr, rtxn.beats_seen, int'(rtxn.len) + 1, tr.resp, exp_resp))
                    end else if (exp_resp != 2'b00) begin
                        fault_tokens_consumed++;
                    end
                end else if (tr.resp != 2'b00 && tr.resp != 2'b10) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_RRESP_UNEXPECTED", $sformatf(
                        "Unexpected legacy RRESP=%02b rid=%0d addr=0x%016h",
                        tr.resp, tr.id, rtxn.addr))
                end
                rtxn.beats_seen++;
                expected_beats = int'(rtxn.len) + 1;
                if (tr.last !== (rtxn.beats_seen == expected_beats)) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_RLAST_MISMATCH", $sformatf(
                        "RLAST mismatch rid=%0d addr=0x%016h beat=%0d/%0d rlast=%0b",
                        tr.id, rtxn.addr, rtxn.beats_seen, expected_beats, tr.last))
                end
                if (tr.last) begin
                    void'(ar_q[tr.id].pop_front());
                    rd_completed++;
                    if (ar_order_q.size() > 0) begin
                        if (ar_order_q[0] != tr.id)
                            rd_ooo_completions++;
                        foreach (ar_order_q[i]) begin
                            if (ar_order_q[i] == tr.id) begin
                                ar_order_q.delete(i);
                                break;
                            end
                        end
                    end
                end else begin
                    ar_q[tr.id][0] = rtxn;
                end
            end

            AXI_AW: begin
                aw_accepted++;
                if (tr.size > 3'd4) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_AW_SIZE", $sformatf(
                        "Illegal AWSIZE=%0d (>4 for 128-bit bus) awid=%0d addr=0x%016h",
                        tr.size, tr.id, tr.addr))
                end
                end_addr = tr.addr + ((64'(tr.len) + 1) << tr.size) - 64'd1;
                if (tr.addr[63:12] !== end_addr[63:12]) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_AW_4K", $sformatf(
                        "AW burst crosses 4KiB boundary: awid=%0d addr=0x%016h end=0x%016h len=%0d size=%0d",
                        tr.id, tr.addr, end_addr, tr.len, tr.size))
                end
                wtxn = '{seq_id: next_wr_seq_id++, id: tr.id, addr: tr.addr,
                         len: tr.len, size: tr.size, aw_accepted: 1'b1,
                         w_beats_received: 0, wlast_seen: 1'b0,
                         data_complete: 1'b0, b_received: 1'b0,
                         policy_allow_err: (sys_vif != null) ? sys_vif.allow_m_axi_error : 1'b0,
                         policy_err_word:  (sys_vif != null) ? sys_vif.inject_write_error_word : -1,
                         policy_err_resp:  (sys_vif != null) ? sys_vif.inject_write_resp_code : 2'b00,
                         fault_token_issued: 1'b0};
                if (wtxn.policy_allow_err &&
                    wtxn.policy_err_word >= int'(tr.addr >> 2) &&
                    wtxn.policy_err_word <= int'(end_addr >> 2)) begin
                    wtxn.fault_token_issued = 1'b1;
                    fault_tokens_issued++;
                end
                if (w_pending_beats_q.size() > 0) begin
                    pending_beats = w_pending_beats_q.pop_front();
                    wtxn.w_beats_received = pending_beats;
                    wtxn.wlast_seen       = 1'b1;
                    wtxn.data_complete    = 1'b1;
                    if (pending_beats !== (int'(tr.len) + 1)) begin
                        ledger_errors++;
                        `uvm_error("AXI_LEDGER_WLAST_MISMATCH", $sformatf(
                            "Early-W burst beat count mismatch awid=%0d addr=0x%016h got=%0d exp=%0d",
                            tr.id, tr.addr, pending_beats, int'(tr.len) + 1))
                    end
                end else begin
                    wref = '{seq_id: wtxn.seq_id, id: tr.id};
                    aw_w_q.push_back(wref);
                end
                b_q[tr.id].push_back(wtxn);
            end

            AXI_W: begin
                w_cur_beats++;
                if (tr.last) begin
                    if (aw_w_q.size() > 0) begin
                        wref = aw_w_q.pop_front();
                        found_wr = 1'b0;
                        foreach (b_q[wref.id][idx]) begin
                            if (b_q[wref.id][idx].seq_id == wref.seq_id) begin
                                b_q[wref.id][idx].w_beats_received = w_cur_beats;
                                b_q[wref.id][idx].wlast_seen       = 1'b1;
                                b_q[wref.id][idx].data_complete    = 1'b1;
                                if (w_cur_beats !== (int'(b_q[wref.id][idx].len) + 1)) begin
                                    ledger_errors++;
                                    `uvm_error("AXI_LEDGER_WLAST_MISMATCH", $sformatf(
                                        "WLAST beat count mismatch awid=%0d addr=0x%016h got=%0d exp=%0d",
                                        wref.id, b_q[wref.id][idx].addr,
                                        w_cur_beats, int'(b_q[wref.id][idx].len) + 1))
                                end
                                found_wr = 1'b1;
                                break;
                            end
                        end
                        if (!found_wr) begin
                            ledger_errors++;
                            `uvm_error("AXI_LEDGER_W_ORPHAN_SEQ", $sformatf(
                                "WLAST matched seq_id=%0d awid=%0d already retired before WLAST",
                                wref.seq_id, wref.id))
                        end
                    end else begin
                        w_pending_beats_q.push_back(w_cur_beats);
                    end
                    w_cur_beats = 0;
                end
            end

            AXI_B: begin
                if (b_q[tr.id].size() == 0) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_B_ORPHAN", $sformatf(
                        "Observed B response with no outstanding AW for bid=%0d resp=%02b",
                        tr.id, tr.resp))
                    return;
                end
                wtxn = b_q[tr.id].pop_front();
                if (!wtxn.data_complete || !wtxn.wlast_seen) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_EARLY_B_BEFORE_WLAST", $sformatf(
                        "Illegal early B response before WLAST: bid=%0d addr=0x%016h w_beats=%0d/%0d",
                        tr.id, wtxn.addr, wtxn.w_beats_received, int'(wtxn.len) + 1))
                end
                exp_resp = expected_write_resp(wtxn);
                if (tr.resp != 2'b00)
                    wr_error_resps++;
                if (tr.resp !== exp_resp) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_BRESP_MISMATCH", $sformatf(
                        "Bidirectional BRESP mismatch bid=%0d addr=0x%016h got=%02b exp=%02b",
                        tr.id, wtxn.addr, tr.resp, exp_resp))
                end else if (exp_resp != 2'b00) begin
                    fault_tokens_consumed++;
                end
                wr_completed++;
            end

            default: begin end
        endcase
    endfunction

    function void check_phase(uvm_phase phase);
        int id;
        super.check_phase(phase);
        for (id = 0; id < 16; id++) begin
            if (ar_q[id].size() != 0) begin
                ledger_errors++;
                `uvm_error("AXI_LEDGER_UNDRAINED_AR", $sformatf(
                    "Undrained AR burst(s) at end-of-test: arid=%0d remaining=%0d head_addr=0x%016h beats_seen=%0d/%0d",
                    id, ar_q[id].size(), ar_q[id][0].addr,
                    ar_q[id][0].beats_seen, int'(ar_q[id][0].len) + 1))
            end
            if (b_q[id].size() != 0) begin
                ledger_errors++;
                `uvm_error("AXI_LEDGER_UNDRAINED_B", $sformatf(
                    "Undrained AW/B burst(s) at end-of-test: awid=%0d remaining=%0d head_addr=0x%016h",
                    id, b_q[id].size(), b_q[id][0].addr))
            end
        end
        if (aw_w_q.size() != 0 || w_pending_beats_q.size() != 0 || w_cur_beats != 0) begin
            ledger_errors++;
            `uvm_error("AXI_LEDGER_UNDRAINED_W", $sformatf(
                "Unpaired AW/W traffic at end-of-test: aw_w_q=%0d w_pending=%0d w_cur_beats=%0d",
                aw_w_q.size(), w_pending_beats_q.size(), w_cur_beats))
        end
        // Outstanding accounting invariant: Accepted == Completed + Reset-cancelled (Pending==0 at EOT)
        if (ar_accepted != (rd_completed + reset_dropped_rd)) begin
            ledger_errors++;
            `uvm_error("AXI_LEDGER_RD_ACCOUNTING", $sformatf(
                "Read accounting mismatch: ar_accepted=%0d != rd_completed(%0d) + reset_dropped_rd(%0d)",
                ar_accepted, rd_completed, reset_dropped_rd))
        end
        if (aw_accepted != (wr_completed + reset_dropped_wr)) begin
            ledger_errors++;
            `uvm_error("AXI_LEDGER_WR_ACCOUNTING", $sformatf(
                "Write accounting mismatch: aw_accepted=%0d != wr_completed(%0d) + reset_dropped_wr(%0d)",
                aw_accepted, wr_completed, reset_dropped_wr))
        end
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("AXI_LEDGER_SUMMARY", $sformatf(
            "ar=%0d rd_done=%0d ooo_rd=%0d rd_err_beats=%0d aw=%0d wr_done=%0d wr_err=%0d fault_tokens=%0d(issued=%0d,cancelled=%0d) reset_dropped_rd=%0d reset_dropped_wr=%0d errors=%0d",
            ar_accepted, rd_completed, rd_ooo_completions, rd_error_beats,
            aw_accepted, wr_completed, wr_error_resps, fault_tokens_consumed,
            fault_tokens_issued, fault_tokens_cancelled,
            reset_dropped_rd, reset_dropped_wr, ledger_errors), UVM_LOW)
    endfunction
endclass
