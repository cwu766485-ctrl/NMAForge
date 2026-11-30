# Project update log

## Lint, CDC, and RDC full convergence — 2026-11-30

Completed full RTL Lint, CDC, and RDC convergence on branch
`integration/nmaforge-v1.5_lint_cdc_rdc` using SpyGlass V-2023.12-SP1, VCS
V-2023.12-SP1_Full64, and VC Formal V-2023.12-SP2 (pre-layout / pre-signoff RTL
evidence; Product Top keeps `VCS` behavioral RAM and `SPAD_WORDS_PER_BANK=256`).

- **Product Top Lint** (`cd dv/spyglass && bash ./run_spyglass_a8.sh lint`):
  0 Fatal, 0 Error, **0 Reported Warning**, 21 exact single-process FSM waivers
  (`STARC05-2.11.3.1`, 0 regex/wildcard in `dv/spyglass/a8_lint_waivers.swl`),
  3 Infos; `dv/spyglass/lint_baseline.json` locked to `0` (`increases=0`).
  Eliminated all 114 `W415a`, 124 `STARC05-2.2.3.3`, and 56 `W426` warnings in
  RTL (including removing `ai_parallel_compute_dispatcher.v` state-mutating tasks
  and in-source pragma, and adding missing `default:` state recovery to
  `ai_conv3x3_linebuffer_core.v` and `ai_kv_cache_engine.v`).
- **Product Top CDC** (`bash ./run_spyglass_a8.sh cdc`):
  0 Error, **0 Warning**, 37 Infos (`filter_unused_synchronizer` restored under
  `a8_static.prj` `cdc/cdc_verify_struct`; external synchronous `aresetn` release
  contract documented in `docs/spec/SPEC_ZH.md`).
- **Product Top RDC** (`bash ./run_spyglass_a8.sh rdc`):
  0 Error, **0 Warning**, 31 Infos in 50s (`report_all_reset_cross no` under
  `a8_static.prj` `rdc/rdc_verify_struct` avoids enumerating 32,768 unreset
  behavioral SRAM flops while checking all inter-reset-domain crossings).
- **Dual-Clock CDC & RDC** (`bash ./run_spyglass_a8.sh dual_cdc` / `dual_rdc` +
  `vcf -batch -f dv/block/cdc/formal/run_cdc_datahold.tcl`):
  - `ai_async_fifo.v` derives `wr_ptr_bin`/`rd_ptr_bin` combinatorially from Gray
    pointers; `cdc_dual_clock_constraints.sgdc` stops false inter-FIFO coherency
    at `event_buffer_u.valid_r`.
  - `cdc/cdc_verify`: `Ac_conv01 = 0`, **4/4 `Ac_conv04` PROVED**,
    **2/2 `Ac_cdc01a` PROVED**, 0 failures; the two bounded `Ac_datahold01a`
    checks are supplemented by VC Formal **12/12 unbounded `PROVEN` (non-vacuous)
    + 6/6 `COVERED`** on `ai_ctrl_compute_cdc` (`DEPTH=16`).
  - `rdc/rdc_verify_struct`: 0 Error, **0 Warning**, 84 Infos in 15s (keeping
    `report_all_reset_cross yes` with exact `reset_filter_path` on
    `command_fifo.mem` and `completion_fifo.mem`).
- **Regressions**: `make ai_cnm_signoff` (`TEST PASS`), `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`
  (`TEST PASS`, 686.29 us), `dv/block/cdc/sim` (`shell_run`, `command_path_run`),
  `ai_async_fifo*` / `ai_ctrl_compute_cdc` / `ai_dma_run`, `fp` (`add-test`,
  `dot-uvm-test`), `matrix` (`core-random-test`), `control` UVM, `dma` UVM,
  `parallel-uvm-regress` (3 seeds, 21/21 pairs, 0 UVM error/fatal), and
  `dv/uvm/sim` `make uvm_compile` all passed.

## Current-tree lint verification — 2026-11-29

Re-ran the lint goal on the current worktree after connecting the DMA live read-window
observability ports at `ai_accel_top`. The command
`cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash
./run_spyglass_a8.sh lint` completed with 0 errors, 343 warnings, and 3 infos.
The checked-in rule/file baseline remained at 397 warnings with `increases=0`.
The six CNM benchmark counters and the two DMA live counters are now consumed through
real hierarchy-level observation ports. This removed all current `W287b` and `W528`
findings without a broad waiver or a dead lint-only net.

`cd dv/subsystem/top_smoke/sim && make ai_smoke` remains `TEST PASS`. The remaining
warning classes are `W415a` (141), `InitValUsingNBA` (124), `W426` (56),
`SepStateNextLogic` (21), and `AsyncResetOtherUse` (1). No lint or CDC sign-off claim
was added.

## SpyGlass configuration correction — 2026-11-29

Corrected the SpyGlass V-2023.12-SP1 project methodology selection to use
`current_methodology`. The dual-clock project now uses `distributed_fifo yes` and no
longer defines `VCS`; the single-clock lint project retains `VCS` for its behavioral
scratchpad model. Re-ran all three goals in an isolated work directory linked to the
current worktree.

Lint reported 0 Fatal / 0 Error / 351 Warning / 3 Info, with 397 baseline warnings and
no rule/file increases. Single-clock CDC reported 0 Error / 1 Warning / 37 Info, with
zero unsynchronized crossings and zero convergences. The remaining warning is
`Reset_sync04` on the two same-clock reset paths listed in `dv/spyglass/LINT_TRIAGE.md`.
Dual-clock setup reported 0 Error / 0 Warning / 13 Info. Its structural goal reported
0 Error / 4 Warning / 96 Info, with zero unsynchronized crossings and zero convergences.
All four warnings are `Ac_conv04` and state `Gray encoding check:DISABLED`.

VCS V-2023.12-SP1 regressions passed in isolated copies of the current source tree.
Top smoke with four random cases and the 20-case seed-12345 run both ended in `TEST PASS`.
The four FIFO/CDC targets passed, including 256 accepted and received random FIFO items.
The command-path regression passed with two commands, two launches, two events, eight
completion words, and zero errors/overflow. Its compile log includes `TFIPC` for an
unconnected testbench port. Logs are in `/tmp/nmaforge-sg-verify.THmQ8i/` and
`/tmp/nmaforge-cdc-path-verify/`. These runs are dirty-worktree evidence and do not
constitute CDC sign-off.

## Dual-clock CDC warning closure — 2026-11-29

Re-ran the dedicated dual-clock command-path flow with SpyGlass V-2023.12-SP1 using
`cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh dual_cdc`.
The setup goal reported 0 Error / 0 Warning / 13 Info. The structural goal reported
0 Error / 4 Warning / 96 Info, with 0 unsynchronized crossings and 0 convergences.

The only remaining findings are four `Ac_conv04 Control Bus Gray Encoding` warnings on
the command/completion FIFO synchronized Gray-pointer buses. Each report says
`Gray encoding check:DISABLED`. The exact paths and the tool limitation are recorded in
`dv/spyglass/LINT_TRIAGE.md`. FIFO SVA, randomized FIFO/reset tests, and the independent
command-path regression remain the functional evidence. During this rerun, the FIFO SVA
stage-order checks were given a two-cycle local reset-release warm-up to avoid sampling a
partially repopulated synchronizer. The focused command
`cd dv/subsystem/top_smoke/sim && make ai_async_fifo ai_async_fifo_random ai_async_fifo_reset ai_ctrl_compute_cdc AI_SEED=12345`
then passed all four targets. This result is not a CDC sign-off.

## Lint P1/P2 current review — 2026-11-29

The final lint report is `dv/spyglass/a8_static/consolidated_reports/ai_accel_top_lint_lint_rtl/moresimple.rpt` with 0 Fatal / 0 Error / 343 Warning / 3 Info. The DMA
`rd_outstanding` and `rd_highwater` signals are connected to explicit top-level live
observability ports, while the six CNM benchmark counters remain connected through the
compute-cluster observation path. The report now contains no `W287b` or `W528`.

The remaining P1/P2 review is therefore limited to the scheduler task assignment,
sequential default-assignment, single-process FSM, and reset-classification findings.
They remain open for focused functional review and are not hidden with a broad waiver.

## Lint/CDC P1/P2 follow-up — 2026-11-28

Continued warning reduction on the active RTL. SpyGlass V-2023.12-SP1 lint ran with
`cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh lint` and reported 0 Fatal, 0 Error, 359 Warning, and 4 Info. The baseline checker reported `baseline=397; increases=0`.

The change set preserves the per-engine busy signals and reconstructs the packed view at the top, removes unused SFU divider/square-root ports, reuses matrix-array lane0 selected outputs in the matrix core writeback path, and removes an integer bit-select warning in the scratchpad mux. `make ai_smoke` passed with `TEST PASS`, and `make core-random-test` passed with `MATRIX_CORE_RANDOM_PASS cases=18 faults=35`.

Remaining W528/W287b items are documented in `dv/spyglass/LINT_TRIAGE.md` and remain subject to ABI/SVA ownership review. No lint or CDC sign-off claim is made.

## Round 27 — incomplete session

Prepared historical baseline extracts and an incomplete review at `docs/benchmark/NMAFORGE_V2_ROUND27_ARCHITECTURE_FREEZE_REVIEW.md`. Withdrew unsupported LayerNorm phase allocations; phases remain unmeasured. Corrected large GEMM historical read traffic to 6,144 B. No RTL experiment, simulation, synthesis, freeze decision, commit or push completed. Historical extraction uses `git show 800c5b0:<artifact-path>`. Git metadata writes failed with read-only `.git/index.lock`; escalation was aborted.

## NMAForge V1.2 P0 — 2026-11-24

On research branch `feat/shape-adaptive-gemv-v2`, committed capacity-aware Compute Cluster UVM fixture allocation at source SHA `c668479570e182e833146fd4a5f1d15bd06daf6c`. Reproduced the historical 128 KiB `CLUSTER_MEMORY_EMPTY` cause at SHA `f919bb787dab1a4e3bef44b5308ead56d6e77b72` (fixture write `0x7d000` returned SLVERR before an engine transaction). Read `SPAD_INFO`, allocated 46 bounded/disjoint regions and passed three seeds at each 128/256/512 KiB configuration, with 5,368 compared words per seed and zero mismatch/unknown/stale/orphan responses. The exact capacity commands and log hashes are in the P0 manifest. Also ran `make ai_smoke AI_RANDOM_CASES=4 AI_SEED=12345 SEED=20261124` and `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`; both exited 0. Historical 64×64×64 GEMM and 1×64×64 GEMV cycle-profile replay is SHA-bound to `49441dfafa130731c822c43bf2e500023e58423c`; it is not current Product Top timing. See [P0 run report](verification/NMAFORGE_V1_2_P0_RUN_REPORT.md), [run manifest](../benchmark/representative/v1_2/p0/run_manifest.json), and the addendum in the [Compute Cluster RTM](verification/COMPUTE_CLUSTER_EXECUTION_RTM_2026-10-27.md). Full V1.2 remains open.
