# NMAForge documentation

[中文索引](README_ZH.md) · [Repository README](../README.md)

## Current design and verification sources

| Topic | Source |
|---|---|
| **V1.10 Product Baseline & Release** | [Product baseline](PRODUCT_BASELINE.md) · [Release notes](release/RELEASE_NOTES.md) · [Reproducibility](release/REPRODUCIBILITY.md) · [Manifest](release/FINAL_RELEASE_MANIFEST.yaml) |
| Product behavior, register ABI and numerical contracts | [English spec](spec/SPEC.md) · [中文规格](spec/SPEC_ZH.md) · [FP extension spec](spec/FP_EXTENSION_SPEC_ZH.md) · [Naming compatibility](spec/NAMING_COMPATIBILITY.md) |
| RTL ownership and dataflow | [Architecture](architecture/ARCHITECTURE.md) · [Compute Cluster](architecture/COMPUTE_CLUSTER.md) · [Build profiles](architecture/BUILD_PROFILES.md) · [Diagrams and interface notes](architecture/diagram/architecture_findings.md) · [Dual-clock path (experimental)](architecture/CDC_DUAL_CLOCK_INTEGRATION_ZH.md) · [Low-power plan](architecture/SYSTEM_LOW_POWER_PLAN_ZH.md) |
| Compute-engine verification status | [Compute-engine status](verification/COMPUTE_ENGINE_STATUS.md) · [2026-10-21 run evidence](archive/verification_history/COMPUTE_ENGINE_BLOCK_VALIDATION_2026-10-21.md) |
| V1.10 verification closure & traceability | [Verification summary](verification/VERIFICATION_SUMMARY.md) · [Traceability matrix](verification/TRACEABILITY_MATRIX.md) · [Coverage report](verification/COVERAGE_REPORT.md) · [Waiver & risk register](verification/WAIVER_REGISTER.md) · [Verification plan](verification/VPLAN.md) |
| ASIC front-end PPA & audit | [ASIC PPA summary](asic/PPA_SUMMARY.md) · [Cluster PPA](verification/COMPUTE_CLUSTER_PPA_REPORT.md) · [GLS/DFT report](verification/V1.8_GLS_DFT_REPORT.md) · [V1.8 ASIC manifest](verification/V1.8_ASIC_RELEASE_MANIFEST.md) · [Software index](software/README.md) |
| Lint, CDC/RDC and synthesis evidence | [Static analysis](verification/STATIC_ANALYSIS_REPORT.md) · [CDC disposition](verification/CDC_DUAL_CLOCK_DISPOSITION_ZH.md) · [RDC status](verification/RDC_STATUS_ZH.md) · [SpyGlass triage](../dv/spyglass/LINT_TRIAGE.md) · [TSMC28 synthesis (historical)](verification/TSMC28_SYNTHESIS_REPORT.md) · [Pre-synthesis decisions](verification/PRE_SYNTHESIS_DECISIONS.md) |
| Current work and next steps | [Execution frontier](exec-plans/active/execution-frontier.md) · [Update log](project_update_log.md) |
| Board bring-up | [XCZU15EG procedure](verification/XCZU15EG_BRINGUP.md) |
| CNM evaluation and research | [CNM evaluation](architecture/CNM_EVALUATION.md) · [Literature review](architecture/Literature_Review.md) |
| Performance, project experience and release | [Performance/PPA report](architecture/PERFORMANCE_PPA_REPORT_ZH.md) · [Project experience](architecture/PROJECT_EXPERIENCE_ZH.md) · [Public release guide](PUBLIC_RELEASE.md) · [Python environment](PYTHON_ENVIRONMENT.md) |
| RTL learning and safe refactoring | [RTL guide](RTL_GUIDE.md) |

## Directory layout

| Directory | Content |
|---|---|
| `spec/` | Normative behaviour, ABI and numeric contracts |
| `architecture/` | RTL structure, diagrams and architecture studies |
| `verification/` | Current plans, RTMs, status and static-analysis reports |
| `verification/history/` | [Dated run records](archive/verification_history/README.md); evidence, not status |
| `benchmark/`, `design/`, `research/` | Dated performance, design and research reports that later documents or raw data still cite |
| `exec-plans/` | Active frontier and archived plans |
| `compute_cluster/` | [Compute Cluster entry point](compute_cluster/README.md) (index only) |
| `signoff/` | [Sign-off evidence index](signoff/README.md) (pre-layout, not final sign-off) |
| `archive/` | [Historical material](archive/README.md) |

Use the product baseline for the current configuration and tool
status, and the RTM for requirement disposition, instead of treating an old run
snapshot as the latest result.

## Common verification entry points

Run from the repository root unless the command specifies another directory.

| Scope | Command |
|---|---|
| Five compute verification groups | `make -C dv/subsystem/tensor_datapath/sim cluster_regress` |
| Top smoke | `make -C dv/subsystem/top_smoke/sim ai_smoke` |
| Seeded top regression | `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` |
| Control UVM | `make -C dv/block/control/sim uvm_regress` |
| DMA UVM | `make -C dv/block/dma/sim uvm_regress` |
| Top-level UVM platform with DUT-only coverage | `make -C dv/uvm/sim uvm_p2_dut_cov_regress` |
| SpyGlass | `cd dv/spyglass && ./run_spyglass_a8.sh all` |

Check tool availability and use the command's recorded output directory before
starting a long run. Keep generated simulator, coverage, and EDA output outside
the source tree.
