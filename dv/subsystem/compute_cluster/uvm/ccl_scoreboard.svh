`uvm_analysis_imp_decl(_launch)
`uvm_analysis_imp_decl(_done)
`uvm_analysis_imp_decl(_abort)

// Predicts every launch with the shared golden-model registry (the same
// models as the full-chip UVM) on a snapshot of the SPAD image taken at
// launch, then checks the engine's completion and every expected SPAD word.
class ccl_scoreboard extends uvm_component;
    `uvm_component_utils(ccl_scoreboard)
    uvm_analysis_imp_launch #(ccl_launch_item, ccl_scoreboard) launch_imp;
    uvm_analysis_imp_done   #(ccl_done_item,   ccl_scoreboard) done_imp;
    uvm_analysis_imp_abort  #(ccl_done_item,   ccl_scoreboard) abort_imp;

    ai_golden_model_registry registry;
    typedef struct { ccl_launch_item it; ai_expected_result exp; bit aborted; } pending_t;
    pending_t pending[7][$];

    int unsigned launches, completions, checked, words_checked, skipped, mismatches;
    int unsigned aborted, errors_expected, errors_seen;
    int unsigned op_checked[bit [7:0]];
    int unsigned skip_reasons[string];

    function new(string name, uvm_component parent);
        super.new(name, parent);
        launch_imp = new("launch_imp", this);
        done_imp = new("done_imp", this);
        abort_imp = new("abort_imp", this);
    endfunction
    function void build_phase(uvm_phase phase);
        registry = ai_golden_model_registry::type_id::create("registry");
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
        p.it = it; p.aborted = 1'b0;
        p.exp = registry.predict(snapshot, 16'd0, it.op, it.src0, it.src1, it.dst,
            it.length, it.m, it.n, it.k, it.shift, it.activation, it.bias_base,
            it.bias_enable, it.flags, it.aux0, it.src0_stride, it.src1_stride,
            it.dst_stride, it.instance_count);
        pending[it.engine].push_back(p);
        outstanding[it.engine]++;
        `uvm_info("CCL_LAUNCH", it.convert2string(), UVM_MEDIUM)
    endfunction

    function void write_abort(ccl_done_item a);
        foreach (pending[e]) foreach (pending[e][i]) pending[e][i].aborted = 1'b1;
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
        if (outstanding[d.engine] != 0) outstanding[d.engine]--;
        if (p.aborted) begin
            aborted++;
            `uvm_info("CCL_ABORT_DONE", $sformatf("op 0x%02h engine %0d completed after abort: error=%0d code=%0d",
                p.it.op, d.engine, d.error, d.error_code), UVM_MEDIUM)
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
            mismatches++;
            `uvm_error("CCL_MISMATCH", $sformatf("%s: error=%0d code=%0d, expected code %0d",
                p.it.convert2string(), d.error, d.error_code, p.exp.expected_error))
        end
        if (d.error) return;
        foreach (p.exp.expected_writes[i]) begin
            ai_expected_mem_write_t w = p.exp.expected_writes[i];
            bit [31:0] mask, actual;
            for (int b = 0; b < 4; b++) mask[b*8 +: 8] = {8{w.strb[b]}};
            actual = ccl_mem_pkg::read_word(w.addr);
            words_checked++;
            if ((actual & mask) != (w.data & mask)) begin
                mismatches++;
                if (mismatches <= 20)
                    `uvm_error("CCL_MISMATCH", $sformatf("%s: SPAD[0x%08h]=0x%08h expected 0x%08h (strb %b)",
                        p.it.convert2string(), w.addr, actual, w.data, w.strb))
            end
        end
        `uvm_info("CCL_CHECK", $sformatf("op 0x%02h engine %0d: %0d words checked, %0d cycles",
            p.it.op, d.engine, p.exp.expected_writes.size(), d.cycles), UVM_MEDIUM)
    endfunction

    function void check_phase(uvm_phase phase);
        foreach (pending[e]) if (pending[e].size() != 0)
            `uvm_error("CCL_SB", $sformatf("engine %0d has %0d launches without completion", e, pending[e].size()))
    endfunction

    function void report_phase(uvm_phase phase);
        string ops = "";
        foreach (op_checked[o]) ops = {ops, $sformatf(" 0x%02h:%0d", o, op_checked[o])};
        foreach (skip_reasons[r]) `uvm_info("CCL_SKIP_SUMMARY", $sformatf("%s x%0d", r, skip_reasons[r]), UVM_LOW)
        `uvm_info("CCL_SB_SUMMARY", $sformatf(
            "launches=%0d completions=%0d checked=%0d words=%0d skipped=%0d aborted=%0d errors_expected=%0d mismatches=%0d ops={%s }",
            launches, completions, checked, words_checked, skipped, aborted, errors_expected, mismatches, ops), UVM_LOW)
    endfunction
endclass
