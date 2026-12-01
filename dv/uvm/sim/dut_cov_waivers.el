// NMAForge auditable DUT-only coverage exclusion file (URG -elfile -excl_strict).
// Policy: mirrors dv/spyglass/a8_lint_waivers.swl — every exclusion must
// reference an explicit DUT instance and be backed by a VC Formal proof or
// architectural/SPEC justification with owner and review date.
// Loaded with -excl_strict so covered items can never be silently waived.

INSTANCE: tb_ai_accel_uvm.dut.compute_cluster_u.tensor_matrix_u
ANNOTATION: "Proven unreachable by VC Formal ap_idle_does_not_enter_error_drain (dv/block/compute/matrix/formal/run_fsm_guards.tcl, owner: RTL/DV, 2026-11-30)"
Fsm state_r "ST_IDLE->ST_ERROR_DRAIN"
ANNOTATION: "Proven unreachable by VC Formal ap_error_does_not_reenter_error_drain (dv/block/compute/matrix/formal/run_fsm_guards.tcl, owner: RTL/DV, 2026-11-30)"
Fsm state_r "ST_ERROR->ST_ERROR_DRAIN"
ANNOTATION: "Proven unreachable by VC Formal ap_prefetch_wait_does_not_fall_back_to_a_req (dv/block/compute/matrix/formal/run_fsm_guards.tcl, owner: RTL/DV, 2026-11-30)"
Fsm state_r "ST_PREFETCH_WAIT->ST_A_REQ"
