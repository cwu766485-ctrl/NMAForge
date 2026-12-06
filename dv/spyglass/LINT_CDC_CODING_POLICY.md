# Lint and CDC Coding Policy

## Scope

This policy covers the Product Top lint/CDC projects and the experimental dual-clock
command-path CDC project using SpyGlass V-2023.12-SP1. The Product Top report uses
`VCS` behavioral memory and the analysis-only `SPAD_WORDS_PER_BANK=256` override. It is
not full-capacity SRAM signoff evidence. RDC is tracked separately in
[RDC_STATUS_ZH.md](../../docs/verification/RDC_STATUS_ZH.md).

## Sequential coding

- Make a register's assignment priority explicit. Before consolidating nonblocking
  assignments, identify all simultaneous events and preserve their original final-write
  priority.
- For sticky status registers, document software clear versus event priority and test
  same-cycle clear/event combinations.
- Keep memory/data-array write ports in clocked data logic. When removing async reset from
  an array write cone, verify reset-state control, request ownership, stale response
  handling, and that every legal transaction initializes data before reading it.
- Do not convert a simple FSM to two-process style solely to reduce lint count. A conversion
  must preserve reset behavior, illegal-state recovery, output registration, latency and
  handshake behavior.
- Tasks that mutate module state need a documented call sequence and explicit priority.
  Convert them to functions or explicit outputs only when that clarifies ownership without
  changing execution order.

## Reset and CDC

- Product `aresetn` is active-low asynchronous assertion for the single `aclk` domain.
  Integration synchronously deasserts it to `aclk` or meets recovery/removal timing, and
  holds functional traffic until a clock edge has reinitialized state. Product RTL contains
  no reset synchronizer.
- A same-domain `Reset_sync04` finding requires cone inspection. Do not add a synchronizer
  only to silence the rule. Keep it open until an independent methodology review accepts a
  narrow disposition.
- A reset-to-enable lint warning requires inspection of the actual endpoint, not only the
  reported source-flop attribution. Array writes may be separated from async reset when
  transaction-valid state and initialization ordering prove the data is not consumed stale.
- A disabled CDC check is `NOT_CHECKED`. A partially-proved property is open until proven
  within the intended assumptions and depth or supplemented by a reviewed proof. Finite
  simulation does not constitute exhaustive formal evidence.
- For Gray pointer buses, retain source encoding checks, synchronizer structure and FIFO
  functional properties. Add implementation-specific max-delay and bus-skew constraints
  when the crossing is integrated into a physical product.

## Warning and waiver disposition

Every baseline and final message is represented in `lint_disposition.csv` or
`cdc_disposition.csv` with its rule, source location or path, disposition, rationale,
evidence and review status. Allowed values are `FIXED_RTL`, `FIXED_CODING_STYLE`,
`FIXED_CONSTRAINT`, `WAIVED_STYLE`, `WAIVED_PROVEN_SAFE`,
`TOOL_CLASSIFICATION_LIMITATION`, `NOT_CHECKED`, and `OPEN`.

Waivers must be instance/path scoped, technically justified and independently reviewed.
No wildcard or rule-wide waiver is allowed. The 56 W426 messages currently waived by the
existing dispatcher line-block pragma are retained in the raw-warning totals and remain
pending independent review. They are not counted as new Round 2 approvals.

Round 3 (2026-11-30) closed all remaining open Product Top lint, Product CDC, Product RDC,
and Dual-Clock RDC warnings, and formally proved the dual-clock Gray and data-hold properties:
- Product Top `lint/lint_rtl`: **0 Fatal, 0 Error, 0 Reported Warnings, 21 Waived (`STARC05-2.11.3.1`)**,
  with `dv/spyglass/lint_baseline.json` locked to `0` warnings and `0` regex/wildcard waivers in
  `dv/spyglass/a8_lint_waivers.swl`. All 56 `W426` task warnings were eliminated in RTL and the
  in-source pragma was removed.
- Product Top `cdc/cdc_verify_struct`: **0 Error, 0 Warning** (`filter_unused_synchronizer`
  restored under `a8_static.prj` and external synchronous reset-release documented in `SPEC_ZH.md`).
- Product Top `rdc/rdc_verify_struct`: **0 Error, 0 Warning** (`report_all_reset_cross no` excludes
  32,768 behavioral SRAM `aresetn -> NULL` flops while verifying zero multi-reset crossings).
- Dual-Clock `cdc_dual_clock`: `Ac_conv01 = 0`, `cdc/cdc_verify` **4/4 `Ac_conv04` PROVED**,
  **2/2 `Ac_cdc01a` PROVED**, 0 failures; the two bounded `Ac_datahold01a` checks are supplemented
  by VC Formal V-2023.12-SP2 **12/12 unbounded `PROVEN` + 6/6 `COVERED`** in
  `dv/block/cdc/formal/run_cdc_datahold.tcl`.
- Dual-Clock `rdc/rdc_verify_struct`: **0 Error, 0 Warning** (keeping `report_all_reset_cross yes`
  with exact `reset_filter_path` on `command_fifo.mem` and `completion_fifo.mem`).
These results remain pre-layout / pre-signoff RTL evidence (`SPAD_WORDS_PER_BANK=256`, `VCS`
behavioral RAM). See `docs/archive/verification_history/NMAFORGE_V15_CDC_LINT_FINAL_CLOSURE.md` for full details.
