# NMAForge execution frontier

## V1.11 RC2 checkpoint recovery — 2026-12-22

The corrected 100 MHz implementation was interrupted by Windows shutdown on
December 21 during routing. At 17:41 CST on December 22, a single Vivado
2026.1 process resumed Default routing from the SHA256-verified physopt DCP
with two threads in a new Windows D: directory. The five-minute native
resource/progress monitor is active. Final routed timing and matched XSA
export are pending. See [timing closure](../../verification/timing_closure.md).
The independently validated 75 MHz RC1b package, including the actual A53
benchmark ELF and offline deployment checks, remains available. Board tests
remain BOARD REQUIRED.


## Phase 12 active — 2026-12-19

Phase 10/11 pushed at `b129f91f`. Phase 12 on the same V1.11 branch.
Actual OOC and full-board implementation routed at nominal 100 MHz. OOC
WNS -3.631 ns, board WNS -2.602 ns; both FAIL setup closure. Board BIT
produced with zero DRC errors, routed no-clock/unconstrained internal
endpoints zero. Final BIT/XSA/LTX/PSU_INIT exported; actual matching XSA BSP/FSBL and 8/8
A53 ELF build PASS. Diagnostic RC ZIP generated, release BLOCKED.
Vitis 2026.1 Standalone platform, FSBL and 8/8 real A53 preliminary app ELF
builds PASS. OCM hello attempted and overflowed, DDR fallback passed.
RTL focused replay 3/3 each for 512 KiB and 128 KiB, Host Mock fixed model
fixture 12/12 PASS, offline test 15/15 on Linux and Windows. Actual internal
ILA probe audit 21/21 PASS. DSP mapping root cause reproduced: 4x4 OOC baseline 0 DSP, 2386 LUT;
signal attribute candidate 16 DSP, 1204 LUT. VCS focused array 4/4 and top
smoke PASS. 16x16 isolated OOC baseline 0 DSP / 31821 LUT, candidate
256 DSP / 15982 LUT PASS. 100 MHz board implementation with 8-thread
budget and Performance_Explore is running under a bounded monitor. Product
accelerator synthesis PASS: 157725 LUT, 65276 FF, 377 DSP, 131 BRAM
(baseline 174833 LUT, 69377 FF, 121 DSP, 131 BRAM).
Shared Matrix overlap epilogue candidate: 110155 to 52106 LUT in isolated
Core synthesis; 18/18 cycle parity, full models 4/4 bit-exact. Integrated
for the next distinct 100 MHz board build. DSP-only board placement completed; 45-minute
physical-optimization cutoff at 20:12 with estimated WNS -2.124 ns.
Route NOT RUN and placed checkpoint retained. A finite native Windows queue
starts the DSP+shared-epilogue board and checks actual routed timing.
Actual combined product IP synthesis PASS: 106785 LUT (-38.9%), 67333 FF,
377 DSP, 131 BRAM. 512 KiB board route completed FAIL WNS -2.259 ns, WHS +0.011 ns, DRC
0; diagnostic DCP/BIT saved, negative timing export cleanup stopped for
low memory. Next Matrix response arithmetic/extent/epilogue equivalent
optimization validated (Formality 64/64, VCS Core, top smoke, 128K full
models 4/4). Independent 128 KiB 100 MHz ILA-on build queued.
128 KiB board routed FAIL WNS -1.355 ns, TNS -18820.039 ns, WHS +0.012 ns,
THS 0, zero DRC/routing errors and zero unconstrained internal endpoints.
The Matrix response-validation/arbiter path is the physical bottleneck.
75 MHz explicit backup support passed 16/16 offline deployment tests;
actual backup implementation and 100 MHz timing closure remain open.
75 MHz backup (`6087ca7`) launched with a routed incremental reference. The
next 100 MHz candidate caches independent Matrix address-check offsets at
request accept, retaining the response context/tag comparison. Actual
Formality arithmetic 32/32, Matrix Core two seeds 36/36, 3,914 response
checks, cycle parity, top smoke and full 128 KiB model checks 4/4 PASS.
New physical implementation remains pending.
75 MHz 128 KiB ILA-on actual board route PASS (WNS +1.966 ns, WHS +0.012 ns,
TNS/THS 0; DRC/routing errors and unconstrained internal endpoints zero).
Post-bitgen cleanup cutoff and recovery export/review PASS; actual XSA
74,999,252 Hz, matched BIT/PSU_INIT. Actual A53 BSP/FSBL and 8/8 ELF build
and review PASS. Fallback RC1 archive and Linux/Windows Preflight/DryRun
PASS, board BOARD REQUIRED. Next 100 MHz candidate (`141f1556`,
timing-focused incremental) launched at 04:41.
Latest candidate 512 KiB full models 4/4 PASS. Actual 100 MHz synthesis
estimated WNS/TNS -1.239/-1284.145 ns, 104018 product-IP LUT. After correcting
Vivado 2026.1 directive options, incremental legality checking failed with
EXCEPTION_ACCESS_VIOLATION (route NOT RUN). Fresh nonincremental
Performance_Explore implementation of the synthesized candidate launched.
Explore and AlternateCLBRouting failed congestion; AltSpreadLogic_high
completed route WNS -0.655 ns, TNS -1729.554 ns, WHS +0.003 ns, DRC 0.
100 MHz primary release BLOCKED; 75 MHz fallback RC1 PASS, board BOARD REQUIRED.
No-ILA independent 100 MHz route is running. Next local writeback pipeline and
GEMV predicate candidate: Formality 1/1, Matrix Core 36/36, 80 faults, 51,948
payload checks, top smoke, 128/512 KiB full-model replays 8/8 PASS.
Measured M3 observed execution intervals unchanged in both profiles.
FP32 adder optimization: accumulator OOC WNS -2.746 to -0.242 ns;
Formality 32/32 equivalent; FP32 golden/accumulation and UVM 220/220 PASS.
See [Phase 12 readiness](../../verification/V1_11_FPGA_DEPLOYMENT_READINESS.md).

## Active branch — 2026-12-18

V1.11 on `nmaforge_v1.11_fpga_prototyping_software_validation`
(starting commit `3fba472e`, working-tree results). Phase 8/9 closure
preserved. Phase 10 implements checked driver ownership/ranges, guarded
SPAD objects and M0–M4 Runtime modes; Phase 11 provides observed model
cycle/AXI/queue and layer accounting. No design RTL edits. V1.10 frozen
at `d6e96311`; V2.0 multi-clock architecture remains outside this work.

- Completed: Host Mock, independent DV timing fix, ASIC/FPGA guarded full
  model ablation (20/20 per profile), execution seed (10/10 per profile),
  14/14 threshold/batch/ownership/overlap/recovery scans per profile,
  ASIC threshold-128 tuning (2/2), original Phase 9 entry (2/2) and
  Phase 4 operators. Latest original 300 and Phase 8 1,000 replay passed.
- Final focused range/gather/M4 recovery gates 4/4 ASIC and 3/3 FPGA
  pass. Main ablation has 60/60 plus 2/2 tuning, 248 layer comparisons.
- Measured ASIC seed 20261218: M3 GPT 2.1549x, ViT 2.1516x relative
  to matched M0; M4 overlap 21,008/19,436 cycles, slightly slower than M3.
- [Phase 10 report](../../verification/V1_11_PHASE10_RUNTIME_OPTIMIZATION.md)
- [Phase 11 report](../../benchmark/V1_11_PHASE11_PERFORMANCE_REPORT.md)
- [Runtime ablation](../../benchmark/V1_11_RUNTIME_ABLATION.csv)
- [Layer performance](../../benchmark/V1_11_LAYER_PERFORMANCE.csv)
- [SPAD memory map](../../benchmark/V1_11_SPAD_MEMORY_MAP.md)
- [Phase 8 report](../../verification/V1_11_PHASE8_SW_CLOSURE_REPORT.md)
- [Phase 9 report](../../verification/V1_11_PHASE9_FULL_MODEL_RTL_REPORT.md)
- [Historical performance baseline](../../benchmark/V1_11_PERFORMANCE_BASELINE.csv)
- Evidence: `runs/v111_phase10_1218/` and `runs/v111_phase8_phase9_20261218/`
  (local, ignored). Remaining physical evidence: platform DDR/cache
  integration, FPGA board, ASIC PPA/LEC. No new measured claims in those domains.

## Historical branch context

Status: 2026-12-12 · `main` at 9c9c322d (V1.7.1, PR #15) · **PR #16 open:
`nmaforge-v1.7.2-400mhz` 23715fde** (V1.7.2 + V1.9 timing, RTL `7bad77d1`) ·
V1.8 (LEC, SAIF power, clock gating) on local `nmaforge-v1.8-asic-lec-power`
e4480e97, not pushed · Configuration and results:
[product baseline](../../PRODUCT_BASELINE.md)

## Latest state (resume here) — 2026-12-12 18:00

- **PR #16 is ready for the owner to merge.** Head 23715fde; all gates rerun
  on RTL `7bad77d1` (table in `docs/project_update_log.md`, "V1.7.2 head
  gates on the V1.9 RTL"). 400 MHz pre-layout timing from r14v19: setup WNS
  ×1.1 worst +0.151 ns (ssg −40C), 0 violations; hold left for CTS.
- **V1.8 results** (plan: [v1.8-asic-lec-power.md](v1.8-asic-lec-power.md),
  progress table; all on `7bad77d1`, DC 2.1 ns SSM40 MVT
  `-no_autoungroup -retime`, PT 2.5 ns):
  - r16 (`r16_top_2p5ns_dc2p1_v19base`, no clock gating) reproduces r14v19
    exactly (area 1,758,844 µm², same STA).
  - r15 (`r15_top_2p5ns_dc2p1_v19cg`, `NMA_CLOCK_GATING=1`): 2,082 ICGs,
    99.09 % of registers gated, area −2.7 %, setup unchanged.
  - qdma SAIF power at TT25: r16 135.9 mW → r15 24.9 mW (−82 %, clock
    network 122.4 → 10.2 mW). Registers annotated 84 %: below the 98 %
    acceptance, so this compares r15 with r16 only. qdma leaves the matrix
    idle; decode/DeiT SAIF not wired.
- **LEC (not passed yet).** Findings so far on the r15 netlist:
  - Full-chip SVF processing completes (9,071 guides, 10 rejected) when
    Formality does not swap; it took 3.3 h with swap, 51 min without.
  - Full-chip match completes: unmatched are 64 reference DFFs
    (`tensor_matrix_u/a_stage_words_r`) and the 2,082 implementation ICG
    latches (expected).
  - Full-chip verify was OOM-killed (4 cores fork ~12 GB workers; WSL limit
    20 GB). Next full-chip try: WSL `memory=26GB`, `NMA_FM_CORES=1`.
  - Block mode (full read, `set_reference_design`/`set_implementation_design`
    on one sub-design; script in the session scratchpad, to be folded into
    `asic/lec/fm.tcl` as `NMA_FM_SUB`): MAC array 18,945/18,945 DFF points
    pass; the 6,241 failing points are all output ports left undriven by DC
    boundary optimization (`accumulator_vector` bits 7–30, `selected_*`),
    so block results are diagnostic, not a sign-off.
  - Running now: block LEC of `compute_cluster_u` (2 cores, verify timeout
    1:35, hard stop 20:50), reports in
    `asic/out/r15_top_2p5ns_dc2p1_v19cg/lec_blk/cluster/`.
- **Branches.** Merged into PR #16 and safe to delete locally:
  `feature/compute-cluster-uvm`, `integration/merge-20261209`,
  `nmaforge-v1.9-timing-wip` (worktree `NMAForge-v19w`). Worktree
  `NMAForge-r11` (old r11 LEC/power) can go. Keep: `nmaforge-v1.9-timing`
  (595aa30f, V1.9 plan doc not yet in PR #16), `nmaforge-v1.9-ccl-cov`
  (other session, TP39/TP40), `research/nmaforge-v1.7.1-400mhz` (one
  frontier-doc commit 3f126aa6 not merged), `NMAForge-lp` (V1.8 runs),
  `NMAForge-v172dv` (until PR #16 merges).
- **Next:** full-chip LEC with 26 GB; per-module LEC of matrix_core and
  SFU (19 rejected datapath guides); check the remaining 16 % unannotated
  registers and the SRAM macro input-pin activity; decode/DeiT SAIF; after
  PR #16 merges, rebase V1.8 onto `main` and push.

## Earlier state — 2026-12-09 17:00

- **Cluster TP35–TP37 (DV only, local commit, not pushed):** SPAD fault ×
  abort/watchdog priority (`ccl_prio2_test`), data/shape edges
  (`ccl_edge_test`), strict `cycle_count`. `make regress RUN_STAMP=int5`:
  123/123 PASS; line 93.41, cond 89.35, branch 92.76, FSM 92.68. Golden fix
  M4 (0x53 linearized N=4). **Open decision O2:** cross-cycle final error
  cause differs per engine (Scalar/CNM/SFU: later abort/watchdog wins;
  Matrix: later parity wins) — SPEC either generalizes "first sampled wins"
  (RTL change in four engines) or documents per-engine behaviour. See the
  cluster test plan.
- The main worktree is now on `nmaforge-v1.8-asic-lec-power` with V1.8 work
  in progress; this commit was made from a separate worktree on
  `nmaforge-v1.7.2-400mhz`.

## Earlier state — 2026-12-09 15:30

- Main worktree is on `nmaforge-v1.7.2-400mhz`; `NMAForge-int` is removed
  automatically once r13 ends.
- **Cluster FSM-arc closure done (local commit, not pushed):** TP34
  `ccl_fsm_close_test` + TP32 variant 2. TP34 found two Matrix RTL bugs,
  fixed in `ai_tensor_matrix_core.v`: CCL-BUG-F8 (0x52 bulk fill wrong after
  the first panel with a word-aligned `dst`) and CCL-BUG-F9 (word-mode bias
  fault completes with reads in flight). `make regress RUN_STAMP=int4`:
  117/117 PASS; FSM 87.62 → 92.68, line 91.87, cond 87.47, branch 91.01,
  functional 100. The 31 remaining FSM items are unreachable or outside the
  product configuration (table in the cluster test plan, section 6).
  Top gates on the fixed RTL: `make ai_smoke`, `make ai_cnm_signoff`,
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345` PASS; Matrix block
  `core-random-regress` (3 seeds) PASS after its SPAD model was made to
  answer denied reads. Matrix `fsm-guards` formal did not finish within
  360 s/1500 s while DC runs (the unmodified RTL does not finish either;
  host overloaded): rerun after r13.
- **V1.8 LEC/power plan:** [v1.8-asic-lec-power.md](v1.8-asic-lec-power.md)
  (branch `nmaforge-v1.8-asic-lec-power`, not created yet; nothing run).
- **r13 does not contain F8/F9** (its tree is RTL `ab25e730`). Its timing
  result still stands for the closure decision; a later resynthesis must
  include the Matrix change (small: one flag, two transitions).

## Earlier state — 2026-12-09 06:00

- Docs refreshed for V1.7.2: README/README_ZH, product baseline, VPLAN,
  verification matrix, bug register (CCL-BUG-F1…F5, F7), compute-engine
  status, synthesis report, PPA report pointer, old cluster test plan pointer.
- **r13 rerun running (started 13:40, expected about 18:15):**
  `bash asic/out/start_r13_v172.sh` (in the main worktree's `asic/out`), run
  `r13_top_2p5ns_dc2p2_v172`, tree **`NMAForge-int`** (this branch, 2074ccb6,
  RTL `ab25e730`), r11 settings (DC 2.2 ns SSM40 MVT `-no_autoungroup`, PT
  2.5 ns, ×1.1 probe). Do not touch `rtl/` or `asic/` in `NMAForge-int` until
  it ends. The first r13 (590967bd, same RTL) was killed in DC mapping by a
  WSL restart after 06:04; its directory is kept as
  `r13_top_2p5ns_dc2p2_final_killed`. Collect:
  `grep -h ^NMA_STA asic/out/r13_top_2p5ns_dc2p2_v172/pt_*.log asic/out/r13_top_2p5ns_dc2p2_v172_derate11/pt_*.log | sort -u`.
  Then fill the r13 row of the synthesis report, the baseline section 9 and
  the README qualifier, and open the PR to `main` (owner approval).
- If r13 misses setup: inspect the worst paths against r11 (near-critical in
  r11's ×1.1 probe: SFU stream `sa_qest_r`, SFU sqrt/divider, SRAM parity, FP
  accumulator, dispatcher); fallback run at DC 2.3 ns (r9 setting, +0.163 ns).
- Branch cleanup done: stale local/remote branches deleted, unmerged ones kept
  as `archive/*` tags on origin.
- Next verification: VC Formal FCA for the condition-excluded FSM arcs, URG
  exclusion file; line/cond/branch gaps; protection/parity + watchdog same
  cycle; rerun top-level UVM, DMA UVM and the FP suite on V1.7.2.

## Earlier state — 2026-12-08 23:50

Owner deadline: everything below reported by about 04:30 on 2026-12-09.
Do not touch `rtl/` or `asic/` in this worktree until r12 finishes.

**Update 2026-12-09 01:40 — cluster verification (not in this worktree)**

- `feature/compute-cluster-uvm` 88a31adb (local): TP27–TP32, prefix /
  priority / completion-field checks, feature → verification-point matrix
  in `dv/subsystem/compute_cluster/docs/TESTPLAN_ZH.md`. cov7
  `CCL_REGRESS_PASS runs=107`, FSM 87.56.
- New RTL bug F7 (SFU stream hangs when a fault coincides with a div/sqrt
  done): fixed on `fix/cluster-fault-drain-gemv-wide` a9ec4853 (local).
  Also present on this branch and on main. Patch applies here
  (`git apply --check` clean); port after r12 only with owner approval,
  together with F3/F4/F5.
- Open for owner: F6 (accumulate result word, SPEC gap), O1 (watchdog
  boundary engine-defined; FP ST_WRITE +2, SFU P_FINISH +1).
- Model sims all done (02:27), table in `docs/project_update_log.md`
  (2026-12-09): 400 MHz 1.54–1.57× over 250 MHz, reorder 16 another
  2.5–7.0% cycles.
- r12 done 02:40: **rejected** (ssg −40C −0.558 ns, 8,675 endpoints; r11
  +0.146). Cause: a9bd9c8b validator PIPE=1 (worst path into the new
  registers) and a worse SFU LayerNorm output path. r11 stays accepted.
  Owner chose revert: a9bd9c8b RTL reverted 04:10 (RTL == r11 source
  8d315f3c); parallel-UVM SPAD stall stimulus made deterministic; regressions
  PASS (`docs/project_update_log.md`). r11 is the final 400 MHz netlist.

**Update 2026-12-09 05:05** — fixes F1–F5/F7 ported to this branch
(db46a43f..ab25e730), F6/O1 in the SPEC (590967bd). r13 running
(`asic/out/start_r13.sh`, DC about 3 h): do not touch `rtl/` or `asic/` here
until it ends. Merge candidate for main: `integration/merge-20261209`
(worktree `NMAForge-int`) = this branch + `feature/compute-cluster-uvm`.

**Running jobs**

- **r12** (final synthesis, commit 377c3dc5 = r11 + validator/SFU timing fixes,
  burst 32): `bash asic/out/start_r12.sh`, started 23:03, expected about
  03:40 (r11 took 4 h 34 min). Collect:
  `grep -h ^NMA_STA asic/out/r12_top_2p5ns_dc2p2_final/pt_*.log asic/out/r12_top_2p5ns_dc2p2_final_derate11/pt_*.log | sort -u`,
  plus `qor.rpt`, `constraints.rpt`, `area_hier.rpt`, `power_vectorless.rpt`;
  compare with r11/r10 in `docs/verification/TSMC28_SYNTHESIS_REPORT.md`.
- **Model performance** (owner item 4): programs in
  `/tmp/claude-1000/s/903829020185/scratchpad/m/` (`dt_r0`, `dt_r16` ready;
  `gx4_r0`, `gx4_r16`, `gx1_r0`, `gx1_r16` being generated by
  `gpt2_batch.py`, GPTQ cache `m/qcache`). Simulations by
  `asic/out/perf/model_sim.sh <name> <base250|r400> <prog>` (waits for 3 GB
  free memory; at most two at a time while DC runs); log
  `asic/out/perf/model/sim.log`. base250 tree = worktree
  `/home/ray/workspace/NMAForge-base250` (main 9c9c322d, DDR 100 cycles);
  r400 = this tree (DDR 160 cycles). Runs: `dt_base250`, `dt_r400`,
  `dt_r400_ro16`, then GPT-2 `gx4_*`/`gx1_*` in the same three variants.
  tok/s = decode tokens (16 for batch 4, 4 for batch 1) / (cycles / f).
- **Reorder scheduler** (`sw/compiler/nmaf/program.py` `_reorder`, `--reorder`
  flag on four scripts): uncommitted; decode bench −1.9 % cycles, bit-exact.
  Commit with the model results.

**Compute-cluster UVM coverage push (done 23:45)**

- Tests TP22–TP25 added; `make regress RUN_STAMP=cov3` in
  `NMAForge-verify` (feature + fix RTL + F3/F4): 84/84 PASS. Coverage line
  83.55 → 89.37, FSM 58.75 → 78.54 (with reset-arc filter), branch
  83.07 → 88.75. Details in the cluster test plan.
- New RTL bugs: **F3** SFU stream reports error=0 when the final write is
  protection-faulted; **F4** KV QK append (flags 0x02) uses unlatched flags.
  Both also present in this research tree and in main. Fixes committed on
  `fix/cluster-fault-drain-gemv-wide` (b137622e); patch
  `/tmp/claude-1000/s/903829020185/scratchpad/ccl_rtl.patch` applies cleanly
  here — port after r12 (not in r12's netlist; 1 flop + mux each).
- **F5** (00:00): SFU legacy FSM completes a terminated command while the
  shared divider/sqrt still runs; the next SFU command takes the stale
  quotient (false ERR_NUMERIC or silent wrong result). Found by the new
  watchdog sweep (TP26). Fix on the fix branch b09917ca (builds on the F1
  SFU drain change — research/main complete `ST_ERROR` immediately, so port
  F1's SFU part together with F5). Tests on feature branch 48f11f3d. Final
  cluster regression `RUN_STAMP=cov4` running in NMAForge-verify.
- Model sims: a two-slot queue next to the two DeiT runs (four simv at most) while DC runs (a 7-way
  launch was refused); queue in task output, order gx4_r400, gx4_base250,
  gx4_r400_ro16, dt_r400_ro16, gx1_r400, gx1_base250, gx1_r400_ro16, after
  dt_base250/dt_r400 (started 23:27).
- Golden-model fixes M1–M3 (FP16 subnormal, GEMM accumulate, KV append) and
  the tests are committed on `feature/compute-cluster-uvm` (4d093957).

Branch state: everything after 377c3dc5 (pushed) is local; push needs owner
approval.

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
only and is not merged into `main`. It is the single branch for the 400 MHz
work and is checked out in the main worktree (`NMAForge`). Since 2026-12-08
it also carries the `asic/` layout (merge of `chore/asic-layout`, 5744ca98):
the DC/PT flow is `asic/run.sh`, `asic/syn/`, `asic/sta/`; run results and
private library bindings are in `asic/out/` and `asic/private/` (ignored).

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
  branch (8358edd1); run logs in `asic/out/perf/{base250,base250_matrix,r400c}`.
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

### 400 MHz: model deployment outlook and re-simulation plan (2026-12-08)

Raising the clock speeds up the same model; it does not raise the model size
that fits. Capacity is set by the 512 KiB SPAD. The table projects the
recorded model runs (round 40 GPT-2, round 37/38 DeiT) to 400 MHz. It is
**not** simulated at 400 MHz:

| Model | 250 MHz (simulated) | 400 MHz (projected) | Note |
|---|---:|---:|---|
| GPT-2 small, 1 sequence | 14.7 tok/s | ≈ 22 tok/s | — |
| GPT-2 small, 4 sequences | 54.6 tok/s | ≈ 79–87 tok/s | — |
| GPT-2 medium, 4 sequences | ≈ 15 tok/s | ≈ 22 tok/s | ≈ 3.5× small's work per token; LN d=1024 stays on the SFU fast path |
| DeiT-Tiny, 1 image | 157 ms | ≈ 100 ms | — |
| DeiT-Small, 1 image | — | ≈ 330 ms | Needs compiler re-tiling first: DeiT-Tiny already uses 494 of 504 KB of SPAD |

- The low end of each range keeps the DMA-only time fixed in ns (DMA bound
  by latency); the high end scales everything by 1.6×.
- The GPT-2 and DeiT figures come from V1.4 RTL with CNM on. The V1.7.1 ASIC
  configuration (`ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0`) has not run them.
- torch and the GPT-2/DeiT checkpoints are not installed here, so the model
  programs cannot be regenerated yet.

**Re-simulation needed at 400 MHz**, in order:

1. **DDR latency in ns.** The r400c 250/400 MHz comparison uses the legacy AXI
   model, whose latency scales with the clock, so 1.56–1.60× is an upper
   bound. 100 cycles at 250 MHz (400 ns) is 160 cycles at 400 MHz: rerun with
   `+AXI_MEM_READ_LATENCY=160 +AXI_MEM_STREAM=1` against 100 at 250 MHz.
2. **DMA outstanding reads and burst length.** When the DMA is latency bound,
   its bandwidth is about outstanding bytes ÷ latency, which does not depend
   on the clock. 4 × 16 beats: ≈ 2.2 GB/s at 250 MHz and ≈ 2.3 GB/s at
   400 MHz. 4 × 32 beats: ≈ 3.9 and ≈ 4.3 GB/s. Sweep 16/32 beats (and 4/8
   outstanding reads if the parameter allows it) at latency 100/160.
3. **External bandwidth cap.** 128-bit AXI at 400 MHz is 6.4 GB/s peak; the
   memory model has latency and stream options but no bandwidth limit. Add a
   throttle option, then rerun.
4. **Model programs on the V1.7.1 ASIC configuration.** GPT-2 small/medium
   and DeiT-Tiny tok/s and fps. Needs torch and checkpoints (owner approval
   for the download).
5. **Power and energy.** Vectorless dynamic power is 56.7 mW (r8, 4 ns) and
   94.4 mW (r9, 2.5 ns), ×1.67. Energy per inference needs SAIF on real
   workloads.
6. **Cycle-based software constants.** `WATCHDOG` (0x0a8) counts cycles and is
   set by software; drivers must scale it by 1.6×.
7. **Interface clock.** AXI-Lite and AXI4 run on `aclk`. If the SoC fabric
   cannot run at 400 MHz, an asynchronous bridge adds latency; see
   `docs/architecture/CDC_DUAL_CLOCK_INTEGRATION_ZH.md`.

Owner decision 2026-12-08: run items 1 and 2 after r10 finishes.

Status 2026-12-08 (details in the update log):

| Item | Status |
|---|---|
| 1. DDR latency in ns | Done. INT4 1.56–1.58×; INT8 1.26× at 16-beat bursts |
| 2. Burst / outstanding | Done. Burst 32 restores INT8 to 1.57×; adopted in the ASIC configuration (r11). Outstanding 8 not done (RTL change) |
| 3. Bandwidth cap | Done. INT8 needs ≈ 3 GB/s at 400 MHz (1.55× at 3.2 GB/s, 1.22× at 2.0 GB/s); INT4 keeps 1.56× at 2.0 GB/s |
| 4. Model programs | Waiting for owner approval (torch, checkpoints) |
| 5. SAIF energy | Not run; first step of the low-power plan |
| 6. Software cycle constants | Checked: only FPGA bring-up sets `WATCHDOG`; ASIC drivers scale by 1.6× |
| 7. Interface clock | Documentation only |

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
   probe, all queued by `bash asic/out/start_r10.sh` (private helper; uses
   `asic/out/queue_margin.sh`, which runs the derate probe in
   `<run>_derate11`). About 3.5 h. Precheck on 2026-12-08: see the update
   log. If ssg −40C still fails under derate, do an RTL batch only for the
   remaining paths, starting with the command processor (max_fanout 46/32).
5. After r10: 400 MHz re-simulation items 1 and 2 above (DDR latency in ns,
   DMA burst/outstanding sweep), with no new installs. Items 3–7 follow;
   item 4 needs the torch/checkpoint download approved first.
6. `asic/` layout is on the research branch. To bring it to `main`, open a PR
   from `chore/asic-layout` (bcde3865) when the owner wants it; its elaboration
   check (`asic/out/layout_elab_check` in `NMAForge-asic`) matches
   `r8_top_4ns_margin` (38 macros, 0 latches, 107,689 flops).
7. Bring the FP16 subnormal fix in `ai_accel_reference_model.svh` to `main` as
   a separate small PR. `main` has the same model bug; the RTL is correct.
   This needs owner approval.
8. On `main`, fix or disposition the open DV gates:
   - The Matrix `product-opcode-mutation-regress` script points to a removed
     source line.
   - The `core-prefetch-handoff-regress` grep expects `array=4`.
   - The compute-cluster 80 % coverage gate (`matrix_banked_fault_cancel` and
     `cplq_full` are never hit).
9. Before sign-off: floorplan, clock-tree synthesis and hold fixing, a reset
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
