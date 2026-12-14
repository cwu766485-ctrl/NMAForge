`uvm_analysis_imp_decl(_stim_drv)
`uvm_analysis_imp_decl(_stim_attempt)
`uvm_analysis_imp_decl(_stim_reset)

// Level 1 Command Integrity Checker (NMAForge CCL UVM v1.8.1).
// Two-hop audit:
//   Hop 1: Sequence Intent (ccl_stimulus_pkg::intent_q) -> Driver Received (driver_item_ap)
//   Hop 2: Driver Received (driver_q) -> DUT Launch Attempt / core_start (attempt_ap)
class ccl_stimulus_checker extends uvm_component;
    `uvm_component_utils(ccl_stimulus_checker)
    uvm_analysis_imp_stim_drv     #(ccl_launch_record, ccl_stimulus_checker) drv_imp;
    uvm_analysis_imp_stim_attempt #(ccl_launch_record, ccl_stimulus_checker) attempt_imp;
    uvm_analysis_imp_stim_reset   #(ccl_done_item,     ccl_stimulus_checker) reset_imp;

    ccl_launch_record driver_q[$];
    int unsigned drv_count = 0;
    int unsigned observed_count = 0;
    int unsigned matched_count = 0;
    int unsigned reset_dropped = 0;
    int unsigned field_mismatches = 0;
    int unsigned order_errors = 0;
    int unsigned dup_errors = 0;
    int unsigned orphan_errors = 0;
    int unsigned drop_errors = 0;
    int unsigned engine_mismatch_errors = 0;
    int unsigned unexp_accept_errors = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
        drv_imp     = new("drv_imp", this);
        attempt_imp = new("attempt_imp", this);
        reset_imp   = new("reset_imp", this);
    endfunction

    function string compare_intent_vs_drv(ccl_stimulus_pkg::ccl_intent_t exp, ccl_launch_record got);
        string diff = "";
        if (got.op !== exp.op)                         diff = {diff, $sformatf(" op(0x%02h!=0x%02h)", got.op, exp.op)};
        if (got.src0 !== exp.src0)                     diff = {diff, $sformatf(" src0(0x%08h!=0x%08h)", got.src0, exp.src0)};
        if (got.src1 !== exp.src1)                     diff = {diff, $sformatf(" src1(0x%08h!=0x%08h)", got.src1, exp.src1)};
        if (got.dst !== exp.dst)                       diff = {diff, $sformatf(" dst(0x%08h!=0x%08h)", got.dst, exp.dst)};
        if (got.length !== exp.length)                 diff = {diff, $sformatf(" len(%0d!=%0d)", got.length, exp.length)};
        if (got.m !== exp.m)                           diff = {diff, $sformatf(" m(%0d!=%0d)", got.m, exp.m)};
        if (got.n !== exp.n)                           diff = {diff, $sformatf(" n(%0d!=%0d)", got.n, exp.n)};
        if (got.k !== exp.k)                           diff = {diff, $sformatf(" k(%0d!=%0d)", got.k, exp.k)};
        if (got.shift !== exp.shift)                   diff = {diff, $sformatf(" shift(%0d!=%0d)", got.shift, exp.shift)};
        if (got.activation !== exp.activation)         diff = {diff, $sformatf(" act(%0d!=%0d)", got.activation, exp.activation)};
        if (got.bias_base !== exp.bias_base)           diff = {diff, $sformatf(" bias_base(0x%08h!=0x%08h)", got.bias_base, exp.bias_base)};
        if (got.bias_enable !== exp.bias_enable)       diff = {diff, $sformatf(" bias_en(%0d!=%0d)", got.bias_enable, exp.bias_enable)};
        if (got.flags !== exp.flags)                   diff = {diff, $sformatf(" flags(0x%02h!=0x%02h)", got.flags, exp.flags)};
        if (got.aux0 !== exp.aux0)                     diff = {diff, $sformatf(" aux0(0x%08h!=0x%08h)", got.aux0, exp.aux0)};
        if (got.src0_stride !== exp.src0_stride)       diff = {diff, $sformatf(" src0_str(%0d!=%0d)", got.src0_stride, exp.src0_stride)};
        if (got.src1_stride !== exp.src1_stride)       diff = {diff, $sformatf(" src1_str(%0d!=%0d)", got.src1_stride, exp.src1_stride)};
        if (got.dst_stride !== exp.dst_stride)         diff = {diff, $sformatf(" dst_str(%0d!=%0d)", got.dst_stride, exp.dst_stride)};
        if (got.instance_count !== exp.instance_count) diff = {diff, $sformatf(" inst(%0d!=%0d)", got.instance_count, exp.instance_count)};
        if (got.watchdog !== exp.watchdog)             diff = {diff, $sformatf(" wd(%0d!=%0d)", got.watchdog, exp.watchdog)};
        return diff;
    endfunction

    function string compare_records(ccl_launch_record exp, ccl_launch_record got);
        string diff = "";
        if (got.op !== exp.op)                         diff = {diff, $sformatf(" op(0x%02h!=0x%02h)", got.op, exp.op)};
        if (got.src0 !== exp.src0)                     diff = {diff, $sformatf(" src0(0x%08h!=0x%08h)", got.src0, exp.src0)};
        if (got.src1 !== exp.src1)                     diff = {diff, $sformatf(" src1(0x%08h!=0x%08h)", got.src1, exp.src1)};
        if (got.dst !== exp.dst)                       diff = {diff, $sformatf(" dst(0x%08h!=0x%08h)", got.dst, exp.dst)};
        if (got.length !== exp.length)                 diff = {diff, $sformatf(" len(%0d!=%0d)", got.length, exp.length)};
        if (got.m !== exp.m)                           diff = {diff, $sformatf(" m(%0d!=%0d)", got.m, exp.m)};
        if (got.n !== exp.n)                           diff = {diff, $sformatf(" n(%0d!=%0d)", got.n, exp.n)};
        if (got.k !== exp.k)                           diff = {diff, $sformatf(" k(%0d!=%0d)", got.k, exp.k)};
        if (got.shift !== exp.shift)                   diff = {diff, $sformatf(" shift(%0d!=%0d)", got.shift, exp.shift)};
        if (got.activation !== exp.activation)         diff = {diff, $sformatf(" act(%0d!=%0d)", got.activation, exp.activation)};
        if (got.bias_base !== exp.bias_base)           diff = {diff, $sformatf(" bias_base(0x%08h!=0x%08h)", got.bias_base, exp.bias_base)};
        if (got.bias_enable !== exp.bias_enable)       diff = {diff, $sformatf(" bias_en(%0d!=%0d)", got.bias_enable, exp.bias_enable)};
        if (got.flags !== exp.flags)                   diff = {diff, $sformatf(" flags(0x%02h!=0x%02h)", got.flags, exp.flags)};
        if (got.aux0 !== exp.aux0)                     diff = {diff, $sformatf(" aux0(0x%08h!=0x%08h)", got.aux0, exp.aux0)};
        if (got.src0_stride !== exp.src0_stride)       diff = {diff, $sformatf(" src0_str(%0d!=%0d)", got.src0_stride, exp.src0_stride)};
        if (got.src1_stride !== exp.src1_stride)       diff = {diff, $sformatf(" src1_str(%0d!=%0d)", got.src1_stride, exp.src1_stride)};
        if (got.dst_stride !== exp.dst_stride)         diff = {diff, $sformatf(" dst_str(%0d!=%0d)", got.dst_stride, exp.dst_stride)};
        if (got.instance_count !== exp.instance_count) diff = {diff, $sformatf(" inst(%0d!=%0d)", got.instance_count, exp.instance_count)};
        if (got.watchdog !== exp.watchdog)             diff = {diff, $sformatf(" wd(%0d!=%0d)", got.watchdog, exp.watchdog)};
        return diff;
    endfunction

    // Hop 1: Sequence Intent -> Driver Received
    function void write_stim_drv(ccl_launch_record drv_rec);
        drv_count++;
        if (ccl_stimulus_pkg::intent_q.size() == 0) begin
            orphan_errors++;
            `uvm_error("CCL_STIM_ORPHAN", $sformatf("driver received item without published intent: %s", drv_rec.convert2string()))
        end else begin
            ccl_stimulus_pkg::ccl_intent_t exp = ccl_stimulus_pkg::intent_q.pop_front();
            string diff = compare_intent_vs_drv(exp, drv_rec);
            if (drv_rec.intent_id != exp.intent_id) begin
                order_errors++;
                `uvm_error("CCL_STIM_ORDER", $sformatf("driver intent_id=%0d != published intent_id=%0d", drv_rec.intent_id, exp.intent_id))
            end
            if (diff != "") begin
                field_mismatches++;
                `uvm_error("CCL_STIM_MISMATCH", $sformatf("intent->driver id=%0d mismatch:%s", exp.intent_id, diff))
            end
        end
        driver_q.push_back(drv_rec);
    endfunction

    // Hop 2: Driver Received -> DUT Launch Attempt / Accepted Launch
    function void write_stim_attempt(ccl_launch_record obs);
        ccl_launch_record exp;
        string diff;
        bit [6:0] exp_mask;
        if (obs.core_start) observed_count++;
        if (driver_q.size() == 0) begin
            dup_errors++;
            `uvm_error("CCL_STIM_DUP", $sformatf("observed launch_valid without driver record (core_start=%0b): %s",
                obs.core_start, obs.convert2string()))
            return;
        end
        exp = driver_q.pop_front();
        if (!exp.expect_accept && obs.core_start) begin
            unexp_accept_errors++;
            `uvm_error("CCL_STIM_UNEXP_ACCEPT", $sformatf("illegal intent id=%0d op=0x%02h unexpectedly accepted", exp.intent_id, exp.op))
            return;
        end
        if (exp.expect_accept && !obs.core_start) begin
            drop_errors++;
            `uvm_error("CCL_STIM_DROP", $sformatf("intended launch id=%0d op=0x%02h asserted launch_valid without core_start", exp.intent_id, exp.op))
            return;
        end
        diff = compare_records(exp, obs);
        if (diff != "") begin
            field_mismatches++;
            `uvm_error("CCL_STIM_MISMATCH", $sformatf("driver->DUT id=%0d mismatch:%s", exp.intent_id, diff))
            return;
        end
        if (obs.core_start) begin
            exp_mask = engine_mask(exp.op);
            if (obs.engine < 0 || !exp_mask[obs.engine]) begin
                engine_mismatch_errors++;
                `uvm_error("CCL_STIM_ENGINE", $sformatf("id=%0d op=0x%02h expected engine_mask=%07b, started engine=%0d",
                    exp.intent_id, exp.op, exp_mask, obs.engine))
                return;
            end
        end
        matched_count++;
    endfunction

    function void write_stim_reset(ccl_done_item r);
        if (driver_q.size() != 0) begin
            reset_dropped += driver_q.size();
            driver_q.delete();
        end
        if (ccl_stimulus_pkg::intent_q.size() != 0) begin
            reset_dropped += ccl_stimulus_pkg::intent_q.size();
            ccl_stimulus_pkg::intent_q.delete();
        end
    endfunction

    function int unsigned errors();
        return field_mismatches + order_errors + dup_errors + orphan_errors +
               drop_errors + engine_mismatch_errors + unexp_accept_errors;
    endfunction

    function void check_phase(uvm_phase phase);
        if (ccl_stimulus_pkg::intent_q.size() != 0) begin
            drop_errors += ccl_stimulus_pkg::intent_q.size();
            `uvm_error("CCL_STIM_DROP", $sformatf("%0d published intents were never consumed by driver",
                ccl_stimulus_pkg::intent_q.size()))
        end
        if (driver_q.size() != 0) begin
            drop_errors += driver_q.size();
            `uvm_error("CCL_STIM_DROP", $sformatf("%0d driver items were never observed on DUT launch_valid",
                driver_q.size()))
        end
    endfunction

    function void report_phase(uvm_phase phase);
        real match_pct = (drv_count > 0) ? (100.0 * matched_count / drv_count) : 100.0;
        `uvm_info("CCL_STIM_SUMMARY", $sformatf(
            "published=%0d drv=%0d observed=%0d matched=%0d (%.1f%%) reset_dropped=%0d field_mismatches=%0d order=%0d dup=%0d orphan=%0d drop=%0d eng_mismatch=%0d unexp_accept=%0d unconsumed=%0d",
            ccl_stimulus_pkg::total_published, drv_count, observed_count, matched_count, match_pct,
            reset_dropped, field_mismatches, order_errors, dup_errors, orphan_errors,
            drop_errors, engine_mismatch_errors, unexp_accept_errors,
            ccl_stimulus_pkg::intent_q.size() + driver_q.size()), UVM_LOW)
    endfunction
endclass
