package nma_sw_validation_tests_pkg;
    import uvm_pkg::*;
    import ai_accel_uvm_types_pkg::*;
    import ai_axil_agent_pkg::*;
    import ai_axi4_agent_pkg::*;
    import ai_accel_env_pkg::*;
    import nma_sw_dpi_pkg::*;
    `include "uvm_macros.svh"

    `include "checkers/nma_sw_validation_checker.svh"
    `include "coverage/nma_sw_validation_coverage.svh"
    `include "env/nma_sw_validation_env.svh"
    `include "sequences/nma_sw_dpi_vseq.svh"
    `include "tests/nma_sw_validation_test.svh"
endpackage
