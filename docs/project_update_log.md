# Project update log

## UVM Platform Deepening Pass: Write Ownership, Auto-Fed Fault Oracle, SPAD Desc/DMA Data Pred, 14/27 Golden Ops, Cross Cov — 2026-12-01

Completed the 5-point deep hardening pass on `integration/nmaforge-v1.6_uvm_platform`
(VCS `V-2023.12-SP1_Full64`, pre-layout RTL):

- **Write Ledger Per-Engine Task Ownership** (`dv/uvm/env/scoreboard/ai_write_ledger.svh`,
  `dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh`):
  - Mapped each of the 7 compute engines (`engine_owner_seq[0:6]`) to its active launched
    task's exact `issue_sequence` and required `records[idx].task_seq == task_seq` in
    `verify_task_writes()` so same-epoch writes to identical addresses cannot cross-satisfy.
- **Fault Oracle Identity Matching & Auto-Feeding** (`dv/uvm/env/scoreboard/ai_fault_oracle.svh`,
  `dv/uvm/env/model/ai_descriptor_predictor.svh`, `dv/uvm/env/ai_accel_env.svh`):
  - Upgraded `ai_fault_oracle` from FIFO pop to `(epoch, task_id)` identity matching +
    abort-drain tracking, and wired `ai_descriptor_predictor` to automatically register
    every decoded illegal 64B descriptor into `fault_oracle.expect_fault()`.
- **Descriptor Predictor SPAD Path + Full-Field Checks** (`dv/uvm/env/model/ai_descriptor_predictor.svh`):
  - Added SPAD-resident descriptor capture (`rsp_client == 3'd0`, 16 × 32-bit words) alongside
    external DDR AXI4 fetch (`rid == 0`), and expanded all-field comparison to include `src1`,
    `m_size`, `n_size`, `aux0`, `src0_stride`, and `src1_stride`.
- **DMA Predictor Independent Load Data Verification** (`dv/uvm/env/model/ai_dma_predictor.svh`):
  - Mapped observed AXI4 `R` beats (`id != 0`) to expected SPAD word data and verified every
    DMA Load SPAD write against both expected address and expected data (`DMA_PRED_LOAD_DATA`).
- **Golden Model Registry Expanded to 14/27 Opcodes** (`dv/uvm/env/model/ai_golden_model_registry.svh`):
  - Added exact full-tensor predictors for Scalar Conv1x1 (`0x13`), Conv3x3 im2col (`0x14`),
    DWConv3x3 (`0x15`), SFU Residual I32 (`0x34`), and SFU Requant I8 (`0x36`), reaching
    6/6 Scalar INT8, 2/2 CNM, 2/2 KV, 2/2 FP16/BF16, and 2 SFU ops (14/27 total).
- **Finer-Grained Platform Cross Coverage** (`dv/uvm/env/coverage/ai_platform_coverage.svh`):
  - Added `cx_dtype_x_act`, `cx_op_x_parallel`, `cx_client_x_rw`, `cx_bank_x_rw`, and
    `cx_chan_x_resp` with SPEC-backed `ignore_bins`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_polish_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 23 UVM tests (`0/0/0`):
    - `cluster_e2e`: `DESC_PREDICTOR` `spad=50/50` all-field checks `0 mismatch`.
    - `p1_stress_s1`: `FAULT_ORACLE` `expected=3 matched=3 unmatched=0`; `DMA_PREDICTOR`
      `spad_addr_checks=289(err=0) load_data_checks=288(err=0)`.
    - `crv_s1`: `DESC_PREDICTOR` `12/12` `0 mismatch`; `DMA_PREDICTOR` `load_data_checks=68(err=0)`.
    - Merged URG: 25 functional groups, `GROUP=94.75%`, 0 unhit groups.

## Full 13-Component UVM Platform Upgrade (P0 Core Predictors + Agent Hardening + P1 Infrastructure) & A10-BUG-009 Fix — 2026-12-01

Completed the full 13-component UVM verification platform architecture upgrade on
`integration/nmaforge-v1.6_uvm_platform` (VCS `V-2023.12-SP1_Full64`, pre-layout RTL):

- **P0 Core Components (Items 1–5)**:
  1. **Independent Descriptor Predictor** (`dv/uvm/env/model/ai_descriptor_predictor.svh`):
     captures raw 64-byte ABI v7.4 descriptors directly off AXI4 `R` (`rid==0`), validates
     opcode/version/alignment/length independently, performs all-field comparison against
     DUT actual launch (`DESC_PRED_LAUNCH_MISMATCH`), and feeds Expected Launch to Golden Model.
  2. **Modular Full-Opcode Golden Model Registry** (`dv/uvm/env/model/ai_golden_model_registry.svh`):
     modularized opcode dispatch by family, adding full-tensor Scalar INT8 GEMM (`0x12`) and
     CNM Banked GEMV (`0x21`) alongside INT8 VDOT/GEMV (`0x10`/`0x11`), CNM VDOT (`0x20`),
     KV Write/Read (`0x43`/`0x44`), and bit-exact IEEE-754 BF16/FP16 Dot (`0x50`/`0x51`).
  3. **Independent DMA Predictor** (`dv/uvm/env/model/ai_dma_predictor.svh`):
     shadows DMA CSRs (`DMA_EXT/HI`, `DMA_SPAD`, `DMA_LEN`, 2D/stride/CFG), predicts 4 KiB
     splits and expected SPAD write address sets (supporting multi-ID OoO AXI4 read completions),
     and verifies every accepted scalar/128-bit DMA SPAD write (`DMA_PRED_SPAD_ADDR`).
  4. **Transaction-Level Write Ledger** (`dv/uvm/env/scoreboard/ai_write_ledger.svh`):
     records every accepted SPAD write by `(epoch, task_seq, client, addr, wdata, wstrb)` so
     missing writes are caught (`WRITE_LEDGER_MISSING_WRITE`) even if stale memory held the same value.
  5. **Independent Error / Fault Oracle** (`dv/uvm/env/scoreboard/ai_fault_oracle.svh`):
     decoupled `ai_expected_fault` prediction and error-code/phase checking from coverage collection.
- **Agent & Protocol Checker Hardening (Items 6–8)**:
  6. **AXI4 Ledger** (`dv/uvm/env/scoreboard/ai_axi4_ledger.svh`): froze per-transaction fault
     policy snapshots at AR/AW acceptance time, added full Fault Token Lifecycle tracking
     (`issued`/`consumed`/`cancelled`), and enforced `Accepted == Completed + Reset-cancelled`.
  7. **AXI4-Lite Monitor** (`dv/uvm/agent/axil/ai_axil_monitor.svh`): enforced single-outstanding
     overflow detection (`AXIL_MON_{AW,W,AR}_OVERFLOW`), orphan B/R checks, and `$isunknown()` X/Z checks.
  8. **Reset/Fault Agent** (`dv/uvm/env/ai_reset_fault_agent.svh`): added `strict_trigger=1` mode
     that aborts injection and raises `RF_STRICT_TRIGGER_MISS` on timeout instead of falling back.
- **P1 System-Level Infrastructure (Items 9–13)**:
  9. **Passive IRQ Monitor & RAL Reset Sync** (`dv/uvm/env/scoreboard/ai_irq_monitor_scoreboard.svh`):
     checks masked-IRQ invariant, `$isunknown(irq)`, W1C clears, and auto-syncs `reg_model.reset()`.
  10. **Unified Semantic Event Layer** (`dv/uvm/env/monitor/ai_semantic_event_translator.svh`):
      translates AXI-Lite/AXI4/Compute/IRQ signals into `(task_uid, epoch, cycle, owner)` semantic events.
  11. **4-Layer Workload Graph Generator** (`dv/uvm/tests/sequences/workload/ai_workload_graph_gen.svh`):
      modular `ai_op_generator`, `ai_tensor_allocator`, and `ai_dep_graph_generator` feeding
      `ai_crv_workload_seq` (with `telemetry_poll_and_dma` accurately named per busy-gate contract).
  12. **12-Covergroup Platform Coverage** (`dv/uvm/env/coverage/ai_platform_coverage.svh`):
      added `descriptor_cg`, `numeric_cg`, `tensor_shape_cg`, `dispatch_cg`, `spad_cg`, `dma_cg`,
      `axi_protocol_cg`, `queue_cg`, `fault_cg`, `reset_cg`, `csr_irq_cg`, `performance_cg`.
  13. **X/Z Checking & `uvm_xprop` Target** (`dv/uvm/sim/Makefile`):
      added `$isunknown()` checks in AXI-Lite, AXI4, and IRQ monitors plus `-xprop=tmerge` target.
- **Real RTL Bug Found & Fixed (`A10-BUG-009`)**:
  - New `[AXIL_XZ_B]` checker caught `s_axi_bresp = 2'bxx` on Host writes to uninitialized SRAM
    in `rtl/top/fabric/control/ai_accel_control_fabric.v` (`spad_parity_error` was not gated by
    `!reg_req_write`). Fixed and recorded in `docs/verification/A10_BUG_REGISTER.md`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_crv_system`: PASS (`0/0/0`, `DESC_PREDICTOR` 14/14 all-field checks 0 mismatch,
    `DMA_PREDICTOR` 84/84 SPAD addr checks 0 mismatch, `IRQ_MONITOR` 11,692 X/Z checks clean).
  - `make -C dv/uvm/sim uvm_xprop` (`-xprop=tmerge`): PASS (`0/0/0`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_13comp_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 23 UVM tests (`0/0/0`; 25 functional groups,
    `GROUP=95.24%`, 10/12 new `ai_platform_coverage` groups at `100.00%`, 0 unhit groups).
  - `make -C dv/subsystem/top_smoke/sim ai_smoke`: `TEST PASS`.

## UVM Platform Deep Audit Remediation (7 Issues: P0-1..P0-5 & P1-1..P1-2) — 2026-12-01

Resolved all 7 verification-platform audit findings on `integration/nmaforge-v1.6_uvm_platform`
(VCS `V-2023.12-SP1_Full64`, pre-layout RTL):

- **P0-1 (Full-Tensor Golden Prediction) & P1-1 (Bit-Exact IEEE-754 FP16/BF16)**:
  - Upgraded `dv/uvm/env/model/ai_accel_reference_model.svh` to return `ai_expected_result`
    containing `completion_result`, `element_count`, `skip_reason`, and the full
    `expected_writes[$]` list across INT8 VDOT (`0x10`), multi-row INT8 GEMV (`0x11`),
    CNM Banked VDOT (`0x20`), BF16/FP16 Dot (`0x50`/`0x51`), and multi-word KV Cache
    Write/Read (`0x43`/`0x44`, honoring `cache_offset = aux0[15:0]*src0_stride + aux0[31:16]*src1_stride`).
  - Replaced `shortreal` with pure integer-arithmetic bit-exact IEEE-754 FP16/BF16 -> FP32
    multiply and FP32 sequential add (canonical qNaN `0x7FC0_0000`, signed zero, Inf,
    gradual underflow/subnormals, RNE) matching `dv/block/compute/fp/model/fp_reference.py`.
- **P0-2 (Dual Independent Memory Images + Strict CRV Mode)**:
  - Split `dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh` into independent
    `expected_mem_byte` (updated only by legal Host/DMA writes and independent Golden Model
    commits, never DUT compute writes) vs `model_byte` (`Observed Memory`), checking every
    expected output word (`GOLDEN_TENSOR_MISSING_WRITE` / `GOLDEN_TENSOR_MISMATCH`) on both
    completion and no-CPLQ retirement.
  - Added `strict_golden_mode` (enabled in `ai_crv_system_test.svh`), failing immediately
    (`GOLDEN_STRICT_SKIP`) if any CRV task prediction is skipped.
- **P0-3 (Bidirectional AXI4 Ledger & B-after-WLAST Ordering)**:
  - Upgraded `dv/uvm/env/scoreboard/ai_axi4_ledger.svh` with bidirectional `RRESP`/`BRESP`
    checking (`AXI_LEDGER_RRESP_MISMATCH`, `AXI_LEDGER_BRESP_MISMATCH`) + `fault_tokens_consumed`
    accounting, and strict per-write `B`-after-`WLAST` sequencing (`AXI_LEDGER_EARLY_B_BEFORE_WLAST`).
- **P0-4 (True Concurrent CRV) & P0-5 (Event-Triggered Reset/Fault Agent)**:
  - Connected `compute_monitor.ap` to `ai_reset_fault_driver.compute_imp` in
    `dv/uvm/env/ai_reset_fault_agent.svh` & `dv/uvm/env/ai_accel_env.svh`, adding Monitor
    event triggers (`RF_TRIG_DESC_FETCH`, `RF_TRIG_ENGINE_LAUNCH`, `RF_TRIG_SPAD_READ`,
    `RF_TRIG_RESULT_WB`, `RF_TRIG_CPL_WORD`, `RF_TRIG_ENGINE_BUSY`).
  - Upgraded `dv/uvm/tests/sequences/ai_crv_workload_seq.svh` with wider shapes (`k_words<=6`,
    `m_size<=6`, INT8 `-32..31`, rich IEEE-754 FP16/BF16 pools including signed zero, subnormals,
    and RNE fractions), concurrent `fork...join` telemetry polling during multi-engine compute,
    and two event-triggered mid-flight resets (`RF_COLD_RESET` on `RF_TRIG_ENGINE_LAUNCH` and
    `RF_WARM_RESET` on `RF_TRIG_CPL_WORD` word 2).
- **P1-2 (SPEC-Backed Legal Cross Matrix & Structured Semantic Coverage)**:
  - Added SPEC-backed `ignore_bins` to `cx_fault_engine_recovery` in
    `dv/uvm/env/coverage/ai_system_stress_coverage.svh` excluding architecturally impossible
    fault×engine×recovery combinations, plus passive Monitor/Reset-Agent-driven
    `crv_workload_cg` and `reset_phase_cg`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_crv_system`: PASS (`0/0/0`, `rounds=10 tasks=23`,
    `golden_checks=20 tensor_words=36 golden_skips=0`, `event_triggered_resets=2`,
    `partial_reset=1`, `AXI_LEDGER_SUMMARY errors=0`, `crv_workload=96.5%`, `reset_phase=59.5%`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_7issues_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 23 UVM tests (`0/0/0`;
    `p1_stress_s1`: `fault_tokens=4 errors=0`, `cross_3d=13.59%`, `boundary=100.0%`;
    merged DUT-only URG: `SCORE=71.22%`, `LINE=79.28%`, `COND=73.82%`, `TOGGLE=68.97%`,
    `FSM=38.66%`, `BRANCH=72.07%`, `GROUP=94.49%` across 13 groups with 0 unhit groups).

## Sprint 2 & 3 UVM Architecture Upgrade: Unified Golden Model, Reset/Fault Agent, and System CRV Generator — 2026-12-01

Completed Sprint 2 (`Unified Golden Model`) and Sprint 3 (`Reset/Fault Agent` +
`Constrained Random Workload Generator`) on `integration/nmaforge-v1.6_uvm_platform`
(VCS `V-2023.12-SP1_Full64`, pre-layout RTL), completing the full Figure 6
self-checking CRV UVM architecture:

- **Sprint 2 — Unified Opcode-Dispatched Golden Model (`P1-1`)**:
  - Exposed full launch descriptor parameters (`launch_{src0,src1,dst,length,m,n,k,shift,activation,bias_base,bias_enable,flags}`)
    into `ai_compute_cluster_obs.svh` and `ai_compute_cluster_monitor.svh`.
  - Upgraded `dv/uvm/env/model/ai_accel_reference_model.svh` with `predict_from_spad()`
    dispatching bit-exact Shadow SPAD prediction for INT8 VDOT (`0x10`), INT8 GEMV (`0x11`),
    CNM Banked VDOT (`0x20`, 4 banks × `k_words` with `ACT_RELU`), FP16 Dot (`0x51`),
    BF16 Dot (`0x50`), and KV Cache (`0x43`).
  - Integrated launch-time snapshot prediction into `dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh`:
    completion `result` and `elements` are independently checked (`GOLDEN_RESULT_MISMATCH`)
    and feed `Completion Transport Checker` words `[2:3]` without self-bootstrapping.
- **Sprint 3 — Standalone Reset/Fault Agent & System CRV Generator (`P1-2`)**:
  - Added `dv/uvm/env/ai_reset_fault_agent.svh` (`ai_reset_fault_item`, sequencer,
    driver with TLM analysis port, and agent) wired into `ai_accel_env` and
    `vsqr.reset_fault_sqr`.
  - Added `dv/uvm/tests/sequences/ai_crv_workload_seq.svh`,
    `dv/uvm/tests/e2e/ai_crv_system_test.svh`, and `make -C dv/uvm/sim uvm_crv_system`
    (also integrated as `crv_s1` in `uvm_p2_dut_cov_regress`), randomizing multi-task
    descriptor graphs (opcode, shape, post-op shift/activation/bias, operand slots,
    `signal_mask`/`wait_mask` dependencies), AXI4 stall/OoO profiles, DMA round-trips,
    and mid-run warm reset via `reset_fault_agent`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_crv_system`: PASS (`0/0/0`, 8 rounds / 24 randomized tasks /
    3 DMA round-trips / 1 warm reset; `golden_checks=24/24`, `id_matched=24/24`,
    `AXI_LEDGER_SUMMARY errors=0`, `CLUSTER_MEMORY_SCOREBOARD mismatches=0`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_sprint23_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 23 UVM tests (`0/0/0`);
    DUT-only coverage improved across every metric: Line `79.77%` (`+1.38%`),
    Cond `73.91%` (`+1.75%`), Toggle `69.56%` (`+4.23%`), FSM `39.78%` (`+2.42%`),
    Branch `72.75%` (`+1.91%`), Group `97.60%` (10/11 groups at `100.00%`).

## Sprint 1 UVM Platform Hardening: AXI4 Ledger, Task Identity Lifecycle, and Fault Oracle — 2026-12-01

Completed Sprint 1 (P0 credibility upgrades toward the self-checking CRV
architecture) on `integration/nmaforge-v1.6_uvm_platform` (VCS `V-2023.12-SP1_Full64`,
pre-layout RTL):

- **Always-On Per-ID AXI4 Transaction Ledger (`P0-3`)**:
  - Added `dv/uvm/env/scoreboard/ai_axi4_ledger.svh` and wired it into
    `dv/uvm/env/ai_accel_env.svh` (connected to `axi4_agent.monitor`,
    `compute_monitor` reset epoch, and `sys_vif`).
  - Tracks `AR`/`R` and `AW`/`W`/`B` per AXI ID (0..15): enforces 4 KiB boundary
    and beat-size legality, strict per-ID response ordering with legal cross-ID
    OoO, exact beat-count vs `RLAST`/`WLAST`, orphan/duplicate `R`/`B` detection,
    per-transaction/per-beat expected `RRESP`/`BRESP` validation via `sys_vif`,
    and end-of-test zero-leak drain checking.
- **Task Lifecycle Identity & `cplq_size == 0` Coverage (`P0-2`)**:
  - Exposed `launch_task_id` and `processor_event_{valid,error,error_code}` via
    `dv/uvm/tb/ai_accel_whitebox_bind.sv`, `ai_compute_cluster_if.sv`,
    `ai_compute_cluster_obs.svh`, and `ai_compute_cluster_monitor.svh`.
  - Upgraded `dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh` to match
    engine launches by exact `(task_id + opcode)` identity (`id_matched=30/30` in
    `uvm_p1_system_stress`) and to track and retire `cplq_size == 0` tasks on
    `event_valid` (`no_cpl_retired=3`, total `31 + 3 == 34` descriptors).
- **Monitor-Decoded Fault Oracle & Semantic Cross Coverage (`P0-1`)**:
  - Upgraded `dv/uvm/env/coverage/ai_system_stress_coverage.svh` to decode actual
    observed fault/engine/recovery directly from hardware `event_error_code` /
    `completion_error_code` / AXI `RRESP`/`BRESP` (never sampling `expected_*`),
    added `P1_FAULT_PARITY_ERROR`, and added standalone 3D cross reporting
    (`cross_3d_cov`).
  - Immediately caught and fixed a real stimulus mis-sampling bug in
    `dv/uvm/tests/sequences/ai_p1_system_stress_seq.svh` Phase 3a: after Phase 1's
    12-task ring-wrap loop left `CMD_HEAD=2`, Phase 3a wrote `CMD_TAIL=2` and
    triggered `ERR_EMPTY (4'd8)` instead of fetching illegal opcode `0xFE`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_p1_system_stress`: PASS (`0/0/0`, 14/14 monitor-validated
    fault cases, `AXI_LEDGER_SUMMARY ar=43 rd_done=43 ooo_rd=2 rd_err_beats=4 aw=6
    wr_done=6 errors=0`, `CLUSTER_TASK_LIFECYCLE descriptors=34 launches=30
    id_matched=30 retired=31 no_cpl_retired=3`, `cross_3d_cov=8.64%`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_sprint1_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 22 UVM tests (`0/0/0`;
    DUT-only Line `78.39%`, Cond `72.16%`, Toggle `65.33%`, FSM `37.36%`,
    Branch `70.84%`, Group `97.60%` with 10/11 groups at `100.00%` and
    `p1_fault_recovery_cg` honestly reported at `73.59%`).

## Verification platform and task lifecycle scoreboard — 2026-12-01

Extended the UVM evidence checks after correcting monitor-derived P1 coverage.
The P1 Make target now requires a nonzero validated-fault and boundary sample
summary. The real Compute Cluster target requires the passive task lifecycle
scoreboard to observe descriptors, launches, retired completions, completion
words, and CPLQ tail commits, with zero duplicate descriptors and unmatched
completions.

- `ai_compute_cluster_scoreboard` tracks fetched descriptor Task IDs and
  opcodes, observed engine launches, ordered completion ownership, all four
  accepted completion words, tail advancement, reset epochs, abandoned work,
  and duplicate/unmatched events. Macro child descriptor fetches are not
  counted as independent parent tasks.
- `make -C dv/uvm/sim uvm_p1_system_stress` and
  `make -C dv/uvm/sim uvm_p0_vseq_reactive` pass. P1 coverage remains partial:
  14 validated cases and 77.6% fault × engine × recovery coverage; the nine
  configured boundary points report 100%.
- `make -C dv/uvm/sim uvm_compute_cluster_regress COMPUTE_CLUSTER_UVM_OUT=/tmp/nmaforge_task_lifecycle_cluster_20261201`
  passes three seeds. Per seed the scoreboard reports 50 descriptors, 50
  launches, 41 completion retirements, 164 completion words, 9 reset-abandoned
  tasks, and zero duplicate descriptors or unmatched completions. UVM severity
  is 0/0/0.
- `make -C dv/uvm/sim uvm_compute_cluster_mutation COMPUTE_CLUSTER_UVM_OUT=/tmp/nmaforge_task_lifecycle_cluster_20261201 COMPUTE_CLUSTER_MUTATION_OUT=/tmp/nmaforge_task_lifecycle_mutations_20261201`
  catches all 27 injected observation corruptions, including completion owner
  and completion data mutations.
- `make -C dv/uvm/sim uvm_external_macro_ddr_e2e` passes with one parent task,
  one completion, four completion words, and no lifecycle scoreboard errors.
  `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_unified_task_scoreboard_20261201`
  passes its no-unhit-functional-group gate.

This closes the test-platform accounting gaps exercised by these runs. It does
not close the full requested scenario inventory. In particular, reset during
each individual completion word, exhaustive AXI response/backpressure and RID
crosses, all requester/bank arbitration combinations, complete numeric corner
matrices, real GPT-2/vision-transformer RTL workloads, and gate-level
equivalence remain open. The P1 functional cross is still 77.6%, not closed.

## P2 verification platform follow-up — 2026-11-30

Rechecked the current worktree with VCS `V-2023.12-SP1_Full64`. The focused P1
run exposed that the previous system-stress fault coverage sampled labels from
the sequence and crossed only fault/recovery. That evidence did not establish
fault × engine × recovery closure. Coverage now includes all three dimensions
and samples only after passive AXI, AXI-Lite, and compute monitors observe the
fault and recovery events.

- `make -C dv/uvm/sim uvm_p1_system_stress` passes with UVM warning/error/fatal
  `0/0/0`. It validates 14 exercised fault/recovery cases and reports
  `fault_engine_recovery_cov=77.6%`; full cross closure remains open.
- The same run observes queue/DMA boundary coverage from passive bus/compute
  monitors and reports `boundary_cov=100.0%` for the nine configured P1 points.
  A doorbell while CPLQ is full reports `ERR_CPL` with `CMDQ_HEAD` preserved.
  After consuming a completion and retrying the doorbell, that task commits
  exactly once. Twelve additional real-top VDOT tasks make three more trips
  around CMDQ/CPLQ and check each command/completion pointer, all four
  completion words, and each Task ID.
- `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_dut_cov_monitor_20261130_sw_abort_bin` passes all 22 runs
  with UVM warning/error/fatal `0/0/0`. URG reports 11 functional covergroups,
  97.96% overall, `p1_fault_recovery_cg=77.59%`, and
  `p1_boundary_cg=100.00%`. The target rejects zero-hit groups and does not
  label partial cross coverage as closure.
- The prior `functional_groups=100.00%` claim is withdrawn for this worktree.
- `make -C dv/block/control/sim uvm_regress` and
  `make -C dv/block/dma/sim uvm_regress` pass. `make -C dv/uvm/sim
  uvm_p0_vseq_reactive` passes the descriptor-fetch error/recovery scenarios,
  and `make -C dv/subsystem/top_smoke/sim ai_smoke` ends with `TEST PASS`.
- The DUT-only URG `-hier` / `-elfile -excl_strict` flow and its Matrix FSM
  exclusions remain in the current Makefile/waiver list; their aggregate
  coverage percentages are not refreshed by this focused P1 run.

**VC Formal evidence recorded for this worktree**:
  - **Matrix FSM guards** (`make -C dv/block/compute/matrix/formal`):
    **5/5 `PROVEN` + 2/2 `COVERED`** (exit 0).
  - **Parallel Compute Dispatcher** (`make -C dv/subsystem/tensor_datapath/formal dispatcher-pairs TIMEOUT=600`):
    added `ap_same_engine_mutual_exclusion`, `ap_completion_in_order_retirement`,
    and `ap_abort_drains_all_engines_idle` -> **`PARALLEL_DISPATCHER_PAIRS_FORMAL_PASS`**
    (**8/8 `PROVEN` + 7/7 `non_vacuous` + 23/23 `COVERED`**).
  - **FP Core**: canonical (`make -C dv/block/compute/fp/formal run`) **12/12 `PROVEN`
    + 2/2 `COVERED`**; full-domain writeback exclusion (`parity-full-writeback-domain`)
    **1/1 `PROVEN` + `non_vacuous` + 2/2 `COVERED`**. Unbounded
    `ap_parity_progress_stays_before_cutoff` remains inconclusive within the 150s–180s
    probe budget and is not claimed as closed.

## Formal property expansion — 2026-12-01

Expanded the dispatcher, command-processor completion writer, and SPAD arbiter
formal harnesses with queue-capacity and retirement ownership checks, abort
drain/error-priority checks, four-word completion commit and stall stability,
completion-writer reset-epoch clearing, response-owner checks, and bounded
fairness for the core, banked/CNM, and DMA admission classes. The dispatcher
also checks launch-to-accepted-descriptor correspondence and Task ID mapping.
The CP harness explicitly ties off the newly added dependency-event inputs.

- Pre-expansion VC Formal log for the dispatcher proves 14 assertions, finds 12
  non-vacuous antecedents, and covers all 23 engine-pair/abort scenarios. The
  three added launch correspondence/Task ID assertions raise the checked gate
  to 17 proven and 15 non-vacuous. The current-tree rerun
  `make dispatcher-pairs OUT=/tmp/nmaforge_formal_dispatcher_final_20261201 TIMEOUT=600`
  could not acquire a VC Formal license, so those final three assertions remain
  unverified. The updated Makefile gate requires the full 17/15/23 result.
- The CP completion writer's four-word completion and stalled-payload checks
  are covered by the prior 9/9 proof log, with 9/9 non-vacuous assertions and
  3/3 covers. The subsequently added reset-epoch property raises the gate to
  10/10. Its current-tree command
  `make completion-ownership VCF=/opt/Synopsys/vc_formal/V-2023.12-SP2/bin/vcf OUT=/tmp/nmaforge_formal_cp_completion_final_20261201 TIMEOUT=300`
  could not acquire a VC Formal license; reset-epoch clearing is unverified.
- SPAD arbiter decode/owner/fairness checks passed in the refined harness with
  14/14 proven, 13/13 non-vacuous, and 5/5 covers. Matrix FSM guards passed
  with 5/5 proven, 5/5 non-vacuous, and 2/2 covers. These are pre-layout RTL
  proofs under their harness assumptions, including bounded arbitration
  fairness assumptions; they are not whole-chip formal closure.
- The full-domain FP parity-progress run
  `make -C dv/block/compute/fp/formal parity-full-progress-assume OUT=/tmp/nmaforge_formal_fp_progress_20261201`
  ended by `SIGTERM` while checking the progress assertion. It produced no
  final proof result and is recorded as inconclusive. The separate canonical
  FP and full-domain writeback-exclusion proof results above remain valid.

VC Formal V-2023.12-SP2 license connectivity was unavailable during the final
dispatcher and CP reruns. The unresolved properties must be rerun after the
license endpoint is reachable; no complete dispatcher/CP proof pass is claimed.

## Fix `axi_desc_fetch` early-beat `RLAST` drain defect (`A10-BUG-008`) — 2026-11-30

Fixed the external descriptor fetch AXI4 read-burst drain defect previously
caught by the P0 reactive test and recorded it as `A10-BUG-008` in
`docs/verification/A10_BUG_REGISTER.md` (VCS/SpyGlass `V-2023.12-SP1`,
pre-layout RTL):

- **Root Cause & Pre-Fix Reproduction**:
  - In `rtl/control/descriptor/axi_desc_fetch.v`, receiving a non-OKAY
    `m_axi_rresp` on beat 0/1/2 caused `DATA -> DONE -> IDLE` immediately
    without draining remaining beats of the 4-beat `ARID=0` burst through
    `m_axi_rlast`, dropping `m_axi_rready` and wedging the AXI4 read channel.
  - Reproduced on commit `a117c153` with `make -C dv/uvm/sim uvm_p0_vseq_reactive`
    after sweeping `DECERR`/`SLVERR` across beats 0..3: failed with
    `UVM_FATAL [P0_DMA_TIMEOUT]` at 142.68 µs during the subsequent DMA read.
- **RTL & DV Fix**:
  - Updated `rtl/control/descriptor/axi_desc_fetch.v` to latch sticky `error <= 1'b1`
    on any beat/protocol error (`beat_err`) and keep `DATA` active (`m_axi_rready=1`
    for `m_axi_rid==4'd0`, `busy=1`) until `m_axi_rlast` is consumed before entering
    `DONE -> IDLE`; separated `beat_r` next-value logic into combinational wires
    (`beat_advance`/`beat_next`) so SpyGlass lint stays at 0 reported warnings with
    no new waiver.
  - Updated `dv/uvm/tests/sequences/ai_p0_vseq_reactive_seq.svh` Phase 2 to sweep
    beats 0..3 (`DECERR`/`SLVERR`) without reset and `dv/uvm/tests/sequences/ai_p1_system_stress_seq.svh`
    Phase 3d to inject beat-0 `DECERR` followed immediately by a healthy external
    descriptor fetch without reset.
- **Verification**:
  - `make -C dv/uvm/sim uvm_p0_vseq_reactive`: PASS (`UVM_WARNING/ERROR/FATAL = 0/0/0`,
    `[P0_DECERR_IRQ_PASS]`, `[P0_VSEQ_REACTIVE_PASS]`).
  - `make -C dv/uvm/sim uvm_p1_system_stress`: PASS (`UVM_WARNING/ERROR/FATAL = 0/0/0`,
    `[P1_FAULT_CROSS_PASS]`, `[P1_SYSTEM_STRESS_PASS]`, `boundary_cov=100.0%`).
  - `make -C dv/subsystem/top_smoke/sim ai_smoke`: `TEST PASS` (541.89 µs).
  - `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345`:
    `TEST PASS` (686.29 µs).
  - `cd dv/spyglass && ./run_spyglass_a8.sh lint`: PASS (`0 Fatals, 0 Errors,
    0 Reported Warnings, 31 Waived Warnings, increases=0`).

## P1 system stress & P2 DUT-only coverage / VC Formal closure — 2026-11-30

Completed P1 system-level stress/cross-coverage additions and P2 DUT-only URG
coverage filtering + VC Formal verification on the post-Lint/CDC/port-cleanup
RTL (VCS `V-2023.12-SP1_Full64`, VC Formal `V-2023.12-SP2`, pre-layout RTL):

- **P1 System Stress & Cross Coverage**:
  - Added `dv/uvm/env/coverage/ai_system_stress_coverage.svh`,
    `dv/uvm/tests/sequences/ai_p1_system_stress_seq.svh`, and
    `dv/uvm/tests/e2e/ai_p1_system_stress_test.svh` (`make -C dv/uvm/sim uvm_p1_system_stress`).
  - Covers external DDR CMDQ + multi-engine interleave + CMDQ/CPLQ ring wrap +
    CPLQ full backpressure + partial host `WSTRB` + IRQ W1C, DMA 4 KiB crossing +
    narrow 32-bit burst + 4-outstanding OoO `RID` return, fault × engine × recovery
    cross (illegal opcode, SPAD write protection, DMA AXI `SLVERR`, external
    descriptor `DECERR`, watchdog, SW abort, warm reset), plus seed-driven
    randomized stress rounds (`boundary_cov=100.0%`).
- **P2 DUT-Only URG Coverage Flow**:
  - Added `dv/uvm/sim/dut_only_cov.hier` (filters strictly to `tb_ai_accel_uvm.dut`,
    excluding TB, UVM, DDR model, Verdi helper module, and `u_whitebox_probe`) and
    auditable `dv/uvm/sim/dut_cov_waivers.el`.
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_dut_only_cov_run2`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across 7 top-level UVM tests (`ral_sanity`,
    `p0_reactive`, 2-seed `p1_stress`, `mixed_e2e`, `macro_e2e`, `cluster_e2e`),
    all `UVM_WARNING/ERROR/FATAL = 0/0/0`.
    DUT-only (`tb_ai_accel_uvm.dut`) metrics: Line `77.81%`, Cond `70.89%`,
    Toggle `64.65%`, FSM `36.06%`, Branch `70.15%`, Assert `100.00%`, Group `84.32%`.
- **P2 VC Formal Proofs (on current post-Lint RTL)**:
  - Matrix FSM guards (`make -C dv/block/compute/matrix/formal`): **5/5 `PROVEN` + 2/2 `COVERED`** (exit 0).
  - Parallel Compute Dispatcher (`make -C dv/subsystem/tensor_datapath/formal dispatcher-pairs TIMEOUT=600`):
    **`PARALLEL_DISPATCHER_PAIRS_FORMAL_PASS`** (**5/5 `PROVEN` + 4/4 `non_vacuous` + 23/23 `COVERED`**).
  - FP Core canonical (`make -C dv/block/compute/fp/formal run`): **12/12 `PROVEN` + 2/2 `COVERED`** (exit 0).

## P0 system UVM platform upgrade — 2026-11-30

Completed P0 system-level UVM architecture upgrades under `dv/uvm/` (VCS
V-2023.12-SP1_Full64, pre-layout RTL):

- **UVM RAL (`ai_accel_reg_block`)**: Added `dv/uvm/env/ral/ai_axil_reg_adapter.svh`
  and `dv/uvm/env/ral/ai_accel_reg_block.svh` covering all 95 CSRs (`0x000`–`0x1B0`)
  with explicit `uvm_reg_predictor` integration in `ai_accel_env`. Added
  `make -C dv/uvm/sim uvm_ral_sanity` (`ai_ral_sanity_test`: standard
  `uvm_reg_hw_reset_seq` across 95 CSRs, `uvm_reg_bit_bash_seq` across 59 RW CSRs,
  RO write-protection SLVERR, unmapped address SLVERR, and partial WSTRB SLVERR).
- **Reactive AXI4 Slave Agent & Virtual Sequencer**: Added `ai_axi4_slave_item`,
  `ai_axi4_slave_sequencer`, `ai_axi4_slave_driver`, `ai_sys_ctrl_if`, and
  `ai_accel_virtual_sequencer`, plus opt-in legal AXI4 OoO `RID` return and
  `SLVERR`/`DECERR` injection in `dv/block/dma/env/axi_memory_model.sv`. Added
  `make -C dv/uvm/sim uvm_p0_vseq_reactive` (`ai_p0_vseq_reactive_test`: 256-word
  4-outstanding OoO DMA load/store with `ooo_swaps=2`, external descriptor
  `DECERR` + `IRQ` + RAL W1C clear, and `sys_vif` warm-reset recovery).
- **Standalone Whitebox `bind` Probe**: Extracted all `dut.*` internal probes and
  SVAs from `dv/uvm/tb/tb_ai_accel_uvm.sv` into `dv/uvm/tb/ai_accel_whitebox_bind.sv`
  (guarded by `` `ifndef GATE_SIM ``) so `tb_ai_accel_uvm` binds strictly to the
  standard chip-IP port boundary.
- **Verification**: All 6 top-level UVM tests passed with `UVM_WARNING/ERROR/FATAL = 0/0/0`:
  `ai_version_smoke_test`, `ai_ral_sanity_test`, `ai_p0_vseq_reactive_test`,
  `ai_mixed_precision_ddr_e2e_test`, `ai_external_macro_ddr_e2e_test`, and
  `ai_compute_cluster_e2e_test` (seed `20261025`, `checked_words=5368`,
  `mismatches=0`, `focused_compute_cg_applicable=100.0%`).
- **RTL Finding Caught by P0 Reactive Test**: `rtl/control/descriptor/axi_desc_fetch.v:42`
  exits `DATA -> DONE -> IDLE` immediately on a non-OKAY response on beat 0/1/2
  without draining remaining beats through `m_axi_rlast`, which can stall an AXI4
  slave on subsequent transactions. Tracked for dedicated RTL fix + regression.

## Top-level IP boundary port cleanup — 2026-11-30

Removed the 11 non-ABI debug/observability output ports from `rtl/top/ai_accel_top.v`
(`cmdq_desc_base`, `doorbell_pulse`, `launch_task_id`, 6 `cnm_*` counters, and
`dma_rd_outstanding_live` / `dma_rd_highwater_live`) so the chip-IP boundary exposes
only standard `aclk`/`aresetn`, `S_AXI`, `M_AXI`, and `irq` ports.

- Updated top-level instantiations and SVA taps in `dv/subsystem/top_smoke/tb/tb_ai_accel_smoke.sv`,
  `dv/uvm/tb/tb_ai_accel_uvm.sv`, and `fpga/xilinx_a7_100t/rtl/fpga_ai_accel_smoke_top.v`
  (SVA taps now connect directly to `dut.submit` and `dut.fetch_base[31:0]`).
- Sub-block observability outputs remain intact for block/subsystem testbenches; the
  10 intentional top-level unconnected instance outputs (`W287b`) are scoped with
  exact file/DU/message waivers (0 regex/wildcard) in `dv/spyglass/a8_lint_waivers.swl`.
- Verification (pre-layout RTL, SpyGlass/VCS V-2023.12-SP1):
  - `cd dv/spyglass && ./run_spyglass_a8.sh all`: exit 0 (`lint/lint_rtl`,
    `cdc/cdc_verify_struct`, `rdc/rdc_verify_struct` all 0 Error / 0 Reported Warning;
    `lint_baseline.json` locked at 0 with `increases=0`).
  - `cd dv/subsystem/top_smoke/sim && make ai_smoke`: `TEST PASS` (541.89 us).
  - `cd dv/subsystem/top_smoke/sim && make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`: `TEST PASS` (686.29 us).
  - `cd dv/uvm/sim && make uvm_mixed_precision_ddr_e2e`: PASS (`UVM_WARNING/ERROR/FATAL = 0/0/0`).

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
