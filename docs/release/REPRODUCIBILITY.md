# NMAForge V1.10 Reproducibility Guide

This guide explains how to reproduce all V1.10 verification, build-profile, and ASIC front-end checks from a clean clone of `nmaforge_v1.10_final_release` (or `nmaforge-v1.10-frontend-final`).

---

## 1. Prerequisites

- **OS / Shell**: Linux (`bash`), Git, GNU Make
- **Python**: Python 3.12 (see [PYTHON_ENVIRONMENT.md](../PYTHON_ENVIRONMENT.md) and `requirements-python312.txt`)
- **EDA Tools (for simulation & ASIC flows)**:
  - Synopsys VCS (`V-2023.12-SP1_Full64`) + UVM 1.2
  - Synopsys SpyGlass (`V-2023.12-SP1`) for lint/CDC/RDC
  - Synopsys Design Compiler (`V-2023.12-SP1`), PrimeTime / PrimePower (`V-2023.12-SP2`), Formality (`V-2023.12-SP3`), TestMAX (`V-2023.12-SP5`)
- **Private Collateral (outside public repository)**:
  - Foundry PDK standard-cell & SRAM macro libraries + `asic/private/env.sh` (see [asic/README.md](../../asic/README.md)).

---

## 2. Clean-Clone Release Integrity Audit (No EDA License Required)

Verify RTL SHA256 (`dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`), `asic_product` build config, 5-filelist synchronization, deliverables, and zero foundry/private leaks:

```sh
python3 scripts/audit_v110_release.py
```

Regenerate build headers (`config/generated/`) for `asic_product`:

```sh
python3 config/scripts/generate_build_config.py --profile asic_product
```

---

## 3. RTL Simulation & UVM Regressions (VCS)

```sh
# 1. Top-level smoke, asic_product profile check, and 20-case seeded random regression
make -C dv/subsystem/top_smoke/sim ai_smoke
make -C dv/subsystem/top_smoke/sim ai_profile_asic_check
make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345

# 2. Compute Cluster UVM (asic_product: ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0, 8 tests)
make -C dv/subsystem/compute_cluster/sim profile_regress PROFILE=asic_product

# 3. DMA Block UVM (asic_product 32-beat bursts: 11 tests)
make -C dv/block/dma/sim uvm_regress_32beat

# 4. Control Block UVM (9 tests)
make -C dv/block/control/sim uvm_regress
```

---

## 4. SpyGlass Lint / CDC / RDC

```sh
cd dv/spyglass && ./run_spyglass_a8.sh all
```

---

## 5. ASIC Synthesis, STA, LEC, Power, GLS & DFT (Requires `asic/private/env.sh`)

```sh
# Synthesis & 5-corner STA (400 MHz / 2.5 ns, 28nm MVT, asic_product)
NMA_PERIOD_NS=2.5 NMA_DC_PERIOD_NS=2.1 NMA_DC_CORNER=SSM40 NMA_VT=MVT \
  NMA_CLOCK_GATING=1 NMA_COMPILE_OPTS="-no_autoungroup -no_boundary_optimization" \
  asic/run.sh compile r17_top_2p5ns_lec_friendly_cg
NMA_PERIOD_NS=2.5 asic/run.sh sta r17_top_2p5ns_lec_friendly_cg
NMA_PERIOD_NS=2.5 asic/run.sh sta_audit r17_top_2p5ns_lec_friendly_cg

# Hierarchical Formality LEC & PrimePower SAIF
asic/run.sh lec_hier r17_top_2p5ns_lec_friendly_cg
asic/power/run_workloads.sh r17_top_2p5ns_lec_friendly_cg

# Functional GLS (300/300 + RTL-vs-GLS diff) & 7/7 Checker Self-Test
python3 asic/gls/scripts/check_models.py --stage
asic/gls/scripts/compile.sh --mode rtl
asic/gls/scripts/compile.sh --mode func
python3 asic/gls/scripts/regression.py --profile full300 --jobs 8 --compare-rtl --rtl-max-per-test 0
python3 asic/gls/scripts/checker_selftest.py

# Module-level DFT/ATPG PoC (ai_int8_compute_core)
asic/dft/run_dft_trial.sh
```
