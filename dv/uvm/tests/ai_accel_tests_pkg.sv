package ai_accel_tests_pkg;
    import uvm_pkg::*;
    import ai_accel_uvm_types_pkg::*;
    import ai_axil_agent_pkg::*;
    import ai_axi4_agent_pkg::*;
    import ai_accel_env_pkg::*;
    `include "uvm_macros.svh"

    `include "sequences/ai_version_smoke_seq.svh"
    `include "sequences/ai_ral_sanity_seq.svh"
    `include "sequences/ai_p0_vseq_reactive_seq.svh"
    `include "sequences/ai_p1_system_stress_seq.svh"
    `include "sequences/workload/ai_workload_graph_gen.svh"
    `include "sequences/ai_crv_workload_seq.svh"
    `include "sequences/ai_fp16_ddr_e2e_seq.svh"
    `include "sequences/ai_external_macro_ddr_e2e_seq.svh"
    `include "sequences/ai_compute_cluster_spad_map.svh"
    `include "sequences/ai_compute_cluster_e2e_seq.svh"
    `include "base/ai_base_test.svh"
    `include "smoke/ai_version_smoke_test.svh"
    `include "smoke/ai_ral_sanity_test.svh"
    `include "e2e/ai_p0_vseq_reactive_test.svh"
    `include "e2e/ai_p1_system_stress_test.svh"
    `include "e2e/ai_crv_system_test.svh"
    `include "e2e/ai_fp16_ddr_e2e_test.svh"
    `include "e2e/ai_external_macro_ddr_e2e_test.svh"
    `include "e2e/ai_compute_cluster_e2e_test.svh"
endpackage
