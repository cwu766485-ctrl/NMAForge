# Lint and CDC Coding Policy

## Scope

This policy covers the Product Top lint/CDC projects and the experimental dual-clock
command-path CDC project using SpyGlass V-2023.12-SP1. The Product Top report uses
`VCS` behavioral memory and the analysis-only `SPAD_WORDS_PER_BANK=256` override. It is
not full-capacity SRAM signoff evidence. RDC is tracked separately and was not run for
the Round 2 closure.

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

Round 2 reduced the raw Product Top lint warning count from 343 to 315. The report has 259
reported warnings and 56 waived warnings, zero errors, and three infos. Product CDC has
one open `Reset_sync04`. The original dual CDC run had four structurally disabled Gray
checks, two partially-proved Gray checks, one partially-proved `Ac_cdc01a`, and two
partially-proved `Ac_datahold01a` checks. A single follow-up without Gray-bus stop/filter
constraints reduced the structural Gray rows to two, exposed one `Ac_conv01` warning, and
produced three proved plus three partially-proved advanced properties. The two remaining
structural rows are still `DISABLED`; the new convergence attribution remains open. These
are not closure or signoff claims. See
`docs/verification/NMAFORGE_V15_CDC_LINT_FINAL_CLOSURE.md` and the archived reports under
`evidence/round2/` for the exact source state and tool results.
