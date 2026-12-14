// UVM package of the stand-alone compute-cluster bench (NMAForge CCL UVM v1.8.1).
package ccl_pkg;
    import uvm_pkg::*;
    import ai_accel_uvm_types_pkg::*;
    import ccl_stimulus_pkg::*;
    `include "uvm_macros.svh"

    // Engine of an opcode, as ai_accel_compute_cluster starts it
    // (bit 0 scalar, 1 FP, 2 banked/CNM, 3 Matrix, 4 SFU, 5 Conv, 6 KV).
    function automatic bit [6:0] engine_mask(bit [7:0] op);
        if (op == 8'h20 || op == 8'h21) return 7'b0000100;
        if (op == 8'h30 || op == 8'h31 || op == 8'h52 || op == 8'h53) return 7'b0001000;
        if (op >= 8'h32 && op <= 8'h3b) return 7'b0010000;
        if (op == 8'h16 || op == 8'h17) return 7'b0100000;
        if (op == 8'h43 || op == 8'h44) return 7'b1000000;
        if (op == 8'h50 || op == 8'h51) return 7'b0000010;
        return 7'b0000001;
    endfunction

    // Launches the scoreboard has seen but not yet checked, per engine.
    // Sequences wait for 0 before they rewrite that engine's SPAD window.
    int unsigned outstanding[7];

    // Error-injection tests: the error code the next launch on an engine must
    // complete with (-1: use the golden model). Consumed at launch.
    int expect_error[7] = '{default: -1};

    // TP35: an alternative error code the next launch on an engine may
    // complete with instead of expect_error (-1: none). Used when a sweep
    // places the watchdog around an injected SPAD fault; the white-box
    // priority monitor in tb_ccl_top decides which of the two is correct.
    int expect_alt[7] = '{default: -1};
    // TP35/TP37: edges from the launch to the first injected fault the
    // engine saw, and from the launch to done, of each engine's last
    // completed launch (0: no fault).
    longint unsigned last_fault_delta[7], last_done_delta[7];

    // Fault class of the next launch per engine and the back-pressure phase,
    // for functional coverage (set by sequences/tests, sampled at launch).
    typedef enum int {F_NONE, F_PROT_RD, F_PROT_WR, F_PARITY, F_WATCHDOG, F_ABORT, F_RESET, F_CONFIG} fault_e;
    typedef enum int {BP_NORMAL, BP_SLOW, BP_BURSTY, BP_STARVE} bp_phase_e;
    fault_e    launch_fault[7];
    bp_phase_e bp_phase = BP_NORMAL;

    // TP13: the driver scrambles every launch field right after the launch.
    bit scramble_fields = 1'b0;

    // Runtime mutation testing selector (+CCL_MUT=<name>) and stimulus mutation (+CCL_STIM_MUT=M01..M12).
    string mut_id = "";
    string stim_mut_id = "";

    // Build configuration (TP14). Without CNM, 0x20/0x21 complete with ERR_OP.
    localparam bit CNM_PRESENT = (`CCL_ENABLE_CNM != 0);

    localparam bit [3:0] ERR_CONFIG = 4'd1, ERR_OP = 4'd2, ERR_ABORT = 4'd3, ERR_WATCHDOG = 4'd4, ERR_PARITY = 4'd5,
                         ERR_PROTECTION = 4'd6, ERR_SPAD = 4'd7;
    // Conv (5) and KV (6) have a single SPAD error input and report ERR_SPAD
    // for protection and parity alike; the other engines separate the two.
    function automatic int fault_code(int engine, bit parity);
        if (engine >= 5) return ERR_SPAD;
        return parity ? ERR_PARITY : ERR_PROTECTION;
    endfunction

    // shared golden models of the full-chip environment
    `include "model/ai_accel_reference_model.svh"
    `include "model/ai_golden_model_registry.svh"

    `include "ccl_launch_item.svh"
    `include "ccl_launch_agent.svh"
    `include "ccl_stimulus_checker.svh"
    `include "ccl_mem_integrity_checker.svh"
    `include "ccl_mutation_suite.svh"
    `include "ccl_scoreboard.svh"
    `include "ccl_coverage.svh"
    `include "ccl_env.svh"
    `include "ccl_sequences.svh"
    `include "ccl_tests.svh"
    `include "ccl_stimulus_mutation_test.svh"
endpackage
