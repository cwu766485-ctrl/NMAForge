# NMAForge software bring-up

## Transformer descriptor mapper

`tools/cimforge_mapper.py` generates a deterministic ABI-v7.2 descriptor graph,
scratchpad layout, simulation fixture and bit-accurate golden result for the
4-token Transformer micro-workload under `workloads/transformer_micro/`.

```bash
make -C ../dv/subsystem/top_smoke/sim ai_transformer_gen
make -C ../dv/subsystem/top_smoke/sim ai_transformer
```

The chain exercises Q/K/V projection, attention, residual/LayerNorm and FFN
composition. `CIMFORGE_DESC_F_PACK_I8` bridges element-wise INT32 outputs back
to the packed INT8 layout consumed by the matrix engine.

## XCZU15EG status

The current repository provides a reproducible standalone-IP
synthesis/place/route gate in
`fpga/xczu15eg/scripts/synth_ai_accel_ip.tcl`. The older board XSA, BSP,
bitstream and programming scripts are not part of the active tree, so this
README does not claim a clean-clone board deployment flow.

External AXI, DMA, tile and external command-queue addresses are 64-bit in ABI
v7.2. Compute tensor and completion addresses remain 32-bit scratchpad-relative
addresses by design.


## V1.11 Portable C Driver, Runtime & Operator Library

- `include/`: `nma_regs.h`, `nma_hal.h`, `nma_driver.h`, `nma_golden.h`, `nma_runtime.h`, `nma_operators.h` (legacy `cimforge_regs.h` preserved)
- `driver/`: `nma_driver.c` (ABI v7.4 portable driver, SPAD bank-conflict-safe polling)
- `hal/`: `mock/`, `dpi/`, `xilinx/` (`nma_hal_mock`, `nma_hal_dpi`, `nma_hal_xilinx`)
- `runtime/`: `nma_layout.c`, `nma_spad_alloc.c`, `nma_runtime.c` (arena allocator, tensor staging, DAG event scheduler)
- `operators/`: `nma_ops_matrix.c`, `nma_ops_fp.c`, `nma_ops_cnn.c`, `nma_ops_sfu.c`, `nma_ops_kv.c`, `nma_ops_transformer.c` (P0/P1/P2 operators + Attention/FFN + CPU fallback)
- `golden/`: `nma_golden.c` (independent C11 reference models)
- Build & run host tests: `make -C sw test`
- Run DPI-C + UVM Phase 4 RTL verification: `make -C dv/system/sw_validation/sim sw_val_phase4_ops`
- `models/`: `nma_model_tiny_gpt2.c`, `nma_model_tiny_vit.c` (Phase 6 real AI models + independent bit-exact CPU references)
- `benchmark/`: `nma_cpu_baseline.c`, `nma_benchmark.c` (Phase 7 11-metric benchmark suite + optimized CPU baseline)
- `baremetal/nma_v111_fpga_app.c`: unified ZU15EG A53 bare-metal bring-up, models, and benchmark app
- `tools/parse_fpga_bench.py`: parses `NMA_BENCH_CSV` lines from UART/simulation logs into Markdown
- Run Phase 6 & 7 RTL verification: `make -C dv/system/sw_validation/sim sw_val_phase6_models`


### Phase 8 and Phase 9

Run from the repository root:

```bash
make -C dv/system/sw_validation/sim sw_val_phase8
make -C dv/system/sw_validation/sim sw_val_phase9 SW_SEED=20261218
make -C dv/system/sw_validation/sim sw_val_phase9 SW_SEED=20261219
```

The Phase 8 entry exercises 100 directed and 900 seeded randomized software
tests on the ASIC product profile. The original 300-case suite remains
available through `dv/system/sw_validation/scripts/run_sw_regress.py`
(default `feature_full` profile). Each phase entry creates a unique
output directory; override `PHASE_OUT` to retain logs, telemetry and VDBs.

Phase 9 executes the default full-size GPT-2 and ViT models and compares
every layer and final logits. `nma_rt_stats_t.mmio_bytes_in/out` measure
the staged/retrieved payload bytes. Actual DMA read/write byte counts come
from the hardware performance registers. The GEMM HW/CPU MAC counts are
software routing estimates, and the UVM observer independently counts
successful GEMM launch shapes. Driver `wait_ticks` measures elapsed
wait/poll time. See the [Phase 9 report](../docs/verification/V1_11_PHASE9_FULL_MODEL_RTL_REPORT.md)
and [baseline CSV](../docs/benchmark/V1_11_PERFORMANCE_BASELINE.csv).
Host Mock timing and FPGA board timing require their own measurement sources.

### Phase 10 and Phase 11

Initialize the Runtime with `nma_rt_init`, then call `nma_rt_configure` to
select M0 (MMIO), M1 (DMA sequential), M2 (DMA batch), M3 (packed
residency) or M4 (two queued B-load buffers). M1–M4 require a caller-owned
DDR address range and HAL DDR read/write support. Use the same model
`default_cfg`, seed and profile when comparing modes. The FIFO completion
contract returns `NMA_ERR_BUSY` on an out-of-order named wait without
consuming the head; reinitialize the Runtime after device recovery/reset.

```sh
make -C dv/system/sw_validation/sim sw_val_phase10_scan RUNTIME_PROFILE=asic_product
make -C dv/system/sw_validation/sim sw_val_phase10 RUNTIME_PROFILE=asic_product
make -C dv/system/sw_validation/sim sw_val_phase10 RUNTIME_PROFILE=fpga_optimized
```

The runner executes both required guarded seeds and a third execution
seed with per-allocation timed canary accesses disabled. Numerical,
allocation-range, model boundary and UVM checks remain enabled. The
collector `sw/tools/collect_runtime_ablation.py` takes repeated
`--run PROFILE:PATH` arguments, `--baseline` and `--out`. See the
[Runtime optimization report](../docs/verification/V1_11_PHASE10_RUNTIME_OPTIMIZATION.md)
and [performance report](../docs/benchmark/V1_11_PHASE11_PERFORMANCE_REPORT.md)
for measurement domains, raw evidence and scope.
