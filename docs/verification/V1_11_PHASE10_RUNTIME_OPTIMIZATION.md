# V1.11 Phase 10 Runtime optimization

Date 2026-12-18. Baseline `3fba472e17429e3cede96ebe718028169f56498f` on `nmaforge_v1.11_fpga_prototyping_software_validation`. The implementation uses the existing single-clock RTL interface, with no design RTL modification. The frozen V1.10 branch remains at `d6e96311bf56654b6bb04fa3c3262530e217cefd`.

## 10.0 Driver and Runtime correctness

| Area | Contract and implementation | Evidence |
|---|---|---|
| External DMA range | Check the inclusive 64-bit address span, row count and byte strides before programming registers. Check queued DMA geometry, SPAD bounds, alignment and descriptor fields. Check every absolute gather index and row span before issuing DMA. Canonicalize HAL address aliases when available and exclude the external CMDQ range. | Host range tests and RTL scan case 12. Existing malformed-descriptor tests use diagnostic `nma_submit_raw` to preserve RTL rejection coverage. |
| Completion ownership | The CPLQ is FIFO. `nma_wait(id)` leaves a different head completion intact and returns `NMA_ERR_BUSY`. `nma_poll` consumes the head. `nma_wait_all` drains FIFO, reports first error and records `last_wait_count`. An outstanding-ID bitmap prevents duplicate IDs and detects unexpected nonzero IDs. Submission reserves IDs and rolls back unpublished descriptors on failure. | Pre-fix Host Mock failure, post-fix Host Mock pass, RTL scan case 12 and batch wrap sweeps. |
| Timeout, abort, reset | A timeout leaves outstanding ownership intact. Runtime staging/batch faults quarantine buffers. `nma_recover` drains/discards completions as needed to allow abort retirement, resets queue state and invalidates the old Runtime generation. A failed recovery retains quarantine. Reinitialize Runtime after reset/recovery; old marks and outstanding IDs cannot be reused. | Host timeout/recovery, Phase 8 replay and M4 fault injection/recovery case 13. |
| Memory regions | CMDQ/CPLQ bounds and overlap checks at init, queued DMA exclusion of queue ranges, DDR workspace exclusion of external CMDQ, SPAD arena starts after queues. | Host boundary tests, RTL range scan. |
| Object lifetime | Track each live allocation, requested size and padded capacity; check accesses against live objects; validate LIFO release marks and device generation. Guarded runs place 32-bit canaries on both object boundaries and check them on release. Model KV and SPAD end canaries remain enabled. | Host boundary/corruption tests, full-model guarded tests and allocation traces. |
| Events | Graph allocation stops after 16 bits, verifies allocation and producer/consumer/clear masks, refuses stale hardware status and requires all local event owners to retire with bits clear. M4 uses bits 0/1 for two DMA/B-buffer owners, cleared by the consuming compute descriptor. | Host exhaustion test, graph/FFN operator replay and M4 fault test. |

Driver API uses a single software owner per device. `nma_wait_all` consumers must own the FIFO prefix; Runtime verifies the result IDs against the batch just submitted and refuses a mixed-owner queue. A task-ID-zero error completion can be emitted by a rejected fetch. It is consumed through the FIFO interface, and recovery invalidates outstanding ownership when the corresponding descriptor identity is unavailable. Raw CSR/SPAD access remains available for diagnostics and deliberate fault injection. Caller-supplied physical DDR windows on bare metal require platform mapping and valid memory reservation.

Failure evidence `runs/v111_phase10_1218/hardening_pre.log`; passing evidence `hardening_post.log`, `host_latest2.log`, `scan/`, `gate_replay/`, `final_focus/`, `final_focus_fpga/`. VCS pilot2 initially exposed a scoreboard timing error for consecutive dependent accumulations. The checker updated its independent Golden SPAD image at ordered completion start; a later Matrix command can launch after the producer engine finishes and before its CPLQ entry retires. `commit_completed_engines` now checks the complete write ledger and tensor at successful engine done, then updates the Golden image. Completion matching, status, result and retirement checks stay active. Pilot2 logs are retained; pilot3 passed all three affected modes without new waivers.

## 10.1–10.4 Runtime modes

| Mode | Runtime implementation | Ownership granularity |
|---|---|---|
| M0 | Original MMIO tensor path and operator schedule; correctness hardening and optional guards shared with all modes. | Per operator |
| M1 | Sequential DMA load/store above configurable threshold, aligned DDR arena, cache flush/invalidate, word-padded final tail; smaller transfers use MMIO. | Per staging transfer |
| M2 | M1 plus packed K-tile working set and `nma_submit_batch`/`nma_wait_all`, preserving accumulation order. | Batch/FIFO |
| M3 | M2 plus packed A and B residency across output tiles, distinct C accumulators, resident GEMM→GELU/requant path for applicable model operations. | GEMM working set |
| M4 | M3 with resident A and two B slots, queued DMA load and compute dependency, separate C destinations, both slots and DDR staging released only after paired retirements. | Pair of output tiles |

M3 reuses packed weights and activations within a GEMM and keeps selected intermediate INT32 outputs on SPAD through post-operations. Model inputs, final results and operations requiring CPU-side layout transformation still cross the host boundary. Weight residency across an entire inference or across multiple inferences is a further optimization. Large single staging requests beyond the 16-bit DMA word count use the MMIO path; the two default workloads fit the implemented DMA size range. M4 uses pair retirement as the ownership fence, with no reuse of an in-flight destination or signal bit. The full model test explicitly requires measured positive Matrix/DMA overlap in M4.

## DMA threshold sweep (ASIC, seed 20261218)

Measured clock cycles for a host-to-SPAD and SPAD-to-host round trip, including timed DDR host copying and the driver. Each also checks exact payload including 65-byte tail.

| Threshold (B) | 64 B | 128 B | 256 B | 512 B | 1024 B | 4096 B | 65 B |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 64 | 283 | 358 | 526 | 844 | 1462 | 5134 | 301 |
| 128 | 208 | 358 | 526 | 844 | 1462 | 5134 | 221 |
| 256 | 208 | 416 | 526 | 844 | 1462 | 5134 | 221 |
| 512 | 208 | 416 | 832 | 844 | 1462 | 5134 | 221 |
| 1024 | 208 | 416 | 832 | 1664 | 1462 | 5134 | 221 |
| 4096 | 208 | 416 | 832 | 1664 | 3328 | 5134 | 221 |

The measured crossover in this isolated round trip is 128 bytes. The main ablation fixes threshold 256 bytes for all modes and batch size 64 for reproducibility. The separate ASIC M1 threshold-128 full-model runs both passed and yielded the same measured cycles as threshold 256 (GPT 2,027,495, ViT 1,973,607). The 65-byte transfer under threshold 64 has 68 DMA payload bytes per direction; DMA bytes and MMIO counters are recorded independently.

## Batch sweep (ASIC, seed 20261218)

Two rounds of 64 VDOT commands per case traverse the 65-entry ring; every descriptor has a checked completion and exact data result.

| Batch size | Actual cycles | Descriptors | Completions |
|---:|---:|---:|---:|
| 1 | 34304 | 128 | 128 |
| 4 | 29312 | 128 | 128 |
| 8 | 28320 | 128 | 128 |
| 16 | 27944 | 128 | 128 |
| 32 | 27756 | 128 | 128 |
| 64 | 27602 | 128 | 128 |

Scan case 13 introduces AXI jitter/out-of-order responses, checks overlapping load/compute and injects a queued DMA fault. It observes 354 Matrix/DMA overlap cycles, 63 simultaneous contending SPAD-request cycles, 5 AXI handshake stall cycles, and 12 descriptors/12 completions in the successful measured interval. The fault, quarantine, abort/recovery and subsequent successful bit-exact computation are checked separately within that case.

The FPGA-profile threshold scan also passes all six cases. Its measured 512/1024/4096-byte DMA round trips are 826/1453/5152 cycles, with the other threshold decisions unchanged. The FPGA batch sweep reproduces the six ASIC cycle counts. FPGA stress case 13 observes 296 Matrix/DMA overlap cycles, 68 simultaneous SPAD-request contention cycles, 13 AXI handshake stall cycles and 12 descriptors/12 completions, followed by a checked fault/recovery.

## Regression results

| Scope | Profile | Actual result | Evidence subdirectory |
|---|---|---:|---|
| Host Mock driver, all Runtime modes, operators and full models | Host Mock | PASS | `host_latest2.log` |
| Legacy software-driven suite | feature_full | 300/300 PASS | `legacy_latest/` |
| Phase 8 directed/random replay | asic_product | 1000/1000 PASS | `phase8_final/` |
| Phase 9 original full-model entry and Phase 4 operators | asic_product | 3/3 PASS plus 2 scan cases | `gate_replay/` |
| Threshold/batch/ownership/fault scans | asic_product | 14/14 PASS | `scan/` |
| Threshold/batch/ownership/fault scans | fpga_optimized | 14/14 PASS | `fpga_scan/` |
| Default model ablation, M0–M4, first two seeds | asic_product | 20/20 PASS | `asic20/` |
| Default model ablation, M0–M4, first two seeds | fpga_optimized | 20/20 PASS | `fpga20/` |
| Third execution seed, M0–M4 | asic_product | 10/10 PASS | `asic_exec10/` |
| Third execution seed, M0–M4 | fpga_optimized | 10/10 PASS | `fpga_exec10/` |
| Full M1 threshold tuning | asic_product | 2/2 PASS | `threshold128/` |
| Final range/gather/M4 recovery and operator checks | asic_product | 4/4 PASS | `final_focus/` |
| Final range/gather/M4 recovery checks | fpga_optimized | 3/3 PASS | `final_focus_fpga/` |

The main model measurements were collected before the last additional invalid-argument and gather-index validation checks. These changes do not modify the valid transfer or model schedule; gather is unused in the default model tests. The final focused checks above exercise the final source, including the added rejection paths and both profiles' valid gather and M4 backpressure/recovery tests. The final-source Host Mock suite passed. The 1,000-case and 300-case compatibility suites were repeated late in the work; the latest gather case was also replayed on both profiles.

| Suite | Actual AXI-Lite events | AXI4 events | Compute Golden checks | DMA load data checks | DMA store data checks |
|---|---:|---:|---:|---:|---:|
| Phase 8 replay (1,000) | 373,357 | 527,010 | 1,003 | 839,248 | 972,821 |
| Legacy replay (300) | 46,667 | 5,575 | 706 | 3,428 | 2,254 |

These counts are sums of the recorded per-case telemetry. VCS/URG coverage is suite- and profile-specific. Phase 8 merged line/condition/toggle/FSM/branch/group coverage is 49.68/39.56/9.22/9.61/39.98/61.53%; final legacy merged coverage is 79.92/66.83/59.38/30.18/71.25/74.83%. VDBs and URG reports are preserved locally. No coverage waiver was added.

## Reproduction

```sh
make -C sw test
make -C dv/system/sw_validation/sim sw_val_phase10_scan RUNTIME_PROFILE=asic_product
make -C dv/system/sw_validation/sim sw_val_phase10 RUNTIME_PROFILE=asic_product
make -C dv/system/sw_validation/sim sw_val_phase10_scan RUNTIME_PROFILE=fpga_optimized
make -C dv/system/sw_validation/sim sw_val_phase10 RUNTIME_PROFILE=fpga_optimized
python3 dv/system/sw_validation/scripts/run_sw_regress.py --profile asic_product --long-task --out /tmp/nma_v111_threshold128_replay --cases phase10:32:20261218 phase10:33:20261218
```

The full runner creates `guarded` and `execution` subdirectories with unique output paths. Every case stores the exact seed, compile command, C/UVM logs and result. See [Phase 11 performance report](../benchmark/V1_11_PHASE11_PERFORMANCE_REPORT.md), [ablation CSV](../benchmark/V1_11_RUNTIME_ABLATION.csv), [per-layer CSV](../benchmark/V1_11_LAYER_PERFORMANCE.csv) and [SPAD memory map](../benchmark/V1_11_SPAD_MEMORY_MAP.md).
