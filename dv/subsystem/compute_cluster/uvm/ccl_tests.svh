class ccl_base_test extends uvm_test;
    `uvm_component_utils(ccl_base_test)
    ccl_env env;
    bit expect_mismatch = 1'b0;
    string expect_err_id = "CCL_MISMATCH";
    int expect_err_engine = -1;
    bit check_err_addr = 1'b0;
    bit [31:0] expect_err_addr = 32'h0;
    int unsigned expect_err_count = 1;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
        int unsigned v;
        env = ccl_env::type_id::create("env", this);
        ccl_mem_pkg::clear();
        ccl_stimulus_pkg::clear();
        mut_id = "";
        void'($value$plusargs("CCL_MUT=%s", mut_id));
        if (mut_id == "MUT06") ccl_mem_pkg::mut_matrix_addr_off = 32'd4;
        if (mut_id == "MUT07") ccl_mem_pkg::mut_word_req_glitch = 1'b1;
        if (mut_id == "MUT16") ccl_mem_pkg::mut_preload_corrupt = 1'b1;
        if (mut_id == "MUT17") ccl_mem_pkg::mut_rsp_corrupt = 1'b1;
        if ($value$plusargs("CCL_READY_PCT=%d", v)) ccl_mem_pkg::ready_pct = v;
        if ($value$plusargs("CCL_LAT_MIN=%d", v)) ccl_mem_pkg::lat_min = v;
        if ($value$plusargs("CCL_LAT_MAX=%d", v)) ccl_mem_pkg::lat_max = v;
        if ($value$plusargs("CCL_SINGLE_GRANT=%d", v)) ccl_mem_pkg::single_grant = v;
        if (ccl_mem_pkg::lat_min == 0) ccl_mem_pkg::lat_min = 1;
        if (ccl_mem_pkg::lat_max < ccl_mem_pkg::lat_min) ccl_mem_pkg::lat_max = ccl_mem_pkg::lat_min;
    endfunction

    function void end_of_elaboration_phase(uvm_phase phase);
        `uvm_info("CCL_CFG", $sformatf("ready_pct=%0d latency=%0d..%0d single_grant=%0d",
            ccl_mem_pkg::ready_pct, ccl_mem_pkg::lat_min, ccl_mem_pkg::lat_max,
            ccl_mem_pkg::single_grant), UVM_LOW)
    endfunction

    virtual task run_seq(); endtask

    task run_phase(uvm_phase phase);
        phase.raise_objection(this);
        @(posedge env.agent.drv.vif.aresetn);
        run_seq();
        repeat (20) @(posedge env.agent.drv.vif.aclk);
        phase.drop_objection(this);
    endtask

    function void report_phase(uvm_phase phase);
        uvm_report_server rs = uvm_report_server::get_server();
        `uvm_info("CCL_SPAD_STATS", $sformatf(
            "word_rd=%0d word_wr=%0d banked_rd=%0d cnm_rd=%0d line_wr=%0d backpressure=%0d prot=%0d parity=%0d",
            ccl_mem_pkg::stat_word_reads, ccl_mem_pkg::stat_word_writes, ccl_mem_pkg::stat_banked_reads,
            ccl_mem_pkg::stat_cnm_reads, ccl_mem_pkg::stat_line_writes,
            ccl_mem_pkg::stat_backpressure_cycles, ccl_mem_pkg::stat_prot_errors,
            ccl_mem_pkg::stat_parity_errors), UVM_LOW)
        if (env.agent.drv.vif.protocol_errors != 0)
            `uvm_error("CCL_PROTOCOL", $sformatf("%0d SPAD request protocol assertion failures",
                env.agent.drv.vif.protocol_errors))
        if (expect_mismatch) begin
            // self-check: exact expected mismatch ID, engine, address, count, and zero extra errors
            bit match_ok = (rs.get_severity_count(UVM_FATAL) == 0) &&
                           (rs.get_severity_count(UVM_ERROR) == expect_err_count) &&
                           (env.sb.mismatches == expect_err_count) &&
                           (env.sb.mismatch_log.size() == expect_err_count) &&
                           (env.stim_chk.errors() == 0) &&
                           (env.mem_chk.errors() == 0) &&
                           (env.agent.drv.vif.protocol_errors == 0);
            if (match_ok) begin
                foreach (env.sb.mismatch_log[i]) begin
                    if (env.sb.mismatch_log[i].id != expect_err_id) match_ok = 1'b0;
                    if (expect_err_engine >= 0 && env.sb.mismatch_log[i].engine != expect_err_engine) match_ok = 1'b0;
                    if (check_err_addr && env.sb.mismatch_log[i].addr != expect_err_addr) match_ok = 1'b0;
                end
            end
            if (match_ok) begin
                rs.set_severity_count(UVM_ERROR, 0);
                `uvm_info("CCL_TEST_PASS", $sformatf("%s scoreboard caught exact expected %s eng=%0d addr=0x%08h",
                    get_type_name(), expect_err_id, expect_err_engine, expect_err_addr), UVM_NONE)
            end else
                `uvm_error("CCL_TEST_FAIL", $sformatf("%s self-check mismatch: expected %0d x %s(eng=%0d addr=0x%08h), saw mismatches=%0d uvm_err=%0d stim_err=%0d mem_err=%0d proto_err=%0d",
                    get_type_name(), expect_err_count, expect_err_id, expect_err_engine, expect_err_addr,
                    env.sb.mismatches, rs.get_severity_count(UVM_ERROR), env.stim_chk.errors(),
                    env.mem_chk.errors(), env.agent.drv.vif.protocol_errors))
        end else if (rs.get_severity_count(UVM_ERROR) == 0 && rs.get_severity_count(UVM_FATAL) == 0 &&
            env.agent.drv.vif.protocol_errors == 0 && env.stim_chk.errors() == 0 &&
            env.mem_chk.errors() == 0 &&
            env.stim_chk.observed_count == env.sb.launches && env.sb.all_clean() && env.sb.checked > 0)
            `uvm_info("CCL_TEST_PASS", $sformatf("%s launches=%0d completions=%0d checked=%0d stim_ok=%0d mem_regions=%0d",
                get_type_name(), env.sb.launches, env.sb.completions, env.sb.checked,
                env.stim_chk.observed_count, env.mem_chk.regions_checked), UVM_NONE)
        else
            `uvm_error("CCL_TEST_FAIL", $sformatf("%s launches=%0d completions=%0d checked=%0d skipped=%0d mismatches=%0d stim_err=%0d mem_err=%0d proto_err=%0d uvm_err=%0d",
                get_type_name(), env.sb.launches, env.sb.completions, env.sb.checked, env.sb.skipped,
                env.sb.mismatches, env.stim_chk.errors(), env.mem_chk.errors(),
                env.agent.drv.vif.protocol_errors, rs.get_severity_count(UVM_ERROR)))
    endfunction
endclass

class ccl_smoke_test extends ccl_base_test;
    `uvm_component_utils(ccl_smoke_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_seq();
        ccl_smoke_seq s = ccl_smoke_seq::type_id::create("smoke");
        s.start(env.agent.sqr);
    endtask
endclass

// Random concurrent launches with the knobs given on the command line.
class ccl_random_test extends ccl_base_test;
    `uvm_component_utils(ccl_random_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_seq();
        ccl_random_seq s = ccl_random_seq::type_id::create("random");
        int unsigned n;
        s.concurrent = 1'b1;
        if ($value$plusargs("CCL_LAUNCHES=%d", n)) s.launches = n;
        s.start(env.agent.sqr);
    endtask
endclass

// Random concurrent launches under SPAD back-pressure and variable latency.
class ccl_stress_test extends ccl_random_test;
    `uvm_component_utils(ccl_stress_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!$test$plusargs("CCL_READY_PCT")) ccl_mem_pkg::ready_pct = $urandom_range(80, 30);
        if (!$test$plusargs("CCL_LAT_MAX")) begin
            ccl_mem_pkg::lat_min = 1;
            ccl_mem_pkg::lat_max = $urandom_range(8, 3);
        end
        if (!$test$plusargs("CCL_SINGLE_GRANT")) ccl_mem_pkg::single_grant = $urandom_range(1, 0);
    endfunction
endclass

// Self-check of the checker: the responder flips one bit of the scalar
// engine's result write, and the scoreboard must report exactly that word.
class ccl_selfcheck_test extends ccl_base_test;
    `uvm_component_utils(ccl_selfcheck_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_seq();
        ccl_smoke_seq s = ccl_smoke_seq::type_id::create("selfcheck");
        expect_mismatch = 1'b1;
        expect_err_id = "CCL_MISMATCH";
        expect_err_engine = 0;
        check_err_addr = 1'b1;
        expect_err_addr = ccl_base_seq::win(0, 3);
        expect_err_count = 1;
        ccl_mem_pkg::corrupt_next_write = 1'b1;
        s.start(env.agent.sqr);
    endtask
endclass

// Error-injection tests run under random back-pressure (stress knobs) and
// finish with a smoke pass: every engine must work again after its fault.
class ccl_fault_test_base extends ccl_stress_test;
    `uvm_component_utils(ccl_fault_test_base)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    virtual task run_fault_seq(); endtask
    task run_seq();
        ccl_smoke_seq recover = ccl_smoke_seq::type_id::create("recover");
        // REQ-CL-004/005: launch fields are scrambled right after every launch
        scramble_fields = !$test$plusargs("CCL_NO_SCRAMBLE");
        run_fault_seq();
        scramble_fields = 1'b0;
        `uvm_info("CCL_RECOVERY", "fault phase done; smoke pass on every engine", UVM_LOW)
        recover.start(env.agent.sqr);
    endtask
endclass

// TP06: protection faults on reads and writes of every engine.
class ccl_prot_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_prot_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_prot_seq s = ccl_prot_seq::type_id::create("prot");
        s.start(env.agent.sqr);
    endtask
endclass

// TP07: parity errors on read responses of every engine.
class ccl_parity_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_parity_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_parity_seq s = ccl_parity_seq::type_id::create("parity");
        s.start(env.agent.sqr);
    endtask
endclass

// TP08: abort at random times while several engines run.
class ccl_abort_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_abort_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_abort_seq s = ccl_abort_seq::type_id::create("abort");
        int unsigned n;
        if ($value$plusargs("CCL_ABORT_ROUNDS=%d", n)) s.rounds = n;
        s.start(env.agent.sqr);
    endtask
endclass

// TP11-TP13: every remaining opcode with legal and boundary parameters,
// under random back-pressure, while the driver scrambles all launch fields
// right after each launch (engines must use the values latched at start).
class ccl_opcode_test extends ccl_stress_test;
    `uvm_component_utils(ccl_opcode_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_seq();
        ccl_opcode_seq s = ccl_opcode_seq::type_id::create("opcodes");
        int unsigned n;
        scramble_fields = !$test$plusargs("CCL_NO_SCRAMBLE");
        if ($value$plusargs("CCL_LAUNCHES=%d", n)) s.launches = n;
        s.concurrent = 1'b1;
        s.start(env.agent.sqr);
    endtask
endclass

// TP09: watchdog expiry on every engine, then a generous limit that must not fire.
class ccl_watchdog_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_watchdog_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_watchdog_seq s = ccl_watchdog_seq::type_id::create("watchdog");
        s.start(env.agent.sqr);
    endtask
endclass

// TP10: reset in the middle of concurrent commands, then recovery.
class ccl_reset_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_reset_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_reset_seq s = ccl_reset_seq::type_id::create("reset");
        s.start(env.agent.sqr);
    endtask
endclass

// Directed single launch for debugging, e.g.
//   make run TEST=ccl_directed_test KNOBS="+CCL_OP=52 +CCL_M=16 +CCL_N=32 +CCL_K=1 +CCL_BIAS=1 +CCL_SHIFT=8"
class ccl_directed_test extends ccl_base_test;
    `uvm_component_utils(ccl_directed_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_seq();
        ccl_opcode_seq s = ccl_opcode_seq::type_id::create("directed");
        s.directed = 1'b1;
        s.start(env.agent.sqr);
    endtask
endclass

// TP17 + TP18: main constrained-random test. Mixed opcodes, parameters and
// faults (see ccl_mixed_seq) while a phase thread changes SPAD back-pressure:
// normal, slow (latency up to 8), bursty (ready 20-90%) and short starvation
// (no admission for 50-300 cycles).
class ccl_mixed_test extends ccl_base_test;
    `uvm_component_utils(ccl_mixed_test)
    bit seq_done;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    task phase_thread();
        while (!seq_done) begin
            repeat ($urandom_range(2000, 300)) @(posedge env.agent.drv.vif.aclk);
            if (seq_done) break;
            case ($urandom_range(3, 0))
                0: begin bp_phase = BP_NORMAL; ccl_mem_pkg::ready_pct = 100;
                         ccl_mem_pkg::lat_min = 2; ccl_mem_pkg::lat_max = 2; end
                1: begin bp_phase = BP_SLOW; ccl_mem_pkg::ready_pct = $urandom_range(90, 50);
                         ccl_mem_pkg::lat_min = 1; ccl_mem_pkg::lat_max = $urandom_range(8, 4); end
                2: begin bp_phase = BP_BURSTY; ccl_mem_pkg::ready_pct = $urandom_range(90, 20);
                         ccl_mem_pkg::lat_min = 1; ccl_mem_pkg::lat_max = 3; end
                default: begin
                    int unsigned keep = ccl_mem_pkg::ready_pct;
                    bp_phase = BP_STARVE; ccl_mem_pkg::ready_pct = 0;
                    repeat ($urandom_range(300, 50)) @(posedge env.agent.drv.vif.aclk);
                    ccl_mem_pkg::ready_pct = (keep == 0) ? 100 : keep;
                end
            endcase
            ccl_mem_pkg::single_grant = $urandom_range(1, 0);
        end
        bp_phase = BP_NORMAL; ccl_mem_pkg::ready_pct = 100;
    endtask

    task run_seq();
        ccl_mixed_seq s = ccl_mixed_seq::type_id::create("mixed");
        int unsigned n;
        if ($value$plusargs("CCL_LAUNCHES=%d", n)) s.mixed_launches = n;
        scramble_fields = !$test$plusargs("CCL_NO_SCRAMBLE");
        seq_done = 0;
        fork
            phase_thread();
            begin s.start(env.agent.sqr); seq_done = 1; end
        join
    endtask
endclass

// TP19: back-to-back launches on the same engine.
class ccl_b2b_test extends ccl_stress_test;
    `uvm_component_utils(ccl_b2b_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_seq();
        ccl_b2b_seq s = ccl_b2b_seq::type_id::create("b2b");
        s.start(env.agent.sqr);
    endtask
endclass

// TP20: scratchpad address boundaries.
class ccl_boundary_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_boundary_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_boundary_seq s = ccl_boundary_seq::type_id::create("boundary");
        s.start(env.agent.sqr);
    endtask
endclass

// TP21: illegal configurations.
class ccl_config_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_config_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_config_seq s = ccl_config_seq::type_id::create("config");
        s.start(env.agent.sqr);
    endtask
endclass

// TP22: SFU legacy-FSM shapes with faults, under random back-pressure,
// followed by a smoke pass on every engine.
class ccl_sfu_legacy_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_sfu_legacy_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_sfu_legacy_seq s = ccl_sfu_legacy_seq::type_id::create("sfu_legacy");
        int unsigned n;
        if ($value$plusargs("CCL_LAUNCHES=%d", n)) s.legacy_launches = n;
        s.start(env.agent.sqr);
    endtask
endclass

// TP23: KV append modes with faults and illegal geometry, then smoke.
class ccl_kv_append_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_kv_append_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_kv_append_seq s = ccl_kv_append_seq::type_id::create("kv_append");
        int unsigned n;
        if ($value$plusargs("CCL_LAUNCHES=%d", n)) s.append_launches = n;
        s.start(env.agent.sqr);
    endtask
endclass

// TP24: FP16/BF16 special and range-edge operands, then smoke.
class ccl_fp_special_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_fp_special_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_fp_special_seq s = ccl_fp_special_seq::type_id::create("fp_special");
        int unsigned n;
        if ($value$plusargs("CCL_LAUNCHES=%d", n)) s.fp_launches = n;
        s.start(env.agent.sqr);
    endtask
endclass

// TP26: watchdog expiry in every SFU legacy state, then smoke.
class ccl_sfu_wd_sweep_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_sfu_wd_sweep_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_sfu_wd_sweep_seq s = ccl_sfu_wd_sweep_seq::type_id::create("sfu_wd_sweep");
        s.start(env.agent.sqr);
    endtask
endclass

// TP27: SFU INT8-output modes and their illegal combinations, then smoke.
class ccl_sfu_mode_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_sfu_mode_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_sfu_mode_seq s = ccl_sfu_mode_seq::type_id::create("sfu_mode");
        int unsigned n;
        if ($value$plusargs("CCL_LAUNCHES=%d", n)) s.mode_launches = n;
        s.start(env.agent.sqr);
    endtask
endclass

// TP28: Abort x Watchdog same-cycle priority sweep, then smoke.
class ccl_prio_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_prio_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_prio_sweep_seq s = ccl_prio_sweep_seq::type_id::create("prio");
        s.start(env.agent.sqr);
    endtask
endclass

// TP29: SPEC boundary cases (FP odd tail, KV address overflow, Conv width,
// Matrix 4-byte dst), then smoke.
class ccl_boundary2_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_boundary2_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_boundary2_seq s = ccl_boundary2_seq::type_id::create("boundary2");
        s.start(env.agent.sqr);
    endtask
endclass

// TP30: same-cycle done of every engine pair (REQ-PC-005), then smoke.
class ccl_same_done_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_same_done_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_same_done_seq s = ccl_same_done_seq::type_id::create("same_done");
        bit sg = ccl_mem_pkg::single_grant;
        // independent SPAD ports: no arbitration coupling between the pair,
        // so each command keeps its stand-alone duration
        ccl_mem_pkg::single_grant = 1'b0;
        ccl_mem_pkg::ready_pct = 100; ccl_mem_pkg::lat_min = 2; ccl_mem_pkg::lat_max = 2;
        s.start(env.agent.sqr);
        ccl_mem_pkg::single_grant = sg;
    endtask
endclass

// TP32: abort and watchdog in every cycle of a fixed command, every engine.
class ccl_err_sweep_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_err_sweep_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_err_sweep_seq s = ccl_err_sweep_seq::type_id::create("err_sweep");
        ccl_mem_pkg::ready_pct = 100; ccl_mem_pkg::lat_min = 2; ccl_mem_pkg::lat_max = 2;
        s.start(env.agent.sqr);
    endtask
endclass

// TP35: SPAD fault x abort/watchdog priority (SPEC 4.2.2).
class ccl_prio2_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_prio2_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_prio2_seq s = ccl_prio2_seq::type_id::create("prio2");
        ccl_mem_pkg::ready_pct = 100; ccl_mem_pkg::lat_min = 2; ccl_mem_pkg::lat_max = 2;
        s.start(env.agent.sqr);
    endtask
endclass

// TP33: functional coverage closure (macro opcodes, op x abort, latency 1).
class ccl_cov_close_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_cov_close_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_cov_close_seq s = ccl_cov_close_seq::type_id::create("cov_close");
        s.start(env.agent.sqr);
    endtask
endclass

// TP34: FSM arc closure (legacy SFU norm/pack, Matrix word-mode bias faults
// and unaligned bulk fill, FP error followed by a configuration error).
class ccl_fsm_close_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_fsm_close_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_fsm_close_seq s = ccl_fsm_close_seq::type_id::create("fsm_close");
        s.start(env.agent.sqr);
    endtask
endclass

// TP36: data and shape edges.
class ccl_edge_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_edge_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_edge_seq s = ccl_edge_seq::type_id::create("edge");
        s.start(env.agent.sqr);
    endtask
endclass

// NMAForge CCL UVM v1.8.1 P1 directed edge test (same-edge abort, fault+wd, FP32 subnormal).
class ccl_v181_edge_test extends ccl_fault_test_base;
    `uvm_component_utils(ccl_v181_edge_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task run_fault_seq();
        ccl_v181_edge_seq s = ccl_v181_edge_seq::type_id::create("v181_edge");
        s.start(env.agent.sqr);
    endtask
endclass
