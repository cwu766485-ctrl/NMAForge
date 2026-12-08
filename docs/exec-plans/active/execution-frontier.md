# NMAForge execution frontier

Status: 2026-12-07 night · `main` at 9c9c322d (V1.7.1, PR #15) · research branch
`research/nmaforge-v1.7.1-400mhz` at 0fbfc425 · Configuration and results:
[product baseline](../../PRODUCT_BASELINE.md)

## Current baseline

- **V1.7.1 (`main`).** RTL regressions pass. The ASIC configuration
  (`ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0`) is synthesized as a full top and
  closes 250 MHz pre-layout setup at all five corners. These are pre-layout
  results with an ideal clock, not sign-off.
- **250 MHz margin.** An over-constrained run (DC at 3.6 ns, PT at 4.0 ns,
  SVT) gives setup WNS:

  | Corner | ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C |
  |---|---:|---:|---:|---:|---:|
  | WNS (ns) | +0.280 | +0.526 | +1.093 | +1.179 | +1.160 |

  The register-to-register WNS is +0.400 ns. Area is 1,712,043 µm², with no
  design-rule violations.
- **Still open on `main`.**
  - Coverage is not closed. `uvm_compute_cluster_regress` stops at its 80 %
    coverage gate. A clean `origin/main` worktree gave the same 80 % again on
    2026-12-07.
  - Two RTL bugs were found by the stand-alone cluster UVM (F1 and F2 below).
    The fixes are on a local branch and are not merged yet.
  - Not formally re-proven.
  - Hold and reset-removal are open, because the clock is ideal.
  - LEC, DFT and place and route have not been run.

## Work in progress (local branches, not pushed)

| Branch | Worktree | Commit | Content |
|---|---|---|---|
| `feature/compute-cluster-uvm` | `NMAForge-ccuvm` | b8a8606e | Stand-alone UVM for `ai_accel_compute_cluster`, TP01–TP21 |
| `fix/cluster-fault-drain-gemv-wide` | `NMAForge-fix` | 1a9c7e37 (WIP) | RTL fixes for F1 and F2 |
| `chore/asic-layout` | `NMAForge-asic` | 7eefb93a | Moves the ASIC flow under `asic/` |

### Compute cluster UVM (`dv/subsystem/compute_cluster/`)

- The DUT is the cluster alone, driven through a reactive SPAD model. That
  model controls back-pressure and latency, and injects protection and parity
  faults.
- **Checks:**
  - Golden-model results.
  - Request-stability SVA.
  - A write ledger: every byte written must be an expected result byte.
  - A fault ledger: no new result write starts after a fault.
  - Early done: accepted reads must be drained before done.
  - Reset quiet.
  - A checker self-test.
- **Strategy: constrained random first, directed tests for corner cases.**
  - `ccl_mixed_test` (TP17/TP18) is the main test. Each run makes 150 launches
    over all 26 opcodes, with random faults, aborts and resets. Meanwhile a
    thread switches SPAD back-pressure between four phases (normal, slow,
    bursty, starve).
  - The directed tests are:
    - TP19: back-to-back launches.
    - TP20: SPAD upper bound.
    - TP21: illegal configurations.
- **SPEC change (owner decision, 2026-12-07).** An engine that has detected a
  SPAD fault may withdraw requests that have not been accepted yet. Accepted
  reads must still drain.
- **Results with the fixed RTL** (throwaway merge branch in `NMAForge-verify`):
  - Before TP17–TP21: `make regress` gave
    `CCL_REGRESS_PASS runs=48`, and seeds 6–30 of the fault tests passed
    175/175.
  - With TP17–TP21 added, `ccl_mixed_test` fails 3 of 10 seeds (4, 8, 9). All
    three are SFU result mismatches (0x35, 0x38, 0x39). These are new, and not
    yet triaged.

### RTL bugs F1 and F2 (`fix/cluster-fault-drain-gemv-wide`)

- **F1: done is reported before accepted reads drain.**
  - On a fault (watchdog, protection, parity or abort), the scalar, CNM,
    Conv, KV and SFU engines left the error state without waiting for
    accepted SPAD reads to return.
  - CNM also did not stop its lane controllers. They kept running after done,
    which corrupted the next CNM command without any error being reported.
  - Fix: each engine counts its outstanding reads and retires only after they
    drain. CNM adds a drain state that stops the lanes.
- **F2: wrong results for 0x52 GEMV with M>4 and N>16.**
  - The GEMV B cache in M>4 mode had no column-tile tag, so column tile 1
    reused panel 0.
  - Fix: that mode is limited to N≤16.
- **Gates on the fix branch:**
  - 19/21 passed first time.
  - `cnn_kv` then passed after one block-TB change. The TB had required done
    while it held an accepted read. The check now requires done only after
    the read drains; no check was removed.
  - `cluster` fails at the same 80 % coverage as `main`.
  - SpyGlass lint is running.

## 400 MHz research line (not for merge)

`research/nmaforge-v1.7.1-400mhz` explores 2.5 ns. It is pushed for record
only and is not merged into `main`.

- **Before the RTL changes.** The netlist passed PT at 2.5 ns (SVT+LVT;
  DC at 2.3 ns) with little margin: ssg −40C WNS +0.045 ns. A PT probe at
  2.3 ns found 12,502 violating endpoints, worst −0.141 ns.
- **Batch 1 (0b814333).** Pipelines SFU normalization and LayerNorm, and
  dispatcher decode. Also fixes the FP16 subnormal conversion in the UVM
  reference model.
- **Batch 2 (0fbfc425).**
  - Registers the Matrix MAC products.
  - Registers the tile geometry.
  - Decouples the Matrix overlap-buffer enable.
  - Registers the SFU repack geometry.
  - Rewrites the protection limit comparison.
- **Verification.** Both batches pass the block, top and UVM gates and
  SpyGlass lint. Batches 1+2 together cost at most +0.53 %
  end-to-end cycles (digits; H16 command +0.81 %, short kernels a fixed 1–5
  cycles), so wall-clock speedup at 400 MHz is 1.56–1.60×. Matrix sweep:
  165/165 golden PASS, cycle delta median +0.52 % (range −1.43 % to +5.56 %,
  worst on 4×4/8×8 arrays); 16×16 runs 32×32×64 at 90.9 GOPS (400 MHz)
  against 58.0 GOPS (250 MHz). Data: `benchmark/v171_400mhz_perf_comparison.csv`
  and `benchmark/v171_400mhz_matrix_sweep_comparison.csv` on the research
  branch (uncommitted); run logs in `syn/out/perf/{base250,base250_matrix,r400c}`.
- **r9 result (`r9_top_2p5ns_margin`, 0fbfc425).** DC at 2.3 ns (SSM40,
  MVT, `-no_autoungroup`, DC V-2023.12-SP1) ran 18:39–21:35 (2.92 h,
  unmapped=0). Five-corner PT at 2.5 ns (PT V-2023.12-SP2, derate 1.0) ran
  21:35–21:44. Pre-layout, ideal clock.

  | Corner | ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C |
  |---|---:|---:|---:|---:|---:|
  | r8 setup WNS (ns) | +0.045 | +0.173 | +0.505 | +0.585 | +0.558 |
  | **r9 setup WNS (ns)** | **+0.163** | **+0.234** | +0.506 | +0.586 | +0.559 |
  | r9 reg2reg WNS (ns) | +0.200 | +0.302 | +0.836 | +1.205 | +1.100 |

  - No setup-violating endpoints at any corner. The worst corner (ssg −40C)
    gains 118 ps over r8.
  - Area is 1,732,935 µm² (r8: 1,724,157 µm², +0.5 %).
  - Design rules: max_transition 0 and max_capacitance 0 (r8: 1 and 2).
    There are 4 max_fanout violations: `command_processor_u/n3916` (46/32)
    and three nets at 33/32 in Matrix and SFU.
  - Hold is negative at every corner (worst −57 ps, about 60k endpoints at
    the SS corners). This is expected with an ideal clock and no hold fixing.
- **r9 2.3 ns probe (`r9_probe_2p3`).** PT on the r9 netlist at 2.3 ns,
  SSM40 only, ran 2026-12-07 22:48–22:50: setup WNS +0.000001 ns, 0
  violating endpoints (reg2reg WNS +0.000001 ns). `r8_probe_2p3.log` had
  12,502 violating endpoints, setup WNS −0.155 ns, TNS −636.6 ns. The r9
  netlist closes the DC target exactly at ssg −40C, with no spare margin
  below 2.3 ns.
- **r9 derate probe (`r9_derate110_2p5`).** Five-corner PT on the r9 netlist
  at 2.5 ns with `NMA_PT_DERATE=1.1` (late data-path cell delays ×1.1, a
  stand-in for wire delay), ran 2026-12-07 22:54–23:10.

  | Corner | ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C |
  |---|---:|---:|---:|---:|---:|
  | setup WNS (ns) | **−0.016** | +0.096 | +0.471 | +0.559 | +0.529 |
  | violating endpoints | 2,945 | 0 | 0 | 0 | 0 |

  - ssg −40C misses by 16 ps (TNS −21.8 ns). The violators are spread over
    many blocks: DMA 877, Matrix 867, SFU 501, KV 265, command processor 197,
    scratchpad 112, others below 35. This is a broad wall of near-critical
    paths from the 2.3 ns DC target, not one deep path.

## Next actions

1. Triage the three SFU mismatches from `ccl_mixed_test` (seeds 4, 8, 9 on the
   fixed RTL). Decide whether they are RTL, reference-model or test-environment
   issues.
2. Finish the fix branch:
   - Wait for the SpyGlass lint result.
   - Replace the WIP commit with a final commit and an update-log entry.
   - Ask the owner before pushing or opening a PR.
3. Finish the cluster UVM branch:
   - Rerun `make regress` with the fixed RTL.
   - Fill in the TESTPLAN results and coverage.
   - Ask the owner before pushing.
4. 400 MHz r10: DC at 2.2 ns, five-corner PT at 2.5 ns, then the ×1.1 derate
   probe, all queued by `bash syn/out/start_r10.sh` (uses
   `syn/out/queue_margin.sh`, which now runs the derate probe in
   `<run>_derate11`; checked with a one-corner run on r9). About 3.5 h.
   If ssg −40C still fails under derate, do an RTL batch only for the
   remaining paths, starting with the command processor (max_fanout 46/32).
   Commit the r9/performance update-log entry and the two CSVs on the
   research branch (owner approval before pushing).
5. `chore/asic-layout` (bcde3865): DC elaboration from the new paths passes
   (`asic/out/layout_elab_check`, 0 errors) with the same audit as
   `r8_top_4ns_margin` (38 macros, 0 latches, 107,689 flops). Remaining:
   - Push and open a PR, after asking the owner.
   - After the merge, move `syn/out` (3.9 GB) and `syn/private` in this
     worktree under `asic/`, then point `NMA_OUT_ROOT` in the queue scripts
     there.
   - Then revert the uncommitted frontier edits in the main worktree.
6. Bring the FP16 subnormal fix in `ai_accel_reference_model.svh` to `main` as
   a separate small PR. `main` has the same model bug; the RTL is correct.
   This needs owner approval.
7. On `main`, fix or disposition the open DV gates:
   - The Matrix `product-opcode-mutation-regress` script points to a removed
     source line.
   - The `core-prefetch-handoff-regress` grep expects `array=4`.
   - The compute-cluster 80 % coverage gate (`matrix_banked_fault_cancel` and
     `cplq_full` are never hit).
8. Before sign-off: floorplan, clock-tree synthesis and hold fixing, a reset
   tree for `aresetn`, post-route STA, LEC, DFT and SAIF-based power. See
   section 9 of the product baseline.

## Open verification work

- DUT code coverage and the functional groups below 100 %. For the cluster,
  the stand-alone UVM gives line 81 %, branch 81 % and FSM 51 %, measured
  before TP17–TP21.
- VC Formal on every block whose RTL changed in V1.7, including the Matrix
  proofs behind the FSM coverage exclusions.
- FP block suite on V1.7, and the dual-clock CDC/RDC flow if that path continues.

## Definition of done

A step is complete when its command, commit, tool version and result are
recorded in [the update log](../../project_update_log.md) and the product
baseline is updated.

## Earlier records

[Frontier history to 2026-12-04](../archive/EXECUTION_FRONTIER_HISTORY.md) ·
[branch archive](../archive/BRANCH_ARCHIVE_2026-11-25.md) ·
[FP extension history](../archive/FP_EXTENSION_HISTORY.md)
