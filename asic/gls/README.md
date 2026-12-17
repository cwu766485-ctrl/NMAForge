# `asic/gls/` — V1.9 Gate-Level Simulation Framework

Full-chip Gate-Level Simulation (GLS) verification framework for `ai_accel_top` against the frozen `r17_top_2p5ns_lec_friendly_cg` 400 MHz (`2.5 ns`) MVT netlist (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, 2,085 ICGs, 38 SRAM macros).

## Directory Structure

- `config/` — `release_manifest.yaml`, `cell_model_mapping.csv`, `waiver_list.yaml`
- `netlist/` — Local gitignored symlink `npu_mapped.v` (staged by `check_models.py --stage`)
- `models/{stdcell,lvt_compat,sram}/` — Local gitignored symlinks to PDK/SRAM Verilog models
- `sdf/` — Local gitignored directory for optional post-CTS SDF files
- `filelists/` — `functional.f` (zero-delay GLS), `timing.f` (SDF timing GLS), `rtl_ref.f` (frozen RTL reference)
- `tb/` — `gls_top.sv` (testbench harness + bit-exact golden models) and `gls_bind.sv` (post-reset X/Z, AXI protocol, and 6-engine ICG monitors)
- `tests/` — Five-gate verification suite:
  - `smoke/` (Gate 1: reset, CSR, SPAD, DMA, X/Z, SRAM partial-byte init)
  - `compute/` (Gate 2: all 6 physical compute engines)
  - `integration/` (Gate 3: 6-engine ICG lifecycle; Gate 4: DMA backpressure, bank conflict, mid-compute reset, Tiny GPT-2 & Vision subgraphs)
  - `random/` (Gate 5: constrained-random mixed-op & fault/reset recovery)
- `scripts/` — `check_models.py`, `compile.sh`, `run.sh`, `compare_trace.py`, `regression.py`
- `reports/` — Sanitized `model_check_summary.json`, `gls_regression_summary.json`, `V1.9_GLS_REPORT.md`

## Quick Start

```sh
# 1. Audit leaf cells and stage local netlist/model symlinks
/usr/bin/python3 asic/gls/scripts/check_models.py --stage

# 2. Compile RTL reference and functional GLS binaries
asic/gls/scripts/compile.sh --mode rtl
asic/gls/scripts/compile.sh --mode func

# 3. Run quick 5-gate regression with RTL trace comparison
/usr/bin/python3 asic/gls/scripts/regression.py --profile quick --jobs 8 --compare-rtl

# 4. Run full 300-run 5-gate regression with unlimited RTL differential comparison
/usr/bin/python3 asic/gls/scripts/regression.py --profile full300 --jobs 8 --compare-rtl --rtl-max-per-test 0

# 5. Run negative Checker Error-Injection Self-Test (7 scenarios)
/usr/bin/python3 asic/gls/scripts/checker_selftest.py

# 6. Legacy single-smoke compatibility entry point
NMA_PERIOD_NS=2.5 asic/run.sh gls r17_top_2p5ns_lec_friendly_cg
```

See [V1.9_GLS_REPORT.md](file:///home/ray/workspace/NMAForge/asic/gls/reports/V1.9_GLS_REPORT.md) for the latest 300/300 functional GLS results and SDF timing scope.
