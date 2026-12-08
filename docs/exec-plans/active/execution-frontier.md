# NMAForge execution frontier

Status: 2026-12-08 · `main` at 9c9c322d (V1.7.1, PR #15) · 400 MHz work on
`research/nmaforge-v1.7.1-400mhz` (RTL 0fbfc425), checked out in the main
worktree `NMAForge` · Configuration and results:
[product baseline](../../PRODUCT_BASELINE.md)

## Latest state (resume here) — 2026-12-08 16:30

No background jobs. r10, r11 and the DMA/latency sweep are both done and recorded
in `docs/project_update_log.md` (entry "400 MHz r10 synthesis and
DDR-latency/DMA-burst re-simulation"), commit 2f67ca86.

- **r10** (e73bbc24, DC 2.2 ns / PT 2.5 ns): setup WNS ssg −40C +0.211 ns,
  **+0.030 ns under the ×1.1 derate** (r9 failed it at −0.016). Area
  1,739,387 µm², 98.8 mW vectorless, 13 small max_fanout violations in SFU.
  Pre-layout, ideal clock.
- **Sweep** (12/12 bit-exact): at a fixed 400 ns DDR latency, INT4 keeps
  1.56–1.58× wall-clock speedup; INT8 with the RTL default burst 16 drops to
  **1.26×**, burst 32 restores 1.57×. Table in the log entry and in
  `asic/out/perf/dma_sweep/summary.md`.
- **Burst 32 adopted for ASIC** (owner approved 2026-12-08): `asic/run.sh`
  default params now include `DMA_MAX_BURST_BEATS=32`; smoke and seeded
  regression pass at 16 and 32 (log entry "ASIC configuration: 32-beat DMA
  burst").
- **r11 done** (8d315f3c, burst 32): 2.5 ns setup closes in all corners
  (ssg −40C +0.146 ns), but the ×1.1 margin probe fails at ssg −40C
  (−0.075 ns, 1,180 endpoints, mostly SFU/KV/command processor; DMA only 6).
  Area +1.44 % (DMA 31.9k → 59.9k µm²), 110.9 mW vectorless. Details in the
  log entry "r11 synthesis (32-beat DMA burst)".
- **r11 accepted** (owner, 2026-12-08). The two worst ×1.1-derate paths
  (dispatcher validator, SFU x-cache → `sa_qest_r`) are fixed in RTL and
  regression-clean, not yet synthesized (log entry "r11 accepted; RTL fixes").
  Next synthesis (r12) should include them; low-power clock gating is
  proposed for the same run.
- **Open:** `cluster_regress` compile error (`dut.local_busy` in the CNM
  random TB); SpyGlass lint of the validator `PIPE` ports.

Branch state: commits after e73bbc24 are local only; push needs owner approval.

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
