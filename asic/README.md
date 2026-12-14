# ASIC synthesis and pre-layout STA

Design Compiler and PrimeTime flow for `ai_accel_top` or any block of it.

| Path | Content |
|---|---|
| `run.sh` | Entry point: `libs`, `elab`, `compile`, `sta`, `sta_audit`, `lec`, `lec_hier`, `power`, `gls` |
| `syn/scripts/dc.tcl` | DC flow (writes SVF and, for PrimePower, a SAIF name map) |
| `syn/scripts/rtl_list.tcl` | ASIC source list, shared by DC, Formality and the ASIC simulation |
| `syn/scripts/sram_lib2db.tcl` | Converts the SRAM Liberty views to `.db` |
| `syn/sdc/ai_accel_top.sdc` | Constraints, shared by DC and PrimeTime |
| `syn/rtl/ai_scratchpad_asic.v` | Scratchpad on single-port 4096x32 SRAMs; replaces `rtl/memory/ai_scratchpad.v` in this flow only |
| `syn/rtl/ai_sram_1rw_asic.v` | `ai_sram_1rw` (SFU operand caches) on 2048x32 / 2048x64 SRAMs; replaces `rtl/memory/ai_sram_1rw.v` in this flow only |
| `syn/rtl/ai_spad_sram_4096x32_model.v` | Simulation model of the SRAM cell |
| `syn/tb/run_spad_checks.sh` | Checks the ASIC scratchpad against the product RTL |
| `sta/pt.tcl` | PrimeTime flow, one corner per run (set `NMA_WRITE_SDF=1` to export SDF) |
| `sta/pt_cg_audit.tcl` | PrimeTime ICG coverage and test-enable audit (`asic/run.sh sta_audit`) |
| `sta/summarize.py` | Summarizes run directories as Markdown |
| `lec/fm.tcl` | Formality, RTL against the netlist with SVF; see [lec/README.md](lec/README.md) |
| `lec/fm_hier.tcl` | Formality hierarchical/blackbox/subdesign flow (`asic/run.sh lec_hier`) |
| `power/` | ASIC-configuration SAIF simulation (`run_workloads.sh`), PrimePower script, LEC/power summary, experimental UPF; see [power/README.md](power/README.md) |
| `gls/` | Port-level functional and optional-SDF gate-level simulation (`asic/run.sh gls`); see [gls/README.md](gls/README.md) |
| `dft/` | Placeholder; no DFT runs yet |
| `legacy/` | Earlier block-level DC scripts (Round 5 compute cluster, Round 7 Matrix) and the old SAIF power script |
| `out/`, `private/` | Run results and private library bindings; ignored by Git |

## Configuration

The ASIC product configuration is the RTL default (512 KiB scratchpad, 16x16
Matrix array, 16-beat DMA bursts) with two parameters set to 0. The flow passes
them at elaboration; the RTL defaults stay 1 for simulation and FPGA.

| Parameter | Effect of 0 |
|---|---|
| `ENABLE_CNM` | No bank-local CNM: opcodes `0x20`/`0x21` complete with `ERR_OP`, `CAP2` reads `0x7ff` |
| `ENABLE_MATRIX_B_CACHE` | No Matrix GEMM B-tile cache (32,768 flops). Results are identical; on the compiled DeiT and GPT-2 programs the cycle cost is 0 to 0.025 % |

`NMA_PARAMS` overrides the list, for example `NMA_PARAMS=ENABLE_CNM=1`. The
defaults apply to `ai_accel_top` only; set `NMA_PARAMS` yourself for
`ai_accel_compute_cluster`.

## Private files

Foundry data stays out of Git. `run.sh` sources `asic/private/env.sh` (ignored, or
set `NMA_PRIVATE_ENV`), which must export:

| Variable | Meaning |
|---|---|
| `NMA_STD_DB_<corner>` | Standard-cell `.db`; corners `SS125 SSM40 TT25 FFM40 FF125` |
| `NMA_SRAM_LIB_<corner>`, `NMA_SRAM_DB_<corner>` | SRAM Liberty inputs and converted `.db` files, space-separated lists |
| `NMA_SRAM_DB_DIR` | Where `libs` writes the `.db` files |
| `NMA_SRAM_MACRO` | Macro cell names, space-separated |
| `NMA_SRAM_WRAPPER` | Verilog file defining `ai_spad_sram_4096x32`, `ai_sram_2048x32` and `ai_sram_2048x64` with the macros |
| `NMA_SRAM_VLG` | Macro simulation model (optional, for `run_spad_checks.sh`) |
| `NMA_DRIVING_CELL` | Input driving cell |

## Use

```sh
asic/run.sh libs libs                  # once
asic/syn/tb/run_spad_checks.sh             # VCS, about 2 minutes
asic/run.sh elab    elab_product
NMA_PERIOD_NS=5.0 asic/run.sh compile opt_top_5ns   # slow corner, hours
NMA_PERIOD_NS=5.0 asic/run.sh sta     opt_top_5ns   # five corners
NMA_TOP=ai_accel_compute_cluster NMA_PARAMS=ENABLE_CNM=0,ENABLE_MATRIX_B_CACHE=0 \
  NMA_PERIOD_NS=5.0 asic/run.sh compile cluster_5ns
```

For `ai_accel_top` the default `NMA_PARAMS` is
`ENABLE_CNM=0,ENABLE_MATRIX_B_CACHE=0,DMA_MAX_BURST_BEATS=32`. The 32-beat DMA
burst keeps INT8 weight streaming fed at 400 MHz with a 400 ns DDR latency
(four outstanding reads × 512 B); see `docs/project_update_log.md`, 2026-12-08.

Results go to `asic/out/<run>/` (ignored): `manifest.txt`, `reports/`, `netlist/`,
`sta/<corner>/`. A full-top compile needs about 14 GB of memory, so run one at a
time. Run `sta` with the same `NMA_PERIOD_NS` as `compile`.

## Limits

Timing uses a zero wire-load model, an ideal clock and an ideal reset network. It
is pre-layout evidence, not sign-off.
