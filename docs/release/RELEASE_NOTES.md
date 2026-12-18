# Release Notes — NMAForge V1.10 — ASIC Front-End Final Release

- **Release Tag**: `nmaforge-v1.10-frontend-final`
- **Release Branch / Stable Branch**: `nmaforge_v1.10_final_release` / `nmaforge_vfinal_release`
- **Unified RTL Baseline**: `7bad77d1` (SHA256 `dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`)
- **Frozen Netlist**: `r17_top_2p5ns_lec_friendly_cg` (`ai_accel_top`, `400 MHz / 2.5 ns`, `28 nm MVT`, `asic_product`)

## Highlights
1. **RTL Baseline Unification**: Reconciled the 5-file RTL delta from V1.9 HEAD directly to `7bad77d1` (`dc492e3c...`), so the repository HEAD RTL, the frozen `r17` netlist, and the `300/300` RTL-vs-GLS differential reference are 100% byte-for-byte identical.
2. **Repository Completeness & Leak Audit**: Audited and committed the dual-profile build config (`config/`), DFT PoC (`asic/dft/`), hierarchical PPA scripts (`asic/sta/pt_cluster_ppa.tcl`, `asic/power/extract_cluster_ppa.py`), and DV profile targets, with zero foundry/PDK cell names or host paths (`scripts/audit_v110_release.py`).
3. **DSM-Style Verification & Waiver Closure**: Added end-to-end [TRACEABILITY_MATRIX.md](../verification/TRACEABILITY_MATRIX.md), [COVERAGE_REPORT.md](../verification/COVERAGE_REPORT.md) (including explicit `R02` disposition), and [WAIVER_REGISTER.md](../verification/WAIVER_REGISTER.md) (`R01`–`R08`).
4. **Standalone Compute Cluster Reference**: Added [COMPUTE_CLUSTER.md](../architecture/COMPUTE_CLUSTER.md) covering all 6 active engines, SPAD arbitration, fault/priority contracts, and 28 nm hierarchical PPA.

## Re-Verified Commands on Unified `7bad77d1` RTL
- `python3 scripts/audit_v110_release.py` -> `NMA_V110_RELEASE_AUDIT_PASS`
- `make -C dv/subsystem/top_smoke/sim ai_smoke ai_profile_asic_check` -> `TEST PASS`, `AI_NO_CNM_PASS cap2=0x7ff vdot=ERR_OP gemv=ERR_OP`
- `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` -> `TEST PASS`
- `make -C dv/subsystem/compute_cluster/sim profile_regress PROFILE=asic_product` -> `CCL_PROFILE_REGRESS_PASS ... tests=8`
- `make -C dv/block/dma/sim uvm_regress_32beat` -> `DMA_32BEAT_REGRESS_PASS ... tests=11`
- `make -C dv/block/control/sim uvm_regress` -> `9/9 PASS`
- `python3 asic/gls/scripts/check_models.py --stage` -> `NMA_GLS_MODEL_CHECK status=PASS sha_match=True leaf_types=369 leaf_insts=583392 missing=0`
- `asic/gls/scripts/compile.sh --mode rtl && asic/gls/scripts/compile.sh --mode func && python3 asic/gls/scripts/regression.py --profile full300 --jobs 8 --compare-rtl --rtl-max-per-test 0` -> `300/300 PASS` (`1,380` transactions, `0` RTL-vs-GLS mismatches against `HEAD`)
- `python3 asic/gls/scripts/checker_selftest.py` -> `7/7 PASS`
- Clean single-branch clone reproducibility (`git clone --branch nmaforge_v1.10_final_release --single-branch`): `6/6` entry points (`audit_v110_release.py`, `ai_smoke`, `ai_profile_asic_check`, CCL `asic_product` `8/8`, DMA 32-beat `11/11`, Control `9/9`) PASS.

## Scope Boundary
This is a **Pre-Layout ASIC Front-End Final Release** (not tape-out ready). Items `R01`–`R08` in [WAIVER_REGISTER.md](../verification/WAIVER_REGISTER.md) remain explicitly open/deferred.
