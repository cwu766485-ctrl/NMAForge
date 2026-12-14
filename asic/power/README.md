# power/ — power analysis

Status (2026-12-11): the flow runs end to end on `7bad77d1`. qdma, TT25, 400 MHz,
whole run (79,749 cycles): r16 (no clock gating) 135.9 mW, r15 (DC clock gating)
24.9 mW. Registers annotated 84 %, all nets 14–16 %: **below the acceptance
below**, so these numbers compare r15 with r16 and are not a power figure.
Details in the V1.8 plan, progress table. The DC compile reports a vectorless estimate
(`asic/out/<run>/reports/power_vectorless.rpt`), which is for debugging only.
Plan and acceptance: [V1.8 plan](../../docs/exec-plans/active/v1.8-asic-lec-power.md), section 3.

| File | Status |
|---|---|
| `saif_sim.sh` | SAIF from a VCS run in the ASIC configuration (ASIC memories on the SRAM macro model, `ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, 512 KiB, 400 MHz). Workload `qdma` (flow bring-up). Also `make ai_asic_saif` in `dv/subsystem/top_smoke/sim`. |
| `pt_power.tcl` | PrimePower averaged mode on a DC netlist; started by `asic/run.sh power <run>` |
| `summarize.py` | `NMA_LEC` / `NMA_POWER` result lines of run directories as Markdown |
| `normalize_saif_root.py` | Rewrites the SAIF root from the testbench to `ai_accel_top`; used by `make ai_smoke_saif` (behavioural scratchpad, CNM on: not the ASIC configuration) |
| `upf/ai_accel_top_experimental.upf` | Intent draft only; no isolation cells are available in the local libraries, see the library table in [the low-power plan](../../docs/architecture/SYSTEM_LOW_POWER_PLAN_ZH.md). |

The old `report_saif_power.tcl` (retired `syn/` flow) is in `asic/legacy/`.

## Use

```sh
# 1. SAIF; first run without a window, read the cycle counts in sim.log
asic/power/saif_sim.sh qdma qdma_full
NMA_SAIF_START=<c0> NMA_SAIF_STOP=<c1> asic/power/saif_sim.sh qdma qdma_win
# For a compiler-generated DMA workload containing program.memh and ddr.memh
NMA_COMPILED_DIR=/path/to/program NMA_COMPILED_AXI_WORDS=2097152 \
    asic/power/saif_sim.sh compiled decode_full
# 2. power on a netlist (TT25 by default; NMA_POWER_CORNERS="TT25 FF125")
NMA_SAIF=asic/out/saif/qdma_win/qdma_win.saif NMA_PERIOD_NS=2.5 asic/run.sh power <run>
# 3. summary
python3 asic/power/summarize.py asic/out/<run>
```

- The SAIF is captured by VCS (`$set_gate_level_monitoring("rtl_on", "mda")`,
  `$toggle_start`/`$toggle_stop`/`$toggle_report` in `tb_ai_accel_smoke.sv`,
  enabled by `+SAIF_FILE`; `saif_sim.sh` compiles with `+memcbk`). Without
  `rtl_on` the SAIF holds only module ports; without `mda` and `+memcbk` it has
  no unpacked-array registers (83 % of the map). The full qdma SAIF is about
  570 MB, because the SRAM simulation models' arrays are recorded too over the DUT only, between
  `+SAIF_START_CYCLE` and `+SAIF_STOP_CYCLE` (aclk cycles after reset release,
  stop exclusive). No VCD is written. `<run>.window` records the window.
- `run.sh power` takes the Vt set from the run's manifest, maps RTL names with
  `netlist/ai_accel_top.saif.map` (written by `dc.tcl` from r14 on), and strips
  `tb_ai_accel_smoke/dut` (`NMA_SAIF_STRIP`).
- Reports: `asic/out/<run>/power/<workload>_<corner>/` (`power_hier.rpt`,
  `power_groups.rpt`, `switching_activity.rpt`, `not_annotated.rpt`, ...).

Result line:

```
NMA_POWER run= corner= workload= window_cycles= total_mw= dynamic_mw= leakage_mw= memory_mw= annotated_pct= registers_annotated_pct= saif_map=
```

`memory_mw` is the sum over the SRAM macro instances. Acceptance: registers
annotated ≥ 98 %, all nets ≥ 90 %; below that fix the name mapping rather than
filling in default toggle rates.

## Open items

- `annotated_pct` / `registers_annotated_pct` are parsed from the overview table
  of `report_switching_activity`; compare them with `switching_activity.rpt`.
- Netlists without `saif.map` (r13 and older) give an annotation rate for
  debugging only.
- The remaining 16 % of registers are not annotated yet; check them in
  `not_annotated.rpt` (retimed or renamed registers are the first suspects).
- The SRAM macro output pins keep the default toggle rate (the macro is a black
  box for propagation). Check with PT where the macro input-pin activity comes
  from before quoting `memory_mw`.
- "All nets ≥ 90 %" cannot be met with an RTL SAIF: nets that exist only after
  synthesis get propagated activity. The criterion needs a rewrite.
- Use `compiled` with DMA-loaded decode or DeiT images and set
  `NMA_COMPILED_AXI_WORDS` large enough for the DDR image. Run each workload
  through the ASIC VCS model, check the golden result and select a steady-state
  SAIF window. The legacy Makefile fixtures use smaller scratchpads and some
  back-door preloads. Their bank-array writes do not reach the ASIC SRAM model.
- Limits of every number: pre-layout, zero wire load, ideal clock (no clock-tree
  power), no IR/EM.
