# NMAForge A10 Design Verification Requirement Traceability Matrix

> **V1.7 status note (2026-12-04):** The current product configuration and the
> latest tool results are in the [product baseline](../PRODUCT_BASELINE.md). The
> V1.7 integration added RTL (queued DMA, SFU stream path, Matrix epilogue and
> staging) and a top-level UVM platform after the rows below were last
> dispositioned. No row has been promoted on the basis of V1.7 results; each
> needs a requirement-level review against the V1.7 commit. Dates and SHAs below
> identify the RTL each row was measured on.

> **Compute-engine update (2026-10-21):** CNM, CNN/KV, mixed-precision FP,
> Matrix, and SFU selected regression results and raw DUT coverage are summarized
> in [compute-engine status](COMPUTE_ENGINE_STATUS.md) and the
> [2026-10-21 run record](../archive/verification_history/COMPUTE_ENGINE_BLOCK_VALIDATION_2026-10-21.md).
> This update does not close the broader A10 V1–V5 workstreams below.

> **2026-10-20 earlier CP replay attempt (`2d8050f`; superseded):** The clean
> detached replay initially stopped at VCS compile because the license server
> timed out. A later clean replay at pushed SHA `ff1e3bb` completed the 200-seed
> CP campaign, URG merge/coverage gate, top smoke, and 20-case top run. The
> current worktree also has a narrow width-warning correction with focused CP,
> smoke, seeded top, lint, and CDC rechecks. This supersedes the environment
> blocker as the current V2 reproducibility status; see the
> [current snapshot refresh](../archive/verification_history/A10_DV_RUN_2026-10-20_CURRENT_SNAPSHOT_REFRESH.md)
> and retain the [original blocked attempt](../archive/verification_history/A10_DV_RUN_2026-10-20_MAIN2D8050F_CP_CLEAN_REPLAY_BLOCKED.md)
> as history.

## A10 workstream status (last dispositioned 2026-10-20)

The table below is the last A10 workstream rollup; it predates V1.7. The latest pushed
design/verification source snapshot exercised is
`ff1e3bb1b8d11b8db637ac6b25f3fb3f973b01bc`; its RTL, filelists, and checked-in
test sources match the audited `585854b` snapshot. After those clean-SHA runs,
the current worktree received one behavior-preserving explicit zero-extension
in the dependency-timeout result path. That change passed a focused full CP
test, top smoke, 20-case seeded top run, lint, and CDC. The 192-seed E2E run
below predates that one-line correction; the 200-seed CP campaign has since
passed again on the corrected worktree, including URG coverage gates. The
worktree change is uncommitted. Statuses below are
conservative summaries, not sign-off declarations. These A10 workstream labels
G0 and V1–V5 are specific to this RTM and distinct from the older V1–V5
verification layers in [VPLAN](VPLAN.md#verification-layers).

| A10 workstream | Current status | Strongest linked evidence | Next closure gap |
|---|---|---|---|
| G0 — baseline/specification | **Partial / in progress** | [2026-10-20 pushed-SHA refresh](../archive/verification_history/A10_DV_RUN_2026-10-20_CURRENT_SNAPSHOT_REFRESH.md); [clean-SHA replay record](../archive/verification_history/A10_DV_CLEAN_SHA_REPLAY_43DBBBC.md); see G0 rows below for ABI and traceability detail. | Reproduce the full required suite on one fixed SHA and complete requirement-to-test/checker/coverage/evidence mapping. |
| V1 — FP dot block | **Partial / open** | [Exact-main FP replay](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN1956F36_V1_FP.md); [parity/writeback proof-effort record](../archive/verification_history/A10_DV_RUN_2026-10-19_FP_PARITY_WRITEBACK_EFFORTS.md). | Close or disposition residual DUT coverage and prove the full-domain parity-to-writeback property; proof remains inconclusive. |
| V2 — command processor/completion | **Partial / open; 200-seed pushed-SHA and corrected-worktree replays passed** | [2026-10-20 pushed-SHA and post-correction refresh](../archive/verification_history/A10_DV_RUN_2026-10-20_CURRENT_SNAPSHOT_REFRESH.md); [earlier clean replay attempt (superseded blocker)](../archive/verification_history/A10_DV_RUN_2026-10-20_MAIN2D8050F_CP_CLEAN_REPLAY_BLOCKED.md); [exact-main CP replay](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN2F991DD_V2_CP.md). | Resolve residual raw condition/toggle coverage and broader lifecycle integration; capture the corrected RTL in a fixed pushed SHA for the final manifest. |
| V3 — DMA/SPAD/subsystem | **Partial / open** | [2026-10-20 pushed-SHA refresh](../archive/verification_history/A10_DV_RUN_2026-10-20_CURRENT_SNAPSHOT_REFRESH.md); [Exact-SHA V3 replay (`76cde0f`), with current-source identity audit](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN76CDE0F_V3.md). | Disposition subsystem raw DUT coverage and close broader fairness, fault/abort/reset, and cross-layer combinations. |
| V4 — DDR end-to-end | **Partial / open** | [2026-10-20 pushed-SHA refresh](../archive/verification_history/A10_DV_RUN_2026-10-20_CURRENT_SNAPSHOT_REFRESH.md); [192-seed E2E replay (`5dd6ed4`) with current-source identity audit and selected raw-DUT snapshot](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN5DD6ED4_V4_E2E.md); [earlier detailed raw-code audit (`2b18b5f`)](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN2B18B5F_V4_E2E.md). | Close the workload-specific DUT raw coverage gaps with the corresponding block/subsystem evidence; broaden reset/backpressure combinations. Selected E2E functional coverage does not close the workstream. |
| V5 — coverage/regression closure | **Open** | [FP result-path mutation replay](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN3CDB6CC_FP_MUTATION.md); see V5 rows below for CP, SVA, and other mutation evidence. | Complete fixed-SHA manifest/replay, project-wide P0 and code/assertion review, residual disposition, and final verification summary. |

> **2026-10-19 exact-SHA CP payload-forwarding update (`cd50605`):** A clean
> detached worktree passed the focused seed-reproducibility check and 200/200
> CP UVM/URG seeds. Each seed reached 32/32 scenario markers with UVM
> warning/error/fatal `0/0/0`; each of result/cycles/elements had 200 unique
> full-width values. URG `cp_cg` 63/63 variables + 34/34 crosses, payload
> 1/1, reset words 4/4, kind×delay×reset 24/24, abort timing 7/7; assertions
> 13 success / 0 failure / 0 incomplete, two RAL no-attempts, covers 4/4.
> CP/writer toggle changed from 13.21/41.81% to 16.10/50.43%; this is
> stimulus/coverage, not a PPA claim. `ai_smoke` and 20-case `ai_run` passed.
> Raw CP conditions/toggles and overall V2/V5/A10 remain open. [Run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAINCD50605_CP_PAYLOAD.md).

> **2026-10-19 exact-pushed-main V2 CP replay (`2f991dd`):** On clean
> detached SHA `2f991dd55ff885c4034faf7d7da773804e62ca58`, the current CP
> UVM source passed the 3-seed × 24-profile matrix (72/72) and the 200-seed
> random campaign (200/200); all runs had scenario bins 32/32 and UVM severity
> 0/0/0. URG gates passed `cp_cg` 63/63 variables + 34/34 crosses, high-payload
> 1/1, reset words 4/4, kind×delay×reset 24/24, abort timing 7/7; assertions
> 13 success / 0 failure / 0 incomplete, two UVM RAL internal no-attempts,
> covers 4/4. CP raw line/condition/toggle/FSM-transition/branch is
> 100/94.05/13.21/100/100%; writer is 100/100/41.81/100/100%. The residual
> toggle and raw condition items remain explicit, unwaived coverage work; this
> does not close V2/V5/A10. Exact run record:
> [A10_DV_RUN_2026-10-19_MAIN2F991DD_V2_CP.md](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN2F991DD_V2_CP.md).

> **2026-10-19 exact-pushed-main V4 192-seed DDR E2E (`5dd6ed4`):** A clean
> detached worktree at SHA `5dd6ed49e577f56ff86b9730fc74d3a8167b62cf` passed
> all 192 mixed-precision DDR E2E seeds. Per-seed markers and UVM severity
> gates passed 192/192 and 0/0/0; compile diagnostics had no `Warning-` or
> `Error-` lines. The E2E and four per-transaction AXI URG groups plus all 19
> checked functional points reached 100%; assertions 20 success / 0 failure /
> 0 incomplete, 2 UVM RAL internal no-attempts; covers 3/3. This is V4
> reproducibility evidence only: raw DUT coverage and V5/A10 disposition remain
> open. [Run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN5DD6ED4_V4_E2E.md).

> **2026-10-19 exact-main selected replay (`649c6c0`):** Clean detached worktree
> at pushed SHA `649c6c00dd22dc10910f1cc795df25fdff636b32` passed directed FP
> dot-core and maximum-length parity tests; three FP UVM seeds passed
> 1,452/1,452 bit-exact checks with severity 0/0/0; Python reference 19/19;
> DMA UVM 19/19, Control UVM 9/9, top smoke, and 20-case seeded top simulation
> passed. Corrected URG merges included compile plus run VDBs and loaded design
> without errors. This is selected reproducibility evidence only; V1-FP-04 and
> overall A10/V5 remain open. [Run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN649C6C0_SELECTED_REPLAY.md).

> **2026-10-19 V1-FP-04 proof-effort follow-up:** VC Formal `high` and
> `discovery` effort both had clean setup and non-vacuous assertion activation,
> but each timed out after 300 s without proof/counterexample; follow-on covers
> did not run. `no_decompose_expensive` is rejected by the installed
> V-2023.12-SP2 executable before checking. V1-FP-04 remains open, not waived.
> [Run record](../archive/verification_history/A10_DV_RUN_2026-10-19_FP_PARITY_WRITEBACK_EFFORTS.md).

> **2026-10-19 exact-main V2 CP high-payload replay (`35c7670`):** A clean
> detached worktree at pushed SHA
> `35c7670594c85d471bad1e5a975df7f16369c78f` passed seven seeds × 24 mixed
> error/abort/reset profiles (168/168); every profile had 32/32 scenario bins
> and UVM warning/error/fatal=`0/0/0`. URG: `cp_cg` 63/63 variables and
> 34/34 crosses; high-payload 1/1, mixed reset words 4/4, kind×delay×reset
> 24/24, abort timing 7/7; 13 assertions succeeded with 0 failure/incomplete,
> two UVM RAL no-attempts, and 4/4 covers matched. `ai_smoke` printed
> `TEST PASS`. CP/writer raw line/condition/toggle/FSM/branch were
> `100/94.05/13.21/100/100%` and `100/100/41.81/100/100%`; toggle remains
> residual, not waived. This is fixed-SHA evidence for the CP block slice,
> not V2/V5/A10 closure; fetch/compute/DMA endpoints are testbench modeled.
> See the [exact-SHA run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN35C7670_V2_CP_HIGH_PAYLOAD.md).

> **2026-10-19 seeded-random CP interaction follow-up:** From the `35c7670`
> baseline with the additive `cov-random-regress` target in the working tree,
> 200 seeds (`20262021..20262220`) ran the full CP UVM test without forced
> mixed-scenario plusargs. All 200 logs passed with scenario bins 32/32 and
> UVM severity 0/0/0. URG passed at 63/63 variables, 34/34 crosses, reset
> words 4/4, kind×delay×reset 24/24 and abort timing 7/7; assertions were 13
> success, 0 failure/incomplete, 2 UVM RAL no-attempts; covers 4/4. Top
> `ai_smoke` passed. CP/writer raw toggle remains 13.21%/41.81% and is not
> waived. This closes only the selected mixed error→abort→partial-reset
> recovery scenario slice; the wider V2/A10/V5 closure remains open. See the
> [random campaign run record](../archive/verification_history/A10_DV_RUN_2026-10-19_CP_RANDOM_200.md).

> **2026-10-19 CP high-payload slice (`90757f5b` dirty-worktree evidence):**
> Based on pushed HEAD `90757f5b75e3642c0f0e0bac3efc21ad4825f972`, not a
> fixed-SHA replay. Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64` completed
> 168/168 seven-seed × 24-profile CP runs. Every profile reached
> `scenario_bins=32/32`, the high-payload marker, and UVM severity `0/0/0`.
> URG measured `cp_cg` 63/63 variables + 34/34 crosses,
> `cp_high_payload` 1/1, mixed reset 4/4, kind×delay×reset 24/24, and abort
> timing 7/7. Assertions: 13 success, 0 failure/incomplete, two UVM RAL
> no-attempts; 4/4 covers matched. The corrected existing-report gate passed,
> and top `ai_smoke` printed `TEST PASS`. The v7 INT8 VDOT case checks
> `length=ffff`, task ID `c3a5`, CPLQ base `0x78000`, result `3e123456`,
> cycles `00010023`, elements `ffff`, all four completion words, and
> exactly-once tail advancement. This is a scoped CP block-level slice only;
> it does not close V2/A10/V5 or full top-level lifecycle integration. See the
> [run record](../archive/verification_history/A10_DV_RUN_2026-10-19_CP_HIGH_PAYLOAD.md).

> **2026-10-19 exact-main V5 FP result-path mutation replay (`3cdb6cc`):** On
> a detached clean worktree at pushed SHA
> `3cdb6cc8913d773b1a7d2bb899796ad53437e88f`, the two-seed FP dot UVM baseline
> and restore passed 484/484 bit-exact checks per seed with severity `0/0/0`.
> A temporary one-bit product-path mutant was detected by the independent
> scoreboard (`0/424/0` UVM severity; first result mismatch at transaction 0).
> The restored RTL SHA-256 matched baseline and the worktree was clean. This
> adds targeted V5 sensitivity evidence; it does not close V1/A10/V5. Details:
> [run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN3CDB6CC_FP_MUTATION.md).

> **2026-10-19 exact-current-main V2 CP seed expansion (`3855d51`):** On
> pushed `main` SHA `3855d513614782b14163e4a59c2be266b1c65998`, a detached clean
> worktree passed seven seeds × 24 mixed profiles (168/168); each profile had
> 31/31 scenario bins and UVM warning/error/fatal=`0/0/0`. URG gates were
> `cp_cg` 61/61 variables + 34/34 crosses, reset words 4/4, kind×delay×reset
> 24/24, and abort timing 7/7. Assertions: 13 success, 0 failure/incomplete,
> two UVM RAL no-attempts; 4/4 covers matched. Exact-SHA top `ai_smoke` passed.
> This strengthens repeatability of the existing CP suite, not full V2 closure.
> The 15 raw CP condition outcomes remain raw-uncovered but have the existing
> formal/assume-guarantee disposition (no waiver); raw toggle and broader
> lifecycle closure remain open. [Run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN3855D513_V2_CP_SEED_EXPANSION.md).

> **2026-10-20 V2 source-identity scope correction (`585854b`):** A
> read-only audit reconfirmed the archived `3855d513` campaign's 168/168
> logs, 31/31 scenario bins per profile, zero UVM warning/error/fatal,
> functional coverage 61/61 variables + 34/34 crosses, 13 assertion
> successes with zero failures/incomplete, 4/4 cover matches, and top
> `ai_smoke` PASS. The earlier source comparison omitted
> `dv/block/command_processor/uvm`; the corrected comparison
> `git diff --name-status 3855d513..585854b -- rtl/control dv/block/command_processor/uvm dv/uvm dv/subsystem/top_smoke/sim`
> finds changes in that block-UVM Makefile and package. Product RTL, shared
> top UVM, and top-smoke inputs are unchanged, but the CP block test sources
> are not identical. Therefore the archived 168/168 results remain valid for
> SHA `3855d513` only and must not be represented as a current-main replay.
> This is not a fresh simulation at `585854b`; the clean-current-SHA replay
> remains open. A fresh Rocky license probe returned FlexNet 241 / TCP timeout,
> so no VCS rerun was attempted.

> **2026-10-19 exact-current-main V3 replay (`76cde0f`):** Clean detached
> worktree on pushed SHA `76cde0f4f14912226f9eff2b5bcf86222d326ac9` passed the
> 10-seed DMA–SPAD–CNM regression, 16/64/300-cycle RREADY stress, reset-delay
> cutpoints 0/1/2/3, standalone 10k-cycle SPAD arbiter fairness/coverage, and
> top `ai_smoke`. All 10 subsystem seeds and four reset runs had UVM severity
> 0/0/0. Combined URG: RREADY 4/4 variables + 3/3 crosses; parity×abort×reset
> 4/4 + 2/2; assertions 29 success, 0 failure/incomplete, 2 UVM RAL
> no-attempts. Standalone arbiter: line/condition/branch/toggle
> `100/86.89/100/10.73%`; its 8 raw condition residuals retain the separate
> non-vacuous formal disposition at `d0ae9b5`. DMA/SPAD/CNM subsystem raw DUT
> coverage residuals, broader combinations, and full V3/A10/V5 closure remain
> open. See the [exact-current-main run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN76CDE0F_V3.md).

> **2026-10-19 exact-SHA V2 CP replay (`aee74ef`):** Clean detached worktree;
> CP 72/72 mixed reset/error/abort profiles passed, each with scenario bins
> 31/31 and UVM severity 0/0/0. URG gates: 61/61 variables, 34/34 crosses,
> reset-word 4/4, mixed-kind×abort-delay×reset cross 24/24, abort timing 7/7;
> 13 assertions succeeded, 0 failed/incomplete, 2 UVM RAL internals unattempted,
> and 4/4 covers matched. CP raw line/FSM-transition/branch coverage is
> 100/100/100%; condition is 237/252 (94.05%). The 15 raw-uncovered condition
> outcomes have the existing formal/assume-guarantee disposition recorded in
> the RTM condition-disposition section; they are not waived or rewritten.
> Completion-writer line, condition, FSM-transition, and branch coverage are
> all 100%. Raw toggle and broader lifecycle requirements remain open.
> Exact-source top `ai_smoke`
> passed. This closes only the exercised CP slice, not all V2/A10/V5. See the
> [run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAINAEE74EF_V2_CP.md).

> **2026-10-19 当前 `main` 的 V1 FP block 随机回归（`1956f36`）：** exact-SHA clean worktree 中 8 seeds × 200 random vectors 均通过；每 seed bit-exact scoreboard 为 484/484、UVM warning/error/fatal=`0/0/0`，peak outstanding reads=2；URG 六个 FP 功能覆盖组均 100%。这只关闭所选 block-UVM 可复现性切片；V1-FP-04 parity→writeback formal、DUT residual coverage 及 A10/V1–V5 仍未闭环。见[运行记录](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN1956F36_V1_FP.md)。

> **2026-10-19 V1 FP directed/max-parity 更新（`9e497a5`）：** 最新 pushed `main` 的 clean detached worktree 通过 `dot-core-test` 与 Python reference tests 19/19。BF16/FP16 × final A/B 四个最大长度 parity cases 均接受/排空 65,536 笔有序 reads、peak outstanding=2、parity 后禁止目的写回，并在不复位下 recovery 成功、写回 `0x3f800000`。这是 directed simulation 与软件模型证据；V1-FP-04 full-domain formal 仍未关闭。见[运行记录](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN9E497A5_V1_FP_DIRECTED.md)。

> **2026-10-19 固定 SHA 的 V4 混合精度 DDR E2E（`2b18b5f`）：** 在已推送 `main` 的 `2b18b5ffe99674a908fe47d83d44c993e99ccbf2` detached clean worktree 上，Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64` 的官方 192-seed 顶层回归（`20261101..20261292`）通过。192 个 seed 均有 `[MIXED_E2E_PASS]`，非零 UVM severity 为 0，运行前后 worktree clean。Makefile 要求的 E2E 组、四个逐事务 AXI 组及 19 个功能点均为 100%；额外 `cp_error_position` 为 2/2。URG assertions：20 项成功、0 失败/未完成、2 项 UVM RAL 内部属性未触发；3/3 AXI stall cover 命中。该结果只关闭选定的 V4 随机 E2E 切片；全设计 DUT-only coverage disposition 与 A10/V1–V5 仍未闭环。详见[运行记录](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN2B18B5F_V4_E2E.md)。

> **2026-10-19 exact-SHA selected baseline replay (`2166334`):** A detached
> initially clean worktree at pushed SHA
> `21663348789175ad7dc74bc2934302255b25bb4b` passed selected FP directed and
> three-seed bit-exact UVM (1,452 scoreboard transactions total), FP reference
> model 19/19, DMA UVM 19/19, Control UVM 9/9, top `ai_smoke`, and 20/20
> seeded top cases. DMA/Control per-test UVM warning/error/fatal were `0/0/0`;
> URG reports were generated. This establishes reproducibility for the listed
> slice only: V1-FP-04 parity-to-writeback formal remains inconclusive, and
> CP lifecycle, broad V3/V4 coverage disposition, and V5 remain open. See the
> [run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN2166334.md).

> **2026-10-19 V1 FP parity/writeback composition attempt:** On the current
> worktree, two separately checked full-domain helper lemmas passed with clean
> setup and non-vacuous activation: pending-parity blocks final-element compute;
> same-cycle final-element parity cutoff is not after the element. A new lean
> arithmetic-stub control proof used these as explicit assume-guarantee inputs,
> plus the established response-index/cutoff bounds. Its full-domain
> `ST_WRITE -> pending_error_r != ERR_PARITY` assertion was non-vacuous, but
> remained `checking` through 150 s (no proof/counterexample); the two later
> covers were not run. This is inconclusive, not PASS, and V1-FP-04 remains
> open. Product RTL/SPEC/ABI did not change. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-19_FP_PARITY_WRITEBACK_COMPOSITION.md).

> **2026-10-19 latest SPAD arbiter coverage/formal follow-up (`d0ae9b5`):**
> Priority/response VCS-URG coverage on `a1e87d9652ae84ed98ffcfcacc1a396064544f3b`
> passed the 10k-cycle fairness campaign, 12 legal data-plane fallback cases,
> descriptor/completion priority, and response alignment. Raw line/condition/
> branch/toggle=`100.00/86.89/100.00/10.73%`; all eight raw condition tuples
> listed as uncovered in that URG report are dispositioned by VC Formal
> `V-2023.12-SP2` at `d0ae9b5907ae7465a4462340511e868e8b1f1218`: 8/8 assertions
> proven/non-vacuous and 4/4 covers reached, with no request-protocol
> assumptions. Raw URG remains 86.89% (no synthetic hits/waivers). `ai_smoke`
> and 20-case seeded `ai_run` pass at `d0ae9b5`. This is a selected V3
> scheduler slice, not V3/A10/V5 closure. See the [latest SPAD arbiter run
> record](../archive/verification_history/A10_DV_RUN_2026-10-19_SPAD_ARB_PRIORITY.md).

> **2026-10-19 earlier SPAD arbiter coverage follow-up (`cc89574`, superseded by `a1e87d9` below):**
> VCS/URG license access recovered. On exact source commit
> `cc89574ad5a69947d6dd1fff9210456c3516b867`, the dedicated arbiter line /
> condition / branch / toggle coverage run passed and loaded in URG; DUT raw
> results are `96.79/81.97/96.97/6.22%`. The 10,000-cycle seeded fairness run,
> all six request forms, CNM/DMA contention, parity alignment, and 12 directed
> RR fallback selections passed. Top `ai_smoke` printed `TEST PASS`. The CPL
> selection source line/branch and residual conditions remain open; this is
> not full V3/A10/V5 closure. See the [SPAD arbiter run record](../archive/verification_history/A10_DV_RUN_2026-10-19_SPAD_ARB_COVERAGE.md).

> **2026-10-19 source-identity reconciliation:** At comparison endpoint
> `c256522`, the currently relevant V1–V4 RTL/verification scopes were
> compared with their recorded passing baselines. The selected evidence remains
> current only for the paths explicitly checked; follow-up Control/top-smoke
> worktree runs are distinguished from clean detached-SHA replays. No single
> current-HEAD full A10 regression is claimed. See the [source identity audit](../archive/verification_history/A10_DV_SOURCE_IDENTITY_2026-10-19.md).

> **2026-10-19 precheck attempt at `db2456b`:** A4 reference-model (1,000
> deterministic cases) and Transformer mapper (30 descriptors/31 tensors)
> passed. The subsequent VCS `ai_quick` stage did not produce a current
> simulator run or `TEST PASS`; the bridge output/log was incomplete and the
> license probe reported `SERVER_UNREACHABLE`. Do not count this as a smoke
> pass. See the [precheck attempt record](../archive/verification_history/A10_DV_RUN_2026-10-19_PRECHECK.md).

> **2026-10-18 CP decode busy-hold formal follow-up (based on pushed `5439cb7`):** VC Formal `V-2023.12-SP2` setup check reported no setup issues; 5/5 assertions were proven non-vacuously and 3/3 covers were reached. New properties prove the `compute_busy` decode launch guard and that tile-pipeline `busy/done` remain owned by `ST_TILE`. Five of the 23 CP raw condition misses now have non-vacuous formal disposition; two more are structurally impossible by the `cmdq_empty` definition. One disabled-queue operand combination is semantically masked; 15 outcomes still require endpoint/queue integration review. This is a formal-harness update only, with no product RTL/SPEC/ABI change; V2/A10 remain open. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_CP_DECODE_BUSY.md#formal-follow-up-decode-compute-busy-launch-guard).

> **2026-10-18 working-tree V2 CP decode busy-hold increment (based on pushed `2317abb`):** Corrected the macro-child decode-abort synchronization in the UVM sequence and extended `CP_SUBMIT_GUARD` to hold `compute_busy` for two cycles in `ST_DECODE`, verify no side effects/pointer movement, then verify one launch and completion after release. Focused CP cases, full CP UVM (`31/31` scenario bins), 72/72 three-seed × 24-profile URG campaign, and top `ai_smoke` passed; UVM severity was `0/0/0`. CP raw line/FSM/branch=`250/250`, `6/6` states + `13/13` transitions, and `67/67` branches; condition coverage=`229/252` (90.87%), with 23 outcomes still requiring disposition. Thirteen assertions succeeded, zero failed/incomplete, two UVM RAL no-attempts; four covers matched. This is shared-worktree evidence, not a clean-SHA replay, and does not close V2/A10. No RTL/SPEC/ABI change. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_CP_DECODE_BUSY.md).

> **2026-10-18 clean selected-subset replay at pushed `ad88b39`:** A detached clean worktree on Rocky 8.10 / VCS+URG V-2023.12-SP1 passed FP dot UVM (3 seeds × 200 random vectors; 484/484 bit-exact checks per seed), CP/Completion UVM coverage (72/72 profiles; 61/61 functional variables, 34/34 crosses, reset words 4/4, kind×delay×reset cross 24/24, abort timing 7/7), DMA UVM (19/19 tests; 55 scoreboard-pass markers), Control UVM (9/9 tests), top `ai_smoke`, seeded top random (20 cases), and mixed-precision DDR E2E coverage (16/16 profiles plus 192/192 random seeds). Every E2E run contained the SLVERR and E2E PASS markers with zero nonzero UVM severity; AXI-Lite response and mixed-precision E2E URG groups were 100%. The worktree remained clean. This closes reproducibility for these selected test sets only; full V1–V5 closure remains OPEN, including FP parity-to-writeback formal, CP raw RTL coverage disposition, DMA/SPAD fairness/broader interactions, top coverage disposition, and overall V5 review. Details: [clean-SHA run record](../archive/verification_history/A10_DV_RUN_2026-10-18_CLEAN_AD88B39.md).

> **2026-10-18 V5 AXI4 coverage-model correction (exact replay at `9e05dfc`):**
> The AXI4 event coverpoint is now typed to its five-value protocol enum, and
> address-only size/length fields are sampled only on AR/AW. The 192-seed DDR
> E2E campaign and top smoke passed on an isolated exact-main snapshot. URG
> aggregate coverage is 95.57%; all five AXI4 event bins and selected E2E and
> transaction-level stall/latency groups hit 100%. Narrow-32 transfers and
> non-OKAY AXI-Lite responses remain unexercised; this is a coverage-model
> correction and selected V4 evidence, not V5/A10 closure. See the [coverage
> correction run record](../archive/verification_history/A10_DV_RUN_2026-10-18_AXI_COVFIX.md).

> **2026-10-18 exact-main V4 DDR E2E replay (`968c8bc`):** The 192-seed
> top-level campaign passed 192/192 at pushed `main`; all logs had UVM
> warning/error/fatal=`0/0/0`, and the selected E2E functional points and four
> transaction-level AXI gap/backpressure groups were 100%. The aggregate URG
> score was 90.63%: detailed review identified a malformed generic AXI4 `kind`
> coverpoint (`int` auto-binned as 64 ranges for a five-value enum), while
> narrow-32 transfer, oversized burst, and non-OKAY AXI-Lite responses were
> not exercised by this aligned success-path workload. This is scoped V4
> evidence—not V4/V5/A10 closure. The AXI coverage model and all remaining
> bins require explicit V5 repair/disposition. See the [exact-main run
> record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-main-v4-mixed-precision-ddr-e2e-replay-at-968c8bc).

> **2026-10-18 exact-main V2 CP/Completion matrix replay (`b4c9f8b`):** The
> three-seed × 24-profile campaign passed 72/72 profiles with 31/31 scenario
> bins and UVM severity `0/0/0`. URG: `cp_cg` 61/61 variables + 34/34 crosses,
> mixed reset words 4/4, kind × delay × reset 24/24, abort timing 7/7; 13
> assertions succeeded, 0 failed/incomplete, two UVM RAL no-attempts, and four
> covers matched. CP raw coverage remains 250/250 lines, 228/252 conditions,
> 6/6 states + 13/13 transitions, 65/67 branches; completion writer remains
> 100% on line/condition/FSM/branch. This closes only the exercised profile
> matrix, not all V2/A10. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-main-cpcompletion-coverage-replay-at-b4c9f8b).

> **2026-10-18 exact-main V1 directed-core refresh (`bcc1fba`):** `dot-core-test`
> passed the BF16 dot-core directed suite and all four maximum-length parity
> combinations (BF16/FP16 × final A/B word). Each failed operation drained
> 65,536 accepted reads, maintained peak outstanding=2, suppressed writeback,
> then recovered with result `0x3f800000`. This strengthens the V1 directed
> simulation slice but does not close V1-FP-04: the full-domain formal
> parity-to-writeback property remains inconclusive. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-main-fp-directed-core-and-maximum-parity-replay-at-bcc1fba).

> **2026-10-18 exact pushed-main G0 replay (`1fe66f0`):** On Rocky Linux
> 8.10 / VCS+URG `V-2023.12-SP1_Full64`, FP UVM passed 3 seeds × 200 random
> vectors per format (484/484 bit-exact transactions per seed, severity
> `0/0/0`, peak outstanding reads=2), Python reference tests passed 19/19,
> Control UVM passed 9/9, DMA UVM passed 16/16, and exact-SHA top `ai_smoke`
> passed. URG databases were generated for FP/Control/DMA. This is selected
> baseline reproducibility only: formal FP parity/writeback disposition, CP
> residuals/lifecycle, broader V3, full V4, and V5 remain open. Details and
> exact artifact paths are in the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-pushed-main-baseline-replay-at-1fe66f0).

> **2026-10-18 CP macro event-only frontend-error increment (tree based on pushed `651b7a7`):** Added two `CPLQ_SIZE=0` macro-child cases for invalid child descriptor (`0x15a0`, `ERR_DESC`) and dependency timeout (`0x15b0`, `ERR_DEPENDENCY`). Both verify one parent event, one CMDQ-head advance, no child launch/later-child fetch, no completion write, and no CPLQ-tail advance. Focused and full CP UVM, 72/72 three-seed × 24-profile runs, URG/gates, and top `ai_smoke` passed; UVM severity=`0/0/0`. CP raw coverage is 250/250 lines, 228/252 conditions, 6/6 states + 13/13 transitions, and 65/67 branches; remaining condition/branch bins and V2/A10 stay open. This checks the existing zero-CPLQ compatibility path; no RTL/SPEC/ABI changed and no new normative ABI rule is asserted. See [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-cp-macro-child-event-only-frontend-errors-with-cplq-disabled).

> **2026-10-18 CP macro-child error ownership increment (candidate based on pushed `1c1ab96`):** `CP_MACRO_CHILDREN` now checks that an invalid fetched child and an unpublished dependency timeout each retire exactly one parent-owned error completion, without launching later children. Focused CP, full UVM, 72/72 coverage profiles, and top `ai_smoke` passed with UVM severity `0/0/0`. Raw CP coverage is now 250/250 lines, 228/252 conditions (90.48%), 6/6 states and 13/13 transitions, 65/67 branches (97.01%); 24 condition tuples and two branch bins remain open. This adds V2 evidence but does not close V2/A10. See [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-cp-macro-child-error-ownership-increment).

> **2026-10-18 CP abort-pending raw-condition follow-up (based on pushed `22919a8`):** Focused `CP_ONLY_CASE=17` passed with UVM severity `0/0/0`; the isolated URG report confirmed the fetch-stage sticky-abort tuple at line 433. New `ap_decode_abort_pending_requires_live_abort` proves the otherwise-unhit `ST_DECODE && abort_pending_r && !abort` tuple unreachable, with VC Formal 3/3 assertions proven/non-vacuous and both existing covers reached. This dispositions one raw condition tuple only: CP remains 226/252 conditions and 63/67 branches, while other raw misses and V2/A10 remain open. See [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-cp-abort-pending-raw-condition-disposition).

> **2026-10-18 CP tile-launch ownership follow-up (tree based on `522df73`):** Focused tile SVA/cover passed, the full 72-profile CP coverage matrix and URG merge passed, and top smoke passed. Assertion summary: 13 successes, 0 failures/incomplete, two UVM RAL no-attempts; four covers matched, with the tile ownership cover matching 216 times. CP raw code coverage remains lines 250/250, conditions 226/252 (89.68%), branches 63/67 (94.03%), FSM 6/6 states and 13/13 transitions; completion writer is 100% for line/condition/branch/FSM. The four CP raw branch bins and remaining condition bins remain open; the checker is a bounded lifecycle assertion, not a claim of raw-bin closure. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-cp-tile-launch-ownership-and-raw-code-coverage-disposition).

> **2026-10-18 CP submit-guard follow-up (tested tree based on `7aafb72`):** The dependency-wait `ST_DECODE` re-submit scenario now has a passing focused assertion/cover, full CP suite, 72/72 three-seed × 24-profile URG matrix, and top smoke. UVM severity=`0/0/0`; three CP covers matched; no assertion failures/incomplete. Mixed abort/reset testbench synchronization was corrected. This adds evidence for a bounded command-admission guard and testbench robustness; it does not close CP raw code coverage, the full CP lifecycle, V2, or A10. See [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-cp-submit-guard-and-mixed-reset-synchronization-follow-up).

> **Latest exact-current-main V2 CP/Completion replay (`d0babfb`, 2026-10-18):** 72/72 profiles passed (three seeds × 24 error/abort/reset cases); every profile reached 31/31 scenario bins with UVM warning/error/fatal=`0/0/0`. URG: `cp_cg` 61/61 variables + 34/34 crosses, reset words 4/4, mixed kind×delay×reset 24/24, abort timing 7/7. Thirteen assertions: 11 successes, 0 failures/incomplete, two unattempted UVM RAL checks; both covers matched. Exact-main `ai_smoke` also passed. This closes only the tested CP interaction matrix, not raw DUT code coverage, all CP lifecycle requirements, or V2/A10. See the [exact-main replay record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-v2-cpcompletion-replay-at-d0babfb).

> **V3-DMA-01 write-ID slot addendum (2026-10-18, candidate based on `3014be4`):** `dma_store_four_booo_test` exercised all four accepted write IDs `8..11` and reverse BID completion `11..8`, checked all 32 stored words, and confirmed response drain. Focused plus full DMA regression passed 17/17; UVM warning/error/fatal=`0/0/0`, random stress=20/20, top `ai_smoke` PASS. URG write-response tracker line/branch coverage is 100%; condition coverage remains 66.67%. This is an incremental block-level result, not complete DMA V3 or A10 closure. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-dma-four-write-id-slot-coverage-increment).

> **2026-10-18 V3 prolonged DMA R-channel backpressure increment (candidate based on `0da26d4`):** The DMA-SPAD UVM test now supports explicit 16/64/300-cycle `RREADY` stalls, with UVM checks for stable AXI R payload, response drain, and all 32 SPAD words. All three profiles passed with severity `0/0/0`; URG covered all three stall bins and completion crosses (3/3 each). Assertion summary: 8 DUT-facing successes plus one UVM framework check, 0 failures/incomplete, and two UVM RAL no-attempts. The default three-seed DMA-SPAD regression and top `ai_smoke` also passed. Product RTL/SPEC/ABI are unchanged. This closes only prolonged response-channel backpressure; scheduler admission fairness and broad fault×abort×reset remain open. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-v3-prolonged-axi-rready-backpressure-profiles).

> **2026-10-18 exact-current-main V3 DMA-SPAD replay (`188e523`):** On
> Rocky Linux 8.10 / VCS+URG `V-2023.12-SP1`, three subsystem seeds each
> emitted `[TEST_DONE]`, all nine runtime pass markers, and UVM severity
> `0/0/0`. The focused 16-cycle AXI RREADY-stall test held the response
> payload stable and matched all 32 SPAD words. Selected URG groups were
> 100%; 29 assertions succeeded, 0 failed/incomplete, two UVM RAL internals
> were unattempted, and both selected covers matched. This closes only the
> exercised V3 subsystem/backpressure slice, not all V3 or A10. See the
> [exact-main run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-v3-dma-spad-subsystem-replay-at-188e523).

> **2026-10-18 exact-current-main V1 FP replay (`08f398e`):** On Rocky 8.10 /
> VCS+URG `V-2023.12-SP1_Full64`, the selected directed core and four
> maximum-length BF16/FP16 A/B parity-drain/no-reset-recovery cases passed.
> Three UVM seeds passed 484/484 bit-exact transactions each with severity
> `0/0/0`; all six selected functional groups were 100%, and Python reference
> tests passed 19/19. The DUT core measured line/condition/FSM/branch
> `97.96/97.00/85.71/92.86%`. The main `state_r` FSM covered all 5 states and
> 10 transitions; `pending_error_r` covered 6/6 states and 14/18 transitions.
> Three prior-error-to-protection transitions are excluded by proved canonical
> assertions, but the parity-to-protection transition remains open. Three raw
> RTL lines and four branch bins remain unhit; the legal-interface invariant
> dispositions are documented without converting those URG misses to hits.
> Full-domain parity-to-writeback proof remains open. This is a focused V1
> slice, not V1/A10 closure. See the [exact-main run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-v1-fp-replay-at-08f398e).

> **2026-10-18 V2 exact-main CP mixed-reset replay (`e24b770`):** Current
> pushed main passed 72/72 complete CP-suite profiles (3 seeds × 24 error,
> abort-delay, and completion-reset combinations), each with all 31 scenario
> bins and UVM warning/error/fatal=`0/0/0`. URG `cp_cg` was 61/61 variables
> + 34/34 crosses; reset bins 4/4, kind×delay×reset 24/24, abort timing
> 7/7. Eleven assertions succeeded, none failed/incomplete, two UVM RAL
> internals had no attempts, and both covers matched. This is a selected V2
> slice, not full command-lifecycle or A10 closure. See the [run evidence](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-v2-command-processor-mixed-reset-replay-at-e24b770).

> **2026-10-18 exact-current-main V2 CP/completion suite (`1655db9`):** The
> full `cov-regress` matrix passed 72/72 profiles (3 seeds × 24 mixed
> error/abort-delay/completion-reset combinations), with 31/31 scenario bins
> and UVM severity `0/0/0` in every log. URG `cp_cg` reached 61/61 variables
> + 34/34 crosses, reset words 4/4, kind × delay × reset cross 24/24, and
> abort timing 7/7. Eleven assertions succeeded, none failed/incomplete; two
> UVM RAL internals had no attempts and both covers matched. The real CP,
> completion writer, and tile scheduler are under test; descriptor fetch/DMA
> are behavioral endpoints, so this does not close external descriptor-fetch
> integration or V3 concurrency. See the [exact-main run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-v2-cpcompletion-full-suite-replay-at-1655db9).

> **2026-10-18 V4 exact-main randomized E2E update (`3345286`):** The
> requirements exercised by `uvm_mixed_precision_ddr_e2e_random_cov_regress`
> were replayed at the exact pushed SHA: 192/192 seeds passed with zero
> nonzero UVM severity summaries. URG `e2e_cg`, four AXI per-transaction
> back-pressure/latency groups, and all Makefile-gated functional points were
> 100%; 20 assertions succeeded, none failed/incomplete, two UVM RAL internals
> had no attempts, and 3/3 AXI stall covers matched. This is a selected V4
> slice, not full V4 or A10 closure. See the [run evidence](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-v4-randomized-ddr-e2e-at-3345286).

> **2026-10-18 exact-current-main CP/completion replay at `9dce04d`:** The
> 3-seed × 24-profile mixed prefix-error/abort/reset campaign passed 72/72;
> every profile hit 31/31 scenario bins with UVM severity 0/0/0. URG reports
> `cp_cg` 61/61 variables + 34/34 crosses, reset bins 4/4, kind×delay×reset
> crosses 24/24, and abort timing 7/7. Ten testbench/DUT-facing assertions and
> one UVM framework assertion succeeded; two UVM RAL internals had no attempts;
> no assertion failed or was incomplete, and both cover properties matched.
> This closes only the exercised CP mixed-reset interaction, not all V2 or
> A10. Exact commands and artifacts are in the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-v2-command-processor-mixed-reset-replay-at-9dce04d).

> **2026-10-18 exact-main FP replay at `880c697`:** FP directed core and
> maximum-length parity stress passed; three UVM seeds passed 484/484 each
> with UVM severity 0/0/0, peak outstanding=2, and all six selected FP
> functional groups at 100%; Python reference model passed 19/19. URG had one
> DUT request-stability SVA with 22,676 successes, one UVM framework assertion,
> two UVM RAL no-attempts, and both covers matched. DUT line/condition/FSM/branch
> was 97.96/97.00/85.71/92.86%; residual code-coverage disposition remains
> open. This strengthens exact-SHA V1 reproducibility but does not close the
> full-domain parity lifecycle proof or V1-FP-04. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-fp-baseline-at-880c697).

> **2026-10-18 current-main FP SPAD stall/latency stress at `90ddbbd`:** The
> mixed BF16/FP16 dot throughput target passed six seeded profiles covering
> request back-pressure at 0/30/60% and ordered-response jitter up to 11 cycles;
> all lengths 1..1024 produced 108 checked format/length rows. This uses the
> unit SPAD model (not DMA contention) and supplements, but does not replace,
> the existing three-seed UVM/URG evidence. Full-domain parity/writeback formal
> and V1-FP-04 remain open. Exact data and the corrected marker-count audit are
> in the [2026-10-18 run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-current-main-fp-spad-latencybackpressure-stress).

> **2026-10-18 exact pushed SHA `622ecc7` replay:** On Rocky 8.10, the current pushed commit passed the FP directed block test, FP mixed-dot UVM/URG (three seeds, 484/484 bit-exact transactions per seed), Python model (19/19), DMA UVM (16/16), Control UVM (9/9), top `ai_smoke`, seeded top `ai_run` (20 cases), and canonical FP formal (12/12 assertions, both selected covers). The three length-1..4 FP parity lifecycle properties under the two-cycle SPAD timing model also re-proved non-vacuously at safe depths 224/27/206. DMA and Control selected functional groups were 100%; their URG summaries had 0 failures/incomplete and two unattempted UVM RAL internals each. This is an exact-commit selected replay, not overall A10/V1–V5 closure; full-16-bit parity proof and V5 global coverage disposition remain open. Detailed commands, versions, tool caveats, and logs: [622ecc7 run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-pushed-sha-622ecc7-replay).

> **2026-10-18 V1 maximum-length FP parity at current `main` `e06f49c`:** A fresh Rocky 8.10 / VCS `V-2023.12-SP1_Full64` run passed all four `length=16'hffff` cutoffs (BF16/FP16 × final A/B word). Every case accepted and drained 65,536 ordered reads, retired `ERR_PARITY=5` after a 65,534-element prefix, reached peak outstanding=2 in 98,306 cycles, emitted exactly one error/done completion, and issued zero destination writes. Each was followed without reset by a clean length-1 recovery writing FP32 `1.0` (`0x3f800000`; two reads, one write). Fresh output: `/tmp/nmaforge_e06f49c_fp_max_parity_20261018/`; compile/run logs had no `Warning-`, `Error-`, or clock-skew diagnostics (the VCS ASLR notice was informational). This supersedes the prior dirty-worktree-only qualification for these four simulation scenarios; it is directed simulation, not URG coverage or a full-domain formal proof. V1-FP-04 and overall A10 remain open. See the [exact-current-main run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-maximum-length-fp-parity-replay).

> **2026-10-18 `98675d08` replay gate (latest previously pushed docs snapshot `9ddbb32`):** The
> detached clean validation worktree was at
> `98675d08f44856d2023a6840cb117d1f47d8daf2`; GitHub `main` is now
> `9ddbb327bc0e0e5c14ce0a160e77f75dbef69315`, a documentation-only descendant.
> RTL, test, and formal inputs match the tested `98675d08` snapshot.
> Current FP Python reference tests pass 19/19, and no product RTL differs from
> the previously replayed `43dbbbc` baseline. The selected exact-SHA VCS replay
> stopped before any simulation: the default wrapper selected the absent
> `linux/bin/vcs1`; the installed compiler is under `linux64/`, and its
> `VCS_ARCH_OVERRIDE=linux64` startup probe rejects WSL2 kernel
> `6.6.87.2-microsoft-standard-WSL2`. No VCS regression on this SHA is claimed;
> this is an environment/tool-compatibility stop, not a design test failure.
> The canonical VC Formal target did run at this clean SHA: setup clean,
> 12/12 selected assertions proven, and 2/2 covers reached. This is a focused
> baseline only; full-domain parity/writeback remains open. The first exact-SHA
> bounded replay was interrupted by a transient license-server outage; after
> connectivity returned, a fresh isolated replay passed all 5 assertions and
> both depth-5 covers. This closes only the bounded length-1..4 property set,
> not the full 16-bit parity/writeback relation. Details are in the [run
> record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-sha-bounded-parity-formal-rerun-after-license-recovery).
> At `98675d08`, exact-commit FP/DMA/Control/top replay and V5 disposition were
> still pending. The selected FP/DMA/Control/top replay is now complete at
> `622ecc7` as recorded above; V5 global coverage disposition remains open.
> Details of the historical attempt: [2026-10-18 run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-98675d08-replay-attempt).

> **2026-10-18 current-main canonical V1 formal at `c9b80f8`:** A clean
> detached worktree at the pushed `main` commit passed VC Formal setup and all
> 12 selected canonical assertions; ten implication properties were reported
> non-vacuous, while the two direct Boolean invariants have no antecedent-based
> vacuity metric. Both selected covers were reached (depths 2 and 7). This is
> exact-commit evidence for the canonical focused invariants only; full-domain
> parity-to-writeback, V1-FP-04, VCS/URG replay, and A10 remain open. See the
> [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-current-main-canonical-v1-fp-formal-at-c9b80f8).

> **2026-10-18 two-cycle SPAD FP formal probes (working source based on `e85ba31`):** Added a separate response model that returns each accepted FP read exactly two sampled clocks later, matching the documented scalar read latency. In the full 16-bit length domain, final-pair/parity overlap, parity exclusion from `ST_WRITE`, and same-cycle parity blocking final compute were each non-vacuous but timed out at 180 s without counterexample or proof. Under a separate length-1..4 wrapper with the same two-cycle contract, all three properties proved non-vacuously at safe depths 189, 27, and 194. The wrapper models only core-facing response-valid timing; it does not instantiate the real arbiter/SRAM, and returned data/parity remain abstract. The short-vector parity lifecycle slice is closed under this contract, but full-domain V1-FP-04 remains open; randomized-latency UVM remains necessary. Details: [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-fp-parity-probes-with-two-cycle-spad-response-model).

> **2026-10-18 final-pair parity reachability follow-up (working source based on `decb969`):** Added diagnostic covers for a parity response coinciding with `pair_ready` at the final element. VC Formal `V-2023.12-SP2` classified that overlap as `uncoverable` for lengths ≤4 (safe depth 41), but the unrestricted 16-bit cover remained `checking` through 180 s and timed out. This is not full-domain unreachability and does not close V1-FP-04. The canonical focused FP target still passed 12/12 assertions and 2/2 covers after Tcl selector changes. VCS/UVM current-commit replay and A10 closure remain open. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#final-pair-parity-reachability-cover-2026-10-18).

> **2026-10-18 final-ready-pair frontier lemma:** A verification-only cutpoint asserting `last_element && pair_ready -> response_word_index >= words_needed` was non-vacuous but timed out in both full-domain (180 s) and bounded length-1..4 (180 s, then 360 s) VC Formal runs. It has no counterexample, but no proof either; do not rely on it for parity disposition. V1-FP-04 remains open. Exact probes and process audit are in the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#final-ready-pair-response-frontier-lemma-probes-2026-10-18).

> **2026-10-18 V3 downstream AXI backpressure increment:** Added bounded
> DMA R-channel `RREADY` stall coverage: hold the DUT-side ready low for 16
> cycles during valid response, check stable response payload, release, and
> scoreboard all four bursts/32 words. Focused test and three-seed DMA–SPAD
> subsystem regression passed with zero UVM warning/error/fatal; URG merge and
> top `ai_smoke` also passed. This closes only the bounded downstream AXI
> backpressure scenario, not multi-client fairness or V3 overall. Exact commands,
> root-cause notes, and artifact paths: [2026-10-18 run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-v3-axi-rready-downstream-backpressure-increment).

> **2026-10-18 baseline replay at `edf115cd`:** Control UVM passed 9/9 and DMA UVM passed 16/16 (the current DMA Makefile has 16 entries; an older summary of 15 is stale), each with per-test UVM warning/error/fatal `0/0/0`; Control logs contain `[TEST_DONE]`, DMA logs contain `[SB_PASS]`/`[SB_ABORT_PASS]`. Top `ai_smoke` exited 0 with `TEST PASS`. Rocky 8.10, VCS script `V-2023.12` with V-2023.12-SP1 linked libraries. Compile had non-fatal clock-skew warnings. URG was not run; its version probe failed, so no coverage merge/claim. This is a scoped replay, not clean-worktree or full A10 closure. See the [detailed run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-edf115cd-controldmatop-baseline-replay).

> **2026-10-18 `edf115cd` FP dot UVM/URG replay:** Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`; three BF16/FP16 mixed-dot seeds (`712345`, `987654`, `20261015`) passed 484/484 bit-exact transactions each, with UVM warning/error/fatal=`0/0/0` and peak outstanding reads=2. Merged URG scored 100%; six functional groups (`fault_cg`, `parity_odd_tail_cg`, `parity_overlap_cg`, `response_latency_cg`, `dot_cg`, `busy_start_cg`) were each 100%. One DUT-facing request-stability assertion succeeded (22,676 real successes); a separate success was a UVM component-name check; two UVM RAL `do_read`/`do_write` internals had no attempts, and both selected covers matched. Python reference-model tests passed 19/19 when launched from `dv/block/compute/fp/model`. This closes the repeated mixed-dot simulation/selected coverage slice only; V1 full-domain parity-to-writeback proof and residual code-coverage disposition remain open. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-edf115cd-fp-dot-uvmurg-replay).

> **2026-10-18 V2 CP mixed reset-cutpoint closure increment:** On the dirty worktree based on `d1ed485`, Command Processor UVM `cov-regress` passed 72/72 full-suite runs (three seeds × 24 prefix-error kind × abort-delay class × reset-word profiles); all logs passed 31/31 scenario bins with UVM warning/error/fatal=`0/0/0`. The reset-word sweep covers reset before any completion word and after 1/2/3 accepted words. URG `cp_cg` is 61/61 variables + 34/34 crosses=100%; new `cp_mixed_reset_words` is 4/4 and `cp_mixed_kind_delay_reset_cross` is 24/24. Assertions: 11 successes, 0 failures/incomplete, two UVM RAL no-attempts; both cover properties matched. Scoreboard separately checks writer-start attempts, exact accepted abort words before reset, queued-command suppression, and exactly-once post-reset recovery. This closes only the exercised CP mixed error/abort/reset cross, not all of V2 or A10; broader lifecycle interactions, residual RTL coverage disposition, and V5 closure remain open. Detailed command, artifacts, and the corrected zero-word bookkeeping/gate issue are in the [2026-10-18 run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md).

> **2026-10-18 `edf115c` exact-commit FP dot-core aggregate:** The tracked worktree was clean. `make -j -C dv/block/compute/fp/sim dot-core-test DOT_CORE_OUT_DIR=/tmp/nmaforge_a10_fp_dotcore_edf115c_20261018 DOT_CORE_PARITY_MAX_OUT_DIR=/tmp/nmaforge_a10_fp_parity_edf115c_20261018` passed on Rocky 8.10 / VCS `V-2023.12-SP1_Full64`: legacy BF16 dot marker PASS, then the A/B four-case max-parity test PASS. Each final-A/final-B BF16/FP16 case drained 65,536 reads with prefix=65,534, peak outstanding=2, 98,306 cycles, and no-reset recovery result `0x3f800000`. Parallel make successfully serialized the VCS compiles; logs include a non-fatal clock-skew warning, so this was not warning-free. This is focused aggregate evidence only—not UVM/URG, formal, or full A10 closure. `ai_smoke` was not rerun because the commit contains no RTL change. See the [exact-commit run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-edf115c-clean-tracked-worktree-fp-aggregate-verification).

> **2026-10-18 `edf115c` CP mixed error/abort/reset rerun:** At HEAD `edf115c`, with CP RTL/UVM inputs matching the commit and documentation as the only concurrent change, `cov-regress` passed 72/72 runs on Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`; every run had `scenario_bins=31/31` and UVM warning/error/fatal=`0/0/0`. URG merge and the hard `check-coverage` gate passed: `cp_cg` 61/61 variables + 34/34 crosses, `cp_mixed_reset_words` 4/4, `cp_mixed_kind_delay_reset_cross` 24/24, `abort_timing_cg` 7/7. This closes only this tested CP mixed reset/abort slice; raw code-coverage disposition, cross-layer and remaining V2 work, and V5 remain open—not full CP V2 or A10. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#cp-mixed-errorabortreset-rerun-at-head-edf115c-2026-10-18).

> **2026-10-18 current-main replay:** At `452813f`, the three-seed FP dot regression passed 484/484 per seed (peak outstanding=2; zero UVM severity), FP model 19/19, Control 9/9, DMA 16/16, top `ai_smoke`, and 20-case `ai_run`. After documentation-only pushes, CP/Completion at `ebeffd8` passed 18/18 profiles (31/31 scenario bins/profile; UVM severity 0/0/0); merged `cp_cg` was 57/57 variables + 10/10 crosses, with 11 assertion successes, 0 failure/incomplete, two UVM RAL no-attempts, and 2/2 covers matched. DMA–SPAD at `32d408b` passed three seeds with zero UVM severity; selected DMA/CNM functional groups reached 100%; URG had 29 assertion successes, no failures/incomplete and two UVM RAL no-attempts. RTL/test sources were unchanged across these documentation-only SHAs. These are selected replay slices only; FP full-domain parity formal, residual command/subsystem coverage, and top-UVM closure remain open. Exact evidence: [current-main replay record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md).

> **2026-10-18 V1 maximum-length parity simulation:** On the dirty worktree based on pushed `72a5da0`, the standalone VCS stress test passed four `length=16'hffff` cases: BF16 final-A/final-B and FP16 final-A/final-B parity responses. Each case accepted and drained exactly 65,536 ordered reads, reported `ERR_PARITY=5` after a 65,534-element prefix, reached peak outstanding=2 in 98,306 cycles, produced exactly one error/done pulse, and issued zero destination writes. Each was followed without reset by a length-1 recovery writing FP32 `1.0` (`0x3f800000`; two reads, one write). The run emitted a non-fatal Make clock-skew warning and is not warning-free. This is current dirty-worktree directed simulation evidence only—not a clean-commit replay, UVM/URG coverage, or formal proof—and does not close full-domain parity/writeback or A10; V1-FP-04 and V1–V5 remain open. Artifact: `/tmp/nmaforge_a10_fp_long_parity_ab_simple_20261018/`; command and detailed evidence are in the [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-v1-maximum-length-fp-parity-stress).

> **2026-10-18 V1 FP formal increment:** VC Formal proved two non-vacuous full-domain local lemmas: an already-pending parity error suppresses final-element `compute_fire` (safe depth 122), and a legal parity cutoff at the final element is not after that element (safe depth 128). The adjacent same-cycle-arriving-parity compute-suppression property remained checking in both full and length-1..4 models at 90 s, without counterexample or proof. The default bounded baseline still passes 5/5 assertions + 2/2 covers after Tcl selector refactoring. None establishes the full `ST_WRITE` parity exclusion or parity-to-protection disposition; V1-FP-04 and V1 remain open. Details and artifact paths: [run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md) and [FP formal notes](../../dv/block/compute/fp/formal/README.md).

> **2026-10-17 pushed-SHA replay refresh:** GitHub `main` SHA `43dbbbc498377d852667c4e3eb5880ecf4aaf8f7` was checked in a detached worktree on Rocky Linux 8.10 / VCS+URG `V-2023.12-SP1_Full64`. FP dot (3 seeds), DMA (16/16), Control (9/9), DMA–SPAD subsystem (10 seeds), top smoke, and the 20-case seeded top run passed. This supersedes the earlier `279f7b6` clean-replay note for reproducibility status, not for broader A10 closure: residual V1 parity/writeback, V2 condition/code coverage, V3 interaction/fairness, V4 top-level coverage, and V5 global disposition remain open. See [clean-SHA replay record](../archive/verification_history/A10_DV_CLEAN_SHA_REPLAY_43DBBBC.md).

> **V4 clean-SHA top UVM follow-up (completed, 2026-10-17):** After the temporary license outage was resolved, all 192 fixed seeds on the detached `43dbbbc` baseline passed the Makefile per-run gates. URG passed the E2E group, all four per-transaction AXI groups, and all 19 required functional-point checks at 100%; 20 assertions succeeded, 0 failed/incomplete, and two UVM RAL internals had no attempts; all 3 cover properties matched. This closes that reproducible randomized E2E slice, not all V4 or A10. See the [clean-SHA replay record](../archive/verification_history/A10_DV_CLEAN_SHA_REPLAY_43DBBBC.md).

> **Historical 2026-10-17 pushed-SHA clean replay at `279f7b6`:** That earlier detached-worktree replay passed the named FP, DMA, Control, and top smoke subset at commit `279f7b697342df7b90172c2c3ac4cc33dd8d6498`. It remains historical reproducibility evidence for those suites; the `43dbbbc` replay above supersedes it as the latest pushed-SHA baseline. See [the earlier clean-SHA report](../archive/verification_history/A10_DV_CLEAN_SHA_REPLAY_279F7B6.md). Neither replay establishes complete A10/V1–V5 closure.

> **2026-10-17 Control/DMA coverage refresh (initial report; AW SVA caveat superseded below):** Separate Control and DMA UVM runs passed 9/9 and 16/16 respectively, all per-test UVM warning/error/fatal=`0/0/0`; Control `control_env_pkg::control_coverage::cg` and DMA `dma_cmd_cg` were 100%. Control assertions were 8 success/0 failure/0 incomplete/2 UVM RAL no-attempt. DMA assertions were 12 success/0 failure/0 incomplete/2 UVM RAL no-attempts. The initial directed AW-stall URG exposed an anonymous instance; the initial V3 refresh also had one then-unresolved DMA assertion (119,882 attempts/0 success/0 failure). A later labeled AW-stall subsystem replay identified `ap_dma_aw_payload_stable` and recorded 50 real successes over ten seeds with zero failures/incomplete; it is reproduced in the clean-SHA replay at `43dbbbc`. Historical URG artifacts remain unchanged. Exact commands, artifacts and limits are in the [2026-10-17 refresh run record](../archive/verification_history/A10_DV_RUN_2026-10-17_REFRESH.md); this closes only that assertion slice, not overall V3/A10.


| Refresh evidence | Result / disposition |
|---|---|
| Pushed-SHA reproducibility replay at `43dbbbc`, 2026-10-17 | Detached-worktree FP (3 seeds), DMA (16/16), Control (9/9), DMA–SPAD (10 seeds), top smoke, and 20-case top run all passed; see the [clean-SHA replay record](../archive/verification_history/A10_DV_CLEAN_SHA_REPLAY_43DBBBC.md). A10/V1–V5 closure remains open. |
| V4 clean-SHA top DDR E2E UVM, 2026-10-17 | 192/192 fixed seeds pass all Makefile per-run gates; URG E2E group, four AXI groups, and 19 required functional points are 100%; 20/22 assertions succeeded, 0 failure/incomplete, two UVM RAL no-attempts; 3/3 cover properties matched. The temporary license outage is preserved as historical context in the [run record](../archive/verification_history/A10_DV_RUN_2026-10-17_REFRESH.md#v4-rand-02-clean-sha-top-e2e-replay-license-interruption-recovered). This closes the selected clean-SHA randomized E2E slice only. |
| Control UVM/URG, run date 2026-10-17 | 9/9 tests, UVM severity 0/0/0; `control_env_pkg::control_coverage::cg` 100%; 8 DUT-facing assertion successes, 0 failure/incomplete; 2 UVM RAL no-attempts. |
| DMA UVM/URG, run date 2026-10-17 | 16/16 tests, UVM severity 0/0/0; all tests reported scoreboard PASS or expected-abort PASS, random stress 20/20; `dma_cmd_cg` 100%. 12 assertion successes, 0 failure/incomplete; the two no-attempts are UVM RAL `do_read`/`do_write`. `tb_ai_axi128_dma_uvm.dma_sva.unnamed$$_1` had six real successes in the merged directed-stall suite; source property identity is not assigned. Focused `dma_aw_stall_stability_test` checked four full AWVALID stall cycles with stable AW payload before release and scored all four words. |

> **2026-10-17 V3 fresh 10-seed regression refresh:** Bridge static task `a10-v3-refresh-10seed-20261017` ran on Rocky Linux 8.10 with VCS/URG `V-2023.12-SP1_Full64`: `make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10_v3_refresh_20261017 SEEDS='20261040 ... 20261049' URG_REPORT=/tmp/nmaforge_a10_v3_refresh_20261017/urg VCS='vcs -licwait 1' URG=urg`. Exit 0; final marker `A10_V3_REFRESH_10SEED_PASS seeds=10 severity=0/0/0`. Per-seed logs/VDBs use `a10_v3_refresh_20261017_seed20261040` through `...20261049`; URG is `/tmp/nmaforge_a10_v3_refresh_20261017/urg`. This is independent of the older `20261030..39` run and does not replace old artifacts. Bridge summary: 13 URG groups; 31 assertions total, 29 success (93.55%), 0 failure, 0 incomplete, 2 without attempts (UVM RAL `uvm_reg_map::do_read` / `do_write` framework internals, not DUT passes). All 10 per-seed logs passed UVM warning/error/fatal=`0/0/0` and `TEST_DONE`; GEMV KxM shape and CNM parity-fault lane x DMA-contention cross are each 100% per seed. Aggregate markers: `[SPAD_CNM_DMA_PASS]=100`, GEMV=130, parity=50, DMA error=50, DMA error recovery=50, DMA abort/write-abort and recovery=20 each, protection=20, reset recovery=30, writeback=20; total `TEST_DONE` marker count is 20, not 20 seeds. One seed's incremental build emitted non-fatal `make[2]: warning: Clock skew detected. Your build may be incomplete.`; this was not a UVM warning, and VCS continued compile/link/simulation with all gates and URG exit 0, so the run is not claimed build-warning-free. Dirty-worktree evidence, not frozen-SHA/clean-checkout replay. Remaining V3 open items include prolonged/downstream-backpressure fairness, broader fault/abort/reset combinations, and full V3/A10 closure. See the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 latest V3 10-seed refresh:** Rocky Linux 8.10 / VCS/URG `V-2023.12-SP1_Full64`; `dma_spad_subsystem_test` passed seeds `20261110..20261119`, with UVM warning/error/fatal=`0/0/0` and `[SPAD_CNM_DMA_PASS]` / `[DMA_SPAD_ERR_DRAIN_PASS]` markers. GEMV and parity coverage checks passed. URG `/tmp/nmaforge_a10_v3_refresh_20261017_b/urg_merged` reports 13 functional groups at 100% and 31 assertions: 28 successes, zero failures/incomplete, two UVM RAL no-attempts, and one unresolved DUT DMA `unnamed$$_1` with 119,882 attempts/0 success/0 failure. Do not infer its source property identity or waive it. V3 remains open for that assertion, prolonged/downstream-backpressure fairness, broader fault/abort/reset combinations, and residual DUT code coverage. This is dirty-worktree evidence, not a frozen-SHA replay; see [2026-10-17 refresh run record](../archive/verification_history/A10_DV_RUN_2026-10-17_REFRESH.md).

> **2026-10-17 fresh regression refresh:** Rocky Linux 8.10 / Synopsys VCS `V-2023.12-SP1_Full64`; current dirty worktree (HEAD SHA not frozen). Control `uvm_regress` passed all 9 Makefile tests with per-log non-zero `UVM_ERROR`/`UVM_FATAL` gates and zero warning/error/fatal observed. DMA `uvm_regress` passed all 15 tests; final `random_stress` was 20/20 with `SB_PASS=20`, UVM warning/error/fatal=`0/0/0`, and the full `set -e` suite passed. Same-day top `ai_smoke` and 20-case seeded `ai_run` printed `TEST PASS`. The 120 s full-domain FP final-compute-state formal attempt was inconclusive by timeout (`V1-FP-04` remains open). These are bounded dirty-worktree facts, not clean-SHA replay, coverage evidence, or A10/Vx closure. See the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 V4 top smoke refresh:** On Rocky Linux 8.10 / VCS `V-2023.12-SP1_Full64`, `make -C dv/subsystem/top_smoke/sim ai_smoke` passed (`TEST PASS`; 4 random cases, seed 12345, `ACLK_PERIOD_NS=10.0`) and `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` passed (`TEST PASS`; baseline plus 20 random cases). These directed smoke testbenches do not use UVM. This is current dirty-worktree evidence only, not a clean-commit replay or overall A10 closure; generated artifacts remain untracked/ignored and no RTL/SPEC/ABI changed. See the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 V1 FP length extension (latest numerical DV increment):** The three-seed `dot-uvm-regress` at `DOT_RANDOM_COUNT=200` passed for lengths 1..16 in both BF16 and FP16. Each seed is 484/484 bit-exact (430 numeric + 54 fault/reset/error-transition), with 215 numeric transactions per format, UVM warning/error/fatal=`0/0/0`, and peak outstanding=2. Each generated 420 rows × 35 fields; merged URG `cp_length`=16/16 and `format_length_cross`=32/32 (100%). Supporting checks passed: BF16 `dot-core-test` (`PASS: BF16 dot core block test`) and the Python 3.12 reference-model unittest suite (19/19; an initial system-Python-3.6 invocation was corrected, not a model failure). Artifacts: `/tmp/nmaforge_a10_fp_length16_20261017/`. This is dirty-worktree evidence only, not frozen-SHA replay; it establishes numeric length coverage, not full-length parity lifecycle/writeback. Short formal remains constrained to lengths 1..4; V1/A10 remain open. Exact commands are in the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 V1 odd-tail parity update:** Added explicit length-3 BF16/FP16 tests for parity on the final packed operand word. Each case must retain exactly the two valid-prefix multiplies, drain accepted reads, return `ERR_PARITY`, and issue no result write (the padded half is not a third element). Fresh three-seed UVM/URG passed 484/484 per seed with UVM warning/error/fatal=`0/0/0`; `parity_odd_tail_cg=100%` and the existing two-outstanding parity group remained 100%. Merged URG is `/tmp/nmaforge_a10_fp_odd_tail_parity_coverage_20261017/urg_report_merged/`; core line/condition/FSM/branch=`97.96/97.00/85.71/92.86%`, request-stability SVA=28,290 attempts/8,610 real successes/0 failures. The fresh 180 s short-domain proof only completed 3/5 assertions, but the separate 360 s run passed 5/5 non-vacuous assertions and 2/2 covers at depth 5 with clean setup. A fresh canonical FP run also passed 12/12 selected assertions and 2/2 selected covers with clean setup. Full 16-bit parity lifecycle/writeback disposition remains open; no product RTL changed. See the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 V2 direct-start status/error-code qualifier closure (latest CP slice):** CP scenario 21 checks legal direct-start compute-error reporting and the robustness boundary `compute_error=0` with stale `ERR_ABORT` code on the same response. The status qualifier controls abort/error behavior: the public event remains successful with error code zero, queue pointers remain stable, and no completion-writer/CPLQ traffic occurs. Focused VCS passed; three-seed full CP regression passed all 31/31 scenario bins with UVM warning/error/fatal=`0/0/0`; fresh 3-seed × 6-profile coverage passed 18/18. URG `cp_cg` is 57/57 variables + 10/10 crosses; the direct compute-error bin and stale-code-ignored bin each hit 18 times. SVA `a_direct_compute_error_is_event_only` and `a_direct_stale_abort_code_is_ignored` each recorded 18 successes with 0 failures. CP DUT line/condition/toggle/FSM/branch=`100.00/88.49/10.45/100.00/92.54%`; completion writer=`100.00/100.00/29.60/100.00/100.00%`. URG assertion summary: 13 properties, 11 successes, 0 failures/incomplete and 2 UVM RAL `do_read`/`do_write` no-attempts. The first extended coverage gate still expected 56 variables; after updating it to the measured 57, the existing merged report passed. This closes only these tested direct-start boundaries; residual CP condition/toggle disposition, broader fault×abort×reset and lifecycle coverage, and frozen-SHA replay remain open. Exact runs/artifacts are in the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md); no product RTL, SPEC, or ABI changed.

> **2026-10-17 V3 current-worktree 10-seed increment:** `subsystem_regress` passed on seeds `20261030..20261039`, with `TEST_DONE` and UVM warning/error/fatal=`0/0/0` for all ten. Merged URG reports 13 selected covergroups with aggregate group score 100%; 31 assertions include 29 successes, 0 failures/incomplete, and 2 without attempts. The two no-attempt entries are UVM `uvm_reg_map::do_read`/`do_write` framework internals, not DUT properties; they are classified but not counted as passes. A fresh top `ai_smoke` also passed. This is bounded DMA–SPAD–CNM regression evidence on the dirty worktree, not full V3 closure or frozen-SHA replay; additional long-duration/downstream-backpressure fairness, broad error×abort×reset, and DUT code-coverage disposition remain open. The existing 300-cycle scheduler admission test retains its separate max-wait=2 result. See the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **V3 fairness scope clarification (2026-10-18):** `V3-SPAD-02` now passes both the 300-cycle baseline and a 10,000-cycle continuous scheduler-admission run; each of the three data-plane clients has maximum wait=2 cycles and all six request forms are exercised. The arbiter has no downstream `spad_ready` input, so this does not exercise response backpressure or prove system-level fairness under memory stalls. The remaining fairness item is a separately modeled downstream-response/backpressure interaction; the admission-bound result itself is no longer an open item. See [the SPAD fairness run record](../archive/verification_history/A10_DV_RUN_2026-10-18_SPAD_RR.md).

> **2026-10-17 V1 FP parity transition-lemma probe:** Rocky 8.10 / VC Formal `V-2023.12-SP2` clean-setup runs selected `ap_new_parity_blocks_last_compute`, `ap_last_compute_does_not_set_parity`, and `ap_writeback_excludes_pending_parity`. Combined (120 s) and isolated-helper (90 s) runs were non-vacuous/checking at Make exit 124, with no proof result or counterexample. No parity/`ST_WRITE` reachability assumption, waiver, or URG exclusion was added; full-domain parity-to-protection remains **OPEN**. Product RTL was unchanged. See the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md) and FP formal README.

> **2026-10-17 FP parity formal refinement:** Full-domain assume-guarantee proofs now establish the accepted-read bound, response-index bound, and parity-cutoff validity under explicitly matched and previously proven assumptions. The response-index assertion was non-vacuous and proved in 3 s; parity-cutoff validity was non-vacuous and proved in 33 s; accepted-read bound proved in 94 s. Full-domain parity-progress and writeback-exclusion properties were non-vacuous with clean setup but timed out at 180 s both together and individually (no counterexample); these remain open, with no URG exclusion. Product RTL is unchanged. See the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md) and FP formal README.

> **2026-10-17 FP slot-tag lemma update:** A formal-only ghost-tag harness proved, non-vacuously with clean setup, that A/B responses stored in each of the two pair slots share the same packed-word index (two assertions). Follow-up full-domain selected-tag/current-element and tag/response-cursor assertions were non-vacuous but timed out at 180 s without counterexamples. This confirms pair assembly only; parity progress and writeback exclusion remain open and no URG exclusion is applied. Product RTL is unchanged; see the FP formal README and this date's run record.

> **2026-10-17 V2 completion-reset increment:** Dedicated VCS UVM sweeps passed reset after 0/1/2/3 accepted completion words, both for ordinary completion and `ERR_ABORT`. Every point cleared partial writer state; abort cases suppressed the queued command; every case completed one recovery transaction with UVM warning/error/fatal=`0/0/0`. A fresh three-seed CP regression also passed 29/29 scenario bins and zero UVM severity per seed; top `ai_smoke` and the 20-case `AI_SEED=12345` replay both printed `TEST PASS`. This closes these directed reset boundaries only; arbitrary reset timing, broader V2 lifecycle/coverage disposition, and frozen-SHA replay remain open. Exact commands and artifact paths are in the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 V2 completion ownership formal disposition:** A formal-only harness instantiates the real CP and completion writer; every CP input is an unconstrained formal primary input, while completion busy/done are wired to the real writer and its SPAD-ready input is also unconstrained. VC Formal `V-2023.12-SP2` reported clean setup, 2/2 assertions proven and non-vacuous (`completion_start` and `writer_done` are owned by CP `ST_CPL`), plus 2/2 covers at depth 18, including done while a queued command remained pending. This proves `completion_done && state_r != ST_CPL` unreachable for the synchronous integrated CP/writer model. A non-fatal `LEARN_CANNOT_SAVE_DATA` warning occurred on the WSL-mounted workspace; proof gates passed. This is an ownership proof, not full command-data correctness or metastability proof. Other CP condition/toggle bins, broader lifecycle interactions, and V2/V5 closure remain open. Exact command and limits are in the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 V1 bounded parity proof:** Added a separate VC Formal top constrained to aligned lengths 1–4, watchdog disabled, and abort inactive, while retaining the real two-slot read accounting and ordered SPAD response contract. Clean setup; 5/5 assertions proven/non-vacuous; both covers hit at depth 5 (parity response with 2 outstanding reads and parity error retirement). This is supplemental bounded evidence only: full 16-bit length and arbitrary abort/watchdog parity exclusion remain open; no URG bin is waived. Commands and assumptions are in the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md) and formal README.

> **2026-10-17 V4 top smoke and seeded replay:** Re-ran Rocky 8.10 / VCS top-level ai_smoke and ai_run AI_RANDOM_CASES=20 AI_SEED=12345; both exited 0 and printed TEST PASS. Exact commands and isolated log paths are in [2026-10-17 run evidence](../archive/verification_history/A10_DV_RUN_2026-10-17.md). This is dirty-worktree replay evidence for the top smoke/random slice only; it does not close V4/V5 or replace the broader E2E UVM coverage review.

> **2026-10-17 V2 direct-start opcode coverage addendum:** CP scenario 21 now checks legal direct-start dispatch for INT8 VDOT (`0x10`), BF16 dot (`0x50`), and FP16 dot (`0x51`), in addition to rejecting ten invalid configuration fields for each FP opcode. The focused case passed with UVM warning/error/fatal=`0/0/0`. A fresh 3-seed × 6-profile coverage run passed 18/18; URG `cp_cg` is 52/52 variables + 10/10 crosses, and the three direct-opcode bins each hit in all 18 runs. DUT-only CP line/condition/toggle/FSM/branch=`100.00/86.90/10.34/100.00/92.54%`; completion writer=`100.00/100.00/28.74/100.00/100.00%`. CP residual condition/toggle disposition and broader V2/V5 closure remain open. Exact command, artifact path, initial stale-gate correction, and limits are recorded in [2026-10-17 run evidence](../archive/verification_history/A10_DV_RUN_2026-10-17.md). Results are dirty-worktree evidence; no product RTL or ABI changed.

> **2026-10-17 FP parity probe addendum (supersedes the older V1-FP-04 row wording):** The canonical reset-initialized formal target was freshly rerun and passed 12/12 selected assertions plus two selected covers with clean setup. Three prior-error cases (`ERR_ABORT`, `ERR_CONFIG`, `ERR_WATCHDOG`) are proven excluded from `ST_WRITE`. The parity-only `ST_WRITE` cover did not produce a witness within 120 seconds. Standalone parity exclusion and two candidate induction lemmas (cutoff bound and returned-data frontier) were each non-vacuous with clean setup, but each remained in `checking` until its 150-second timeout (Make exit 124). These timeouts are inconclusive, not proof of unreachability or a DUT failure. Parity remains the one open `pending_error_r` transition disposition; no URG exclusion was added. Exact commands and limits are in the [run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md). Product RTL was unchanged, and results remain dirty-worktree evidence.

> **2026-10-17 corrected-harness FP parity update:** The direct formal top proves accepted-versus-returned SPAD read accounting over all nonzero 16-bit lengths. A separate full-domain request-index invariant also proves that `request_word_index_r` never exceeds `words_needed` while the core runs. The refreshed length-1..4 target proves 5/5 selected parity assertions, all non-vacuous, and reaches both parity covers at depth 5. In the full-domain six-property campaign, read accounting, compute blocking at the parity cutoff, and drain-to-`ST_ERROR` were proven; the five parity properties were non-vacuous. The remaining cutoff-bound, progress-bound, and no-writeback properties were still checking at the 240-second limit, with no counterexample. A standalone full-domain cutoff run also timed out at 240 seconds. An initial accounting attempt falsely reported a depth-1 failure because the harness referenced `request_is_b`/`response_is_b` instead of RTL's `_r` registers; after correcting the XMR names, the same property proved immediately and elaboration had no XMR errors. The invalid harness result is discarded. Full-domain parity closure remains open; details are in the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 EDA license recovery and fresh replay:** licensed Rocky 8.10 current-worktree runs passed FP `dot-core-test`, three-seed FP UVM (1,446 scoreboard transactions), CP/completion-writer coverage (18/18 seed/profile runs), Control UVM (9/9 tests), DMA UVM (15-test target exit 0), DMA–SPAD subsystem regression (3 seeds + URG merge), `ai_precheck`, `ai_smoke`, 20-case seeded top smoke, and top mixed-precision DDR E2E UVM (192/192 seeds). E2E URG: `e2e_cg` 54/54 variables + 16/16 crosses, four per-transaction AXI coverage groups 100%; assertion report 20 success, 0 failure/incomplete, 2 no-attempt UVM RAL internals. The latest reset-initialized VC Formal run proved 12/12 selected assertions, hit both covers, and reported `No setup issues found`; it formally excludes the `ERR_ABORT`, `ERR_CONFIG`, and `ERR_WATCHDOG` prior-error cases while in `ST_WRITE`. The parity-specific exclusion did not converge and remains open. Exact commands, artifact paths, and limits are in the [run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md). Results are dirty-worktree evidence, not a fixed-SHA replay; V1–V5 are not closed.

> **2026-10-17 V4 per-transaction AXI jitter focused replay:** `make -C dv/uvm/sim uvm_mixed_precision_ddr_e2e_axi_stalls` passed under Rocky 8.10 / VCS `V-2023.12-SP1_Full64`; E2E result, reset, watchdog, and abort checkers passed with UVM warning/error/fatal=`0/0/0`. The responder samples AR/AW stall targets per newly presented request, holds each target while VALID is stalled, and resamples R-response/WREADY gaps per beat. This confirms the opt-in jitter path itself; the 192-seed URG campaign supplies aggregate per-transaction gap coverage. The AR/AW values passed on plusargs are per-run maximum bounds, not fixed per-transaction delays. No product RTL/SPEC/ABI changed; V4/V5 remain open.

> **2026-10-16 CP submit/completion guard update:** the current 10-seed × six-profile replay passed 60/60 logs/VDBs, each with 29/29 scenario bins and UVM warning/error/fatal=0/0/0. Added a directed abort pulse while the completion writer is held under SPAD backpressure; the in-flight record remains stable and commits exactly once after release. URG `/tmp/nmaforge_a10_cp_submit_guard_coverage_20261016/coverage/urg_merged/`: `cp_cg` 49/49 variables + 10/10 crosses; CP line/condition/toggle/FSM/branch=`100.00/86.51/10.31/100.00/92.54%`, writer=`100.00/100.00/28.74/100.00/100.00%`. Six CP interface SVA have non-vacuous successes, zero failures/incomplete; the new assertion has 60 real successes in 60 runs; 2 no-attempt properties are UVM RAL internals. This closes only the tested abort-during-completion slice; residual CP condition/toggle disposition, broader fault×abort×reset closure, cross-layer closure, and clean frozen-SHA replay remain open. See [2026-10-16 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md).

> **2026-10-16 license-restored regression refresh (latest):** FP `dot-core-test` + three-seed mixed-dot UVM passed (1,428 bit-exact transactions total, peak outstanding=2, UVM severity 0/0/0); Control UVM 9/9 and DMA UVM 15/15 passed with zero UVM warning/error/fatal per test; top `ai_smoke`, 20-case `ai_run`, and standalone SPAD protection block test passed. FP and SPAD DUT-only coverage, exact commands, logs, and limits are recorded in [2026-10-16 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md). These are dirty-worktree results; no clean frozen-SHA replay or overall A10 closure is claimed.

> **2026-10-16 CP mixed-interaction seed expansion (superseded coverage snapshot):** expanded the existing six `kind × abort-delay` profiles to 10 seeds (60/60 logs and VDBs, every run passed the 29/29 scenario and UVM severity gates). Its original 85.66% CP condition result is superseded by the submit/completion guard replay above. Historical artifact: `/tmp/nmaforge_a10_cp_tileguard_coverage_20261016/coverage/urg_merged/`.

> **DMA 最新增量（2026-10-16；取代本文较早的 14-test DMA 数字）：** 当前工作树 `dma_spad_error_drain_test` focused rerun 与完整 DMA UVM 回归均通过，15/15 tests、每项 UVM warning/error/fatal=`0/0/0`，随机压力 20/20；`dma_cmd_cg` 14/14 variables + 5/5 crosses=100%，11/11 DMA DUT SVA attempted/success、0 failure/incomplete、2 个 UVM RAL no-attempt。DUT-only `ai_axi128_dma` line/condition/toggle/FSM/branch=`93.48/71.04/37.11/53.57/86.92%`。新增 SPAD request protection error 覆盖 DMA-local `ERR_SPAD=4`、4/4 read drain、sentinel no-commit 与无复位恢复。真实 DMA/SPAD/CNM 三 seed 兼容复跑 3/3、UVM severity 0/0/0，URG 8/8 selected groups 100%，29/31 assertions success、0 failure/incomplete、2 个 UVM RAL no-attempt；`ai_smoke` 与 20-case `ai_run` 同样 PASS。证据见 [A10 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。以上是 dirty worktree 证据，不等于 frozen-SHA replay，也不关闭 V3/A10。

**基线目标：** A10 / ABI v7.4

**A10 原始 dirty-worktree 基线：** `1b4b61fdb84ecbe0f7e57ab9627b2e772216fc7f` (`1b4b61f`)；此处保留为早期扩展验证的历史基线。
**当前已推送验证快照：** GitHub `main`=`3b30402` (`dv(fp): record parity formal decomposition results`)。最近完整 clean replay 在 `43dbbbc498377d852667c4e3eb5880ecf4aaf8f7`；只读比较确认该 SHA 到 `3b30402` 的 product RTL 无差异，DV 差异限于 FP formal harness/flow 与 verification matrix。故 43dbbbc 的选定 RTL/UVM clean replay 对当前功能 RTL 仍适用，但不等于 3b30402 上重跑了新增 formal harness，也不构成 A10 全套 clean replay。详细范围见 [clean-SHA run record](../archive/verification_history/A10_DV_CLEAN_SHA_REPLAY_43DBBBC.md)；A10 全面验收仍开放。

本矩阵把需求连接到刺激、checker、coverage 和运行证据。`BLOCKED` 表示验证工具/需求冲突阻止验收，不代表 DUT 已失败；`OPEN` 表示尚无足够验收证据。

> **较早的 2026-10-16 DMA block 快照（已被本文顶部 15-test 增量取代）：** 当时 14/14 tests 通过，UVM warning/error/fatal=`0/0/0`；20 个随机压力命令均被 scoreboard 接受。11 个 DMA DUT SVA 均 attempted/success，0 failure/incomplete。`dma_cmd_cg` 14/14 variables + 5/5 crosses=100%。当时 DUT-only `ai_axi128_dma` line/condition/toggle/FSM/branch=`89.44/68.73/36.94/53.57/85.98%`。精确历史证据见 [2026-10-16 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。

> **2026-10-16 验证状态快照（DMA 数字已由本文顶部最新增量更新）：** Rocky 8.10 / WSL shell 已取得 VCS/URG license；Control 9/9、Command Processor 历史 50 seeds × 6 个 `kind × abort-delay`（300/300）、legacy no-CPLQ 3 seeds × 6 profiles（18/18），以及 CP 最新 direct-config/busy-guard 3 seeds × 6 profiles（18/18）均通过；另有真实 DMA/SPAD/CNM 子系统 10-seed 回归、FP block 三 seed、`ai_smoke`、20-case top run 和 top mixed-E2E 随机回归 192/192 PASS。DMA 已更新至 15/15 tests，详情和新 3-seed compatibility run 见本文顶部增量及运行记录。最新 CP 默认 suite 为 28/28 scenario bins，URG `cp_cg` 48/48 variables + 10/10 crosses；CP DUT line/condition/toggle/FSM/branch=`100.00/83.67/10.10/100.00/88.06%`。顶层 `e2e_cg` 54/54 + 16/16，独立 accelerator-reset/DDR-live bin 192/192，DMA SLVERR 位置组 2/2。此前新会话的 license 连接失败已由交互式 shell 中后续成功的 VCS/URG 编译与回归取代，不再是当前阻塞。运行命令、报告和 assertion 边界见[2026-10-16 运行记录](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。A10 仍有覆盖 disposition 与 clean-checkout replay 等开放项；工作树 dirty，不是冻结 SHA 的完整重放。

> **2026-10-16 V2 Command Processor fresh coverage replay：** 最新工作树复跑 50 seeds × 六个 `kind × abort-delay` 组合，共 300/300 仿真；300 个 per-run logs/VDBs 均存在，Makefile 的 25/25 scenario 与 UVM severity gate 对每次运行通过。URG `/tmp/nmaforge_a10_cp_full_20261016/coverage/urg_merged/` 的 `cp_cg` 为 45/45 variables + 10/10 crosses。该 campaign 包含独立 fetch/launch/retire/outcome 模型、四字 completion 与 tail 顺序检查、CPLQ pressure/恢复、BF16/FP16 direct validation、macro child completion、fetch error、abort/reset/recovery。详细命令与 transcript 见运行记录。CP RTL residual code coverage disposition、故障×abort×reset 的全交互 closure 与 clean replay 仍 open。

> **较早增量快照（2026-10-16，license 通过交互式 Rocky shell 加载后）：** FP UVM 三 seed 每 seed 476/476，`pending_error_r` 四条可达 error→`ERR_CONFIG` 转移现已命中；Python oracle 19/19。Control 9/9、DMA 11/11、CP no-CPLQ coverage 18/18、DMA–SPAD–CNM 三 seed、`ai_smoke`、20-case top run、mixed-precision DDR E2E 192/192 均通过。其 CP 指标 93.60/75.30/9.28/100.00/79.10% 已由下方 V2 最新更新覆盖；其他项目结果仍按对应运行记录理解。当前工作树仍 dirty，所有新结果都不是 frozen SHA 的 clean replay。具体命令和 `/tmp` 工件路径见[2026-10-16 运行记录](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。

> **V1 FP 独立复跑（2026-10-16，最新）：** 用户确认 Linux EDA license 可用后，在 `/tmp/nmaforge_a10_fp_license_recheck_20261016/` 运行 `dot-core-test` 和 `DOT_RANDOM_COUNT=200`、seeds `712345/987654/20261015` 的 mixed-dot UVM。三 seed 各 476/476 bit-exact（424 numeric + 52 fault/reset/error-transition），合计 1,428；UVM warning/error/fatal=`0/0/0`，peak outstanding=2，URG merge 成功。DUT-only `ai_mixed_precision_dot_fp32_core` line/condition/FSM/branch=`97.96/96.50/85.71/92.86%`；request-stability SVA 27,967 attempts、8,603 real successes、0 failure/incomplete。结果确认用户选择的双 outstanding 契约；仍是 dirty worktree 证据，残余 coverage disposition、formal unreachable proof 与 clean frozen-SHA replay 未关闭。完整命令和 assertion 边界见 [2026-10-16 运行记录](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。

> **V2 最新 CP 覆盖更新（2026-10-16；以下数据覆盖本页较早的 CP 快照）：** 在 late completion-protection、正常 CPLQ 下的 macro child error completion、idle 非法 FSM 编码 fault-injection/recovery、submit-guard 双条件组合后，又增加 BF16/FP16 direct-start 的十类独立非法配置原因及资源 busy 时抑制非法 direct-start 的检查。默认 CP suite 为 28/28 scenario bins；3-seed × 6-profile coverage 回归为 18/18，UVM warning/error/fatal 均为 0/0/0。URG `cp_cg` 为 48/48 variables + 10/10 crosses；CP DUT line/condition/toggle/FSM/branch=`100.00/83.67/10.10/100.00/88.06%`，completion writer=`97.44/100.00/28.74/100.00/91.67%`。direct config predicate 在 URG 中覆盖合法全零 invalid-condition 向量和十个单因子非法向量；line 386 的资源 busy + 非法配置组合也已命中。FSM fault-injection 是非协议健壮性测试；其余 condition/toggle/branch bins、整体 V2/V5 closure 与 fixed-SHA clean replay 仍开放。命令与报告见 [2026-10-16 运行记录](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。

> **V2 completion-writer recovery 最新增量（2026-10-16；覆盖上方 CP coverage 数字）：** 新增 testbench fault-injection scenario `CP_WRITER_FSM_FAULT_RECOVERY`，将 writer 内部状态短暂置为非法编码 `2'b11`，检查 default 分支回到 IDLE、没有 SPAD 写/完成脉冲或 queue-pointer 副作用，再提交一个合法命令确认 completion 恢复。该注入是健壮性测试，不是合法软件事务；未改产品 RTL、SPEC、ABI。focused case 通过；3 seeds × 6 profiles 的 18/18 完整 CP coverage runs 均有 `scenario_bins=29/29`、writer recovery marker 和 UVM warning/error/fatal=`0/0/0`。URG `cp_cg` 为 49/49 variables + 10/10 crosses；DUT-only CP line/condition/toggle/FSM/branch=`100.00/83.67/10.10/100.00/88.06%`，writer=`100.00/100.00/28.74/100.00/100.00%`，writer 分支为 12/12，default 状态 recovery 行已命中。覆盖 gate `make check-coverage` 通过。dirty-worktree 证据不等于 frozen-SHA clean replay，CP condition/toggle residual disposition、跨层 fault×abort×reset 与 V2/V5 仍 open；完整命令和报告见 [运行记录](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。

> **V5-COV-01 CP status supersession:** 该需求行及上方较早快照中 CP 的 `28/28` scenario、`48/48` variables 与 writer `91.67%` branch 数字均为历史结果；以本页顶部的 submit/completion guard update 与 V2-DV-02 当前增量为准。全项目 P0/code/assertion closure 仍未完成。

> **Historical status snapshot:** The status table immediately below is a
> legacy snapshot. Its metrics and conclusions are superseded by the current
> [A10 workstream rollup above](#a10-workstream-status-last-dispositioned-2026-10-20)
> together with the newer dated requirement addenda in this RTM; use those as
> the current status/evidence source.

## 状态摘要

> **2026-10-16 V4 per-transaction AXI jitter addendum:** 已补上 top-level responder 对 AR/AW 地址停顿、每拍 R-response 与 WREADY gap 的 seeded transaction-level jitter；focused E2E、16-run length/coverage sweep、192-seed random campaign、`ai_smoke`、20-case `ai_run`、六种默认 descriptor 顺序 E2E、DMA 15-test UVM 均通过。URG 中四个新增 AXI gap covergroup 为 100%。这是 testbench stimulus/coverage 增量，不改产品 RTL/SPEC/ABI；不能据此宣称 V4/V5 整体完成。详情见 [2026-10-16 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。

> **2026-10-18 exact-main V3 refresh (`575f1ae`):** Three subsystem seeds
> passed with UVM severity `0/0/0`, followed by 16/64/300-cycle AXI RREADY
> stress cases. URG merged six VDBs and all 14 modeled groups scored 100%; 29
> of 31 assertions had successful attempts, with 0 failures/incomplete and two
> UVM RAL no-attempts. Exact-SHA `ai_smoke` passed. This closes the selected
> subsystem/back-pressure slice only; broader fairness, fault×abort×reset,
> DUT-only residuals, V3 lifecycle, and A10/V5 remain open. See
> [exact-main run evidence](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-pushed-main-v3-dmaspadcnm-and-rready-replay-at-575f1ae).

| 阶段 | 当前状态 | 主要剩余项 |
|---|---|---|
| G0 基线与规范核对 | 部分完成 | FP core 的 2 笔 accepted/unreturned SPAD read 契约已同步到 SPEC/架构；A10 RTM 和 `43dbbbc` detached clean replay 已记录，后续提交为文档/验证记录，不改变该 RTL 验证基线。尚缺覆盖全 A10 证据的单一最终 run manifest 与最终 release-SHA replay |
| V1 FP dot | **FP block 回归通过；V1-FP-04 部分完成，A10 V1 未整体关闭** | 最新 odd-tail parity campaign：三 seed 各 430 numeric + 54 fault/reset/error = 484/484 bit-exact，共 1,452；UVM severity 0/0/0，peak outstanding=2；`parity_odd_tail_cg`、`parity_two_outstanding_cg` 均 100%。Merged URG core line/condition/FSM/branch=`97.96/97.00/85.71/92.86%`；assert report 4 项（2 success、0 failure/incomplete、2 no-attempt UVM RAL internals），request-stability SVA 28,290 attempts/8,610 real successes，UVM name check 90/90。Formal: bounded lengths 1–4 passed 5/5 non-vacuous assertions + 2/2 depth-5 covers at 360 s; canonical reset-initialized target passed 12/12 assertions + 2/2 selected covers. Evidence `/tmp/nmaforge_a10_fp_odd_tail_parity_coverage_20261017/`, `/tmp/nmaforge_a10_fp_odd_tail_parity_bounded_360_20261017/`, `/tmp/nmaforge_a10_fp_odd_tail_parity_canonical_20261017/`. Dirty-worktree evidence, not frozen-SHA replay; full 16-bit parity lifecycle/writeback disposition, residual code-coverage disposition and V1 overall closure remain open |
| V2 Command/Completion UVM | **CP/Completion 选定场景通过；V2 总体验收未完成** | Exact clean replay `c500b3d` 与当前 `ai_command_processor`、`ai_completion_writer`、CP UVM/formal 文件一致：72/72 profiles、每次 31/31 scenario bins、UVM severity 0/0/0；`cp_cg` 61/61 variables + 34/34 crosses，reset words 4/4，kind×delay×reset 24/24，abort timing 7/7，top `ai_smoke` PASS。最新已记录 raw CP condition 为 237/252（94.05%）；15 个剩余 raw-uncovered outcomes 有集成契约/形式与 producer-ownership disposition，未 waiver 或改写 bin。CP raw toggle、更多 fault×abort×reset 交互及完整跨层生命周期仍 OPEN；当前 EDA license probe 无法连接服务器，暂不能重跑最新 URG。详见[2026-10-19 source audit](../archive/verification_history/A10_DV_RUN_2026-10-19_CP_SOURCE_AUDIT.md) 与 [clean replay record](../archive/verification_history/A10_DV_RUN_2026-10-18_CP_COMPLETION_AVAILABILITY.md#follow-up-tile-load-dma-error-propagation)。|
| V3 DMA/SPAD subsystem | **当前 block/subsystem 回归通过；V3 总体验收开放** | 最新 DMA block 15 tests 通过；`dma_cmd_cg` 14/14 variables + 5/5 crosses=100%，11 条 DMA DUT SVA 均 attempted/success、0 failure/incomplete；`ai_axi128_dma` line/condition/toggle/FSM/branch=`93.48/71.04/37.11/53.57/86.92%`。2026-10-16 DMA/SPAD/CNM current-worktree seed expansion：20/20 `TEST_DONE`，UVM severity 0/0/0；URG 12/12 selected groups 均无未命中变量/cross（合计 56/56 variables、39/39 crosses），31 assertions 中 29 success、0 failure/incomplete、2 no-attempt（UVM RAL）。新 V3-CUR-04 parity×abort×reset timing campaign 另有 20/20 PASS，专属 covergroup 4/4 variables + 2/2 crosses；两个 campaign 证据见下方 RTM/运行记录。旧 10-seed、3-seed 兼容及本次有界 campaign 均通过。These are bounded suites; full fault×abort×reset closure, long fairness, code-coverage disposition and complete command/completion lifecycle remain open |
| V4 Top-level UVM | **clean-SHA 随机 mixed-precision DDR E2E slice 通过；V4 整体开放** | `43dbbbc` clean replay：192/192 固定 seeds 通过每 seed gates；URG `e2e_cg`、4 个 per-transaction AXI groups 与 19 个 required functional points 均 100%；22 assertions 为 20 success/0 failure/0 incomplete/2 UVM RAL no-attempt，cover properties 3/3。独立 `ai_smoke` / 20-case seeded top replay 亦通过。尚未覆盖 accelerator reset 与 AXI transaction 在途组合、所有 fault×abort×reset 交互及完整全局 V4/V5 disposition |
| V5 Coverage/regression closure | 部分完成 | FP/CP/Control/DMA/DMA-SPAD/top 的选定 functional groups 均有合并 URG 证据；Control 34/34 variables + 4/4 crosses。Control aggregate 更新为 `ai_accel_regs` line/condition/toggle/branch=`100.00/85.09/30.14/98.51%`，其余模块详情见对应 URG；DMA 为 14/14 variables + 5/5 crosses。7 条 Control、11 条 DMA DUT SVA 均有非空成功，0 failure/incomplete。全项目 code/assertion disposition、mutation、历史 bug 原始失败工件/修复 SHA 与 clean-checkout manifest replay 未完成 |

> **V3 最新增量（2026-10-15）：** 新增并通过 `V3-CON-04` CNM protection-error response alignment/recovery。三 seed 在 4 KiB 配置下分别将 A、B source 设为 OOB `0x1180`，并增加一个在物理 SPAD 范围内但 region 禁止写的 destination 场景；均要求 `ERR_PROTECTION=6`、sentinel 不变，随后无复位完成合法 CNM 任务。根因及修复为 fabric 错误标记与注册 SPAD response 错周期关联；每 seed UVM warning/error/fatal=0，fresh URG 31 个 assertion 中 29 success、0 failure/incomplete、2 个 UVM RAL internal assertion 未尝试，新增读响应保护断言命中 6 次；A/B/destination permission functional bins=100%。另在该 RTL 状态下重跑 top-level mixed DDR E2E 三 seed，均检查 queued FP16/BF16/INT8、非法 descriptor、completion/IRQ，UVM severity 0/0/0。保护测试仍是定向子集，V3/V4 都未完成完整随机 coverage closure。

> **V3 DMA/CNM shared-reset interaction（2026-10-16）：** 增加真实 DMA/SPAD subsystem UVM phase：保持四笔 DMA AXI read outstanding 且阻塞 R response，同时运行真实四-lane CNM，等 16/16 operand read/response per lane、CNM busy、结果写尚未被接受时断言共享 subsystem reset。检查 DMA command/responder 与 CNM 状态/response queue 清空、结果 sentinel 未变，释放后分别重新完成 DMA load 和 CNM compute/writeback。seeds `12345/987654/20261014` 均 PASS，UVM warning/error/fatal=`0/0/0`；URG `/tmp/nmaforge_a10_dma_cnm_shared_reset_20261016/urg_merged` 中新增 cross `dma_x_cnm_reset_phase` 命中 3 次（两项 bins 各 3/3），对应 3/3 复位后双引擎 recovery marker。`ai_smoke` 以 `AI_SEED=20261016`、4 个随机 case 通过。该测试闭合的是定向共同 reset/恢复切片，不是随机 fault×abort×reset 矩阵，也不关闭 V3/A10。

> **2026-10-16 DMA/SPAD/CNM current-worktree replay：** `make subsystem_regress COV_TAG=a10_20261016_v3 SEEDS='20261060 20261061 20261062' URG_REPORT=/tmp/nmaforge_a10_dma_spad_20261016_final/urg`。三个 seed 均退出成功，`TEST_DONE`，UVM warning/error/fatal=`0/0/0`，compile log 无 VCS warning/error；每 seed 192 个 scalar reads/responses 与 12 个 CNM GEMV K×M shapes 通过。Fresh URG 8/8 selected functional groups 100%，31 assertions 中 29 success、0 failure/incomplete，2 个无 attempt 属性为 UVM RAL 内部。whole-design dashboard line/condition/toggle/FSM/branch/assertion=`71.30/59.40/42.14/53.01/60.73/93.55%`，含 TB/UVM，非 DUT-only。结果来自 dirty worktree；受限 seed 场景不代替长期公平性、广泛 fault×abort×reset 或 V3 全覆盖。

> **2026-10-15 V3 10-seed regression 增量：** 在同一 DMA/SPAD subsystem regression 上新增 seeds `20261020..20261029`，10/10 通过，所有 seed 的 UVM warning/error/fatal 均为 `0/0/0`。命令：`cd dv/subsystem/dma_spad/sim && make subsystem_regress SEEDS='20261020 20261021 20261022 20261023 20261024 20261025 20261026 20261027 20261028 20261029' COV_TAG=a10_10seed_20261015 URG_REPORT=/tmp/nmaforge_a10_dma_spad_10seed_20261015/urg`。每 seed 的 VDB 使用独立路径 `coverage/dma_spad_subsystem_test_a10_10seed_20261015_seed<seed>.vdb`；URG 合并报告位于 `/tmp/nmaforge_a10_dma_spad_10seed_20261015/urg`。本次 testbench-selected functional groups 为 100%；assertion 汇总 31 项：29 success、0 failure、0 incomplete、2 unattempted。URG 的整体 RTL code dashboard 未达到全覆盖，selected groups 100% 不可解释为 V3/A10 closure。证据来自当前 dirty worktree，尚非冻结 SHA 的 clean-checkout replay。

> **2026-10-15 V3 第二组 10-seed 重跑：** 新增 seeds `20261050..20261059`，全部 10/10 PASS；每个 log 的 UVM warning/error/fatal=`0/0/0`，192/192 core-read response、DMA command coverage、arbiter coverage、CNM protection/parity 和 GEMV K×M shape cross 均通过。命令在 `dv/subsystem/dma_spad/sim`：先 `make subsystem_compile SEED=20261050 COV_TAG=a10_current_10seed_20261015 VCS=/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs`；随后对每个 `<seed>` 执行 `./simv_dma_spad_uvm +UVM_TESTNAME=dma_spad_subsystem_test +ntb_random_seed=<seed> +UVM_VERBOSITY=UVM_MEDIUM -cm line+cond+fsm+tgl+branch+assert -cm_dir coverage/dma_spad_subsystem_test_a10_current_10seed_20261015_seed<seed>.vdb -l dma_spad_subsystem_test_a10_current_10seed_20261015_seed<seed>.log`。VCS compile log 无 `Warning-`/`Error-`；URG 将十个独立 VDB 合并到 `/tmp/nmaforge_a10_dma_spad_current_10seed_20261015/urg`，dashboard 已生成。assertion 汇总仍为 31 项：29 success、0 failure、0 incomplete、2 unattempted（UVM RAL library）。这是同一选定 subsystem suite 的额外 seed 扩展，不代表全 RTL coverage、随机 fault×abort×reset closure 或 V3/A10 signoff；无 RTL 修改，结果仍来自 dirty worktree，冻结 SHA 后需 clean-checkout replay。

> **较早的 2026-10-15 A10 工作树快照（已由 V1 final-worktree recheck supersede）：** FP dot 三 seed `712345/987654/20261014` 当时各跑 `dot-uvm-run DOT_RANDOM_COUNT=256` 并 URG merge 到 `/tmp/nmaforge_a10_fp_refresh_20261015/urg_merged`；每 seed 582/582 bit-exact（536 numeric + 46 fault/reset），peak outstanding=2，numeric/response-latency/fault-reset/busy-start functional groups=100%，UVM warning/error/fatal=0。FP URG 有 4 项 assertion：DUT `a_spad_request_stable_while_stalled` 34,928 attempts、10,761 real successes、0 failure/incomplete；另有 1 个 UVM component-name assertion 90/90 success、2 个 UVM RAL assertions without attempts。该 block 的选定 functional coverage 全命中，不等于全项目 V1–V5 sign-off。DMA block 11/11 与 DMA–SPAD subsystem 三 seed刷新、SPAD arbiter run、当前树 `ai_smoke`/20-case `ai_run` 的证据见本段之后相邻的当前工作树刷新记录及 [基线文件](../archive/verification_history/A10_DV_BASELINE_2026-10-14.md)。

> **2026-10-15 当前工作树回归刷新（A10 续跑）：** `cd dv/block/dma/sim && make uvm_regress` 通过 11/11 DMA block tests，UVM warning/error/fatal 均为 0；随后 `cd dv/subsystem/dma_spad/sim && make subsystem_regress COV_TAG=a10refresh15 URG_REPORT=/tmp/nmaforge_a10_dma_spad_refresh_20261015/urg` 通过默认 seeds `12345/987654/20261014`，三份 UVM log 均为 warning/error/fatal=`0/0/0`，并成功 URG merge。子系统场景保留 DMA load/store、DMA 4-entry read high-water/乱序响应、真实 FP/CNM requester 争用、保护/错误恢复及 GEMV sweep；各 seed DMA command functional coverage、arbiter functional coverage、GEMV K×M shape cross 均为 100%。合并 dashboard whole-design score/line/cond/toggle/FSM/branch/assert/group=`67.95/70.60/58.26/40.85/53.01/59.35/93.55/100%`；这些是该 subsystem testbench 的聚合 code/assertion 指标，不能解读成项目全局 closure。另 `cd dv/subsystem/top_smoke/sim && make ai_spad_arb_run` PASS：CNM/DMA contention 各获 6 grants，round-robin 与 response parity alignment 检查通过。当前树的 `ai_smoke` 与 `ai_run AI_RANDOM_CASES=20 AI_SEED=12345` 也已 PASS。命令与日志位置记录在本段；V3 的随机 fault/reset/fairness 组合、通过真实 CMDQ/`ai_completion_writer` 的 compute 生命周期仍开放。上述均为 dirty worktree 结果，不是 clean fixed-SHA replay。

> **较早的 V4/V5 增量（2026-10-15）：** 普通六次和 16-run mixed-FP campaign 已通过；之后新增的 192-seed campaign 及最新 raw dashboard 见下方 `V4-RAND-01`。这里提到的 48.12%/43.05%/9.09%/36.12%/33.33% 仅是 16-run campaign 当时的 whole-design 数据，不再代表最新覆盖率，也不代表 overall closure。

> **2026-10-15 V2 随机错误混合增量（历史 17/17 结果）：** Command Processor random ring 现对 descriptor outcome 采用 2-bit 独立模型，在每个 seed 的随机队列中强制包含非法 descriptor、fetch error、compute error 和成功任务，再随机选择后续项。VCS/UVM 1.2 三 seed `12345/67890/24680` 全 PASS、17/17 scenario bins、UVM warning/error/fatal=0；各 seed 按 `ERR_DESC/ERR_FETCH/ERR_COMPUTE/success` 计数分别为 `3/5/7/3`、`6/2/2/2`、`7/5/3/5`，每个 completion 的 task ID、launch 归属、状态与错误码由独立队列逐项核对，ring 最终清空。命令：`make regress SEEDS='12345 67890 24680' OUT=/tmp/nmaforge_cp_a10_randerr_20261015 VCS=/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs`（从 `dv/block/command_processor/uvm` 运行）；日志在该 `/tmp` 目录。该 CP block 增量本身未修改 DUT RTL/ABI。V2 的 dependency-event 语义后来按现行 RTL/ABI 作了 disposition（见 V2-D-01）；错误与 abort/reset 的随机交织及统一 coverage closure 仍 open。

> **2026-10-15 V2 fetch-stage abort 增量（历史 18/18 结果）：** 新增 scenario 17，在 descriptor fetch 尚未返回时断言 abort；fetch model 延后 response，driver 检查 command 仍 busy、无 compute launch，scoreboard 核对恰好一条 `ERR_ABORT` completion，且无 compute launch；接口 SVA 检查 abort 后 launch suppression。VCS/UVM 1.2 三 seed 均 PASS，scenario bins `18/18`，UVM warning/error/fatal 均为 0。该结果已由下方 compute-abort 新增量 supersede。只增加验证环境，不改 DUT RTL/ABI。

> **2026-10-15 V2 compute-abort/re-doorbell 增量（历史 19/19 结果）：** 新增 scenario 18，任务 `0x1200` 在 compute 生命周期中收到 `ERR_ABORT`，checker 要求恰好一条错误 completion、无自动启动下一条命令，且 CMDQ head/CPLQ tail 暂停在 1；随后软件显式写入新 doorbell，任务 `0x1201` 成功完成，最终 head/tail 均为 2。新增 compute-abort launch-suppression SVA；checker 计数确认 SVA antecedent 非空洞命中一次，并检查 launches/completions=`2/2`。三 seed `12345/67890/24680` 分别运行均 PASS，scenario bins `19/19`，UVM warning/error/fatal=`0/0/0`。逐 seed 日志：`/tmp/nmaforge_a10_v2_compute_abort_20261015_final/run_<seed>.log`；VCS 为 `V-2023.12-SP1_Full64`。`ai_smoke` 与 `ai_run AI_RANDOM_CASES=20 AI_SEED=12345` 亦 PASS（在 checker-only 计数器收紧前完成；收紧后重新通过全部三 seed）。只改 CP UVM、SVA、Makefile 验收门槛和文档，不改产品 RTL/ABI。后续 scenario 19 已由下方 20/20 记录覆盖。随机 error×abort/reset 交织及统一 coverage closure 仍开放；外部异步 event-set 是现行 ABI 的扩展边界，见 V2-D-01。结果来自 dirty worktree，冻结 SHA 后需 clean-checkout replay。

> **较早的 2026-10-15 V1 FP block snapshot（已由本文末尾 584/584 final-worktree recheck supersede）：** `dot-core-test` PASS；mixed-dot UVM 按 seed 分别运行 `dot-uvm-run`，`DOT_RANDOM_COUNT=256`，seeds `712345/987654/20261014`。该次三 seed 均为 `Scoreboard PASS: 582/582`（536 numeric + 46 fault/reset），peak outstanding reads=2，numeric/response-latency/fault-reset/busy-start functional groups 均 100%，UVM warning/error/fatal=0；URG merge 成功，报告 `/tmp/nmaforge_a10_v1_uvm_20261015/urg_merged`。命令形态：`make dot-uvm-run DOT_RANDOM_SEED=<seed> DOT_RANDOM_COUNT=256 DOT_UVM_OUT_DIR=/tmp/nmaforge_a10_v1_uvm_20261015`（从 `dv/block/compute/fp/sim` 运行；使用 VCS V-2023.12-SP1），merge 三个 `seed_<seed>/coverage.vdb`。此为 dirty worktree 下的重复验证，不是 clean fixed-SHA replay；A10 总体验收仍未关闭。

> **V3 最新增量（2026-10-15，CNM parity × DMA）：** 新增 `V3-ERR-03`，在真实四 lane CNM、共享 arbiter/SPAD 与 32-word DDR→SPAD DMA load 争用期间，对每个 lane 的 A operand 做 parity-bit backdoor fault 注入。seeds `12345/987654/20261014` 全 PASS；每 seed 4/4 lane 均报告 `ERR_PARITY=5`，接受请求/响应排空、结果写被抑制、目标 sentinel 保持，随后恢复 parity 并重新装载 operand，CNM 结果与独立 oracle/readback 一致。每 seed UVM warning/error/fatal=`0/0/0`；新增 lane×DMA-contention functional cross 在每个 seed 与 merged URG 中均为 4/4（100%）。`ai_smoke` 也 PASS。故障通过 VCS behavioral scratchpad RAM 的 testbench backdoor 修改 parity bit；它验证数字 parity detection/error/recovery 路径，不是 SRAM macro upset、ECC 或 silicon fault-injection 证据。V3 的随机 fault/reset 组合、CMDQ/completion-writer 生命周期和长时 fairness 仍开放。
> **2026-10-15 V3 CNM reset-phase 扩展：** `V3-CON-03` 现覆盖两个定向窗口：每 lane 已接受读但 response 尚未返回；以及每 lane 16/16 读响应均已完成、CNM 仍 busy、SPAD result request 尚未有效且没有结果写被接受。三 seed `12345/987654/20261014` 均在两个窗口拉起共享 reset；每次均检查 reset 清状态、释放后无 stale activity、队列清空、sentinel 不变，再 reload operand 并完成 oracle/readback recovery。merged URG `cnm_reset_phase_cg` 两个 bin 均为 3/3，100%；UVM warning/error/fatal=`0/0/0`。随后 top `ai_smoke` 与 20-case seeded `ai_run` 通过。它仍是两个固定 reset checkpoint，不代表随机 reset timing、结果写进行中复位、与 parity/protection/abort 的组合或 V3 closure。

## G0 — 冻结基线与规范一致性

> **2026-10-15 V3-CNM abort 增量：** 原首个 response 后 abort/recovery 保留为定向基线；本轮新增 seed-random early-abort threshold，三 seed 选择 `8/7/6` 个已检查响应/lane 后发起 abort。各 lane 已接受/已检查读请求于触发时为 `9/8`、`8/7`、`7/6`，最终全部 drain；无结果写、sentinel 保持、无复位 clean-task recovery 均通过。细节、命令和日志路径见下方 `V3-CON-02` 及固定快照基线。该项只覆盖有限随机时点，不代表完整随机 abort/error/reset closure。

| Req ID | 需求 | Stimulus / test | Checker / coverage | 当前证据与状态 |
|---|---|---|---|---|
| G0-01 | 固定 RTL、filelist、工具版本和 commit | 固定 Git SHA；保存工作树差异、VCS 版本及命令 | 可重放运行记录 | 2026-10-18 FP/Control/DMA/top smoke 运行于 `452813f`，CP coverage 运行于文档-only 后继 `ebeffd8`，DMA–SPAD 回归运行于文档-only 后继 `32d408b`；这些 SHA 间产品 RTL、filelist 和 checked-in test sources 未变。此前 `43dbbbc` clean worktree replay 覆盖 DMA–SPAD 10-seed 与 Top E2E 192-seed slice，见 [clean replay record](../archive/verification_history/A10_DV_CLEAN_SHA_REPLAY_43DBBBC.md)。已列 suite 有可重放证据，但 A10 V1–V5 全套尚未在单一 SHA 完整复现，故仍**部分完成**。 |
| G0-02 | 对齐 A10 ABI、opcode、descriptor、completion 与 RTL | SPEC、software ABI、opcode decode/validator、FP top smoke | descriptor field/ABI review；结果及 completion readback | `0x50` BF16、`0x51` FP16、A10 ABI v7.4；本轮 Rocky 8.10 / VCS `V-2023.12-SP1_Full64` 重跑 `make -C dv/subsystem/top_smoke/sim ai_smoke` 和 `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` 均 PASS；FP16 DDR→DMA→SPAD→FP→SPAD→DMA→DDR 结果 `0x41300000`，随机 smoke 20 case 全通过。范围限本 IP 仿真，不代表 DDR PHY/板级。**完成（本 IP 仿真范围）** |
| G0-03 | 每项功能可追到 testcase、checker、coverage 和 evidence | 本矩阵 | review 映射；明确空缺 | RTM 已建立并记录 testcase/checker/coverage/evidence 及开放缺口；随 V2–V5 推进继续维护。**进行中** |
| G0-04 | 规范准确描述 FP core 的 SPAD request/response 并发契约 | 对照 RTL、FP UVM sequence 与 SPAD arbiter | 最多两笔 outstanding、response in-order、无独立 read ID | 用户于 2026-10-15、10-16、10-17 确认保留 2-entry outstanding 契约；RTL/UVM 为最多两笔已接受未返回读、顺序响应；SPEC、architecture、FP extension spec 均已同步。历史 3-seed UVM peak=2；VCS V-2023.12-SP1 seed `20261015` 复核 198/198 bit-exact transactions、peak=2、functional coverage 100%、UVM warning/error/fatal=0。**完成** |

## V1 — FP Dot Block Closure

> **2026-10-20 current-source identity check:** Comparing `1956f36` with
> current pushed `main` `a596ab7` over the FP RTL, FP model/block testbench and
> simulation, top UVM, and top-smoke paths found no changes to those V1 run
> inputs; the listed changes were confined to FP formal collateral
> (`formal/Makefile`, `formal/README.md`, and two TCL scripts). Thus the
> archived eight-seed V1 UVM evidence is source-identical for its RTL/test
> inputs, but it is not a newly launched full-main replay. Full-domain
> parity-to-writeback proof remains open.

| Req ID | 需求 | Stimulus / test | Checker / coverage | 当前证据与状态 |
|---|---|---|---|---|
| V1-FP-01 | BF16/FP16 特殊值、RNE、subnormal、signed zero、非融合 FP32 顺序累加 bit-exact | FP UVM sequence；独立 Python 向量生成 | `fp_reference.py` + UVM scoreboard；format/class/sign/length bins | 固定 commit `43dbbbc498377d852667c4e3eb5880ecf4aaf8f7` 的 clean replay：Python `unittest` 19/19 PASS；三 seed 各含 430 个 numeric bit-exact checks（BF16/FP16 各 215），合计 1,290，所选 numeric groups 100%。B 侧 NaN、`0×Inf` 与 B 侧 Inf 对称向量包含在该次回放中。当前 main 至 `3b30402` 的 FP RTL/model/simulation 文件与此 SHA 相同。**通过（FP scope clean replay）** |
| V1-FP-02 | SPAD 请求握手、最多两笔 outstanding、ordered response、响应延迟与 back-pressure | FP UVM driver/monitor、`dot-core-test`、read parity fault、busy-start pulse、slot reuse | request-under-stall SVA；scoreboard 检查读写数、顺序、地址及 busy-start 被忽略；peak outstanding、parity-response 时刻 occupancy 与 latency cross | exact-main `880c697` replay：三 seed 每 seed 484/484 scoreboard PASS；peak outstanding=2，UVM warning/error/fatal=`0/0/0`；六个选定功能组全 100%。DUT `a_spad_request_stable_while_stalled` 有 22,676 real successes、0 failure/incomplete；另一成功为 UVM component-name check；2 个无 attempt 项为 UVM RAL internals。**双-entry、ordered-response 与所测反压 slice 通过；全域 parity 生命周期和残余代码覆盖另见 V1-FP-04** |
| V1-FP-03 | Abort、reset、parity、protection、watchdog 正确退出且无遗留事务 | 三个独立地址错位（src0/src1/dst）、A/B/late-word parity、奇数长度最终 packed-word parity（BF16/FP16）、read/write protection、late-A protection 与 abort 竞争、late-B protection 边界、六个 active-state reset 及未接受请求 abort；另含 watchdog-disabled/masked-write-stall 成功边界 | error-code/read/write/element-count scoreboard、reset recovery、request/writeback SVA；fault-mode × format、odd-tail 与 parity-event-overlap cover | 固定 commit `43dbbbc498377d852667c4e3eb5880ecf4aaf8f7` 的 clean replay及 2026-10-17 refresh：三 seed 各完成 54 项 fault/reset checker 事务；错误码、traffic、element count 和 reset recovery 检查通过；fault-format、odd-tail 与 parity-two-outstanding groups 100%。Merged read-protection-not-write-failure cover hit 30，ready-pair-suppressed-after-error hit 6。当前 main 至 `3b30402` 的 FP RTL/model/simulation 文件与该 clean replay 相同。**定向 fault slice 通过（FP scope clean replay）；full-domain parity-to-writeback formal 仍未证明** |
| V1-FP-04 | Condition、branch、FSM 缺口逐项解释或补测 | 三 seed URG DUT module report；VC Formal focused SVA；非法状态注入；连续跨任务 fault stimulus；RTL predicate/ownership review | 分开看状态/转移与 RTL condition/branch；可达 bin 必须有实际激励证据；不加 exclusion | 最新 URG DUT line/condition/FSM/branch=`97.96/97.00/85.71/92.86%`；`state_r` 5/5 states、10/10 transitions；`pending_error_r` 6/6 states、14/18 transitions。B1 protection 的 1-cycle registered-response directed case 使 ready-pair/error-cutoff condition 真实命中，新增 TB cover 三 seed 各命中 2 次。VC Formal canonical 12/12 assertions + 2/2 covers；长度 1–4 parity harness 5/5 non-vacuous assertions + 2/2 covers。三条 prior-error-to-protection transitions（`ERR_ABORT`/`ERR_CONFIG`/`ERR_WATCHDOG`）在 `ST_WRITE` 中已排除。六个未命中 condition、四个未命中 branch outcomes 已在 [FP formal residual map](../../dv/block/compute/fp/formal/README.md) 中逐项关联；零-outstanding response protocol assumption 的边界明确。2026-10-19 composition retry 又独立证明 pending-parity final-compute guard 与 same-cycle cutoff boundary，但组合后的 full-domain writeback assertion仍在 150 s 内未收敛；没有 URG exclusion。最大长度 `16'hffff` BF16/FP16 四例定向仿真继续是动态证据，不替代该 proof。**部分完成；full-domain parity transition/writeback 仍开放** |
| V1-FP-05 | 随机种子可复现，合并 coverage 可审计 | 三个独立 `dot-uvm-run` + VCS URG merge | per-seed logs/VDB、URG merged report | exact-main `880c697` replay：三个固定 seed (`712345`, `987654`, `20261015`) 均 484/484 bit-exact，UVM severity 0/0/0；三份 VDB 成功合并，六个选定 FP 功能组 100%，两个 cover 均命中。DUT request-stability SVA 有 22,676 个真实成功，另有一项 UVM component-name check 成功，两项 UVM RAL no-attempt 不计为 DUT 断言。日志与 URG：`/tmp/nmaforge_a10_main880c697_fp_baseline_20261018/uvm/`。**所要求的选定 FP 随机回归和 coverage merge 已在固定 SHA 复现；残余 RTL code coverage 与 full-domain parity 生命周期仍由 V1-FP-04 跟踪** |

### 2026-10-19 reference-model recheck

At tested SHA `2f7b82d448acf3616081407a8261ad4c359582db`, Python 3.12.10
ran `python -m unittest test_fp_reference -v` from
`dv/block/compute/fp/model`: 19/19 tests passed. This refreshes only the
independent numerical-model unit-test result; it does not replace RTL-vs-model
UVM and leaves V1-FP-04's full-domain parity-to-writeback proof open. See the
[run record](../archive/verification_history/A10_DV_RUN_2026-10-19_FP_MODEL.md).

### 2026-10-19 current-main Python model replay

At repository SHA `7fd70d871a64a858dcdf424024602c50624cfaa6`, Python 3.12.10
reran `python -m unittest test_fp_reference -v`: 19/19 passed. The FP model
directory is byte-identical to the previously tested model source SHA
`2f7b82d448acf3616081407a8261ad4c359582db`. This remains model-only evidence;
it does not close V1-FP-04. See the [run record](../archive/verification_history/A10_DV_RUN_2026-10-19_FP_MODEL.md).

### 2026-10-20 current-main Python model recheck

At repository SHA `31eb3e3f59ab866c69a98b399cb619c6181db844`, Python 3.12.10
reran `python -m unittest test_fp_reference -v` from
`dv/block/compute/fp/model`: 19/19 tests passed. This is a fresh current-main
model-only check; it does not replace RTL/UVM equivalence evidence or close
the full-domain parity-to-writeback proof (V1-FP-04).

### V1 source identity at current main (`59bee4b`, 2026-10-19)

`git diff --quiet 08f398e43703673eb145cb4a75160f425141109b..59bee4b7b4010bc56a8dea5b2558aa604ff3300a -- rtl/compute/fp dv/block/compute/fp`
returned exit 0. The exact-main FP RTL/UVM/model/formal replay at `08f398e`
therefore uses the same FP source files as current `main`; this is source
identity evidence, not a new simulation or formal pass. The full-domain
parity-to-writeback proof and V1-FP-04 remain open. See the [exact-main FP run
record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-v1-fp-replay-at-08f398e).

> **2026-10-18 exact-SHA bounded parity recheck:** After license connectivity
> was restored, `parity-bounded` passed on the clean detached source snapshot
> `98675d08f44856d2023a6840cb117d1f47d8daf2`: clean setup, 5/5 assertions
> proven and non-vacuous, and 2/2 covers reached at depth 5. This is an exact
> source-SHA formal result for lengths 1–4 under the harness's documented
> ordered registered-SPAD response assumptions. It does not close the
> full-16-bit parity-to-writeback relation or V1-FP-04 overall. The latest
> current-main VCS replay is still unavailable because the installed VCS
> rejects WSL2 kernel `6.6.87.2-microsoft-standard-WSL2`. See the [run
> record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-sha-bounded-parity-formal-rerun-after-license-recovery).

> **2026-10-17 V1-FP-04 full-domain transition probe:** Added a verification-only property that a real final-element `compute_fire` transitions to `ST_WRITE` with no pending parity error on the next sample; no new environment assumption was introduced. VC Formal setup was clean and activation non-vacuous, but the 120 s proof timed out in `checking` with no counterexample or result. V1-FP-04 remains open; see the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 V1-FP-04 state-only follow-up:** The narrower `ap_last_compute_enters_write_state` property checked only the final-compute `ST_RUN` → `ST_WRITE` state transition, with no added assumption. Rocky Linux 8.10 / VC Formal `V-2023.12-SP2` reported clean setup and non-vacuous activation, but remained in `checking` until 120 s (Make exit 124); there was no counterexample or proof result, and post-timeout audit found no residual VCF process. This is inconclusive, not PASS; V1-FP-04 remains OPEN. Production RTL, SPEC, and ABI were unchanged. Exact output directory: `/tmp/nmaforge_a10_fp_last_compute_write_state_20261017/`. See the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

> **2026-10-17 V1 parity-fault × read-overlap increment:** the coverage now samples `outstanding_reads` at the accepted parity-response event, before response retirement; it does not infer overlap from the transaction's earlier peak. The directed B-word case staggers its ordered A0/B0 response latencies so A1 can be accepted before B0 parity is returned. All six combinations (BF16/FP16 × A-word/B-word/late-word parity) are gated to require exactly two reads outstanding at that event. Three seeds (`712345`, `987654`, `20261015`) each passed 482/482 checker transactions with UVM warning/error/fatal=`0/0/0`; the parity-response occupancy cross and selected numeric/latency/fault groups were 100% in each seed. Merged URG is `/tmp/nmaforge_a10_fp_parity_eventclosure_20261017/urg_report_merged/`; DUT-only core line/condition/FSM/branch=`97.96/97.00/85.71/92.86%`. This closes only the targeted *simulation* fault×format×two-read-overlap slice. The formal parity-to-`ST_WRITE` disposition remains open; evidence is from a dirty worktree, not a clean fixed-SHA replay. Exact commands and artifacts are in the [2026-10-16/17 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md).

## V2 — Command Processor & Completion UVM

> **2026-10-18 reachable fetch/macro abort increment:** The existing fetch-abort and macro-child scenarios now cover direct `ST_FETCH` abort on the `fetch_done` cycle with `abort_pending=0`, plus abort during macro child fetch and decode. Scoreboards require parent task-ID ownership, `ERR_ABORT`, no child launch, exactly one parent completion, and correct queue retirement. The endpoint `fetch_busy` now follows accepted fetch lifetime and releases on done/error/reset. A 3-seed × 24-profile campaign passed 72/72, with scenario bins 31/31 and UVM warning/error/fatal `0/0/0`; `cp_cg` remained 61/61 variables + 34/34 crosses and `abort_timing_cg` was 7/7 variables. URG had 11/13 assertion successes, 0 failures/incomplete, two UVM RAL no-attempts, and 2/2 covers matched. The Makefile `check-coverage` gate requires 7/7 for `abort_timing_cg` and passed against the merged report. This closes only those reachable abort paths, not all CP raw code coverage or V2. Exact command and artifacts: [2026-10-18 run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-cp-reachable-fetchmacro-abort-coverage).

> **2026-10-15 V2 prior regression snapshot (20 scenarios):** 新增 scenario 19（abort completion 部分写回期间 reset 与恢复）；focused seed `12345` 和新 seeds `20261040..20261049` 均通过，10/10 每 seed 为 `20/20` scenario bins，且 `abort_inputs=1 recovery_launches=1 recovery_completions=1 partial_resets=2`、UVM warning/error/fatal=`0/0/0`。随机 ring 每 seed 12–21 条命令 accepted=retired，四类 outcome 均命中。此前 `20261030..20261039` 的 19-bin seed 扩展仍记在 baseline 历史中。该交叉仍为 directed，不等于随机 fault×abort×reset closure；更广 queue pressure 仍 open。外部 event-set 释放已等待 consumer 的语义不属于现行 ABI，见下方 V2-D-01 disposition。最新结果见紧随其后的 23-scenario coverage update。

> **2026-10-15 abort × partial-completion reset 增量（directed scenario 19）：** 第一条命令在 compute 中被软件 abort，确认 `ERR_ABORT=3` 的 word0 已接受、word1 被 backpressure、`CPLQ_TAIL` 未推进且下一命令没有 launch；随后 reset 丢弃未完成记录，再发布一条合法任务，核对恢复后恰好一次成功 completion。focused seed `12345` 与新 seeds `20261040..20261049` 曾以 20/20 scenario bins 通过；该场景随后也纳入最新 50-seed、23-scenario URG campaign。它仍是 directed interaction，不代表所有 fault×abort×reset timing 都随机覆盖。

> **2026-10-15 V2 direct-start BF16/FP16 增量（历史快照，已由下方 25-scenario queue-pressure 更新取代）：** 当时 CP UVM 有 24 个 scenario bins，coverage-enabled 50-seed regression（`20261061..20261070`、`20261301..20261340`）全部 PASS；每 seed 24/24 bins、UVM warning/error/fatal=`0/0/0`，随机 ring accepted=retired、四类结果均非零。新增 direct-start BF16 (`0x50`) 与 FP16 (`0x51`) 合法/非法配置检查：两种格式 `cfg_length=0` 时都报告 `ERR_DESC`，不 launch、result/elements 为零、queue pointers 不变；两种合法格式都各 launch 一次。当时 URG `/tmp/nmaforge_cp_direct_fp_formats_cov_20261015/coverage/urg_merged/` 的 `cp_cg` 为 44/44 variables + 10/10 crosses（100%）；BF16/FP16 × rejected/not-rejected 四种组合各命中 50 次。5 条 CP interface SVA 均有非空洞成功、0 failure/incomplete，另 2 条无 attempt 是 UVM RAL internal assertions。macro 路径核对三条 child launch 顺序及一个 parent completion；size-zero compatibility-path fetch-error 检查仍按当前 RTL 行为验证，不扩展 ABI。此历史 snapshot 的 `ai_command_processor` line/condition/toggle/FSM/branch=`90.00/74.50/9.33/100.00/74.63%`；后续最新数值见当前 V2 状态摘要。此历史报告不代表 CP code-coverage 完整或 V2/V5/A10 总体 closure。

| Req ID | 需求 | Stimulus / test | Checker / coverage | 当前证据与状态 |
|---|---|---|---|---|
| V2-Q-01 | CMDQ/CPLQ empty/full、ring wrap、并发 producer/consumer 与满队列恢复 | CP UVM 25 个场景；50-seed coverage-enabled regression 与 URG merge，六个 `kind × abort-delay` setting/seed | queue reject error code、head/tail wrap、completion address/data 与 task-ID checker；独立 expected fetch/launch/retire/outcome queues；full/hold/consumer-release/re-doorbell checker；`cp_cg` scenario/functional cross | 当前 dirty worktree fresh campaign：50 seeds × 6 settings = 300/300 PASS，每次 scenario bins 25/25、UVM warning/error/fatal=0；300 logs/VDBs。URG `/tmp/nmaforge_a10_cp_full_20261016/coverage/urg_merged/`：`cp_cg` 45/45 variables + 10/10 crosses=100%；8 条 assertion 中 5 条 CP interface/DUT-facing properties 有非空成功，0 failure/incomplete；2 条无 attempt 为 UVM RAL internal，另 1 项成功为 UVM component-name check。DUT code coverage：`ai_command_processor` line/condition/toggle/FSM/branch=`90.00/75.30/9.34/100.00/74.63%`，`ai_completion_writer`=`97.44/100.00/27.87/100.00/91.67%`。writer default state-recovery branch 未命中，需保持为 residual/disposition item；CP RTL condition/branch/toggle 缺口及未穷尽的 fault×abort×reset combinations、跨层 closure 与 clean replay 仍开放。**selected CP lifecycle coverage 通过；V2 总体部分通过** |
| V2-Q-02 | CPLQ 最后一个可用槽位写满时，后续 CMDQ 任务必须保持排队；消费 completion 并 re-doorbell 后跨环绕继续一次性退休 | 新场景 `CP_CPLQ_LAST_SLOT_QUEUE`（scenario 30）；focused case、三 seed 全 CP regression、三 seed × 六 profile coverage regression | 两条 CMDQ 命令、CPLQ 深度 4/tail 2/head 0；核对首条 completion 填满最后一槽后不再 fetch/launch、CMDQ head 不前进；consumer head 前移并 re-doorbell 后第二条 completion/tail wrap；hold assertion + cover | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`：focused case PASS；全回归 31/31 scenario bins；18/18 coverage runs PASS、UVM warning/error/fatal=0/0/0；URG `/tmp/nmaforge_a10_cp_done_state_sva_20261017/coverage/urg_merged/` 的 `cp_cg` 54/54 variables + 10/10 crosses。新 last-slot assertion/cover 各 18 次；ownership assertion/cover 各 990 次；最新合并 report 共 11 assertions，9 success、0 failure/incomplete，2 no-attempt 为 UVM RAL。CP line/condition/toggle/FSM/branch=`100.00/87.70/10.42/100.00/92.54%`；writer=`100.00/100.00/29.60/100.00/100.00%`。目标 last-slot 条件本身已由 URG 覆盖；剩余状态相关向量在 2,389,675 个周期内由 ownership SVA 动态监测且无 violation，但尚无无界形式证明。其它 residual bins、fault×abort×reset closure、clean replay 仍 open。**该队列边界 slice 通过；V2 总体部分通过** |
| V2-Q-03 | CMDQ size-zero / equal-pointers 的 legacy compatibility fetch path | CP UVM scenario 29 focused seed `20261017`；三 seed 全 CP regression；三 seed × 六 profile coverage campaign | Marker 核对 compatibility fetch、completion task ID 与 CPLQ tail；CP scenario/severity gates、URG functional/assertion/cover/code coverage | Rocky 8.10 / VCS `V-2023.12-SP1_Full64`：focused marker `[CP/ZERO_SIZE_EMPTY] ... compatibility_fetch=1 ... CPLQ_tail=1`，severity=0/0/0；regression 三 seed 均 31/31、severity=0/0/0；coverage 18/18，`cp_cg` 54/54 variables + 10/10 crosses=100%。9 assertions success、0 failure/incomplete、2 no-attempt UVM RAL；last-slot/ownership covers 命中 18/990 次。CP DUT line/condition/toggle/FSM/branch=`100.00/87.70/10.42/100.00/92.54%`，writer=`100.00/100.00/29.60/100.00/100.00%`。这仅验证 size=0 的 legacy compatibility，不将其定义为规范 ABI；residual RTL condition/toggle 与更广 V2/V5 closure 仍 OPEN。命令和产物见 [2026-10-17 运行记录](../archive/verification_history/A10_DV_RUN_2026-10-17.md)。**兼容路径测试通过；V2/V5 仍部分开放** |
| V2-FLOW-01 | direct-start 合法/非法配置检查与 macro command 的 child descriptor fetch、launch 和 parent completion | CP UVM direct-start BF16/FP16 合法/非法配置场景及 3-child macro 场景；纳入 50-seed URG campaign | 验证 BF16/FP16 两种非法 FP 配置均报 `ERR_DESC`、不 launch 且 queue pointer 不变；两种合法格式都 launch/event exactly-once；逐个核对三条 child launch 顺序/operation/task ID，以及 parent completion exactly-once | 50/50 seeds 均通过；BF16、FP16 各自的 rejected 与 not-rejected bins 均命中 50 次（格式×接受/拒绝 cross 4/4）；合法 direct-start 两种格式各 launch/event 一次且 queue unchanged；`CP/MACRO children=3 parent_completion=1`。最新 25/25 scenario，`cp_cg` 45/45 variables + 10/10 crosses；CPLQ pressure recovery 也在同一回归中逐 seed 通过。通过范围为 CP UVM testbench descriptor/SPAD model，不等于 top-level DDR macro workload 验证。**该 slice 通过** |
  | V2-DIRECT-02 | FP-only invalid predicate 不应阻断合法 INT8 direct-start；保留 `cfg_shift` 且不推进 queue pointers | CP UVM direct-start scenario 21，seed `20261017`，合法 INT8 `cfg_shift=1`；三 seed 全 CP regression 与三 seed × 六 profile coverage campaign | 检查 FP-only predicate 为真、FP opcode select 为假时 INT8 generic launch 成功，shift 保留，queue unchanged；同时执行既有 invalid FP guard 检查 | Dirty-worktree Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64` focused marker `invalid_rejected=20 launches=3 events=3 valid_ops=INT8,BF16,FP16 queue_unchanged=1 reasons=10 blocked_busy=1 fp_predicate_true_nonfp_bypass=1 launch_shift=1 success=1`，UVM severity=0/0/0；三 seed regressions 均 31/31 scenarios、severity=0/0/0；coverage 18/18，`cp_cg` 54/54 variables + 10/10 crosses=100%。11 assertions: 9 success, 0 failure/incomplete, 2 UVM RAL no-attempt; last-slot/ownership covers 18/990 hits。CP DUT line/condition/toggle/FSM/branch=`100.00/88.10/10.45/100.00/92.54%`; writer=`100.00/100.00/29.60/100.00/100.00%`. Testbench-only evidence, not clean frozen-SHA replay; no RTL changed. Residual CP condition/toggle coverage and wider V2/V5/A10 closure remain OPEN. **Direct-start guard bypass verified** |
| V2-D-01 | 内/外部 descriptor fetch、fetch error、非法 descriptor 与当前 ABI 的 dependency event | internal/external fetch route、合法/非法 descriptor、fetch error 注入、成功 producer signal 后的 consumer wait-mask、未满足 wait-mask 后 abort/timeout；附加 size-zero compatibility-path fetch-error 检查 | launch suppression、fetch route、依赖事件输出、completion error/status checker | External descriptor request 检查 `fetch_external=1`；fetch failure 生成 `ERR_FETCH` completion 且不 launch；非法 descriptor 不 launch；依赖 mask 的 producer/consumer 与 abort/timeout 路径均检查。最新 50-seed campaign 25/25 bins、severity=0。新增场景以 `cmdq_size=0/cplq_size=0` 覆盖当前 RTL pointer helper 的 legacy one-shot behavior：fetch error 恰好产生 `ERR_FETCH` event，不 launch、不写 completion，CMDQ pointer 按当前实现前进；SPEC 未定义该 size-zero error path 为新增 ABI 契约，不据此扩展产品要求。RTL 将 `dependency_events` 实现为输出状态，仅由成功 command 的 signal mask 更新，无异步 event-set 输入口；consumer 已等待后由外部异步 event 释放不属于当前 ABI。**当前已定义 ABI 验证通过；size-zero 路径为实现兼容性测试** |
| V2-L-01 | Launch、abort、fetch/compute/dependency-timeout error、watchdog、error recovery 的任务生命周期不丢失、不重复 | 25 场景 sequence，含 dependency wait、fetch/compute error/abort、随机混合 outcome ring、partial-write reset/recovery、direct-start、macro child descriptors、tile ping-pong、CPLQ 满队列恢复与无 CPLQ 的 fetch-error event；top-level mixed-precision UVM 另触发真实 FP watchdog 与软件 abort | 预期 task ID/status/error；独立 expected fetch/launch/retire/outcome queues；tile buffer owner checker；顶层核对 watchdog/abort 错误 completion、无结果写回、SPAD read drain 与 exactly-once tail | 2026-10-19 新增 200-seed full CP random campaign（无 mixed plusargs）：200/200 PASS，每 seed scenario 32/32、UVM severity 0/0/0；URG `cp_cg` 63/63 variables + 34/34 crosses，mixed kind×delay×reset 24/24、abort timing 7/7；13 assertions success、0 failure/incomplete、2 UVM RAL no-attempts，covers 4/4；top `ai_smoke` PASS。该结果闭合选定 mixed front-end-error→compute-abort→partial-completion-reset→recovery 随机交互切片。CP/writer raw toggle 13.21%/41.81% 仍未关闭；更广 CP 生命周期/队列压力、残余 code coverage disposition 与跨层统一 closure 仍 OPEN，未定义的外部异步 event-set 仍是 ABI 扩展边界。**部分** |
| V2-L-04 | `compute_busy` 时 CP 必须保持 `ST_DECODE`，不重复或过早 launch；资源释放后正常 launch | CP UVM `CP_SUBMIT_GUARD` 两周期 busy hold/resume；CP completion-ownership VC Formal harness | 检查 busy 期间无 launch/副作用，释放后 exactly-once launch/completion；SVA proof + release/launch cover | CP UVM focused/full/72-profile campaign 与 top smoke PASS；VC Formal `V-2023.12-SP2`：5/5 assertions proven non-vacuously、3/3 covers reached、clean setup；其中 tile `busy/done` ownership 断言也有非空洞证明。无产品 RTL/SPEC/ABI 变化；后续 integrated config/formal/producer-ownership 分析已 disposition 15 个 raw CP condition outcomes（URG 仍如实显示未命中，未 waiver 或改写 bin）；CP raw toggle、广泛 fault×abort×reset 与 V2 总体验收仍开放。见 [formal 运行记录](../archive/verification_history/A10_DV_RUN_2026-10-18_CP_DECODE_BUSY.md#formal-follow-up-decode-compute-busy-launch-guard) 与 [最新 source audit](../archive/verification_history/A10_DV_RUN_2026-10-19_CP_SOURCE_AUDIT.md)。**该 admission/launch slice 通过** |
| V2-L-02 | compute 返回 `ERR_ABORT` 后不自动消费下一任务；软件可重新 doorbell 恢复队列 | CP UVM scenario 18：任务 `0x1200` 接收 compute abort，随后软件 doorbell 任务 `0x1201` | 检查第一条错误 completion exactly-once、无自动 launch、head/tail 暂停于 1；第二次 doorbell 后第二条成功 completion，最终 head/tail=2；compute-abort launch-suppression SVA 与非空洞 antecedent counter | 原 focused/10-seed regressions 通过；最新 50-seed coverage campaign 中该场景包含在每 seed 25/25 suite，UVM warning/error/fatal=0。**该场景通过** |
| V2-C-01 | Completion 四个 word 全部提交后才更新 CPLQ tail；reset 中断部分写回并可恢复 | 随机 SPAD-ready stalls + completion monitor + tail stability/advance SVA；另对普通 completion 在 word0–word3 前各复位一次 | 四 word address/data/task/status/error checks；tail 在四字完成前稳定；writer done 后恰好推进一项；reset 时丢弃 writer 部分状态，恢复后新记录完整提交；request stability | seeds `12345/67890/24680` 每个均为 81 个写 handshake、20 次 writer done；tail commit checker、两条 tail SVA 和 word bins 0–3 均通过。新增 `partial-reset-sweep` 在 reset 前接受 0/1/2/3 个 word 四种边界均通过；tail 保持 0、writer/queue reset 后清零，恢复记录恰好提交一次并将 tail 推至 1，severity=0/0/0。**该 reset 边界通过** |
| V2-T-01 | Tile ping-pong buffer ownership 在 overlap 时安全交接 | 真实 `ai_command_processor` 拥有的 `ai_tile_pipeline`，由 SPEC/RTL 定义的 direct `tile_start` doorbell 启动三 tile load/compute/store UVM 场景 | buffer owner/reference model；handoff、stall、完成事件与 DMA/compute overlap checks | Rocky 8.10 / VCS V-2023.12-SP1：三 seed 均 PASS（每 seed 31/31 scenarios，UVM warning/error/fatal=0/0/0）；CP/TILE marker 各为 `tiles=3/3/3 events=1`，`load_buf=2/1 compute_buf=2/1 store_buf=2/1`，overlap cycles 分别为 6/9/10。只读审计通过。该项验证的是 SPEC/RTL 实际定义的 `tile_start` direct doorbell + 真实 CP-owned tile pipeline，不是 CMDQ descriptor path；V2 tile ownership 条目不要求额外的 CMDQ tile descriptor lifecycle，因此不将其列作缺口。工作树 dirty，非 frozen-SHA replay。**通过 / closed for tile ownership requirement** |
| V2-L-03 | Compute `ERR_ABORT` 与 completion 部分写回 reset 交织；reset 后命令生命周期可恢复 | CP UVM 场景 19 对 `CP_RESET_WORDS=0..3` 做 abort completion reset 边界 sweep；另在三 seed 全场景 regression 中保留默认 word0 接受/word1 backpressure | 核对 `ERR_ABORT`、status、task ID=`0x1300`；各边界的 accepted-word count 与当前 stalled word；tail 不推进、第二 queued command 不 launch；reset 清 writer/queue；恢复 command 恰好一次成功 | `abort-reset-sweep` 四种边界均 PASS，分别接受 0/1/2/3 个 word 后复位；每次确认 reset 清状态、queued command 被抑制、恢复 completion exactly-once、tail=1，UVM warning/error/fatal=0/0/0。完整 CP regress seeds `20261017/20261018/20261019` 各 29/29 scenario bins、severity=0/0/0。固定边界 sweep 通过；其它随机 fault×abort×reset timing 仍开放，详见 2026-10-17 run addendum。**该定向生命周期 slice 通过** |

> 注：本节较早的 V2 增量记录是生成时快照；当前 CP 最新状态由 V2-Q-02、V2-ABORT-02 与 2026-10-18 运行记录更新。V2-Q-01/V5-COV-01 及更早 event-path rows 中的旧 scenario/code-coverage 数字是历史快照；已通过的历史 campaign 仍保留为独立压力证据，不能与最新 72-run reachable-abort coverage campaign 混作同一 campaign。

| V2-ABORT-02 | Direct fetch-completion abort and macro child fetch/decode abort must preserve parent ownership and retire once | Existing CP UVM scenarios `CP_FETCH_ABORT` and `CP_MACRO_CHILDREN`; 3-seed × 24-profile `cov-regress` | Check direct abort with `fetch_done` in `ST_FETCH` and `abort_pending=0`; for child fetch/decode abort, require parent task ID, `ERR_ABORT`, no child launch, one completion, and correct CMDQ/CPLQ pointers. Endpoint `fetch_busy` follows request acceptance to response/reset. | Baseline HEAD `189cd2a5f4a0d2542387e9b3b5a6169cc175d804`; Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`; 72/72 runs PASS, every run has 31/31 scenario bins and UVM warning/error/fatal=0/0/0. URG `/tmp/nmaforge_a10_cp_reachable_cov_r1_20261018/coverage/urg_merged/`: `cp_cg` 61/61 variables + 34/34 crosses; `abort_timing_cg` 7/7 variables. 13 assertions: 11 successes, 0 failure/incomplete, 2 UVM RAL no-attempts; 2/2 cover properties matched. New Makefile `check-coverage` 7/7 hard gate passed. This closes only the three reachable abort paths; raw condition/branch/toggle coverage and V2-wide closure remain open. See the [2026-10-18 run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-cp-reachable-fetchmacro-abort-coverage). |
| V2-EVT-01 | Decode 阶段 abort 与 macro event-only success/error lifecycle | CP UVM 场景 17/22；`CMDQ_SIZE=0`、`CPLQ_SIZE=0` 兼容路径；合法三子 macro descriptor | Decode abort 应产生 `ERR_ABORT`，抑制 launch/write，并仅推进一次 head。Macro 成功应聚合三个子任务为一个 event；首个子任务 compute error 应阻止后续 launch。 | 场景 17/22 与默认全套件通过；18/18 coverage runs 通过。最新 URG `/tmp/nmaforge_cp_event_paths_cov_20261016/coverage/urg_merged/`：`cp_cg` 45/45 variables + 10/10 crosses；CP line/condition/toggle/FSM/branch=`98.00/75.30/9.43/100.00/83.58%`，writer=`97.44/100.00/28.16/100.00/91.67%`。未改 RTL/SPEC/ABI。该增量更新 V2-Q-01/V5-COV-01 中先前的 CP code-coverage 指标；旧 run 路径仍作为历史证据保留。condition/branch/toggle 与 writer recovery disposition、更广交互组合和固定 SHA clean replay 仍开放。**本增量通过；V2 仍部分完成** |
| V2-MACRO-EVENT-ONLY-01 | CPLQ disabled 时，macro child invalid-descriptor / dependency-timeout frontend error 保留 parent event ownership 并 fail-stop | `CP_MACRO_CHILDREN`, `CP_ONLY_CASE=22`; focused + full CP UVM; 3-seed × 24-profile coverage regression | Parent IDs `0x15a0` / `0x15b0`, errors `ERR_DESC` / `ERR_DEPENDENCY`; each event exactly once, one CMDQ head advance, no child launch/later fetch, no completion-writer/SPAD write, no CPLQ tail advance | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`: focused, full suite, 72/72 profiles, URG gates, and top `ai_smoke` PASS; UVM warning/error/fatal=`0/0/0`. Coverage `cp_cg` 61/61 variables + 34/34 crosses, scenario 31/31, CP errors 3/3; raw CP line/condition/FSM/branch=`100/90.48/100/97.01%`. Existing zero-CPLQ compatibility path only; no RTL/SPEC/ABI change or new normative ABI rule. Remaining CP raw condition/branch bins and V2/A10 remain open. See [run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-cp-macro-child-event-only-frontend-errors-with-cplq-disabled). |
| V2-DV-02 | In-flight completion-protection handling, abort during stalled completion, macro child-error completion and ABI-v7 64-bit child-list addressing, CP/writer illegal-FSM recovery, submit-guard admission, and direct FP configuration rejection | CP UVM scenarios `CP_COMPLETION_PROT_LATE`, `CP_MACRO`, `CP_FSM_FAULT_RECOVERY`, `CP_WRITER_FSM_FAULT_RECOVERY`, `CP_SUBMIT_GUARD`, and `CP_DIRECT_START`; 10-seed × 6-profile coverage campaign | Check late `ERR_PROT` with no CPLQ write/tail advance; abort while the writer is backpressured must neither truncate nor duplicate a record; one parent error completion and no later macro-child launches; v7 `{src1,src0}` child-list base and three external child fetches in order; CP and writer illegal-state recovery to idle with no side effects. Submit guard is tested during fetch with another descriptor queued, while scheduler resources are busy, and with tile start blocked by busy resources. Direct-start tests ten independent invalid reasons for each BF16/FP16 opcode, then checks both valid formats complete; invalid direct-start while resources are busy must not report or replay. FSM encoding faults are robustness injections, not legal protocol traffic. | Latest dirty-worktree campaign: 60/60 seed/profile logs and VDBs, every run passed 29/29 scenario markers and UVM warning/error/fatal=0/0/0. URG `cp_cg` 49/49 variables + 10/10 crosses=100%. DUT line/condition/toggle/FSM/branch: `ai_command_processor`=`100.00/86.51/10.31/100.00/92.54%`; `ai_completion_writer`=`100.00/100.00/28.74/100.00/100.00%`. Six CP interface SVA have non-vacuous successes; the new in-flight completion-abort property has 60 real successes in 60 runs; zero failures/incomplete; 2 no-attempt properties are UVM RAL internals. The macro-v7 address scenario exposed and fixed validator over-checking of the high word as an independently aligned pointer; v4 macro alignment remains checked and covered. Residual CP condition/toggle, broader fault×abort×reset interactions, cross-layer V2/V5 closure, and fixed-SHA clean replay remain open; see the linked 2026-10-16 run record. **Increment passed; V2 remains partial.** |
| V2-MACRO-FETCH-01 | Macro 子 descriptor fetch 失败时，保留 parent ownership、准确报错并 fail-stop | CP UVM macro scenario：3-child macro 的 child 1 完成、child 2 fetch 返回 `ERR_FETCH`，child 3 不得 launch；3-seed × 6-profile URG regression | 检查唯一 parent completion 的 task ID=`0x1550`、status/error=`error/ERR_FETCH`，并确认后续 child 被抑制；同时保留成功宏、child compute error 与 no-CPLQ event-only 路径 | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`：focused full CP suite PASS；3×6=18/18 logs/VDBs PASS，marker 18/18，UVM warning/error/fatal=0/0/0；URG `/tmp/nmaforge_a10_cp_macro_fetch_error_cov_20261016/coverage/urg_merged/` 的 `cp_cg` 49/49 variables + 10/10 crosses。CP line/condition/toggle/FSM/branch=`100.00/85.66/10.28/100.00/92.54%`，writer=`100.00/100.00/28.74/100.00/100.00%`；5 条 CP interface SVA 非空洞成功 `960/6244/1390/54/54`，0 failure/incomplete。Top `ai_smoke` PASS。仅 testbench 更新；dirty worktree，不是固定 SHA clean replay。Residual condition/toggle、其它 fault×abort×reset 组合及全局 V2/V5 仍开放。**该错误生命周期 slice 通过；V2 部分完成** |

## V3 — DMA + Scratchpad Subsystem

> **2026-10-20 current-source identity check:** Read-only comparison of the
> exact V3 replay SHA `76cde0f4f14912226f9eff2b5bcf86222d326ac9` against
> current `main` found no changes in the V3 product/test inputs:
> `rtl/top/ai_accel_top.v`, `rtl/dma`, `rtl/memory`, `rtl/compute/cnm`, the DMA
> and SPAD-arbiter block tests, DMA-SPAD subsystem, its UVM filelist, and
> top-smoke sources. The archived V3 run therefore remains source-identical
> for those paths, but this is not a fresh simulation on current `main` and
> does not close the documented V3 coverage gaps.

> **2026-10-15 增量证据：** 已在真实 BF16/FP16 dot core 活跃时验证 DMA AXI RRESP=SLVERR drain/recovery（`V3-ERR-02`），并在真实 `ai_banked_cnm_core` 与 DMA 并发时检查 DDR→SPAD load、SPAD→DDR store、四 lane 读响应、seeded packed INT8 操作数、计算/写回、host readback，以及首批 read response 后 abort 的有序 drain/写回抑制和无复位 clean-task recovery（`V3-CON-02`）。本轮再以三 seed 完成 CNM GEMV K={1,2,8,9} × M={2,3,4} 全部 12 个形状组合；每个 case 均由独立 dot4/reduction oracle、每 lane 请求/响应计数和 SPAD 写回/readback 检查，fresh URG cross 为 12/12（100%）。此处的 K 是完整 packed dot4 word 数，不代表 byte-tail 或 lane-mask 能力。并发压力暴露并修复了 CNM local controller 在 prefetch 被 arbiter 拒绝时丢失请求的问题。另有三 seed CNM outstanding-read reset/recovery 定向场景（`V3-CON-03`）通过；随机 reset phase、与 parity/protection/error 组合及长时间多客户端 fairness 仍开放，V3 整体仍开放。

| Req ID | 需求 | Stimulus / test | Checker / coverage | 当前证据与状态 |
|---|---|---|---|---|
| V3-CUR-03 | 扩大当前 DMA–SPAD–CNM 有界子系统场景的 seed 重复，并复核选定 functional coverage 与 assertions | `cd dv/subsystem/dma_spad/sim && make subsystem_regress SEEDS='20261070 20261071 20261072 20261073 20261074 20261075 20261076 20261077 20261078 20261079 20261080 20261081 20261082 20261083 20261084 20261085 20261086 20261087 20261088 20261089' COV_TAG=a10_v3_seed_expansion_20261016 URG_REPORT=/tmp/nmaforge_a10_v3_seed_expansion_20261016/urg VCS=/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs URG=/opt/Synopsys/vcs/V-2023.12-SP1/bin/urg` | per-seed UVM severity/`TEST_DONE` gates；URG modeled covergroups 与 DMA/SPAD SVA summary | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`：20/20 seeds PASS，UVM warning/error/fatal=0/0/0，20 个 compile log 无 `Warning-`/`Error-`。URG 12/12 modeled groups 全命中，56/56 variables + 39/39 crosses；31 assertions 为 29 success、0 failure/incomplete、2 UVM RAL no-attempt。当前 dirty-worktree seed expansion，不是 frozen-SHA replay；不关闭随机 fault×abort×reset、长时 fairness、残余 RTL code coverage 或 V3/A10 整体验收。详见 [2026-10-16 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。 |
| V3-CUR-04 | 随机化 CNM parity error × DMA abort-drain × shared reset 的交错时序，并检查复位后 DMA/CNM 恢复 | focused：`cd dv/subsystem/dma_spad/sim && make subsystem_run SEED=20261090 COV_TAG=a10_v3_fault_abort_reset_probe_20261016 VCS='/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs -licwait 1'`；覆盖：compile once 后以独立 per-seed VDB 跑 `20261091..20261110` 并 URG merge；随后 `cd dv/subsystem/top_smoke/sim && make ai_smoke` | DMA 4-read high-water 后冻结 AXI R response、随机 abort age `16..28`、CNM launch skew `0..3`、parity 错误退休后 reset delay `0..3`；检查 `ERR_PARITY=5`、CNM accepted response drain、DMA/CNM/reset 清理、sentinel、复位后 DMA/CNM oracle/readback recovery。新增 `cnm_parity_abort_reset_cg`：event/reset timing/high-water 共 4 variables、2 crosses | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`：focused seed 与 20/20 coverage seeds 均 PASS，所有 seed `TEST_DONE` 且 UVM warning/error/fatal=`0/0/0`；实际 reset delay 0/1/2/3 cycles 分别 `6/5/5/4` 次，covergroup 4/4 variables + 2/2 crosses=100%。URG `dv/subsystem/dma_spad/sim/coverage/urg_dma_spad_subsystem_test_a10_v3_fault_abort_reset_valid_20261016/`：31 assertions 中 29 success、0 failure/incomplete、2 UVM RAL no-attempt。Top `ai_smoke` PASS。仅 testbench 增量；是有界随机时序切片，不是完整 fault×abort×reset closure、DUT-only coverage disposition 或 V3/A10 signoff；dirty worktree，非 frozen-SHA replay。详见 [2026-10-16 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md)。 |
| V3-DMA-01 | AXI4 burst、4 KiB、multiple outstanding、RID/RLAST/BID、延迟与 back-pressure | `dv/block/dma/sim` 的 16 个 block UVM tests；`dv/subsystem/dma_spad/sim` 的真实 fabric 子系统场景 | AXI memory model、DMA load/store scoreboard、`ai_axi128_dma_sva.sv`、SPAD fabric monitor | **最新 exact-current-main 复跑**：2026-10-18，GitHub `main` SHA `3310d3d45cd9ed0168f7855eb253984c2a38387b`，Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`。DMA UVM 16/16 PASS，每项 warning/error/fatal=`0/0/0`；随机压力 20/20 命令；无 VCS `Warning-`/`Error-` compile diagnostics。URG `/tmp/nmaforge_a10_main3310d3d_dma_block_20261018/vdb/report/`：`dma_cmd_cg` 14/14 variables + 5/5 crosses=100%；11/11 named DMA DUT SVA 有真实成功、0 failure/incomplete（另有一个 UVM component-name check 成功、两个 UVM RAL internals no-attempt）；DUT-only `ai_axi128_dma` line/condition/toggle/FSM/branch=`93.48/71.04/36.69/53.57/86.92%`。同 SHA `ai_smoke` 通过。残余 RTL code-bin disposition、全 V3 fault/abort/reset 与 fairness closure、A10/V5 总体验收仍开放。详见 [2026-10-18 exact-main run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-dma-block-uvmurg-replay-at-3310d3d)。 |
| V3-DMA-02 | AXI write abort 必须完成已接受 AW 对应的全部 W beats，并等待 B response 后才向软件报告 done/error；abort 后允许新命令恢复 | `dma_abort_write_test`：在 AW handshake 后由 driver 事件触发 abort；B response 延迟 8 cycles；随后提交 7-word recovery read | responder 检查一笔已接受 burst 的 WLAST/B 完成、无 active/pending write response；driver 检查 `ERR_ABORT`；recovery scoreboard；DMA SVA + URG RTL line/condition/FSM/branch | 2026-10-16 dirty-worktree VCS 15-test regression 中该场景 **PASS**，accepted W/B 在 completion 前 drain，之后 clean recovery read 通过；UVM warning/error/fatal=`0/0/0`。RTL abort_pending line hit 1/1。No product RTL/SPEC/ABI change. Residual code bins、subsystem fault×abort×reset/fairness 与 fixed-SHA clean replay 仍开放。**场景通过；V3 未关闭** |
| V3-DMA-03 | 任一已接受 AXI read burst 返回 SLVERR 时，报告 `ERR_AXI_RD`、drain 所有已接受 burst、禁止将失败 read 数据写入 SPAD，并允许无复位恢复 | `dma_read_slverr_test`：先接受四个 read burst，向 newest-first 返回的 burst 注入单次 SLVERR；之后运行 7-word clean recovery read | 检查 4/4 accepted/completed bursts、无 pending responder reads、32 个目的 SPAD sentinel 保持不变、错误码与恢复 scoreboard；DMA SVA 与 URG RTL error assignment coverage | 2026-10-16 latest dirty-worktree VCS 15-test regression **15/15 PASS**，UVM warning/error/fatal=`0/0/0`。Fresh URG `/tmp/nmaforge_a10_dma_regress_20261016_spaderr/report/`；`dma_cmd_cg` 14/14 variables + 5/5 crosses，11 个 DMA DUT SVA attempted/success、0 failure/incomplete；DUT line/condition/toggle/FSM/branch=`93.48/71.04/37.11/53.57/86.92%`，RTL line 526 的 AXI read-error assignment hit 1/1。No product RTL/SPEC/ABI change. **该场景通过；V3 未关闭** |
| V3-DMA-04 | 已接受 AXI write burst 返回 BRESP `SLVERR` 时报告 `ERR_AXI_WR`；正确收尾 B/BID、不得挂起，并允许无复位恢复 | 新增 `dma_write_slverr_test`：单次 4-word store 注入 BRESP `SLVERR`，随后执行 7-word clean recovery read | responder 确认注入响应确为 `SLVERR`；检查 `ERR_AXI_WR`、恰好一笔 AW/W 与匹配 BID 完成、active/pending B 清空、recovery scoreboard；DMA SVA 和 URG | Focused VCS 与完整 15-test regression 均 PASS，UVM warning/error/fatal=`0/0/0`。Fresh URG `/tmp/nmaforge_a10_dma_regress_20261016_spaderr/report/`：RTL line 354 BRESP 条件两种结果均覆盖，line 356 `ERR_AXI_WR` assignment hit 1/1。无 product RTL/SPEC/ABI 修改；广泛 AXI error×abort/reset 与子系统并发场景仍开放。**该错误场景通过；V3 未关闭** |
| V3-DMA-05 | DMA 因 SPAD 请求保护/访问错误终止时，清除未提交读数据、排空已接受 AXI read burst、禁止部分目的写入并允许无复位恢复 | `dma_spad_error_drain_test`：建立 4 个已接受读 burst 后，在 newest-first 响应对应的 SPAD request 注入单次 `line_req_error`；随后执行 clean recovery load | checker 核实错误请求实际地址 `0x1260`、DMA `ERR_SPAD=4`、4/4 accepted/completed、32 个 sentinel 保持、无待处理响应且后续 load 成功；11 条 DMA SVA + URG | Focused rerun 与完整 DMA 15-test 回归 PASS，UVM warning/error/fatal=`0/0/0`；首次 focused 失败是 checker 对错误注入地址期望为 `0x1200`，已按 newest-first 地址序列更正为 `0x1260` 后通过。Fresh URG `/tmp/nmaforge_a10_dma_regress_20261016_spaderr/report/`：`ai_axi128_dma` line/condition/toggle/FSM/branch=`93.48/71.04/37.11/53.57/86.92%`。仅 testbench checker 修正，无产品 RTL/SPEC/ABI 改动；随机 SPAD-error×abort/reset 仍开放。**定向错误场景通过；V3 未关闭** |
| V3-DMA-06 | DMA read 在共享 subsystem reset 的两个事务阶段均可清空并恢复：四笔 AR 已接受但无 R beat；以及首个 R beat 已握手、下一 beat 被 backpressure 时 | `cd dv/subsystem/dma_spad/sim && make subsystem_regress SEEDS='12345 987654 20261016' COV_TAG=a10_reset_20261016 SIMV=simv_dma_spad_reset_20261016 URG_REPORT=/tmp/nmaforge_dma_spad_reset_urg_20261016` | 四笔 AR outstanding 检查；阶段二的 RVALID/RREADY stall；reset 时 busy/outstanding/responder queues 清零；释放后 4 周期 stale DMA/SPAD 检查；随后 32-word recovery load 与逐 word DDR oracle/readback | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`：3/3 seeds PASS，UVM warning/error/fatal=`0/0/0`；两阶段 reset coverage 均命中 3 次，merged `dma_reset_phase_cg` 2/2 bins=100%。URG assertions：31 total，29 success，0 failure/incomplete；2 无 attempt 项是 UVM RAL `do_read/do_write` internals。完整 DMA block 15/15 regression 也 PASS。无产品 RTL/SPEC/ABI 改动；这是共享 reset 下的 directed in-flight reset，不表示外部 DDR responder 独立保持运行；随机 reset timing 及 error×abort×reset 组合仍开放。**该边界通过；V3 未关闭** |
| V3-CUR-01 | 在当前工作树验证 DMA、CNM 和共享 SPAD fabric 的争用、错误、reset/recovery | `cd dv/subsystem/dma_spad/sim && make subsystem_regress COV_TAG=a10_20261016_v3 SEEDS='20261060 20261061 20261062' URG_REPORT=/tmp/nmaforge_a10_dma_spad_20261016_final/urg VCS=/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs URG=/opt/Synopsys/vcs/V-2023.12-SP1/bin/urg` | 当前 `ai_axi128_dma` + 4-lane CNM + protection + arbiter + registered SPAD response fabric；per-seed transaction scoreboards、K×M shape oracle、error/abort/reset sentinel/recovery checks、DMA/SPAD SVA、URG selected groups | 2026-10-16 seeds `20261060/61/62` all exit 0; each checks 192 scalar reads/responses and all 12 GEMV K×M shapes; UVM severity `0/0/0`, compile logs without VCS Warning-/Error-. Fresh URG `/tmp/nmaforge_a10_dma_spad_20261016_final/urg/`: 8/8 selected groups=100%; 31 assertions, 29 success, 0 failure/incomplete, 2 UVM RAL internal no-attempt. Whole-design code percentages include testbench/UVM and are not DUT-only. Long fairness, broad randomized error×abort×reset and full command/completion lifecycle remain open; this is dirty-worktree evidence. |
| V3-DMA-COMPAT-01 | DMA UVM command driver / AXI responder 更新后仍能兼容真实 DMA–SPAD/CNM 集成路径；重点确认错误/abort drain 与恢复 | DMA 14-test regression 后，在 `dv/subsystem/dma_spad/sim` 对 seeds `20261060/20261061/20261062` 进行 3-seed compatibility recheck；精确运行命令与 URG 工件见 [2026-10-16 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md) | 真实 DMA/SPAD/CNM fabric、transaction scoreboards、GEMV K×M oracle、SLVERR/abort drain 与 no-reset recovery checks、DMA/SPAD SVA | 三个 seeds 均到达 `TEST_DONE`，UVM warning/error/fatal=`0/0/0`；每 seed 覆盖 192 scalar reads/responses 与 12/12 GEMV K×M shapes，并含 FP/DMA contention、DMA SLVERR 4/4 drain、abort/recovery。Fresh URG `/tmp/nmaforge_a10_dma_spad_post_dma14_20261016/urg_merged/`：8/8 selected groups=100%，31 assertions 中 29 success、0 failure/incomplete、2 个 UVM RAL internals without attempts。该条保留为 14-test 更新后的历史兼容快照。 |
| V3-DMA-COMPAT-02 | DMA 15-test UVM agent/responder 更新（含 SPAD request-error drain）后兼容真实 DMA–SPAD/CNM fabric | 15-test DMA 回归后，对 seeds `20261060/20261061/20261062` 重跑 `dv/subsystem/dma_spad/sim`；精确命令见 [2026-10-16 run record](../archive/verification_history/A10_DV_RUN_2026-10-16.md) | 真实 DMA/SPAD/CNM fabric、GEMV K×M oracle、SLVERR/abort drain/recovery、DMA/SPAD assertions 与 URG | 三 seed 均到达 `TEST_DONE`，UVM warning/error/fatal=`0/0/0`；每 seed 检查 192 scalar reads/responses、12/12 GEMV K×M shapes、FP/DMA contention、DMA SLVERR drain 和 abort/recovery。URG `/tmp/nmaforge_a10_dma_spad_post_dma15_20261016/urg_merged/`：8/8 selected functional groups 100%，31 assertions 中 29 success、0 failure/incomplete，2 个 UVM RAL internal no-attempt。仅为有界兼容性复跑；长时 fairness、广泛 error×abort×reset 与 fixed-SHA clean replay 仍开放。 |
| V3-SPAD-01 | 多客户端争用时控制流优先、数据面 round-robin、无丢失/重复/饥饿 | `make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10fp16dma SEEDS='12345 987654 20261014' URG_REPORT=/tmp/nmaforge_a10fp16dma_urg`；另有 `ai_spad_arb_run` directed test | 真实 `ai_accel_memory_fabric`（arbiter + scratchpad）、192 个 scalar reads 与 BF16/FP16 真实 core 请求的 UVM monitor、AXI DMA scoreboard、one-hot grant/response-owner/descriptor-completion priority SVA 与 functional coverage | 三 seed 均为 192/192 scalar responses、每 seed 8 笔 DMA transfer 匹配；BF16 与 FP16 K=64 分别与 DMA load 并发，每格式均 64/64 accepted reads/responses、1 次 result write、peak outstanding=2、FP/DMA contended grants=`5/6`。core result 和 scratchpad host readback 均为 `0x43000000`；UVM warning/error/fatal=0。fresh URG merge 的 DMA command 与 arbiter selected functional covergroups 均为 100%；仅代表这两个 selected functional groups，不代表 RTL code/assertion coverage 或完整 subsystem signoff。completion priority probe 仍是 fabric-port probe；FP 直接启动，不经过 CMDQ/`ai_completion_writer`。并发错误/abort 和系统性 fairness 仍开放。**真实 BF16/FP16 与 DMA 有界并发通过；V3 总体仍部分完成** |
| V3-SPAD-02 | 三个持续请求的数据面客户端 round-robin starvation bound，覆盖不同 scheduler request form | `cd dv/subsystem/top_smoke/sim && make ai_spad_arb_run`、`make ai_spad_arb_cov`；之后 `make ai_smoke` 和 20-case `ai_run`；`make -C dv/block/spad_arbiter/formal decode-invariants` | 30-cycle directed check、seeded 300-cycle check、10,000-cycle continuous contention；xorshift seed `0xA10D2026` 在 accepted grant 后轮换 core scalar/line、banked/CNM、DMA scalar/line；12 个合法单请求序列触达不同 RR cursor 的 data-plane fallback；descriptor/completion priority、response ownership/alignment、protection-error response；URG raw coverage + simulation SVA/cover + VC Formal decode invariants | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`，模拟源 `a1e87d9652ae84ed98ffcfcacc1a396064544f3b`：10k fairness PASS，grants core/banked/DMA=`3334/3334/3334`、max wait=`2/2/2`；6 种 request form、CNM/DMA contention=`6/6`、12/12 fallback cases、descriptor/completion priority、response alignment PASS。Raw line/condition/branch/toggle=`100.00/86.89/100.00/10.73%`；两条 simulation assertions 各尝试 10,097 次、0 failure/incomplete/unattempted，descriptor/completion covers=`2/1`。formal 源提交 `d0ae9b5907ae7465a4462340511e868e8b1f1218`：VC Formal `V-2023.12-SP2` setup clean，8/8 assertions proven/non-vacuous、4/4 covers reached，无 request-protocol assumptions；形式证明 disposition URG 中全部八个 residual condition tuples，但 raw percentage 仍为 86.89%，未伪造 hit/waiver。`d0ae9b5` 上 top `ai_smoke` 和 20-case `ai_run` PASS。Arbiter 无 downstream `spad_ready`，不声称 response back-pressure 或端到端公平性；未改产品 RTL/SPEC/ABI；V3/A10/V5 仍开放。详见 [latest run record](../archive/verification_history/A10_DV_RUN_2026-10-19_SPAD_ARB_PRIORITY.md)。**scheduler admission 与 arbiter residual 条件 disposition 已验证；V3 系统级闭环仍开放** |
| V3-SPAD-03 | 精确验证四个 SPAD protection region 的地址包含关系、权限、兼容模式和地址溢出 | `cd dv/block/spad_protection/sim && make verify VCS='vcs -licwait 1'`；follow-up `make -C dv/subsystem/top_smoke/sim ai_smoke` | `tb_ai_spad_protection` 与独立参考函数；25 个定向边界/权限用例 + seed `20261016` 的 512 个确定性差分向量；URG line/condition/toggle/branch | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`，首次 URG 因 compile 没指定 coverage DB 而未加载 design，该错误已修 Makefile 并由 `urg.log` 门禁防回归；最终 run `runs/spad_protection/a10_spad_protection_20261016_231232/` PASS：25/25 directed、512/512 random、allow/deny=`302/235`。DUT instance `ai_spad_protection` line/condition/toggle/branch=`100.00/100.00/93.65/100.00%`；compile log 无 VCS Warning-/Error-，URG 正常载入 design；top `ai_smoke` PASS。仅验证组合 block 的 allow/deny 契约，不代替真实 fabric 错误退休、保护寄存器 AXI-Lite/UVM 验证、V3 全面并发或 A10 closure。 |
| V3-ERR-01 | parity/protection/AXI 错误、abort drain 后恢复且响应归属正确 | DMA expected-error/abort tests；`make -C dv/subsystem/top_smoke/sim ai_dma_error_stress AI_SEED=<seed>` | DMA scoreboard、AXI BFM response/error checks、post-error AXI idle/drain checks | 2026-10-14：发现 AXI RRESP error 原先直接进入 `ST_ERROR`，使已接受 burst 的后续 R beats 不再被接收；改为停止新 AR、丢弃未提交读槽并经 `ST_ABORT_READ` 收完所有已接受 burst 的 RLAST。顶层 BFM 对 16-word/4-beat 读写各随机选择错误 beat，seeds `314159/987654/20261014` 均通过，每 seed 8 read + 8 write SLVERR，检查错误码与 AXI/模型排空。普通 DMA UVM 11/11、top smoke 也通过。多笔 outstanding 同时出错、AXI error 与 compute/SPAD 多客户端并发、随机 subsystem UVM 仍开放；**部分** |
| V3-ERR-02 | FP active 时 DMA read SLVERR 能 drain、抑制错误数据提交并恢复 | `make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10errfpfix SEEDS='12345 987654 20261014' URG_REPORT=/tmp/nmaforge_a10errfpfix_urg`；每 seed 分别运行 BF16 与 FP16 场景 | 测试 responder 对 `0xF060` beat 注入单次 SLVERR，并在已接受 4 笔 AR 后延迟响应；检查 FP/DMA 错误重叠、4/4 accepted/drained、无 DMA SPAD 写、DMA idle、FP 结果及无复位恢复传输 | 三 seed 均通过；每 seed BF16 和 FP16 错误场景均 drain 4/4 reads、peak DMA outstanding=4、恰好接受一次注入错误，FP/DMA busy 与 error 重叠期间 FP 结果为 `0x43000000`，错误路径无 DMA SPAD write，随后 clean DMA transfer 成功；UVM warning/error/fatal=0。该 scenario 是固定地址/延迟的定向 SLVERR test，不覆盖随机故障位置、并发 abort、parity/protection、CNM 或全错误组合 coverage。**此场景通过；V3-ERR-01 总体仍部分完成** |
| V3-CON-01 | DMA 与 BF16/FP16 FP core 并发访问共享 SPAD 时结果正确并量化等待周期 | `ai_fp_dot_dma_benchmark`；`dv/subsystem/dma_spad` 的真实 BF16/FP16 RTL + DMA shared-fabric workload | FP 数值期望、SPAD 读写/响应计数、peak outstanding、双方 contended-grant 计数、DMA AXI/SPAD scoreboard | 2026-10-15 三 seed 直接启动真实 `ai_mixed_precision_dot_fp32_core`：BF16 与 FP16 各做固定 K=64 dot，并分别与 32-word DDR→SPAD DMA load 竞争 `ai_accel_memory_fabric`；每格式都核对 64/64 reads/responses、1 次写回、peak outstanding=2、FP/DMA contended grants=`5/6`，core result 与 SPAD host readback 均为 FP32 `128.0` (`0x43000000`)。既有 `ai_fp_dot_dma_benchmark` 24/24 BF16/FP16 点通过，并量化长 tile 下 MAC/job-cycle 和 AXI 等待；该 UVM 场景不经过 CMDQ/真实 completion writer，未覆盖并发保护/奇偶错误或 abort。**部分；真实 BF16/FP16 与 DMA datapath contention 已验证，错误与完整 lifecycle/coverage closure 仍开放** |
| V3-CON-02 | 真实 CNM 四 lane 与 DMA 并发访问共享 SPAD，响应归属/计算/写回正确 | abort/recovery：baseline 中记录的三 seed `a10cnmabortrecovery` run；shape：每 seed `make -C dv/subsystem/dma_spad/sim subsystem_run SEED=<seed> COV_TAG=a10cnmgemvshape VCS=/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs`；coverage：`make -C dv/subsystem/dma_spad/sim subsystem_coverage COV_TAG=a10cnmgemvshape SEEDS='12345 987654 20261014' URG=/opt/Synopsys/vcs/V-2023.12-SP1/bin/urg URG_REPORT=/tmp/nmaforge_a10cnmgemvshape_urg` | 真实 `ai_banked_cnm_core`、四个 bank-local PE/controller、`ai_accel_memory_fabric` 与 behavioral SPAD；seeded operand table、每 lane expected-word FIFO、dot4/reduction oracle、grant/response ownership/request-stability SVA、bounded-progress、abort-drain/recovery、K×M functional cross 与 host-readback checker | abort/recovery 三 seed全 PASS；CNM op `0x20`、K=8，在 DDR→SPAD load 与 SPAD→DDR store 中每 lane 均为 16/16 accepted reads/responses、1 次结果写回，seeded reduction=`0x00000028/0x00000003/0xffffffd9`；abort 后 `ERR_ABORT=3`、每 lane 2/2 drain、无结果写，随后无需 reset 的 clean task 通过。新 GEMV sweep 每 seed 运行 K={1,2,8,9}、M={2,3,4} 的全部 12 种组合（seed 随机化每个 K 内的 M 顺序）；每 case 检查结果、每 lane reads/responses=`2*K*M`、aggregate read issues=`8*K*M`、M 次 reduction/write 与逐行 host readback。三 seed每个 cross 均为 12/12，fresh URG merged cross 也是 12/12（100%）。最新三 seed UVM warning/error/fatal=`0/0/0`；URG 30 assertions 中 28 success、0 failure/incomplete，2 个未尝试项为 UVM RAL internal assertions；CNM request-stability SVA 为 14,640 attempts、18 real successes、0 failure/incomplete。K 计数完整 packed dot4 words；没有 byte-tail/lane-mask 能力声明。所有 CNM compute 场景由 subsystem test 直接启动，不经过 CMDQ/`ai_completion_writer`。reset 场景现单列为 `V3-CON-03`；随机 abort/error、并发 parity/protection 和长时 multi-client fairness 仍未闭合。**CNM shape 子集与既有并发/abort 证据通过；V3 仍开放** |

| V3-CON-03 | CNM read/response 在两个关键阶段复位后清除事务状态，并能释放复位后恢复完整计算 | 三 seed：`make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10cnmresetphase2 URG_REPORT=/tmp/nmaforge_a10_cnmresetphase2_urg`（默认 seeds `12345/987654/20261014`）；随后 `make -C dv/subsystem/top_smoke/sim ai_smoke` 与 `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` | real four-lane `ai_banked_cnm_core` + shared arbiter/SPAD；top-owned reset request/ack handshake；reset-phase covergroup；reset 中状态、post-release stale response/request/write、queue、sentinel 检查；重载 operands 后逐 lane oracle 与结果 readback | 三 seed 均在两窗口通过：① 每 lane 已接受读但 response 未返回；② 每 lane 16/16 reads/responses 已完成、CNM busy、`cnm_spad_valid=0` 且结果写接受数为 0。每次 reset 均检查状态清零、释放后 4 周期无 stale activity、response queues/lane counters 清空、sentinel `0xcafea8a8` 不变；随后 K=8/M=1 任务逐 lane 16/16 recovery、1 次结果写与独立 oracle/readback 匹配。UVM warning/error/fatal=`0/0/0`；merged URG `cnm_reset_phase_cg` 2/2 bins 均命中 3 次（100%）。`ai_smoke` 与 20-case seeded top regression 均 PASS。此为两个定向 reset checkpoint，不覆盖随机 reset timing、result write 正在进行时复位或与 parity/protection/error 组合。**定向 reset/recovery 已通过；V3 总体验收仍开放** |
| V3-CON-04 | CNM OOB source read 与 response protection tag 对齐；region 拒绝目的写时保留存储数据；错误后可无复位恢复 | 三 seed：`make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10cnmprot_matrix VCS=/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs URG=/opt/Synopsys/vcs/V-2023.12-SP1/bin/urg URG_REPORT=/tmp/nmaforge_a10cnmprot_matrix_urg`（Makefile 默认 seeds `12345/987654/20261014`）；随后 top `ai_smoke` 与 `ai_run AI_RANDOM_CASES=20 AI_SEED=12345` | 4 KiB SPAD profile 下分别将 A、B source 设为 OOB `0x1180`；第三场景设 region0 为 read/execute allow、write deny，对 in-range destination `0x2b0` 发起写；检查每 lane response/error tag、`ERR_PROTECTION=6`、目的 sentinel 未变及后续合法任务 oracle/readback recovery | 三 seed 均 PASS，A/B 读响应保护标记正确，region-denied destination write request 报 protection 且 sentinel 不变，随后 clean task 无 reset 恢复；每 seed UVM warning/error/fatal=0，A/B/destination permission functional bins=100%。fresh URG：31 assertions，29 success，0 failure/incomplete，2 个未尝试项为 UVM RAL internal；新增读响应保护 assertion 有 6 次成功采样；GEMV K×M functional cross 12/12。top smoke 与 20-case seeded top regression PASS。仅为定向保护场景，不关闭并发保护、parity/error 组合或 V3 总体验收。**该增量通过；V3 仍开放** |

| Req ID | 需求 | Stimulus / test | Checker / coverage | 当前证据与状态 |
|---|---|---|---|---|
| V3-ERR-03 | CNM 四 lane parity error 与 DMA/SPAD contention 下响应归属、错误退休、无效写抑制及无复位恢复 | `make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10cnmparity SEEDS='12345 987654 20261014' URG_REPORT=/tmp/nmaforge_a10cnmparity_urg VCS=/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs URG=/opt/Synopsys/vcs/V-2023.12-SP1/bin/urg`；再运行 `make -C dv/subsystem/top_smoke/sim ai_smoke` | 每 seed 对 lane 0..3 的 A operand 注入一位 parity fault；同时执行真实 32-word DDR→SPAD DMA load；per-lane expected-response queue/monitor、`ERR_PARITY` checker、accepted/response drain、result-write count、sentinel 与恢复后的 dot-product oracle/readback | 三 seed 共 12 个 lane scenarios PASS；每 seed 4/4 lane retired `ERR_PARITY=5`，读请求/响应完全排空、无结果写、sentinel 不变，parity restore + operand reload 后 clean CNM recovery 正确；UVM warning/error/fatal=`0/0/0`。每 seed及 merged URG 的 `cnm_parity_contention_cg` lane×DMA cross 均 4/4（100%），URG 报告 `/tmp/nmaforge_a10cnmparity_urg`。`ai_smoke` PASS。注入只通过 VCS behavioral RAM testbench backdoor，不代表 SRAM macro 物理故障注入。该 targeted scenario 不关闭 V3 overall。 |
| V3-ERR-04 | CNM 运算期间 DMA read SLVERR 可正确 drain、阻止失败读 SPAD 提交且不破坏 CNM 结果 | `make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10cnmerrphase3 VCS=vcs URG=urg URG_REPORT=/tmp/nmaforge_a10cnmerrphase3_urg`（默认 seeds `12345/987654/20261014`）；随后 `make -C dv/subsystem/top_smoke/sim ai_smoke` 与 `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` | 实际四-lane CNM 与 DMA 四笔 read outstanding；8-cycle responder delay 后在 newest-first 的首个 response beat（`0xF060`）注入一次 SLVERR；monitor CNM-busy/error overlap；核对 DMA accepted/completed=4/4、outstanding drain 到 0、无 DMA SPAD grant/write、CNM 四 lane 16/16 reads/responses、dot oracle/readback，随后无 reset clean DMA recovery | focused seed 与三 seed regression 均 PASS；每 seed UVM warning/error/fatal=`0/0/0`，CNM/DMA busy overlap 与 error overlap 均非零，DMA 4/4 drain、无失败读 SPAD 写、CNM result/readback 正确，后续 DMA load 无 reset 恢复。URG `/tmp/nmaforge_a10cnmerrphase3_urg` 的 `cnm_dma_error_overlap_cg` 两个 coverpoint 与 cross 均 100%。由于错误在 newest-first 的首个响应，错误前不期待 DMA SPAD grant；这是引擎活动/错误排空重叠，不是 arbiter contention。该定向位置/延迟不关闭 V3 overall。 |
| V3-ERR-05 | DMA read SLVERR 位于乱序响应流的不同位置时，保留此前合法 SPAD 提交、阻止失败/未提交数据写入，并与 CNM 争用安全共存 | focused：`make -C dv/subsystem/dma_spad/sim subsystem_run SEED=12345 COV_TAG=a10cnmerrpos4fix1 VCS=vcs`；三 seed：`make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10cnmerrpos4 VCS=vcs URG=urg URG_REPORT=/tmp/nmaforge_a10cnmerrpos4_urg`；随后 top `ai_smoke` 与 `ai_run AI_RANDOM_CASES=20 AI_SEED=12345` | 四-lane CNM K=8/M=1 与 4-read DMA 重叠；按 newest-first response 流依次在 0、1、2、3 个成功 burst 后注入 SLVERR。每个 case 对 32-word DMA destination 做 sentinel/数据逐 word readback，精确核对先前成功 burst 的保留范围与 word 数；检查 DMA accepted/completed 与 outstanding drain、真实 CNM/DMA contention、CNM oracle/readback 及后续无复位 DMA recovery | focused seed、三 seed、`ai_smoke`、20-case seeded top regression 均 PASS；每 seed UVM warning/error/fatal=`0/0/0`。四种故障位置分别保留 `0/8/16/24` 个合法 word；后三种场景在 CNM 请求期间分别观察到 `1/3/3` 次 DMA contention grants；每例 DMA 4/4 response drain、CNM 结果正确并可无 reset 恢复。merged URG `/tmp/nmaforge_a10cnmerrpos4_urg` 的 4 个 scenario bins 各命中 3 次，drain/overlap 与 scenario×drain cross 均 100%。响应位置与 delay 是定向 sweep，不代表随机 fault timing、error×abort/reset 组合或整个 V3/A10 closure。 |
| V3-CON-05 | CNM 正在计算时 DMA load 被 abort：验证已接受 AXI reads 完整 drain、取消目标写入、CNM 独立完成且 DMA 无复位恢复 | focused：`make subsystem_run SEED=12345 COV_TAG=a10cnmabort1 VCS=vcs`；三 seed/URG：`make subsystem_regress COV_TAG=a10cnmabort1 URG_REPORT=/tmp/nmaforge_a10cnmabort1_urg`（seeds `12345/987654/20261014`）；随后 top `make ai_smoke` 与 `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345` | 真实四-lane CNM K=8/M=1 与 32-word、4-outstanding DMA load 并发；abort 在首个 AXI response 前发出。检查 abort 与 CNM busy 重叠、4/4 accepted/completed response、outstanding=0、无 DMA SPAD write grant、32-word sentinel、CNM oracle/readback、abort 后无复位 clean DMA load；`cnm_dma_abort_overlap_cg` 覆盖 overlap/drain/no-commit/highwater | focused 与三 seed均 PASS，UVM warning/error/fatal=`0/0/0`；每 seed abort/CNM 重叠 1 cycle、DMA reads accepted/completed=4/4、highwater=4、DMA SPAD commits=0；32-word destination sentinel 不变，CNM 结果匹配，后续 DMA load 无复位恢复。URG `/tmp/nmaforge_a10cnmabort1_urg` 中 abort-overlap/drain/no-commit/four-outstanding bins 各命中 3 次（100%）。随后 top smoke 与 20-case seeded `ai_run` PASS。此为固定 abort 时刻/响应延迟的定向组合，不覆盖随机 abort/reset/error 全组合或 CMDQ/completion-writer CNM lifecycle；V3/A10 仍开放。 |
| V3-CON-06 | DMA 有四笔 AXI read outstanding 时，对真实 CNM 在 operand-read 未响应及结果写回前两个阶段施加共享 reset，并检查双方取消/复位后恢复 | Focused：`make subsystem_run SEED=20261016 COV_TAG=a10_dma_cnm_reset_phase_pair_20261016 SIMV=simv_a10_dma_cnm_reset_phase_pair COV_DIR=/tmp/nmaforge_a10_dma_cnm_reset_phase_pair_20261016/focus.vdb RUN_LOG=/tmp/nmaforge_a10_dma_cnm_reset_phase_pair_20261016/focus.log COMPILE_LOG=/tmp/nmaforge_a10_dma_cnm_reset_phase_pair_20261016/compile.log`；三 seed：`make subsystem_regress SEEDS='12345 987654 20261014' COV_TAG=a10_dma_cnm_reset_phase_pair_20261016 URG_REPORT=/tmp/nmaforge_a10_dma_cnm_reset_phase_pair_20261016/urg_merged`；随后 `make ai_smoke AI_RANDOM_CASES=4 AI_SEED=20261016` | 保持四笔 DMA read ID 未完成；一相位在 CNM 有已接受但未返回的 lane read 时 reset，另一相位在所有 operand reads/responses 返回、CNM busy 且结果写尚未接受时 reset。每 seed 随机化两相位执行顺序，并检查 DMA/CNM 状态清理、responder/monitor 队列、结果 sentinel、reset 后新 DMA 与 CNM oracle/readback；URG cross 为 DMA highwater×CNM reset phase | Focused seed 与三 seed均 PASS，所有每 seed两相位均观测到 `DMA_CNM_RESET_SETUP` 和恢复 marker，UVM warning/error/fatal=`0/0/0`。URG `/tmp/nmaforge_a10_dma_cnm_reset_phase_pair_20261016/urg_merged`：两个相位各命中 3 次；`four_reads_outstanding × accepted_read_outstanding`=3，`four_reads_outstanding × all_reads_returned_prewrite`=3。Top `ai_smoke` exit 0、`TEST PASS`。为容纳每 seed 两次完整 reset/recovery，将该 subsystem TB watchdog 从 100 µs 提至 150 µs；无 product RTL/SPEC/ABI 修改。该证据只闭合这两个定向 checkpoint，不代表随机复位时刻或完整 fault×abort×reset closure；V3/A10 仍开放。 |

> **URG assertion disposition：** 10-seed report 的 2 项 unattempted assertions 分别是 `uvm_pkg::uvm_reg_map::do_read` 与 `uvm_pkg::uvm_reg_map::do_write`（UVM library）；本轮没有把它们算作 DUT assertion closure。

| V3-CUR-02 | 对真实 DMA–SPAD–CNM 共享 fabric 的已建模争用、错误与恢复场景做扩展 seed replay | `cd dv/subsystem/dma_spad/sim && make subsystem_regress COV_TAG=a10_current_10seed_20261016 SEEDS='20261401 20261402 20261403 20261404 20261405 20261406 20261407 20261408 20261409 20261410' URG_REPORT=/tmp/nmaforge_a10_dma_spad_full10_20261016/urg` | 最新当前 dirty worktree：10/10 `TEST_DONE`，每 seed UVM warning/error/fatal=0，10 logs/VDBs；8/8 modeled functional groups=100%，31 assertions 中 29 success、0 failure/incomplete、2 no-attempt。覆盖用于增加重复运行证据，不替代 long-fairness、全 fault×abort×reset、DUT-only residual coverage review 或 clean frozen-SHA replay。 |
| V3-CON-07 | 真实四-lane CNM 计算与 DMA store 在共享 SPAD 争用下并发；DMA 在 AW 握手后 abort 时 drain 已接受写事务且无复位恢复 | focused：`make subsystem_run SEED=20261077 COV_TAG=a10_write_abort_focus SIMV=simv_a10_write_abort_focus VCS='/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs -licwait 1'`；三 seed：`make subsystem_regress COV_TAG=a10_write_abort SEEDS='12345 987654 20261016' SIMV=simv_a10_write_abort URG_REPORT=/tmp/nmaforge_a10_dma_write_abort_20261016/urg_merged VCS='/opt/Synopsys/vcs/V-2023.12-SP1/bin/vcs -licwait 1' URG=/opt/Synopsys/vcs/V-2023.12-SP1/bin/urg`；随后 `cd dv/subsystem/top_smoke/sim && make ai_smoke` | 启动真实 CNM `0x20`，等待其首个 SPAD request 后启动 32-word DMA store；DMA driver 在首个 AW 接受后 abort，UVM sequence 检查 `ERR_ABORT=5`；B response 延迟 64 cycles。检查 AW/B accepted/completed 恰为 1/1、B queue/active write/DMA busy 清空，CNM 在共享 arbiter 竞争中 oracle/readback 正确，之后无需 reset 的 DMA load 成功；`cnm_dma_write_abort_cg` 覆盖 CNM-overlap×B-drain 与 B-drain×single-burst | Rocky Linux 8.10 / VCS、URG `V-2023.12-SP1_Full64`：focused 与三 seed 均 PASS，三份 run log 都有 setup/pass/recovery/`TEST_DONE`，UVM warning/error/fatal=`0/0/0`；每 seed overlap=20 cycles、CNM contested grant=1，均 drain 唯一 B response 并完成 clean-load recovery。merged URG `/tmp/nmaforge_a10_dma_write_abort_20261016/urg_merged` 两个 selected crosses 均 1/1（100%）；随后 `ai_smoke` exit 0 / `TEST PASS`。只增加 subsystem testbench/coverage；DMA store abort 时刻、响应 delay 均为 directed 设置，不关闭随机 write-abort、故障×abort×reset、完整 CMDQ/completion lifecycle 或 V3/A10 总体验收。 |

| V3-CUR-05 | 扩展当前已建模 DMA–SPAD–CNM contention/error/abort/reset/recovery 场景的 seed 重复，并复核 selected functional coverage 与 assertions | `make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10_v3_current_20261017 SEEDS='20261030 20261031 20261032 20261033 20261034 20261035 20261036 20261037 20261038 20261039' URG_REPORT=/tmp/nmaforge_a10_v3_current_20261017/urg VCS='vcs -licwait 1' URG=urg`; then `make -C dv/subsystem/top_smoke/sim ai_smoke` | Per-seed scoreboard, expected-error/abort/reset recovery checkers, `TEST_DONE` and UVM severity gates; merged URG selected covergroups and DMA/SPAD assertions | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`: 10/10 seeds PASS, all severity=`0/0/0`; every seed reached the 12/12 GEMV K×M shape coverage cross. Aggregate marker counts include 100 CNM lane-result checks, 50 DMA-error cases and 50 parity cases; CNM/DMA overlap grants are reported per operation and include zero-overlap observations. URG has 13 selected covergroups, aggregate group score 100%. Assertions 31 total: 29 success, 0 failure/incomplete; the 2 no-attempt entries are UVM `uvm_reg_map::do_read`/`do_write` internals, classified as framework-only and not counted as passes. Top `ai_smoke` PASS. Dirty-worktree evidence; no product RTL/SPEC/ABI change in this run. This closes only the repeated modeled scenario slice; additional long-duration/downstream-backpressure fairness, broad randomized fault×abort×reset, DUT-only residual coverage and V3/A10 closure remain OPEN. The separate V3-SPAD-02 300-cycle admission-bound test reports max wait=2. Exact logs/URG path are in the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md). |

> **V3-CUR-05 latest row update (2026-10-17):** The prior `20261030..39` / `a10_v3_current_20261017` entry above is superseded by the independent fresh rerun `20261040..49` / `a10_v3_refresh_20261017` (old logs are retained in the historical run record). Command: `make -C dv/subsystem/dma_spad/sim subsystem_regress COV_TAG=a10_v3_refresh_20261017 SEEDS='20261040 ... 20261049' URG_REPORT=/tmp/nmaforge_a10_v3_refresh_20261017/urg VCS='vcs -licwait 1' URG=urg`. Measured: 13 groups; 31 assertions, 29 success/0 failure/0 incomplete/2 UVM RAL no-attempt; 10/10 severity=`0/0/0` and `TEST_DONE` pass; per-seed GEMV K×M and parity lane×DMA cross=100%. Markers: DMA=100, GEMV=130, parity=50, DMA-error/recovery=50, DMA abort/write-abort/recovery=20 each, protection=20, reset-recovery=30, writeback=20. A non-fatal `make` clock-skew warning occurred, so this is not build-warning-free. Long-duration downstream backpressure fairness, randomized fault×abort×reset, DUT-only residual closure, and frozen-SHA replay remain open.

> **V3-CUR-05 AW-stability assertion addendum (2026-10-17):** Follow-up subsystem replay `/tmp/nmaforge_a10_v3_aw_stall_subsystem_20261017c` ran seeds `20261110..20261119` after giving the existing DMA SVA properties explicit labels and adding four cycles of real responder-controlled AW backpressure outside the CNM contention window. All 10 seeds passed with UVM warning/error/fatal=`0/0/0`; the AW payload stability property has 50 real successes and zero failures. URG has 31 assertions: 29 successes, 0 failures/incomplete, and two framework-only UVM RAL `do_read`/`do_write` no-attempts. All 13 selected functional groups are 100%; `ai_smoke` also passes. This supersedes the prior unresolved anonymous DMA property for the new replay only; it does not retroactively relabel older URG databases. V3 remains OPEN for long/downstream-backpressure fairness, broader fault×abort×reset combinations, DUT-only residual code coverage, and complete queue/completion lifecycle. Exact result and the testbench-race debug trail are in [A10_DV_RUN_2026-10-17_REFRESH.md](../archive/verification_history/A10_DV_RUN_2026-10-17_REFRESH.md).

#### V3-CUR-06 — Exact pushed-main DMA–SPAD–CNM and RREADY replay (`575f1ae`)

| Item | Evidence |
|---|---|
| Commit / tools | GitHub `main` `575f1ae55d4b474ec95baf0a9a2bb78eaf76ae34`; Rocky Linux 8.10; VCS/URG `V-2023.12-SP1_Full64`. |
| Subsystem seeds | `12345`, `987654`, `20261014`; each `TEST_DONE`, 9 `SPAD_CNM_DMA_PASS` checks, UVM warning/error/fatal=`0/0/0`. |
| Downstream AXI back-pressure | Focused `RREADY` holds of 16/64/300 cycles; all three passed payload-stability, DMA-drain and 32-word SPAD scoreboard checks; UVM severity=`0/0/0`. |
| Selected merged coverage | Six VDBs merged by URG; all 14 modeled functional groups at 100%. Of 31 assertions, 29 successful, 0 failed/incomplete, and 2 UVM RAL internal no-attempts (`do_read`/`do_write`). |
| Top-level regression | Detached exact-SHA `make ai_smoke AI_RANDOM_CASES=4 AI_SEED=12345` printed `TEST PASS`; logs at `/tmp/nmaforge_a10_current575f1ae_top_smoke_20261018_evidence/`. |
| Limits | No RTL/SPEC/ABI change. This does not close long arbiter fairness, general fault×abort×reset, DUT-only residual code coverage, complete queue/completion lifecycle, or V3/A10/V5. Detailed commands and local URG/log locations: [exact-main run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-pushed-main-v3-dmaspadcnm-and-rready-replay-at-575f1ae). |

### V3-DMA-07 — Burst-planner boundary and partial-beat tail

**Requirement:** A read starting one 128-bit beat before a 4-KiB boundary
must split into legal AXI bursts; 1/2/3-word stores must assert only the
corresponding low byte strobes and retire all responses.

**Tests/checkers:** `dma_4k_edge_load_test` monitors accepted AR address/LEN/SIZE
and scoreboard data for a 12-word load from `0x1ff0`; `dma_short_tail_store_test`
monitors WSTRB for 1/2/3-word stores and checks B drain plus scoreboard data.

**Evidence/status:** Both new directed tests were included in the full DMA UVM
regression (19/19); URG merge and top `ai_smoke` were also replayed at exact
pushed `main` SHA `264230a75bd5d4cba97b88dc592290e0f8892ef5`; all per-test UVM
warning/error/fatal=`0/0/0`. The exact AXI split was `0x1ff0/LEN0` then
`0x2000/LEN1`; masks were `000f/00ff/0fff`. The random DMA test scored 20/20
transfers; URG `dma_cmd_cg` variables/crosses were 100%, and all 11 named DMA
DUT SVA properties had real successes with no failures/incomplete. This is a
directed slice only, not complete DMA coverage or V3/A10/V5 closure. See the
[exact-main run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-main-dma-planner-edge-replay-at-264230a).

### V3 exact-main replay addendum (`4c4738a`, 2026-10-18)

The existing DMA–SPAD–CNM 10-seed interaction campaign was rerun at exact
pushed `main` SHA `4c4738a6240f9ebb3b6b2d6705c2232ce4414ef9`. All ten seeds
completed with UVM warning/error/fatal=`0/0/0`; URG reported 14 groups, 29/31
assertions successful with 0 failures/incomplete (two UVM RAL no-attempts),
and the selected GEMV-shape, parity-contention, arbiter, reset-phase, and
error-overlap groups were 100%. Top `ai_smoke` passed. This exact-SHA replay
improves reproducibility only; the V3 row above remains open for broader
fairness, fault×abort×reset, and full coverage disposition. See the
[run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-main-v3-dma-spad-cnm-10-seed-replay-at-4c4738a).

### V3-CUR-04 exact-main reset-timing coverage follow-up (2026-10-18)

At pushed `main` baseline `ae925bd0ab497f278cdef2c5431438b3a1c08a50`, the
focused run plus 20 randomized seeds passed with zero UVM warning/error/fatal.
Random reset delays covered 1/2/3 cycles but did not hit same-cycle reset.
The testbench-only `+SPAD_PARITY_ABORT_RESET_DELAY=0..3` override preserves
the existing 0..3 random behavior by default and enables deterministic replay
of that bin. Directed seed `20261111` forced zero cycles and passed. Merging
the 21 focused/random VDBs with this directed VDB yielded 4/4 variables and
2/2 crosses in `cnm_parity_abort_reset_cg`; `cp_reset_timing` and
`fault_abort_reset_x_timing` were each 2/2 (100%). URG assertions were 29/31
success, zero failure/incomplete, with two unattempted UVM RAL internals.
`ai_smoke` passed.

This closes only the bounded parity-error × DMA abort-drain × shared-reset
timing slice. Broad random fault×abort×reset combinations, V3 fairness,
DUT-only residual coverage, and A10/V5 acceptance remain open. Exact commands,
seed histogram, and report path are in the [2026-10-18 run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-main-v3-parityabortreset-timing-coverage-addendum-ae925bd).

### V3-CUR-07 exact-SHA parity/abort/reset replay at `c500b3d` (2026-10-19)

At exact pushed `main` SHA `c500b3daba529d3123ffe250644f3297ae8c16f3`, a detached
clean-worktree replay ran 20 randomized seeds plus four deterministic reset
cutpoints (`SPAD_PARITY_ABORT_RESET_DELAY=0..3`). All 24 logs reached the
scenario pass and test-done markers with UVM warning/error/fatal=`0/0/0`.
Merged URG reports `cnm_parity_abort_reset_cg` at 4/4 variables and 2/2
crosses; 31 assertions had 29 successes, 0 failures/incomplete, and two
unattempted UVM RAL internals. Top `ai_smoke` passed. This closes only the
modeled CNM parity-error during DMA abort-drain followed by shared-reset
timing slice; broader fault/abort/reset combinations, DUT-only residual
coverage, and full V3/A10/V5 remain open. Exact commands and local artifact
paths are in the [run record](../archive/verification_history/A10_DV_RUN_2026-10-19_V3_FAULT_ABORT_RESET.md).

### V3-CUR-08 exact-SHA DMA-SPAD-CNM clean replay (`7271c54`, 2026-10-19)

At pushed SHA `7271c548d7ba30457c0b1ce2e11de88358cc54c2`, a detached clean
worktree passed the full DMA-SPAD-CNM subsystem test on 10 seeds, the 16/64/300
cycle DMA RREADY stress profiles, and forced shared-reset delays 0/1/2/3. All
17 runtime logs reached their required pass markers with UVM
warning/error/fatal=`0/0/0`; the VCS compile log had no `Warning-`/`Error-`
diagnostics. Combined URG `dma_rready_stall_cg` was 4/4 variables and 3/3
crosses, and `cnm_parity_abort_reset_cg` was 4/4 variables and 2/2 crosses.
Assertions: 29 successes, 0 failures/incomplete, and 2 unattempted UVM RAL
internals. Top `ai_smoke` printed `TEST PASS`; the detached worktree remained
semantically clean. This closes selected, reproducible subsystem scenarios,
not broad scheduler fairness, all fault/abort/reset combinations, DUT-only
residual code coverage, V3 overall, or A10/V5. See the [exact-SHA run record](../archive/verification_history/A10_DV_RUN_2026-10-19_V3_CLEAN_REPLAY.md).
The merged V3 URG database also reports raw module coverage separately from
functional groups: for example, `ai_spad_arbiter` is 80.73% line, 78.69%
condition, and 81.82% branch; six legal line/banked selection statements are
unhit in this subsystem-only merge. They are not waived or classified
unreachable. The standalone coverage-instrumented arbiter rerun is pending
because the current VCS invocation could not connect to its license server;
see the run record for the detailed raw-coverage audit.

## V4 — Top-Level AI Accelerator UVM

> **2026-10-20 current-source identity check:** The read-only comparison
> `git diff --name-status 5dd6ed4..63f1dbf -- rtl dv/uvm dv/subsystem/top_smoke/sim`
> found no changes. The 192-seed V4 run at `5dd6ed4` therefore uses the same
> product RTL and top-UVM inputs as the current design/verification source
> snapshot. This is source-identity evidence only, not a fresh simulation on
> current `main`; workload-specific DUT code coverage and broader V4/V5
> closure remain open.

> **2026-10-18 fresh current-main V4 random E2E replay:** At GitHub `main` SHA `0578dde3a72ad8f9f89ef5c6a870f83d76de24d7`, VCS/URG `V-2023.12-SP1_Full64` ran `make -C dv/uvm/sim uvm_mixed_precision_ddr_e2e_random_cov_regress MIXED_E2E_RANDOM_OUT=/tmp/nmaforge_a10_main0578dde_top_e2e_random_20261018`. All 192 seeds (`20261101..20261292`) passed: 192/192 E2E markers, zero nonzero UVM WARNING/ERROR/FATAL logs, `e2e_cg` and all four per-transaction AXI AR/AW/R-gap/W-gap groups at 100%, all 20 Makefile-gated functional points at 100%. URG assertions: 20 success, 0 failure/incomplete, 2 no-attempt UVM RAL `do_read`/`do_write`; all 3 AXI stall-to-accept covers matched. The 14 compute-activity properties are testbench monitors; five AXI master protocol properties are DUT-owned and each had real successes. Artifact and exact command are in [the 2026-10-18 current-main replay record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md). This closes the selected randomized V4 E2E slice at the cited commit only; broader V4 interaction coverage, DUT-only code coverage review, and V5 remain open.

> **2026-10-15 watchdog/abort 生命周期与 drain 增量：** top-level UVM 经 AXI-Lite `WATCHDOG=1` 和 `ABORT=1` 分别触发真实 FP16 CMDQ 命令，completion task ID=`0x0702/0x0703`、word1=`0x42/0x32`，目的哨兵分别保持 `0xface0702/0xface0703`，CPLQ tail 均只推进一次。软件 abort 检查确认 `dut.core_abort` 脉冲时有 1 笔 FP SPAD read outstanding，completion 前读计数 drain 到 0。Focused `uvm_mixed_precision_ddr_e2e`、`ai_smoke`、16-run URG sweep 与 192-seed random coverage campaign 全 PASS。最新 192-run URG `e2e_cg` 为 53/53 variable bins + 16/16 cross bins（100%），`cp_fp_watchdog_completion` 与 `cp_fp_abort_completion` 均为 1/1，报告 `/tmp/nmaforge_a10_abort_drain_random_20261015/urg_merged`；192/192 seed 均有两类生命周期 marker，UVM warning/error/fatal 均为 0。V4/V5 仍未关闭。

> 同轮兼容回归：`make -C dv/subsystem/top_smoke/sim ai_smoke` 与 `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` 均 PASS；这两项不替代 top UVM/全局 coverage closure。

> **2026-10-15 AXI read SLVERR 位置增量：** 顶层 UVM 将 DMA 错误场景扩展为 2-beat/8-word burst，分别在首拍与 RLAST 拍注入 SLVERR。首轮检查曾错误假设末拍错误会保留前四个 word；RTL 的 burst buffer 只在整笔 burst 收到 OKAY RLAST 后才 drain 到 SPAD，因此正确契约是任一 beat 出错都不提交该 burst 的任何 word。修正后 focused test、六 seed order/layout 回归、16-run mixed-FP/AXI-gap coverage sweep 与更新后的 192-seed random campaign 均 PASS；每次检查错误 code、RID/RLAST 与八个 sentinel，UVM warning/error/fatal=`0/0/0`。16-run URG `/tmp/nmaforge_a10_v4_errorpos_cov_check_20261015/urg_merged` 的两个位置 bin 各 16 次；最新 192-run URG `/tmp/nmaforge_a10_errorpos_random_20261015/urg_merged` 各命中 192 次。后者 `e2e_cg` 53/53 variables + 16/16 crosses、`dma_error_position_cg` 2/2（均 100%）。这只是指定两拍位置的 burst-atomicity 检查，不代表随机 fault/reset/abort 组合或 V4/V5 closure。

| Req ID | 需求 | Stimulus / test | Checker / coverage | 当前证据与状态 |
|---|---|---|---|---|
| V4-E2E-01 | DDR → DMA → SPAD → INT8/BF16/FP16 → SPAD → DMA → DDR | `make -C dv/uvm/sim uvm_mixed_precision_ddr_e2e_regress`；六个 seeds 通过 `MIXED_E2E_ORDER=0..5` 穷举 descriptor 顺序/layout；每次另做指定 AXI read SLVERR、top reset 和 reset 后 FP16 command | AXI4 passive scoreboard 核对 operand/result traffic 与指定 SLVERR/RID；sequence 核对 completion、SPAD/DDR、IRQ、非法 descriptor、DMA error 和 reset recovery | 当前工作树六次均 PASS，非零 `UVM_ERROR/FATAL` 计数为 0；日志 `/tmp/nmaforge_a10_mixed_e2e_order_regress_20261015.log`。行为级内存模型不代表 DDR PHY/板级；AXI error/reset 仍是有限 directed points。**这些切片通过；V4 未完成** |
| V4-E2E-02 | BF16/FP16 descriptor 长度组合与连续任务端到端结果正确 | 顶层 active AXI-Lite/AXI4 UVM agents；16-case coverage regression 扫过 FP16 K=1..4 × BF16 K=1..4 | 独立 golden model、DDR/SPAD scoreboard、completion/DDR 回写与 length-cross checks | 16/16 runs PASS，全部 K 组合命中；K=3 检查 odd tail，K=4 检查两个 packed words。该结果是 selected mixed-FP feature sweep，不替代广泛 descriptor/workload 随机。**该切片通过；V4 部分** |
| V4-ERR-01 | descriptor 错误、AXI 异常、reset、IRQ 与 completion 一致 | software command publisher + expected AXI RRESP SLVERR injection + top reset | passive AXI response scoreboard、DMA status/error code、SPAD sentinel、post-reset command/completion checks | 六 seed 均通过六类单字段非法 descriptor sweep；每 seed 对 DDR `0x1a90` 注入单次 SLVERR，检查 AXI RRESP/RID、DMA error status/code=`2`、SPAD destination sentinel unchanged；清除 sticky DONE/ERROR 后施加 top-level reset，检查版本/DMA/CMDQ/CPLQ reset values，再运行 bit-exact FP16 command并检查成功 completion。active-compute reset 另由 `V4-RST-01` 覆盖；单笔 outstanding read 的协调 reset 由 `V4-RST-02` 覆盖；AXI beat/BRESP 错误组合、更广 reset phase、广泛随机 descriptor 与 top functional coverage closure 仍开放。**定向切片通过；V4 未完成** |
| V4-ERR-02 | 两拍 AXI read burst 在首拍或末拍遇到 SLVERR 时，检查 RID/RLAST drain、`ERR_AXI_RD` 与 SPAD 不发生部分 burst 写入 | `cd dv/uvm/sim && make uvm_mixed_precision_ddr_e2e_regress`（六个 seeds）；`make uvm_mixed_precision_ddr_e2e_cov_regress MIXED_E2E_COV_OUT=/tmp/nmaforge_a10_v4_errorpos_cov_check_20261015`；`make uvm_mixed_precision_ddr_e2e_random_cov_regress MIXED_E2E_RANDOM_OUT=/tmp/nmaforge_a10_errorpos_random_20261015`（192 seeds） | 每个错误位置分别向独立 DDR 两拍 burst 注入 SLVERR；passive scoreboard 按 RID 追踪全部响应到 RLAST，要求每 burst 恰好一个 SLVERR、beat 数正确并采样 before-last/on-last coverage；sequence 检查 DMA error code=`ERR_AXI_RD` 且目标 8 个 word sentinel 全保持 | focused、六 seed、16-run 与更新后 192-seed regressions 均 PASS，UVM warning/error/fatal=`0/0/0`。16-run URG 的位置 bins 各命中 16 次；192-run URG `/tmp/nmaforge_a10_errorpos_random_20261015/urg_merged` 的 before-last/on-last 各命中 192 次，`e2e_cg` 53/53 variables + 16/16 crosses、错误位置 group 2/2（100%）。依据 RTL burst buffer 只在 OKAY RLAST 后进入 SPAD，任一 beat SLVERR 均取消整笔 burst；这是两拍指定故障位置，不代表随机 fault×reset/abort campaign，V4/V5 仍开放。 |
| V4-RST-01 | compute 运行中复位不可写出部分结果或留下迟到 completion；复位后新任务可正常完成 | 每个 mixed-E2E run 在 DMA error recovery 后提交独立 FP16 K=4 descriptor，轮询 `dut.fp_busy` 后立即拉低真实顶层 `aresetn`；释放后检查队列、目标哨兵、延迟 100 ns 后 CPLQ tail，再提交 FP16 recovery command | `MIXED_E2E_ACTIVE_RESET_PASS` marker；复位后 sentinel 仍为 `0xface0701`、`CPLQ_TAIL=0` 且 100 ns 内无迟到 completion；post-reset FP16 result/completion bit-exact；`cp_reset_inflight_compute` | VCS V-2023.12-SP1：focused AXI-stall run、16-run coverage sweep、192-seed random campaign 与 `ai_smoke` 均 PASS，UVM warning/error/fatal=0。最新 URG `e2e_cg` 100%，`cp_reset_inflight_compute` 1/1；报告 `/tmp/nmaforge_mixed_precision_e2e_random_20261015_addrwait2/urg_merged`。**compute-active reset 定向场景通过；并非 AXI/DMA outstanding transaction reset 覆盖** |
| V4-RST-02 | DMA read 已接受、R 尚未返回时 reset，确认传输不会写入 SPAD，复位后 DMA/AXI model 可恢复 | UVM 向专用 DDR probe 地址 `0x1aa0` 发起单字 DMA read；memory-model R gap 强制为 3，等待 AR 被接受、`RVALID=0` 且 DMA busy 后断言共享 `aresetn` | AXI monitor/scoreboard 必须观察 probe AR 且不能收到意外 R；sequence 检查 memory-model active/queue/RVALID 清零、DMA idle、DMA_STATUS 清零及 SPAD sentinel 不变；`cp_reset_inflight_dma` | Focused AXI-stall run、六种 order/layout regression、16-run coverage sweep 与 192-seed random campaign 全 PASS，UVM warning/error/fatal=0。最新 URG `e2e_cg` 100%；`cp_reset_inflight_dma` 1/1；随机报告 `/tmp/nmaforge_mixed_precision_e2e_random_20261015_addrwait2/urg_merged`，campaign 192/192 logs。**边界：此行验证 DUT 与 DDR model 的协调式系统 reset；idle-AXI 边界的 accelerator-only reset 见 V4-RST-03，AXI transaction 在途时保持外部 DDR responder 的行为仍未定义/验证。** |
| V4-RST-03 | 计算执行中只复位 accelerator，外部 DDR responder 保持运行；确认复位恢复后 DDR 数据仍可由 DMA 读取 | 每个 seeded E2E 在观测 `fp_busy` 后、FP16 K=4 正常退休前请求 accelerator-only reset；复位前检查 DMA busy、AXI AR/AW/WVALID、DDR active/queued read、RVALID、active write、BVALID 均为 0；不拉低 `ddr_resetn` | 检查复位期间 DDR reset 仍释放；恢复后由实际 DMA 从 DDR `0x1ad0` 读取已初始化 `0xdada5511` 到 SPAD，再比较 readback；覆盖 `cp_independent_ddr_reset` | 192/192 seed PASS，独立 reset-bin 192 hits；更新后 URG `e2e_cg` 54/54 variables + 16/16 crosses，路径 `/tmp/nmaforge_a10_20261016_e2e_independent_reset_final/urg_merged`；UVM severity 0/0/0。只覆盖总线 idle 边界上的 accelerator-only reset；AXI transaction 在途时不复位 DDR responder 的语义仍未定义/验证。**该定向边界通过，不代表 V4 closure** |
| V4-COV-01 | 对本 E2E vertical slice 的关键 top functional bins 建模、合并并审阅 | `make -C dv/uvm/sim uvm_mixed_precision_ddr_e2e_cov_regress MIXED_E2E_COV_OUT=/tmp/nmaforge_mixed_precision_e2e_cov_20261015_addrwait2`；16 个 mixed-FP runs，URG 合并 | `e2e_cg` 覆盖 FP16 K=1..4 × BF16 K=1..4、AXI read/WREADY gap=0..3、AR/AW address-ready periodic low-window 配置 0..3，以及 K=3 odd-tail、K=4 two-packed-word markers | 16/16 runs PASS，`e2e_cg` 100%；FP16×BF16 长度 cross 16/16，`cp_axi_ar_gap`、`cp_axi_aw_gap` 均 4/4。报告 `/tmp/nmaforge_mixed_precision_e2e_cov_20261015_addrwait2/urg_merged`。该周期性 backpressure 是 testbench memory model 的 READY-low 窗口，不代表产品 RTL 变化；**selected E2E feature group 通过，V4/V5 总体仍 OPEN** |
| V4-RAND-01 | 在 top mixed-precision DDR E2E 中以可重放 seed 随机化合法 descriptor 顺序、SPAD layout、K、操作数及有界 AXI 延迟/反压配置 | 2026-10-16 最新 dirty-worktree 复跑：`make uvm_mixed_precision_ddr_e2e_random_cov_regress MIXED_E2E_RANDOM_OUT=/tmp/nmaforge_a10_20261016_post_protection_192`；Rocky 8.10、VCS/URG `V-2023.12-SP1_Full64`，seeds `20261101..20261292` | 每次运行 queued INT8/BF16/FP16、invalid-descriptor validator、首拍/末拍 DMA RRESP SLVERR、idle-AXI compute-active accelerator-only reset（DDR responder 保持运行）、DMA response outstanding 时 coordinated reset、reset recovery、FP watchdog/abort；descriptor order/layout/K/operands seeded-random。AR/AW gap plusargs define per-run maximums; when transaction jitter is enabled, each new request draws its own bounded address stall and each R/W beat draws a bounded gap. | Makefile 退出 0；独立检查 192/192 logs 有 `MIXED_E2E_PASS` 与 independent-DDR-reset marker，非零 UVM severity=0、compile `Warning-`/`Error-`=0。URG `/tmp/nmaforge_a10_20261016_post_protection_192/urg_merged`：`e2e_cg` 54/54 variables + 16/16 crosses=100%，DMA error-position 2/2，reset/abort/watchdog bins 各命中；四个 per-transaction AXI gap groups 各 100%；assertions 22 total、20 success、0 failure/incomplete、2 no-attempt（UVM RAL）。raw total module-definition line/condition/FSM/branch/assert=`51.58/47.40/12.28/39.48/84.62%`，混合 DUT/TB/UVM、不是 DUT-only。结果来自 HEAD `1b4b61f` 的 dirty worktree，不是 frozen-SHA clean replay。独立 reset 未覆盖 AXI transaction 在途；更广 descriptor fields、残余覆盖分类和 V4/V5 closure 仍 OPEN。 |
| V4-AXI-01 | Top E2E 每笔 AXI 地址/响应/数据通道延迟与 back-pressure 可按 seed 随机并可覆盖审阅 | Focused `uvm_mixed_precision_ddr_e2e_axi_stalls`；16-run `uvm_mixed_precision_ddr_e2e_cov_regress`；192-seed `uvm_mixed_precision_ddr_e2e_random_cov_regress` | 独立 covergroup 采样 ARREADY/AWREADY 实际 stall cycles、每拍 R response gap 与 WREADY gap；既有 passive AXI scoreboard 检查事务完整性。reset probe 必须暂时退回固定 3-cycle R gap，再恢复 jitter | Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`：focused、16-run、192-run 均 PASS；192 URG `/tmp/nmaforge_mixed_precision_e2e_random_20261016_201443_806709499/urg_merged/` 中四个新增 covergroup 均 100%；每轮 UVM severity gate 通过。另 `ai_smoke`、20-case seeded `ai_run`、默认模式六顺序 E2E 与 DMA UVM 15/15 PASS。dirty worktree evidence，no product RTL/SPEC/ABI change。此项通过；AXI transaction 在途时的 accelerator-only reset、全 fault×abort×reset、global coverage disposition 与 V4/V5 overall closure 仍 OPEN。 |

> 交叉说明：V4-RAND-01 的旧路径 `/tmp/nmaforge_a10_20261016_e2e_independent_reset_final` 在 SVA enablement 之前运行，只能作为历史功能覆盖证据；其旧 URG 数字保持不变。旧 12-property SVA campaign `/tmp/nmaforge_a10_20261016_e2e_dut_sva_random` 也保留为历史；最终 SVA 证据由 `/tmp/nmaforge_a10_20261016_e2e_fp_sva_random` 取代，不能将新结果套用于旧 URG。

> **2026-10-16 current-worktree post-macro rerun (newest V4 evidence):** Re-ran the 16-case `uvm_mixed_precision_ddr_e2e_cov_regress` and 192-seed `uvm_mixed_precision_ddr_e2e_random_cov_regress` after adding the ABI-v7 external macro path. Artifacts: `/tmp/nmaforge_a10_e2e_post_macro_final_20261016/urg_merged` and `/tmp/nmaforge_a10_top_e2e_random_post_macro_20261016/urg_merged`; seeds `20261101..20261292`. Both targets and URG merges exited 0; 192/192 seeds, UVM warning/error/fatal zero, compile has no `Warning-`/`Error-`; selected `e2e_cg` and modeled bins are 100%, including six order/layout/invalid-descriptor bins, four banks, FP16/BF16 K=1..4, 16 K-pairs, AXI gap bins, SLVERR positions, reset/recovery, watchdog and abort. Latest random URG has 22 assertions: 20 success, 0 failure/incomplete, 2 no-attempt UVM RAL `do_read`/`do_write`; five DUT-owned AXI master assertions have real successes `1920/1012/576/383/1494`, and all three AR/AW/W stall-to-accept covers match `1012/383/1494`. Fourteen engine-activity properties are testbench monitors, not DUT SVA. Whole-design dashboard line/condition/FSM/branch/assertion/score=`51.58/47.40/12.28/39.48/84.62/47.07%` across DUT+TB+UVM (not DUT-only); the aggregate raw code coverage remains open for per-DUT disposition. The AR/AW maximum-gap caps are selected per run; with jitter enabled, actual address gaps are resampled per new request and R-response/WREADY gaps per beat. Clean frozen-SHA replay and global V4/V5 closure remain open. This newer artifact supplements the historical V4-RAND row and does not retroactively change its results.

| V4-MACRO-01 | ABI-v7 内部 macro parent 从 64-bit 外部 child-list 地址取回三个 child descriptor，经真实 top AXI/SPAD/compute 路径执行后只提交一次 aggregate completion | `cd dv/uvm/sim && make uvm_external_macro_ddr_e2e`；随后六 seed `make uvm_mixed_precision_ddr_e2e_regress MIXED_E2E_SEEDS='20261032 20261033 20261034 20261035 20261036 20261037'` 与 `cd dv/subsystem/top_smoke/sim && make ai_smoke` | AXI scoreboard 检查 full 64-bit AR address、ID=0、3 笔四拍 INCR fetch、12 个有序 R beat/RLAST；sequence 检查 3 个 child 结果与唯一 parent completion | VCS `V-2023.12-SP1_Full64`：新 test 及后续六 seed 均 UVM warning/error/fatal=`0/0/0`；新 test `MACRO_EXTERNAL_DDR_E2E_PASS`、`MACRO_AXI_DESC_FETCH_PASS`，三笔 fetch/12 beats/3 结果/1 completion；top `ai_smoke` `TEST PASS`。仅 top-UVM memory model 将 upper tag `1` alias 到 4096-word backing array，其它高 tag 仍拒绝；standalone DMA model 默认拒绝所有非零高 32 位。因此证明 DUT 64-bit address/routing/AXI/lifecycle，不证明 >4 GiB DDR 容量、PHY 或板级访问。**定向 slice 通过；V4/V5 仍 OPEN** |
| V4-RAND-02-CLEAN | 在冻结 RTL baseline 上完成 top-level mixed-precision DDR E2E 的 192 固定-seed clean replay 与 URG aggregate gate | `make -C dv/uvm/sim uvm_mixed_precision_ddr_e2e_random_cov_regress` 后续分片续跑；`bash tools/verify_a10_mixed_e2e_shards.sh <first-root> <continuation-root>` | 每 seed 校验 order/layout/K、invalid descriptor、AXI SLVERR、active/independent-DDR/DMA reset、recovery、AXI jitter 和 UVM severity；合并 compile + 192 seed VDB，检查 E2E/AXI groups 与 19 个功能点 | Detached SHA `43dbbbc498377d852667c4e3eb5880ecf4aaf8f7` / Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`：192/192 per-run gates PASS；E2E group、四个 per-transaction AXI groups、19/19 functional points=100%；22 assertions: 20 success、0 failure/incomplete、2 UVM RAL internal no-attempts；3/3 cover properties matched。Report `/tmp/nmaforge_clean43_v4_random_20261017/urg_merged/`. **该 randomized clean-SHA slice PASS；V4/A10 总体仍 OPEN** |
| V4-UVM-01 | UVM 环境可稳定运行并可重放 top tests | VCS compile；普通六次 `uvm_mixed_precision_ddr_e2e_regress`；16-case `uvm_mixed_precision_ddr_e2e_cov_regress`；192-seed random coverage；`ai_smoke`；20-case seeded `ai_run` | compile/severity gate、AXI4 monitor/scoreboard、SPAD/completion、compute/DMA reset 与 recovery checker、targeted URG | 普通六次 order/layout、16 次 mixed-FP K-combination/AXI gap + AR/AW address backpressure sweep、更新后的 192-seed mixed-reset random coverage、DMA 15/15 的当前工作树证据均 PASS；本轮 2026-10-17 dirty-worktree recheck 命令 `make -C dv/uvm/sim uvm_mixed_precision_ddr_e2e_random_cov_regress MIXED_E2E_RANDOM_OUT=/tmp/nmaforge_a10_top_e2e_random_192_20261017` exit 0，default seeds `20261101..20261292`，192/192 `[MIXED_E2E_PASS]`；URG `.../urg_merged` `e2e_cg`=100%，四个 per-transaction AXI AR/AW/R-gap/W-gap groups 均 100%，22 assertions: 20 success、0 failure/incomplete、2 UVM RAL no-attempt，3/3 cover properties matched。2026-10-17 新增 top DDR mixed-precision 六 seed replay：`make -C dv/uvm/sim uvm_mixed_precision_ddr_e2e_regress MIXED_E2E_SEEDS='20261080 20261081 20261082 20261083 20261084 20261085'` exit 0，六个 descriptor permutations、FP16/BF16 K=1..4、invalid descriptor、first/last-beat AXI SLVERR、active/independent-DDR/DMA reset、recovery、watchdog、abort 均覆盖；六份 log 的 UVM_WARNING/ERROR/FATAL=`0/0/0`。Compile/link/sim 与 target gates 通过；构建有非致命 WSL make clock-skew/future-mtime warning。Artifacts `/tmp/nmaforge_a10_top_e2e_6seed_20261018/`（目录 tag `20261018`）。本轮 top `ai_smoke` 和 `ai_run AI_RANDOM_CASES=20 AI_SEED=12345` 重新通过，均 `TEST PASS`。2026-10-17 fresh 16-seed coverage sweep: `make -C dv/uvm/sim uvm_mixed_precision_ddr_e2e_cov_regress MIXED_E2E_COV_OUT=/tmp/nmaforge_a10_top_e2e_cov_20261018 MIXED_E2E_COV_SEEDS='20261090 ... 20261105'` (inclusive exact range), Rocky Linux 8.10, VCS/URG `V-2023.12-SP1_Full64`, exit 0 with `MIXED_E2E_FUNCTIONAL_COVERAGE_PASS` and URG merge. Read-only audit: 16/16 logs have `MIXED_E2E_PASS`/`TEST_DONE`, UVM warning/error/fatal `0/0/0`; `e2e_cg` and per-transaction AR-stall/AW-stall/R-gap/W-gap groups 100%; descriptor order 6/6, SPAD layout 6/6, bank 4/4, invalid descriptor 6/6, FP16 K and BF16 K 4/4 each, AXI gap points 4/4 each, length pairs 16/16, and lifecycle/fault/reset points 1/1 each. URG assertions: 22 total, 20 successful, 0 failure/incomplete, 2 no-attempt UVM RAL internal `do_read`/`do_write`; AXI backpressure covers 3/3 matched. Artifact `/tmp/nmaforge_a10_top_e2e_cov_20261018/urg_merged` (output tag `20261018`). Dirty-worktree selected functional-coverage evidence only, not frozen-SHA replay or V4/V5/A10 closure. 广泛 descriptor/workload 随机、更多 outstanding/reset 组合与其他 top functional/code/assertion closure 未完成。**部分通过；V4 未完成** |

> **V4 192-seed 原始增量（active-compute reset 检查加入前，2026-10-15）：** 普通六次 order/layout/INT8/error-reset regression 全部 PASS；16-run mixed-FP campaign 覆盖 FP16 K=1..4 × BF16 K=1..4，并 sweep read/WREADY gap 0..3；另完成 192-seed `uvm_mixed_precision_ddr_e2e_random_cov_regress`。192 个 seeds `20261101..20261292` 不设置 order/layout/FP16 K/BF16 K override，由 seeded UVM 随机选择这些字段、operands 和 AXI memory-model read/ready gap 配置。每次均运行 queued INT8/BF16/FP16、validator invalid-descriptor、DMA RRESP SLVERR、top reset 与 post-reset FP16。192/192 日志 PASS 且 UVM_WARNING/ERROR/FATAL 均为 0；reset 前后均检查 AXI gap 配置 marker。该次 URG `e2e_cg` 为 41/41 variable bins、16/16 cross bins（100%），报告 `/tmp/nmaforge_mixed_precision_e2e_random_20261015_135727_654413659/urg_merged`；whole-design raw dashboard line 48.25%、condition 43.52%、FSM 9.09%、branch 36.39%、assertion 33.33%、score 40.56。该结果是历史报告，现行结果见下一条。

> **V4 active-compute reset 增量（2026-10-15）：** 对 FP16 K=4 命令在观测到 `dut.fp_busy=1` 后立即断言顶层 reset；释放后核对 `CPLQ_TAIL=0`、目标哨兵 `0xface0701` 未变化，延迟 100 ns 后仍无 completion，再验证新 FP16 command bit-exact 恢复。Focused AXI-stall run、16-run mixed-FP/AXI-gap sweep、192-seed campaign 均通过，所有 UVM warning/error/fatal=0。新增 `cp_reset_inflight_compute` 达到 1/1；该 reset 增量当时的 URG `e2e_cg` 为 42/42 variable bins、16/16 cross bins（100%），报告 `/tmp/nmaforge_mixed_precision_e2e_random_20261015_141427_961815941/urg_merged`，harness log `/tmp/nmaforge_a10_active_reset_random_20261015.log`。whole-design raw dashboard line 48.25%、condition 43.60%、FSM 9.48%、branch 36.39%、assertion 33.33%、score 40.64；top hierarchy line 52.65%、condition 44.74%、branch 40.02%。AXI gap 仍是每 run 固定配置；AXI address-channel backpressure、AXI/DMA outstanding 中 reset 及 V4/V5 overall closure 仍开放。

## V5 — Coverage & Regression Closure

> **2026-10-20 V4 DUT raw-code coverage disposition input:** A read-only audit
> of the exact-SHA `2b18b5f` merged V4 URG report now records per-module line,
> condition, FSM-transition, and branch counts. The mixed-dot core is at
> 91.16/64.50/70.00/76.79%; CP is 56.80/54.37/46.15/40.30%; DMA is
> 67.08/46.33/46.43/57.94%. SFU, matrix, CNN, and KV have very low raw counts
> because this workload does not exercise those compute modes; these remain
> undispositioned project-wide coverage items and are not waived. See the
> [V4 run-record audit](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN2B18B5F_V4_E2E.md#2026-10-20-read-only-dut-code-coverage-audit).

> **2026-10-20 V4 FP raw-condition detail:** A read-only preview of the exact
> `5dd6ed4` E2E URG module report shows this workload did not hit the FP core's
> busy-start combination (`state_r != ST_IDLE` with `start=1`), the individual
> zero-length / `src0` / `src1` / destination-alignment terms in the core
> configuration guard, or one `failure_active` / no-pending-error row outside
> `ST_RUN`. Cross-correlation against the exact-SHA `08f398e` focused FP block
> run is on identical core RTL: `busy_start_cg` reached 100%, the start/config
> guard outcomes are covered, and the raw line-219 condition report covers all
> four tuples, including `(state_r==ST_RUN, failure_active,
> pending_error_r==ERR_NONE)=(0,1,1)`, which is the E2E workload's missed row.
> These are therefore workload-specific E2E raw misses with separate focused-
> block evidence, not project-wide untested behavior. Other V1 raw coverage
> residuals remain governed by the V1 run record and formal invariant table.
> No unreachable classification, exclusion, or waiver is applied. See the
> [focused V1 run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#2026-10-18-exact-current-main-v1-fp-replay-at-08f398e).

> **2026-10-19 exact-SHA completion-word/tail mutation replay (`0490a7f`):**
> At pushed `main` SHA `0490a7f33534eada08870a36302e4fef200721ec`, the
> detached CP UVM baseline and restore runs passed (`ai_cp_test`, seed
> `20261019`, `scenario_bins=31/31`, UVM severity `0/0/0`). Changing the final
> completion word index from 3 to 2 was detected by the four-word handshake,
> tail-advance, word-3 scoreboard, and coverage checks (314 UVM errors).
> Compile logs were clean. Evidence and retained artifact paths are in the
> [run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN0490A7F_COMPLETION_TAIL_MUTATION.md).
> This is one checker-sensitivity replay, not V2/V5 closure.

> **2026-10-19 exact-SHA DMA accepted-write abort/drain mutation replay
> (`9a8fde0`):** The detached clean worktree baseline and restored
> `dma_spad_subsystem_test` seed `20261016` passed with UVM severity `0/0/0`.
> A one-line `ST_WRITE_DRAIN` guard mutant was killed by the checker reporting
> `accepted/completed=1/0 pending=1` and a missed drain-coverage bin (UVM
> `0/2/0`). Baseline/restored DMA RTL SHA-256 matched; exact commands and
> evidence are in the [run record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN9A8FDE0_DMA_WRITE_ABORT_MUTATION.md).
> This is one targeted sensitivity replay, not full V5 mutation closure.

> **2026-10-19 exact-SHA DMA RRESP mutation replay:** At source commit
> `7f346dd7cf75c97de660c8750f5d7833362fc25a`, `dma_read_slverr_test` seed
> `20261016` passed on the clean baseline and after restore; the comparator
> inversion mutant was detected by seven `SB_LOAD_MISSING` errors and UVM
> severity `0/9/0`. Baseline/post-restore severity was `0/0/0`; source
> SHA-256 matched after restore and the detached worktree was clean. This
> validates current checker sensitivity but does not recover the original bug
> artifact or fix SHA. See the [exact-SHA replay record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN7F346DD_RRESP_MUTATION.md).

> **2026-10-19 exact-SHA CNM prefetch mutation replay:** At source commit
> `200448cabf7801fdb1c858b4e3de1ee545a6d790`, `dma_spad_subsystem_test`
> seed `20261014` passed on baseline and post-restore with UVM severity
> `0/0/0`. The denied-prefetch fallback mutant caused two
> `ap_cnm_request_stable_when_stalled` assertion failures, followed by CNM
> timeout/drain/result errors and the testbench timeout at `150000000 ps`.
> VCS returned RC 0; the mutant is classified from explicit checker signatures,
> not process status. Source hash matched after restore; the detached worktree
> was clean. This is a fresh sensitivity replay, not recovery of the historical
> failing artifact/fix SHA. See the [exact-SHA replay record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN200448C_CNM_MUTATION.md).

> **2026-10-19 exact-SHA CNM protection-tag mutation replay:** At source
> commit `6d97d6511db78f3a177b72decb715505fdaadc7f`,
> `dma_spad_subsystem_test` seed `20261014` passed on baseline and post-restore
> with `SPAD_CNM_PROTECTION_PASS`, `TEST_DONE`, and UVM severity `0/0/0`.
> Replacing the registered protection response tag with the current
> combinational request caused 15 UVM checker errors: response-tag mismatches,
> OOB source status failures, and unauthorized protected writes/destination
> corruption. Mutant run completed UVM phases with `0/15/0`; the marker alone
> does not indicate pass. This is fresh sensitivity evidence, not the historical
> failing artifact/fix SHA. See the [exact-SHA replay record](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN6D97D65_CNM_PROTECTION_MUTATION.md).

> **2026-10-16 top-level AXI master SVA refresh:** A final 16-seed
> `uvm_mixed_precision_ddr_e2e_cov_regress` was rerun after adding five
> DUT-owned AXI master assertions and URG non-vacuity gates. The five AR/AW/W
> stability and 4 KiB assertions have real successes `82/37/123/160/48`, with
> zero failures/incomplete; AR/AW/W stall-to-accept covers hit `82/37/123`
> times. URG `/tmp/nmaforge_a10_top_axi_sva_norsb_gated_20261016/urg_merged`
> reports 22 assertions, 20 successful, 2 uncovered/no-attempt UVM RAL
> internals, zero failure/incomplete. R/B response payload checks are not
> DUT-owned in this master checker and were removed after confirming matching
> legal responses are accepted without back-pressure in the workload; this is
> not slave-side SVA closure. This supplements the 192-seed randomized E2E
> campaign; it does not replace it or close global V4/V5.

> **2026-10-16 CP coverage addenda:** newest CP-only URG is `/tmp/nmaforge_a10_cp_submit_guard_coverage_20261016/coverage/urg_merged/`: CP DUT line/condition/toggle/FSM/branch=`100.00/86.51/10.31/100.00/92.54%`, writer=`100.00/100.00/28.74/100.00/100.00%`; `cp_cg` is 49/49 variables + 10/10 crosses. The campaign passed 60/60 logs with 29/29 scenario bins, and the completion-abort assertion has 60 real successes with zero failures/incomplete. The earlier macro child-fetch-error marker remains independently documented at 18/18. Residual condition/toggle and broader fault interactions remain unreviewed, and this does not close V2 or global V5.

> 历史记录说明：V4/V5 段落中写“顶层 URG 只有 UVM assertions/没有 DUT SVA 证据”的旧运行均发生在 FP activity checker 接入前；最终 SVA 证据见 `/tmp/nmaforge_a10_20261016_e2e_fp_sva_random/urg_merged`，不得将新指标套用于旧 URG。

> **2026-10-16 targeted coverage refresh：** 在包含 FP watchdog、软件 abort-to-CMDQ/completion lifecycle 与 idle-AXI 边界 accelerator-only reset/DDR-live read recovery 的随机顶层场景上重跑 192 seeds；abort 时存在 SPAD read outstanding，completion 前 drain 完成。URG 报告 `/tmp/nmaforge_a10_20261016_e2e_independent_reset_final/urg_merged`，`e2e_cg` 54/54 variables + 16/16 crosses，独立 DDR-reset bin、DMA error-position bins、watchdog/abort completion bins 均每 seed 命中。顶层 URG 只有 UVM 内部 assertions，没有 DUT SVA 证据；Whole-design dashboard 43.05 分仍混合 DUT、TB 与 UVM。该 reset slice 不覆盖 AXI transaction 在途时保持 DDR responder 工作。这只更新所选 V4 E2E slice；全项目 P0 coverage 分类、代码/断言 coverage review、mutation 与固定提交的统一 replay 仍未完成。

| Req ID | 需求 | 方法 | Checker / acceptance | 当前状态 |
|---|---|---|---|---|
| V5-SEED-01 | 固定 seed regression、URG merge、覆盖报告可复现 | FP block 三 seed + URG；DMA/Control；Command Processor multi-seed coverage + URG；DMA/SPAD；top smoke/random/E2E | SHA/tool/seed/test-list 绑定；无 scoreboard/UVM fatal/error | CP historical 50-seed × 6 campaign remains separate evidence; the latest CP submit/completion-guard campaign is 10 seeds × 6 profiles=60/60 PASS, `cp_cg` 49/49 variables + 10/10 crosses, URG `/tmp/nmaforge_a10_cp_submit_guard_coverage_20261016/coverage/urg_merged/`. CP assertion evidence and other block/top runs are linked in the run record. Fixed SHA manifest and unified clean-checkout replay are still pending. **部分** |
| V5-COV-01 | 每个 P0 requirement 的关键 functional bins 命中或有可达性证明 | RTM→test→coverpoint/cross review；URGs 分层合并 | 代码覆盖和功能覆盖分开审阅；无未 disposition P0 bin | Latest matched-seed CP payload queue-wrap slice at tested UVM revision `eae3848`: focused and full CP tests pass; 200/200 random seeds, each with 32/32 scenario markers and UVM severity `0/0/0`. The four-record scenario generated 800 completion records with 800 unique values each for result/cycles/elements. URG `cp_cg` 63/63 variables + 34/34 crosses; payload 1/1, reset words 4/4, kind×delay×reset 24/24, abort timing 7/7; assertions 13 successes, 0 failure/incomplete, 2 UVM RAL no-attempts; covers 4/4. Against the prior one-payload campaign at `cd50605` with the same seed range, CP DUT toggle moved 16.10%→20.77% and completion writer 50.43%→65.66%; this is stimulus/toggle coverage only, not power/PPA. CP DUT line/condition/FSM-transition/branch remains `100.00/94.05/100.00/100.00%`; the 15 CP raw condition outcomes remain Not Covered in URG with existing formal/assume-guarantee dispositions and are not waived. Toggle residuals, other blocks, and whole-project P0 requirement disposition remain open. `ai_smoke` passed. **OPEN; selected CP slices passed** |
| V5-SVA-01 | 检查协议与生命周期 assertions，无 vacuous pass | FP/DMA/control/top UVM + selected formal properties | assertion hit/fail/vacuity summary；必要时 formal proof | Control URG：7/7 DUT AXI/control SVA non-vacuous success、0 failure/incomplete；DMA URG：11/11 DUT DMA SVA 非空 success、0 failure/incomplete；FP、CP、DMA/SPAD 有选定 SVA 证据。最新 top campaign `/tmp/nmaforge_a10_20261016_post_protection_192/urg_merged/asserts.txt`：22 total、20 success、0 failure/incomplete、2 no-attempt（UVM RAL `do_read`/`do_write`）；其中 14 compute-activity、5 AXI-master protocol properties 有非空成功，另 1 个是 UVM component visitor。AR/AW/W stall-to-accept covers 为 1012/383/1494 matches。其它 subsystem/top protocol/lifecycle assertions 的整体 review 与 formal proof 仍未完成。**部分** |
| V5-BUG-01 | 历史失败有复现、根因、修复与回归证据 | [Bug register](A10_BUG_REGISTER.md)、回归 test、mutation challenge | 每个真实 bug 有唯一 ID、失败 seed、修复 commit、回归结果 | 五项 targeted mutation 检查已被检测：DMA RRESP 反转（9 个 scoreboard UVM errors）、CNM 预取 stall（request-stability SVA 与功能 timeout）、CNM protection 响应标签错配（15 个 UVM errors，含非法结果写入）、DMA accepted-write abort 提前退休（drain/coverage checker，2 个 UVM errors）、completion writer 漏写 word 3 并提前推进 tail（四-word/tail/scoreboard checker，314 个 UVM errors）。baseline/restore 均有通过证据；具体新回放见[completion-tail 记录](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN0490A7F_COMPLETION_TAIL_MUTATION.md)和[DMA drain 记录](../archive/verification_history/A10_DV_RUN_2026-10-19_MAIN9A8FDE0_DMA_WRITE_ABORT_MUTATION.md)。这不等于完整 mutation campaign；历史缺陷的原始失败 artifact 与 immutable fix SHA 仍缺。**OPEN** |
| V5-REL-01 | 固定 commit 下无严重未解决功能 bug，交付材料准确 | final regression script、coverage review、verification summary | P0 全通过；未覆盖项有 disposition；工具限制与 pre-signoff 边界明确 | 最终可复现 manifest、overall code/assertion review、outstanding coverage 分类/disposition 与 final summary 未完成；不得把 selected-group 100% 当作全项目 sign-off。**OPEN** |

## 需求决议与执行规则

1. FP SPAD 规格按实际 RTL 和用户最新确认的产品决策：保留两个 pair slots，最多两笔已接受、未返回的 read；每周期至多呈现一个新 request；因 core port 无 read ID，response 必须按请求顺序返回。用户于 2026-10-15、10-16 与 10-17 确认保留 2-entry contract 并同步 SPEC；该决议取代先前基于过时 SPEC 作出的单笔选择。
2. 任何回归结果必须记载 commit、工具/版本、seed、完整命令、退出码、UVM 统计、coverage report 位置和已知 warning。
3. 运行环境失败（license、工具缺失）归类为 **BLOCKED**，不能归类为 RTL fail 或 test PASS。
4. V2/V3/V4 只在 V1 的规格和 scoreboard contract 冻结后逐阶段扩展；任何新的 source list 必须同步所有官方 filelist。
> **2026-10-16 final FP SVA mixed-precision DDR E2E evidence:** Command `cd dv/uvm/sim && make uvm_mixed_precision_ddr_e2e_random_cov_regress MIXED_E2E_RANDOM_OUT=/tmp/nmaforge_a10_20261016_e2e_fp_sva_random` exited 0 with VCS `V-2023.12-SP1`. 192 seed directories produced 192/192 E2E and 192/192 independent-DDR-reset markers, with zero non-zero UVM WARNING/ERROR/FATAL summaries and zero `Warning-`/`Error-` lines in `compile.log`; URG is `/tmp/nmaforge_a10_20261016_e2e_fp_sva_random/urg_merged` (192 tests). `asserts.txt`: 17 total, 2 uncovered, 15 success, 0 failure, 0 incomplete, 2 without attempts; the no-attempts are UVM RAL `do_read`/`do_write`. The 15 successes are 14 compute-activity properties (Scalar/CNM/Matrix/SFU/CNN/KV/FP, two each, 593422 attempts each, zero failure/incomplete) plus one UVM component visitor; the FP properties have real successes 521737 and 520393. Whole-design dashboard score/line/condition/FSM/branch/assertion/group=`52.45/50.04/46.14/10.64/38.39/88.24/81.26%`, including TB/UVM and not DUT-only. The new `ai_smoke` passed with the FP checker connected. Accelerator reset was active-compute reset at an AXI idle boundary with DDR live, followed by DMA recovery read of retained DDR operand; it is not an in-flight AXI reset test.

### 2026-10-16 fixed-commit replay disposition

The committed SHA `1b4b61fdb84ecbe0f7e57ab9627b2e772216fc7f` was replayed in a clean detached worktree: FP mixed-dot UVM (3 seeds × 200 random vectors per format, URG merged; selected group 100%), DMA UVM (11 tests), Control UVM (6 tests), and top smoke all passed with zero nonzero UVM severity; top smoke printed `TEST PASS`. Exact logs and commands are recorded in [A10 run evidence, 2026-10-16](../archive/verification_history/A10_DV_RUN_2026-10-16.md). This closes reproducibility for the committed subset only. The current expanded A10 RTL/UVM remains dirty and is not represented by that SHA; clean replay of that expanded suite, full P0 coverage disposition, and V5 acceptance remain **OPEN**.
## 2026-10-16 V3 incremental evidence — CNM parity fault × DMA abort drain

Added a testbench-only directed cross requirement: a four-outstanding DMA load is aborted before the first R response; while DMA remains active draining those accepted reads, the real CNM engine retires a scratchpad parity error. Checkers require DMA 4/4 accepted/completed reads and idle, no DMA SPAD commit, CNM `ERR_PARITY=5`, no CNM result write, drained accepted lane responses, unchanged destination sentinels, and no-reset recovery of both DMA and CNM after restoring the injected parity bit.

Rocky 8.10 / VCS+URG `V-2023.12-SP1_Full64`; final three-seed `subsystem_regress` (`12345/987654/20261014`) passed with UVM warning/error/fatal=`0/0/0`. Merged URG `/tmp/nmaforge_a10_parity_abort_20261016/urg_merged`: `cnm_parity_dma_abort_cg.parity_abort_x_drain` 1/1 (100%). `make -C dv/subsystem/top_smoke/sim ai_smoke` passed (`TEST PASS`). Evidence is from the current dirty worktree at `HEAD=1b4b61fdb84ecbe0f7e57ab9627b2e772216fc7f`; no product RTL/ABI changed. Parity is injected through the VCS behavioral SRAM backdoor. This closes one directed fault×abort slice only; randomized fault×abort×reset, subsystem-wide coverage disposition and clean fixed-SHA replay remain open.
## 2026-10-17 CP raw-condition disposition

Functional acceptance remains distinct from raw RTL condition coverage. The full CP regression passed 3 seeds with scenario 31/31 and UVM severity `0/0/0`; in the newer stale-abort-code campaign, `cp_cg` was 57/57 + 10/10, the stale-code functional bin hit 18 times, and the related SVA had 18 successes. Nevertheless, L558 tuple `(compute_error=0, ERR_ABORT compare=1)` remains `Not Covered` in the older raw report `/tmp/nmaforge_a10_cp_done_state_sva_20261017/coverage/urg_merged/modinfo.txt`; L387 tuple `(direct_start=1, scheduler_resources_idle=1, FP-op predicate=0, direct_fp_dot_invalid=1)` is functionally exercised by the legal INT8 shift=1 launch checker, but its raw tuple is not claimed covered. L415 tuple `(cmdq_size!=0, cmdq_empty)=(0,1)` is impossible because `cmdq_empty` includes the nonzero-size condition; no extra stimulus is warranted. L387/L558 raw tuples remain open pending VCS/URG condition-semantics and VDB-scope review. No coverage exclusion or RTL/SPEC/ABI change. See the [2026-10-17 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md).

## 2026-10-17 V1-FP-04 three-seed partial recheck

Fresh `dot-core-test` and three-seed `dot-uvm-regress` passed; each seed scored 484/484 transactions, UVM severity `0/0/0`, peak outstanding reads=2, and selected FP functional groups reached 100%. Merged URG reports core line/condition/FSM/branch=`97.96/97.00/85.71/92.86%`; read-protection-not-write-failure cover matched 30/54,116, ready-pair-suppressed-after-error 6/54,116, and request-stability SVA had 22,676 successes with zero failures/incomplete. For RTL line 78, the current three-seed merged report shows `(0,1,1,1)` **Covered**, while `(1,0,1,1)` is raw `Not Covered`. The latter is dispositioned by the non-vacuously proven `ap_write_state_has_valid_write_request` formal invariant, not by changing the URG raw-bin status. The dedicated single-seed report had earlier shown `(0,1,1,1)` as `Not Covered`; that observation is superseded by the merged result. V1-FP-04 remains **OPEN** for other residuals, including the inconclusive full-domain parity-to-protection/writeback lifecycle proof. See the [2026-10-17 FP run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md#2026-10-17-fp-fresh-three-seed-v1-recheck).

> **2026-10-17 control-abstraction retry:** `parity-full-writeback-control-abstract` under Rocky Linux 8.10 / VC Formal `V-2023.12-SP2` had clean setup and no formal errors; `ap_writeback_excludes_pending_parity` activated non-vacuously in the constant-output arithmetic abstraction but timed out at 150 s (Make exit 124) with no proof/counterexample. The assertion timed out before either cover query, so neither cover has a result. This does not close V1-FP-04 and does not establish arithmetic/data correctness. Details: [A10 run record](../archive/verification_history/A10_DV_RUN_2026-10-17.md#2026-10-17-full-domain-paritywriteback-control-abstraction-retry).

## 2026-10-16 G0/V1 contract recheck — two outstanding FP reads

After the user confirmed the current implementation's two-entry contract, rechecked the synchronized SPEC/architecture statements against the mixed BF16/FP16 dot UVM. Command: `make -C dv/block/compute/fp/sim dot-uvm-run DOT_RANDOM_SEED=20261015 DOT_RANDOM_COUNT=64 DOT_UVM_OUT_DIR=/tmp/nmaforge_a10_outstanding2_verify_20261016`. VCS `V-2023.12-SP1_Full64`; scoreboard passed 204/204 bit-exact transactions with UVM warning/error/fatal=`0/0/0`. The coverage check explicitly errors unless the observed peak is at least two outstanding reads; simulation passed that gate. This confirms the testbench exercised the documented 2-entry contract. The endpoint remains ordered responses without an independent read ID.

> **2026-10-18 V1-FP-04 follow-up:** A verification-only final-pair ownership assertion was selected alone under the full-domain lifecycle assumptions. VC Formal `V-2023.12-SP2` setup was clean and its antecedent non-vacuous, but the proof remained checking through 180 s (Make exit 124), without proof or counterexample; post-timeout audit found no residual VCF process. V1-FP-04 remains open. An earlier overly strong diagnostic assertion that `compute_allowed` must be low on the parity-response cycle was falsified at depth 3 and removed after review: the RTL intentionally leaves this combinational signal permissive while `pending_error_r` is still `ERR_NONE`; this was an invalid assertion contract, not an RTL bug. No product RTL, SPEC, or ABI changed. Exact run and disposition: [2026-10-18 main run record](../archive/verification_history/A10_DV_RUN_2026-10-18_MAIN452.md#v1-fp-04-final-pair-formal-probe-2026-10-18); formal details: [FP formal README](../../dv/block/compute/fp/formal/README.md).

## 2026-10-18 CP completion-availability condition disposition

The latest CP three-seed × 24-profile UVM/URG campaign passed 72/72 profiles
with scenario bins 31/31 and UVM warning/error/fatal=`0/0/0`; `cp_cg` reached
61/61 variables + 34/34 crosses. CP raw condition coverage is 237/252
(94.05%). At all seven `completion_required_r && completion_available` sites,
the `(1,0)` outcome is now exercised by full-CPLQ compatibility-event tests;
the `(0,1)` outcome remains raw `Not Covered` in URG.

The latter is dispositioned under the integrated configuration contract:
Control UVM now verifies that a busy-time `CPL_SIZE` write returns SLVERR and
leaves the value unchanged. VC Formal `V-2023.12-SP2` then proves, under the
explicit assumption that `cplq_size` is stable while CP `busy` is asserted,
that an active queued FETCH/DECODE or macro RUN state with
`completion_available=1` necessarily has `completion_required_r=1`.

A subsequent fetch-response ownership proof modeled a one-request outstanding
protocol (`fetch_done` only for a pending request or same-cycle `fetch_start`)
and proved every response is consumed in `ST_FETCH`. The formal suite now has
7/7 assertions proven and non-vacuous, 3/3 covers reached, and clean setup.
Together with the prior top-smoke monitor observing 56/56 integrated
descriptor-done pulses in `ST_FETCH`, this classifies the final raw CP
condition miss under the producer contract. All 15 remaining CP raw condition
outcomes are classified by definition or these formal ownership/reservation
properties; the URG score remains 237/252 (94.05%), with no exclusions or
rewritten bins. This is assume-guarantee evidence, not a whole-top formal proof.

Control regression passed all 9 tests with UVM severity `0/0/0`, and top
`ai_smoke` passed. No product RTL/SPEC/ABI changed. The pushed `de51846`
state has since passed a detached clean-SHA replay (CP 72 profiles, formal
7/7 assertions, and top smoke). CP toggle residuals and broader V2/V5 closure
remain open. The newer tile-error recovery delta has a separate clean-SHA
replay recorded below. See the
[detailed run record](../archive/verification_history/A10_DV_RUN_2026-10-18_CP_COMPLETION_AVAILABILITY.md).

## 2026-10-18 CP tile load-DMA error follow-up

`CP_TILE_PINGPONG` now runs a normal three-tile job, an injected first-load
DMA error (`dma_done` and `dma_error` together, code `0xA`), then a normal
three-tile restart. The checker verifies the error event/code and zero
elements, no compute/store or completion-writer start during the error job,
then a successful post-error recovery event. Focused and full CP, the 3-seed
regression, 72-profile UVM/URG matrix, and top `ai_smoke` passed. All 72 logs
reported `tiles=7/6/6 events=3 dma_errors=1 recovery_events=1
error_completion_starts=0`; every full-suite run had scenario bins `31/31`
and UVM warning/error/fatal=`0/0/0`. Merged `cp_cg` was 61/61 variables +
34/34 crosses, reset-word bins 4/4, mixed kind×delay×reset cross 24/24, and
abort timing 7/7. This changes only the CP testbench and its run gate, not
product RTL/SPEC/ABI. It closes one directed tile-DMA error/recovery slice,
not V2 or A10; broad CP lifecycle and raw DUT coverage remain open. The pushed
commit `c500b3daba529d3123ffe250644f3297ae8c16f3` passed a clean detached
72-profile replay and top `ai_smoke` with the worktree clean before/after.
Exact commands/results:
[run record](../archive/verification_history/A10_DV_RUN_2026-10-18_CP_COMPLETION_AVAILABILITY.md#follow-up-tile-load-dma-error-propagation).

## 2026-10-19 V1-FP-04 `ST_WRITE` entry-owner proof and composition retry

A verification-only `ST_WRITE` entry-edge ownership assertion was proven
non-vacuously at safe depth 145, with a reachable-state cover at depth 6 and
clean VC Formal setup. This classifies the controller transition into the
write phase, but does not establish parity behavior across the full lifecycle.
Using the lemma as a formal cutpoint, the lean full-domain
`ap_writeback_excludes_pending_parity` property was non-vacuous but timed out
at 150 s without proof or counterexample; its covers were not reached. The
initial owner checker had incorrectly required every stalled `ST_WRITE` cycle
to be preceded by a final compute; it was corrected to check only the entry
edge. This was a verification checker issue, not an RTL failure. Product RTL,
SPEC, ABI, and timing are unchanged. **V1-FP-04 remains OPEN.** See the [formal
run record](../archive/verification_history/A10_DV_RUN_2026-10-19_FP_PARITY_WRITEBACK_OWNER.md) and [FP formal
notes](../../dv/block/compute/fp/formal/README.md).
