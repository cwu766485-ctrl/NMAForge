// UVM package of the stand-alone compute-cluster bench.
package ccl_pkg;
    import uvm_pkg::*;
    import ai_accel_uvm_types_pkg::*;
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

    // shared golden models of the full-chip environment
    `include "model/ai_accel_reference_model.svh"
    `include "model/ai_golden_model_registry.svh"

    `include "ccl_launch_item.svh"
    `include "ccl_launch_agent.svh"
    `include "ccl_scoreboard.svh"
    `include "ccl_coverage.svh"
    `include "ccl_env.svh"
    `include "ccl_sequences.svh"
    `include "ccl_tests.svh"
endpackage
