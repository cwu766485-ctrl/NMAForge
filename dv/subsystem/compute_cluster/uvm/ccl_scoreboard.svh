`uvm_analysis_imp_decl(_launch)
`uvm_analysis_imp_decl(_done)
`uvm_analysis_imp_decl(_abort)
`uvm_analysis_imp_decl(_reset)

// Predicts every launch with the shared golden-model registry (the same
// models as the full-chip UVM) on a snapshot of the SPAD image taken at
// launch, then checks the engine's completion and every expected SPAD word.
class ccl_scoreboard extends uvm_component;
    `uvm_component_utils(ccl_scoreboard)
    uvm_analysis_imp_launch #(ccl_launch_item, ccl_scoreboard) launch_imp;
    uvm_analysis_imp_done   #(ccl_done_item,   ccl_scoreboard) done_imp;
    uvm_analysis_imp_abort  #(ccl_done_item,   ccl_scoreboard) abort_imp;
    uvm_analysis_imp_reset  #(ccl_done_item,   ccl_scoreboard) reset_imp;

    ai_golden_model_registry registry;
    typedef struct { ccl_launch_item it; ai_expected_result exp; bit aborted;
                     int forced; int alt; bit abort_busy; longint unsigned abort_edge;
                     longint unsigned launch_edge; } pending_t;
    pending_t pending[7][$];

    typedef struct { string id; int engine; bit [31:0] addr; bit [7:0] op; } mismatch_rec_t;
    mismatch_rec_t mismatch_log[$];
    bit mut_done_fired = 1'b0;

    int unsigned launches, completions, checked, words_checked, skipped, mismatches;
    int unsigned aborted, errors_expected, errors_seen;
    int unsigned inject_checked, abort_checked, abort_raced, late_write_errors;
    int unsigned resets, reset_dropped, ledger_bytes, ledger_errors, early_done, config_checked;
    int unsigned wd_beat_limit, prefix_checked, prefix_errors, alt_checked;
    int unsigned op_checked[bit [7:0]];
    int unsigned skip_reasons[string];

    function new(string name, uvm_component parent);
        super.new(name, parent);
        launch_imp = new("launch_imp", this);
        done_imp = new("done_imp", this);
        abort_imp = new("abort_imp", this);
        reset_imp = new("reset_imp", this);
    endfunction
    function void build_phase(uvm_phase phase);
        registry = ai_golden_model_registry::type_id::create("registry");
    endfunction

    function void record_mismatch(string id, int engine, bit [31:0] addr, bit [7:0] op);
        mismatch_rec_t rec;
        rec.id = id; rec.engine = engine; rec.addr = addr; rec.op = op;
        mismatch_log.push_back(rec);
        mismatches++;
    endfunction

    function void write_launch(ccl_launch_item it);
        pending_t p;
        bit [7:0] snapshot[longint unsigned];
        launches++;
        if (it.engine < 0) begin
            `uvm_error("CCL_SB", $sformatf("launch selects no engine: %s", it.convert2string()))
            return;
        end
        snapshot = ccl_mem_pkg::mem;
        p.it = it; p.aborted = 1'b0; p.abort_busy = 1'b0; p.abort_edge = 0;
        p.launch_edge = ccl_mem_pkg::edge_count;
        p.forced = expect_error[it.engine];
        expect_error[it.engine] = -1;
        p.alt = expect_alt[it.engine];
        expect_alt[it.engine] = -1;
        ccl_mem_pkg::clear_fault(it.engine);
        // the watchdog expires about watchdog cycles after start
        if (p.forced == ERR_WATCHDOG)
            ccl_mem_pkg::mark_fault(it.engine, ccl_mem_pkg::edge_count + it.watchdog + 4);
        p.exp = registry.predict(snapshot, 16'd0, it.op, it.src0, it.src1, it.dst,
            it.length, it.m, it.n, it.k, it.shift, it.activation, it.bias_base,
            it.bias_enable, it.flags, it.aux0, it.src0_stride, it.src1_stride,
            it.dst_stride, it.instance_count);
        pending[it.engine].push_back(p);
        outstanding[it.engine]++;
        `uvm_info("CCL_LAUNCH", it.convert2string(), UVM_MEDIUM)
    endfunction

    // core_abort reaches every engine. Engines busy at the abort must finish
    // with ERR_ABORT (or complete normally within the same couple of cycles)
    // and must not start new result writes afterwards.
    function void write_abort(ccl_done_item a);
        foreach (pending[e]) foreach (pending[e][i]) begin
            pending[e][i].aborted = 1'b1;
            pending[e][i].abort_busy = a.busy[e];
            pending[e][i].abort_edge = a.edge_n;
            ccl_mem_pkg::mark_fault(e, a.edge_n);
        end
    endfunction

    // TP10: reset drops every launch in flight; no completion may follow.
    function void write_reset(ccl_done_item r);
        resets++;
        foreach (pending[e]) begin
            reset_dropped += pending[e].size();
            pending[e].delete();
            outstanding[e] = 0;
            ccl_mem_pkg::clear_fault(e);
            ccl_mem_pkg::disarm(e);
        end
        `uvm_info("CCL_RESET", $sformatf("reset at edge %0d", r.edge_n), UVM_MEDIUM)
    endfunction

    // TP15: every byte the engine wrote must be an expected result byte.
    function void check_write_ledger(pending_t p, int e);
        bit allowed[longint unsigned];
        int unsigned bad = 0;
        foreach (p.exp.expected_writes[i])
            for (int b = 0; b < 4; b++)
                if (p.exp.expected_writes[i].strb[b]) allowed[p.exp.expected_writes[i].addr + b] = 1'b1;
        foreach (ccl_mem_pkg::wr_log[e][i]) begin
            ledger_bytes++;
            if (!allowed.exists(ccl_mem_pkg::wr_log[e][i])) begin
                if (bad < 4)
                    `uvm_error("CCL_LEDGER", $sformatf("%s: unexpected write to SPAD byte 0x%08h",
                        p.it.convert2string(), ccl_mem_pkg::wr_log[e][i]))
                bad++;
            end
        end
        if (bad != 0) ledger_errors++;
    endfunction

    function void check_late_writes(pending_t p, int e);
        if (ccl_mem_pkg::late_writes[e] != 0) begin
            late_write_errors++;
            `uvm_error("CCL_LATE_WRITE", $sformatf("%s: %0d result writes started after the fault (edge %0d)",
                p.it.convert2string(), ccl_mem_pkg::late_writes[e], ccl_mem_pkg::fault_edge[e]))
        end
    endfunction

    // SPEC 4.2.3: the accepted writes of a failed or aborted task must form a
    // contiguous prefix, from logical output 0, of the task's outputs, with
    // the reference values. Checked for the opcodes whose outputs are in
    // element/row order (Matrix tiles and tile-packed SFU output are not).
    function bit prefix_ordered(ccl_launch_item it);
        if (it.op >= 8'h32 && it.op <= 8'h39) return !it.flags[5];
        if (it.op == 8'h43 || it.op == 8'h44) return it.flags == 8'h00;
        return it.op inside {8'h10, 8'h11, 8'h16, 8'h17, 8'h20, 8'h21, 8'h50, 8'h51};
    endfunction
    function void check_prefix(pending_t p, int e);
        bit written[longint unsigned];
        int unsigned n = 0, k;
        if (!p.exp.supported || !prefix_ordered(p.it)) return;
        foreach (ccl_mem_pkg::wr_log[e][i]) written[ccl_mem_pkg::wr_log[e][i] & ~64'd3] = 1'b1;
        if (written.size() == 0) return;
        prefix_checked++;
        // the written words must be exactly the first k expected words
        k = written.size();
        foreach (p.exp.expected_writes[i]) begin
            bit [31:0] a = p.exp.expected_writes[i].addr;
            if (i < k) begin
                if (!written.exists(a)) begin
                    prefix_errors++;
                    `uvm_error("CCL_PREFIX", $sformatf("%s: %0d words written but output %0d (0x%08h) is missing: not a prefix",
                        p.it.convert2string(), k, i, a))
                    return;
                end
                if (ccl_mem_pkg::read_word(a) != p.exp.expected_writes[i].data) begin
                    prefix_errors++;
                    `uvm_error("CCL_PREFIX", $sformatf("%s: committed output %0d SPAD[0x%08h]=0x%08h expected 0x%08h",
                        p.it.convert2string(), i, a, ccl_mem_pkg::read_word(a), p.exp.expected_writes[i].data))
                    return;
                end
            end
        end
    endfunction

    function void write_done(ccl_done_item d);
        pending_t p;
        completions++;
        if (d.error) errors_seen++;
        if (pending[d.engine].size() == 0) begin
            `uvm_error("CCL_SB", $sformatf("engine %0d completed without a launch", d.engine))
            return;
        end
        p = pending[d.engine].pop_front();
        ccl_mem_pkg::disarm(d.engine);
        if (mut_id == "MUT08" && d.engine == 0 && !mut_done_fired) begin
            mut_done_fired = 1'b1;
            ccl_mem_pkg::inflight[0]++;
        end
        // SPEC: a command completes only after its accepted SPAD reads drained
        if (ccl_mem_pkg::inflight[d.engine] != 0) begin
            early_done++;
            `uvm_error("CCL_EARLY_DONE", $sformatf("%s: completed (error=%0d code=%0d) with %0d accepted reads still in flight",
                p.it.convert2string(), d.error, d.error_code, ccl_mem_pkg::inflight[d.engine]))
        end
        if (outstanding[d.engine] != 0) outstanding[d.engine]--;
        last_fault_delta[d.engine] = (ccl_mem_pkg::fault_edge[d.engine] > p.launch_edge) ?
            ccl_mem_pkg::fault_edge[d.engine] - p.launch_edge : 0;
        last_done_delta[d.engine] = d.edge_n - p.launch_edge;
        // TP35: the alternative code (watchdog around an injected fault); the
        // tb priority monitor checks which one the SPEC wants
        if (p.alt >= 0 && d.error && d.error_code == p.alt) begin
            alt_checked++;
            check_late_writes(p, d.engine);
            check_prefix(p, d.engine);
            `uvm_info("CCL_ALT_CHECK", $sformatf("op 0x%02h engine %0d: alternative code %0d (injected %0d)",
                p.it.op, d.engine, d.error_code, p.forced), UVM_MEDIUM)
            return;
        end
        if (p.aborted) begin
            aborted++;
            if (mut_id == "MUT09" && !mut_done_fired) begin
                mut_done_fired = 1'b1;
                ccl_mem_pkg::mark_fault(d.engine, p.abort_edge);
                ccl_mem_pkg::note_write(d.engine, p.abort_edge + ccl_mem_pkg::FAULT_GRACE + 1);
            end
            check_late_writes(p, d.engine);
            if (d.error) check_prefix(p, d.engine);
            `uvm_info("CCL_ABORT_DONE", $sformatf("op 0x%02h engine %0d completed %0d edges after abort: error=%0d code=%0d busy_at_abort=%0d",
                p.it.op, d.engine, d.edge_n - p.abort_edge, d.error, d.error_code, p.abort_busy), UVM_MEDIUM)
            if (d.error && d.error_code == ERR_ABORT) abort_checked++;
            // the injected fault may have been detected before the abort
            else if (p.forced >= 0 && d.error && d.error_code == p.forced) inject_checked++;
            // an abort that lands in the final write-back is not seen (REQ-CL-029)
            else if (!d.error && d.edge_n <= p.abort_edge + ((wd_tail(d.engine) > 2) ? wd_tail(d.engine) : 2)) abort_raced++;
            else if (p.abort_busy || d.error)
                `uvm_error("CCL_ABORT", $sformatf("%s: after abort error=%0d code=%0d, expected ERR_ABORT",
                    p.it.convert2string(), d.error, d.error_code))
            return;
        end
        // Watchdog sweeps (limit > 3) may set a limit the command beats: a
        // command that completed cleanly within the limit, by the bench's own
        // clock, is checked against the golden model instead.
        if (p.forced == ERR_WATCHDOG && p.it.watchdog > 3 && !d.error &&
            d.edge_n - p.launch_edge <= p.it.watchdog) begin
            wd_beat_limit++;
            p.forced = -1;
        end
        // O1 / REQ-CL-029: a limit W allows W busy cycles; the FP core's
        // ST_WRITE (3 cycles with the 400 MHz registered product) and the SFU
        // stream's P_FINISH (1 cycle) do not check the watchdog at all. A
        // clean completion within that bound is checked against the golden
        // model; cycle_count itself is bounded by the bench clock (TP31).
        else if (p.forced == ERR_WATCHDOG && p.it.watchdog > 3 && !d.error &&
                 longint'(d.cycles) <= longint'(p.it.watchdog) + wd_tail(d.engine) &&
                 longint'(d.cycles) <= longint'(d.edge_n - p.launch_edge)) begin
            wd_engine_tail++;
            p.forced = -1;
        end
        if (p.forced >= 0) begin
            inject_checked++;
            checked++;
            errors_expected++;
            if (!op_checked.exists(p.it.op)) op_checked[p.it.op] = 0;
            op_checked[p.it.op]++;
            // SPAD faults must have been injected; ERR_OP (absent engine),
            // ERR_CONFIG (rejected at launch) and ERR_WATCHDOG need none
            if (p.forced != ERR_OP && p.forced != ERR_CONFIG && p.forced != ERR_WATCHDOG &&
                ccl_mem_pkg::fault_edge[d.engine] == 0)
                `uvm_error("CCL_INJECT", $sformatf("%s: the injected fault never reached the engine",
                    p.it.convert2string()))
            if (!d.error || d.error_code != p.forced) begin
                record_mismatch("CCL_MISMATCH", d.engine, 32'd0, p.it.op);
                `uvm_error("CCL_MISMATCH", $sformatf("%s: error=%0d code=%0d, expected injected code %0d (cycles=%0d launch-to-done=%0d)",
                    p.it.convert2string(), d.error, d.error_code, p.forced, d.cycles, d.edge_n - p.launch_edge))
            end
            check_late_writes(p, d.engine);
            if (d.error) check_prefix(p, d.engine);
            // a rejected command must not touch its destination
            if (p.forced == ERR_CONFIG || p.forced == ERR_OP) begin
                config_checked++;
                if (ccl_mem_pkg::wr_log[d.engine].size() != 0)
                    `uvm_error("CCL_CONFIG_WRITE", $sformatf("%s: rejected with code %0d but wrote %0d bytes",
                        p.it.convert2string(), p.forced, ccl_mem_pkg::wr_log[d.engine].size()))
            end
            `uvm_info("CCL_INJECT_CHECK", $sformatf("op 0x%02h engine %0d: code %0d, %0d writes after fault, %0d late",
                p.it.op, d.engine, d.error_code, ccl_mem_pkg::fault_writes[d.engine],
                ccl_mem_pkg::late_writes[d.engine]), UVM_MEDIUM)
            return;
        end
        if (!p.exp.supported) begin
            skipped++;
            if (!skip_reasons.exists(p.exp.skip_reason)) skip_reasons[p.exp.skip_reason] = 0;
            skip_reasons[p.exp.skip_reason]++;
            `uvm_warning("CCL_SKIP", $sformatf("no exact model for %s: %s",
                p.it.convert2string(), p.exp.skip_reason))
            return;
        end
        checked++;
        if (!op_checked.exists(p.it.op)) op_checked[p.it.op] = 0;
        op_checked[p.it.op]++;
        if (p.exp.expected_error != 0) errors_expected++;
        if (d.error != (p.exp.expected_error != 0) ||
            (d.error && d.error_code != p.exp.expected_error)) begin
            record_mismatch("CCL_MISMATCH", d.engine, 32'd0, p.it.op);
            `uvm_error("CCL_MISMATCH", $sformatf("%s: error=%0d code=%0d, expected code %0d",
                p.it.convert2string(), d.error, d.error_code, p.exp.expected_error))
        end
        if (d.error) return;
        if (mut_id == "MUT15" && !mut_done_fired && p.exp.expected_writes.size() > 0) begin
            mut_done_fired = 1'b1;
            p.exp.expected_writes[0].data ^= 32'h1;
        end
        if (mut_id != "MUT13") foreach (p.exp.expected_writes[i]) begin
            ai_expected_mem_write_t w = p.exp.expected_writes[i];
            bit [31:0] mask, actual;
            for (int b = 0; b < 4; b++) mask[b*8 +: 8] = {8{w.strb[b]}};
            actual = ccl_mem_pkg::read_word(w.addr);
            words_checked++;
            if ((actual & mask) != (w.data & mask)) begin
                record_mismatch("CCL_MISMATCH", d.engine, w.addr, p.it.op);
                if (mismatches <= 20)
                    `uvm_error("CCL_MISMATCH", $sformatf("%s: SPAD[0x%08h]=0x%08h expected 0x%08h (strb %b)",
                        p.it.convert2string(), w.addr, actual, w.data, w.strb))
            end
        end
        check_write_ledger(p, d.engine);
        check_counters(p, d);
        `uvm_info("CCL_CHECK", $sformatf("op 0x%02h engine %0d: %0d words checked, %0d cycles",
            p.it.op, d.engine, p.exp.expected_writes.size(), d.cycles), UVM_MEDIUM)
    endfunction

    // REQ-CL-012/028: the result word and element count on the done cycle
    // belong to the completing command; the cycle counter runs only while
    // the command is busy, so it is non-zero and not above the launch-to-done
    // distance on the bench clock.
    int unsigned wd_engine_tail = 0;
    static function int wd_tail(int e);
        return (e == 1) ? 3 : (e == 4) ? 1 : 0;
    endfunction
    int unsigned counter_checked = 0, counter_errors = 0;
    int unsigned rescnt[string];
    int unsigned cycle_gap[string];
    function void check_counters(pending_t p, ccl_done_item d);
        string what = "";
        counter_checked++;
        if (d.result != p.exp.completion_result)
            what = {what, $sformatf(" result=0x%08h expected 0x%08h", d.result, p.exp.completion_result)};
        if (d.elements != p.exp.element_count)
            what = {what, $sformatf(" elements=%0d expected %0d", d.elements, p.exp.element_count)};
        // TP37: cycle_count counts the busy cycles; the bench's launch edge
        // is one edge before the first busy cycle, so on every engine a clean
        // completion has cycle_count == launch-to-done - 1 (measured constant
        // over opcode/mixed runs with back-pressure, then made strict)
        if (d.cycles == 0 || longint'(d.cycles) != longint'(d.edge_n - p.launch_edge) - 1)
            what = {what, $sformatf(" cycles=%0d launch-to-done=%0d", d.cycles, d.edge_n - p.launch_edge)};
        // TP37: the gap between the bench's launch-to-done edges and the
        // engine's cycle_count, per engine (histogram, reported at the end)
        begin
            string hk = $sformatf("engine %0d gap %0d", d.engine,
                                  longint'(d.edge_n - p.launch_edge) - longint'(d.cycles));
            if (!cycle_gap.exists(hk)) cycle_gap[hk] = 0;
            cycle_gap[hk]++;
        end
        // F6 is settled in the SPEC (accumulate result word = R before the
        // epilogue); the golden model predicts it, so it is checked strictly.
        if (what != "") begin
            string k = $sformatf("0x%02h%s%s%s", p.it.op,
                (d.result != p.exp.completion_result) ? " result" : "",
                (d.elements != p.exp.element_count) ? " elements" : "",
                (d.cycles == 0 || longint'(d.cycles) != longint'(d.edge_n - p.launch_edge) - 1) ? " cycles" : "");
            counter_errors++;
            if (!rescnt.exists(k)) rescnt[k] = 0;
            if (rescnt[k]++ < 3)
                `uvm_error("CCL_COUNTER", $sformatf("%s:%s", p.it.convert2string(), what))
        end
    endfunction

    function int unsigned pending_count();
        int unsigned n = 0;
        foreach (pending[e]) n += pending[e].size();
        return n;
    endfunction

    function int unsigned accounted_completions();
        return checked + skipped + aborted + alt_checked;
    endfunction

    function bit all_clean();
        return (launches > 0) &&
               ((completions + reset_dropped) == launches) &&
               (pending_count() == 0) &&
               (completions == accounted_completions()) &&
               (mismatches == 0) &&
               (ledger_errors == 0) &&
               (late_write_errors == 0) &&
               (early_done == 0) &&
               (prefix_errors == 0) &&
               (counter_errors == 0) &&
               (skipped == 0);
    endfunction

    function void check_phase(uvm_phase phase);
        foreach (pending[e]) if (pending[e].size() != 0)
            `uvm_error("CCL_SB", $sformatf("engine %0d has %0d launches without completion", e, pending[e].size()))
        if ((completions + reset_dropped) != launches)
            `uvm_error("CCL_SB_ACCT", $sformatf("completions(%0d) + reset_dropped(%0d) != launches(%0d)",
                completions, reset_dropped, launches))
        if (completions != accounted_completions())
            `uvm_error("CCL_SB_ACCT", $sformatf("completions(%0d) != accounted(%0d = checked:%0d + skipped:%0d + aborted:%0d + alt:%0d)",
                completions, accounted_completions(), checked, skipped, aborted, alt_checked))
    endfunction

    function void report_phase(uvm_phase phase);
        string ops = "";
        foreach (op_checked[o]) ops = {ops, $sformatf(" 0x%02h:%0d", o, op_checked[o])};
        foreach (cycle_gap[k]) `uvm_info("CCL_CYCLE_GAP", $sformatf("%s x%0d", k, cycle_gap[k]), UVM_LOW)
        foreach (rescnt[k]) `uvm_info("CCL_COUNTER_SUMMARY", $sformatf("%s x%0d", k, rescnt[k]), UVM_LOW)
        `uvm_info("CCL_WD_SUMMARY", $sformatf("watchdog limit beaten: bench-clock=%0d engine-cycles=%0d; alternative code accepted=%0d", wd_beat_limit, wd_engine_tail, alt_checked), UVM_LOW)
        `uvm_info("CCL_COUNTER_SUMMARY", $sformatf("checked=%0d errors=%0d", counter_checked, counter_errors), UVM_LOW)
        foreach (skip_reasons[r]) `uvm_info("CCL_SKIP_SUMMARY", $sformatf("%s x%0d", r, skip_reasons[r]), UVM_LOW)
        `uvm_info("CCL_SB_SUMMARY", $sformatf(
            "launches=%0d completions=%0d checked=%0d words=%0d skipped=%0d injected=%0d aborted=%0d (abort_code=%0d raced=%0d) late_writes=%0d early_done=%0d config=%0d wd_beat_limit=%0d prefix=%0d/%0d resets=%0d dropped=%0d ledger_bytes=%0d ledger_errors=%0d errors_expected=%0d mismatches=%0d ops={%s }",
            launches, completions, checked, words_checked, skipped, inject_checked, aborted, abort_checked,
            abort_raced, late_write_errors, early_done, config_checked, wd_beat_limit, prefix_checked, prefix_errors, resets, reset_dropped, ledger_bytes, ledger_errors,
            errors_expected, mismatches, ops), UVM_LOW)
    endfunction
endclass
