# Changelog

All notable releases of **NMAForge** are documented in this file.

---

## [V1.10] — `nmaforge-v1.10-frontend-final` (2026-12-18)
**NMAForge V1.10 — ASIC Front-End Final Release** (`nmaforge_v1.10_final_release` / `nmaforge_vfinal_release`)

### Added & Changed
- **RTL Baseline Unification**: Reconciled the 5-file RTL delta from V1.9 HEAD directly to frozen synthesis commit `7bad77d1` (`rtl_sha256 = dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`), plus reviewed SpyGlass SiLU `W287b` waiver.
- **Repository Completeness & Leak Audit**: Committed dual-profile build config (`config/`), DFT/ATPG PoC (`asic/dft/`), hierarchical PPA scripts (`asic/sta/pt_cluster_ppa.tcl`, `asic/power/extract_cluster_ppa.py`), DV profile targets, `workloads/README.md`, `scripts/README.md`, and automated auditor `scripts/audit_v110_release.py`.
- **Architecture & Verification Closure Suite**:
  - [docs/architecture/COMPUTE_CLUSTER.md](docs/architecture/COMPUTE_CLUSTER.md) — standalone 6-engine microarchitecture & 28 nm PPA reference.
  - [docs/verification/TRACEABILITY_MATRIX.md](docs/verification/TRACEABILITY_MATRIX.md) — Requirement → Feature → Testpoint → Checker traceability.
  - [docs/verification/COVERAGE_REPORT.md](docs/verification/COVERAGE_REPORT.md) — unified code/functional coverage, hole classification, and explicit `R02` disposition.
  - [docs/verification/WAIVER_REGISTER.md](docs/verification/WAIVER_REGISTER.md) — active waivers (`W01`–`W05`) and deferred release register (`R01`–`R08`).
  - [docs/verification/VERIFICATION_SUMMARY.md](docs/verification/VERIFICATION_SUMMARY.md) & [docs/asic/PPA_SUMMARY.md](docs/asic/PPA_SUMMARY.md).
  - [docs/release/REPRODUCIBILITY.md](docs/release/REPRODUCIBILITY.md), [docs/release/FINAL_RELEASE_MANIFEST.yaml](docs/release/FINAL_RELEASE_MANIFEST.yaml), [docs/release/RELEASE_NOTES.md](docs/release/RELEASE_NOTES.md).

### Re-Verified on Unified `7bad77d1` RTL
- `ai_smoke` PASS, `ai_profile_asic_check` PASS (`cap2=0x7ff`), `ai_run` (20 cases, seed `12345`) PASS
- Compute Cluster UVM (`asic_product`): `8/8` PASS
- DMA Block UVM (`32-beat` `asic_product`): `11/11` PASS
- Control Block UVM: `9/9` PASS
- GLS model completeness & netlist SHA256 audit: `369` leaf types / `583,392` instances / `0` missing

---

## [V1.9] — `nmaforge-v1.9-asic-functional-release` (2026-12-17)
- Pre-layout ASIC Functional Verification Release on frozen `r17_top_2p5ns_lec_friendly_cg` netlist (`38622ac4`).
- Unlimited `300/300` Functional GLS without SDF Annotation (`1,380` RTL-vs-GLS diff transactions, `0` mismatches) and `7/7` Checker Error-Injection Self-Test PASS.
- Compute Cluster UVM `int7`/`int8` coverage closure (`128/128`, `99.40%` reviewed line coverage) on `nmaforge-v1.9-ccl-cov`.

## [V1.8] — `nmaforge-v1.8-asic-lec-power` (2026-12-17)
- LEC-friendly DC synthesis (`r17` CG vs fair `r17` Base), 5-corner PrimeTime STA (`1.0x`/`1.1x` `0` setup violations, `2,085/2,085` ICG `EN` Met), hierarchical Formality LEC (`95/96` + Top `SUCCEEDED`), PrimePower SAIF (`decode` `-68.3%`, `qdma` `-86.0%`), R24 smoke GLS, and R25 `ai_int8_compute_core` `99.19%` ATPG PoC.

## [V1.7.2] — `nmaforge-v1.7.2-400mhz` (2026-12-09)
- 400 MHz (`2.5 ns`) timing closure, standalone Compute Cluster UVM (`112/112`, `4/4` covergroups `100%`), and CCL-BUG-F1..F7 fixes.

## [V1.7 / V1.7.1] — `main` (2026-12-04 – 2026-12-06)
- Top-level UVM platform, SpyGlass `lint_rtl`/`cdc_verify_struct`/`rdc_verify_struct` clean, and 250 MHz (`4.0 ns`) pre-layout baseline.
