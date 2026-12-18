# V1.11 Phase 8 — Software-driven verification closure

Date: 2026-12-18. Branch: `nmaforge_v1.11_fpga_prototyping_software_validation`.
Starting commit `1ebce5e4bbdf71f2c36c2c5be05647033f19762e`, working-tree
verification of the fixes in this branch. Synopsys VCS V-2023.12-SP1,
UVM 1.2, C driver and DPI-C HAL, AXI-Lite UVM agent, AXI4 memory model,
independent descriptor/DMA/compute scoreboards and URG. V1.10 frozen branch
`nmaforge_v1.10_final_release` remains at `d6e96311bf56654b6bb04fa3c3262530e217cefd`.

## Configuration audit

| Parameter | asic_product | fpga_optimized | feature_full (legacy regression) |
|---|---:|---:|---:|
| SPAD words/bank | 32,768 | 8,192 | 32,768 |
| SPAD capacity | 512 KiB | 128 KiB | 512 KiB |
| ENABLE_CNM | 0 | 1 | 1 |
| ENABLE_MATRIX_B_CACHE | 0 | 1 | 1 |
| DMA_MAX_BURST_BEATS | 32 | 16 | 16 |

The ASIC profile is the existing product configuration; the FPGA profile
makes the existing XCZU15EG resource-oriented geometry and default
features explicit. The 512 KiB FPGA A/B geometry override remains
available. The software regression runner consumes the JSON profile,
and the XCZU15EG build and synthesis scripts explicitly pass the FPGA
parameters. The profile generator emitted both manifests. The FPGA
profile passed two actual VCS cases (smoke and the arbitration test);
Vivado implementation and board runs were outside this run. FPGA
frequency and power remain unmeasured.

## Regression and evidence

| Suite | Directed | Random | Total | Domain |
|---|---:|---:|---:|---|
| Original seven gates, feature_full | 90/90 | 210/210 | 300/300 | RTL simulation |
| New phase8 cases, asic_product | 100/100 | 900/900 | 1000/1000 | RTL simulation |
| Focused ASIC coverage audit, including disabled CNM | 8/8 | — | 8/8 | RTL simulation |
| FPGA configuration smoke and arbitration | 2/2 | — | 2/2 | RTL simulation |

The 1,000-case suite uses unique seeds 80000–80999 with case IDs 0–999.
Cases 0–9 exercise the three reported bugs (including both abort
channels and all three maximum lengths), external fetch error,
dependency timeout, completion-full backpressure, and abort with
outstanding reads. Cases 10–99 sweep 15 lengths across six boundary
offsets, both MMIO-triggered and queued DMA, SPAD lane alignment and
backpressure. Cases 100–999 contain 90 randomized live-append/arbitration cases,
90 randomized address-phase aborts (45 each AR and AW), nine
maximum-length round trips, and 711 randomized transfer cases. The
randomized transfer cases vary data, length (1–512 words), external
alignment / 4 KiB crossing, queue mode, event-on-completion setting,
AXI ready/response jitter and out-of-order reads. Randomized abort
and arbitration runs also vary timing and require positive protocol hits. Each case checks
actual data/completions and a post-transfer VDOT through the independent
compute checker. The original 2D, gather, INT4 expand, compute,
fault and randomized lifecycle tests remain in the 300-case suite.

The final strict randomized-closure run completed in 133.9 seconds including compilation.
The normal 2,000-cycle doorbell assertion remains active for all new
cases except the missing-dependency case, which has a 67,536-cycle bound
to accommodate the ABI's 65,535-cycle timeout. The C test independently
checks the elapsed timeout window and error completion. Each passing
Phase 8 case requires positive MMIO observations, launches, completions,
and UVM Golden result checks; focused cases also require actual protocol
coverage hits.

| UVM / checker measurement | Original 300 | New 1000 |
|---|---:|---:|
| Observed AXI-Lite transactions | 46,656 | 373,357 |
| Observed AXI4 channel events | 5,575 | 527,010 |
| Launch pulses | 961 | 2,086 |
| Completion starts / retired records | 988 / 988 | 2,088 / 2,088 |
| Error completion records | 45 | 2 |
| Reset epochs | 310 | 1,000 |
| UVM Golden result comparisons | 706 | 1,003 |
| UVM Golden tensor word checks | 7,540 | 1,003 |
| Independent DMA SPAD address checks | 3,474 | 977,853 |
| Independent DMA load-data checks | 3,428 | 839,248 |
| Independent DMA store-data checks | 2,254 | 972,821 |
| Completion word checks | 3,952 | 8,352 |
| Completion tail commit checks | 988 | 2,088 |
| Unmatched completions | 0 | 0 |
| Golden skips | 1 | 0 |

The single original-suite Golden skip is existing gate4 case12 (a fault
path). Disabled CNM in the separate focused suite also exercises a
rejected operation for which the C checker verifies ERR_OP and a
successful recovery VDOT. No new arbitrary waiver was added. All
reported passing runs have zero UVM warnings/errors/fatals.

### Targeted closure

- P8-01/P8-02/P8-03 reproduce with original RTL and pass after fixes.
  See the [bug tracker](V1_11_RTL_BUG_TRACKER.md) for the failed logs,
  seeds and original assertions.
- ASIC CNM=0 bind elaborates; ERR_OP, ERR_FETCH, ERR_DEPENDENCY are
  explicitly tested. The focused URG coverage bins each have two
  samples (event and completion).
- CPLQ Full asserts in the queue status CSR, UVM independently observes
  307 full samples for case 8, and all three completion IDs and VDOT
  results retire in order after software consumes the head. The full
  state differs from an ERR_CPL error completion, which remains a
  separate coverage bin.
- Live external CMDQ append while payload AR is stalled independently
  observed for 397 cycles. Abort while AR is stalled, abort while AW
  is stalled, and abort with an accepted read outstanding each have
  a positive observed hit. Across the final 1,000 cases the independent
  monitors observe 35,418 collision cycles, 46 AR-abort and 46 AW-abort
  cycles, and one abort with accepted reads outstanding. The C recovery
  checks complete successfully.
- QDMA and direct DMA data checks include distinct source/destination
  DDR windows, SPAD neighbor canaries, boundary crossing, randomized
  AXI gaps, and the original ring-wrap and event-dependency tests.

### Actual URG coverage

DUT-only metrics, using `dv/uvm/sim/dut_only_cov.hier`:

| Run | Line | Condition | Toggle | FSM | Branch | SW functional group |
|---|---:|---:|---:|---:|---:|---:|
| Original 300, updated checker | 79.92% | 66.83% | 59.38% | 30.18% | 71.25% | 80.40% |
| New 1000, ASIC | 49.68% | 39.56% | 9.22% | 9.61% | 39.98% | 54.91% |

Coverage is reported independently for the different configurations and
test purposes. The new suite concentrates on DMA/queue closure; the
original suite exercises broad optional engines. The combined focused
ASIC audit with disabled CNM is preserved separately. The pre-fix
compiled coverage and per-case VDBs remain available as well. Existing
uncovered bins are visible in the URG reports; these results do not
constitute a full ASIC code/functional coverage signoff.

## Runtime and driver audit

| Area | Inspected behavior / executed evidence | Remaining contract or limitation |
|---|---|---|
| SPAD allocator | Reserves queue windows; aligns bump pointer and rejects capacity overflow; Phase 9 verifies active-arena staging, end canary, per-layer mark and final cursor. | Generic allocator does not enforce per-object hardware protection. Caller owns mark/release ordering. |
| KV cache | RTL uses widened token/head-stride calculations; full GPT-2 layer 4 previously exceeded the 192-byte reservation. Reserve 256 bytes plus boundary guards for four H64 vectors and compare each layer's readback. | Current workload checks one layer-indexed key vector per layer; persistent multi-token K/V allocation remains outside this model. |
| DMA addresses | Driver checks alignment, word count, SPAD span, 2D stride and gather index span; DPI external DDR now rejects addresses outside the modeled window except the designated high alias. 65533–65535-word and 4 KiB tests pass. | Platform must provide valid external buffer mapping. General 64-bit external span wrap and queued descriptor address ownership need further software hardening. |
| Queue wrap | Producer uses modulo head/tail and one reserved ring entry. Original gate6 tests wrap and live append; new tests use size-four rings and check completion IDs. | Single software producer/consumer model. Arbitrary corrupted CSR pointers, overlapping queue placements and concurrent driver entry need further hardening. |
| Completion ownership | UVM checks task, record words and tail commit; all 3,076 retirement records in both suites matched. | `nma_wait(task_id)` can consume earlier completions when called out of order. Keep FIFO wait order or use `nma_wait_all`/explicit polling. |
| Timeout / recovery | Original watchdog/recover and reset sequences, new dependency timeout and abort drain, finite waits and post-recovery compute pass. | Recovery intentionally discards pending software queue entries and advances software cursors after idle; caller must account for cancelled or unconsumed work. |
| Event dependency | Original mixed DAGs, two DMA event timing modes, signal/wait/clear and explicit missing-event timeout execute. | Complex cross-queue ownership and concurrency beyond the single queue remain outside the exercised contract. |

The new software validation and full model baseline retain MMIO staging.
The runtime statistic fields identifying staged/retrieved MMIO bytes are
named accordingly. Actual DMA bytes are sourced from hardware counters.

## Original launch/completion reconciliation

The 300-case replay reproduces all historical counts: 961 launch pulses,
988 completion records, including 45 errors and 310 reset epochs. Per-case
comparison gives 32 error completions without a launch (validation or
pre-launch abort/rejection), 13 errors after launch, and 943 successful
queue completions. The successful completion count includes two macro
parents. Each of those launches three children, so six child launch
pulses correspond to two parent completion records (four extra launch
pulses). Gate1 case13 is direct mode and contributes one launch with no
CPLQ record. Thus:

- Queue records = 943 success + 13 launched errors + 32 pre-launch errors = 988.
- Launch pulses = 941 ordinary successful queue commands + 6 macro
  children + 13 launched errors + 1 direct command = 961.
- 300 initial reset epochs + 10 additional reset epochs = 310.
  The independent task ledger reports zero reset-abandoned descriptors,
  zero partial reset completions and 988 checked normal tail commits.
  These reset epochs therefore do not explain the 27-count difference.

## Reproduction and evidence location

```bash
python3 dv/system/sw_validation/scripts/run_sw_regress.py --profile feature_full \
  --cov --jobs 6 --out /tmp/v111_legacy300
python3 dv/system/sw_validation/scripts/run_sw_regress.py --profile asic_product \
  --long-task --cov --phase8 --jobs 12 --out /tmp/v111_phase8
python3 dv/system/sw_validation/scripts/run_sw_regress.py --profile asic_product \
  --long-task --cov --cases phase8:0:80000 phase8:1:80001 phase8:2:80002 \
  phase8:6:80006 phase8:7:80007 phase8:8:80008 phase8:9:80009 cnm_disabled:0:80006 \
  --out /tmp/v111_phase8_focused
python3 dv/system/sw_validation/scripts/run_sw_regress.py --profile fpga_optimized \
  --cov --cases smoke:0:20261218 phase8:0:80000 --out /tmp/v111_fpga_smoke
make -C sw test
make -C dv/subsystem/top_smoke/sim ai_smoke
make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345
```

All listed commands were executed with passing outcomes. The local
`runs/v111_phase8_phase9_20261218/` tree contains original tool logs,
seed manifests, per-case telemetry CSV, VDBs and merged URG reports.
Use subdirectories `legacy_final300`, `p8_randomclosure`, `p8_cover`
and `fpga_profile` for the final results. No V1.10 branch changes,
Vivado/board, ASIC PPA, LEC or V2.0 multiclock development occurred.
