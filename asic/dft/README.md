# dft/ — Simplified DFT Readiness Audit, Scan & ATPG Proof-of-Concept

Contains the R25 simplified DFT scripts (without modifying the frozen `r17_top_2p5ns_lec_friendly_cg` signoff netlist):

- `dft_trial.tcl` —
  - **Part A (`r17` Readiness Audit)**: Reads `r17_top_2p5ns_lec_friendly_cg/netlist/ai_accel_top.ddc` and runs baseline `dft_drc` (identifies SRAM black-box `TEST-451` and unconnected ICG `TE` `TEST-130` items). Set `NMA_DFT_SKIP_R17=1` to skip Part A once `r17_dft_drc.rpt` is generated.
  - **Part B (Scan + ICG `TE` + ATPG Trial)**: Compiles `ai_int8_compute_core` with `-gate_clock -scan`, connects `test_se` to scan enable and all ICG `TE` pins, runs `insert_dft` + post-scan `dft_drc`, and exports `.v` / `.spf` under `asic/out/r25_dft_trial/`.
- `tmax_atpg.tcl` — Runs Synopsys TestMAX DRC + stuck-at ATPG (`run_atpg -auto_compression`) on the scan-inserted netlist.
- `run_dft_trial.sh` — Entry script (`timeout 300s` per tool stage).

## Usage

```sh
# Full R17 audit + scan/ATPG trial
asic/dft/run_dft_trial.sh

# Scan/ATPG trial only (skipping full-chip R17 DRC)
NMA_DFT_SKIP_R17=1 asic/dft/run_dft_trial.sh
```
