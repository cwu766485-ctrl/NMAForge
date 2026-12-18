# NMAForge V1.11 Software-Driven Verification Report (Phases 2–4)

- **Branch**: `nmaforge_v1.11_fpga_prototyping_software_validation`
- **DUT**: `ai_accel_top` (`A10`, `VERSION = 0x1000_000a`, `ABI v7.4`, `512 KiB` 4-bank SPAD, `ENABLE_CNM = 1`)
- **Tool**: Synopsys VCS `V-2023.12-SP1_Full64` + URG + UVM 1.2 + DPI-C (`gcc 8.5.0`)
- **Testbench**: `dv/system/sw_validation/` (C Driver + `nma_hal_dpi.c` -> DPI-C -> UVM `ai_axil_agent` + `ai_accel_env` + `nma_sw_validation_checker` + `nma_sw_validation_coverage`)

---

## 1. Reproducible Commands

```bash
# Host GCC unit tests (Phase 1 & Phase 4 mock)
make -C sw test

# Phase 2 DPI-C + UVM smoke
make -C dv/system/sw_validation/sim sw_val_smoke

# Phase 3 300-run software-driven regression with DUT + functional coverage
python3 dv/system/sw_validation/scripts/run_sw_regress.py \
    --jobs 8 --cov --out /tmp/nmaforge_v111_sw_regress

# Phase 4 end-to-end Operator Library & Runtime on real RTL
make -C dv/system/sw_validation/sim sw_val_phase4_ops
```

---

## 2. Phase 3 — 300-Run Software-Driven Verification Results

All **300/300** runs passed in **50.0s** (`--jobs 8 --cov`) with **0 UVM_WARNING / UVM_ERROR / UVM_FATAL** across all logs.

| Gate | Scope | Type | Pass / Total |
|---|---|---|---:|
| Gate 1 | Init, probe, CSR RW/RO/unmapped/align SLVERR, busy-lock, IRQ W1C, perf, direct mode, hard reset | Directed | **15 / 15** |
| Gate 2 | DMA 1D/2D/narrow/32-beat/4KiB-boundary, 64-bit ext addr, gather, queued `0x60` + INT4 expand, 4-bank SPAD, `R0..R3` protection, AXI backpressure & OoO | Directed | **25 / 25** |
| Gate 3 | All compute engines (`0x10..0x17`, `0x20/0x21`, `0x30/0x31/0x52`, `0x32..0x39` incl. LUT & round-nearest & Tile-A, `0x43/0x44`, `0x50/0x51`) + Macro (`0x40` SPAD & external DDR) vs C Golden | Directed | **30 / 30** |
| Gate 4 | Illegal opcode/version/dims/align/FP/QDMA, `ERR_EMPTY`, CPLQ full, `ERR_PROT`, DMA Rd/Wr SLVERR (first & last beat), `ERR_WATCHDOG`, `ERR_ABORT`, dependency-stall abort + `nma_recover()` | Directed | **20 / 20** |
| Gate 5 | Seeded random descriptors & operators across all precisions/shapes/shifts/acts, SPAD vs DDR CMDQ | Random | **90 / 90** |
| Gate 6 | Seeded random multi-task DAGs: 4 concurrent engines + QDMA `0x60` overlap, `CMD_CTRL[1]=0/1`, ring wrap, live `CMD_TAIL` append, AXI4 jitter/stalls/OoO | Random | **70 / 70** |
| Gate 7 | Seeded random lifecycle/reset/fault loops: HW `aresetn` mid-compute, SW abort, random illegal desc, AXI SLVERR, stop/restart + `nma_recover()` | Random | **50 / 50** |
| **Total** | **90 Directed (30%) + 210 Random (70%)** | **Mixed** | **300 / 300** |

### Aggregated Transaction & Fault Telemetry (300 Runs)
- **AXI-Lite transactions**: `46,656`
- **AXI4 transactions**: `5,575`
- **Command launches**: `961`
- **Completions retired**: `988` (including `45` error completions)
- **Hardware/reset cycles**: `310`

---

## 3. SW/HW Interaction Findings Resolved During Phase 3

1. **SPAD Bank-0 Polling Conflict (`nma_wait` / `nma_wait_all`)**: Polling SPAD-resident `CPLQ` (`0x2000`) via AXI-Lite while a subsequent queued command accesses SPAD bank 0 triggers `host_conflict` -> `SLVERR` in `ai_scratchpad.v`. Fixed in `sw/driver/nma_driver.c` by checking `STATUS.busy == 0 || QUEUE_STATUS.cpl_full` before reading SPAD `CPLQ`.
2. **Live `CMD_TAIL` Append Placement**: Live `CMD_TAIL` append while busy must use external DDR CMDQ (`CMD_CTRL[0]=1`) so host descriptor writes do not collide with active SPAD engine/DMA traffic.
3. **Scalar `0x11` GEMV Operand Ordering**: `ai_int8_compute_core.v` treats `src0` as the vector and `src1` as the `[M, K]` matrix (advancing `src1` by `k_vector_bytes` per row).
4. **DMA Gather Index Table**: `ai_axi128_dma.v` expects absolute 32-bit external byte addresses in the SPAD gather index table rather than relative offsets.
5. **CNM Disabled (`ENABLE_CNM=0`)**: Verified in `sw/tests/test_driver_mock.c` (`has_cnm=0`, `0x20` -> `NMA_HW_ERR_OP`, `0x10` passes). Note: `dv/uvm/tb/ai_accel_whitebox_bind.sv` binds `g_cnm` unconditionally, so `ENABLE_CNM=0` RTL runs require a non-whitebox bind.

---

## 4. Merged URG Coverage Audit (300-Run Regression)

### DUT-Only Code Coverage (`tb_ai_accel_uvm`, filtered with `dut_only_cov.hier`)
| Metric | Score |
|---|---:|
| Line | **79.91%** |
| Condition | **66.83%** |
| Toggle | **59.38%** |
| FSM | **30.18%** |
| Branch | **71.22%** |

### Functional Coverage Summary (`urg_merged/groups.txt`)
- `nma_sw_validation_coverage::sw_val_cg`: **74.97%** (`cp_dtype`: 100%, `cp_engine`: 100%, `cp_dma_active`: 100%, `cp_reset`: 100%, `cp_bp`: 100%, `cp_opcode`: 89.66%, `cp_error_code`: 72.73%, `cp_qdepth`: 75.00%, `cp_exec_state`: 50.00%).
- `ai_platform_coverage`: `csr_irq_cg` **100%**, `dma_cg` **100%**, `tensor_shape_cg` **100%**, `queue_cg` **100%**, `spad_cg` **100%**, `numeric_cg` **100%**, `axi_protocol_cg` **86.11%**, `descriptor_cg` **75.00%**, `reset_cg` **75.00%**, `fault_cg` **75.00%**, `dispatch_cg` **66.67%**, `performance_cg` **50.00%**.
- **Uncovered Bins Disposition**:
  - `cp_opcode`: `0x41` (MHA macro), `0x42` (FFN macro), `0x53` (research fused tile-A) — `0x40` macro exercised both SPAD & DDR child lists; Phase 4 implements Attention & FFN directly via multi-op DAGs.
  - `cp_error_code`: `ERR_OP` (requires `ENABLE_CNM=0` without whitebox `g_cnm` bind), `ERR_FETCH` (requires AXI error during external CMDQ fetch), `ERR_DEPENDENCY` (requires 65,535-cycle stall, which exceeds `ai_accel_sva.sv`'s 2,000-cycle doorbell watchdog).


## 5. Phase 4 Runtime & Operator Library Verification (Host + Real RTL)

### 5.1 Host Mock Suite (`make -C sw test`)
- Compiler: `gcc -std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Wshadow -Wconversion` (0 warnings).
- Targets verified: `test_driver_mock`, `example_basic_gemm`, `test_runtime_operators`, `nma_hal_xilinx.o`.
- Coverage: SPAD arena reservation (`CMDQ` + `CPLQ`), 4x4 tiled layout packers, multi-op DAG event builder, tiled GEMM (>16x16), P0/P1/P2 operators, and `NMA_POLICY_HW_OR_CPU_FALLBACK` routing.

### 5.2 Real-RTL DPI-C + UVM Verification (`sw_val_phase4_ops`)
- Command: `VCS_HOME=/opt/Synopsys/vcs/V-2023.12-SP1 make -C dv/system/sw_validation/sim sw_val_phase4_ops`
- Result: **PASS** (`[SW_VAL_PHASE4_OPS_PASS] hw_ops=50 tiles=26 fallback=1`, `[SW_VAL_PASS] test=phase4_ops case=0 seed=20261218`).
- UVM & Scoreboard Summary: `launches=57`, `completions=57`, `err_cpls=0`, `mismatches=0`, `UVM_WARNING=0`, `UVM_ERROR=0`, `UVM_FATAL=0`.
- Operators bit-exact verified against `sw/golden/nma_golden.c`:
  - **P0**: `nma_op_int8_gemm` (8x8x8 and tiled 20x20x20), `nma_op_int8_gemv`, `nma_op_int8_vdot`, `nma_op_fp16_dot`, `nma_op_bf16_dot`
  - **P1**: `nma_op_conv3x3`, `nma_op_dwconv3x3`, `nma_op_sfu_softmax`, `nma_op_sfu_causal_softmax`, `nma_op_sfu_rmsnorm`, `nma_op_sfu_layernorm`, `nma_op_sfu_residual`, `nma_op_sfu_gelu`, `nma_op_sfu_silu`, `nma_op_sfu_requant`, `nma_op_kv_write`, `nma_op_kv_read`
  - **P2**: `nma_op_attention`, `nma_op_ffn`
  - **Fallback**: Unaligned 5x5x5 GEMM under `NMA_POLICY_HW_OR_CPU_FALLBACK` (`cpu_fallback_ops=1`)


## 6. Phase 6 & 7 Real-RTL Verification (`sw_val_phase6_models`)

- Host Mock (`make -C sw test`):
  - `test_cpu_baseline_equivalence`: 4x4 blocked `nma_cpu_gemm_i8` / `nma_cpu_gemv_i8` bit-exact vs `nma_golden_*`.
  - Full-scale **Tiny GPT-2** (`L=4, d_model=64, n_heads=4, d_ff=256, seq_len=16, vocab=256`): `max_abs_err=0`, `top1_match=1`, `hw_ops=95.2%`, `hw_macs=100.0%`, `cpu_fallback_ops=0`.
  - Full-scale **Tiny ViT** (`16x16, patch=4, L=4, d_model=64, n_heads=4, d_ff=256, classes=16`): `max_abs_err=0`, `top1_match=1`, `hw_ops=95.0%`, `hw_macs=100.0%`, `cpu_fallback_ops=0`.
- Real-RTL DPI-C + UVM (`VCS_HOME=/opt/Synopsys/vcs/V-2023.12-SP1 make -C dv/system/sw_validation/sim sw_val_phase6_models`):
  - Result: **PASS** (`[SW_VAL_PHASE6_MODELS_PASS] hw_ops=107 tiles=118 fallback=0`, `launches=119`, `completions=119`, `err_cpls=0`, `mismatches=0`, `UVM_WARNING=0`, `UVM_ERROR=0`, `UVM_FATAL=0`).
  - Verified on real `ai_accel_top` RTL: `GEMM_20x20x20`, `DMA_1024B` (`dma_read_bytes=1024`, `dma_write_bytes=1024`, `285.13 MB/s`), `TinyGPT2_L1_H16_S4` (`max_abs_err=0`, `91.38%` HW ops, `100.00%` HW MACs), `TinyViT_8x8_L1_H16` (`max_abs_err=0`, `89.83%` HW ops, `100.00%` HW MACs).
  - Parsed `NMA_BENCH_CSV` output cleanly with `sw/tools/parse_fpga_bench.py`.
