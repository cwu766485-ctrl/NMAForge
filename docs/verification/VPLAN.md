# NMAForge Verification Plan (V1.10)

Status: 2026-12-18 · Release: **V1.10 (`nmaforge-v1.10-frontend-final`)** · Unified RTL: `7bad77d1` (`dc492e3c...`) · Profile: `asic_product` · Top: `rtl/top/ai_accel_top.v` · Configuration and tool results: [PRODUCT_BASELINE.md](../PRODUCT_BASELINE.md)

This document defines the verification layers, closure flow, and acceptance rules. See [TRACEABILITY_MATRIX.md](TRACEABILITY_MATRIX.md) for Requirement → Feature → Testpoint → Checker traceability, [COVERAGE_REPORT.md](COVERAGE_REPORT.md) for code/functional coverage closure, [WAIVER_REGISTER.md](WAIVER_REGISTER.md) for active waivers and deferred items (`R01`–`R08`), and [VERIFICATION_SUMMARY.md](VERIFICATION_SUMMARY.md) for the consolidated 8-domain summary.

## V1.11 Phase 12 supplement — 2026-12-19

| Requirement | Evidence and acceptance |
|---|---|
| 12.0 profiles/source | Shared JSON/Tcl, ASIC-compatible 512 KiB default, 128 KiB alternatives, exact vendor part, independent build and software outputs. |
| 12.1 Vivado implementation | Actual OOC and board implementation reports, XSA clock/interface/IRQ/reset/geometry inspection, nonnegative setup and hold, DRC and matching BIT/XSA/LTX/PSU_INIT. |
| 12.2 Standalone BSP and ELF | Actual XSA-derived A53 BSP and FSBL, independently compiled eight stage executables, linker/load/symbol/heap/stack review. |
| 12.3 debug | System ILA AXI-Lite and DMA plus IRQ/reset, optional synthesized internal probes, matched LTX and separate implementation reports. |
| 12.4 model fixture | Fixed weight/input seed, independent layer and final Golden data, byte hashes and CRC, HW-only M0/M3/M4 fixture checks. |
| 12.5 deployment | Offline preflight and unique JTAG/UART run evidence, matched hashes, explicit stage return, timeout and nonce, no persistent programming. |
| 12.6 rehearsal | Missing files, checksum/config mismatch, UART/JTAG errors, stale logs, model and benchmark parser checks in simulated control-plane tests. |
| 12.7 RC | Portable manifest and actual artifact set. Release requires implementation, software and consistency gate PASS. Physical board remains a separate measurement domain. |

The DSP mapping optimization uses actual 4×4 baseline/candidate synthesis (0 versus 16 DSPs; 2,386 versus 1,204 LUTs) and VCS bit-exact array regressions at 8/16 sizes and seeds 20261218/20261219, plus top smoke. The 16×16 product-level DSP count, actual 100 MHz routed timing, and higher-frequency checks remain independent hardware gates. The failed-timing baseline BIT and matched BSP/ELFs are retained in the BLOCKED diagnostic package.

Matrix response address timing changes require the original response-time
address recomputation checker with nonzero hits, exact baseline cycle counts,
directed abort/parity/reset recovery, product GEMV shapes and full model
replays. Actual arithmetic equivalence, VCS core and top smoke, and 128 KiB
Phase 9/M3 full-model gates passed. A 75 MHz explicit fallback requires its own
PS configuration, routed timing and matching A53 build. The 100 MHz target
remains an independent acceptance gate.

Refer to [Phase 12 readiness](V1_11_FPGA_DEPLOYMENT_READINESS.md) and
[deployment test report](V1_11_DEPLOYMENT_TEST_REPORT.md) for actual evidence.

## V1.11 RC2 deployment acceptance — 2026-12-20

- Gate A: corrected 128 KiB, 100 MHz fully routed PS+PL timing, no setup/hold or
  pulse violations, zero routing/DRC errors, explicit source and XSA identity.
- Gate B: independent final-XSA Standalone A53 BSP, FSBL, all eight ELFs, matched
  manifests, independent Windows/Linux extraction and offline Preflight/DryRun.
  The 75 MHz RC1b has completed these gates for its own clock and source.
- Gate C: physical board, 01–06 bring-up, M0/M3 bit-exact full models and three
  restart epochs with repeated model stability. BOARD REQUIRED.
- Gate D: physical 30-pair CPU/M0/M3 model and three GEMM comparisons, no fallback,
  correct counters, nonce and Golden evidence. BOARD REQUIRED.

See [timing closure](timing_closure.md), [final regressions](final_regressions.md),
[one-click deployment](ONE_CLICK.md) and [board speedup](BOARD_SPEEDUP.md).

## V1.11 Phase 10/11 supplement — 2026-12-18

Baseline `3fba472e17429e3cede96ebe718028169f56498f`. Phase 10/11 uses
only the existing RTL interface. Validation is profile-specific.

| Requirement | Testpoint / entry | Required checks and evidence |
|---|---|---|
| 10.0 range/ownership | Host Mock driver, Phase 10 scan 12, Phase 8 and legacy replay | Overflow, aliased DDR windows, 2D bounds, raw fault submission, FIFO head preserved on out-of-order wait, duplicate IDs, abort/recovery and queue wrap. |
| 10.0 lifetime | Host Mock Runtime, guarded full models | Object canary corruption and range rejection, generation invalidation, queue region exclusion, per-layer lifetime and KV guards, all released at model return. |
| 10.1 staged DMA | Scan 0–5, full M1 | Six thresholds, seven payload sizes including tail, real AXI and byte checks, cache hooks and timed host DDR transfer. |
| 10.2 batch | Scan 6–11, full M2 | Six batch sizes, 128 VDOT retirement per scan, ring wrap, exact accumulation and completion IDs. |
| 10.3 residency | Full M3, Host Mock | Packed A/B reuse, C/post-operation residency, 128/512 KiB highwater and explicit object maps, exact four-layer and final results. |
| 10.4 double buffer | Scan 13 and full M4 | Event-bit ownership, distinct B slots/C outputs, DMA+compute overlap measured at DUT, backpressure/OOO, fault and recovery. |
| 11 matched model ablation | `sw_val_phase10` per profile | M0–M4, two default models, guarded seeds 20261218/20261219 and execution seed 20261220. Full Golden/bit-exact outputs, zero CPU GEMM fallback, zero UVM error/fatal, no unmatched completions. |
| 11 metric integrity | `sw/tools/collect_runtime_ablation.py` | Direct clock observation, HW counter and AXI payload agreement, issued MAC and independent UVM shape agreement, FIFO retirement, no overlapping-time sum, DDR host-copy model cost, guard overhead recorded. |

The scan entry is `sw_val_phase10_scan`; choose `RUNTIME_PROFILE=asic_product`
or `fpga_optimized`. The [Runtime report](V1_11_PHASE10_RUNTIME_OPTIMIZATION.md)
and [performance report](../benchmark/V1_11_PHASE11_PERFORMANCE_REPORT.md)
record actual outcomes, evidence and limitations. Both profiles passed
30/30 complete models and 14/14 scans; the ASIC tuning adds 2/2,
and final focused checks passed 4/4 ASIC and 3/3 FPGA. The legacy
300/300 and Phase 8 1,000/1,000 replay passed. Earlier Phase 8/9
entries remain available. No waiver is added. FPGA-profile simulation,
physical implementation and board measurement retain their own evidence domains.

## V1.11 Phase 8/9 supplement — 2026-12-18

This supplement applies to the V1.11 prototyping/software-validation
branch. The V1.10 release plan and evidence below remain its historical
baseline.

| Requirement | Testpoint / entry | Acceptance and actual outcome |
|---|---|---|
| Profile separation | `asic_product`, `fpga_optimized`, `feature_full` | Explicit SPAD/CNM/B-cache/burst configuration; ASIC ERR_OP and FPGA smoke passed in RTL. |
| External CMDQ / AR arbitration | Phase 8 case 0 | Pre-fix AR stability failure; 397 stalled DMA/descriptor collision cycles post-fix, matching data. |
| DMA abort lifecycle | Cases 1, 2, 9 | AR/AW stability, accepted burst drain, timeout/recovery; all pass with positive protocol hits. |
| DMA length planning | Cases 3–5 | Before-fix illegal AxLEN; 65533/65534/65535 full data round trips pass with 32-beat maximum. |
| ERR_FETCH / ERR_DEPENDENCY | Cases 6–7 | Exact error completions, dependency timeout bound, recovery and coverage bins hit. |
| CPLQ Full / ownership | Case 8 | Full status and UVM full observation, ordered completion IDs/values and tail commit. |
| Directed geometry and random DMA | Cases 10–99 / 100–999 | 90 geometry sweeps and 900 seeds, distinct source/destination, canaries, direct and queued transfers, payload Golden and independent checkers. |
| Original product SW tests | Legacy gates 1–7 | 300/300 replay, no new waiver. |
| Full models | Phase 9 cases 0/1 with seed 20261218 and 20261219 | Default config L4 H64, 4 heads, FFN256; full per-layer and final outputs equal CPU Golden; all UVM result checks pass. |
| Runtime performance accounting | Phase 9 baseline CSV | RTL clock and MMIO counts, DMA bytes, Matrix busy and MAC-active cycles, CPU wait, routed useful MAC estimate and independent UVM shape observation. |

The 1,000 new cases passed on the ASIC profile (100 directed, 900
random). Code and functional coverage remain configuration-specific,
as recorded in the [Phase 8 report](V1_11_PHASE8_SW_CLOSURE_REPORT.md).
The [Phase 9 report](V1_11_PHASE9_FULL_MODEL_RTL_REPORT.md) records model
scope, guards, lifetime checks and timing. Physical implementation,
board measurement and further ASIC coverage closure are separate gates.

## Verification Closure Flow

```mermaid
flowchart TD
    S["Design Specification (SPEC / SPEC_ZH)"] --> R["Functional Requirements (REQ-*)"]
    R --> F["Verification Features"]
    F --> T["Testpoints (TP01-TP40 / Block / Top)"]
    T --> D["Directed Tests (Hole Closure & Exceptions)"]
    T --> CR["Constrained Random Tests (Primary)"]
    T --> SV["Assertions / Formal"]
    D --> SB["Scoreboard & Checker (Golden + Protocol + Integrity)"]
    CR --> SB
    SB --> VC["Verification Closure"]
    SV --> VC
    VC --> CW["Coverage & Waiver Report (COVERAGE_REPORT + WAIVER_REGISTER)"]
```

**Strategy**: Constrained-random tests (`ccl_mixed_test`, `dma_random_stress_test`, `ai_run`, `ai_crv_system_test`) form the primary verification backbone, while directed tests close specific corner-case holes, boundary geometries, and exact-cycle fault/abort/watchdog coincidences.

## Acceptance rules

- Verify externally visible behavior against [SPEC_ZH.md](../spec/SPEC_ZH.md)
  and module ownership against [ARCHITECTURE.md](../architecture/ARCHITECTURE.md).
- Each result records command, source identity, tool/version, seed, exit status,
  log/coverage location, and whether it is dirty-worktree, clean-SHA,
  pre-layout, post-route, or board evidence.
- A test pass closes only its tested cases. Functional coverage, assertions,
  code coverage, formal proof, LEC, DFT, and PPA are separate evidence types.
- Keep uncovered bins visible. Disposition requires a justified test, proof, or
  documented waiver; tool/license failure is not a pass or an RTL failure.
- After RTL changes, run the focused target and `ai_smoke`. Queue, DMA,
  scratchpad, top, and source-list changes also require the seeded top run when
  the EDA environment is available.

## Verification layers

| Layer | Scope | Exit evidence |
|---|---|---|
| Specification and baseline | ABI, descriptor validation, source lists, fixed-point and floating-point contracts | SPEC/header consistency, traceability rows, reproducible baseline |
| Block | AXI-Lite, DMA, command processor, SPAD arbiter and compute engines | Independent scoreboard, protocol assertions, boundary/error cases, selected functional coverage |
| Subsystem | DMA–SPAD–compute contention, queues/completion, tile pipeline | Shared-resource ownership, back-pressure, error drain and recovery |
| Top | `ai_accel_top`, AXI-Lite software model, DDR model, command/completion path | Observable result/status/completion, reset/abort behavior, seeded workload |
| Sign-off support | Formal, lint/CDC/RDC, LEC, DFT, synthesis, STA/PPA and board | Tool-specific constraints, reviewed warnings/residuals, reproducible artifacts |

## V1.10 Closure Status (2026-12-18, `7bad77d1` / `asic_product`)

| Area | V1.10 State | Open / Deferred (`R01`–`R08`) |
|---|---|---|
| Stand-alone compute cluster UVM | `asic_product` `8/8` PASS on unified `7bad77d1` RTL; V1.9 `int8` `128/128` PASS (Line `99.40%` after reviewed unreachables, Cond `91.13%`, Branch `94.26%`, 4/4 functional covergroups `100%`) | 19 timing-dependent Matrix lines; top-level arbiter integration belongs to full-chip UVM |
| Top-level UVM platform | Historical V1.7 `uvm_p2_dut_cov_regress` 24/24 PASS (25/25 groups hit, `94.02%`) | `R02`: DUT FSM `37.54%` & V1.7 `uvm_compute_cluster_regress` `80%` gate (`matrix_banked_fault_cancel`, `cplq_full`) remain open |
| Block UVM | Control `9/9` PASS & DMA 32-beat `11/11` PASS on unified `7bad77d1` RTL; DMA default `19/19`, CP 200-seed, FP 220/220 | None blocking V1.10 front-end release |
| Lint / CDC / RDC | SpyGlass `lint_rtl` (`0` Err, `0` unwaived Warn, 41 reviewed waivers incl. SiLU `W287b`), structural `cdc_verify_struct` & `rdc_verify_struct` `0/0` | Pre-layout single-clock structural evidence only |
| Functional GLS (No-SDF) | `300/300` PASS (`1,380` RTL-vs-GLS diff txns `0` mismatches), `7/7` Error-Injection Checker Self-Test PASS | `R06` (LVT timing models), `R07` (SDF GLS) |
| Synthesis, STA, LEC, Power, DFT | DC `2.1 ns` PASS, 5-corner PT Setup `0` viols (`2,085/2,085` ICG Met), Formality `95/96` + Top `SUCCEEDED`, PrimePower `-68.3%`/`-86.0%`, Module DFT `99.19%` ATPG | `R01` (Matrix LEC `432U`), `R03` (Pre-CTS Hold), `R04` (Reset Removal), `R05` (Full-NPU DFT), `R08` (APR/CTS) |

Numbers and evidence locations are in the product baseline. A hit functional
group or an opcode with a predictor is not coverage closure.

## Historical status (2026-10-28 candidate)

The rest of this section describes the RTL of that date and is kept for
traceability. It is not the V1.7 status.

**2026-10-28 exact-candidate status:** candidate
`c0832e5c822de1a03f82751d5ff8f831d0addb98` passed detached clean-worktree
real-top seven-engine UVM on seeds `20261025/20261026/20261027`. Each seed
checked 5,256 memory words with zero mismatch, unknown read, stale epoch or
orphan response; focused coverage was 29/30 (`98.96%`), and UVM severity was
`0/0/0`. Supplemental exact-SHA runs passed 25/25 passive-monitor checker
mutations, 45/45 Matrix size cases, and 120/120 Matrix configuration/workload
cases over three seeds. A 16-seed DMA/FP E2E campaign also passed; all five
AXI AR/AW/W payload/burst assertions had real successes and all three
stall-to-accept cover properties matched. The merged top URG contains DUT,
SVA, testbench and UVM, so it is not a DUT-only closure metric.

Matrix FSM remains 15/15 states and 49/53 transitions. The no-prefetch profile
separately hits `ST_MAC→ST_A_REQ`; the two guard/invariant paths still lack
formal unreachable proof. Partial Line WSTRB semantics, broad legal fault ×
phase × engine × Abort/Reset crosses, and approved P0 error/reset contracts
remain open. The 38-row RTM is still 23 PASS-SCOPED, 13 PARTIAL, 2 BLOCKED_SPEC;
CL-DV-v1.0 remains on hold. See the [Execution RTM](../compute_cluster/COMPUTE_CLUSTER_EXECUTION_RTM_2026-10-27.md),
[Readiness Report](../compute_cluster/history/COMPUTE_CLUSTER_DV_SIGNOFF_READINESS_2026-10-27.md), and
[Compute Cluster testplan](../compute_cluster/COMPUTE_CLUSTER_UVM_TESTPLAN_ZH.md).

The exact-candidate Matrix benchmark assumes one-cycle behavioral SPAD and
250 MHz only for normalized GOPS arithmetic; it is not SRAM timing or PPA.
Serial/staged Cluster workload remains 1,239→1,070 cycles (1.158×), and
four-task queued execution remains 1,696→1,137 cycles (1.492×). The report does
not claim direct TinyNPU speedup because workload and memory/timer boundaries
are not matched.

The 2026-10-21 [compute run record](../archive/verification_history/COMPUTE_ENGINE_BLOCK_VALIDATION_2026-10-21.md)
and [clean replay record](../compute_cluster/history/COMPUTE_CLUSTER_CLEAN_REPLAY_2026-10-26.md) remain
historical evidence. The 86-descriptor Transformer is a fixed-weight functional
test, not a pretrained-model accuracy comparison. Current RTL ASIC PPA remains
unmeasured.

The A10 workstreams G0/V1–V5 remain tracked separately in the RTM. Full-domain
FP parity-to-`ST_WRITE` exclusion is now proven for all nonzero 16-bit lengths
under the documented legal-input contract. Cutoff validity is separately
proven under the response-index bound; the progress-bound proof and the
unassisted combined lifecycle aggregate remain open. The top now allows one active
command per compute engine, with CMDQ-order completion retirement. Directed
Matrix+SFU overlap, same-engine serialization, response routing, ordered
completion, and abort/drain pass; exhaustive engine-pair coverage and formal
properties for the new dispatcher remain open. Other open items include
residual DUT condition/toggle/code coverage, broader fault × abort × reset
combinations, complete Cluster REQ coverage, full LEC/DFT closure, and
post-layout/board evidence. The selected Compute Cluster fixed-SHA manifest has
passed; it does not cover the full A10 workstream.

## Canonical entry points

| Scope | Command |
|---|---|
| Stand-alone compute cluster UVM (112 runs, coverage merge) | `make -C dv/subsystem/compute_cluster/sim regress RUN_STAMP=<tag>` |
| Selected five-engine cluster regression | `make -C dv/subsystem/tensor_datapath/sim cluster_regress` |
| Real-top seven-engine Cluster UVM (three seeds) | `make -C dv/uvm/sim uvm_compute_cluster_regress COMPUTE_CLUSTER_UVM_SEEDS='20261025 20261026 20261027' COMPUTE_CLUSTER_UVM_OUT=/tmp/nmaforge_cluster_closeout_multiseed_20261026` |
| Matrix depth/prefetch/cache comparison | `make -C dv/block/compute/matrix/sim matrix-config-comparison SEED=20261025 MATRIX_CONFIG_OUT=/tmp/nmaforge_matrix_config_c0832e5_20261025` (repeat for `20261026/20261027`; see candidate RTM) |
| Transformer top workload | `make -C dv/subsystem/top_smoke/sim ai_transformer` |
| Top smoke | `make -C dv/subsystem/top_smoke/sim ai_smoke` |
| Seeded top regression | `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` |
| Command processor UVM | `make -C dv/block/command_processor/uvm regress` |
| Control UVM | `make -C dv/block/control/sim uvm_regress` |
| DMA UVM | `make -C dv/block/dma/sim uvm_regress` |
| Top-level UVM platform, DUT-only coverage | `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=<outside-tree-dir>` |
| Top-level X-propagation | `make -C dv/uvm/sim uvm_xprop` |
| SpyGlass | `cd dv/spyglass && ./run_spyglass_a8.sh {lint\|cdc\|rdc\|all\|dual_cdc\|dual_rdc}` |
| VC Formal compute-cluster serial dispatch | `make -C dv/subsystem/tensor_datapath/formal run` |

Use private PDK/SRAM inputs only from the approved EDA environment. Keep
generated simulator, coverage, and implementation output outside the public
source tree. The A10 RTM and owning reports document the exact status and
limitations for each flow.

## Status terminology

- **Pass:** the named target completed and its checked expectations matched.
- **Partial:** selected checks passed, with listed requirements or coverage
  still open.
- **Blocked:** the required tool or environment did not permit a result.
- **Closed:** all stated acceptance criteria have reproducible evidence and
  residuals are dispositioned. A green smoke test alone never means closed.

The A10 RTM also has G0/V1–V5 workstream labels. Those are not the verification
layer names used above.
