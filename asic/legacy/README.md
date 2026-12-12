# asic/legacy — earlier block-level DC scripts

The public NMAForge repository does not include foundry libraries, SRAM macro
models, technology-specific macro wrappers, DC setup files or generated PPA
artefacts. Those files are license- and NDA-controlled and are ignored.

These scripts predate the current flow in [`asic/`](../README.md):
`run_round7_matrix_synth.*` (Matrix array or core) and
`run_compute_cluster_round5.tcl` (compute cluster or Matrix core). `report_saif_power.tcl` is the SAIF power script of the retired `syn/`
flow; the current one is `asic/power/pt_power.tcl`. The
historical, sanitized result in
[`TSMC28_SYNTHESIS_REPORT.md`](../../docs/verification/TSMC28_SYNTHESIS_REPORT.md)
also predates the current flow and does not describe the current RTL. Use `asic/run.sh` for new runs,
including `NMA_TOP=ai_accel_compute_cluster` for the compute cluster.
