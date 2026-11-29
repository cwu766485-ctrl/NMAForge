# NMAForge V1.5 CDC/RDC Round 1

## Scope and source state

- Branch: `integration/nmaforge-v1.5_lint_cdc_rdc`
- Baseline: `1eb6daab03beb9463c7b74cefa532a39ece8a3d3`
- Final commit: `e8d1f305a4037674f99234224039088128e4ca71` (report metadata commit follows)
- Tool host: Rocky Linux 8.10, SpyGlass/VCS V-2023.12-SP1
- Product RTL changes in this round: none. The round closes analysis and verification
  dispositions without changing compute datapaths, SPAD capacity, ABI, FIFO architecture,
  or benchmark behavior.

The worktree was checked before the round. Existing untracked `novas.conf` and `novas.rc`
were preserved and are not part of this change.

## Reset contract and inventory

The product top uses one active-low asynchronous reset, `aresetn`, for the single `aclk`
domain. Reset assertion is asynchronous and may interrupt an active transaction. Reset
deassertion is supported while `aclk` is running. Functional traffic resumes only after
the first active clock edge has reinitialized state. The contract requires AXI masters to
return to idle, stale R/B responses to be discarded by reset state, command processing to
abort in-flight work, completion state and ownership metadata to clear, and SRAM validity
to be re-established by normal initialization. The dual-clock command path retains its
separate local resets and asynchronous FIFO flush semantics.

The Product Top reset consumers cover AXI-Lite register/control state, command and
completion queues, descriptor fetch, DMA lifecycle and outstanding trackers, the sole
SPAD arbiter and response demux, compute/SPAD ownership, all compute engine state,
performance counters, and the AXI master fabric. The reset inventory was extracted from
the `rtl/top`, `rtl/control`, `rtl/dma`, `rtl/memory`, and `rtl/compute` cones. No reset
consumer was found in a different clock domain inside the Product Top.

## Finding root causes

### Product CDC Reset_sync04

SpyGlass reports one structural warning with two endpoints. In
`rtl/memory/ai_spad_arbiter.v`, `accept_error_d` is an `aclk`-domain request-time
protection/error capture register reset to zero. It feeds the registered response error
path and captures `spad_error` or `spad_line_error` only on a local accepted request.
In `rtl/top/fabric/compute/ai_compute_spad_mux.v`,
`response_owner_valid_d_r` is an `aclk`-domain accepted-read ownership register reset to
zero. It feeds the registered response owner state. Both paths use the same top-level
`aresetn` in the same clock domain. They are duplicated reset uses reported as reset
synchronization by the rule, not unsafe deassertion and not reset-as-data crossings.

No reset synchronizer was added. The RTL is consistent with the supported asynchronous
assertion and clocked release contract. The precise disposition is a tool-classification
limitation for same-domain reset consumers, retained as an open warning until a
methodology-specific narrow disposition is accepted.

### AsyncResetOtherUse

The remaining lint warning is reported on the matrix FIFO enable cone. The source flop is
`ai_accel_top.compute_cluster_u.banked_core_u.lc0.src0_r[0]` in
`rtl/compute/cnm/ai_bank_local_controller.v:84`. The reported destination is
`read_response_meta_fifo_reg[3][0].EN` in `rtl/compute/matrix/ai_tensor_matrix_core.v:594`.
SpyGlass classifies the `aresetn` expression used in that synchronous enable cone as a
non-reset use. The register itself has a conventional asynchronous reset and remains in
the same `aclk` domain. This is a reset/data classification issue, not a DMA reset
crossing or an unsafe reset synchronizer. No RTL change is justified under the round
constraints. The finding remains explicitly open.

## CDC results

Command used:

```text
cd dv/spyglass
PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin bash ./run_spyglass_a8.sh cdc
```

Product CDC setup completed with 0 errors, 0 warnings, and 9 infos. Structural CDC
completed with 0 errors, 1 `Reset_sync04` warning, and 37 infos. Unsynchronized crossings
and convergence violations were both zero. No advanced rule that was unavailable in the
installed license was reported as passed.

The dual-clock project remains at 0 errors and 4 `Ac_conv04` warnings. All four warnings
are Gray-encoding checks whose message states `Gray encoding check:DISABLED` for the
command/completion FIFO pointer buses. The FIFO RTL, two-stage pointer synchronizers,
SVA, random test, reset test, and independent command-path test provide functional
evidence. They do not replace the disabled advanced checker.

## Lint results

The current lint evidence is 0 errors, 343 warnings, and 3 infos with exit status 0 and
`baseline=397; increases=0`. The remaining warning classes are `W415a=141`,
`InitValUsingNBA=124`, `W426=56`, `SepStateNextLogic=21`, and one
`AsyncResetOtherUse`. No broad waiver or rule suppression was added. Existing P1/P2
cleanup remains intact, including `W287b=0` and `W528=0` in the current report.

## RDC bring-up

Three minimal SpyGlass V-2023.12-SP1 projects were added under
`dv/spyglass/rdc_sanity/` and run with `rdc/rdc_verify_struct`.

| Project | Ar_resetcross01 | Result | Wall/user/system | Max RSS | Swap |
|---|---:|---|---|---:|---:|
| clean | 0 | 0 errors, 0 warnings, 8 infos | 15.02 s / 7.41 s / 3.15 s | 636324 KB | 0 |
| unsafe | 1 | 1 error, 0 warnings, 9 infos | 9.90 s / 7.61 s / 1.58 s | 636144 KB | 0 |
| corrected | 0 | 0 errors, 0 warnings, 8 infos | 11.09 s / 7.58 s / 1.79 s | 636588 KB | 0 |

The unsafe project reports an unsynchronized crossing from `rdc_unsafe.source_q`
(`reset_a_n`) to `rdc_unsafe.q` (`reset_b_n`). The corrected project removes that
violation. This proves the installed methodology executes `Ar_resetcross01` and
distinguishes unsafe from corrected reset-domain logic.

Product Top RDC was started with a 300 second timeout. Elaboration and flattening
completed, then execution stopped in `Ar_resetcross01` with no completed report and exit
124. The partial log and generated setup files are retained as evidence. Product Top RDC
is therefore unresolved, not PASS or FAIL. Block-level RDC for DMA, SPAD Arbiter,
Compute SPAD Mux, and Command Processor is deferred until the top-level runtime issue is
isolated or a smaller project configuration is approved.

## Regression evidence

- `cd dv/subsystem/top_smoke/sim && make ai_smoke`: PASS, `TEST PASS`.
- `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`: PASS, `TEST PASS`.
- `make ai_spad_arb_run`: PASS, including fairness, protection-error alignment, and
  10,000-cycle seeded mode.
- `make ai_async_fifo ai_async_fifo_random ai_async_fifo_reset`: PASS. Random FIFO
  accepted/received was 256/256 and reset corner case passed.
- Control UVM compile and regression were launched with VCS/UVM 1.2. The completed control
  test set (`control_busy_abort_test`, `control_random_rw_test`, `control_ral_access_test`,
  `control_reset_version_test`, `control_register_file_test`, `control_protocol_test`,
  `control_irq_error_test`, `control_inflight_reset_test`, and
  `control_channel_backpressure_test`) reported zero UVM warnings, errors, and fatals.
- DMA standalone `ai_dma_run` did not compile because its Makefile target omits the four
  helper RTL files that the DMA UVM filelist includes. This is a test-entry-point issue,
  not a product RTL failure. DMA UVM was run with the full block filelist and completed
  successfully. The configuration-error, backpressure, reset, and functional/random tests
  reported zero UVM warnings, errors, and fatals. The functional random test completed 20
  cases with 20 scoreboard passes and 70.00% command functional coverage.

## Remaining blockers

1. Same-domain `Reset_sync04` disposition is still open.
2. Four dual-clock `Ac_conv04` checks remain disabled by the available advanced CDC
   methodology/license.
3. `AsyncResetOtherUse` remains a precise tool classification finding.
4. Product Top `Ar_resetcross01` does not complete within 300 seconds. No full Product
   Top RDC claim is made.
5. Warning closure for the remaining 343 lint warnings is outside this reset/CDC/RDC
   bring-up round and requires rule-by-rule coding review.

## Round 2 plan

Use the three sanity projects as a regression guard, then split RDC by hierarchy and
profile each block before attempting Product Top again. Obtain the advanced CDC/RDC
licenses or an approved methodology configuration for Gray and reset-cross rules. Close
the same-domain reset warnings with a reviewed narrow disposition or a demonstrably
equivalent reset coding pattern. Continue lint convergence by rule and owner, beginning
with `W415a` and `InitValUsingNBA`, while rerunning smoke, seeded regression, SPAD, DMA,
FIFO, and control-path tests after each behavioral change.
