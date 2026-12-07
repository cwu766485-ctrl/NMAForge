class ccl_base_test extends uvm_test;
    `uvm_component_utils(ccl_base_test)
    ccl_env env;
    bit expect_mismatch = 1'b0;
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
        int unsigned v;
        env = ccl_env::type_id::create("env", this);
        ccl_mem_pkg::clear();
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
            // self-check: exactly the injected corruption must be reported
            if (env.sb.mismatches == 1 && rs.get_severity_count(UVM_FATAL) == 0) begin
                rs.set_severity_count(UVM_ERROR, rs.get_severity_count(UVM_ERROR) - 1);
                `uvm_info("CCL_TEST_PASS", $sformatf("%s scoreboard caught the injected write corruption",
                    get_type_name()), UVM_NONE)
            end else
                `uvm_error("CCL_TEST_FAIL", $sformatf("%s expected exactly 1 mismatch, saw %0d",
                    get_type_name(), env.sb.mismatches))
        end else if (rs.get_severity_count(UVM_ERROR) == 0 && rs.get_severity_count(UVM_FATAL) == 0 &&
            env.sb.checked != 0 && env.sb.mismatches == 0)
            `uvm_info("CCL_TEST_PASS", $sformatf("%s checked=%0d skipped=%0d",
                get_type_name(), env.sb.checked, env.sb.skipped), UVM_NONE)
        else
            `uvm_error("CCL_TEST_FAIL", $sformatf("%s checked=%0d mismatches=%0d",
                get_type_name(), env.sb.checked, env.sb.mismatches))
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
        run_fault_seq();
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
