# V1.11 Phase 9 — Full-scale model RTL validation

Date: 2026-12-18. RTL simulation with Synopsys VCS V-2023.12-SP1,
DPI-C and UVM 1.2. ASIC product profile (512 KiB SPAD, CNM disabled,
Matrix B cache disabled, DMA burst 32). The test uses the portable MMIO
runtime and the `default_cfg` constructors, with HW-only operator policy.

| Model | Full configuration | Seed 20261218 | Seed 20261219 |
|---|---|---|---|
| Tiny GPT-2 | L4, H64, 4 heads, FFN256, S16, V256 | PASS | PASS |
| Tiny ViT | 16x16, patch 4, 4 input channels, L4, H64, 4 heads, FFN256, C16 | PASS | PASS |

The first seed executed both full models, followed by the second seed
with different weights and input data. The original short smoke assertion
failed on both full models before their first complete run. The existing
`AI_REPRESENTATIVE_LONG_TASK` bound (200,000 cycles per command) was used
for the full models, matching the runtime timeout. C comparisons,
descriptor, memory, tensor and AXI checkers remained active. Both first
and second seed runs passed. The first seed was repeated with enhanced
arena and timing instrumentation for the baseline CSV.

## Numeric and lifetime checks

- Each layer's complete 16x64 INT32 residual output is compared element by
  element with the independent CPU path (4,096 elements per model across
  four layers). Final GPT-2 logits compare all 4,096 elements; ViT compares
  all 16 classes. All comparisons passed for both seeds.
- The independent UVM descriptor predictor verifies launches and the
  compute scoreboard checks intermediate operator results and tensors,
  including GEMM for Q/K/V, attention, projection, FFN and heads, plus
  softmax, requant, GELU, residual and LayerNorm. No Golden skips or
  mismatches in either model's baseline run.
- GPT-2's original cache reservation was `dm*2+64` bytes (192 for H64).
  Its layer-indexed token stride is 64 bytes. The fourth layer touches
  offsets 192–255. The reservation is now `dm*n_layers` (256 bytes),
  plus 16-byte guards on each side. Every layer performs a KV write/read
  and checks the returned 64 bytes, both boundary canaries and the
  post-operation allocation cursor. This is the existing layer-indexed
  key-vector round-trip workload; full autoregressive multi-token
  persistent K/V storage is outside this model.
- The validation test reserves a SPAD end canary, checks MMIO staging and
  retrieval against the active arena, checks the cursor at every layer
  boundary and at model return, and checks that the SPAD end canary
  survives. UVM independently checks returned SPAD words and tensor
  writes. The arena is a bump allocator with nested mark/release; the
  checks cover the live arena and model boundaries. Per-allocation
  hardware protection regions remain outside this check.

## Baseline, seed 20261218

| Measured quantity | GPT-2 | ViT |
|---|---:|---:|
| Software MMIO reads | 181,854 | 177,184 |
| Software MMIO writes | 249,009 | 243,238 |
| UVM AXI-Lite events (whole test including init, perf reads, guard check) | 430,904 | 420,463 |
| Payload DMA read/write bytes (hardware counter) | 0 / 0 | 0 / 0 |
| UVM AXI4 channel events | 0 | 0 |
| CPU wait cycles inside driver wait/poll | 586,179 | 569,700 |
| Explicit polling delay cycles (included in wait cycles) | 137,224 | 133,496 |
| Matrix busy cycles (hardware) | 224,064 | 212,216 |
| Matrix MAC-active cycles (hardware) | 13,824 | 13,120 |
| Total model validation cycles (DPI clock) | 2,937,105 | 2,865,892 |
| Useful GEMM MACs (software shape/routing) | 3,538,944 | 3,343,360 |
| Issued GEMM MACs including padding (software) | 3,538,944 | 3,346,432 |
| Independently observed successfully completed GEMM shape MACs (UVM) | 3,538,944 | 3,346,432 |
| GEMM launches/retirements (UVM) | 864 / 864 | 820 / 820 |
| All command launches/retirements (UVM) | 1,461 / 1,461 | 1,410 / 1,410 |
| Independent Golden result checks | 1,461 | 1,410 |
| Checked tensor words | 270,720 | 259,344 |
| SPAD absolute peak allocator cursor (bytes) | 21,280 | 20,992 |
| Simulation CPU time (seconds) | 201.090 | 194.480 |

Source: [performance baseline CSV](../benchmark/V1_11_PERFORMANCE_BASELINE.csv).
Raw C stdout, UVM run logs, seed, compile command and VDBs are below
`runs/v111_phase8_phase9_20261218/p9_final`. The second seed was also repeated with full baseline instrumentation and
passed in `p9_final_seed2`. Both seeds' complete metrics are in the CSV.
Seed 20261219 measured 2,936,655 cycles for GPT-2 and 2,866,102 cycles
for ViT; CPU wait was 585,729 and 569,910 cycles respectively.

## Performance accounting

The software runtime counts successful hardware-dispatched and CPU
fallback GEMM shapes independently. HW MAC ratio is the useful routed
hardware MAC count divided by useful total MACs. It is 100% for these
two HW-only runs because the CPU GEMM fallback count is zero. The ratio
is calculated from the two routed MAC counts. ViT pads its classification input to
four rows; three rows (3,072 MACs) are excluded from useful model MACs.
UVM counts actual launched and successfully completed GEMM shapes
independently of the software statistics. The hardware counter measures
MAC-active cycles, not individual valid MAC operations. Matrix is a
16x16 array; 256 times active cycles is an active-slot capacity, with
partial tiles and padded rows accounting for unused slots. The useful
MAC rate and active duty are distinct metrics.

The elapsed model cycles include the KV guard checks and instrumented
MMIO runtime, and exclude the CPU reference computation's host wall
time. Polling wait cycles include polling MMIO and completion reads.
Host Mock results from `make -C sw test` are synthetic model/counter
evidence and do not establish hardware timing or throughput. The baseline
has no measured FPGA frequency, speedup, power, or board throughput.
Vivado implementation and FPGA board measurement were not executed.

## Reproduction

```bash
python3 dv/system/sw_validation/scripts/run_sw_regress.py \
  --profile asic_product --long-task --cov --jobs 2 \
  --cases phase9:0:20261218 phase9:1:20261218 --out /tmp/v111_models_seed1
python3 dv/system/sw_validation/scripts/run_sw_regress.py \
  --profile asic_product --long-task --cov --jobs 2 \
  --cases phase9:0:20261219 phase9:1:20261219 --out /tmp/v111_models_seed2
make -C sw test
```

The final second-seed pair took 210.2 seconds including compilation
and concurrent simulation. Further long-model seeds can use the same
entry point. Phase 10 can use the baseline CSV to compare runtime data
movement, wait time and measured cycles.
