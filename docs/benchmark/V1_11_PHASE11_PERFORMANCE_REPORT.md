# V1.11 Phase 11 Benchmark integrity

2026-12-18 | VCS V-2023.12-SP1, DPI-C, UVM 1.2 | V1.11 branch, baseline `3fba472e17429e3cede96ebe718028169f56498f`.

The immutable Phase 9 [M0 baseline](V1_11_PERFORMANCE_BASELINE.csv) is retained. The new [Runtime ablation](V1_11_RUNTIME_ABLATION.csv) records one row per actual complete model run, with the [per-layer CSV](V1_11_LAYER_PERFORMANCE.csv) providing four observations per model. The M0–M4 comparisons match profile, seed, threshold, guard policy and workload. ASIC runs use 512 KiB SPAD, CNM=0, Matrix B cache=0 and burst 32. FPGA-profile runs use 128 KiB, CNM=1, Matrix B cache=1 and burst 16, all in RTL simulation.

## Workload and measurement window

- Tiny GPT-2 uses `nma_gpt2_default_cfg`, L4/H64/Heads4/FFN256/S16/V256. Tiny ViT uses `nma_vit_default_cfg`, 16x16/P4/L4/H64/Heads4/FFN256/C16, with the existing four-channel input fixture.
- Each matching seed initializes identical weights and tokens/image. `NMA_POLICY_HW_ONLY`, CMDQ/CPLQ depth 65, DMA threshold 256 bytes, batch size 64 and matched AXI timing (AR/AW/W gap 0, R gap 1, no jitter or OOO) apply to the main ablation. M4 jitter and error recovery are tested in a separate scan.
- Every run checks all four 1,024-element layer tensors and all final 4,096 GPT or 16 ViT logits against the independent CPU reference. UVM checks launches, actual tensor writes, retirement and AXI protocol. `cpu_fallback_ops` is asserted zero. Queue and arena boundary checks remain active.
- Guarded seeds 20261218/20261219 additionally initialize/check every allocation's object canaries and log object lifetimes. `validation_ticks` is the measured time spent in those guard accesses. `cycles_excl_object_guard` subtracts only this measured window. A separate seed 20261220 runs with object-canary accesses disabled, retaining live-object range checks, model KV/end guards, full Golden and UVM. Compare modes within the same seed/guard setting.
- The model interval begins after queue initialization, initial model-end canary and performance-counter clear. It ends at completion of forward model execution, before the final host comparisons, final end-canary read and performance-register reads. Layer times are measured within the interval; embedding, head and outer setup/release account for the difference between the four-layer sum and total.
- Timed DPI DDR host writes advance two model clocks per 32-bit word, reads advance one; padded DDR bytes and the measured `ddr_host_ticks` are included in total cycles. This is an explicit simulated host-transfer service model that removes the zero-time DDR copy advantage. Host memory packing, allocation, CPU reference and comparison execute as C code without advancing RTL time; this experiment has no measured ARM CPU throughput or CPU memory latency. DDR host time is kept separate from actual accelerator AXI4 DMA bytes.

## Metric provenance

| CSV field | Definition and source |
|---|---|
| `total_cycles`, `observed_cycles` | DPI model interval clock count and independent UVM sample count; collector requires equality. |
| `matrix_busy`, `matrix_mac_cycles` | Actual RTL hardware performance registers, busy and MAC-active clocks respectively. |
| `sw_useful_macs`, `sw_issued_macs`, `padding_macs`, `sw_cpu_macs` | Software GEMM mathematical workload and route counts, including explicit pad difference. `uvm_retired_shape_macs` independently reconstructs successful Matrix descriptor shape operations, and collector checks issued shape equality. |
| `hw_mac_ratio_pct` | Useful hardware-routed GEMM MACs divided by useful HW plus CPU MACs. 100% for these tested models follows from the observed zero fallback count and the routing calculation. Array utilization and MAC-active duty are different quantities. |
| `mmio_reads`, `mmio_writes`, `mmio_total` | Actual DPI AXI-Lite calls in model interval, including CSR, CMDQ/CPLQ and guard operations. `uvm_axil` observes the whole test including initialization/finalization. `mmio_payload_in/out` measures runtime staged logical SPAD data. |
| `dma_read_bytes`, `dma_write_bytes` | Actual RTL DMA performance payload counters. Independent `axi_dma_read_bus`, `axi_dma_write_bus` use accepted AXI beats and AxSIZE, with `axi_dma_write_valid` using WSTRB. Descriptor fetch AR/R ID 0 is excluded. Full-model payload/accepted byte counts agree. MMIO staging contributes no DMA bytes. |
| `dma_stall` | Independent UVM union of active DMA AR/AW/R/W VALID-without-READY cycles, excluding descriptor-fetch read ID 0. Memory response latency with VALID low is included in elapsed cycles but outside this handshake-stall statistic. |
| `overlap`, `matrix_overlap` | Independent simultaneous DMA busy and compute/Matrix busy cycles sampled from DUT signals. |
| `spad_contention`, `host_conflict` | UVM counts simultaneous DMA and compute SPAD bank requests (scalar bank equivalence or line/banked all-bank access), plus the separate actual scratchpad host-conflict flag. The former measures data-plane request contention, including arbitration wait opportunity. It has no claim to a physical-bank collision count or a precise per-bank penalty. |
| `cpu_wait_cycles`, `poll_delay_cycles` | Driver elapsed wait/poll duration and explicit delay calls. Poll time is a subset of wait time; wait itself includes MMIO polling and may overlap busy engines. Total is the directly measured elapsed time, with no summation of overlapping categories. |
| `queue_sum`, `queue_peak`, `queue_mean` | Per-clock occupied CMDQ entries based on hardware fetch head and software tail; integral, maximum, and integral divided by measured clocks. Does not include already-fetched in-flight descriptors. |
| `descriptors`, `completions` | Independent DUT desc_done and cpl_done counts. `uvm_retired`, `uvm_unmatched_completions`, `uvm_err_cpls` check actual completion lifecycle. Compute result checks plus DMA predictor/protocol checks cover queued loads. |
| `spad_highwater`, `resident_reuses`, `intermediate_saved` | Absolute allocator peak, Runtime reuse count, avoided intermediate round-trip bytes. Reuse and saved bytes are software accounting. |
| `ddr_host_ticks`, `ddr_host_in/out`, `validation_ticks`, `guards` | Actual DPI time spent copying DDR host payload and object guard accesses; bytes and guard checks counted in Runtime. |
| `uvm_dma_*`, `sim_cpu_seconds` | DMA predictor loads/stores, address and data checker hits/errors, and simulator process CPU seconds (host workload of the simulation). |
| `relative_speedup` | Same profile/model/seed/guard policy/threshold M0 cycle count divided by mode cycle count. No comparison when a corresponding M0 is absent. |

The collector preserves failed cases with FAIL status and excludes them from speedup calculations. It rejects missing telemetry or inconsistent totals, MAC shape, descriptor/completion count, DMA byte count, nonzero fallback/error/unmatched completions or missing Golden and M4 overlap evidence. All results are in the RTL Simulation domain. Host Mock is used for functional unit tests; its synthetic counters and legacy illustrative frequency-based benchmark numbers are excluded. Vivado implementation, FPGA board measurement, ASIC signoff, physical frequency and power remain separate activities.

## Actual matched results, guarded seed 20261218

| Profile | Model | Mode | Cycles | M0-relative speedup | MMIO transactions | DMA read/write bytes | Matrix/DMA overlap | SPAD contention |
|---|---|---|---:|---:|---:|---:|---:|---:|
| asic_product | TinyGPT2 | M0 | 2,987,969 | 1.0000x | 438,789 | 0 / 0 | 0 | 0 |
| asic_product | TinyGPT2 | M1 | 2,027,495 | 1.4737x | 203,529 | 868,352 / 377,856 | 0 | 0 |
| asic_product | TinyGPT2 | M2 | 1,815,575 | 1.6457x | 173,577 | 868,352 / 377,856 | 0 | 0 |
| asic_product | TinyGPT2 | M3 | 1,386,624 | 2.1549x | 149,936 | 496,640 / 181,248 | 0 | 0 |
| asic_product | TinyGPT2 | M4 | 1,395,452 | 2.1412x | 152,477 | 496,640 / 181,248 | 21,008 | 4,960 |
| asic_product | TinyViT | M0 | 2,916,594 | 1.0000x | 428,322 | 0 / 0 | 0 | 0 |
| asic_product | TinyViT | M1 | 1,973,607 | 1.4778x | 197,786 | 849,152 / 368,896 | 0 | 0 |
| asic_product | TinyViT | M2 | 1,772,763 | 1.6452x | 169,323 | 850,176 / 368,896 | 0 | 0 |
| asic_product | TinyViT | M3 | 1,355,521 | 2.1516x | 146,383 | 490,752 / 172,288 | 0 | 0 |
| asic_product | TinyViT | M4 | 1,363,692 | 2.1387x | 148,763 | 490,752 / 172,288 | 19,436 | 4,588 |
| fpga_optimized | TinyGPT2 | M0 | 2,987,969 | 1.0000x | 438,789 | 0 / 0 | 0 | 0 |
| fpga_optimized | TinyGPT2 | M1 | 2,026,991 | 1.4741x | 203,473 | 868,352 / 377,856 | 0 | 0 |
| fpga_optimized | TinyGPT2 | M2 | 1,809,599 | 1.6512x | 172,913 | 868,352 / 377,856 | 0 | 0 |
| fpga_optimized | TinyGPT2 | M3 | 1,386,588 | 2.1549x | 149,932 | 496,640 / 181,248 | 0 | 0 |
| fpga_optimized | TinyGPT2 | M4 | 1,394,198 | 2.1431x | 152,311 | 496,640 / 181,248 | 18,872 | 5,216 |
| fpga_optimized | TinyViT | M0 | 2,916,594 | 1.0000x | 428,322 | 0 / 0 | 0 | 0 |
| fpga_optimized | TinyViT | M1 | 1,973,004 | 1.4783x | 197,719 | 849,152 / 368,896 | 0 | 0 |
| fpga_optimized | TinyViT | M2 | 1,767,084 | 1.6505x | 168,692 | 850,176 / 368,896 | 0 | 0 |
| fpga_optimized | TinyViT | M3 | 1,355,323 | 2.1520x | 146,361 | 490,752 / 172,288 | 0 | 0 |
| fpga_optimized | TinyViT | M4 | 1,362,396 | 2.1408x | 148,594 | 490,752 / 172,288 | 17,480 | 4,832 |

Both ASIC M0 models reproduce Phase 9 when the measured additional object guards are removed. For seed 20261218 the GPT result is 2,987,969 − 50,864 = 2,937,105 cycles, and ViT is 2,916,594 − 50,702 = 2,865,892 cycles. Seed 20261219 likewise reproduces 2,936,655 and 2,866,102 cycles. The historical CSV remains the original M0 measurement.

### Interpretation

- M1 replaces large MMIO staging with real DMA. It reduces transaction counts but raises driver wait/poll cycles due to DMA startup and synchronous waits. The 128-byte threshold also passed the full ASIC models and produced exactly the same cycles and DMA byte counts as threshold 256 for this workload; there are no profitable staging decisions changed by that threshold variation.
- M2 reduces queue submission overhead and retains the existing K accumulation order. DMA byte totals can differ slightly due to padded tile staging (ViT M1 read 849,152 versus M2 850,176).
- M3 reduces both DDR round-trip bytes and repeated packed tile staging. For GPT, actual DMA read/write counts fall from 868,352/377,856 to 496,640/181,248. For ViT they fall from 850,176/368,896 to 490,752/172,288. Graph-resident post-operations save 393,216 intermediate bytes per model as reported by software.
- M4 proves actual concurrent DMA/Matrix work but is slightly slower than M3. On ASIC seed 20261218 GPT, M4 adds 8,828 cycles, 192 descriptors and 2,496 Matrix busy cycles, while 21,008 Matrix/DMA overlap cycles are observed. ViT adds 8,171 cycles and 181 descriptors with 19,436 overlap cycles. M4 has a smaller SPAD footprint by streaming B and increases simultaneous bank requests. Both have unchanged useful/issued MACs and final accuracy. The additional launches, event CSR checks, queue/pair fences and bank arbitration offset the overlap benefit. M3 is the fastest mode among these measured cases; M4 remains useful for lower working-set capacity. A future measurement of finer arbitration stall attribution can quantify each contribution.
- Across the same profile and seed, useful/issued MACs are 3,538,944/3,538,944 for GPT and 3,343,360/3,346,432 for ViT (3,072 padding MACs). Independent retired Matrix shape counts agree in every completed mode. Matrix-active counters remain 13,824 and 13,120 respectively. GEMM routing ratio and busy-cycle utilization describe different measurements.

## Execution seed 20261220

The third seed is separately measured with object-guard accesses disabled and all model, lifetime/range, UVM and Golden checks active.

| Profile | Model | M0 cycles | M1 cycles | M2 cycles | M3 cycles | M4 cycles | M3 speedup | M4 speedup |
|---|---|---:|---:|---:|---:|---:|---:|---:|
| asic_product | TinyGPT2 | 2,936,835 | 1,976,361 | 1,764,441 | 1,344,642 | 1,353,470 | 2.1841x | 2.1699x |
| asic_product | TinyViT | 2,866,132 | 1,923,145 | 1,722,301 | 1,314,211 | 1,322,382 | 2.1809x | 2.1674x |
| fpga_optimized | TinyGPT2 | 2,936,835 | 1,975,857 | 1,758,465 | 1,344,606 | 1,352,216 | 2.1842x | 2.1719x |
| fpga_optimized | TinyViT | 2,866,132 | 1,922,542 | 1,716,622 | 1,314,013 | 1,321,086 | 2.1812x | 2.1695x |

All 60 main model runs passed (20 guarded plus 10 execution per profile), plus 2 guarded threshold-128 ASIC tuning runs. Across the 62 complete runs, all 248 layer comparisons and final output comparisons pass. All mode/seed rows have zero CPU GEMM fallback, zero unexpected/erroneous completions, zero Golden skips and zero UVM warning/error/fatal counts.

## Verification and evidence

Local evidence root `runs/v111_phase10_1218/` contains per-run compile command, case/seed manifest, C stdout, UVM run logs, telemetry, results and available VDB/URG coverage evidence. The failed pilot and Host Mock failure evidence are retained. The complete checks and scope of the driver/runtime changes are documented in the [Phase 10 report](../verification/V1_11_PHASE10_RUNTIME_OPTIMIZATION.md).
