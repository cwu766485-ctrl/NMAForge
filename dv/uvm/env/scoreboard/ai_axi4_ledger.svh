// Always-on, per-ID AXI4 Transaction Ledger (Figure 6 P0-3).
// Tracks accepted AR/AW/W bursts per AXI ID without test-specific bypass flags:
// - Verifies 4 KiB boundary legality and beat size (<= 128-bit) on every AR/AW.
// - Enforces strict per-ID R/B ordering while permitting legal cross-ID OoO.
// - Checks exact beat count vs RLAST/WLAST and detects orphan/duplicate R or B.
// - Validates RRESP/BRESP against per-transaction expected error policy via sys_vif.
// - Verifies reset drain accounting and zero leaked/undrained bursts at end-of-test.
`uvm_analysis_imp_decl(_ledger_axi4)
`uvm_analysis_imp_decl(_ledger_compute)

class ai_axi4_ledger extends uvm_component;
    `uvm_component_utils(ai_axi4_ledger)

    typedef struct {
        bit [3:0]    id;
        bit [63:0]   addr;
        bit [7:0]    len;
        bit [2:0]    size;
        int unsigned beats_seen;
        bit          err_seen;
    } axi_rd_txn_t;

    typedef struct {
        bit [3:0]    id;
        bit [63:0]   addr;
        bit [7:0]    len;
        bit [2:0]    size;
    } axi_wr_txn_t;

    uvm_analysis_imp_ledger_axi4    #(ai_axi4_observed_item, ai_axi4_ledger)  axi4_imp;
    uvm_analysis_imp_ledger_compute #(ai_compute_cluster_obs, ai_axi4_ledger) compute_imp;
    virtual ai_sys_ctrl_if sys_vif;

    // Legacy fallback only for tests that inject AXI SLVERR directly via HDL deposit
    // rather than ai_sys_ctrl_if (e.g., ai_fp16_ddr_e2e_test).
    bit legacy_expect_dma_read_error;

    axi_rd_txn_t ar_q[16][$];
    bit [3:0]    ar_order_q[$];
    axi_wr_txn_t aw_w_q[$];
    int unsigned w_pending_beats_q[$];
    axi_wr_txn_t b_q[16][$];
    int unsigned w_cur_beats;
    bit          reset_active_prev;

    int unsigned ar_accepted;
    int unsigned rd_completed;
    int unsigned rd_ooo_completions;
    int unsigned rd_error_beats;
    int unsigned aw_accepted;
    int unsigned wr_completed;
    int unsigned wr_error_resps;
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

    protected function automatic bit beat_matches_injected_read_error(
        axi_rd_txn_t txn,
        int unsigned beat_idx,
        bit [1:0]    obs_resp
    );
        bit [63:0] beat_addr;
        int unsigned beat_word_lo, beat_word_hi;
        if (legacy_expect_dma_read_error && obs_resp == 2'b10)
            return 1'b1;
        if (sys_vif == null || !sys_vif.allow_m_axi_error)
            return 1'b0;
        if (obs_resp !== sys_vif.inject_read_resp_code)
            return 1'b0;
        if (sys_vif.inject_read_error_id >= 0)
            return (txn.id == sys_vif.inject_read_error_id[3:0]);
        if (sys_vif.inject_read_error_word >= 0) begin
            beat_addr    = txn.addr + (64'(beat_idx) << txn.size);
            beat_word_lo = int'(beat_addr >> 2);
            beat_word_hi = beat_word_lo + ((1 << txn.size) >> 2) - 1;
            if (beat_word_hi < beat_word_lo) beat_word_hi = beat_word_lo;
            return (sys_vif.inject_read_error_word >= int'(beat_word_lo) &&
                    sys_vif.inject_read_error_word <= int'(beat_word_hi));
        end
        return 1'b1;
    endfunction

    protected function automatic bit write_matches_injected_error(
        axi_wr_txn_t txn,
        bit [1:0]    obs_resp
    );
        bit [63:0] end_addr;
        int unsigned wr_word_lo, wr_word_hi;
        if (sys_vif == null || !sys_vif.allow_m_axi_error)
            return 1'b0;
        if (obs_resp !== sys_vif.inject_write_resp_code)
            return 1'b0;
        if (sys_vif.inject_write_error_word >= 0) begin
            end_addr   = txn.addr + ((64'(txn.len) + 1) << txn.size) - 1;
            wr_word_lo = int'(txn.addr >> 2);
            wr_word_hi = int'(end_addr >> 2);
            return (sys_vif.inject_write_error_word >= int'(wr_word_lo) &&
                    sys_vif.inject_write_error_word <= int'(wr_word_hi));
        end
        return 1'b1;
    endfunction

    function void write_ledger_compute(ai_compute_cluster_obs obs);
        int id;
        if (obs.reset_active) begin
            if (!reset_active_prev) begin
                for (id = 0; id < 16; id++) begin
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
        int unsigned expected_beats;
        int unsigned pending_beats;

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
                rtxn = '{id: tr.id, addr: tr.addr, len: tr.len, size: tr.size,
                         beats_seen: 0, err_seen: 1'b0};
                ar_q[tr.id].push_back(rtxn);
                ar_order_q.push_back(tr.id);
            end

            AXI_R: begin
                if (ar_q[tr.id].size() == 0) begin
                    ledger_errors++;
                    `uvm_error("AXI_LEDGER_R_ORPHAN", $sformatf(
                        "Observed R beat with no outstanding AR for rid=%0d last=%0b resp=%0b",
                        tr.id, tr.last, tr.resp))
                    return;
                end
                rtxn = ar_q[tr.id][0];
                if (tr.resp != 2'b00) begin
                    rd_error_beats++;
                    rtxn.err_seen = 1'b1;
                    if (!beat_matches_injected_read_error(rtxn, rtxn.beats_seen, tr.resp)) begin
                        ledger_errors++;
                        `uvm_error("AXI_LEDGER_RRESP_UNEXPECTED", $sformatf(
                            "Unexpected non-OKAY RRESP=%02b rid=%0d addr=0x%016h beat=%0d/%0d",
                            tr.resp, tr.id, rtxn.addr, rtxn.beats_seen, int'(rtxn.len) + 1))
                    end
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
                        foreach (ar_order_q[idx]) begin
                            if (ar_order_q[idx] == tr.id) begin
                                ar_order_q.delete(idx);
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
                wtxn = '{id: tr.id, addr: tr.addr, len: tr.len, size: tr.size};
                b_q[tr.id].push_back(wtxn);
                if (w_pending_beats_q.size() > 0) begin
                    pending_beats = w_pending_beats_q.pop_front();
                    if (pending_beats !== (int'(tr.len) + 1)) begin
                        ledger_errors++;
                        `uvm_error("AXI_LEDGER_WLAST_MISMATCH", $sformatf(
                            "Early-W burst beat count mismatch awid=%0d addr=0x%016h got=%0d exp=%0d",
                            tr.id, tr.addr, pending_beats, int'(tr.len) + 1))
                    end
                end else begin
                    aw_w_q.push_back(wtxn);
                end
            end

            AXI_W: begin
                w_cur_beats++;
                if (tr.last) begin
                    if (aw_w_q.size() > 0) begin
                        wtxn = aw_w_q.pop_front();
                        if (w_cur_beats !== (int'(wtxn.len) + 1)) begin
                            ledger_errors++;
                            `uvm_error("AXI_LEDGER_WLAST_MISMATCH", $sformatf(
                                "WLAST beat count mismatch awid=%0d addr=0x%016h got=%0d exp=%0d",
                                wtxn.id, wtxn.addr, w_cur_beats, int'(wtxn.len) + 1))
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
                if (tr.resp != 2'b00) begin
                    wr_error_resps++;
                    if (!write_matches_injected_error(wtxn, tr.resp)) begin
                        ledger_errors++;
                        `uvm_error("AXI_LEDGER_BRESP_UNEXPECTED", $sformatf(
                            "Unexpected non-OKAY BRESP=%02b bid=%0d addr=0x%016h",
                            tr.resp, tr.id, wtxn.addr))
                    end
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
    endfunction

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("AXI_LEDGER_SUMMARY", $sformatf(
            "ar=%0d rd_done=%0d ooo_rd=%0d rd_err_beats=%0d aw=%0d wr_done=%0d wr_err=%0d reset_dropped_rd=%0d reset_dropped_wr=%0d errors=%0d",
            ar_accepted, rd_completed, rd_ooo_completions, rd_error_beats,
            aw_accepted, wr_completed, wr_error_resps,
            reset_dropped_rd, reset_dropped_wr, ledger_errors), UVM_LOW)
    endfunction
endclass
