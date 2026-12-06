# Private ASIC-flow overlay

The public NMAForge repository does not include foundry libraries, SRAM macro
models, technology-specific macro wrappers, DC setup files or generated PPA
artefacts. Those files are license- and NDA-controlled and are ignored.

The public evidence in `docs/verification/TSMC28_SYNTHESIS_REPORT.md` is a sanitized,
historical pre-layout result. It does not describe the V1.7 RTL, which has not been
synthesized; see `docs/PRODUCT_BASELINE.md`. To reproduce it internally, maintain a private overlay with
the appropriate standard-cell/SRAM timing views, macro adapter and constraints;
keep all absolute paths and library identifiers outside Git.

The tracked scripts cover blocks only: `run_round7_matrix_synth.*` (Matrix array
or core) and `run_compute_cluster_round5.tcl` (compute cluster or Matrix core).
The full-top runner `run_ai_accel_28nm_dc.sh` is part of the private overlay and
is not in this repository. `../power/upf/` is experimental and not used by the product
build.
