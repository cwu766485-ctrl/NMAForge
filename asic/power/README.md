# power/ — power analysis

Status (2026-12-08): no SAIF-annotated power has been run on the current
`asic/run.sh` netlists. The DC compile reports a vectorless estimate
(`asic/out/<run>/reports/power_vectorless.rpt`), which is for debugging only.

| File | Status |
|---|---|
| `normalize_saif_root.py` | Current. Rewrites the SAIF root from the testbench to `ai_accel_top`; used by `make ai_smoke_saif` in `dv/subsystem/top_smoke/sim`. |
| `report_saif_power.tcl` | Legacy. Written for the retired `syn/` DC flow (`TSMC28_STDCELL_DB`, `CIMFORGE_*` variables, a DDC checkpoint); not wired to `asic/run.sh`. |
| `upf/ai_accel_top_experimental.upf` | Intent draft only; no isolation cells are available in the local libraries, see the library table in [the low-power plan](../../docs/architecture/SYSTEM_LOW_POWER_PLAN_ZH.md). |

Next step: SAIF from a real workload (decode or DeiT program) annotated in
PrimeTime on the accepted netlist; see the low-power plan.
