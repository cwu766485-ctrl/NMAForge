# Round 2 SpyGlass Evidence

SpyGlass version: V-2023.12-SP1. The clean baseline runs use detached commit
`5b00716c57bbca1c92c0524f0177060e9d95b686`. Final runs use RTL commit
`88816090338ace075ae0bb4f8516728a3a83fb7e`.

All runs used the checked-in project and constraints in `dv/spyglass`. Product Top lint
and CDC used the project parameter override `SPAD_WORDS_PER_BANK=256` and the behavioral
RAM view selected by `VCS`. Dual CDC used the project's unrelated 11 ns/17 ns clocks and
separate resets. The Product Top reset is modeled as active-low asynchronous assertion.

The exact manifests and execution configuration at the final RTL commit have these
SHA-256 identities:

| File | SHA-256 |
|---|---|
| `dv/spyglass/a8_rtl.f` | `e29329254e52b70c521d74e528c00bff8001dbeb6ef2dfae1fccf10e0a09e1ed` |
| `dv/spyglass/cdc_dual_clock_rtl.f` | `f1f6b150ea6484122ef8fec5d01c9b3c85a34279daf8e8e3f010242f84a8d90a` |
| `dv/spyglass/a8_static.prj` | `02dc216e58600cc8ecf286968c850b04478f84216533cb874d3b1f8cf43bb705` |
| `dv/spyglass/cdc_dual_clock.prj` | `96e37a92f27985974b979ea058b00da61fbbc00d92f1ac342cadad662fc29338` |
| `dv/spyglass/a8_constraints.sgdc` | `3f1f041d4897032810dbf3193be8275ddd3f413195434863260c1ea674e52911` |
| `dv/spyglass/cdc_dual_clock_constraints.sgdc` at the original Round 2 final run | `9d7162add95431f9420cbd4356e10911b5b81001771684b7ab04b6a18465e0aa` |
| `dv/spyglass/run_spyglass_a8.sh` | `8bbac2c0ea0cde8a7761c86bb44d35e77c00a6aca562d9511264a7b18480a540` |
| `dv/spyglass/lint_baseline.json` | `81de613edbcec155a091bb52595268b2712a32be384c8a3462c15fc50b4e6833` |

Commands were run from `dv/spyglass` with
`PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH`:

```text
./run_spyglass_a8.sh lint
./run_spyglass_a8.sh cdc
./run_spyglass_a8.sh dual_cdc
```

Baseline versions are named with `baseline`. Final versions use the goal names from the
script. Each `moresimple.rpt` is the unfiltered finding report for its goal. Each
`CDC-report.rpt` records structural metrics. `waiver.rpt` records the existing exact
dispatcher W426 source pragma. `adv_cdc.rpt` records the bounded-property outcomes for the
dual-clock `cdc_verify` goal. Report files retain their native tool headers and timestamps.

The Product Top final lint report has 259 reported warning messages, 56 waived W426
messages, zero errors, and three infos. Product structural CDC has one Reset_sync04 warning,
zero unsynchronized crossings, and zero convergence violations. Dual structural CDC has
four Gray encoding checks explicitly marked DISABLED. Dual advanced CDC has five warnings,
including partially-proved properties. These reports do not establish full CDC closure or
RDC signoff.

## One-try Gray filter removal follow-up

After those reports were archived, the exact Gray synchronizer `no_convergence_check` and
`cdc_filter_coherency` constraints were removed once and `./run_spyglass_a8.sh dual_cdc`
was run once on the same RTL. The follow-up SGDC SHA-256 is
`43fc3224e4af8a1190a6233fbcb666d5235ada904727dc4e919e5c3a586a57b7`. Native structural
and advanced reports and their `Ac_conv01`/`Ac_conv04` CSVs are in
`gray_filter_removal_attempt/`.

Structural CDC reports two remaining `Ac_conv04` checks as `DISABLED` and a new
`Ac_conv01` warning. Advanced CDC reports three proved and three partially-proved
properties with zero failures, one convergence, and four warnings. One Gray property
proved, one remained partial through depth 26 (average 84), both `Ac_cdc01a` properties
proved, and both data-hold properties remained partial through depths 19 and 20. See the
Round 2 closure report for the disposition and the unresolved synchronizer-to-valid path
attribution.
