# NMAForge Unified Build Profiles (`asic_product` vs `feature_full`)

## 1. Configuration Audit (P0)

Before unifying configuration, the repository had parameter divergence across RTL defaults, standalone UVM benches, and ASIC synthesis:

| Parameter | `rtl/` Default (`ai_accel_top.v`) | Standalone CCL UVM (pre-profile) | DMA Block UVM Default | ASIC Signoff (`r17_top_2p5ns_lec_friendly_cg`) |
| --- | --- | --- | --- | --- |
| `ENABLE_CNM` | `1` | `1` | N/A | `0` |
| `ENABLE_MATRIX_B_CACHE` / `ENABLE_GEMM_B_TILE_CACHE` | `1` | `1` | N/A | `0` |
| `DMA_MAX_BURST_BEATS` | `16` | N/A (no DMA top in CCL) | `2` (`MAX_BURST_BEATS`) | `32` |
| `SPAD_WORDS_PER_BANK` | `32768` (512 KiB total across 16 subbanks) | `32768` (byte-addressed 512 KiB BFM) | N/A | `32768` (512 KiB SRAM) |

Key observations:
- `rtl/` default parameters are preserved unchanged for backward compatibility.
- CCL standalone (`dv/subsystem/compute_cluster/`) does not instantiate `ai_axi128_dma`, so DMA 32-beat burst behavior must be verified in `dv/block/dma/` and top-level integration.
- Matrix RTL exposes `ENABLE_GEMM_B_TILE_CACHE` while `ai_accel_top` / `ai_accel_compute_cluster` expose `ENABLE_MATRIX_B_CACHE`; the config generator emits both macros so all flows stay aligned.

## 2. Two Explicit Profiles (P1)

Single source of truth lives under `config/`:
- [config/profiles/asic_product.json](../../config/profiles/asic_product.json) — **Profile A (`asic_product`)**:
  - `ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, `SPAD_WORDS_PER_BANK=32768`, `clock_gating=1`
- [config/profiles/feature_full.json](../../config/profiles/feature_full.json) — **Profile B (`feature_full`)**:
  - `ENABLE_CNM=1`, `ENABLE_MATRIX_B_CACHE=1`, `DMA_MAX_BURST_BEATS=16` (with 16/32 burst sweep), `SPAD_WORDS_PER_BANK=32768`, `clock_gating=1`
- [config/nma_build_config.json](../../config/nma_build_config.json) — Default active profile selection (`asic_product`).
- [config/scripts/generate_build_config.py](../../config/scripts/generate_build_config.py) — Python 3.6+ generator emitting:
  - `config/generated/nma_build_config.svh`
  - `config/generated/nma_build_config.tcl`
  - `config/generated/nma_build_manifest.json`

## 3. Flow Integration (P2)

All existing default targets remain backward-compatible; profiles are selected explicitly via `PROFILE` / `NMA_PROFILE` / `AI_PROFILE`:

- **Compute Cluster UVM (`dv/subsystem/compute_cluster/`)**:
  - [Makefile](../../dv/subsystem/compute_cluster/sim/Makefile) supports `PROFILE=asic_product` and `PROFILE=feature_full`, isolates build directories (`runs/compute_cluster_uvm/build_$(PROFILE)`), and provides `make -C dv/subsystem/compute_cluster/sim profile_regress PROFILE=<profile>`.
  - [tb_ccl_top.sv](../../dv/subsystem/compute_cluster/tb/tb_ccl_top.sv) reads `nma_build_config.svh` when `NMA_USE_BUILD_CONFIG` is defined and prints `CCL_BUILD_CONFIG`.
- **Full-Chip UVM (`dv/uvm/`)**:
  - [Makefile](../../dv/uvm/sim/Makefile) and [tb_ai_accel_uvm.sv](../../dv/uvm/tb/tb_ai_accel_uvm.sv) support `PROFILE=<profile>` via `NMA_USE_BUILD_CONFIG`.
- **Top-Level Smoke (`dv/subsystem/top_smoke/`)**:
  - [Makefile](../../dv/subsystem/top_smoke/sim/Makefile) adds `ai_profile_asic_check` (default `AI_PROFILE=asic_product`) and [tb_ai_accel_smoke.sv](../../dv/subsystem/top_smoke/tb/tb_ai_accel_smoke.sv) consumes `nma_build_config.svh` under `NMA_USE_BUILD_CONFIG`.
- **DMA Block UVM (`dv/block/dma/`)**:
  - [Makefile](../../dv/block/dma/sim/Makefile), [tb_ai_axi128_dma_uvm.sv](../../dv/block/dma/tb/tb_ai_axi128_dma_uvm.sv), and [dma_functional_tests.svh](../../dv/block/dma/tests/dma_functional_tests.svh) preserve default `MAX_BURST_BEATS=2` for `uvm_smoke`/`uvm_regress`, and add `dma_32beat_burst_test` + `uvm_regress_32beat` (`PROFILE=asic_product`, `DMA_MAX_BURST_BEATS=32`).
- **ASIC DC/PT/Formality (`asic/`)**:
  - [run.sh](../../asic/run.sh) defaults `NMA_PROFILE=asic_product`, invokes `generate_build_config.py`, exports `NMA_BUILD_TCL`, and propagates `profile=` + `params=` into `manifest.env` across `compile`, `lec`, `lec_hier`, `sta`, `sta_audit`, `power`, and `gls`.
  - [dc.tcl](../../asic/syn/scripts/dc.tcl) sources `NMA_BUILD_TCL` when provided, keeping `asic/run.sh` backward-compatible.
  - **P6 Re-Synthesis Skipped**: `r17_top_2p5ns_lec_friendly_cg` already matches Profile A (`ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0, DMA_MAX_BURST_BEATS=32, SPAD_WORDS_PER_BANK=32768, clock_gating=1`) 100%, so no redundant DC/Formality re-run is required.

## 4. Verification Evidence (Strictly Separated by Profile)

### Profile A (`asic_product`) — `ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0, DMA_MAX_BURST_BEATS=32, SPAD_WORDS_PER_BANK=32768`

1. **CCL UVM 8-Test Profile Regression (P3)**:
   - Git Commit: `ce1b7af7`
   - Command: `make -C dv/subsystem/compute_cluster/sim profile_regress PROFILE=asic_product`
   - Result: `CCL_PROFILE_REGRESS_PASS commit=ce1b7af7 profile=asic_product ENABLE_CNM=0 ENABLE_MATRIX_B_CACHE=0 tests=8` (`ccl_smoke_test`, `ccl_random_test`, `ccl_opcode_test`, `ccl_mixed_test`, `ccl_config_test`, `ccl_boundary2_test`, `ccl_same_done_test`, `ccl_v181_edge_test` all PASS, 0 UVM errors).
2. **DMA 32-Beat UVM 11-Test Regression (P5)**:
   - Git Commit: `ce1b7af7`
   - Command: `make -C dv/block/dma/sim uvm_regress_32beat`
   - Result: `[DMA_32BEAT_PASS] 32-beat ARLEN/AWLEN=31, 4-KiB split, and backpressure verified` and `DMA_32BEAT_REGRESS_PASS commit=ce1b7af7 profile=asic_product DMA_MAX_BURST_BEATS=32 tests=11` (all 11 tests PASS).
3. **Top-Level Smoke Profile A Check (P5)**:
   - Git Commit: `ce1b7af7`
   - Command: `make -C dv/subsystem/top_smoke/sim ai_profile_asic_check PYTHON=python3`
   - Result: `NMA_BUILD_CONFIG profile=asic_product ENABLE_CNM=0 ENABLE_MATRIX_B_CACHE=0 DMA_MAX_BURST_BEATS=32 SPAD_WORDS_PER_BANK=32768` and `AI_NO_CNM_PASS cap2=0x7ff vdot=ERR_OP gemv=ERR_OP`.

### Profile B (`feature_full`) — `ENABLE_CNM=1, ENABLE_MATRIX_B_CACHE=1, DMA_MAX_BURST_BEATS=16, SPAD_WORDS_PER_BANK=32768`

1. **CCL UVM 8-Test Profile Regression (P4)**:
   - Git Commit: `ce1b7af7`
   - Command: `make -C dv/subsystem/compute_cluster/sim profile_regress PROFILE=feature_full`
   - Result: `CCL_PROFILE_REGRESS_PASS commit=ce1b7af7 profile=feature_full ENABLE_CNM=1 ENABLE_MATRIX_B_CACHE=1 tests=8` (all 8 tests PASS, 0 UVM errors).

### Default Backward Compatibility

1. **DMA Default UVM Smoke (`MAX_BURST_BEATS=2`)**:
   - Command: `make -C dv/block/dma/sim uvm_smoke`
   - Result: `DMA_UVM_CONFIG MAX_BURST_BEATS=2`, `[SB_PASS] DDR-to-SPAD scoreboard matched 32 words`, 0 UVM errors.
