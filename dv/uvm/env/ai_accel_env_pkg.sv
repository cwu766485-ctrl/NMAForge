package ai_accel_env_pkg;
    import uvm_pkg::*;
    import ai_accel_uvm_types_pkg::*;
    import ai_axil_agent_pkg::*;
    import ai_axi4_agent_pkg::*;
    `include "uvm_macros.svh"

    `include "ral/ai_axil_reg_adapter.svh"
    `include "ral/ai_accel_reg_block.svh"
    `include "ai_reset_fault_agent.svh"
    `include "ai_accel_virtual_sequencer.svh"
    `include "model/ai_accel_reference_model.svh"
    `include "scoreboard/ai_accel_scoreboard.svh"
    `include "monitor/ai_compute_cluster_monitor.svh"
    `include "scoreboard/ai_axi4_ledger.svh"
    `include "scoreboard/ai_compute_cluster_scoreboard.svh"
    `include "coverage/ai_axil_coverage.svh"
    `include "coverage/ai_axi4_coverage.svh"
    `include "coverage/ai_mixed_precision_e2e_coverage.svh"
    `include "coverage/ai_compute_cluster_coverage.svh"
    `include "coverage/ai_system_stress_coverage.svh"
    `include "ai_accel_env.svh"
endpackage
