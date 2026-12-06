# NMAForge execution frontier

Status: 2026-12-04 · Branch `integration/nmaforge-v1.7` · Configuration and
results: [product baseline](../../PRODUCT_BASELINE.md)

## Current baseline

V1.7 RTL is functionally regressed at the pre-layout RTL level. It is not
coverage-closed, not formally re-proven and not synthesized.

## Next action

Prepare the V1.7 ASIC synthesis and PrimeTime STA run. The prerequisites are
listed in section 9 of the product baseline. In order:

1. Fix or disposition the open lint item in `rtl/compute/kv/ai_kv_cache_engine.v`
   so that `run_spyglass_a8.sh lint` exits 0.
2. Confirm the configuration to synthesize (CNM enabled is the product default).
3. Provide the SRAM wrapper, SDC and full-top script in the private overlay, then
   run the comparison plan in
   [PRE_SYNTHESIS_DECISIONS.md](../../verification/PRE_SYNTHESIS_DECISIONS.md).

## Open verification work

- DUT code coverage and the functional groups below 100%.
- VC Formal on every block whose RTL changed in V1.7, including the Matrix proofs
  behind the FSM coverage exclusions.
- FP block suite on V1.7, and the dual-clock CDC/RDC flow if that path continues.

## Definition of done

A step is complete when its command, commit, tool version and result are recorded
in [the update log](../../project_update_log.md) and the product baseline is
updated.

## Earlier records

[Frontier history to 2026-11-26](../archive/EXECUTION_FRONTIER_HISTORY.md) ·
[branch archive](../archive/BRANCH_ARCHIVE_2026-11-25.md) ·
[FP extension history](../archive/FP_EXTENSION_HISTORY.md)
