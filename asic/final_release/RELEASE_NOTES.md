# Release Notes — NMAForge V1.9 — Pre-layout ASIC Functional Verification Release

- **Tag**: `nmaforge-v1.9-asic-functional-release`
- **Branch**: `nmaforge_v1.9_asic_gls_final_release`
- **Frozen Netlist**: `r17_top_2p5ns_lec_friendly_cg` (`ai_accel_top`, 400 MHz / `2.5 ns`, 28nm MVT, `ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, 512 KiB SPAD)

## Highlights
- **Unlimited 300/300 Functional GLS without SDF Annotation**: Verified all 5 gates (Gate 1–5) across 300 unique `(test, seed)` runs (`1,380` transactions) with **300/300** RTL-vs-GLS differential equivalence against frozen `7bad77d1` RTL (`0` mismatches), `0` X/Z violations, `0` AXI protocol violations, and `0` ICG glitches across all 6 enabled compute engines (`7` ICG probes).
- **Checker Self-Test Qualification**: `7/7` Error Injection self-tests (`checker_selftest.py`) prove every critical checker catches injected faults.
- **Consolidated 8-Domain Evidence**: Unified Full-NPU vs Module-level evidence in [VERIFICATION_SUMMARY.md](file:///home/ray/workspace/NMAForge/asic/final_release/VERIFICATION_SUMMARY.md) and [V1.9_RELEASE_AUDIT_REPORT.md](file:///home/ray/workspace/NMAForge/asic/final_release/V1.9_RELEASE_AUDIT_REPORT.md).

## Reproducible Commands
```sh
# 1. Model completeness & netlist SHA256 audit
/usr/bin/python3 asic/gls/scripts/check_models.py --stage

# 2. Compile exact 7bad77d1 RTL reference and r17 functional GLS
asic/gls/scripts/compile.sh --mode rtl
asic/gls/scripts/compile.sh --mode func

# 3. Full 300-run 5-gate regression with unlimited RTL differential comparison
/usr/bin/python3 asic/gls/scripts/regression.py --profile full300 --jobs 8 --compare-rtl --rtl-max-per-test 0

# 4. Negative Checker Error-Injection Self-Test (7 scenarios)
/usr/bin/python3 asic/gls/scripts/checker_selftest.py

# 5. Legacy single-smoke compatibility check
NMA_PERIOD_NS=2.5 asic/run.sh gls r17_top_2p5ns_lec_friendly_cg
```

## Known Scope
This is a **Pre-layout ASIC Functional Verification Release** (not Full ASIC Sign-off or Tape-out Ready). Post-CTS hold/removal closure, full-NPU DFT scan insertion, foundry LVT timing models, Timing SDF GLS, and APR remain deferred.
