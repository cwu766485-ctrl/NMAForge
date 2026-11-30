// NMAForge auditable DUT-only coverage exclusion file (URG -elfile).
// Policy: mirrors dv/spyglass/a8_lint_waivers.swl — every exclusion must
// reference an explicit module/instance and be backed by a formal proof or
// architectural/SPEC justification with owner and review date.
//
// Format example:
//   CHECKSUM: "<urg-checksum>"
//   INSTANCE: tb_ai_accel_uvm.dut.compute_cluster_u.tensor_matrix_u
//   ANNOTATION: "Proven unreachable by VC Formal (dv/block/compute/matrix/formal/run_fsm_guards.tcl, owner: RTL/DV, 2026-11-30)"
//   Fsm state_r "ST_IDLE->ST_ERROR_DRAIN"
