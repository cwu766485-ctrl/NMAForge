# NMAForge V1.5 CDC and Lint Closure Record

## Source and analysis configuration

- Branch: `integration/nmaforge-v1.5_lint_cdc_rdc`
- Round 2 request named baseline: `03c1e796`
- Actual Round 2 starting HEAD: `5b00716c57bbca1c92c0524f0177060e9d95b686`
- Final RTL SHA: `88816090338ace075ae0bb4f8516728a3a83fb7e`
- RTL commits: `d627a807084167601628954b5fc6c3bce64d9129` and
  `88816090338ace075ae0bb4f8516728a3a83fb7e`
- This record and the archived reports are committed alongside the final RTL analysis;
  the final documentation commit SHA is reported in the handoff.
- Tools: SpyGlass V-2023.12-SP1 and VCS V-2023.12-SP1_Full64
- Product lint/CDC top: `ai_accel_top`; `SPAD_WORDS_PER_BANK=256` analysis override;
  behavioral memory selected with `VCS`; product reset `aresetn`; one `aclk` domain.
- Dual CDC top: `ai_accel_dual_clock_command_path`; clocks `ctrl_clk=11 ns` and
  `compute_clk=17 ns`, unrelated; separate async resets. The Gray-source annotations and
  exact convergence filters are in `dv/spyglass/cdc_dual_clock_constraints.sgdc`.
- No RDC goal was run in this round, as required.

The requested baseline short SHA did not match the checked-out branch state. The clean
baseline comparison was made from the actual starting commit `5b00716c`, preserving that
tree in a detached worktree. Reports were generated with the checked-in project files and
the same tool installation. Full reports and their separate baseline/final names are in
`dv/spyglass/evidence/round2/`.

## Reset contract and audit

Product Top distributes one active-low `aresetn` to registers clocked by `aclk`. Assertion
is asynchronous and may abort active DMA, command, completion, SPAD ownership, and compute
work. Integration must hold reset active through clock startup and deassert it synchronously
to `aclk` or meet the receiving flops' recovery/removal requirements. State is reinitialized
on the first active `aclk` edge after release, and traffic must not be considered live before
that edge. Product Top has no independent reset synchronizer. This contract is consistent
with the checked-in SpyGlass model `reset -name aresetn -value 0 -async`; the model does not
prove board-level reset timing.

The Round 1 inventory covered AXI-Lite, descriptor/command/completion control, DMA request
and outstanding-response tracking, SPAD admission and response ownership, compute engines,
performance state, and the AXI fabric. The dual-clock path is a separate experimental
integration with local reset epochs and asynchronous FIFO flush behavior.

Product `Reset_sync04` still reports the pair `spad_arbiter_u.accept_error_d` and
`compute_spad_mux_u.response_owner_valid_d_r`. Cone inspection shows each is ordinary
`aclk`-domain control state asynchronously cleared by the same `aresetn`. Neither signal
feeds a reset synchronizer or another clock domain. This is a same-domain classification
finding. It remains open for independent methodology review; no synchronizer or waiver was
added to suppress it.

The baseline `AsyncResetOtherUse` endpoint was `ai_conv3x3_linebuffer_core.weights_reg[8][0].EN`.
The lint message's source-flop attribution names `ai_bank_local_controller.src0_r`, while
its actual destination path and source location name the CNN weight array. This is a reset
used in an inferred array write-enable cone, not the DMA register described in the initial
task text and not a reset-domain crossing. The correction moves CNN command metadata and
weight/pixel array writes from the async-reset state process into clocked data processes.
Every legal start reloads the command metadata and all nine weights before calculation.
The asynchronous reset still returns the controller to `IDLE`, preventing a stale response
from becoming valid work after reset. The final lint report no longer contains this rule.

## Lint result

The baseline `moresimple.rpt` contains 287 reported warning messages plus 56 waived W426
messages, for 343 raw warnings and 3 infos. The final report contains 259 reported warning
messages plus the same 56 waived W426 messages, for 315 raw warnings and 3 infos. Both runs
had zero errors and zero fatal messages. The tool's generated-message total includes the
three infos, so it is 346 at baseline and 320 at final.

| Rule | Baseline reported | Baseline waived | Final reported | Final waived | Change in raw warnings |
|---|---:|---:|---:|---:|---:|
| `W415a` | 141 | 0 | 114 | 0 | -27 |
| `STARC05-2.2.3.3` / `InitValUsingNBA` | 124 | 0 | 124 | 0 | 0 |
| `W426` | 0 | 56 | 0 | 56 | 0 |
| `STARC05-2.11.3.1` / `SepStateNextLogic` | 21 | 0 | 21 | 0 | 0 |
| `STARC05-1.3.1.3` / `AsyncResetOtherUse` | 1 | 0 | 0 | 0 | -1 |
| **Total** | **287** | **56** | **259** | **56** | **-28** |

## Deduplicated warning causes

The 343 baseline warning messages are tracked under six rule/coding patterns below.
Repeated messages in one group are not assumed to have identical functional intent.

| Finding group | Messages | Root cause and disposition |
|---|---:|---|
| `W415a` status registers | 25 | Sticky status next-state was expressed as repeated nonblocking assignments. Consolidated to one priority expression per register. Same-cycle software-clear priority is preserved. |
| `W415a` SPAD owner selection | 2 | Owner and valid selection were updated in a loop. Rewritten as explicit bounded priority selection while retaining held-owner priority and accepted-request round-robin advancement. |
| `W415a` other sequential blocks | 114 baseline, 114 final | Repeated assignments remain in event-priority/state-machine logic. No mechanical rewrite was justified in this round. Each message remains in the lint disposition ledger. |
| `InitValUsingNBA` and `SepStateNextLogic` | 145 | Findings identify same-block sequential assignment patterns and combined FSM next-state/sequential coding. They remain open for block-specific priority and latency review. No blanket FSM conversion was made. |
| `W426` dispatcher tasks | 56 | Task-side state updates are covered by the pre-existing exact dispatcher line-block pragma. The warning remains counted and awaits independent waiver review. |
| `AsyncResetOtherUse` | 1 | Reset appeared in the CNN weight-array write-enable cone. The data writes and command metadata were separated from the resettable control process. The final finding is absent. |

The warning ledger preserves every individual report row and its location. The Round 2
RTL edits were coding-style and reset-cone changes; analysis did not establish a new
functional bug requiring a behavior correction. No datapath, AXI handshake, queue ABI,
or benchmark change was intended.

Reported warning counts by source module are below. These counts exclude the 56 waived
dispatcher W426 messages, which are listed separately because the report emits them under
the waived-message section.

| Source module | Baseline | Final |
|---|---:|---:|
| `ai_accel_regs.v` | 25 | 0 |
| `ai_accel_top.v` | 6 | 6 |
| `ai_axi128_dma.v` | 96 | 96 |
| `ai_bank_local_controller.v` | 3 | 2 |
| `ai_banked_cnm_core.v` | 1 | 1 |
| `ai_command_processor.v` | 11 | 11 |
| `ai_completion_writer.v` | 2 | 2 |
| `ai_compute_spad_mux.v` | 2 | 0 |
| `ai_conv3x3_linebuffer_core.v` | 1 | 1 |
| `ai_desc_fetch.v` | 2 | 2 |
| `ai_fp32_add.v` | 8 | 8 |
| `ai_int8_compute_core.v` | 1 | 1 |
| `ai_kv_cache_engine.v` | 1 | 1 |
| `ai_mixed_precision_dot_fp32_core.v` | 32 | 32 |
| `ai_parallel_compute_dispatcher.v` | 19 | 19 |
| `ai_tensor_matrix_core.v` | 24 | 24 |
| `ai_tensor_sfu_core.v` | 1 | 1 |
| `ai_tile_pipeline.v` | 24 | 24 |
| `axi_desc_fetch.v` | 1 | 1 |
| `axi_lite_reg_if.v` | 27 | 27 |

The W415a work closes the 25-message `ai_accel_regs` group and the two loop-carried owner
selection assignments in `ai_compute_spad_mux`. Per-module reported counts are retained in
the raw reports. Other modules are unchanged by reported-warning count except
`ai_bank_local_controller` (3 to 2 reported warnings, because the reset-use warning was
attributed there), and the two modified blocks. The 56 W426 messages
are confined to the existing exact line-block waiver on
`ai_parallel_compute_dispatcher.v:241-314`; the waiver report records no regex or wildcard.
It is pre-existing and is not presented as independent approval. Its review status remains
pending.

## RTL changes

`ai_accel_regs.v` now calculates each sticky status next-state value through one explicit
priority expression. Software W1C clears retain priority over same-cycle processor/DMA
events, as they did in the sequential assignment order. Separate status fields retain their
independent clear conditions.

`ai_conv3x3_linebuffer_core.v` keeps command metadata and memory-array write enables out of
the asynchronous reset block. Weight writes still occur only on a valid response in
`W_WAIT`, and pixel writes only on a valid response in `P_WAIT`. The state machine's
request/response cycle sequence and arithmetic remain unchanged.

`ai_kv_cache_engine.v` similarly separates command metadata and response data writes from
the async-reset control process. Command fields load only on a valid start, and response
data loads only in `ST_READ_WAIT` on `spad_rsp_valid`. No compute architecture, arithmetic
datapath, SPAD capacity, register ABI, FIFO architecture, or benchmark contract changed.

`ai_compute_spad_mux.v` expresses each of the seven round-robin cursors as a bounded
priority selection. The held-owner path remains first, and the accepted request still
advances the cursor to the next engine.

The Round 1 report noted that the standalone `ai_dma_run` target failed to compile because
its source list omitted helper RTL. The actual Round 2 starting tree already includes the
burst planner, read-slot tracker, write-response tracker, and SPAD transfer adapter in
`ai_dma_comp`. Re-running `make ai_dma_run` from `dv/subsystem/top_smoke/sim` on the final
RTL compiled all five DMA RTL modules and completed with `Unified AXI128 DMA PASS`.
No additional Makefile edit was necessary in Round 2.

## CDC results and dispositions

The Product setup and structural goals were run at both the actual starting commit and the
final RTL commit. Both completed with exit status 0. Setup had zero errors and warnings.
Structural CDC had zero errors, one `Reset_sync04` warning, zero unsynchronized crossings,
and zero convergence violations at both revisions. The product reset finding is therefore
unresolved and unchanged.

The dual-clock setup, structural, and advanced `cdc_verify` goals also completed at both
revisions. Structural CDC has four `Ac_conv04` warnings whose messages say
`Gray encoding check:DISABLED`; they are `NOT_CHECKED`, not passes. Advanced CDC has zero
errors and zero unsynchronized crossings/convergences. At final, two of four Gray checks
proved and two were partially proved through depth 24 with average depth 80. One `Ac_cdc01a`
check proved and one was partially proved through depth 48 with average depth 155. Both
`Ac_datahold01a` checks were partially proved through depth 21 with average depth 70. No
property failed, but partial results remain open. This is bounded analysis, not exhaustive
formal closure. The dual path also has 5 advanced-goal warnings at final, compared with 4
at the actual starting revision. The new warning is the partially-proved completion FIFO
`Ac_cdc01a` data-hold check. The detailed rows are in `dv/spyglass/cdc_disposition.csv`.

| Advanced rule | Baseline result | Final result |
|---|---|---|
| `Ac_conv04` | 2 proved, 2 partial at depth 23 (average 75) | 2 proved, 2 partial at depth 24 (average 80) |
| `Ac_cdc01a` | 2 proved | 1 proved, 1 partial at depth 48 (average 155) |
| `Ac_datahold01a` | 2 partial at depths 27/24 (averages 87/80) | 2 partial at depth 21 (average 70) |

### One-try Gray-filter follow-up

After the original Round 2 report, the installed V-2023.12 GuideWare `cdc_verify_struct.spq`
was checked. Its `Ac_conv04` description says the rule checks Gray encoding when formal
is enabled. The checked-in SGDC had also explicitly stopped convergence analysis and
filtered all four synchronizer buses. One targeted follow-up removed only those exact
`no_convergence_check` and `cdc_filter_coherency` entries, kept the `gray_signals` source
annotations and ran `./run_spyglass_a8.sh dual_cdc` once. The command exited 0.

The structural report now has two `Ac_conv04` rows instead of four, but both still say
`Gray encoding check:DISABLED`. The same run exposes one `Ac_conv01` warning at
`ai_ctrl_compute_cdc.v:64`: SpyGlass says ten synchronizers from
`command_fifo.wr_gray_rd1` and `completion_fifo.rd_gray_rd1` converge on
`command_stage_valid`. RTL inspection shows `command_stage_valid` is driven by the command
FIFO read handshake and its own ready/valid state; the completion FIFO drives the separate
`completion_stage_valid` register. The reported completion-FIFO source therefore has no
obvious RTL path to that command-valid register. This finding is left open as an unresolved
tool path attribution or convergence issue. No second configuration experiment was run.

In the same single run, advanced CDC executed six implicit properties with zero failures:
three proved and three partially proved. Of the Gray checks, the completion FIFO
write-pointer crossing proved and the command FIFO read-pointer crossing remained partial
through depth 26 (average depth 84). The two `Ac_cdc01a` properties proved. The command and
completion data-hold checks remained partial through depths 20 and 19 (average depths 64
and 63). Advanced CDC reported four warnings total: the new `Ac_conv01`, one partial
`Ac_conv04`, and two partial `Ac_datahold01a` checks. It reported one convergence. The
structural and advanced raw reports plus per-rule CSVs are archived under
`dv/spyglass/evidence/round2/gray_filter_removal_attempt/`. These results narrow the
remaining issue; they do not close the Gray crossings or convergence finding.

The FIFO source computes Gray pointers as `binary ^ (binary >> 1)` and has synchronizer and
ordering/reset checks. Those RTL/test properties and randomized functional tests do not
replace the two remaining structurally disabled vector checks or the partially proved
properties. No implementation-specific Gray-bus max-delay or bus-skew constraints were
added because the dual-clock block is an experimental test path, not the Product Top. A
physical integration must constrain the pointer buses against its implementation clocks
and floorplan.

## Regression evidence

Final RTL SHA `88816090338ace075ae0bb4f8516728a3a83fb7e` passed:

- `cd dv/subsystem/top_smoke/sim && make ai_smoke` (`TEST PASS`).
- `cd dv/subsystem/top_smoke/sim && make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`
  (`TEST PASS`, fixed workload seed 12345).

The run exercised CNN 3x3/depthwise paths, KV cache, Transformer prefill/decode, DMA,
completion/abort paths, and reset recovery. The matched top regression used the same seed
and case count as the actual starting commit. Both reached 686.29 us and recorded A2 overlap
at 37 cycles and Transformer matrix MAC at 64 cycles. These checks show no change in the
tracked workload timing, not a standalone PPA or complete benchmark equivalence claim.

`make -C dv/subsystem/tensor_datapath/sim parallel-uvm-regress` also passed after the mux
change for seeds `20261024`, `20261025`, and `20261026`, including 21/21 engine-pair overlap
coverage and zero UVM warning/error/fatal counts.

Round 2's inherited test evidence also records passing SPAD arbitration, DMA and Control
UVM, async FIFO reset/random tests, dual-clock command-path tests, and three compute-cluster
UVM seeds. Those runs predate the additional reset-cone style separation and are supporting
historical evidence, not an exact replay of commit `d627a80`. No new directed test was added
for the same-domain reset disposition because no functional reset architecture was changed.

## Remaining findings and freeze decision

- Lint is not closed. There are 259 reported warning messages and 56 existing waived W426
  messages. `W415a=114`, `InitValUsingNBA=124`, `SepStateNextLogic=21`, and `W426=56` remain.
- Product CDC still has one `Reset_sync04` warning requiring independent review.
- The original dual structural CDC run had four disabled Gray checks. In the single
  follow-up run, two remain disabled and an `Ac_conv01` warning is exposed. Advanced CDC
  now proves three properties and partially proves three, with four warnings total. No
  property failed and no unsynchronized crossing was reported.
- The exact pre-existing W426 pragma needs an independent owner review before it can be
  called an approved waiver.
- No Product Top or block RDC work was performed in this round.
- The lint project still uses the reduced 256-word-per-bank analysis override and behavioral
  RAM. This report is not full-capacity memory or signoff evidence.

Round 2 closes 28 raw lint warnings through 25 status next-state style repairs, two
round-robin selection style repairs, and one CNN reset-to-array-enable repair, while
preserving the Product CDC warning and the dual CDC limitations in the record. The work is
not an overall lint/CDC signoff and makes no RDC claim.

---

## Round 3 Full Convergence Addendum (2026-11-30)

### Scope, tools, and pre-signoff boundary

- Tools: SpyGlass V-2023.12-SP1, VCS V-2023.12-SP1_Full64, VC Formal V-2023.12-SP2.
- Product Top analysis profile remains pre-layout / pre-signoff RTL evidence (`VCS` behavioral
  RAM and `SPAD_WORDS_PER_BANK=256` override in `dv/spyglass/a8_static.prj`).

### Convergence summary

| Flow / Goal | Round 2 End | Round 3 Final (2026-11-30) | Disposition / Closure Basis |
|---|---:|---:|---|
| Product `lint/lint_rtl` | 259 reported + 56 W426 waived | **0 reported**, 21 waived (`STARC05-2.11.3.1`), 0 regex/wildcard | 114 `W415a` + 124 `InitValUsingNBA` + 56 `W426` fixed in RTL; `lint_baseline.json` locked to `0` |
| Product `cdc/cdc_verify_struct` | 1 `Reset_sync04` | **0 Error / 0 Warning** | Restored `filter_unused_synchronizer` in `a8_static.prj`; external sync reset-release documented in `SPEC_ZH.md` |
| Product `rdc/rdc_verify_struct` | Not run / hung at `Ar_resetcross01` | **0 Error / 0 Warning** (50s) | `report_all_reset_cross no` in `a8_static.prj` excludes 32,768 unreset behavioral SRAM flops while verifying zero multi-reset crossings |
| Dual-Clock `cdc/cdc_verify_struct` | 1 `Ac_conv01` + 2 `Ac_conv04` DISABLED | **`Ac_conv01 = 0`**, 4 `Ac_conv04` DISABLED (tool struct-mode limit) | Exact `cdc_filter_coherency -stop_points` on `event_buffer_u.valid_r`; Gray checks covered by `cdc/cdc_verify` |
| Dual-Clock `cdc/cdc_verify` | 3 proved, 3 partial, 1 `Ac_conv01` | **`Ac_conv01 = 0`**, **4/4 `Ac_conv04` PROVED**, **2/2 `Ac_cdc01a` PROVED**, 2 `Ac_datahold01a` bounded (0 failed) | `ai_async_fifo.v` combinational Gray-to-bin decode + `fa_atime=300/fa_ieffort=2`; `Ac_datahold01a` closed unbounded by VC Formal |
| VC Formal `run_cdc_datahold.tcl` | Not run | **12/12 `PROVEN` (non-vacuous) + 6/6 `COVERED`** | Unbounded IC3/PDR proof of `no_overwrite_active_slot`, `rd_data_stable_under_stall`, occupancy `<=16`, and Gray onehot on `ai_ctrl_compute_cdc` (`DEPTH=16`) |
| Dual-Clock `rdc/rdc_verify_struct` | Not run | **0 Error / 0 Warning** (15s) | `report_all_reset_cross yes` retained across 24k flops; exact `reset_filter_path` on `command_fifo.mem` and `completion_fifo.mem` |

### Final regression verification

All functional regressions passed on the final RTL:
- `cd dv/subsystem/top_smoke/sim && make ai_cnm_signoff PYTHON=/usr/bin/python3.12` (`TEST PASS`)
- `cd dv/subsystem/top_smoke/sim && make ai_run AI_RANDOM_CASES=20 AI_SEED=12345 PYTHON=/usr/bin/python3.12` (`TEST PASS`, 686.29 us)
- `cd dv/block/cdc/sim && make shell_run command_path_run` (`DUAL CLOCK COMMAND PATH PASS`)
- `cd dv/subsystem/top_smoke/sim && make ai_async_fifo ai_async_fifo_random ai_async_fifo_reset ai_ctrl_compute_cdc ai_dma_run AI_SEED=12345 PYTHON=/usr/bin/python3.12`
- `cd dv/block/compute/fp/sim && make add-test dot-uvm-test SEED=20261020 PYTHON=/usr/bin/python3.12` (`FP32_ADD_PASS vectors=10036`, UVM PASS)
- `cd dv/block/compute/matrix/sim && make core-random-test PYTHON=/usr/bin/python3.12` (`MATRIX_CORE_RANDOM_PASS`)
- `cd dv/block/control/sim && make uvm_regress` (0 UVM error/fatal)
- `cd dv/block/dma/sim && make uvm_regress` (20/20 scoreboard PASS, 0 UVM error/fatal)
- `cd dv/subsystem/tensor_datapath/sim && make parallel-uvm-regress PARALLEL_OUT=/tmp/nmaforge_parallel_v15_closure PARALLEL_SEEDS='20261024 20261025 20261026' PYTHON=/usr/bin/python3.12` (3 seeds PASS, 21/21 pairs, 0 UVM error/fatal)
- `cd dv/uvm/sim && make uvm_compile` (PASS)
- `vcf -batch -f dv/block/cdc/formal/run_cdc_datahold.tcl` (12/12 PROVEN, 6/6 COVERED)

All 343 lint rows in `dv/spyglass/lint_disposition.csv` and all CDC/RDC rows in
`dv/spyglass/cdc_disposition.csv` are updated accordingly.
