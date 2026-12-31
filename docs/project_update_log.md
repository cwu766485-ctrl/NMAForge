# Project update log

## V1.11 Phase 13 inference experiments — 2026-12-31

Added opt-in M3 batching, resident subgraphs and weight preparation for
both default models. [Verification and reproduction](benchmark/phase13/)
cover Host Mock transactions, XSim SFU tests, A53 cross-compilation and
offline capture validation. VCS was license-blocked. The independent
100 MHz build had no routed verdict at handoff. The new firmware still
requires a board measurement.

## V1.11 RC1b board evidence — 2026-12-31

Published the [2026-12-30 ZU15EG board observations](benchmark/rc1b_20261230/)
and isolated A53 GEMM, inference and profiling sources. The direct GEMM
path reduced model time, but both full forwards remained slower than A53
NEON. Replayed the retained captures offline and checked source hashes.
Ported the XSDB TAP, full-width PC and PS Hello nonce fixes to the V1.11
deployment scripts. Offline checks used `python3 -B test_deploy.py` and
`tclsh test_jtag.tcl CASE` in `fpga/xczu15eg/deployment` (success, wrong_device,
duplicate, bad_pc, timeout, app_fail). No new board or timing run.


## V1.11 Phase 8 and Phase 9 — 2026-12-18

On `nmaforge_v1.11_fpga_prototyping_software_validation`, starting at
`1ebce5e4`, reproduced three RTL failures on VCS+DPI-C+UVM before
fixing the DMA burst planner, DMA abort drain, shared AR arbitration and
associated performance handshake. V1.10 frozen branch stays at
`d6e96311`. Updated configuration manifests and FPGA generics, CNM=0
whitebox/coverage/scoreboard, software regression runner and C tests,
model cache reservation, model layer capture, MMIO routing statistics,
driver wait accounting, and runtime arena checks.

- VCS original seven-gate suite: 300/300 PASS (feature_full).
- VCS Phase 8 strict regression: 100/100 directed + 900/900 random PASS
  (asic_product, 133.9 s including compile). Focused audit 8/8 PASS,
  FPGA-profile RTL smoke 2/2 PASS. Raw pre/post evidence retained locally.
- VCS full default GPT-2 and ViT: both seed 20261218 and 20261219 PASS.
  Per-layer and final logits exact; no UVM mismatches or error completions.
- Host Mock `make -C sw test`, top `make ai_smoke` and
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345` passed.
- Reports: [Phase 8](verification/V1_11_PHASE8_SW_CLOSURE_REPORT.md),
  [Phase 9](verification/V1_11_PHASE9_FULL_MODEL_RTL_REPORT.md),
  [bugs](verification/V1_11_RTL_BUG_TRACKER.md),
  [baseline CSV](benchmark/V1_11_PERFORMANCE_BASELINE.csv).
- Remaining scope: configuration-specific coverage holes, generic
  software external address/queue ownership constraints, new ASIC
  implementation/LEC and actual FPGA board measurements. Phase 10
  DMA runtime optimization and V2.0 multiclock work have not started.


## V1.9 Final Release Audit & Project Closure (`nmaforge-v1.9-asic-functional-release`) — 2026-12-17

Completed final release audit for **NMAForge V1.9 — Pre-layout ASIC Functional Verification Release** on branch `nmaforge_v1.9_asic_gls_final_release` (zero `rtl/` edits):

- **Baseline Provenance Audit**: Confirmed `r17_top_2p5ns_lec_friendly_cg` (`b7dc91be...`) anchors strictly to frozen `7bad77d1` RTL (`dc492e3c...`), while branch HEAD `ce1b7af7` differs in 5 `rtl/` files (`63e446eb...`, not resynthesized). Audited `UNIT_DELAY` macro usage (SRAM fast-function only) and labeled GLS as **Functional GLS without SDF Annotation**.
- **Unlimited 300/300 RTL-vs-GLS Differential Regression** (`/usr/bin/python3 asic/gls/scripts/regression.py --profile full300 --jobs 8 --compare-rtl --rtl-max-per-test 0`):
  - `NMA_GLS_REGRESS profile=full300 mode=func passed=300/300 gls_txns=1380 rtl_runs=300 rtl_txns=1380 rtl_mismatch=0 wall_s=45.33 status=PASS` against exact `git archive 7bad77d1 -- rtl` (`dc492e3c...`).
  - Separated counters: `enabled_compute_engine_count=6`, `icg_probe_count=7`, `tested_opcode_count=22`; `0` post-reset X/Z, AXI, or ICG glitch violations.
- **Checker Self-Test / Error Injection** (`/usr/bin/python3 asic/gls/scripts/checker_selftest.py`): `NMA_GLS_SELFTEST passed=7/7 status=PASS` (`EI01`–`EI07`).
- **Consolidated Release Docs**: [V1.9_RELEASE_AUDIT_REPORT.md](file:///home/ray/workspace/NMAForge/asic/final_release/V1.9_RELEASE_AUDIT_REPORT.md), [VERIFICATION_SUMMARY.md](file:///home/ray/workspace/NMAForge/asic/final_release/VERIFICATION_SUMMARY.md), [V1.9_FINAL_RELEASE_MANIFEST.yaml](file:///home/ray/workspace/NMAForge/asic/final_release/V1.9_FINAL_RELEASE_MANIFEST.yaml), [RELEASE_NOTES.md](file:///home/ray/workspace/NMAForge/asic/final_release/RELEASE_NOTES.md).

## V1.9 ASIC Functional GLS & Final Release (`nmaforge_v1.9_asic_gls_final_release`) — 2026-12-17

Built the V1.9 `asic/gls/` 5-gate verification framework and `asic/final_release/` package anchored to the frozen `r17_top_2p5ns_lec_friendly_cg` netlist (`400 MHz` / `2.5 ns`, `7bad77d1` RTL, zero `rtl/` edits):

- **Model & Netlist Audit** (`/usr/bin/python3 asic/gls/scripts/check_models.py --stage`): `NMA_GLS_MODEL_CHECK status=PASS sha_match=True leaf_types=369 leaf_insts=583392 missing=0` (`120` RVT stdcell, `245` LVT shim, `1` ICG cell type / `2,085` instances, `3` SRAM macro types / `38` instances).
- **300-Run 5-Gate Functional GLS + RTL Trace Cross-Check** (`/usr/bin/python3 asic/gls/scripts/regression.py --profile full300 --jobs 8 --compare-rtl --rtl-max-per-test 2`):
  - `NMA_GLS_REGRESS profile=full300 mode=func passed=300/300 rtl_txns=91 rtl_mismatch=0 wall_s=42.07 status=PASS`
  - **Gate 1 (30/30)**: Reset, CSR (`VERSION=0x1000000a`, `CAP2=0x7ff`), disabled CNM `ERR_OP`, multi-bank SPAD, DMA, post-reset X/Z (`0` viols), partial-byte SRAM writes.
  - **Gate 2 (60/60)**: All 6 physical engines — Scalar INT8 (`0x10`/`0x11`), Matrix (`0x30` 20×20 cross-tile, `0x30 flags[7]` acc, `0x52` K-fold GEMV), FPU (`0x50`/`0x51`), SFU (`0x32`–`0x39`), CNN (`0x16`/`0x17`), KV (`0x43`/`0x44`).
  - **Gate 3 (15/15)**: 6-engine ICG lifecycle (`Idle->Sleep`, `Sleep->Wakeup`, `Active->Idle`, consecutive jobs, `Sleep-During-Reset`, concurrent run; `0` glitches, `0` `EN` X/Z, `TE=0`).
  - **Gate 4 (45/45)**: `0x60` DMA + AXI4 backpressure/OOO, 7-engine bank-conflict arbitration, mid-compute hard reset recovery, Tiny GPT-2 & Vision subgraphs.
  - **Gate 5 (150/150)**: Constrained-random mixed-op (`120` seeds) and fault/reset recovery (`30` seeds).
- **Legacy Compatibility**: `NMA_PERIOD_NS=2.5 asic/run.sh gls r17_top_2p5ns_lec_friendly_cg` -> `NMA_GLS run=r17_top_2p5ns_lec_friendly_cg mode=func period_ns=2.5 result=PASS`.
- **Reports**: [V1.9_GLS_REPORT.md](file:///home/ray/workspace/NMAForge/asic/gls/reports/V1.9_GLS_REPORT.md) and [V1.9_ASIC_SIGNOFF_REPORT.md](file:///home/ray/workspace/NMAForge/asic/final_release/V1.9_ASIC_SIGNOFF_REPORT.md).

## V1.8 Front-End Final Closure (R22–R26) — 2026-12-17

Completed R22–R26 closure anchored to the frozen `r17_top_2p5ns_lec_friendly_cg` netlist (`7bad77d1` RTL, zero `rtl/` edits):

- **R22 Matrix LEC Investigation**: Bounded `close_matrix_r22.tcl` runs (`verification_datapath_effort_level=high` 30m cap; `collapse_all_cg_cells` 18m cap) confirmed Formality stalls in `match` model construction on the 747 ICG-gated register arrays in `ai_tensor_matrix_core_0`; final unified status remains `95/96` subdesigns + Top `ai_accel_top` = `Verification SUCCEEDED`, `ai_tensor_matrix_core_0` = `0` failing / `0` aborted (`28,348P / 432U`, 98%), cross-verified at gate level by R24 Matrix 4×4 GLS.
- **R23 Compute Cluster 6-Engine Hierarchical PPA** ([COMPUTE_CLUSTER_PPA_REPORT.md](file:///home/ray/workspace/NMAForge/docs/verification/COMPUTE_CLUSTER_PPA_REPORT.md)): Extracted `r17` CG vs Base Area, `decode`/`qdma` Power (`TT25`/`FF125`), and PrimeTime `SSM40`/`FF125` Setup/Hold WNS + ICG counts across Full NPU (`2,085` ICGs, `+0.2475 ns` SSM40 setup WNS), Compute Cluster (`1,382` ICGs), and all 6 compute engines (`0` setup violations across all 8 hierarchies; idle engines cut `-90.8%` to `-97.0%` TT25 power).
- **R24 Functional Gate-Level Simulation** ([V1.8_GLS_DFT_REPORT.md](file:///home/ray/workspace/NMAForge/docs/verification/V1.8_GLS_DFT_REPORT.md)): `timeout 600s env NMA_PERIOD_NS=2.5 asic/run.sh gls r17_top_2p5ns_lec_friendly_cg` -> `NMA_GLS ... result=PASS` (`GLS_INFO version=0x1000000a cap2=0x000007ff`, `GLS_MATRIX_4X4_PASS`, `GLS_RESET_RECOVERY_PASS`, `GLS_PASS`).
- **R25 Simplified DFT & TestMAX ATPG** ([V1.8_GLS_DFT_REPORT.md](file:///home/ray/workspace/NMAForge/docs/verification/V1.8_GLS_DFT_REPORT.md)): `r17` baseline `dft_drc` (`4,208` SRAM/ICG-TE items); `ai_int8_compute_core` scan trial (`588` scan cells, `14/14` ICG `TE` connected to `test_se`, `0` post-DFT DRC violations, TestMAX stuck-at ATPG **`99.19%`** test coverage / `31,540` faults / `541` patterns).
- **R26 Final Release & Brief**: Updated [V1.8_ASIC_RELEASE_MANIFEST.md](file:///home/ray/workspace/NMAForge/docs/verification/V1.8_ASIC_RELEASE_MANIFEST.md) and created [FRONTEND_INTERVIEW_BRIEF.md](file:///home/ray/workspace/NMAForge/docs/architecture/FRONTEND_INTERVIEW_BRIEF.md).

## Unified Two-Profile Build Configuration (`asic_product` / `feature_full`) — 2026-12-17

Implemented single-source-of-truth build profiles under `config/` (`asic_product`: `ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0, DMA_MAX_BURST_BEATS=32, SPAD_WORDS_PER_BANK=32768`; `feature_full`: `ENABLE_CNM=1, ENABLE_MATRIX_B_CACHE=1, DMA_MAX_BURST_BEATS=16, SPAD_WORDS_PER_BANK=32768`) without modifying `rtl/` defaults or breaking existing default targets; see [BUILD_PROFILES.md](file:///home/ray/workspace/NMAForge/docs/architecture/BUILD_PROFILES.md):

- **Config & Flow Wiring**: Added `config/profiles/{asic_product,feature_full}.json`, `config/nma_build_config.json`, `config/scripts/generate_build_config.py`, and `config/generated/*`; wired into CCL UVM, full-chip UVM, top smoke (`ai_profile_asic_check`), DMA UVM (`uvm_regress_32beat` + `dma_32beat_burst_test`), and `asic/run.sh` / `dc.tcl` (P6 re-synthesis skipped because `r17_top_2p5ns_lec_friendly_cg` already matches `asic_product`).
- **CCL UVM Bug Fixes**: Fixed VCS codegen `SIGSEGV` in `ccl_spad_bfm.sv`, static pop_front initializers and partial-lane CNM shadow admission (`|(cnm_v & cnm_ready)`) in `tb_ccl_top.sv`, per-completion/reset Phase 3 write checking in `ccl_mem_integrity_checker.svh` + `ccl_env.svh`, `wd_now` drop exemption in `ccl_launch_if.sv`, and `ccl_v181_edge_seq` preload sizing in `ccl_sequences.svh`.
- **Separated Profile Verification (`commit=ce1b7af7`)**:
  - `make -C dv/subsystem/compute_cluster/sim profile_regress PROFILE=asic_product` -> `CCL_PROFILE_REGRESS_PASS commit=ce1b7af7 profile=asic_product ENABLE_CNM=0 ENABLE_MATRIX_B_CACHE=0 tests=8`
  - `make -C dv/subsystem/compute_cluster/sim profile_regress PROFILE=feature_full` -> `CCL_PROFILE_REGRESS_PASS commit=ce1b7af7 profile=feature_full ENABLE_CNM=1 ENABLE_MATRIX_B_CACHE=1 tests=8`
  - `make -C dv/block/dma/sim uvm_regress_32beat` -> `DMA_32BEAT_PASS` + `DMA_32BEAT_REGRESS_PASS commit=ce1b7af7 profile=asic_product DMA_MAX_BURST_BEATS=32 tests=11`
  - `make -C dv/block/dma/sim uvm_smoke` -> PASS (`DMA_UVM_CONFIG MAX_BURST_BEATS=2`)
  - `make -C dv/subsystem/top_smoke/sim ai_profile_asic_check PYTHON=/home/ray/venvs/nmaf/bin/python3` -> `AI_NO_CNM_PASS cap2=0x7ff vdot=ERR_OP gemv=ERR_OP`

## V1.8 Final ASIC LEC & Low-Power Closure (R17–R21) — 2026-12-17

Branch `nmaforge-v1.8-asic-lec-power`; unified pre-layout signoff on frozen `7bad77d1` RTL (`NMA_RTL_REPO=/home/ray/workspace/NMAForge-v19w`, `28nm`, `400 MHz / 2.5 ns`, `ENABLE_CNM=0,ENABLE_MATRIX_B_CACHE=0,DMA_MAX_BURST_BEATS=32`, pre-layout / ideal clock / zero wire load; see [V1.8_ASIC_RELEASE_MANIFEST.md](file:///home/ray/workspace/NMAForge/docs/verification/V1.8_ASIC_RELEASE_MANIFEST.md)):

- **R17 LEC-Friendly Synthesis (`r17_top_2p5ns_lec_friendly_cg` vs fair `r17_top_2p5ns_lec_friendly_base`)**:
  - Compiled without `-retime` using `-no_autoungroup -no_boundary_optimization` (`DC V-2023.12-SP1`, `2.1 ns`, `SSM40`, `MVT`).
  - `r17` CG: `2,085` ICGs (`99.09%` flops gated), Total area `1,736,380.8 um^2` (Macro `1,321,077.2 um^2` / 38 macros, Comb `250,864.5 um^2`, Seq `164,439.1 um^2`), `583,392` leaf cells, DC WNS `0.000 ns`.
  - `r17` Base (`NMA_CLOCK_GATING=0`): Total area `1,783,566.0 um^2`, `680,327` leaf cells, DC WNS `0.001 ns`.
- **R18 Formality LEC (`r17_top_2p5ns_lec_friendly_cg`, `V-2023.12-SP3`)**:
  - 100% SVF processed (`8,054` Accepted / `13` Rejected / `0` Unsupported / `0` Unprocessed; `213` `boundary` commands matched `1:1` with `213` internal `datapath` blocks).
  - Full-chip matching: `95,953` compare points matched by name, `0` unmatched primary/blackbox ports (`64` Ref dead-storage DFFs in `tensor_matrix_u/{a,b}_stage_words_r_reg`, `2,085` Impl ICG latches).
  - Hierarchical verification: **95 / 96** subdesigns + **Full Top `ai_accel_top`** (`14,425P / 0F / 0A / 0U`) **`Verification SUCCEEDED`**. `ai_tensor_matrix_core_0` closed `0F / 0A` across all runs (`28,348P / 432U` 98% in 4-core hierarchical; `26,418P / 2,362U` in 45m `s6`).
- **R19 Five-Corner STA & ICG Audit (`r17` CG @ `2.5 ns`, `PT V-2023.12-SP2`)**:
  - `0` Setup / Out-Setup / Recovery / Min-Period / Min-Pulse-Width / Max-Trans / Max-Cap / Unconstrained violations across all 5 corners (`SS125`, `SSM40`, `TT25`, `FFM40`, `FF125`) at both `1.0x` (`SSM40 +0.481560 ns`) and `1.1x` (`SSM40 +0.444717 ns`) derate.
  - Pre-CTS ideal-clock hold (`-0.008` to `-0.034 ns`) and async-reset `CDN` removal (`-0.019 ns` at `SS125`) tracked for APR CTS/reset-tree closure.
  - 5-corner `sta_audit`: `2,085` ICGs, `2,085/4,170` Met (`0` Violated) for `clock_gating_setup` and `clock_gating_hold`; `2,085` `TE` `constant_disabled` checks registered for DFT Test Mode.
- **R20 Fair PrimePower Comparison (`r17` CG vs `r17` Base @ `400 MHz`, `saif_map=1`)**:
  - `decode` (`1,144,336` cycles): `TT25` `49.540 mW` (`46.336` dyn, `141.726 uJ`) vs Base `156.087 mW` (**-68.3% total / -69.7% dynamic**); `FF125` `333.233 mW` vs `522.863 mW`.
  - `qdma` (`79,749` cycles): `TT25` `19.025 mW` (`15.842` dyn, `3.793 uJ`) vs Base `136.136 mW` (**-86.0% total / -88.1% dynamic**); `FF125` `287.724 mW` vs `495.609 mW`.
  - Sequential SAIF annotation: `83.96%` direct + `16.04%` propagated (`0.00%` default/unannotated).
- **R21 Functional Regression & Closure**:
  - `ai_no_cnm_check` (`AI_NO_CNM_PASS cap2=0x7ff vdot=ERR_OP gemv=ERR_OP`), `asic/syn/tb/run_spad_checks.sh` (`SPAD_ASIC_CHECKS_PASS`, behavioral + foundry macro), `decode` (`1,144,273` cycles), and `qdma` (`79,686` cycles) all PASS on `7bad77d1`. V1.8 closed; ready for simplified functional GLS.

## V1.8 ASIC STA clock-gating audit, decode SAIF power & hierarchical LEC triage — 2026-12-15

Branch `nmaforge-v1.8-asic-lec-power`; runs on `7bad77d1` (`r15_top_2p5ns_dc2p1_v19cg` vs `r16_top_2p5ns_dc2p1_v19base`, pre-layout / ideal clock / zero wire load):

- **STA `sta_audit` (`r15`, SS125, 2.5 ns)**: `icg_cells=2082`; all 2,082 functional `E`-pin setup and 2,082 hold checks Met (0 violated). All 4,164 untested checks are `TE`-pin `constant_disabled` (`TE=0` in functional mode).
- **Real INT4 `decode_stream` (`prog_i4`, 290 descriptors, 1,144,336 cycles) ASIC SAIF + PrimePower (`saif_map=1`)**:
  - `TT25`: `r15` **55.984 mW** (`160.161 µJ`, dynamic `52.819`, leakage `3.166`, memory `23.731`) vs `r16` **155.417 mW** (`444.623 µJ`, dynamic `152.206`, leakage `3.211`, memory `23.668`) — **−64.0%** total power with clock gating.
  - `FF125`: `r15` **340.039 mW** (leakage `262.446`) vs `r16` **517.018 mW** (leakage `266.342`).
  - `qdma` (`TT25`, 79,749 cycles): `r15` **24.863 mW** vs `r16` **135.856 mW** (**−81.7%**). Sequential annotation: 83.95% SAIF + 16.05% propagated (0% default/unannotated); SRAM input pins carry real SAIF/propagated toggle rates.
- **Hierarchical Formality LEC (`r15` vs `7bad77d1`)**:
  - `blackbox` (`ai_tensor_matrix_core*` + `ai_tensor_sfu_core`, 20m timeout): `FAILED` (`passing=10220 failing=2901 aborted=0 unverified=31387`).
  - `subdesign` (`ai_tensor_sfu_core`, 15m timeout): `FAILED` (`passing=829 failing=34 aborted=0 unverified=6598`).
  - `generate` (`write_hierarchical_verification_script`): stalled at 81% SVF (7.0 GB RSS, >1h) due to DC `-retime` SVF guides; also identified Matrix parameter is `ENABLE_GEMM_B_TILE_CACHE=0` and standalone subdesign lacks 213 cross-boundary constraints. A clean non-`-retime` compile (`-no_autoungroup -no_boundary_optimization`) is recommended for full Formality `SUCCEEDED`.

## V1.8 ASIC LEC, SAIF power and DC clock gating — 2026-12-11

Branch `nmaforge-v1.8-asic-lec-power`; runs on RTL `7bad77d1` (V1.9). DC
V-2023.12-SP1, PrimeTime/PrimePower V-2023.12-SP2, Formality V-2023.12-SP3, VCS
V-2023.12-SP1. Pre-layout, ideal clock, zero wire load.

| Run | Settings | Area (µm²) | Setup WNS ×1.1, worst | qdma power, TT25 |
|---|---|---|---|---|
| `r16_top_2p5ns_dc2p1_v19base` | DC 2.1 ns SSM40 MVT `-no_autoungroup -retime`; PT 2.5 ns, 5 corners | 1,758,844 | +0.151 ns (SSM40), 0 violations | 135.9 mW (clock network 122.4) |
| `r15_top_2p5ns_dc2p1_v19cg` | the same + `NMA_CLOCK_GATING=1` (2,082 ICGs, 99.09 % of registers gated) | 1,710,852 | +0.151 ns (SSM40), 0 violations | 24.9 mW (clock network 10.2) |

- Commands: `NMA_CLOCK_GATING={1,0} NMA_COMPILE_OPTS="-no_autoungroup -retime"
  NMA_DC_CORNER=SSM40 NMA_VT=MVT` with `NMA_PERIOD_NS=2.1 asic/run.sh compile`,
  then `NMA_PERIOD_NS=2.5 asic/run.sh sta` (and `NMA_PT_DERATE=1.1`); SAIF
  `asic/power/saif_sim.sh qdma`; `asic/run.sh power` with that SAIF.
- r16 reproduces r14v19 exactly (same area and STA): the new SVF hier_map and
  `saif_map` do not change the netlist.
- Power: the same qdma SAIF (whole run, 79,749 cycles), registers annotated
  84 %, all nets 14–16 %. This is below the acceptance (98 % / 90 %), so the
  numbers compare r15 with r16; they are not a power figure. qdma is mostly DMA
  and control (matrix idle), which favours clock gating. No clock-tree power.
- LEC: **not passed**. Formality stops in SVF guide processing (r15 at 98 %
  after 2 h 13 min with 15 GB and swap, stopped; r16 at 72 %, interrupted by a
  WSL restart). Next: per-module LEC.
- Fixes found by these runs: `set_verification_top` right after `elaborate`
  (before `rename_design`); the ICG style needs `-control_point before`
  (the library ICGs are `*_precontrol`); the SAIF needs
  `$set_gate_level_monitoring("rtl_on", "mda")` and VCS `+memcbk`.

## Compute cluster priority, data-edge and counter test points (TP35–TP37) — 2026-12-09

Branch `nmaforge-v1.7.2-400mhz`, DV only (no RTL change). New in
`dv/subsystem/compute_cluster/`:

- TP35 `ccl_prio2_test`: SPAD fault (read/write protection, parity) swept
  against abort and the watchdog per engine; the tb priority monitor now
  checks SPEC 4.2.2 for every same-cycle pair (all engines) and the
  first-sampled rule across cycles for Mixed FP. 0 priority errors.
  Observation O2 (needs a SPEC decision): across cycles, Scalar/CNM/SFU let a
  later abort/watchdog replace an earlier SPAD error, and Matrix lets a later
  in-flight parity response replace an earlier abort/watchdog; FP, Conv, KV
  keep the first. Data is unaffected (0 late writes, 0 prefix errors).
- TP36 `ccl_edge_test`: Matrix bias/accumulate saturation, FP32 adder
  overflow / rounding carry / exact cancellation, SFU legacy tile pack, 0x53
  linearized output and tile-forward capture->consume. Found M4, a shared
  golden-model bug (`dv/uvm/env/model/ai_golden_model_registry.svh`): 0x53
  `aux0[7]` with N=4 must write one 16-byte line per row (NPU v2 SPEC 3.2);
  the RTL was right. N=16 (used by the top e2e) is unchanged.
- TP37: clean completions must have `cycle_count == launch-to-done - 1` on
  every engine (strict; was an upper bound).

Evidence (VCS V-2023.12-SP1, local WSL):

- `cd dv/subsystem/compute_cluster/sim && make regress RUN_STAMP=int5`:
  `CCL_REGRESS_PASS runs=123 default_build=109 option_builds=14`; 20,306
  launches, 14,453 checked, 0 ledger/prefix/counter/priority errors. Coverage
  on `tb_ccl_top.dut`: line 93.41, cond 89.35, toggle 85.00, FSM 92.68,
  branch 92.76, functional 100 (int4: 91.87 / 87.47 / 84.77 / 92.68 / 91.01).
- Details: `dv/subsystem/compute_cluster/docs/TESTPLAN_ZH.md` (TP35–TP37,
  section "2026-12-09 优先级、数据边界和计数精确值（int5）", O2, M4).

## Compute cluster FSM-arc closure, CCL-BUG-F8/F9 — 2026-12-09

Branch `nmaforge-v1.7.2-400mhz`. New TP34 `ccl_fsm_close_test` and TP32
variant 2 (`dv/subsystem/compute_cluster/`) target the FSM arcs left open by
int2. TP34 found two Matrix bugs, fixed in
`rtl/compute/matrix/ai_tensor_matrix_core.v`:

- CCL-BUG-F8: 0x52 B bulk fill (M=1, N>16, no bias) with a word- but not
  16-byte-aligned `dst` computed every panel after the first from the
  previous panel's B. `ST_NEXT` now hands the panel advance to
  `ST_GEMV_B_FILL`.
- CCL-BUG-F9: a word-mode bias protection/parity fault completed with reads
  in flight. Both now enter `ST_ERROR_DRAIN`, which also waits for an
  outstanding word-port bias read.

Evidence (VCS V-2023.12-SP1, local WSL):

- `cd dv/subsystem/compute_cluster/sim && make regress RUN_STAMP=int4`:
  `CCL_REGRESS_PASS runs=117 default_build=103 option_builds=14`; 19,467
  launches, 0 ledger/prefix/counter errors. Coverage on `tb_ccl_top.dut`:
  line 91.87, cond 87.47, toggle 84.77, FSM 92.68 (int2: 87.62), branch
  91.01, functional 100. Remaining FSM items classified in the cluster test
  plan (research opcodes, dead code, `ENABLE_NEXT_K_PREFETCH=0` only,
  condition-excluded).
- `cd dv/subsystem/top_smoke/sim && make ai_smoke`, `make ai_cnm_signoff`,
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`: PASS.
- `make -C dv/block/compute/matrix/sim core-random-regress SEEDS='20261021 20261022 20261023'`:
  PASS after the block TB's SPAD model was changed to answer denied reads,
  as `ai_compute_spad_mux` does (it hung in `ST_ERROR_DRAIN` before).
- `make -C dv/block/compute/matrix/formal fsm-guards`: not concluded; timed
  out at 360 s (and at 1500 s for the unmodified RTL) with the host
  overloaded by the r13 DC run. Rerun pending.
- The r13 synthesis tree predates these fixes.

## V1.7.2 branch and documentation refresh — 2026-12-09

New branch `nmaforge-v1.7.2-400mhz` (pushed) = `research/nmaforge-v1.7.1-400mhz`
(a4957d47) + `integration/merge-20261209` + `feature/compute-cluster-uvm`
(3c91214f), on top of `main` 9c9c322d. Its RTL/DV equal the int2 regression
build (b28cab91); later merges changed docs only.

Docs updated to the V1.7.2 state: README and README_ZH (evidence: stand-alone
cluster UVM, 250/400 MHz pre-layout synthesis; layout adds `asic/`,
`filelists/`), `PRODUCT_BASELINE.md` (V1.7.2 source, 400 MHz timing target,
V1.7.2 DV rows, which rows were not rerun, ASIC table for both frequencies),
`VPLAN.md`, `dv/VERIFICATION_MATRIX.md`, `A10_BUG_REGISTER.md`
(CCL-BUG-F1…F5, F7), `COMPUTE_ENGINE_STATUS.md`, the synthesis report (r13
row pending), pointers in the PPA report and the old cluster test plan, and the
cluster test plan (F2 root cause, F6 text).

Branch cleanup (owner-approved): local branches merged or superseded were
deleted; unmerged ones were tagged `archive/<branch>` and pushed; remote
branches `integration/nmaforge-v1.3`, `v1.4_gpt2_deit`, `v1.6_uvm_platform`,
`v1.7`, `v1.7.1`, `integration/port-missing-fixes-20261121`,
`research/bank-parallel-fault-precise-v1` and
`research/harish-tiny-npu-fair-comparison-20261121` were deleted (each either in
`main` or covered by its archive tag).

## Compute cluster fixes F1–F5, F7 ported; F6/O1 in the SPEC; r13 started — 2026-12-09

Owner decision: port the compute cluster RTL fixes from
`fix/cluster-fault-drain-gemv-wide` (cherry-picked as db46a43f, c8338ac4,
d6ac2125, ab25e730; the first was the "wip" commit, reworded). One conflict
in `ai_tensor_sfu_core.v`: the 400 MHz post-processing registers and the F1
legacy read-drain tracker are independent additions; both kept.

- F1: accepted SPAD reads drain before a faulted command completes (scalar,
  CNM, Conv, KV, SFU legacy). F2: Matrix GEMV M>4 B-panel cache only for
  N<=16 (wide N read a stale panel). F3/F4: SFU stream fault on the final
  write; KV latches the QK append mode. F5: SFU legacy waits for the shared
  divider/sqrt before an error completes. F7: SFU stream consumes a div/sqrt
  done on the cycle it enters drain (hang).
- SPEC (590967bd): F6 accumulate result word = R before the epilogue (RTL
  unchanged); REQ-CL-029 watchdog boundary. On this RTL the FP final write-back
  is 3 cycles (registered product, 11c80ece), 2 on main.

Verification (VCS V-2023.12-SP1), all PASS on research ab25e730:
`make ai_smoke`, `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`,
`make ai_cnm_signoff` (top_smoke); SFU `random-latency-regress`,
`stream-equiv-regress`, `act-modes-regress`; CNN/KV `random-latency-regress`;
Matrix `datapath-random-regress`, `core-random-regress`.
Compute cluster UVM on `integration/merge-20261209` (this branch + the
cluster DV): first pass 105/107, the two failures were the FP 3-cycle tail
against the bench's main-RTL rule (fixed in the DV); results of the rerun in
the cluster test plan.

r13 (`bash asic/out/start_r13.sh`, started 05:05): r11 settings on 590967bd
(RTL = r11 + the fixes). Expected DC about 3 h, PT and ×1.1 probe about
25 min. Results: `grep -h ^NMA_STA asic/out/r13_top_2p5ns_dc2p2_final/pt_*.log`.

## Revert a9bd9c8b RTL; r11 is the final 400 MHz netlist — 2026-12-09

Owner decision after r12: revert the RTL of a9bd9c8b (validator `PIPE`,
dispatcher DECODE settle, SFU softmax output stage 0) and its validator
testbench port tie-off. `git diff 8d315f3c -- rtl/` is now empty, so the RTL
is exactly the r11 netlist source. Docs of a9bd9c8b and r12 are kept.

Kept from a9bd9c8b: the parallel-UVM overlap check over the launch window
(it already failed on r11 RTL with a one-cycle check, see the a9bd9c8b
entry). New: the parallel UVM's SPAD model holds the first request after
each reset for one cycle. On r11 RTL seeds 20261024, 5, 13 and 17 failed
"SPAD owner/stall traffic too small ... stalls=0": the check needs at least
one grant stall but the 7/8-ready LFSR produced none for about half the
seeds. The check is unchanged; the stimulus now guarantees the scenario.

Verification (VCS V-2023.12-SP1), all PASS:
- `dv/subsystem/tensor_datapath/sim`: `make parallel-uvm-regress` (seeds
  20261024–26, 21/21 pairs, coverage 100 %, 0 UVM error/fatal), plus seeds
  1 2 3 5 7 9 11 13 17 23 20261208 on the same simv.
- `dv/block/control/sim`: `make descriptor-validator-regress`,
  `make uvm_regress`.
- `dv/block/compute/sfu/sim`: `make random-latency-regress`,
  `make stream-equiv-regress`, `make act-modes-regress`.
- `dv/subsystem/top_smoke/sim`: `make ai_smoke`,
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`: TEST PASS.

The 2026-12-09 model performance table was measured on 377c3dc5 RTL (three
extra DECODE settle cycles per descriptor), so it is slightly conservative
for r11 RTL.

## r12 synthesis (validator/SFU pipelining): rejected — 2026-12-09

`NMA_PERIOD_NS=2.2 asic/run.sh compile r12_top_2p5ns_dc2p2_final`, then
`sta` and the ×1.1 derate probe, on 377c3dc5 (includes a9bd9c8b), same
settings as r11 (SSM40 compile, MVT, `-no_autoungroup`, 32-beat burst).
Pre-layout, ideal clock.

| Corner | ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C | ssg −40C ×1.1 |
|---|---:|---:|---:|---:|---:|---:|
| r11 setup WNS (ns) | +0.146 | +0.264 | +0.567 | +0.632 | +0.614 | −0.075 |
| r12 setup WNS (ns) | −0.558 | −0.396 | +0.292 | +0.637 | +0.618 | −0.847 |

r12: 8,675 setup-violating endpoints at ssg −40C, area 1,766,443 µm²,
vectorless 111.4 mW. Worst paths: `parallel_compute_dispatcher_u/v_length`
→ `descriptor_validator_u/g_pipe_kv_flag02_capacity_r` and
`g_pipe_kv_stride_mod_zero_r` (−0.558 ns, divide/modulo now registered as
full 32-bit results; validator area 6,464 → 13,267 µm²), then SFU stream
`inv_r` → `wr_data_r` (−0.530 ns). DC's own REG2REG TNS goes from −220 to
−4,552 at 2.2 ns. The DECODE settle cycles have no multicycle constraint.
Decision: r11 remains accepted; a9bd9c8b RTL reverted (entry above).

## Compiler static reorder; 250 vs 400 MHz model performance — 2026-12-09

`sw/compiler/nmaf/program.py`: `Program(reorder=W)` (format v3 only) adds a
list scheduler after DMA hoisting. A descriptor may move ahead of up to W−1
pending descriptors when it has no SPAD/DDR footprint conflict with any of
them; checkpoint barriers never move. Candidates are ranked by an estimated
in-order issue time (decode spacing, engine busy, conflicting recent
descriptors) so that engines alternate in the in-order dispatcher. If the
reordered program needs more live events than the hardware has, the window
is halved. `--reorder W` is added to `gpt2_compile.py`, `gpt2_batch.py`,
`deit_compile.py` and `decode_stream_bench.py` (default 0 = unchanged).

Model runs: `asic/out/perf/model_sim.sh <name> <tree> <prog>` →
`make ai_compiled_program` in the ASIC configuration (`AI_NO_CNM`,
`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, 32-beat DMA burst,
`AI_COMPILED_AXI_WORDS=25165824`). base250 = main 9c9c322d with DDR read
latency 100 cycles (400 ns at 250 MHz); r400 = this branch 377c3dc5 with
latency 160 cycles (400 ns at 400 MHz). Every run ends in
`COMPILED_PROGRAM_PASS` (all checkpoints match the integer golden).
Time = end-to-end cycles / clock; RTL simulation, not silicon.

| Program | base250 | r400 | r400 + reorder 16 | reorder gain (cycles) |
|---|---:|---:|---:|---:|
| DeiT-tiny, 1 image | 31,926,679 cyc, 127.7 ms | 32,512,837 cyc, 81.3 ms (1.57×) | 31,695,011 cyc, 79.2 ms (1.61×) | −2.5% |
| GPT-2 batch 4 (16 decode tokens) | 73,217,349 cyc, 292.9 ms | 75,851,737 cyc, 189.6 ms (1.54×) | 70,553,566 cyc, 176.4 ms (1.66×) | −7.0% |
| GPT-2 batch 1 (4 decode tokens) | 68,220,611 cyc, 272.9 ms | 69,933,529 cyc, 174.8 ms (1.56×) | 66,083,172 cyc, 165.2 ms (1.65×) | −5.5% |

The 400 MHz cycle counts are 2–4% higher than at 250 MHz because the same
400 ns DDR latency costs 160 instead of 100 cycles. Speed-ups are against
base250 time. Programs are whole runs (prefill + decode for GPT-2), so
tokens per second over the run (54.6 → 84.4 → 90.7 for batch 4) include the
prefill.

## 400 MHz re-simulation item 3: external read bandwidth cap; doc audit — 2026-12-08

`dv/block/dma/env/axi_memory_model.sv` gains
`+AXI_MEM_READ_BYTES_PER_KCYCLE=<n>`: a token bucket (four-beat depth) that
presents a 16-byte read beat only when the credit after that cycle's refill
covers it; 0 (default) keeps the previous timing exactly. Checks after the
change: `make ai_smoke SEED=20261208` TEST PASS; `dv/block/dma/sim make
uvm_regress` PASS (0 UVM error/fatal). A first version presented beats one
cycle late and quantized every cap above 8 B/cycle to 8 B/cycle; it was fixed
before the runs below, and the measured average DMA rate stays under each cap.

Sweep (`asic/out/perf/dma_bw_sweep.sh`, private): the decode-shaped layer of
`sw/compiler/decode_stream_bench.py`, ASIC configuration with 32-beat bursts,
DDR latency 400 ns (100 cycles at 250 MHz, 160 at 400 MHz), read cap
unlimited / 3.2 / 2.0 GB/s converted at each clock. 250 MHz tree: main
9c9c322d with this memory model copied in; 400 MHz tree: a9bd9c8b plus this
model. All 12 runs `COMPILED_PROGRAM_PASS`, bit-exact.

| Weights | Read cap | Tree | Cycles | µs | DMA busy | DMA only | Avg DMA rate while busy | vs 250 MHz same cap |
|---|---|---|---:|---:|---:|---:|---:|---:|
| INT4 | unlimited | 250 MHz | 1,142,470 | 4,569.9 | 889,596 | 43,692 | 1.07 GB/s | 1.00× |
| INT4 | unlimited | 400 MHz | 1,155,837 | 2,889.6 | 909,152 | 54,420 | 1.67 GB/s | 1.58× |
| INT4 | 3.2 GB/s | 250 MHz | 1,142,819 | 4,571.3 | 890,382 | 43,865 | 1.07 GB/s | 1.00× |
| INT4 | 3.2 GB/s | 400 MHz | 1,157,781 | 2,894.5 | 942,900 | 57,007 | 1.61 GB/s | 1.58× |
| INT4 | 2.0 GB/s | 250 MHz | 1,144,101 | 4,576.4 | 894,520 | 44,629 | 1.06 GB/s | 1.00× |
| INT4 | 2.0 GB/s | 400 MHz | 1,171,904 | 2,929.8 | 959,167 | 70,207 | 1.58 GB/s | 1.56× |
| INT8 | unlimited | 250 MHz | 1,145,956 | 4,583.8 | 909,022 | 49,979 | 1.95 GB/s | 1.00× |
| INT8 | unlimited | 400 MHz | 1,169,023 | 2,922.6 | 951,822 | 71,191 | 2.98 GB/s | 1.57× |
| INT8 | 3.2 GB/s | 250 MHz | 1,147,812 | 4,591.2 | 902,494 | 51,167 | 1.96 GB/s | 1.00× |
| INT8 | 3.2 GB/s | 400 MHz | 1,184,438 | 2,961.1 | 1,044,550 | 98,173 | 2.71 GB/s | 1.55× |
| INT8 | 2.0 GB/s | 250 MHz | 1,165,569 | 4,662.3 | 938,172 | 67,046 | 1.89 GB/s | 1.00× |
| INT8 | 2.0 GB/s | 400 MHz | 1,530,460 | 3,826.2 | 1,488,321 | 565,473 | 1.90 GB/s | 1.22× |

Findings: the 400 MHz INT8 decode stream needs about 3 GB/s of sustained read
bandwidth; with 3.2 GB/s it keeps 1.55×, with 2.0 GB/s it drops to 1.22×
(DMA-only cycles 71 k → 565 k). INT4 weights need about 1.6 GB/s and keep
1.56× even at 2.0 GB/s. 250 MHz is unaffected by these caps (it needs
about 2 GB/s for INT8).

Other items of the 400 MHz re-simulation plan: item 6 (cycle-based software
constants) — the only software use is `sw/baremetal/cimforge_bringup.c`,
`WATCHDOG=1000000` for FPGA bring-up at the FPGA clock; an ASIC driver must
scale cycle counts by 1.6× at 400 MHz (no code change). Item 7 (interface
clock) is documentation only (`docs/architecture/CDC_DUAL_CLOCK_INTEGRATION_ZH.md`).
Item 4 waits for owner approval (torch and checkpoints); item 5 (SAIF energy)
is the first step of the low-power plan.

Documentation audit (stale current-state statements):
- `docs/verification/TSMC28_SYNTHESIS_REPORT.md` rewritten as the current
  report: flow, V1.7.1 250 MHz margin run, 400 MHz r9/r10/r11 table, open
  items. The pre-V1.7 study is reduced to a historical note.
- Moved to `docs/archive/verification_history/` (repository rule: history is
  archived, not deleted) and indexed there:
  `OLD_VS_NEW_SYNTHESIS_AUDIT.md` → `OLD_VS_NEW_SYNTHESIS_AUDIT_2026-11-07.md`;
  `docs/verification/frontend_closeout/` → `frontend_closeout_2026-11-12/`
  (its 128 KiB `ASIC_MAPPING_BLOCKED` readiness and `BLOCKED` PPA rows).
  Inbound links updated.
- `ARCHITECTURE.md` §4: ASIC SRAM mapping (38 macros through `ai_sram_1rw`)
  and the DMA burst parameter (default 16, ASIC 32) replace the retired
  32-macro adapter text.
- `SYSTEM_LOW_POWER_PLAN_ZH.md`: current status and next steps at the top; P3
  gains the local TSMC28 library inventory (ICG, SRAM SLP/SD, power switch,
  always-on, retention, level shifter present; isolation cells and
  low-voltage LVT/HVT/SRAM corners missing). The 2026-09 records stay as
  history.
- `COMPUTE_CLUSTER_UPGRADE_ROADMAP_ZH.md`: the "no synthesis runner,
  libraries unset" PPA status is replaced by the current state.
- `asic/power/README.md`: file status (normalize script current,
  `report_saif_power.tcl` legacy, UPF draft only).

## r11 accepted; RTL fixes for the two worst ×1.1-derate paths — 2026-12-08

Owner decision: r11 is the accepted 400 MHz netlist (real 2.5 ns setup closes
in all corners; the ×1.1 margin probe misses by 75 ps at ssg −40C). The two
worst paths of that probe are fixed in RTL now; no new synthesis was run, so
their timing effect is not yet measured (next run: r12).

1. **Dispatcher `v_length` → `descriptor_invalid`** (−0.075 ns). The path runs
   through the descriptor validator's divide (`src1_stride / length`,
   `% length`, `n_size / 3`, `% 48`), multiplies and span-end adds.
   `ai_descriptor_validator` gains `PIPE` (default 0) and `clk`/`resetn`; with
   `PIPE=1` those results are registered once. The dispatcher uses `PIPE=1`
   and DECODE waits three settle cycles instead of two (one more cycle per
   compute descriptor). The command processor keeps `PIPE=0` (unchanged,
   combinational; its `clk`/`resetn` connections are unused — a lint
   disposition item).
2. **SFU x-cache SRAM → `sa_qest_r`** (−0.071 ns): SRAM read, exp and the 64×64
   reciprocal multiply were one path. `ai_tensor_sfu_stream` adds output
   stage 0 (operands and exp term); the quotient estimate is formed from
   stage 0 into stage A. One more cycle of output latency per row, same
   throughput.

Testbench changes (no check removed or relaxed):
- `tb_ai_descriptor_validator.sv`: ties the new `clk`/`resetn` ports.
- `ai_parallel_compute_if.sv`: the parallel UVM was already failing on the
  research branch before this change (clean 02caade1, seed 20261024: "did not
  observe cross-engine overlap"), because its overlap checks assumed a
  one-cycle decode. The first overlap check now takes the maximum busy count
  over the launch window instead of the busy count in one cycle; the
  seven-engine scenario uses 80-cycle service latency (was 30) so that all
  engines stay busy across seven fetch+decode intervals, as its comment
  intends.

Verification (VCS V-2023.12-SP1):
- `dv/block/compute/sfu/sim`: `make random-latency-regress`,
  `make stream-equiv-regress` (3 seeds, 491 cases each),
  `make act-modes-regress`: PASS.
- `dv/block/control/sim`: `make descriptor-validator-regress`
  (`DESCRIPTOR_VALIDATOR_PASS`, 60 invalid rules), `make uvm_regress`: PASS.
- `dv/subsystem/tensor_datapath/sim`: `make parallel-uvm-regress` (3 seeds,
  21/21 engine pairs, coverage 100 %, 0 UVM warning/error/fatal): PASS.
- `dv/subsystem/top_smoke/sim`: `make ai_smoke SEED=20261208` and
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345 SEED=20261208`: TEST PASS.
- `make cluster_regress` (tensor_datapath) fails to compile on this branch
  independent of this change: `tb_ai_banked_cnm_random.sv` references
  `dut.local_busy`, which no CNM RTL defines. Open item.
- Not run: SpyGlass lint, formal (`run_parallel_dispatcher.tcl`), synthesis.

## r11 synthesis (32-beat DMA burst) — 2026-12-08

`bash asic/out/start_r11.sh` on 8d315f3c: DC V-2023.12-SP1 at 2.2 ns
(SSM40, MVT) with `NMA_PARAMS=ENABLE_CNM=0,ENABLE_MATRIX_B_CACHE=0,DMA_MAX_BURST_BEATS=32`
(manifest confirms), then PT V-2023.12-SP2 at 2.5 ns in five corners and
with `NMA_PT_DERATE=1.1`. DC took 4 h 08 min (r10 3 h 57 min). Pre-layout,
ideal clock; not signoff.

| Corner | r11 ×1.0 (ns) | r11 ×1.1 (ns) | r10 ×1.0 (ns) | r10 ×1.1 (ns) |
|---|---:|---:|---:|---:|
| ssg −40C | +0.146 | **−0.075** | +0.211 | +0.030 |
| ssg 125C | +0.264 | +0.057 | +0.278 | +0.148 |
| tt 25C | +0.567 | +0.527 | +0.575 | +0.532 |
| ffg −40C | +0.632 | +0.611 | +0.638 | +0.617 |
| ffg 125C | +0.614 | +0.590 | +0.621 | +0.598 |

The real 2.5 ns setup closes in all corners (TNS 0). The ×1.1 margin probe
fails at ssg −40C: −0.075 ns, TNS −32.2 ns, 1,180 endpoints (SFU 473, KV 201,
command processor 133, Matrix 132, SPAD 128, dispatcher 44; DMA only 6).
Worst path: dispatcher `v_length` → `descriptor_invalid` (−0.075), then SFU
x-cache SRAM → `sa_qest_r` (−0.071). These paths have the same RTL as r10, so
the loss comes from DC run-to-run QoR on a larger netlist, not from the DMA
buffer itself.

Area 1,764,466 µm² (+25,079, +1.44 % against r10); `dma_u` 59,888 µm²
(r10 31,865: +88 %, read buffer doubled). 638,035 leaf cells. Vectorless power
110.9 mW (r10 98.8). 8 max_fanout violations (total −59).

## ASIC configuration: 32-beat DMA burst; r11 started — 2026-12-08

Following the 2026-12-08 sweep (INT8 weight streaming at 400 MHz with 400 ns
DDR latency: 1.26× at 16 beats, 1.57× at 32), `asic/run.sh` now defaults to
`NMA_PARAMS=ENABLE_CNM=0,ENABLE_MATRIX_B_CACHE=0,DMA_MAX_BURST_BEATS=32` for
`ai_accel_top`. The RTL default stays 16 (FPGA and simulation unchanged).
ARCHITECTURE already lists 32-beat burst as a legal parameter; SPEC_ZH §DMA
and `asic/README.md` now name the ASIC value. Cost: the DMA read buffer
(`4 × MAX_BURST_BEATS` × 128 bit) doubles; DMA was 31,865 µm² in r10.

Three directed smoke checks assumed 16 beats (first ARLEN = 15, two ARs for an
80-word load, four ARs for a 256-word load). They now derive the expected ARLEN
and the transfer lengths from `dut.DMA_MAX_BURST_BEATS` (5 and 16 bursts'
worth of words); at 16 beats the stimulus and checks are unchanged.

Verification (VCS V-2023.12-SP1, `dv/subsystem/top_smoke/sim`):
- RTL default 16: `make ai_smoke SEED=20261208` and
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345 SEED=20261208`: TEST PASS.
- Burst 32 (scratch worktree with the top default set to 32): same two
  commands TEST PASS (`DMA issued 32-beat burst`, outstanding 2, A4 saturated
  at 4); `make ai_no_cnm_check`: `AI_NO_CNM_PASS`.
- ASIC configuration at burst 32 through `ai_compiled_program`: the six
  burst-32 points of the sweep above, bit-exact.
- DMA block UVM not rerun: no DMA RTL changed, and its bench fixes
  `MAX_BURST_BEATS=2`.

r11 = r10 settings with the new default (DC 2.2 ns SSM40 MVT, PT 2.5 ns five
corners, ×1.1 derate): `bash asic/out/start_r11.sh`, run
`r11_top_2p5ns_dc2p2_b32`.

## 400 MHz r10 synthesis and DDR-latency/DMA-burst re-simulation — 2026-12-08

**r10** (research branch e73bbc24, RTL hash equal to r9; ASIC configuration
`ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0`, 512 KiB SPAD; TSMC 28nm HPC+ 7-track
SVT+LVT): DC V-2023.12-SP1 compile at 2.2 ns (SSM40), then PT V-2023.12-SP2 at
2.5 ns in five corners, then PT with `NMA_PT_DERATE=1.1`. Commands:
`bash asic/out/start_r10.sh` (wraps `NMA_PERIOD_NS=2.2 asic/run.sh compile`,
`asic/run.sh sta` at 2.5 ns, and the derate rerun). Pre-layout, ideal clock,
no wire parasitics; not signoff.

| Corner | Setup WNS ×1.0 (ns) | ×1.1 derate (ns) | r9 ×1.0 (ns) |
|---|---:|---:|---:|
| ssg −40C | +0.211 | +0.030 | +0.163 |
| ssg 125C | +0.278 | +0.148 | +0.234 |
| tt 25C | +0.575 | +0.532 | +0.506 |
| ffg −40C | +0.638 | +0.617 | +0.586 |
| ffg 125C | +0.621 | +0.598 | +0.559 |

Setup TNS is 0 in every corner and both derates; r9 failed the ×1.1 derate at
ssg −40C (−0.016 ns, 2,945 endpoints), r10 passes it. Area 1,739,387 µm²
(+0.37 % against r9), 612,646 leaf cells, vectorless power 98.8 mW (r9 94.4).
13 max_fanout violations, worst −4, all in `tensor_sfu_u` (r9: 4, worst −14).
At its own 2.2 ns target DC misses by −0.061 ns on 1,902 reg2reg endpoints
(SFU 521, KV 239, Matrix 223); this is the intended over-constraint. Hold is
negative in every corner (ideal clock).

**Re-simulation items 1 and 2** (DDR latency fixed in ns; DMA burst length).
Workload: `python3 sw/compiler/decode_stream_bench.py --layers 1 [--int8]`,
one GPT-2-small-shaped decode layer (144 GEMMs, 290 descriptors, 3.80 MB INT4
or 7.08 MB INT8 weights streamed by queued DMA). 250 MHz tree: main 9c9c322d;
400 MHz tree: this branch. Both with the ASIC parameters through
`-pvalue` and `+define+AI_NO_CNM`, `make ai_compiled_program
AI_COMPILED_AXI_WORDS=4194304 AI_COMPILED_SIM_ARGS="+AXI_MEM_READ_LATENCY=<L> +AXI_MEM_STREAM=1"`,
VCS V-2023.12-SP1, driver `asic/out/perf/dma_sweep.sh` (private). All 12 runs
passed (`COMPILED_PROGRAM_PASS`, layer checkpoint and final ACC bit-exact).
Latency 100 cycles at 400 MHz is the optimistic clock-scaled case; 160 cycles
keeps the 400 ns of the 250 MHz baseline.

| Weights | Burst | Tree | DDR latency | Cycles | µs | Matrix busy | DMA busy | DMA only | vs 250 MHz same burst |
|---|---:|---|---|---:|---:|---:|---:|---:|---:|
| i4 | 16 | base250 | 100 cyc (400 ns) | 1,145,841 | 4,583.4 | 1,096,604 | 936,869 | 48,622 | 1.00× |
| i4 | 16 | r400 | 100 cyc (250 ns) | 1,148,223 | 2,870.6 | 1,098,849 | 931,276 | 48,758 | 1.60× |
| i4 | 16 | r400 | 160 cyc (400 ns) | 1,178,721 | 2,946.8 | 1,090,980 | 1,022,484 | 87,068 | 1.56× |
| i4 | 32 | base250 | 100 cyc (400 ns) | 1,142,470 | 4,569.9 | 1,098,163 | 889,596 | 43,692 | 1.00× |
| i4 | 32 | r400 | 100 cyc (250 ns) | 1,144,063 | 2,860.2 | 1,099,619 | 886,503 | 43,828 | 1.60× |
| i4 | 32 | r400 | 160 cyc (400 ns) | 1,155,657 | 2,889.1 | 1,100,697 | 908,994 | 54,284 | 1.58× |
| i8 | 16 | base250 | 100 cyc (400 ns) | 1,189,571 | 4,758.3 | 1,073,658 | 1,065,416 | 115,301 | 1.00× |
| i8 | 16 | r400 | 100 cyc (250 ns) | 1,192,090 | 2,980.2 | 1,076,387 | 1,062,513 | 115,090 | 1.60× |
| i8 | 16 | r400 | 160 cyc (400 ns) | 1,511,085 | 3,777.7 | 984,088 | 1,468,866 | 526,324 | 1.26× |
| i8 | 32 | base250 | 100 cyc (400 ns) | 1,145,956 | 4,583.8 | 1,095,362 | 909,022 | 49,979 | 1.00× |
| i8 | 32 | r400 | 100 cyc (250 ns) | 1,147,612 | 2,869.0 | 1,096,881 | 912,392 | 50,115 | 1.60× |
| i8 | 32 | r400 | 160 cyc (400 ns) | 1,168,667 | 2,921.7 | 1,096,936 | 951,932 | 71,055 | 1.57× |

Findings. With latency held at 400 ns, INT4 weights keep 1.56× (burst 16)
and 1.58× (burst 32) of the ideal 1.60×. INT8 weights at the RTL default
burst of 16 beats drop to 1.26×: DMA-only cycles rise from 115 k to 526 k,
because four outstanding 256-byte reads cover only 1 KiB per 400 ns. Burst 32
restores 1.57× (DMA-only 71 k). At 250 MHz burst 32 is also slightly faster
(INT8 −3.7 % cycles). The decode layer is otherwise Matrix-bound (Matrix busy
about 93 % of cycles).

## 400 MHz work unified on the research branch; r10 precheck — 2026-12-08

- `chore/asic-layout` is merged into `research/nmaforge-v1.7.1-400mhz`
  (5744ca98). The main worktree `NMAForge` now has this branch checked out;
  run results and private bindings moved from `syn/out/`, `syn/private/` to
  `asic/out/`, `asic/private/` (ignored). `NMAForge-400m` is left detached at
  0fbfc425.
- r10 precheck (DC not compiled): `NMA_OUT_ROOT=asic/out NMA_VT=MVT
  NMA_DC_CORNER=SSM40 NMA_PERIOD_NS=2.2 asic/run.sh elab r10_precheck_elab`
  on 5744ca98, DC V-2023.12-SP1: elaboration PASS, 0 errors, audit identical
  to r9 (38 SRAM macros, 0 latches, 112,600 flops, 27,374 unresolved/empty).
  `rtl_sha256` differs from r9 only because of one comment line in
  `rtl/memory/ai_sram_1rw.v` (the path of the ASIC wrapper); with that line
  restored the hash equals r9's 90edb5dd…, and the three `asic/syn/rtl/`
  wrappers are byte-identical to the r9 versions.
- Environment: license server UP (DC-Ultra, PrimeTime available, none in
  use); 572 GB disk free; 14 GB memory available (DC used about 10 GB with
  children in r9); 18 cores; no other DC/PT/VCS job running. PT derate
  support is in `asic/sta/pt.tcl` (`NMA_PT_DERATE`).

## 400 MHz batch 2: synthesis (r9), probes and 250/400 MHz performance — 2026-12-07

Pre-layout, ideal clock, TSMC 28nm HPC+ (7-track SVT+LVT), DC V-2023.12-SP1,
PT V-2023.12-SP2. Netlist from 0fbfc425 (`rtl_dirty=0`).

- **r9 (`r9_top_2p5ns_margin`).** DC at 2.3 ns (SSM40, `-no_autoungroup`),
  18:39–21:35 (2.92 h, unmapped=0); five-corner PT at 2.5 ns.

  | Corner | ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C |
  |---|---:|---:|---:|---:|---:|
  | r8 setup WNS (ns) | +0.045 | +0.173 | +0.505 | +0.585 | +0.558 |
  | r9 setup WNS (ns) | +0.163 | +0.234 | +0.506 | +0.586 | +0.559 |
  | r9 reg2reg WNS (ns) | +0.200 | +0.302 | +0.836 | +1.205 | +1.100 |

  Area 1,732,935 µm² (r8 1,724,157, +0.5 %). max_transition 0, max_capacitance
  0, max_fanout 4 (`command_processor_u/n3916` 46/32; three nets at 33/32).
  Hold negative at all corners (ideal clock, no hold fixing).
- **2.3 ns probe (`r9_probe_2p3`, PT SSM40 only).** Setup WNS +0.000001 ns, 0
  violating endpoints (r8 probe: 12,502 endpoints, WNS −0.155 ns per
  `r8_probe_2p3.log`).
- **Derate probe (`r9_derate110_2p5`, PT 2.5 ns, `NMA_PT_DERATE=1.1`).** ssg
  −40C −0.016 ns (TNS −21.8 ns, 2,945 endpoints: DMA 877, Matrix 867, SFU 501,
  KV 265, command processor 197, scratchpad 112); ssg 125C +0.096, tt +0.471,
  ffg −40C +0.559, ffg 125C +0.529 ns. Next: DC at 2.2 ns (r10), then the same
  derate probe.
- **Performance, 250 MHz base (main 9c9c322d) against this branch (0fbfc425).**
  VCS V-2023.12-SP1, RTL. Times are cycles × 4.0 ns or × 2.5 ns, with the DDR
  model in cycles (memory-bound work gains less than 1.6× with real DDR).
  [`benchmark/v171_400mhz_perf_comparison.csv`](../benchmark/v171_400mhz_perf_comparison.csv)
  is regenerated from this run.

  | Workload | 250 MHz cycles | 400 MHz cycles | Δ | 250 MHz | 400 MHz |
  |---|---:|---:|---:|---:|---:|
  | A2 GEMV L=256 | 2,073 | 2,073 | +0 | 8.29 µs | 5.18 µs |
  | A3 GEMM L=256 | 1,035 | 1,036 | +1 | 4.14 µs | 2.59 µs |
  | BF16 dot, 1 tile × 1024 | 2,100 | 2,101 | +1 | 8.40 µs | 5.25 µs |
  | H16 Transformer block, end to end | 50,329 | 50,428 | +99 | 201.3 µs | 126.1 µs |
  | H64 decoder block, end to end | 235,887 | 236,044 | +157 | 943.6 µs | 590.1 µs |
  | H64 four layers, end to end | 202,670 | 202,839 | +169 | 810.7 µs | 507.1 µs |
  | Representative CNN, end to end | 163,280 | 163,283 | +3 | 653.1 µs | 408.2 µs |
  | Digits, 360 samples | 21,898 | 22,014 | +116 | 87.6 µs | 55.0 µs |
  | Compute cluster, 4 tasks in parallel | 767 | 768 | +1 | 3.07 µs | 1.92 µs |

  - End-to-end cycle cost of batches 1+2 is at most +0.53 % (digits); H16
    command cycles +0.81 %. Short kernels pay a fixed 1–5 cycles (BF16 dot
    n=1: 38 → 39, +2.6 %). Wall-clock speedup is 1.56–1.60× over all rows of
    the CSV.
  - Matrix size/config sweep (seeds 20261025–27, 165 rows, golden 165/165
    PASS on both):
    [`benchmark/v171_400mhz_matrix_sweep_comparison.csv`](../benchmark/v171_400mhz_matrix_sweep_comparison.csv).
    Cycle delta median +0.52 %, range −1.43 % to +5.56 %; the largest costs
    are on 4×4 and 8×8 arrays with many output tiles (one `ST_MAC` drain
    cycle per tile). The 16×16 array runs 32×32×64 in 577 cycles (base 565):
    113.6 MAC/cycle, 90.9 GOPS at 400 MHz against 58.0 GOPS at 250 MHz.
  - Commands: `asic/out/perf/bench2.sh <tag> <tree>` (was `syn/out/perf/` when run) (top-smoke targets
    `ai_comp`, `ai_cnm_compare`, `ai_fp_dot_dma_benchmark`, `ai_transformer`,
    `ai_h16_transformer_top`, `ai_representative_cnn`, `ai_digits_inference`;
    `uvm_compute_cluster_regress` seed 20261025; H64 targets with
    `AI_H64_*_PYTHON=python3.12`; `benchmark/run_compute_performance.sh`),
    then `compare.py base250 r400c`. The H16, CNN and digits targets were
    rerun with `RUN_STAMP=r400c2_*` because stale `/tmp` run directories
    from an earlier session blocked the first attempt.
  - Existing gate failures, the same on both trees and unrelated to the
    clock work: `ai_sfu_residual_requant_ab` (expects an `R9_SFU_COMMAND`
    line the bench no longer prints; the cycle data is produced) and
    `uvm_compute_cluster_regress` (80 % coverage gate; the bench results
    pass).

## 400 MHz margin work, batch 2: MAC product register, registered tile geometry, protection compare — 2026-12-07

Targets the paths left after batch 1 in the 2.3 ns PrimeTime probe of the
previous netlist (pre-layout, ssg −40C, 12,502 violating endpoints, WNS
−0.141 ns). RTL changes (not synthesized yet):

- `ai_tensor_matrix_array`: new parameter `PRODUCT_PIPELINE` (default 0).
  With 1 the INT8 products are registered and accumulated one cycle after
  `mac_enable`. `ai_tensor_matrix_core` sets it to 1. This takes the operand
  select (`lane_r`) off the multiply/accumulate path (916 endpoints,
  −0.141 ns). It adds 16 × 16 × 16 product flops.
- `ai_tensor_matrix_core`:
  - Each exit from `ST_MAC` waits one drain cycle (`mac_drain_r`) so the last
    product is accumulated before the result is read or cleared. That is
    about one cycle per output tile. `st_mac_live` replaces `state_r == ST_MAC`
    in the controls that must not see the drain cycle.
  - `matrix_overlap_output_r` is written from its own block, on
    `matrix_overlap_launch` only. The request-time fault and abort clear
    (`overlap_abort_clear`) no longer gate its 8,192 enables (7,030 endpoints).
    A fault still cancels the overlap through its control flags, so a stale
    buffer is never committed.
  - `valid_rows` / `valid_cols` are registers (`valid_rows_r`, `valid_cols_r`).
    They are updated at every write of `m_r`, `n_r`, `row_tile_r`, `col_tile_r`
    and `gemv_kfold_r` through `tile_valid_rows` / `tile_valid_cols`, the old
    arithmetic. The SPAD request path (`a_group_count`, `read_request_pending`)
    now starts at a register instead of `m_r` (the `m_r` → `bias_words_r`
    group, 257 endpoints, shares this path). `+define+NMA_MATRIX_GEOMETRY_CHECK`
    turns on a simulation check that compares the registers with the
    combinational values every cycle.
- `ai_tensor_sfu_core`: the repack geometry (`n_size / 3`, the head column
  offset and the V panel stride) is registered. A new `ST_RP_SETUP` state
  gives it one cycle after the command snapshot, so each repack command takes
  one extra cycle. This targets SFU `n_size_r` → DMA `wr_data_r` (633 endpoints).
- `ai_spad_protection`: `addr + bytes <= limit` is written as
  `limit >= bytes && addr <= limit - bytes`. The result is the same, including
  when `bytes > limit`. Every instance ties `bytes` to a constant, so the
  subtraction depends only on the region registers, and the request address
  meets one comparator instead of an adder and a comparator. This shortens
  the compute and completion checks on the SFU → DMA and
  `cpl_size_r` → `pending_elements_r` paths (362 endpoints, −0.130 ns).

Verification on the final RTL (VCS V-2023.12-SP1):
- Matrix block: `datapath-random`, `core-random`, `product-gemv`,
  `product-opcode-fault`, `product-opcode-handshake`, `core-tile-forward`,
  `core-no-prefetch-fallback`, `core-no-prefetch-gemv` and `array-random`
  regressions pass. They ran with the geometry check on and reported 0
  mismatches (the final run used
  `make <target> VCS="vcs -licwait 1 +define+NMA_MATRIX_GEOMETRY_CHECK"`).
  `product-opcode-mutation-regress` and `core-prefetch-handoff-regress` fail
  the same way on `main`. The mutation script looks for a `line_wdata` source
  line that no longer exists, and the handoff grep expects `array=4`.
- SFU `random-latency-regress`, `stream-equiv-regress` and `act-modes-regress`
  pass. `ai_deit_round29_top_repack_256k` and `ai_deit_round30_top_repack_256k`
  pass (run with `AI_DEIT_R29_PYTHON=python3.12 AI_DEIT_R30_PYTHON=python3.12`).
  `ai_deit_round30_qkv_repack_256k` was not run because it needs the round-26
  workload in `/tmp`.
- `dv/block/spad_protection` `make verify`: `SPAD_PROTECTION_TEST_PASS`
  (25 directed, 512 random).
- Control UVM and DMA UVM pass. `ai_smoke`, the seeded 20-case regression,
  `ai_precheck`, `ai_no_cnm_check` and `ai_cnm_signoff` pass.
- `uvm_p2_dut_cov_regress` and `uvm_xprop` pass.
- `uvm_compute_cluster_regress` passes every functional check. It still fails
  only the existing 80 % coverage gate, as on `main`.
- SpyGlass lint: 0 reported warnings, baseline gate passes.

## 400 MHz margin work: SFU and dispatcher pipelining, FP16 golden fix — 2026-12-07

Over-constrained full-top runs (pre-layout; DC V-2023.12-SP1 at the ssg 0.81 V −40 °C corner,
PT V-2023.12-SP2 at five corners, derate 1.0, ideal clock):

| Run | DC period | PT period | ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C |
|---|---:|---:|---:|---:|---:|---:|---:|
| 250 MHz, SVT (`main` RTL) | 3.6 ns | 4.0 ns | +0.280 | +0.526 | +1.093 | +1.179 | +1.160 |
| 400 MHz, SVT+LVT (this branch before this entry) | 2.3 ns | 2.5 ns | +0.045 | +0.173 | +0.505 | +0.585 | +0.558 |

- 250 MHz: register-to-register WNS +0.400 ns at ssg −40C. The I/O groups
  (30 % I/O delay) limit the total. Area 1,712,043 µm²; design-rule violations 0.
- 400 MHz: DC itself missed 2.3 ns (REG2REG −0.155 ns). The worst paths at
  2.3 ns are:
  - the SFU core normalization (`x_r` to `norm_post_r`);
  - the SFU stream LayerNorm accumulators (scratchpad or cache SRAM output to
    `sum_x_r` / `sum_sq_r`);
  - the dispatcher descriptor check (top-level descriptor source select →
    `ai_descriptor_validator` → `descriptor_invalid`).

  DC also reported 1 max-transition and 2 max-capacitance violations inside
  the SFU stream.
- Commands: `syn/out/queue_margin.sh` (private helper). It sets
  `NMA_PERIOD_NS=3.6` / `2.3` for `syn/asic/run.sh compile` and `4.0` / `2.5`
  for `run.sh sta`.

RTL changes on this branch (not synthesized yet):

- `ai_tensor_sfu_core`: normalization in two registered stages. The first
  registers `x * inv_rms`; the second does the shift, adds beta and saturates.
  The arithmetic is the same as `ai_tensor_sfu_math`. Each normalization
  output word waits two cycles instead of one.
- `ai_tensor_sfu_stream`: the LayerNorm `x` response is registered before
  `sum_x_r`. The variance term is centered, then squared, in two registers
  before `sum_sq_r`. `P_LN_MEAN` and `P_LN_MSQ` start their divide only after
  this pipeline has drained. Iteration order and cache reads are unchanged.
- `ai_parallel_compute_dispatcher`: the validator sees a registered copy of
  the fetched descriptor, so the top-level source select is not on its path.
  DECODE waits two settle cycles instead of one. The shared validator and the
  command processor are unchanged.
- SpyGlass waiver for the SFU core's unconnected `normalization_value` port
  on the shared math block.

DV fix: `ai_accel_reference_model::fp16_to_fp32_exact` converted FP16
subnormals with exponent 127 − 14 instead of 127 − 15, doubling every
subnormal operand. The dispatcher timing change altered the CRV stimulus.
`crv_s1` then drew an FP16 dot of (0x03ff, 0xbe00), (0x0000, 0x8000),
(0x3800, 0x03ff). The RTL result 0xb87fc000 matches the IEEE value,
−1023 × 2⁻²⁴. The old golden gave 0xb8ffc000. The bug is also on `main`.

Verification on the final RTL (VCS V-2023.12-SP1):
- SFU `random-latency-regress`, `stream-equiv-regress` and `act-modes-regress` pass.
- Control UVM and DMA UVM pass.
- `ai_smoke`, the seeded 20-case regression, `ai_precheck`,
  `ai_no_cnm_check` and `ai_cnm_signoff` pass.
- `uvm_p2_dut_cov_regress` (`P2_DUT_ONLY_COV_REGRESS_PASS`) and `uvm_xprop` pass.
- `uvm_compute_cluster_regress` passes every functional check, with UVM
  error/fatal/warning 0. It still fails only the existing 80 % coverage gate.
- SpyGlass lint: 0 warnings, baseline gate passes.

Cycle cost against the 250 MHz base, from
[`benchmark/v171_400mhz_perf_comparison.csv`](../benchmark/v171_400mhz_perf_comparison.csv),
now regenerated:

| Workload | Change in cycles |
|---|---|
| H16 Transformer | +77 (+0.15 %) |
| H64 decoder block | +97 (+0.04 %) |
| H64 four layers | +113 (+0.06 %) |
| Representative CNN, digits | +1 each |
| Compute cluster, parallel | +1 |
| Matrix GEMM/GEMV | unchanged |

## 400 MHz branch performance against the 250 MHz base — 2026-12-06

The same targets were run on `main` (9c9c322d, V1.7.1, 250 MHz base) and on this
branch (two RTL files differ: the FP dot core and the SFU core). VCS
V-2023.12-SP1, pre-layout RTL. Times are cycles × 4.0 ns or × 2.5 ns. The
behavioural DDR model counts latency in cycles, so the conversion assumes
memory scales with the clock. Real DDR latency is fixed in nanoseconds, so
workloads limited by memory gain less than 1.6×. Full table:
[`benchmark/v171_400mhz_perf_comparison.csv`](../benchmark/v171_400mhz_perf_comparison.csv).

| Workload | 250 MHz cycles | 400 MHz cycles | 250 MHz | 400 MHz |
|---|---:|---:|---:|---:|
| A2 GEMV L=256 | 2,073 | 2,073 | 8.29 µs | 5.18 µs |
| A3 GEMM L=256 | 1,035 | 1,035 | 4.14 µs | 2.59 µs |
| FP16 dot, 3 tiles × 1024, ping-pong | 5,374 | 5,375 | 21.50 µs | 13.44 µs |
| BF16 dot, 1 tile × 1024 | 2,100 | 2,101 | 8.40 µs | 5.25 µs |
| H16 Transformer block, end to end | 50,329 | 50,329 | 201.3 µs | 125.8 µs |
| H64 decoder block, end to end | 235,887 | 235,887 | 943.6 µs | 589.7 µs |
| H64 four layers, end to end | 202,670 | 202,670 | 810.7 µs | 506.7 µs |
| Representative CNN, end to end | 163,280 | 163,280 | 653.1 µs | 408.2 µs |
| Digits, 360 samples | 21,898 | 21,898 | 87.6 µs | 54.7 µs |
| Compute cluster, 4 tasks in parallel | 767 | 767 | 3.07 µs | 1.92 µs |

- Cycle counts are identical except for the FP dot core, which takes 0 to 5
  more cycles per job because of the product register. The SFU output
  register costs no cycles in these workloads.
- Matrix size and configuration sweep
  (`COMPUTE_PERF_OUT=... bash benchmark/run_compute_performance.sh`, seeds
  20261025–27): 165/165 golden PASS. Matrix RTL is identical on both branches.
  The 16×16 array runs 32×32×64 in 565 cycles (116 MAC/cycle), about
  58 GOPS at 250 MHz and 93 GOPS at 400 MHz.
- Commands, in `dv/subsystem/top_smoke/sim`: `make ai_cnm_compare`,
  `ai_fp_dot_dma_benchmark`, `ai_h16_transformer_top`,
  `ai_representative_cnn`, `ai_digits_inference`, and
  `ai_h64_decoder_block_top` / `ai_h64_four_layer_top` with the
  `AI_H64_*_PYTHON` variables set to `python3.12`, because the old
  `/tmp` virtualenv was gone. Cluster:
  `make -C dv/uvm/sim uvm_compute_cluster_regress COMPUTE_CLUSTER_UVM_SEEDS=20261025`.
- Not run:
  - `ai_tiny_gpt2_top` needs torch, which is not installed.
  - `ai_deit_round30_full_attention_256k` needs a round-26 workload under
    `/tmp` that no longer exists.
  - `ai_sfu_residual_requant_ab` simulates on both branches, but its
    Makefile expects an `R9_SFU_COMMAND` line that the bench no longer prints.
    This existing gate failure is unrelated to the clock work.

## 400 MHz (2.5 ns) pre-layout setup closure, research branch — 2026-12-06

Branch `research/nmaforge-v1.7.1-400mhz` (not merged). ASIC configuration
(`ENABLE_CNM=0`), TSMC28 HPC+ 7T, DC V-2023.12-SP1 compiled at the
ssg 0.81 V −40 °C corner with SVT plus LVT libraries (`NMA_VT=MVT`); PT
V-2023.12-SP2 at five corners. Ideal clock, zero wire load, 0.15 ns setup
uncertainty, I/O delay 30 % of the period. No false paths, multicycle paths
or disabled timing were added. Pre-layout evidence only, not signoff.

RTL changes:

- `ai_mixed_precision_dot_fp32_core`: product register before the FP32
  accumulator; the result write waits until the last product has been accumulated.
- `ai_tensor_sfu_core`: GELU, SiLU and normalization results are registered
  for one cycle before they are written back.
- `syn/asic`: optional multi-Vt target library and leakage constraint.

| Corner | ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C |
|---|---:|---:|---:|---:|---:|
| Setup WNS (ns) | +0.000 | +0.076 | +0.480 | +0.595 | +0.569 |
| Setup violations | 0 | 0 | 0 | 0 | 0 |

- Area 1,717,093 µm² (standard cells 396,016; +1.2 % compared with the 4 ns run).
  About 26 % of the leaf cells are LVT. Design-rule (DRC) violations: 0.
- Vectorless power 81.8 mW at the DC corner (4 ns run: 51.1 mW). Leakage
  at a hot corner has not been analysed.
- Hold: register-to-register hold fails at 2 endpoints, worst −0.06 ns. The large hold totals
  come from asynchronous-reset removal checks with an ideal clock and an
  ideal reset (the 4 ns run fails the same check). They are left for
  clock-tree synthesis and the reset tree.
- Untested setup endpoints: 3,554, the same as the 4 ns run.

Verification after the RTL changes, all PASS: FP `make run`, dot-core,
dot-core-random, dot-core-parity-max and dot-uvm-regress tests (220/220);
SFU random-latency, stream-equiv and act-modes regressions; `make ai_smoke`;
`make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`. SpyGlass lint
(`dv/spyglass/run_spyglass_a8.sh lint`, lint/lint_rtl): 0 fatals, 0 errors,
0 warnings reported (40 waived warnings, 3 infos); the baseline gate passes with 0 increases.

Commands, from the worktree:
`NMA_VT=MVT NMA_PERIOD_NS=2.5 NMA_DC_CORNER=SSM40 bash syn/asic/run.sh compile r7_top_2p5ns_mvt`,
then `... run.sh sta r7_top_2p5ns_mvt` and
`python3 syn/asic/scripts/summarize.py syn/out/r7_top_2p5ns_mvt`.
## Implementation files moved under `asic/` — 2026-12-07

The DC/PrimeTime flow and the implementation placeholders now share one
directory. Moves (history kept with `git mv`):

| Before | After |
|---|---|
| `syn/asic/run.sh`, `syn/asic/README.md` | `asic/run.sh`, `asic/README.md` |
| `syn/asic/scripts/dc.tcl`, `sram_lib2db.tcl`; `syn/asic/sdc/`, `rtl/`, `tb/` | `asic/syn/scripts/`, `asic/syn/sdc/`, `asic/syn/rtl/`, `asic/syn/tb/` |
| `syn/asic/scripts/pt.tcl`, `summarize.py`; `sta/README.md` | `asic/sta/` |
| `power/`, `lec/`, `dft/` | `asic/power/`, `asic/lec/`, `asic/dft/` |
| `syn/README.md`, `syn/run_compute_cluster_round5.tcl`, `syn/run_round7_matrix_synth.*` | `asic/legacy/` |
| `syn/out/`, `syn/private/` (ignored) | `asic/out/`, `asic/private/` (ignored) |

- `asic/run.sh` and `asic/syn/tb/run_spad_checks.sh` default to `asic/private/env.sh`
  and `asic/out/`. `NMA_PRIVATE_ENV` and `NMA_OUT_ROOT` still override them.
- The live references are updated in AGENTS.md, `eda.yaml`, `.gitignore`,
  the product baseline, the SAIF target in the top-smoke Makefile, and the
  scratchpad SRAM comment in `rtl/memory/ai_sram_1rw.v`. Dated records (this log,
  `docs/archive/`, round decisions and audits) keep the paths of their time.
- Check: `bash asic/syn/tb/run_spad_checks.sh` with the private overlay prints
  `SPAD_ASIC_SHADOW_PASS` (0 mismatches) and `SPAD_ASIC_CHECKS_PASS`, including
  the real macro model.

## Compute cluster UVM: TP09–TP15, two RTL findings — 2026-12-07

`dv/subsystem/compute_cluster/` and SPEC. No RTL change. VCS V-2023.12-SP1,
UVM 1.2, pre-layout RTL.

- SPEC (owner decision): SPEC_ZH and SPEC.md now state that a compute engine
  that detected a SPAD fault may drop a request not yet accepted, may not
  change it, must drain accepted reads, and starts no new result writes. The
  Matrix banked parity rule is a special case.
- New tests: `ccl_watchdog_test` (TP09), `ccl_reset_test` (TP10),
  `ccl_opcode_test` (TP11–TP13: 18 remaining opcodes, boundary values, launch
  fields scrambled after launch), `ccl_directed_test`. The regression adds the
  `ENABLE_CNM=0` and `ENABLE_MATRIX_B_CACHE=0` builds (TP14).
- New checks in all tests: write ledger (TP15), no completion with accepted
  reads in flight, reset SVA.

| Gate | Command | Result |
|---|---|---|
| Regression | `make -C dv/subsystem/compute_cluster/sim regress` | `CCL_REGRESS_FAIL failed=17 runs=48` (42 default-build runs + 6 option-build runs), all 17 from F1/F2 below |

- Pass: smoke, selfcheck, random, stress, reset (5 seeds each), opcode 4/5
  seeds, both option builds (3 runs each, rerun after the bench fix).
- Write ledger: 420,396 written bytes checked, 0 unexpected writes.
- F1 (RTL): on watchdog, protection, parity and some aborts, scalar, CNM,
  Conv, KV and SFU report done while accepted reads are still in flight. CNM
  keeps its lane controllers running after done, and the next CNM command
  computes a wrong result without an error. Fails prot 5/5, parity 3/5, abort
  3/5, watchdog 5/5 seeds.
- F2 (RTL): `0x52` with M>4 and N>16 writes wrong values in every column tile
  after the first. M<=4 or N<=16 is correct; the GEMM B cache is not involved.
- Merged coverage (42 default-build runs, failing runs included): line 80.79%, cond 78.05%, toggle
  82.18%, FSM 50.86%, branch 81.32%, assert 77.27%, functional groups 88.65%.

## Compute cluster UVM: fault injection and abort (TP06–TP08) — 2026-12-07

`dv/subsystem/compute_cluster/`. No RTL change. VCS V-2023.12-SP1, UVM 1.2,
pre-layout RTL.

- New tests `ccl_prot_test`, `ccl_parity_test`, `ccl_abort_test`, all under
  random back-pressure and followed by a smoke pass.
- The SPAD responder keeps a per-engine fault ledger. A write request first
  presented more than 2 cycles after the engine could observe the fault is a
  late write, and the scoreboard reports it. The scoreboard also fails a
  launch if the injected fault never reached the engine.
- SVA failures now fail the UVM test (before, they only printed `$error`).
- Open SPEC item: after a fault, Matrix (banked prefetch after a line write
  fault), SFU and FP drop a SPAD request that was not yet accepted. SPEC allows
  this only for the Matrix banked parity case. The SVA accepts such a drop
  only after a recorded fault, and covers count it. Details are in
  `dv/subsystem/compute_cluster/docs/TESTPLAN_ZH.md`.

| Gate | Command | Result |
|---|---|---|
| Regression | `make -C dv/subsystem/compute_cluster/sim regress` | `CCL_REGRESS_PASS runs=27` |

- Protection: 29 injected faults per run; parity: 28 per run. All error codes
  correct, 0 late writes.
- Abort: 112 aborted launches over 5 seeds, all `ERR_ABORT`, 0 late writes.
- Merged coverage (`tb_ccl_top`): line 66.93%, cond 56.97%, toggle 67.02%,
  FSM 33.59%, branch 55.39%, functional groups 86.73% (were 63.26 / 52.49 /
  66.74 / 20.15 / 52.33 / 58.26).

## Stand-alone compute cluster UVM environment — 2026-12-07

New block-level environment in `dv/subsystem/compute_cluster/` with
`ai_accel_compute_cluster` as the only DUT. A reactive SPAD responder replaces
the compute SPAD mux, arbiter and scratchpad, and controls ready, read latency,
grant mode and error injection. The scoreboard reuses
`ai_golden_model_registry::predict` on a SPAD snapshot taken at launch. No RTL
change. Test plan: `dv/subsystem/compute_cluster/docs/TESTPLAN_ZH.md`.

VCS V-2023.12-SP1, UVM 1.2, pre-layout RTL.

| Gate | Command | Result |
|---|---|---|
| Smoke | `make -C dv/subsystem/compute_cluster/sim smoke` | `CCL_TEST_PASS`, 8 launches, 660 words, 0 mismatches |
| Regression | `make -C dv/subsystem/compute_cluster/sim regress` | `CCL_REGRESS_PASS runs=12` (smoke, selfcheck, random and stress seeds 1–5) |

- Random and stress runs: 40 launches each, 2,682–5,538 checked words per run,
  0 mismatches. Stress seeds used ready 40–62%, latency 1–8, both grant modes.
- `ccl_selfcheck_test` flips one bit of one result write; the scoreboard
  reports exactly that mismatch.
- Merged coverage (`tb_ccl_top.dut`): line 63.26%, cond 52.49%, toggle 66.74%,
  FSM 20.15%, branch 52.33%, assert 75%, functional groups 58.26%. Error,
  abort, reset and remaining-opcode testpoints (TP06–TP15) are still planned.

## V1.7.1 pre-merge gates — 2026-12-06

Branch `integration/nmaforge-v1.7.1` (250 MHz ASIC configuration) before merging
to `main`. VCS V-2023.12-SP1, SpyGlass V-2023.12-SP1, pre-layout RTL.

| Gate | Command | Result |
|---|---|---|
| Top-level UVM coverage regression | `make -C dv/uvm/sim uvm_p2_dut_cov_regress` | `P2_DUT_ONLY_COV_REGRESS_PASS` |
| Top-level X-propagation | `make -C dv/uvm/sim uvm_xprop` | Pass |
| Control UVM | `make -C dv/block/control/sim uvm_regress` | 9/9, UVM error/fatal 0 |
| DMA UVM | `make -C dv/block/dma/sim uvm_regress` | 19/19, UVM error/fatal 0 |
| Top smoke, seeded, precheck | `make ai_smoke`; `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`; `make ai_precheck` | `TEST PASS` |
| CNM/Matrix focused | `make ai_cnm_signoff` | Pass |
| CNM-free build | `make ai_no_cnm_check` | `AI_NO_CNM_PASS` |
| ASIC SRAM wrapper | `bash syn/asic/tb/run_spad_checks.sh` | Pass |
| FP block suite | `make run dot-core-test dot-core-random-test dot-core-parity-max-test dot-uvm-regress` | Pass; 220/220 bit-exact |
| SpyGlass lint | `dv/spyglass/run_spyglass_a8.sh lint` | 0 fatal / 0 error / 0 warning; baseline gate pass |
| Real compute-cluster UVM | `make -C dv/uvm/sim uvm_compute_cluster_regress` | **Fail (existing)**: coverage 80 % |

- Compute-cluster coverage: `matrix_banked_fault_cancel` and `cplq_full` are
  never hit, so the 100 % applicable-coverage check fails. The same run on
  `main` (59144409) gives the same 80 %, so the gap predates V1.7.1. All earlier
  functional markers in the log pass. Stimulus for the two bins is still open;
  the check was not relaxed.
- Makefile fix: run directories built from `$(shell date ...)` were
  re-evaluated on every expansion, so a compile and run that crossed a second
  boundary used different directories (`simv_uvm: No such file or directory`).
  Nine Makefiles now evaluate `RUN_STAMP` once per make call.
- The Matrix accumulator narrowed to 40 bits cannot overflow: `k_words` is 16
  bits, so one output sums at most 65535 × 4 products of magnitude ≤ 2^14,
  below 2^32. Results are identical to the 64-bit version.
- All five RTL source lists (smoke, UVM, SpyGlass, two FPGA Tcl) list the same
  60 files. Vivado is not installed here, so no FPGA build was run.
- No Markdown file outside the archive has a broken relative link.

## Timing changes toward 250 MHz, step 1 — 2026-12-05

Pre-layout STA of the 5 ns full top (DC at ssg 125C) showed every module about 0.8 ns short at
ssg -40C, the slower corner in this library. Logic depth on the long paths was 100 to 160 levels.
RTL changes; results and ABI unchanged:

- `ai_parallel_compute_dispatcher.v`, `ai_command_processor.v`: the descriptor validator's size
  arithmetic is registered. DECODE spends one settle cycle; the fetched descriptor is held by the
  fetch unit, so the registered result is for the same descriptor. One cycle per descriptor.
- `ai_kv_cache_engine.v`: `src1_stride / length` and `% length` (a 32-bit divider) replaced by
  comparing `src1_stride` with 4, 8, 12 and 16 times `length`, the only accepted capacities. A
  VCS comparison with the previous module over 1,357,920 input sets (441,600 accepted) found
  no difference in the error decision or the capacity.
- `ai_tensor_matrix_core.v`: tile count, row-tile origin and destination row step used a
  multiplier or divider with a selected operand (4 or 16); each is now a choice between constant
  products or quotients.

Evidence (VCS V-2023.12-SP1), all PASS: `make -C dv/block/compute/cnn_kv/sim random-latency-regress`;
`make -C dv/block/compute/matrix/sim array-random-regress core-random-regress
core-tile-forward-regress product-opcode-fault-regress`; in `dv/subsystem/top_smoke/sim`,
`make ai_smoke`, `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`, `make ai_no_cnm_check`;
`make -C dv/block/control/sim uvm_regress`.

Compiled programs (ASIC configuration, bit-exact), end-to-end cycles before -> after: qdma
self-test 79,607 -> 79,616; DeiT layer 0 2,845,467 -> 2,845,475; GPT-2 one layer
10,421,863 -> 10,422,530; four-sequence decode 6,111,710 -> 6,112,017 and 5,139,307 -> 5,139,343.
Pre-layout synthesis (DC V-2023.12-SP1 compiled for ssg 0.81 V -40C, PT V-2023.12-SP2, zero wire
load, ideal clock, 0.15 ns setup uncertainty, I/O delay 30% of the period; `ENABLE_CNM=0,
ENABLE_MATRIX_B_CACHE=0`). Not signoff: no placement, CTS or extracted parasitics.

| Run | Period | Cell area (um^2) | ssg -40C | ssg 125C | tt 25C | ffg -40C | ffg 125C |
|---|---:|---:|---:|---:|---:|---:|---:|
| Before these changes | 5 ns | 1,719,261 | +0.000 | +0.524 | +1.401 | +1.578 | +1.558 |
| After these changes | 4 ns | 1,712,457 | +0.000 | +0.270 | +0.902 | +1.180 | +1.161 |

Columns are PT setup WNS in ns; no setup violations at any corner. Max transition and
capacitance violations: 0. Hold WNS is -0.02 to -0.06 ns with the ideal clock, left for fixing
after CTS. Worst 4 ns path: Matrix `n_r` -> address arithmetic -> scheduler arbiter -> a
scratchpad SRAM macro input. Command:
`NMA_PERIOD_NS=4.0 NMA_DC_CORNER=SSM40 bash syn/asic/run.sh compile r6_top_4ns_ssm40`, then
`bash syn/asic/run.sh sta r6_top_4ns_ssm40`, then `python3 syn/asic/scripts/summarize.py syn/out/r6_top_4ns_ssm40`.

## ASIC memory and register reduction — 2026-12-04

RTL changes; ABI, results and product defaults are unchanged.

- `rtl/compute/sfu/ai_tensor_sfu_stream.v`: the x/g/b operand caches (98,304 flops) are now
  SRAM, through the new `rtl/memory/ai_sram_1rw.v` (added to every RTL list). Cycle counts are unchanged.
- `ENABLE_MATRIX_B_CACHE` (default 1) on `ai_accel_top` and `ai_accel_compute_cluster`: 0 drops
  the Matrix GEMM B-tile cache (32,768 flops). `syn/asic/run.sh` sets it to 0 with `ENABLE_CNM=0`.
- `rtl/compute/matrix/ai_tensor_matrix_array.sv`: accumulators 64 -> 40 bits (6,144 flops). The
  largest sum is 65535 * 4 * 2^14 < 2^32; a directed run at that limit, both signs, passes.

Evidence (VCS V-2023.12-SP1), all PASS: `make -C dv/block/compute/matrix/sim array-random-regress
core-random-regress core-tile-forward-regress product-opcode-fault-regress`; in
`dv/subsystem/top_smoke/sim`, `make ai_smoke`, `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`,
`make ai_no_cnm_check`.

Compiled programs, 512 KiB, `ENABLE_CNM=0`, bit-exact, end-to-end cycles before -> ASIC configuration:
qdma self-test 79,607 -> 79,607; DeiT layer 0 2,845,467 -> 2,845,467; GPT-2 one layer
(prefill 32 + 4 decode) 10,419,227 -> 10,421,863 (+0.025 %). Two four-sequence decode programs are
equal with the cache on and off (5,139,307 and 6,111,710).

SpyGlass V-2023.12-SP1 `./run_spyglass_a8.sh lint` (product defaults, 256 words per bank): 0 error,
0 warning, 40 waived, as before. CDC and RDC were not rerun.

Area and timing are not measured yet. `uvm_compute_cluster_regress` fails its coverage gate
(`focused_compute_cg_applicable=80.0%`) with and without these changes.

## Directory reorganization, phase 2 — 2026-12-04

- Moved with automated reference rewriting (markdown links and root-relative paths):
  `COMPUTE_CLUSTER_*` RTM/open-issues/roadmap/UVM-plan -> `docs/compute_cluster/`; its history records ->
  `docs/compute_cluster/history/`; its benchmark reports/csv -> `docs/compute_cluster/benchmark/`;
  remaining `docs/verification/history/` -> `docs/archive/verification_history/`;
  `syn/{report_saif_power.tcl,normalize_saif_root.py,upf/}` -> `power/`.
  `tools/verify_compute_cluster_rtm.py` default path updated; it passes (38/38 IDs, 103/103 links).
  Markdown link check shows no new broken links; `make -n ai_smoke` still resolves.
- Not done: `syn/` split, `sta/` content, `filelists/` edits (a DC run on `syn/asic` was live; its
  scripts, SDC, SRAM adapter and `syn/out` were not touched except one line in `syn/README.md`
  pointing at `power/upf`). `benchmark/` is indexed in `benchmark/README.md`, not moved: scripts
  derive paths via `parents[N]` and split `ROOT / "benchmark" / name`. RTL stays in place.

## Directory reorganization, phase 1 (additive) — 2026-12-04

- Added `filelists/{full_accel,compute_cluster,matrix}.f` (root-relative), placeholder
  READMEs for `sta/`, `lec/`, `power/`, `dft/` (no results exist yet), and index-only
  `docs/{compute_cluster,signoff,archive}/README.md`. No file was moved or deleted;
  existing Makefile, RTM-script and doc paths are unchanged. `AGENTS.md` source-list rule now
  includes `filelists/*.f`.
- Evidence (VCS V-2023.12-SP1, from repo root, `+define+VCS`, compile+elab only):
  `vcs -full64 -sverilog +define+VCS -f filelists/<name>.f -top <top>` passes for
  `full_accel`/`ai_accel_top`, `compute_cluster`/`ai_accel_compute_cluster`,
  `matrix`/`ai_tensor_matrix_core`. No simulation was run.
- Deferred: moving `COMPUTE_CLUSTER_*` docs and `syn/` subdirectories (about 80 references plus
  `tools/verify_compute_cluster_rtm.py` need updating first).

## V1.7 product lint warning closed: KV register resets — 2026-12-04

- **Fix**, `rtl/compute/kv/ai_kv_cache_engine.v`: 11 registers, including
  `source_word_r`, sat in an async-reset block without a reset value, which put
  `aresetn` into their clock-enable logic (`STARC05-1.3.1.3
  AsyncResetOtherUse`). All now reset to zero. They are loaded before use, so
  function and cycle behavior are unchanged; the cost is a reset pin on these
  flops. No waiver or baseline was changed.
- **SpyGlass V-2023.12-SP1**, product top, 256 words per bank:
  `./run_spyglass_a8.sh lint` exits 0 with 0 error, **0 warning** and 40 waived
  (previously 1 warning). `cdc` and `rdc` structural goals: 0 error, 0 warning.
  This supersedes the open-item note in the entry below.
- **Simulation, VCS V-2023.12-SP1_Full64, all passing**:
  - `make -C dv/block/compute/cnn_kv/sim random-latency-run random-latency-regress`
  - `make ai_smoke` and `make ai_comp ai_run AI_RANDOM_CASES=20 AI_SEED=12345`
    in `dv/subsystem/top_smoke/sim`
  - `make uvm_crv_system`, `make uvm_p1_system_stress` and
    `make uvm_run UVM_TEST=ai_compute_cluster_e2e_test` in `dv/uvm/sim`, each
    with UVM warning/error/fatal 0/0/0
- Pre-layout RTL evidence, not sign-off. Dual-clock CDC/RDC, VC Formal and
  synthesis were not rerun.

## Repository cleanup and V1.7 baseline refresh — 2026-12-04

Files were removed or moved from commit `ac761b9a`; restore any of them with
`git checkout ac761b9a -- <path>`.

- **Removed 220 superseded files**: root-level round reports, V1.2/V2 round and
  research status pages, design-freeze pages, the V2 sign-off review set,
  `docs/archive/branch-consolidation/`, round 16 and 20 evidence copies, stale PNG
  exports of the SVG diagrams, and the pre-migration `verif/` fixture. A file was
  removed only if no current document, script or benchmark evidence manifest
  refers to it.
- **Moved 244 dated run records** from `docs/verification/` to
  `docs/archive/verification_history/`. Only link paths changed in them.
  `python3 tools/verify_compute_cluster_rtm.py` passes (38/38 IDs, 103/103 links).
- **Execution frontier** rewritten for V1.7; earlier entries are in
  `docs/exec-plans/archive/EXECUTION_FRONTIER_HISTORY.md`.
- **Mapper default path**: `sw/tools/cimforge_mapper.py` still wrote its default
  fixture to the old `verif/` directory. It now uses `dv/`, as documented. The
  generated fixture and manifest are byte-identical to the checked-in files.
- **Baseline moved to `ac761b9a`** and rerun on a clean `git archive` export
  (VCS V-2023.12-SP1_Full64, SpyGlass V-2023.12-SP1, pre-layout RTL evidence):
  - `make ai_smoke AI_SPAD_WORDS_PER_BANK=32768`: `TEST PASS`, 840.32 µs;
    `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345 AI_SPAD_WORDS_PER_BANK=32768`:
    `TEST PASS`, 984.72 µs.
  - DMA `uvm_regress`: 19 tests, 0/0/0, and `output_gate1` 12 cases pass.
  - `uvm_xprop`: pass. `uvm_p2_dut_cov_regress`: 24/24 runs, 0/0/0; functional
    groups 25/25 hit, 17/25 at 100%, 94.02%; DUT line 78.36, condition 69.89,
    toggle 68.88, FSM 37.54, branch 73.42. Coverage is not closed.
  - SpyGlass: lint 0 error, **1 warning**, 40 waived (gate exits 1); CDC
    structural 0/0 with 55 info; RDC structural 0/0 with 49 info.
- Not run: VC Formal, the FP block suite, dual-clock CDC/RDC, synthesis, STA.

## V1.7 post-merge audit: DMA write-drain regression fixed — 2026-12-04

Re-verification of the V1.7 merge result (`e24005f0`) against the V1.4 parent
(`f59f886b`). Pre-layout RTL simulation and static evidence only.

- **RTL regression fixed (A10-BUG-010)**, `rtl/dma/ai_axi128_dma.v`: lint
  commit `5ba77892` dropped the V1.4 (`60f6eefb`) rule that a late SPAD fault
  must drain earlier accepted write bursts. The DMA could publish `done` while
  a B response was still pending. Both state transitions are restored.
- **Gate added**: `tb_output_dma_gate1` caught this but belonged to no
  regression. `make output_gate1` in `dv/block/dma/sim` now runs it, and
  `uvm_regress` depends on it. It fails on `e24005f0` (`done before B drain`)
  and passes 12 cases with the fix.
- **Testbench and gate repairs, no DUT change**:
  - `tb_ai_tensor_a3_gemm_bench`: drive `start` nonblocking; it raced with the
    DUT's split always blocks.
  - `tb_ai_tensor_matrix_core_random`: replace a removed internal signal.
  - `tb_ai_cp_uvm`: tie off the new dependency-preload inputs.
  - CNN/KV multi-seed gate: expect the same 11 cases and QK marker as the
    single-run gate.
  - `uvm_p1_system_stress`: match the renamed `fault_samples` log field; a
    non-zero count is still required.
- **Passing with the fix** (VCS V-2023.12-SP1_Full64):
  - DMA `uvm_regress` (19 UVM tests plus gate1), control and command-processor
    UVM regressions, DMA/SPAD `subsystem_regress`.
  - `make ai_smoke`; `make ai_comp ai_run AI_RANDOM_CASES=20 AI_SEED=12345`;
    `ai_cnm_signoff`, `ai_dma_error_stress`, `ai_no_cnm_check`,
    `ai_qdma_selftest`.
  - Matrix, SFU and CNN/KV block regressions.
  - Top UVM `ai_v17_matrix_sfu_qdma_e2e_test`, `uvm_crv_system` and
    `uvm_p1_system_stress`.
- **SpyGlass V-2023.12-SP1** (`./run_spyglass_a8.sh all`, 256 words per bank):
  lint 0 error, **1 warning**, 40 waived; CDC structural 0 error, 0 warning;
  RDC structural 0 error, 0 warning. The lint warning is the `AsyncResetOtherUse` at
  `rtl/compute/kv/ai_kv_cache_engine.v:163`. It is also present on unmodified
  `e24005f0` and remains open.
- **Remaining branches**: `port-missing-fixes`, `docs/status-benchmark` and
  `fix/round3-h64` have no RTL, DV or formal commit missing from V1.7. Their
  remaining commits are November status notes and benchmark evidence for older
  RTL and were not merged. They stay available as
  `archive/docs/status-benchmark-20261123`,
  `archive/fix/round3-h64-checkpoint-monitor-20261123` and the remote branch
  `integration/port-missing-fixes-20261121`.
- **Not run**: `uvm_p2_dut_cov_regress`, `uvm_xprop`, VC Formal, dual-clock
  CDC/RDC, synthesis.

## V1.7 documentation consistency cleanup — 2026-12-04

Documentation, comments and one diagram label only. No RTL function, parameter,
ABI, test criterion or historical measurement was changed.

- Added `docs/PRODUCT_BASELINE.md` as the single index for the V1.7 product
  configuration (512 KiB SPAD, 16×16 INT8 array, CNM enabled, 128-bit AXI4,
  32-bit AXI4-Lite, ABI v7.4, single clock), source commit, filelist, SRAM and
  clock/reset contracts, and DV, static-analysis and ASIC status. Current
  documents now link to it.
- Marked superseded status, 128 KiB defaults, 4×4-array descriptions and 28 nm
  results as historical, and fixed dead internal links.
- **Correction to the 2026-12-01 lint record** (`5ba77892`, "zero SpyGlass
  lint/CDC/RDC warnings"): a rerun on a clean `git archive` export of `e24005f0`
  with SpyGlass V-2023.12-SP1 reports **1 lint warning** and 40 waived, and
  `run_spyglass_a8.sh lint` exits 1. The open item is `AsyncResetOtherUse` at
  `rtl/compute/kv/ai_kv_cache_engine.v:163` (`source_word_r`). It is not fixed
  here because this round does not change RTL.
- `./run_spyglass_a8.sh cdc` on the same export: structural 0 error,
  0 warning, 55 info. `./run_spyglass_a8.sh rdc`: 0 error, 0 warning,
  49 info. Pre-layout RTL evidence at 256 words per bank, not sign-off.
- Top smoke at the product SPAD size, same source commit, VCS
  V-2023.12-SP1_Full64, from `dv/subsystem/top_smoke/sim`:
  `make ai_smoke AI_SPAD_WORDS_PER_BANK=32768` → `TEST PASS`, 840.32 µs;
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345 AI_SPAD_WORDS_PER_BANK=32768` →
  `TEST PASS`, 984.72 µs. The earlier recorded smoke runs used the Makefile
  default of 128 KiB.
- Not run: synthesis, STA, LEC, DFT, VC Formal, and the dual-clock CDC/RDC flow
  on V1.7 RTL.

## UVM Platform v1.7 Full 30/30 Closure: Matrix (`0x30/0x31/0x52/0x53`), Queued DMA (`0x60` + `expand_i4` + Store WDATA), SFU (`0x32..0x39`), CNN (`0x16/0x17`) & Macro Orchestration (`0x40..0x42`) — 2026-12-01

Expanded the unified top-level UVM verification platform on `integration/nmaforge-v1.7` (VCS `V-2023.12-SP1_Full64`, pre-layout RTL) to achieve **30/30 (100%) opcode Golden/Orchestration verification coverage** in `strict_golden_mode=1`:

- **Golden Model Registry + Macro Orchestration Expanded from 14/27 to 30/30 Opcodes** (`dv/uvm/env/model/ai_golden_model_registry.svh`, `dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh`):
  - **Matrix (`4/4`)**: Added bit-exact full-tensor predictors for GEMM (`0x30`), Batch GEMM (`0x31`, `batch_count * head_count`), GEMV K-fold (`0x52`), and Fused GEMM Requant Tile-A (`0x53`, both 4×4 tile-packed and linearized `aux0[7]=1` modes).
  - **SFU (`8/8`)**: Added bit-exact full-tensor predictors for Softmax Q15 (`0x32`), Causal Softmax Q15 (`0x39`), RMSNorm Q15 (`0x33`), LayerNorm Q15 (`0x38`), GELU Q8.8 (`0x35`), and SiLU Q8.8 (`0x37`), joining Residual (`0x34`) and Requant (`0x36`).
  - **CNN (`2/2`)**: Added bit-exact full-tensor 3×3 linebuffer predictor for Conv3x3 (`0x16`) and DWConv3x3 (`0x17`).
  - **Macro Orchestration (`3/3`)**: Added sequential child-list orchestration predictor for `0x40` (Transformer Block), `0x41` (MHA), and `0x42` (FFN) in `ai_compute_cluster_scoreboard.svh` — verifies and commits each child's full-tensor output to `expected_mem_byte` before predicting the next child (supporting chained macro pipelines such as `0x32 Softmax -> 0x34 Residual` and `0x35 GELU -> 0x36 Requant`) and checks parent completion `result` (last child) & `elements` (cumulative sum).
- **Queued DMA (`0x60`) + `expand_i4` + Store WDATA Verification** (`dv/uvm/env/model/ai_dma_predictor.svh`, `dv/uvm/env/model/ai_descriptor_predictor.svh`, `dv/uvm/env/coverage/ai_platform_coverage.svh`):
  - Tracked Queued DMA (`0x60`) launches directly from `obs.launch_valid && obs.launch_op == 8'h60` alongside CSR DMA.
  - Implemented bit-exact INT4 block-exponent unpacking (`expand_i4`, 256B super-block -> 480B / 120 SPAD words) and verified all 120 unpacked SPAD word addresses & data values.
  - Added DMA Store AXI4 `W` beat data checking (`DMA_PRED_STORE_DATA`) by capturing SPAD client-4 read responses and comparing every active 32-bit lane on `W` beats.
  - Fixed descriptor `flags` decoding in `ai_descriptor_predictor.svh` (`w[7][7:0]` per RTL `ai_desc_fetch.v` / `axi_desc_fetch.v`), added `batch_count`/`head_count` (`w[13]`) and `macro_parents` tracking, and allowed `k_or_len == 0` for CNN (`0x16/0x17`).
  - Added `0x52`/`0x53` (matrix) and `0x60` (`qdma`) bins to `ai_platform_coverage.svh`.
- **New Top-Level Strict-Golden E2E Test** (`dv/uvm/tests/sequences/ai_v17_matrix_sfu_qdma_e2e_seq.svh`, `dv/uvm/tests/e2e/ai_v17_matrix_sfu_qdma_e2e_test.svh`, `dv/uvm/tests/ai_accel_tests_pkg.sv`, `dv/uvm/sim/Makefile`):
  - Exercises `0x60` (Load / Store + DDR loopback / `expand_i4`), `0x30/0x31/0x52/0x53` (tile-packed & linearized), `0x32/0x39/0x33/0x38/0x35/0x37`, 3-engine parallel dispatch (`0x30 + 0x35 + 0x60`), CNN `0x16/0x17`, and Macro `0x40/0x41/0x42` (9 chained external-DDR children), wired into `uvm_p2_dut_cov_regress` (24 tests total).
- **Verification Evidence (VCS `V-2023.12-SP1_Full64`, pre-layout RTL)**:
  - `make -C dv/uvm/sim uvm_run UVM_TEST=ai_v17_matrix_sfu_qdma_e2e_test`: **PASS** (`0/0/0`, 20/20 steps, `DESC_PREDICTOR 34/34 macro_parents=6 launch_allfield_checks=28(0 mismatch)`, `DMA_PREDICTOR loads=3 stores=1 qdma=4 expand_i4=1 spad_addr=152(err=0) load_data=152(err=0) store_data=16(err=0)`, `golden_checks=18 tensor_words=1029 macro_children=9 golden_skips=0`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_v17_full30_cov`: **`P2_DUT_ONLY_COV_REGRESS_PASS`** (24/24 tests `0/0/0`, 25/25 functional groups hit, 17/25 at 100%, `GROUP=94.02%`; **DUT-only code coverage jump**: `LINE 67.64% -> 78.36% (+10.72%)`, `COND 60.02% -> 69.91% (+9.89%)`, `TOGGLE 61.16% -> 68.88% (+7.72%)`, `FSM 28.06% -> 37.89% (+9.83%)`, `BRANCH 58.28% -> 73.44% (+15.16%)`).
  - `make -C dv/uvm/sim uvm_xprop` (`-xprop=tmerge`): **PASS** (`0/0/0`, `store_data_checks=44(err=0)`, `xz_checks=7694`).
  - `make -C dv/subsystem/top_smoke/sim ai_smoke`: **PASS** (`TEST PASS`, 840.32 µs).

## Integration Branch `integration/nmaforge-v1.7` (v1.4 GPT-2/DeiT + v1.6 UVM/Lint/CDC + Port Missing Fixes) — 2026-12-01

Consolidated the two diverged mainlines on `integration/nmaforge-v1.7` (`499ea56f` merge + `0e3946bf` post-merge reconciliation + 7 cherry-picked commits `c100fe98`..`1bfa3e2a` from `integration/port-missing-fixes-20261121`):

- **Merged A-line (`integration/nmaforge-v1.4_gpt2_deit`) + B-line (`integration/nmaforge-v1.6_uvm_platform`)**:
  - Preserved v1.4 features: 512 KiB SPAD parameterization, `ai_dma_queue_engine.v` (opcode `0x60`), `ai_tensor_sfu_stream.v`, `ENABLE_CNM` (`CAP2[11]`), INT4 DMA expand (`expand_i4`), and Round 38–41 matrix/SFU/KV datapaths.
  - Preserved v1.6 quality & verification platform: Lint/CDC/RDC convergence, `A10-BUG-008`/`A10-BUG-009` fixes, and the 13-component top-level UVM verification platform.
  - Resolved all 22 merge conflicts and reconciled post-merge interfaces (`ai_accel_spad_subsystem.v` `resetn` port, `ai_tensor_sfu_core.v` divider/sqrt port cleanup, `tb_ai_accel_smoke.sv` `launch_task_id` mux, `ai_accel_whitebox_bind.sv` `g_cnm` hierarchy + `m_axi_arid`/`m_axi_rid` SVA connections, RAL `CAP2=0x0fff` / 2-bit `CMD_CTRL`, `control_sequences.svh` `CAP2=0x0fff`, `ai_compute_cluster_e2e_seq.svh` VDOT flags `8'hb6`, and `a8_static.prj` `mthresh 65536` for 32768-bit tile caches).
- **Cherry-picked from `integration/port-missing-fixes-20261121`**:
  - `daae6b61` (`fix(spad): round-robin Matrix and CNM banked requests`) plus 6 DV/formal commits (`71011f09`, `ce870619`, `a1f2fe21`, `71238c2d`, `b59f47d9`, `09aa698a`).
  - `docs/status-benchmark-20261123` and `fix/round3-h64-checkpoint-monitor-20261123` remain archived (`archive/*`) and were not merged.
- **Verification Evidence (VCS / SpyGlass `V-2023.12-SP1`, pre-layout RTL)**:
  - `make -C dv/subsystem/top_smoke/sim ai_smoke`: **PASS** (`TEST PASS`, 840.32 µs, all GEMV / Fused Tile Forward / CNM perf / Transformer checks PASS).
  - `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345`: **PASS** (`TEST PASS`, 984.78 µs).
  - `make -C dv/subsystem/top_smoke/sim ai_cnm_signoff`: **PASS**.
  - `make -C dv/subsystem/top_smoke/sim ai_spad_arb_comp && ./simv_spad_arb`: **PASS** (`Sustained Matrix/CNM banked-class fairness PASS start=RR_BANKED cycles=24 grants=12/12 max_wait=1`).
  - `make -C dv/block/control/sim uvm_regress`: **PASS** (`0 WARNING / 0 ERROR / 0 FATAL`).
  - `make -C dv/block/dma/sim uvm_regress`: **PASS** (`0 WARNING / 0 ERROR / 0 FATAL`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_v17_final_cov`: **`P2_DUT_ONLY_COV_REGRESS_PASS`** (23/23 UVM tests `0/0/0`, 25/25 functional groups hit, `GROUP=93.95%`).
  - `make -C dv/uvm/sim uvm_xprop` (`-xprop=tmerge`): **PASS** (`0/0/0`, `xz_checks=7694`).
  - `cd dv/spyglass && ./run_spyglass_a8.sh all` (`lint/lint_rtl` + `cdc/cdc_verify_struct` + `rdc/rdc_verify_struct`): **PASS (`0 Fatals, 0 Errors, 0 Warnings`)** after converging all 362 v1.4 lint warnings across `ai_tensor_matrix_core.v`, `ai_axi128_dma.v`, `ai_tensor_sfu_stream.v`, `ai_tensor_sfu_core.v`, and `ai_dma_queue_engine.v` (40 scoped reviewed waivers in `dv/spyglass/a8_lint_waivers.swl`: single-process FSMs and shared-submodule unused output taps).

## UVM Platform Deepening Pass: Write Ownership, Auto-Fed Fault Oracle, SPAD Desc/DMA Data Pred, 14/27 Golden Ops, Cross Cov — 2026-12-01

Completed the 5-point deep hardening pass on `integration/nmaforge-v1.6_uvm_platform`
(VCS `V-2023.12-SP1_Full64`, pre-layout RTL):

- **Write Ledger Per-Engine Task Ownership** (`dv/uvm/env/scoreboard/ai_write_ledger.svh`,
  `dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh`):
  - Mapped each of the 7 compute engines (`engine_owner_seq[0:6]`) to its active launched
    task's exact `issue_sequence` and required `records[idx].task_seq == task_seq` in
    `verify_task_writes()` so same-epoch writes to identical addresses cannot cross-satisfy.
- **Fault Oracle Identity Matching & Auto-Feeding** (`dv/uvm/env/scoreboard/ai_fault_oracle.svh`,
  `dv/uvm/env/model/ai_descriptor_predictor.svh`, `dv/uvm/env/ai_accel_env.svh`):
  - Upgraded `ai_fault_oracle` from FIFO pop to `(epoch, task_id)` identity matching +
    abort-drain tracking, and wired `ai_descriptor_predictor` to automatically register
    every decoded illegal 64B descriptor into `fault_oracle.expect_fault()`.
- **Descriptor Predictor SPAD Path + Full-Field Checks** (`dv/uvm/env/model/ai_descriptor_predictor.svh`):
  - Added SPAD-resident descriptor capture (`rsp_client == 3'd0`, 16 × 32-bit words) alongside
    external DDR AXI4 fetch (`rid == 0`), and expanded all-field comparison to include `src1`,
    `m_size`, `n_size`, `aux0`, `src0_stride`, and `src1_stride`.
- **DMA Predictor Independent Load Data Verification** (`dv/uvm/env/model/ai_dma_predictor.svh`):
  - Mapped observed AXI4 `R` beats (`id != 0`) to expected SPAD word data and verified every
    DMA Load SPAD write against both expected address and expected data (`DMA_PRED_LOAD_DATA`).
- **Golden Model Registry Expanded to 14/27 Opcodes** (`dv/uvm/env/model/ai_golden_model_registry.svh`):
  - Added exact full-tensor predictors for Scalar Conv1x1 (`0x13`), Conv3x3 im2col (`0x14`),
    DWConv3x3 (`0x15`), SFU Residual I32 (`0x34`), and SFU Requant I8 (`0x36`), reaching
    6/6 Scalar INT8, 2/2 CNM, 2/2 KV, 2/2 FP16/BF16, and 2 SFU ops (14/27 total).
- **Finer-Grained Platform Cross Coverage** (`dv/uvm/env/coverage/ai_platform_coverage.svh`):
  - Added `cx_dtype_x_act`, `cx_op_x_parallel`, `cx_client_x_rw`, `cx_bank_x_rw`, and
    `cx_chan_x_resp` with SPEC-backed `ignore_bins`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_polish_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 23 UVM tests (`0/0/0`):
    - `cluster_e2e`: `DESC_PREDICTOR` `spad=50/50` all-field checks `0 mismatch`.
    - `p1_stress_s1`: `FAULT_ORACLE` `expected=3 matched=3 unmatched=0`; `DMA_PREDICTOR`
      `spad_addr_checks=289(err=0) load_data_checks=288(err=0)`.
    - `crv_s1`: `DESC_PREDICTOR` `12/12` `0 mismatch`; `DMA_PREDICTOR` `load_data_checks=68(err=0)`.
    - Merged URG: 25 functional groups, `GROUP=94.75%`, 0 unhit groups.

## Full 13-Component UVM Platform Upgrade (P0 Core Predictors + Agent Hardening + P1 Infrastructure) & A10-BUG-009 Fix — 2026-12-01

Completed the full 13-component UVM verification platform architecture upgrade on
`integration/nmaforge-v1.6_uvm_platform` (VCS `V-2023.12-SP1_Full64`, pre-layout RTL):

- **P0 Core Components (Items 1–5)**:
  1. **Independent Descriptor Predictor** (`dv/uvm/env/model/ai_descriptor_predictor.svh`):
     captures raw 64-byte ABI v7.4 descriptors directly off AXI4 `R` (`rid==0`), validates
     opcode/version/alignment/length independently, performs all-field comparison against
     DUT actual launch (`DESC_PRED_LAUNCH_MISMATCH`), and feeds Expected Launch to Golden Model.
  2. **Modular Full-Opcode Golden Model Registry** (`dv/uvm/env/model/ai_golden_model_registry.svh`):
     modularized opcode dispatch by family, adding full-tensor Scalar INT8 GEMM (`0x12`) and
     CNM Banked GEMV (`0x21`) alongside INT8 VDOT/GEMV (`0x10`/`0x11`), CNM VDOT (`0x20`),
     KV Write/Read (`0x43`/`0x44`), and bit-exact IEEE-754 BF16/FP16 Dot (`0x50`/`0x51`).
  3. **Independent DMA Predictor** (`dv/uvm/env/model/ai_dma_predictor.svh`):
     shadows DMA CSRs (`DMA_EXT/HI`, `DMA_SPAD`, `DMA_LEN`, 2D/stride/CFG), predicts 4 KiB
     splits and expected SPAD write address sets (supporting multi-ID OoO AXI4 read completions),
     and verifies every accepted scalar/128-bit DMA SPAD write (`DMA_PRED_SPAD_ADDR`).
  4. **Transaction-Level Write Ledger** (`dv/uvm/env/scoreboard/ai_write_ledger.svh`):
     records every accepted SPAD write by `(epoch, task_seq, client, addr, wdata, wstrb)` so
     missing writes are caught (`WRITE_LEDGER_MISSING_WRITE`) even if stale memory held the same value.
  5. **Independent Error / Fault Oracle** (`dv/uvm/env/scoreboard/ai_fault_oracle.svh`):
     decoupled `ai_expected_fault` prediction and error-code/phase checking from coverage collection.
- **Agent & Protocol Checker Hardening (Items 6–8)**:
  6. **AXI4 Ledger** (`dv/uvm/env/scoreboard/ai_axi4_ledger.svh`): froze per-transaction fault
     policy snapshots at AR/AW acceptance time, added full Fault Token Lifecycle tracking
     (`issued`/`consumed`/`cancelled`), and enforced `Accepted == Completed + Reset-cancelled`.
  7. **AXI4-Lite Monitor** (`dv/uvm/agent/axil/ai_axil_monitor.svh`): enforced single-outstanding
     overflow detection (`AXIL_MON_{AW,W,AR}_OVERFLOW`), orphan B/R checks, and `$isunknown()` X/Z checks.
  8. **Reset/Fault Agent** (`dv/uvm/env/ai_reset_fault_agent.svh`): added `strict_trigger=1` mode
     that aborts injection and raises `RF_STRICT_TRIGGER_MISS` on timeout instead of falling back.
- **P1 System-Level Infrastructure (Items 9–13)**:
  9. **Passive IRQ Monitor & RAL Reset Sync** (`dv/uvm/env/scoreboard/ai_irq_monitor_scoreboard.svh`):
     checks masked-IRQ invariant, `$isunknown(irq)`, W1C clears, and auto-syncs `reg_model.reset()`.
  10. **Unified Semantic Event Layer** (`dv/uvm/env/monitor/ai_semantic_event_translator.svh`):
      translates AXI-Lite/AXI4/Compute/IRQ signals into `(task_uid, epoch, cycle, owner)` semantic events.
  11. **4-Layer Workload Graph Generator** (`dv/uvm/tests/sequences/workload/ai_workload_graph_gen.svh`):
      modular `ai_op_generator`, `ai_tensor_allocator`, and `ai_dep_graph_generator` feeding
      `ai_crv_workload_seq` (with `telemetry_poll_and_dma` accurately named per busy-gate contract).
  12. **12-Covergroup Platform Coverage** (`dv/uvm/env/coverage/ai_platform_coverage.svh`):
      added `descriptor_cg`, `numeric_cg`, `tensor_shape_cg`, `dispatch_cg`, `spad_cg`, `dma_cg`,
      `axi_protocol_cg`, `queue_cg`, `fault_cg`, `reset_cg`, `csr_irq_cg`, `performance_cg`.
  13. **X/Z Checking & `uvm_xprop` Target** (`dv/uvm/sim/Makefile`):
      added `$isunknown()` checks in AXI-Lite, AXI4, and IRQ monitors plus `-xprop=tmerge` target.
- **Real RTL Bug Found & Fixed (`A10-BUG-009`)**:
  - New `[AXIL_XZ_B]` checker caught `s_axi_bresp = 2'bxx` on Host writes to uninitialized SRAM
    in `rtl/top/fabric/control/ai_accel_control_fabric.v` (`spad_parity_error` was not gated by
    `!reg_req_write`). Fixed and recorded in `docs/verification/A10_BUG_REGISTER.md`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_crv_system`: PASS (`0/0/0`, `DESC_PREDICTOR` 14/14 all-field checks 0 mismatch,
    `DMA_PREDICTOR` 84/84 SPAD addr checks 0 mismatch, `IRQ_MONITOR` 11,692 X/Z checks clean).
  - `make -C dv/uvm/sim uvm_xprop` (`-xprop=tmerge`): PASS (`0/0/0`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_13comp_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 23 UVM tests (`0/0/0`; 25 functional groups,
    `GROUP=95.24%`, 10/12 new `ai_platform_coverage` groups at `100.00%`, 0 unhit groups).
  - `make -C dv/subsystem/top_smoke/sim ai_smoke`: `TEST PASS`.

## UVM Platform Deep Audit Remediation (7 Issues: P0-1..P0-5 & P1-1..P1-2) — 2026-12-01

Resolved all 7 verification-platform audit findings on `integration/nmaforge-v1.6_uvm_platform`
(VCS `V-2023.12-SP1_Full64`, pre-layout RTL):

- **P0-1 (Full-Tensor Golden Prediction) & P1-1 (Bit-Exact IEEE-754 FP16/BF16)**:
  - Upgraded `dv/uvm/env/model/ai_accel_reference_model.svh` to return `ai_expected_result`
    containing `completion_result`, `element_count`, `skip_reason`, and the full
    `expected_writes[$]` list across INT8 VDOT (`0x10`), multi-row INT8 GEMV (`0x11`),
    CNM Banked VDOT (`0x20`), BF16/FP16 Dot (`0x50`/`0x51`), and multi-word KV Cache
    Write/Read (`0x43`/`0x44`, honoring `cache_offset = aux0[15:0]*src0_stride + aux0[31:16]*src1_stride`).
  - Replaced `shortreal` with pure integer-arithmetic bit-exact IEEE-754 FP16/BF16 -> FP32
    multiply and FP32 sequential add (canonical qNaN `0x7FC0_0000`, signed zero, Inf,
    gradual underflow/subnormals, RNE) matching `dv/block/compute/fp/model/fp_reference.py`.
- **P0-2 (Dual Independent Memory Images + Strict CRV Mode)**:
  - Split `dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh` into independent
    `expected_mem_byte` (updated only by legal Host/DMA writes and independent Golden Model
    commits, never DUT compute writes) vs `model_byte` (`Observed Memory`), checking every
    expected output word (`GOLDEN_TENSOR_MISSING_WRITE` / `GOLDEN_TENSOR_MISMATCH`) on both
    completion and no-CPLQ retirement.
  - Added `strict_golden_mode` (enabled in `ai_crv_system_test.svh`), failing immediately
    (`GOLDEN_STRICT_SKIP`) if any CRV task prediction is skipped.
- **P0-3 (Bidirectional AXI4 Ledger & B-after-WLAST Ordering)**:
  - Upgraded `dv/uvm/env/scoreboard/ai_axi4_ledger.svh` with bidirectional `RRESP`/`BRESP`
    checking (`AXI_LEDGER_RRESP_MISMATCH`, `AXI_LEDGER_BRESP_MISMATCH`) + `fault_tokens_consumed`
    accounting, and strict per-write `B`-after-`WLAST` sequencing (`AXI_LEDGER_EARLY_B_BEFORE_WLAST`).
- **P0-4 (True Concurrent CRV) & P0-5 (Event-Triggered Reset/Fault Agent)**:
  - Connected `compute_monitor.ap` to `ai_reset_fault_driver.compute_imp` in
    `dv/uvm/env/ai_reset_fault_agent.svh` & `dv/uvm/env/ai_accel_env.svh`, adding Monitor
    event triggers (`RF_TRIG_DESC_FETCH`, `RF_TRIG_ENGINE_LAUNCH`, `RF_TRIG_SPAD_READ`,
    `RF_TRIG_RESULT_WB`, `RF_TRIG_CPL_WORD`, `RF_TRIG_ENGINE_BUSY`).
  - Upgraded `dv/uvm/tests/sequences/ai_crv_workload_seq.svh` with wider shapes (`k_words<=6`,
    `m_size<=6`, INT8 `-32..31`, rich IEEE-754 FP16/BF16 pools including signed zero, subnormals,
    and RNE fractions), concurrent `fork...join` telemetry polling during multi-engine compute,
    and two event-triggered mid-flight resets (`RF_COLD_RESET` on `RF_TRIG_ENGINE_LAUNCH` and
    `RF_WARM_RESET` on `RF_TRIG_CPL_WORD` word 2).
- **P1-2 (SPEC-Backed Legal Cross Matrix & Structured Semantic Coverage)**:
  - Added SPEC-backed `ignore_bins` to `cx_fault_engine_recovery` in
    `dv/uvm/env/coverage/ai_system_stress_coverage.svh` excluding architecturally impossible
    fault×engine×recovery combinations, plus passive Monitor/Reset-Agent-driven
    `crv_workload_cg` and `reset_phase_cg`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_crv_system`: PASS (`0/0/0`, `rounds=10 tasks=23`,
    `golden_checks=20 tensor_words=36 golden_skips=0`, `event_triggered_resets=2`,
    `partial_reset=1`, `AXI_LEDGER_SUMMARY errors=0`, `crv_workload=96.5%`, `reset_phase=59.5%`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_7issues_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 23 UVM tests (`0/0/0`;
    `p1_stress_s1`: `fault_tokens=4 errors=0`, `cross_3d=13.59%`, `boundary=100.0%`;
    merged DUT-only URG: `SCORE=71.22%`, `LINE=79.28%`, `COND=73.82%`, `TOGGLE=68.97%`,
    `FSM=38.66%`, `BRANCH=72.07%`, `GROUP=94.49%` across 13 groups with 0 unhit groups).

## Sprint 2 & 3 UVM Architecture Upgrade: Unified Golden Model, Reset/Fault Agent, and System CRV Generator — 2026-12-01

Completed Sprint 2 (`Unified Golden Model`) and Sprint 3 (`Reset/Fault Agent` +
`Constrained Random Workload Generator`) on `integration/nmaforge-v1.6_uvm_platform`
(VCS `V-2023.12-SP1_Full64`, pre-layout RTL), completing the full Figure 6
self-checking CRV UVM architecture:

- **Sprint 2 — Unified Opcode-Dispatched Golden Model (`P1-1`)**:
  - Exposed full launch descriptor parameters (`launch_{src0,src1,dst,length,m,n,k,shift,activation,bias_base,bias_enable,flags}`)
    into `ai_compute_cluster_obs.svh` and `ai_compute_cluster_monitor.svh`.
  - Upgraded `dv/uvm/env/model/ai_accel_reference_model.svh` with `predict_from_spad()`
    dispatching bit-exact Shadow SPAD prediction for INT8 VDOT (`0x10`), INT8 GEMV (`0x11`),
    CNM Banked VDOT (`0x20`, 4 banks × `k_words` with `ACT_RELU`), FP16 Dot (`0x51`),
    BF16 Dot (`0x50`), and KV Cache (`0x43`).
  - Integrated launch-time snapshot prediction into `dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh`:
    completion `result` and `elements` are independently checked (`GOLDEN_RESULT_MISMATCH`)
    and feed `Completion Transport Checker` words `[2:3]` without self-bootstrapping.
- **Sprint 3 — Standalone Reset/Fault Agent & System CRV Generator (`P1-2`)**:
  - Added `dv/uvm/env/ai_reset_fault_agent.svh` (`ai_reset_fault_item`, sequencer,
    driver with TLM analysis port, and agent) wired into `ai_accel_env` and
    `vsqr.reset_fault_sqr`.
  - Added `dv/uvm/tests/sequences/ai_crv_workload_seq.svh`,
    `dv/uvm/tests/e2e/ai_crv_system_test.svh`, and `make -C dv/uvm/sim uvm_crv_system`
    (also integrated as `crv_s1` in `uvm_p2_dut_cov_regress`), randomizing multi-task
    descriptor graphs (opcode, shape, post-op shift/activation/bias, operand slots,
    `signal_mask`/`wait_mask` dependencies), AXI4 stall/OoO profiles, DMA round-trips,
    and mid-run warm reset via `reset_fault_agent`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_crv_system`: PASS (`0/0/0`, 8 rounds / 24 randomized tasks /
    3 DMA round-trips / 1 warm reset; `golden_checks=24/24`, `id_matched=24/24`,
    `AXI_LEDGER_SUMMARY errors=0`, `CLUSTER_MEMORY_SCOREBOARD mismatches=0`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_sprint23_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 23 UVM tests (`0/0/0`);
    DUT-only coverage improved across every metric: Line `79.77%` (`+1.38%`),
    Cond `73.91%` (`+1.75%`), Toggle `69.56%` (`+4.23%`), FSM `39.78%` (`+2.42%`),
    Branch `72.75%` (`+1.91%`), Group `97.60%` (10/11 groups at `100.00%`).

## Sprint 1 UVM Platform Hardening: AXI4 Ledger, Task Identity Lifecycle, and Fault Oracle — 2026-12-01

Completed Sprint 1 (P0 credibility upgrades toward the self-checking CRV
architecture) on `integration/nmaforge-v1.6_uvm_platform` (VCS `V-2023.12-SP1_Full64`,
pre-layout RTL):

- **Always-On Per-ID AXI4 Transaction Ledger (`P0-3`)**:
  - Added `dv/uvm/env/scoreboard/ai_axi4_ledger.svh` and wired it into
    `dv/uvm/env/ai_accel_env.svh` (connected to `axi4_agent.monitor`,
    `compute_monitor` reset epoch, and `sys_vif`).
  - Tracks `AR`/`R` and `AW`/`W`/`B` per AXI ID (0..15): enforces 4 KiB boundary
    and beat-size legality, strict per-ID response ordering with legal cross-ID
    OoO, exact beat-count vs `RLAST`/`WLAST`, orphan/duplicate `R`/`B` detection,
    per-transaction/per-beat expected `RRESP`/`BRESP` validation via `sys_vif`,
    and end-of-test zero-leak drain checking.
- **Task Lifecycle Identity & `cplq_size == 0` Coverage (`P0-2`)**:
  - Exposed `launch_task_id` and `processor_event_{valid,error,error_code}` via
    `dv/uvm/tb/ai_accel_whitebox_bind.sv`, `ai_compute_cluster_if.sv`,
    `ai_compute_cluster_obs.svh`, and `ai_compute_cluster_monitor.svh`.
  - Upgraded `dv/uvm/env/scoreboard/ai_compute_cluster_scoreboard.svh` to match
    engine launches by exact `(task_id + opcode)` identity (`id_matched=30/30` in
    `uvm_p1_system_stress`) and to track and retire `cplq_size == 0` tasks on
    `event_valid` (`no_cpl_retired=3`, total `31 + 3 == 34` descriptors).
- **Monitor-Decoded Fault Oracle & Semantic Cross Coverage (`P0-1`)**:
  - Upgraded `dv/uvm/env/coverage/ai_system_stress_coverage.svh` to decode actual
    observed fault/engine/recovery directly from hardware `event_error_code` /
    `completion_error_code` / AXI `RRESP`/`BRESP` (never sampling `expected_*`),
    added `P1_FAULT_PARITY_ERROR`, and added standalone 3D cross reporting
    (`cross_3d_cov`).
  - Immediately caught and fixed a real stimulus mis-sampling bug in
    `dv/uvm/tests/sequences/ai_p1_system_stress_seq.svh` Phase 3a: after Phase 1's
    12-task ring-wrap loop left `CMD_HEAD=2`, Phase 3a wrote `CMD_TAIL=2` and
    triggered `ERR_EMPTY (4'd8)` instead of fetching illegal opcode `0xFE`.
- **Verification**:
  - `make -C dv/uvm/sim uvm_p1_system_stress`: PASS (`0/0/0`, 14/14 monitor-validated
    fault cases, `AXI_LEDGER_SUMMARY ar=43 rd_done=43 ooo_rd=2 rd_err_beats=4 aw=6
    wr_done=6 errors=0`, `CLUSTER_TASK_LIFECYCLE descriptors=34 launches=30
    id_matched=30 retired=31 no_cpl_retired=3`, `cross_3d_cov=8.64%`).
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_sprint1_cov`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across all 22 UVM tests (`0/0/0`;
    DUT-only Line `78.39%`, Cond `72.16%`, Toggle `65.33%`, FSM `37.36%`,
    Branch `70.84%`, Group `97.60%` with 10/11 groups at `100.00%` and
    `p1_fault_recovery_cg` honestly reported at `73.59%`).

## Verification platform and task lifecycle scoreboard — 2026-12-01

Extended the UVM evidence checks after correcting monitor-derived P1 coverage.
The P1 Make target now requires a nonzero validated-fault and boundary sample
summary. The real Compute Cluster target requires the passive task lifecycle
scoreboard to observe descriptors, launches, retired completions, completion
words, and CPLQ tail commits, with zero duplicate descriptors and unmatched
completions.

- `ai_compute_cluster_scoreboard` tracks fetched descriptor Task IDs and
  opcodes, observed engine launches, ordered completion ownership, all four
  accepted completion words, tail advancement, reset epochs, abandoned work,
  and duplicate/unmatched events. Macro child descriptor fetches are not
  counted as independent parent tasks.
- `make -C dv/uvm/sim uvm_p1_system_stress` and
  `make -C dv/uvm/sim uvm_p0_vseq_reactive` pass. P1 coverage remains partial:
  14 validated cases and 77.6% fault × engine × recovery coverage; the nine
  configured boundary points report 100%.
- `make -C dv/uvm/sim uvm_compute_cluster_regress COMPUTE_CLUSTER_UVM_OUT=/tmp/nmaforge_task_lifecycle_cluster_20261201`
  passes three seeds. Per seed the scoreboard reports 50 descriptors, 50
  launches, 41 completion retirements, 164 completion words, 9 reset-abandoned
  tasks, and zero duplicate descriptors or unmatched completions. UVM severity
  is 0/0/0.
- `make -C dv/uvm/sim uvm_compute_cluster_mutation COMPUTE_CLUSTER_UVM_OUT=/tmp/nmaforge_task_lifecycle_cluster_20261201 COMPUTE_CLUSTER_MUTATION_OUT=/tmp/nmaforge_task_lifecycle_mutations_20261201`
  catches all 27 injected observation corruptions, including completion owner
  and completion data mutations.
- `make -C dv/uvm/sim uvm_external_macro_ddr_e2e` passes with one parent task,
  one completion, four completion words, and no lifecycle scoreboard errors.
  `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_unified_task_scoreboard_20261201`
  passes its no-unhit-functional-group gate.

This closes the test-platform accounting gaps exercised by these runs. It does
not close the full requested scenario inventory. In particular, reset during
each individual completion word, exhaustive AXI response/backpressure and RID
crosses, all requester/bank arbitration combinations, complete numeric corner
matrices, real GPT-2/vision-transformer RTL workloads, and gate-level
equivalence remain open. The P1 functional cross is still 77.6%, not closed.

## P2 verification platform follow-up — 2026-11-30

Rechecked the current worktree with VCS `V-2023.12-SP1_Full64`. The focused P1
run exposed that the previous system-stress fault coverage sampled labels from
the sequence and crossed only fault/recovery. That evidence did not establish
fault × engine × recovery closure. Coverage now includes all three dimensions
and samples only after passive AXI, AXI-Lite, and compute monitors observe the
fault and recovery events.

- `make -C dv/uvm/sim uvm_p1_system_stress` passes with UVM warning/error/fatal
  `0/0/0`. It validates 14 exercised fault/recovery cases and reports
  `fault_engine_recovery_cov=77.6%`; full cross closure remains open.
- The same run observes queue/DMA boundary coverage from passive bus/compute
  monitors and reports `boundary_cov=100.0%` for the nine configured P1 points.
  A doorbell while CPLQ is full reports `ERR_CPL` with `CMDQ_HEAD` preserved.
  After consuming a completion and retrying the doorbell, that task commits
  exactly once. Twelve additional real-top VDOT tasks make three more trips
  around CMDQ/CPLQ and check each command/completion pointer, all four
  completion words, and each Task ID.
- `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_dut_cov_monitor_20261130_sw_abort_bin` passes all 22 runs
  with UVM warning/error/fatal `0/0/0`. URG reports 11 functional covergroups,
  97.96% overall, `p1_fault_recovery_cg=77.59%`, and
  `p1_boundary_cg=100.00%`. The target rejects zero-hit groups and does not
  label partial cross coverage as closure.
- The prior `functional_groups=100.00%` claim is withdrawn for this worktree.
- `make -C dv/block/control/sim uvm_regress` and
  `make -C dv/block/dma/sim uvm_regress` pass. `make -C dv/uvm/sim
  uvm_p0_vseq_reactive` passes the descriptor-fetch error/recovery scenarios,
  and `make -C dv/subsystem/top_smoke/sim ai_smoke` ends with `TEST PASS`.
- The DUT-only URG `-hier` / `-elfile -excl_strict` flow and its Matrix FSM
  exclusions remain in the current Makefile/waiver list; their aggregate
  coverage percentages are not refreshed by this focused P1 run.

**VC Formal evidence recorded for this worktree**:
  - **Matrix FSM guards** (`make -C dv/block/compute/matrix/formal`):
    **5/5 `PROVEN` + 2/2 `COVERED`** (exit 0).
  - **Parallel Compute Dispatcher** (`make -C dv/subsystem/tensor_datapath/formal dispatcher-pairs TIMEOUT=600`):
    added `ap_same_engine_mutual_exclusion`, `ap_completion_in_order_retirement`,
    and `ap_abort_drains_all_engines_idle` -> **`PARALLEL_DISPATCHER_PAIRS_FORMAL_PASS`**
    (**8/8 `PROVEN` + 7/7 `non_vacuous` + 23/23 `COVERED`**).
  - **FP Core**: canonical (`make -C dv/block/compute/fp/formal run`) **12/12 `PROVEN`
    + 2/2 `COVERED`**; full-domain writeback exclusion (`parity-full-writeback-domain`)
    **1/1 `PROVEN` + `non_vacuous` + 2/2 `COVERED`**. Unbounded
    `ap_parity_progress_stays_before_cutoff` remains inconclusive within the 150s–180s
    probe budget and is not claimed as closed.

## Formal property expansion — 2026-12-01

Expanded the dispatcher, command-processor completion writer, and SPAD arbiter
formal harnesses with queue-capacity and retirement ownership checks, abort
drain/error-priority checks, four-word completion commit and stall stability,
completion-writer reset-epoch clearing, response-owner checks, and bounded
fairness for the core, banked/CNM, and DMA admission classes. The dispatcher
also checks launch-to-accepted-descriptor correspondence and Task ID mapping.
The CP harness explicitly ties off the newly added dependency-event inputs.

- Pre-expansion VC Formal log for the dispatcher proves 14 assertions, finds 12
  non-vacuous antecedents, and covers all 23 engine-pair/abort scenarios. The
  three added launch correspondence/Task ID assertions raise the checked gate
  to 17 proven and 15 non-vacuous. The current-tree rerun
  `make dispatcher-pairs OUT=/tmp/nmaforge_formal_dispatcher_final_20261201 TIMEOUT=600`
  could not acquire a VC Formal license, so those final three assertions remain
  unverified. The updated Makefile gate requires the full 17/15/23 result.
- The CP completion writer's four-word completion and stalled-payload checks
  are covered by the prior 9/9 proof log, with 9/9 non-vacuous assertions and
  3/3 covers. The subsequently added reset-epoch property raises the gate to
  10/10. Its current-tree command
  `make completion-ownership VCF=/opt/Synopsys/vc_formal/V-2023.12-SP2/bin/vcf OUT=/tmp/nmaforge_formal_cp_completion_final_20261201 TIMEOUT=300`
  could not acquire a VC Formal license; reset-epoch clearing is unverified.
- SPAD arbiter decode/owner/fairness checks passed in the refined harness with
  14/14 proven, 13/13 non-vacuous, and 5/5 covers. Matrix FSM guards passed
  with 5/5 proven, 5/5 non-vacuous, and 2/2 covers. These are pre-layout RTL
  proofs under their harness assumptions, including bounded arbitration
  fairness assumptions; they are not whole-chip formal closure.
- The full-domain FP parity-progress run
  `make -C dv/block/compute/fp/formal parity-full-progress-assume OUT=/tmp/nmaforge_formal_fp_progress_20261201`
  ended by `SIGTERM` while checking the progress assertion. It produced no
  final proof result and is recorded as inconclusive. The separate canonical
  FP and full-domain writeback-exclusion proof results above remain valid.

VC Formal V-2023.12-SP2 license connectivity was unavailable during the final
dispatcher and CP reruns. The unresolved properties must be rerun after the
license endpoint is reachable; no complete dispatcher/CP proof pass is claimed.

## Fix `axi_desc_fetch` early-beat `RLAST` drain defect (`A10-BUG-008`) — 2026-11-30

Fixed the external descriptor fetch AXI4 read-burst drain defect previously
caught by the P0 reactive test and recorded it as `A10-BUG-008` in
`docs/verification/A10_BUG_REGISTER.md` (VCS/SpyGlass `V-2023.12-SP1`,
pre-layout RTL):

- **Root Cause & Pre-Fix Reproduction**:
  - In `rtl/control/descriptor/axi_desc_fetch.v`, receiving a non-OKAY
    `m_axi_rresp` on beat 0/1/2 caused `DATA -> DONE -> IDLE` immediately
    without draining remaining beats of the 4-beat `ARID=0` burst through
    `m_axi_rlast`, dropping `m_axi_rready` and wedging the AXI4 read channel.
  - Reproduced on commit `a117c153` with `make -C dv/uvm/sim uvm_p0_vseq_reactive`
    after sweeping `DECERR`/`SLVERR` across beats 0..3: failed with
    `UVM_FATAL [P0_DMA_TIMEOUT]` at 142.68 µs during the subsequent DMA read.
- **RTL & DV Fix**:
  - Updated `rtl/control/descriptor/axi_desc_fetch.v` to latch sticky `error <= 1'b1`
    on any beat/protocol error (`beat_err`) and keep `DATA` active (`m_axi_rready=1`
    for `m_axi_rid==4'd0`, `busy=1`) until `m_axi_rlast` is consumed before entering
    `DONE -> IDLE`; separated `beat_r` next-value logic into combinational wires
    (`beat_advance`/`beat_next`) so SpyGlass lint stays at 0 reported warnings with
    no new waiver.
  - Updated `dv/uvm/tests/sequences/ai_p0_vseq_reactive_seq.svh` Phase 2 to sweep
    beats 0..3 (`DECERR`/`SLVERR`) without reset and `dv/uvm/tests/sequences/ai_p1_system_stress_seq.svh`
    Phase 3d to inject beat-0 `DECERR` followed immediately by a healthy external
    descriptor fetch without reset.
- **Verification**:
  - `make -C dv/uvm/sim uvm_p0_vseq_reactive`: PASS (`UVM_WARNING/ERROR/FATAL = 0/0/0`,
    `[P0_DECERR_IRQ_PASS]`, `[P0_VSEQ_REACTIVE_PASS]`).
  - `make -C dv/uvm/sim uvm_p1_system_stress`: PASS (`UVM_WARNING/ERROR/FATAL = 0/0/0`,
    `[P1_FAULT_CROSS_PASS]`, `[P1_SYSTEM_STRESS_PASS]`, `boundary_cov=100.0%`).
  - `make -C dv/subsystem/top_smoke/sim ai_smoke`: `TEST PASS` (541.89 µs).
  - `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345`:
    `TEST PASS` (686.29 µs).
  - `cd dv/spyglass && ./run_spyglass_a8.sh lint`: PASS (`0 Fatals, 0 Errors,
    0 Reported Warnings, 31 Waived Warnings, increases=0`).

## P1 system stress & P2 DUT-only coverage / VC Formal closure — 2026-11-30

Completed P1 system-level stress/cross-coverage additions and P2 DUT-only URG
coverage filtering + VC Formal verification on the post-Lint/CDC/port-cleanup
RTL (VCS `V-2023.12-SP1_Full64`, VC Formal `V-2023.12-SP2`, pre-layout RTL):

- **P1 System Stress & Cross Coverage**:
  - Added `dv/uvm/env/coverage/ai_system_stress_coverage.svh`,
    `dv/uvm/tests/sequences/ai_p1_system_stress_seq.svh`, and
    `dv/uvm/tests/e2e/ai_p1_system_stress_test.svh` (`make -C dv/uvm/sim uvm_p1_system_stress`).
  - Covers external DDR CMDQ + multi-engine interleave + CMDQ/CPLQ ring wrap +
    CPLQ full backpressure + partial host `WSTRB` + IRQ W1C, DMA 4 KiB crossing +
    narrow 32-bit burst + 4-outstanding OoO `RID` return, fault × engine × recovery
    cross (illegal opcode, SPAD write protection, DMA AXI `SLVERR`, external
    descriptor `DECERR`, watchdog, SW abort, warm reset), plus seed-driven
    randomized stress rounds (`boundary_cov=100.0%`).
- **P2 DUT-Only URG Coverage Flow**:
  - Added `dv/uvm/sim/dut_only_cov.hier` (filters strictly to `tb_ai_accel_uvm.dut`,
    excluding TB, UVM, DDR model, Verdi helper module, and `u_whitebox_probe`) and
    auditable `dv/uvm/sim/dut_cov_waivers.el`.
  - `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=/tmp/nmaforge_p2_dut_only_cov_run2`:
    **`P2_DUT_ONLY_COV_REGRESS_PASS`** across 7 top-level UVM tests (`ral_sanity`,
    `p0_reactive`, 2-seed `p1_stress`, `mixed_e2e`, `macro_e2e`, `cluster_e2e`),
    all `UVM_WARNING/ERROR/FATAL = 0/0/0`.
    DUT-only (`tb_ai_accel_uvm.dut`) metrics: Line `77.81%`, Cond `70.89%`,
    Toggle `64.65%`, FSM `36.06%`, Branch `70.15%`, Assert `100.00%`, Group `84.32%`.
- **P2 VC Formal Proofs (on current post-Lint RTL)**:
  - Matrix FSM guards (`make -C dv/block/compute/matrix/formal`): **5/5 `PROVEN` + 2/2 `COVERED`** (exit 0).
  - Parallel Compute Dispatcher (`make -C dv/subsystem/tensor_datapath/formal dispatcher-pairs TIMEOUT=600`):
    **`PARALLEL_DISPATCHER_PAIRS_FORMAL_PASS`** (**5/5 `PROVEN` + 4/4 `non_vacuous` + 23/23 `COVERED`**).
  - FP Core canonical (`make -C dv/block/compute/fp/formal run`): **12/12 `PROVEN` + 2/2 `COVERED`** (exit 0).

## P0 system UVM platform upgrade — 2026-11-30

Completed P0 system-level UVM architecture upgrades under `dv/uvm/` (VCS
V-2023.12-SP1_Full64, pre-layout RTL):

- **UVM RAL (`ai_accel_reg_block`)**: Added `dv/uvm/env/ral/ai_axil_reg_adapter.svh`
  and `dv/uvm/env/ral/ai_accel_reg_block.svh` covering all 95 CSRs (`0x000`–`0x1B0`)
  with explicit `uvm_reg_predictor` integration in `ai_accel_env`. Added
  `make -C dv/uvm/sim uvm_ral_sanity` (`ai_ral_sanity_test`: standard
  `uvm_reg_hw_reset_seq` across 95 CSRs, `uvm_reg_bit_bash_seq` across 59 RW CSRs,
  RO write-protection SLVERR, unmapped address SLVERR, and partial WSTRB SLVERR).
- **Reactive AXI4 Slave Agent & Virtual Sequencer**: Added `ai_axi4_slave_item`,
  `ai_axi4_slave_sequencer`, `ai_axi4_slave_driver`, `ai_sys_ctrl_if`, and
  `ai_accel_virtual_sequencer`, plus opt-in legal AXI4 OoO `RID` return and
  `SLVERR`/`DECERR` injection in `dv/block/dma/env/axi_memory_model.sv`. Added
  `make -C dv/uvm/sim uvm_p0_vseq_reactive` (`ai_p0_vseq_reactive_test`: 256-word
  4-outstanding OoO DMA load/store with `ooo_swaps=2`, external descriptor
  `DECERR` + `IRQ` + RAL W1C clear, and `sys_vif` warm-reset recovery).
- **Standalone Whitebox `bind` Probe**: Extracted all `dut.*` internal probes and
  SVAs from `dv/uvm/tb/tb_ai_accel_uvm.sv` into `dv/uvm/tb/ai_accel_whitebox_bind.sv`
  (guarded by `` `ifndef GATE_SIM ``) so `tb_ai_accel_uvm` binds strictly to the
  standard chip-IP port boundary.
- **Verification**: All 6 top-level UVM tests passed with `UVM_WARNING/ERROR/FATAL = 0/0/0`:
  `ai_version_smoke_test`, `ai_ral_sanity_test`, `ai_p0_vseq_reactive_test`,
  `ai_mixed_precision_ddr_e2e_test`, `ai_external_macro_ddr_e2e_test`, and
  `ai_compute_cluster_e2e_test` (seed `20261025`, `checked_words=5368`,
  `mismatches=0`, `focused_compute_cg_applicable=100.0%`).
- **RTL Finding Caught by P0 Reactive Test**: `rtl/control/descriptor/axi_desc_fetch.v:42`
  exits `DATA -> DONE -> IDLE` immediately on a non-OKAY response on beat 0/1/2
  without draining remaining beats through `m_axi_rlast`, which can stall an AXI4
  slave on subsequent transactions. Tracked for dedicated RTL fix + regression.

## Top-level IP boundary port cleanup — 2026-11-30

Removed the 11 non-ABI debug/observability output ports from `rtl/top/ai_accel_top.v`
(`cmdq_desc_base`, `doorbell_pulse`, `launch_task_id`, 6 `cnm_*` counters, and
`dma_rd_outstanding_live` / `dma_rd_highwater_live`) so the chip-IP boundary exposes
only standard `aclk`/`aresetn`, `S_AXI`, `M_AXI`, and `irq` ports.

- Updated top-level instantiations and SVA taps in `dv/subsystem/top_smoke/tb/tb_ai_accel_smoke.sv`,
  `dv/uvm/tb/tb_ai_accel_uvm.sv`, and `fpga/xilinx_a7_100t/rtl/fpga_ai_accel_smoke_top.v`
  (SVA taps now connect directly to `dut.submit` and `dut.fetch_base[31:0]`).
- Sub-block observability outputs remain intact for block/subsystem testbenches; the
  10 intentional top-level unconnected instance outputs (`W287b`) are scoped with
  exact file/DU/message waivers (0 regex/wildcard) in `dv/spyglass/a8_lint_waivers.swl`.
- Verification (pre-layout RTL, SpyGlass/VCS V-2023.12-SP1):
  - `cd dv/spyglass && ./run_spyglass_a8.sh all`: exit 0 (`lint/lint_rtl`,
    `cdc/cdc_verify_struct`, `rdc/rdc_verify_struct` all 0 Error / 0 Reported Warning;
    `lint_baseline.json` locked at 0 with `increases=0`).
  - `cd dv/subsystem/top_smoke/sim && make ai_smoke`: `TEST PASS` (541.89 us).
  - `cd dv/subsystem/top_smoke/sim && make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`: `TEST PASS` (686.29 us).
  - `cd dv/uvm/sim && make uvm_mixed_precision_ddr_e2e`: PASS (`UVM_WARNING/ERROR/FATAL = 0/0/0`).

## Lint, CDC, and RDC full convergence — 2026-11-30

Completed full RTL Lint, CDC, and RDC convergence on branch
`integration/nmaforge-v1.5_lint_cdc_rdc` using SpyGlass V-2023.12-SP1, VCS
V-2023.12-SP1_Full64, and VC Formal V-2023.12-SP2 (pre-layout / pre-signoff RTL
evidence; Product Top keeps `VCS` behavioral RAM and `SPAD_WORDS_PER_BANK=256`).

- **Product Top Lint** (`cd dv/spyglass && bash ./run_spyglass_a8.sh lint`):
  0 Fatal, 0 Error, **0 Reported Warning**, 21 exact single-process FSM waivers
  (`STARC05-2.11.3.1`, 0 regex/wildcard in `dv/spyglass/a8_lint_waivers.swl`),
  3 Infos; `dv/spyglass/lint_baseline.json` locked to `0` (`increases=0`).
  Eliminated all 114 `W415a`, 124 `STARC05-2.2.3.3`, and 56 `W426` warnings in
  RTL (including removing `ai_parallel_compute_dispatcher.v` state-mutating tasks
  and in-source pragma, and adding missing `default:` state recovery to
  `ai_conv3x3_linebuffer_core.v` and `ai_kv_cache_engine.v`).
- **Product Top CDC** (`bash ./run_spyglass_a8.sh cdc`):
  0 Error, **0 Warning**, 37 Infos (`filter_unused_synchronizer` restored under
  `a8_static.prj` `cdc/cdc_verify_struct`; external synchronous `aresetn` release
  contract documented in `docs/spec/SPEC_ZH.md`).
- **Product Top RDC** (`bash ./run_spyglass_a8.sh rdc`):
  0 Error, **0 Warning**, 31 Infos in 50s (`report_all_reset_cross no` under
  `a8_static.prj` `rdc/rdc_verify_struct` avoids enumerating 32,768 unreset
  behavioral SRAM flops while checking all inter-reset-domain crossings).
- **Dual-Clock CDC & RDC** (`bash ./run_spyglass_a8.sh dual_cdc` / `dual_rdc` +
  `vcf -batch -f dv/block/cdc/formal/run_cdc_datahold.tcl`):
  - `ai_async_fifo.v` derives `wr_ptr_bin`/`rd_ptr_bin` combinatorially from Gray
    pointers; `cdc_dual_clock_constraints.sgdc` stops false inter-FIFO coherency
    at `event_buffer_u.valid_r`.
  - `cdc/cdc_verify`: `Ac_conv01 = 0`, **4/4 `Ac_conv04` PROVED**,
    **2/2 `Ac_cdc01a` PROVED**, 0 failures; the two bounded `Ac_datahold01a`
    checks are supplemented by VC Formal **12/12 unbounded `PROVEN` (non-vacuous)
    + 6/6 `COVERED`** on `ai_ctrl_compute_cdc` (`DEPTH=16`).
  - `rdc/rdc_verify_struct`: 0 Error, **0 Warning**, 84 Infos in 15s (keeping
    `report_all_reset_cross yes` with exact `reset_filter_path` on
    `command_fifo.mem` and `completion_fifo.mem`).
- **Regressions**: `make ai_cnm_signoff` (`TEST PASS`), `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`
  (`TEST PASS`, 686.29 us), `dv/block/cdc/sim` (`shell_run`, `command_path_run`),
  `ai_async_fifo*` / `ai_ctrl_compute_cdc` / `ai_dma_run`, `fp` (`add-test`,
  `dot-uvm-test`), `matrix` (`core-random-test`), `control` UVM, `dma` UVM,
  `parallel-uvm-regress` (3 seeds, 21/21 pairs, 0 UVM error/fatal), and
  `dv/uvm/sim` `make uvm_compile` all passed.

## Current-tree lint verification — 2026-11-29

Re-ran the lint goal on the current worktree after connecting the DMA live read-window
observability ports at `ai_accel_top`. The command
`cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash
./run_spyglass_a8.sh lint` completed with 0 errors, 343 warnings, and 3 infos.
The checked-in rule/file baseline remained at 397 warnings with `increases=0`.
The six CNM benchmark counters and the two DMA live counters are now consumed through
real hierarchy-level observation ports. This removed all current `W287b` and `W528`
findings without a broad waiver or a dead lint-only net.

`cd dv/subsystem/top_smoke/sim && make ai_smoke` remains `TEST PASS`. The remaining
warning classes are `W415a` (141), `InitValUsingNBA` (124), `W426` (56),
`SepStateNextLogic` (21), and `AsyncResetOtherUse` (1). No lint or CDC sign-off claim
was added.

## SpyGlass configuration correction — 2026-11-29

Corrected the SpyGlass V-2023.12-SP1 project methodology selection to use
`current_methodology`. The dual-clock project now uses `distributed_fifo yes` and no
longer defines `VCS`; the single-clock lint project retains `VCS` for its behavioral
scratchpad model. Re-ran all three goals in an isolated work directory linked to the
current worktree.

Lint reported 0 Fatal / 0 Error / 351 Warning / 3 Info, with 397 baseline warnings and
no rule/file increases. Single-clock CDC reported 0 Error / 1 Warning / 37 Info, with
zero unsynchronized crossings and zero convergences. The remaining warning is
`Reset_sync04` on the two same-clock reset paths listed in `dv/spyglass/LINT_TRIAGE.md`.
Dual-clock setup reported 0 Error / 0 Warning / 13 Info. Its structural goal reported
0 Error / 4 Warning / 96 Info, with zero unsynchronized crossings and zero convergences.
All four warnings are `Ac_conv04` and state `Gray encoding check:DISABLED`.

VCS V-2023.12-SP1 regressions passed in isolated copies of the current source tree.
Top smoke with four random cases and the 20-case seed-12345 run both ended in `TEST PASS`.
The four FIFO/CDC targets passed, including 256 accepted and received random FIFO items.
The command-path regression passed with two commands, two launches, two events, eight
completion words, and zero errors/overflow. Its compile log includes `TFIPC` for an
unconnected testbench port. Logs are in `/tmp/nmaforge-sg-verify.THmQ8i/` and
`/tmp/nmaforge-cdc-path-verify/`. These runs are dirty-worktree evidence and do not
constitute CDC sign-off.

## Dual-clock CDC warning closure — 2026-11-29

Re-ran the dedicated dual-clock command-path flow with SpyGlass V-2023.12-SP1 using
`cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh dual_cdc`.
The setup goal reported 0 Error / 0 Warning / 13 Info. The structural goal reported
0 Error / 4 Warning / 96 Info, with 0 unsynchronized crossings and 0 convergences.

The only remaining findings are four `Ac_conv04 Control Bus Gray Encoding` warnings on
the command/completion FIFO synchronized Gray-pointer buses. Each report says
`Gray encoding check:DISABLED`. The exact paths and the tool limitation are recorded in
`dv/spyglass/LINT_TRIAGE.md`. FIFO SVA, randomized FIFO/reset tests, and the independent
command-path regression remain the functional evidence. During this rerun, the FIFO SVA
stage-order checks were given a two-cycle local reset-release warm-up to avoid sampling a
partially repopulated synchronizer. The focused command
`cd dv/subsystem/top_smoke/sim && make ai_async_fifo ai_async_fifo_random ai_async_fifo_reset ai_ctrl_compute_cdc AI_SEED=12345`
then passed all four targets. This result is not a CDC sign-off.

## Lint P1/P2 current review — 2026-11-29

The final lint report is `dv/spyglass/a8_static/consolidated_reports/ai_accel_top_lint_lint_rtl/moresimple.rpt` with 0 Fatal / 0 Error / 343 Warning / 3 Info. The DMA
`rd_outstanding` and `rd_highwater` signals are connected to explicit top-level live
observability ports, while the six CNM benchmark counters remain connected through the
compute-cluster observation path. The report now contains no `W287b` or `W528`.

The remaining P1/P2 review is therefore limited to the scheduler task assignment,
sequential default-assignment, single-process FSM, and reset-classification findings.
They remain open for focused functional review and are not hidden with a broad waiver.

## Lint/CDC P1/P2 follow-up — 2026-11-28

Continued warning reduction on the active RTL. SpyGlass V-2023.12-SP1 lint ran with
`cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh lint` and reported 0 Fatal, 0 Error, 359 Warning, and 4 Info. The baseline checker reported `baseline=397; increases=0`.

The change set preserves the per-engine busy signals and reconstructs the packed view at the top, removes unused SFU divider/square-root ports, reuses matrix-array lane0 selected outputs in the matrix core writeback path, and removes an integer bit-select warning in the scratchpad mux. `make ai_smoke` passed with `TEST PASS`, and `make core-random-test` passed with `MATRIX_CORE_RANDOM_PASS cases=18 faults=35`.

Remaining W528/W287b items are documented in `dv/spyglass/LINT_TRIAGE.md` and remain subject to ABI/SVA ownership review. No lint or CDC sign-off claim is made.

## NMAForge V1.4 Round 41 — optional CNM build and pre-synthesis decision record (2026-11-28)

- **Optional CNM.** New `ai_accel_top` parameter `ENABLE_CNM` (default 1).
  - With 0, the bank-local CNM engine is not instantiated.
  - Its SPAD lanes stay idle, and a launch of `0x20/0x21` completes one
    cycle later with `ERR_OP`, so neither the queue nor the direct path can
    hang.
  - `CAP2[11]` reports the engine. The default build reads `CAP2=0xfff`; a
    build with 0 reads `0x7ff`.
  - Round 40 measured no decode benefit from the CNM, so the product PPA build
    uses `ENABLE_CNM=0`.
- **Decision record.** [PRE_SYNTHESIS_DECISIONS.md](verification/PRE_SYNTHESIS_DECISIONS.md)
  covers:
  - the RTL changes since the last DC run;
  - the decisions DC must settle (250 MHz, burst length, SFU cache depth,
    CNM, operand staging);
  - the three synthesis runs to request and the static-analysis order.
- **Verification.**
  - Default build: `make ai_smoke`, `make ai_run AI_RANDOM_CASES=20
    AI_SEED=12345` and `make -C dv/uvm/sim uvm_compile` pass.
  - CNM-free build: `make ai_no_cnm_check` passes (`CAP2=0x7ff`, VDOT and
    GEMV return `ERR_OP`).
  - The testbench hierarchical paths moved to `compute_cluster_u.g_cnm.banked_core_u`.

## NMAForge V1.4 Round 40 — memory-latency model, four-sequence decode, CNM attention study (2026-11-27)

- **Result.** GPT-2 small, 12 layers, GPTQ INT4, decode only, streaming memory
  with 100-cycle latency, bit-exact:
  - four sequences per step reach 54.6 tok/s at 250 MHz (4.58 M cycles/token);
  - one sequence reaches 14.7 tok/s, so batching gives 3.7×;
  - DDR bytes per token fall from 49.4 MB to 13.1 MB.
- **Testbench.** `axi_memory_model` gains opt-in `+AXI_MEM_READ_LATENCY=<n>`
  and `+AXI_MEM_STREAM=1`; the default timing is unchanged. The legacy model
  delivered one beat per 2–3 cycles, which inflated the Round 39
  exposed-DMA share.
- **Burst length.** 32-beat bursts gain 2.2% on the 1-layer final program and
  10–12% on DMA-bound batch decode at latency 100. They cost +8 Kbit. The
  default stays 16 until the PPA run.
- **Compiler.**
  - New `sw/compiler/gpt2_batch.py` (lockstep multi-sequence decode).
  - V^T cache byte insertion through a lane-expanded V^T GEMM (N = 16) plus a
    32-bit RESIDUAL merge.
  - Per-slot attention accumulated with the GEMM epilogue.
  - `0x21` footprint model in `nmaf/program.py`.
- **CNM attention (negative).** Moving S/AV onto the bank-local CNM `0x21`
  with Matrix/CNM interleaving is 3.7–10.8% slower than Matrix attention at
  kmax 64 and 256. The CNM streams about 5 B/cycle (against the Matrix's 13),
  the issue is in order, and the SPAD has one port. The mode stays
  experimental.
- **Verification.** Batch programs are bit-exact (1 and 12 layers, Matrix and
  CNM attention, kmax 64/256, 16/32-beat). Smoke and DMA UVM (19 tests) pass.
  NOT RUN: SpyGlass, formal, DC. Area is pending synthesis.

See the [report](benchmark/NMAFORGE_V1_4_ROUND40_BATCH_DECODE_BANDWIDTH.md).

## NMAForge V1.4 Round 39 — Matrix GEMM read pipeline, VCS scratchpad fix, GPTQ INT4 (2026-11-27)

- **Result.** GPT-2 small, 12 layers, prompt + 8 decode, bit-exact on Product
  Top:
  - Round 38 program on the new RTL: 181,354,731 cycles (−18.1% vs 221.5M);
  - GPTQ INT4 for all weights: 164,124,531 cycles (−25.9%);
  - against the Round 36 baseline these are −50.6% and −55.3%.
  - GPT-2 1-layer final configuration: 10.42M (−19.0%).
  - DeiT layer 0: 2.85M (−13.9%).
- **RTL (ABI unchanged).** In `ai_tensor_matrix_core`:
  - bias tiles read as banked lines;
  - GEMM operand staging with self-timed per-buffer prefetch
    (`ENABLE_GEMM_OPERAND_STAGE`), so a decode K group takes about 5 cycles
    instead of 8.5.
- **Bug fix.** In the `+define+VCS` scratchpad model, line reads now have
  two register stages, matching XPM `READ_LATENCY=2`. With one stage, a line
  access in the next cycle overwrote the data the arbiter returns two cycles
  after the request. The faster Matrix exposed this: a queued DMA store wrote
  old ACC data into the DDR K cache. The defect predates this round.
- **Compiler.** GPTQ error propagation for INT4 block-exponent weights
  (`--no-gptq` disables it). Integer PPL on 10×256 windows, INT8 51.25:
  - INT4 MLP: 58.14 → 54.60;
  - INT4 everywhere: 64.14 → 58.35 at 0.53× weight bytes.
- **Not adopted.** `0x52` GEMV for decode: measured, not faster.
  `DMA_MAX_BURST_BEATS=32`: passes, but the near-zero-latency AXI model cannot
  show its gain; the default stays 16.
- **Verification.**
  - Top: smoke, `ai_run 20/12345`, qdma+INT4 self-test, DMA block TB,
    `uvm_compile`.
  - Block: matrix regressions (bias-line faults added, 38 → 40 faults),
    4×4 handoff build, DMA/SPAD subsystem.
  - UVM: control (9 tests) and DMA (19 tests).
  - NOT RUN: SpyGlass, formal, DC. Staging flops and the bias-line path are
    open PPA items.
  - The 4×4 `core-random-test` `run_outstanding_abort` failure reproduces on
    the Round 38 HEAD.

See the [report](benchmark/NMAFORGE_V1_4_ROUND39_MATRIX_DECODE_GPTQ.md).

## NMAForge V1.4 Rounds 37–38 — queued DMA overlap, GEMM accumulate, INT4 weights, LN fast path (2026-11-27)

- **Result.** GPT-2 small, 12 layers, prompt + 8 decode steps, bit-exact on
  Product Top: 221,473,132 cycles end to end. Round 36 was 366.9M (compute +
  fenced DMA), so this is −39.6%. DeiT-Tiny 12 layers: 39,211,913 cycles,
  against 45.7M in Round 35 (−14.1%).
- **RTL.** Four changes:
  - queued DMA `0x60` as dispatcher engine 7 (`CAP2[8]`);
  - GEMM accumulate epilogue, `0x30/0x31 flags[7]` (`CAP2[9]`);
  - INT4 block-exponent expansion on DMA load, `0x60 flags[1]` (`CAP2[10]`);
  - SFU stream row cache of 1024 entries, so LayerNorm with D ≤ 1024 uses the
    fast path.
  `CAP2=0x7ff`.
- **Accuracy.** Integer GPT-2 PPL on 10×256 windows: INT8 51.25; INT4 for the
  MLP only 58.20 (0.69× weight bytes); INT4 everywhere 64.14 (0.53×). The
  reported final configuration uses INT4 for the MLP only.
- **Verification.**
  - Top: smoke and `ai_run 20/12345`.
  - Block: qdma+INT4 self-test, matrix regressions with new accumulate
    cases, descriptor validator, SFU stream equivalence (3 seeds × 2 latency
    modes) plus act-modes, DMA block TB.
  - UVM: control (9 tests) and DMA (19 tests).
  - NOT RUN: SpyGlass, formal, DC. The SFU cache area is an open disposition
    item.
- **Bank lanes.** Dropped from the innovation list (2026-11-27). The measured
  SFU share (7–16%) caps the gain.

See the [report](benchmark/NMAFORGE_V1_4_ROUND37_38_MODEL_OPTIMIZATION.md).

## NMAForge V1.3 Round 36 — official GPT-2 small prefill + KV-cache decode on Product Top (2026-11-26)

- **Result.** The new `sw/compiler/gpt2_compile.py` runs official `gpt2`
  (124M) on Product Top at 512 KiB SPAD, bit-exact against the integer Golden:
  - **12-layer prefill.** 32 WikiText-2 tokens: 11,860 descriptors, 319,488
    checkpoint words and 24,576 final words. Compute window 106.6M cycles,
    fenced DMA 16.9M.
  - **Prefill + KV-cache decode.** 1 layer with debug checkpoints: 32-token
    prefill plus 4 decode steps, with 120 DMA stores. The 12-layer prompt +
    8-step decode run also passes: 43,473 descriptors, 2,592 DMA stores,
    399,360 checkpoint words; compute window 212.2M cycles (prefill 32.7M,
    about 22.4M per decode token), fenced DMA 154.7M; VCS wall 100.9 min.
- **Decode schedule.** Each step recomputes the 4-token row group, so no hidden
  state is kept. Per-head K/V caches live in DDR, and Vᵀ columns go there via
  a 2D DMA store.
- **Accuracy.** Integer model, WikiText-2 40×256: gpt2 PPL 55.94 (FP32 50.56);
  distilgpt2 83.43 (FP32 75.22). The contract is the Round 35 one plus
  SmoothQuant folded into LN/V, per-head and per-64-chunk power-of-two scales,
  and exact accumulator doublings for coarse product grids.
- **Runtime.** Program format v2 adds 1D/2D DMA loads and stores; the TB still
  accepts v1, and the DeiT layer-0 program replays with identical cycles. New
  `AI_COMPILED_AXI_WORDS` and `+AI_COMPILED_SEG_TIMING`. Long RESIDUALs are
  chunked to stay under the dispatcher's 65,535-cycle dependency-wait limit.
- **Verification.** `make ai_smoke` passes after the TB changes.
- **Bottlenecks.** Partial-sum RESIDUALs (about 50% of prefill), M=4 GEMMs
  and the fenced weight DMA in decode (about 40M cycles per token). Next:
  DMA/compute overlap, a GEMM accumulate epilogue and INT4 GEMV.

See the [report](benchmark/NMAFORGE_V1_3_ROUND36_GPT2_ON_PRODUCT_TOP.md).

## NMAForge V1.3 Round 35 — official DeiT-Tiny 12-layer encoder on Product Top (2026-11-26)

- **Result.** The new compiler (`sw/compiler`) and the TB `+AI_COMPILED_PROGRAM`
  runtime run all 12 DeiT-Tiny encoder layers (official weights, an ImageNet
  validation image) bit-exact on Product Top at 512 KiB SPAD: 16,128
  descriptors, 491,712 checkpoint words and 37,824 final words. The
  classification is correct.
- **Cost.** The compute window is 37.5M cycles (150 ms at 250 MHz). Fenced DMA
  is 6.6M cycles on the stress AXI model.
- **Accuracy.** The integer accuracy model reaches 75.6% top-1 vs FP32 78.0%
  on 500 images.
- **Host-side stages.** The embedding and classifier head stay on the host.

See the [report](benchmark/NMAFORGE_V1_3_ROUND35_DEIT_ON_PRODUCT_TOP.md).

## NMAForge V1.3 Round 35 — official GPT-2/DeiT numerics and SFU flag[7] modes (2026-11-25)

- **Numerics study.** The current contract fails on official models (GPT-2
  small PPL 212, DeiT-Tiny 32.4%). Root causes are floor rounding,
  truncated Q7 probabilities and the PWL GELU. With an LN rounding offset,
  SmoothQuant folded into LN, rounded probabilities and a GELU LUT, the models
  reach GPT-2 PPL 56.4 (FP32 50.6) and DeiT 77.2% (FP32 78.0%). See the
  [report](benchmark/NMAFORGE_V1_3_ROUND35_DEPLOYMENT_NUMERICS.md).
- **RTL.** SFU `flags[7]` adds a programmable 256-entry LUT activation on
  0x35 (rounded INT32→INT8 code, LUT at src1, REQUANT layouts including
  Matrix-A tile packing) and round-to-nearest on 0x36. Unsupported placements
  return ERR_CONFIG. The validator rejects packing on plain GELU.
- **Verification.**
  - `act-modes-regress`: 3 seeds × 108 Golden cases, legacy-reject and
    packed-GELU-reject checks, and 2/2 mutations detected.
  - SFU stream equivalence, legacy SFU random, `ai_smoke` and the 20-case
    seeded regression pass.
  - Cluster UVM 128/512 KiB × 3 seeds: ERROR/FATAL=0.
  - GPT-2 H64: bit-exact, 384,617 cycles.

## NMAForge V1.3 Round 35 step 1 — integration, 512 KiB SPAD, DMA bandwidth (2026-11-25)

- **Integration line.** `integration/nmaforge-v1.3` merges Round 34 and the
  active working branch, and is a superset of `main` and
  `candidate/frontend-closeout`. Smoke, seeded, SFU equivalence, GPT-2 and
  cluster UVM at 128/256/512 KiB all pass.
- **SPAD default.** It is now 512 KiB in both RTL and SPEC.
- **DMA beat counters.** They are now parameterized, so 32- and 64-beat bursts
  work.
- **DMA bandwidth.** A new performance memory model shows the 16-beat product
  reaching 76% of peak at 50-cycle latency and 48% at 100 cycles. 32/64-beat
  bursts reach 98%/96%.
- **Burst default.** It stays at 16 per SPEC pending approval.
- **Next step.** System gains are dominated by small host-fenced DMAs; the
  next step is DMA-in-CMDQ overlap.

See the [Round 35 report](benchmark/NMAFORGE_V1_3_ROUND35_INTEGRATION_AND_BANDWIDTH.md).

## NMAForge V1.3 Round 34 — Transformer operators, GPT-2 runtime and SFU fast path (2026-11-25)

Isolated branch `research/nmaforge-v1.3-round34-transformer-sfu` (base Round 33
`49221642`, uncommitted working tree; delta hash in the run manifest).

- **Operator comparison.** A matched start-to-done comparison against pinned
  TinyNPU first showed the legacy SFU at 1.5–4.8× more cycles. The new
  streaming fast path is 1.98× faster on GELU, 2.11× on Softmax(197) and 1.08×
  on LayerNorm(197), and ties on Residual. It is bit-exact; TinyNPU's INT8
  LayerNorm is numerically invalid on these inputs.
- **GPT-2 H64 decode.** Active-row SFU mapping, batch resident publication
  and zero-time checkpoints give 7.65×. Adding the SFU fast path gives 10.9×:
  4,190,904 → 384,617 cycles for three tokens, with every logit bit-exact.
- **DeiT.** The Round 31 attention+Wo 16-query slice drops from 811,476 to
  418,662 cycles.
- **Regressions.** SFU legacy-vs-fast differential (3 seeds × 2 timing modes),
  legacy SFU random, `ai_smoke`, the 20-case seeded Top regression and
  Compute Cluster UVM at 128/256/512 KiB all pass.
- **Not run.** DC/PPA, SpyGlass and formal on the new module.

See the [Round 34 report](benchmark/NMAFORGE_V1_3_ROUND34_TRANSFORMER_SFU.md).

## NMAForge V1.3 Round 32 — TinyNPU performance catch-up (2026-11-24)

Implemented and measured a bounded Product RTL optimization on isolated branch
`research/nmaforge-v1.3-round32-tinynpu-catchup`, based on
`8f2ed82c7d7a58885bc19f0b263490f7817a5f51`. The 64×64×64 GEMM B-panel cache
reduces fixed-memory cycles from 3,413 to 2,768 and SPAD reads from 20,480 B
to 8,192 B; all three seeded runs are below the 3,800-cycle minimum. The
minimum GEMV 1×64×64 target passes at 358 fixed cycles and 433/467/479 seeded
cycles after packing the wide operation into one descriptor. The GEMM challenge
cycle limit remains open; no TinyNPU cross-system ratio or PPA result is
claimed. The existing 256-MAC array and default 128 KiB SPAD are preserved.

`ai_smoke` (four random cases), seeded Top 20-case regression, descriptor
validator, Compute Cluster UVM at 128/256/512 KiB, four-shape GEMM and GEMV
Golden suites, TinyNPU direct-array cases, TinyNPU CNN Golden, and NMAForge
Product Top ONNX Golden pass. Matrix FSM formal passes 5 assertions / 2 covers;
GEMV request-stability formal timed out at 360 s without a result. PPA remains
`BLOCKED_ENV` because `dc_shell` and `TSMC28_STDCELL_DB` are unavailable. Exact
target disposition and source/log identities are in
[`Round 32 report`](benchmark/NMAFORGE_V1_3_ROUND32_TINYNPU_CATCHUP.md),
[`evidence manifest`](../benchmark/performance_dominance/round32/evidence/run_manifest.json),
and the active [`execution frontier`](exec-plans/archive/EXECUTION_FRONTIER_HISTORY.md).

## NMAForge V1.2 integrated continuation — 2026-11-24

Work is isolated on `research/nmaforge-v1.2-integrated-model-dv` from base
`ad58507fa5052ccec61e05428c4e36e493796b8b`; `main` and Product RTL are
unchanged. P0 replays reproduced the Compute Cluster VDOT fixture failure:
reserved ABI flag bit 6 was set (`0x76`), causing the `CLUSTER_MEMORY_EMPTY`
secondary symptom after the sequence fatal. The fixture now uses `0xb6`; the
compact SPAD map checks `SPAD_INFO` and rejects out-of-capacity accesses without
changing Protection. UVM passes 128/256/512 KiB × seeds 20261025/26/27 (9/9),
and `ai_smoke` plus `ai_run AI_RANDOM_CASES=20 AI_SEED=12345` pass. Exact
commands/log hashes are in
[`P0 manifest`](../benchmark/verification/v1_2_integrated_p0/run_manifest.json).

The selected GPT-2 QAT package
`d9ff47c56a4ddc335a34d601d2083cfa2967d179b6aa617fdb25e484a9af3bb4` now has a
paired four-layer Product Top prefix-recompute vs persistent incremental-KV
run. All four 256-logit contexts are bit-exact; persistent KV saves 131,040
command-path cycles (3.0195%) and 480 descriptor publications (15.5491%) on
the measured contexts. This does not change the below-Bigram model-quality
result or claim application latency. See
[`GPT-2 closure`](benchmark/NMAFORGE_V1_2_ROUND31_GPT2_QUALITY_CLOSURE.md).

DeiT Round 31 now passes one 16-query block through Product Top Attention, AV
requantization, official Wo DMA and final projection: 72,384 intermediate/final
Golden words, including 768 output words; 48 DMA events/37,632 bytes; 821,466
Product Top command-path cycles; zero host activation transfers. A first
software layout attempt treated the four AV panels as row-major and failed at
`0x3004`; row-group panel requantization fixed the producer/consumer layout and
the rerun passed. This is only 16/197 queries; the rest of Layer 0 and all
image-accuracy work remain open. The exact command, generated workload,
Golden, raw compressed logs and CSV are under
[`Round 31 DeiT evidence`](../benchmark/deit/round31/evidence/attention_output_projection_16q/).

The full RTM mapping, all-engine unified profiler, CNN fusion A/B and matched
TinyNPU comparison remain open. Current work and next tasks are in the
[`execution frontier`](exec-plans/archive/EXECUTION_FRONTIER_HISTORY.md).

## NMAForge v2.0 Round 3 — integrated research evidence (2026-11-15)

Combined Gate evidence on isolated branch `research/nmaforge-v2-round3-integration`, based on Round 2 SHA `6596779de2ec4f502a0253dedd4695129b775b05` and product PR #8 baseline `0492c47d12cd11bcc22be1930da7af77ed870b6e`. H64 Q projection through product Top passed with four legal tiled descriptors, 1,024/1,024 INT32 Golden words, 1,188 cycles, 65,536 useful MACs, 8,192 B reads and 4,096 B writes. Product Top smoke passed seed 20261115/four random cases. SVSE vector SPAD A/B passed numerical, abort, epoch and commit-prefix checks but was slower with unchanged traffic (Residual 46 vs 40 cycles; Requant 30 vs 22), so decision is `REWORK_FOR_PRODUCT`. DAMS remains unintegrated because the current prototype does not track transaction/address/response ownership and did not prove a scheduling opportunity beyond the product dispatcher. Full H64 decoder and A0-A3 remain NOT_RUN. See `docs/research/NMAFORGE_V2_ROUND3_FINAL.md` and focused reports.

## NMAForge v2.0 Round 3 — H64 projection Top bring-up (2026-11-15)

On product baseline `0492c47d12cd11bcc22be1930da7af77ed870b6e`, a nonzero H64 layer-0 Q projection now runs through the real Top. Four legal ABI-v7.4 Matrix commands each compute `M=16,N=16,K=64` (`k_words=16`) for one output-column tile. With four live input tokens and twelve zero-padded physical rows, the independent INT8 memory Golden checked all 1,024 INT32 output words. VCS `V-2023.12-SP1_Full64`, 128 KiB/4-bank behavioral SPAD, 10 ns simulated period: 1,188 command cycles, 65,536 useful MACs, 8,192 B SPAD read and 4,096 B SPAD write. Reproduce via `make -C dv/subsystem/top_smoke/sim ai_h64_projection_top AI_H64_PROJECTION_RUN=/tmp/nmaforge_h64_projection_replay AI_H64_PROJECTION_SEED=20261114` with NumPy in `AI_H64_PROJECTION_PYTHON`. This is only one H64 projection; full attention, decoder block, four layers, persistent decode, and pretrained weights remain NOT_RUN. See `docs/research/NMAFORGE_V2_ROUND3_H64_PROJECTION.md`.

## NMAForge v2.0 Round 3 SVSE vector SPAD A/B — 2026-11-15

On isolated branch `research/nmaforge-v2-round3-svse` based on `6596779d`, expanded the one-element SVSE adapter into parameterized vector read/compute/output-buffer/ordered-writeback behavior. Actual product `ai_tensor_sfu_core` opcode `0x34` and `0x36` were compared under the same deterministic registered-SPAD latency and backpressure model. Four-element Golden memory images matched; Residual measured product/SVSE 40/46 cycles and 8/8 reads + 4/4 writes; Requant measured 22/30 cycles and 4/4 reads + 4/4 writes. SVSE request stalls/response waits were nonzero. Abort read drain, accepted-write prefix, and epoch read drain all passed. Product integration remains blocked; current SVSE is slower because buffering is not overlapped with computation. See `docs/research/ROUND3_SVSE_VECTOR_SPAD_AB.md`.

## NMAForge v2.0 Round 2 — 2026-11-14

Corrected GPT-2-compatible reference on the PR #8 baseline: true Pre-LN FP32 and independent INT8 fixed-point references now pass, with 62-node H64 graph metadata; all H64 nodes remain BLOCKED/RTL NOT_RUN because current descriptor legality and ownership contracts do not support a legal lowering. Added registered-SPAD SVSE product adapter and fixed unary Requant stale-operand behavior. DAMS/SVSE standalone remains `DAMS_SVSE_PASS accepted=3 denied=1`; product arithmetic adapter is `SVSE_PRODUCT_ADAPTER_PASS residual=140 requant=127`. Real Top/Dispatcher integration is explicitly `BLOCKED_BY_CONTROL_CONTRACT`. See `docs/research/NMAFORGE_V2_ROUND2_STATUS.md`.

## NMAForge v2.0 Round 2 Gate 3/4 adapter — 2026-11-14

On research branch `research/nmaforge-v2-round2-dams` (product baseline `0492c47d`, research baseline `2d85b11e`), added a one-element registered-SPAD adapter for the SVSE prototype and a product arithmetic comparison test. VCS passed `DAMS_SVSE_PASS accepted=3 denied=1` and `SVSE_PRODUCT_ADAPTER_PASS residual=140 requant=127`; Requant was corrected to unary operand-A semantics after the first adapter run exposed stale operand-B use. Top/Dispatcher integration remains `BLOCKED_BY_CONTROL_CONTRACT` because the product command ID, completion, protection ownership and sole compute-SPAD mux contracts are not connected to the research adapter. No product RTL or ABI changed. See `docs/research/ROUND2_DAMS_SVSE_PRODUCT_ADAPTER.md`.

## NMAForge v2.0 Gate 0-2 — 2026-11-14

Research baseline fixed to PR #8 candidate `0492c47d12cd11bcc22be1930da7af77ed870b6e` in isolated branch `research/nmaforge-v2-product-baseline`. The existing Top Transformer fixture passed with 86 descriptors and full intermediate/KV/completion checks; the existing H16 incremental path passed four decode stages with independent Golden comparison and average 8,183.50 simulated cycles/token. New Gate 1 tooling generated the requested 4-layer/Hidden-64/4-head/FFN-256/vocabulary-256/context-16 deterministic INT8 fixture and 41-node lowering plan; Golden passed, but the fixture is explicitly pseudo-weight and RTL execution is NOT_RUN. New Gate 2 DAMS/SVSE synthesizable research prototypes passed an independent VCS testbench (`DAMS_SVSE_PASS accepted=3 denied=1`) without product ABI integration. See `docs/research/NMAFORGE_V2_GATE0_BASELINE.md` and `docs/research/NMAFORGE_V2_GATE1_GATE2_STATUS.md`. Reproduction uses VCS `V-2023.12-SP1_Full64`, Python environment `/tmp/nmaforge_round10_venv`, and the commands in those reports. No product branch or PR was merged.

## Round 27 — incomplete session

Prepared historical baseline extracts and an incomplete review at `docs/benchmark/NMAFORGE_V2_ROUND27_ARCHITECTURE_FREEZE_REVIEW.md`. Withdrew unsupported LayerNorm phase allocations; phases remain unmeasured. Corrected large GEMM historical read traffic to 6,144 B. No RTL experiment, simulation, synthesis, freeze decision, commit or push completed. Historical extraction uses `git show 800c5b0:<artifact-path>`. Git metadata writes failed with read-only `.git/index.lock`; escalation was aborted.

## GEMM / LN scheduling optimization — published candidate

Branch renamed to `nmaforge`; old remote `nmaforege` removed after verifying the
new remote. RTL/test SHA `b2b3b0b5942f9218ed574a04e946104109dc2c99`. Two bounded
changes overlap GEMM A/B prefetch and LN Gamma arithmetic/Beta fetch, with no new
data state or SPAD ports. Same H16 decode: 66,931 → 65,771 cycles / 8 tokens;
trained CNN CMDQ: 12,947 → 12,351, unchanged independent Golden and traffic.
Three-seed Matrix/SFU, depth-2/fallback, Top Smoke, 20-case seeded Top and paired
trained QKV pass. Tiny timing now distinguishes array phases and unmeasured
transfer/commit; no unequal-boundary system speedup. Basic lint warning counts
remain inherited; no physical Fmax claim. Status DESIGN_PARTIAL. Exact commands,
raw artifacts, timing boundaries and risks: [review](design/schedule_optimization/REVIEW.md)
and [reproduction](design/schedule_optimization/REPRODUCTION.md).

## 2026-11-10 — Final roadmap Stage A: fair benchmark and candidate review

Branch `nmaforge`, reviewed `da5a6691c7582d54c7a2da643e01d296f8da2d68`;
product RTL unchanged (`rtl` tree479f24f33af0ccfa87fd7458ac9c43f94aae7398).
Added passive DV phase/address/AXI observation, portable benchmark runners,
public hashed evidence and `docs/research/` architecture/proposal/freeze reports.
H16 persistent Golden65,771/8=8,221.375 cycles/token; CNN same-weight mappings
65,429/22,983/12,351 CMDQ cycles,20,800 Golden words each. New exclusive profiles
close to total cycles/accepted bytes. Tiny pinned native graph4,742 measured/
modeled cycles (old4781 includes39 prestart),64 KiB byte-wide data SRAM;
no system speedup from unmatched boundaries. Same-boundary array18/34/264 versus
54/102/792 is a harness compute-only comparison, not system or PPA evidence.

Replayed `make -C dv/subsystem/top_smoke/sim ai_smoke` and
`make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345`: PASS.
`core-tile-forward-ablation`,128 KiB common CNN, trained CNN/H16 Golden,
independent held-out reference, pairedQ/K/V and Tiny seven array cases/six engine
tests PASS. `python3.12 tools/benchmark/stage_a/validate.py`: PASS hashes,
cycle/byte closure, budgets and invalid-ratio rejection. Exact commands and tool
versions in `docs/research/REPRODUCTION.md`; no current-source synthesis/Fmax claim.
400 MHz is2.5 ns;4 ns is250 MHz. H32 allocation fits but untrained/unmapped;
H64 resident128 KiB allocation does not fit. A3 deferred for partial-sum/live-set
proof; B2 proposed128 B Matrix→Requant cache requires all-writer coherence and
parity/protection review. **DESIGN_PARTIAL; Stage A stops for architecture review,
no Stage B/C product edits or next stage automatically started.**

## 2026-11-10 — Stage B Matrix→Requant contract/model: REJECT

Baseline1b455b355c8604272cbc49a81f5564db9a4e4f05; independent candidate Worktree
`/tmp/nmaforge-stage-b-candidate`, branch`experiment/stage-b-matrix-requant`.
No product RTL/ABI/model/Golden edits. Gate0 real memory fabric+SFU VCS test
reproduces silent post-commit SRAM upset → ERR_PARITY/no outputs, write-allowed/
read-denied → ERR_PROTECTION, and ready-but-denied Line → no commit. A coherent
cached copy cannot observe unsignaled SRAM corruption; transparent read removal
is rejected. No Gate2 candidate RTL or B2-enabled measurement was fabricated.

Independent transaction suite7 tests PASS; replay64 dependency-proven leases/
2,048 reads/8,192 B,512 packed Golden words;47 latency/hit/invalidation model
cases. Ideal unapproved1-clock cache+2 clocks/lease estimates6.033% cycle saving;
strict per-read checking saves0 reads and proves no latency gain. New relaxed
fault-observation mode described for architecture review only; no bit allocated.

Fresh B1 persistentH16=65,771/8=8,221.375 cycles/token,72,448 read/42,112 write B;
all8 token metrics and9 full stage Golden snapshots identical to Stage A.
CNN three mappings65,429/22,983/12,351 cycles Golden PASS; focused SFU64+9 and
Matrix18+35 cases seed20261110 PASS; Top Smoke PASS. Exact commands, public hashes,
limitations and no-RTL ASIC disposition in
`docs/research/STAGE_B_TRANSFORMER_FORWARDING_REPORT.md` and
`benchmark/research/stage_b/manifest.json`. Actual added hardware state0; no
synthesis/Fmax/energy claim. **REJECT**; no A3 or next-stage implementation started.


## 2026-11-10 — Stage C architecture feasibility and H32 expansion

Status **PARTIAL** at unchanged product RTL tree
`479f24f33af0ccfa87fd7458ac9c43f94aae7398`, baseline `4e65a2ac`.
A3 transparent bypass REJECT: current SRAM parity/protection cannot be replaced
by a committed cached copy; Stage B fault contract VCS replay passes. K64 exact
four-part model matches3328 CNN outputs but512B does not establish a profitable
same-array continuation schedule; no product RTL experiment admitted.
H32/L2/heads2/context16/FFN128/vocab32 trained and mapped to existing ABI:
4full-prefill +8persistent-decode tokens,92928word strict Golden PASS,367788decode
cycles/8=45973.5/token,546816read/227840write B,79872B SPAD high water. Final
model's disjoint-trajectory test accuracy3.19% is explicitly a research limitation;
overlapping initial-seed metrics are withdrawn as generalization evidence.
H16 stays65771/8, CNN best12351cycles and independent20800wordGolden passes.
VCS Top smoke, seeded20,40Matrix config cases,16productGEMV ablations and9common
Tiny memory-service kernels pass. Native Tiny conv1x_mini4742cycles has unmatched
DMA/endpoints; no system speedup or frontend freeze/PPA claim. Reproduce with
`tools/benchmark/stage_c/run_top.sh`, `run_bench.sh`, `validate.py` and the exact
commands in `docs/research/STAGE_C_ARCHITECTURE_DECISION.md`. Evidence and SHA
inventory: `benchmark/research/stage_c/`. Stage C stops; no automatic Stage D.

## 2026-11-11 Asia/Singapore — SPAD128 Gate 0/1 candidate

Dedicated branch `feat/spad-128k-closure`, based on nmaforge `95c4387bb0ac57ff4fa427fd3c1202320ad0940b`: defaults aligned to8192words/bank (128KiB), optional32768 retained, constant geometry rejection, capacity-derived Digits/MiniCNN fixtures and concurrent smoke placements. Full smoke now checks final TEST PASS; original128KiB fixture failure (23 errors) retained. Isolated VCS replay: `SPAD128_OUT=<fresh-absolute-dir> SPAD128_PYTHON=<python3.12-with-model-dependencies> SPAD128_DATASET=1 bash tools/benchmark/spad128/run.sh`. Mandatory Golden, boundary, parity/protection and512KiB compatibility evidence is in `benchmark/research/spad128`; validate with `python3.12 tools/benchmark/spad128/validate.py`. H16=65771/8decodecycles, H32=367788/8, CNN bothfused=12351CMDQ cycles preserved. Verilator warnings match same-capacity baseline but remain unresolved, no signoff/PPA/Fmax claim. See `docs/design/SPAD_CONFIG_REGRESSION.md`. Stop for architecture review before Gate2/performance RTL; no product-branch merge.

## Phase 1 — architecture and benchmark closure review

Approved baseline `48790076b351cb9d49e1785247d32a1f51b8286d`, isolated branch
`feat/phase1-architecture-benchmark`; no product RTL changes. Passive monitor
closes every exclusive CMDQ window and scheduler read-response ledger. Fixed
Top GEMM4×4×32/16×16×16/32×32×64:126/186/986cycles; product0x52M1/4/8:
143/161/213cycles. TrainedCNN both-fused remains12,351 and H16Decode65,771/8,
strict Golden PASS. Qualified synthetic H32period3model:367,051/8Decode,
79.17%SFU; FP32/INT8blind accuracy100%, lag3ruleoracle100% (no language claim).
12common-adapter Tiny raw kernels PASS; no native/fullsystem speedup.
Verilator5.052 warning counts reproduced, temporary default diagnostic only;
all product warnings retain explicit dispositions. Recommend one next RTL
experiment: exactlength32LNmean/variance division specialization, analytical
≤4.60%H32cycle reduction; no implemented improvement claimed. Second candidate
prefetch scheduling deferred without incremental evidence. DESIGN_PARTIAL.

Reproduce with `tools/benchmark/phase1/README.md`; public proof:
`python3 tools/benchmark/phase1/validate.py`. VCSV-2023.12-SP1Top directed workloads,
independent Golden and20randomcases/seed12345 PASS; existingMatrix8config×5shape
ablation PASS. Main, product and other worktrees preserved. Six linked reports
under `docs/performance/`, `docs/research/` and `docs/design/` document boundaries,
model limitations, numeric/fault obligations and remaining freeze risks.

## Phase 2 — exact LN32 RTL candidate and streaming feasibility

Reviewed Phase1 `ae7fd31eced13dcb9dbd70533da60559511d0a90` (no product RTL
changes); merged and published `nmaforge` at
`cb08797e612355b404f9eb697a34f99628deebfd`. Dedicated candidate branch
`feat/phase2-exact-sfu` extends only exact length32 LN mean/variance division.
Measured fixed H32 eight-token decode367051 ->350155cycles (4.603175%);
H16=65771 and trainedCNN both-fused=12351 unchanged. Strict integer arithmetic,
mandatory SRAM address/order/traffic, Logits/KV/intermediate Golden, protection/
parity, reset/abort/watchdog, three-seed SFU and Top smoke/seeded20 PASS.
No new flops/ports/MAC or ABI change. No new focused lint warnings; inherited
Top issues remain and no area/Fmax/signoff claim is made. Gate2 requant model
projects conditional incremental43504cycles/12.4242% but does not prove dynamic
fault timing or closed-loop arbitration. No streaming RTL admitted/implemented.
Decision RETAIN_LN32 / DESIGN_PARTIAL. Five reports in `docs/research/phase2/`;
commands in `tools/benchmark/phase2/README.md`; public archive validated with
`python3 tools/benchmark/phase2/validate.py`. Stop after Gates1/2.

## Frontend closeout Gate2–5 candidate

Created isolated `candidate/frontend-closeout` from remote product c93ea14. Tested RTL fc60f95; retained protected ping-pong, bounded offline mapper, existing output DMA scheduling and source-fault response drain fix. Fixed mux combinational temporary and split return dependencies; Verilator LATCH10→0/UNOPTFLAT3→0. CNN11376cycles; delivery19507→15437; H16/H32 65771/350155. Scoped Golden/fault tests pass. Seven-engine UVM128KiB fails old0x7d000fixture; global DV HOLD. ASIC mapping blocked by absent configured libraries/macros/wrappers. No merge or PPA/signoff claim. See NMAFORGE_FRONTEND_CLOSEOUT.md and reproducible run.sh; evidence manifest pins RTL/workloads. Original worktrees and PR#5 preserved.

Descriptor-validator old reserved-bit vector corrected to bit8 (bit7 is existing Row-Major). Re-run PASS29legal/33invalid/43accepted/26rejected; failing-before log retained. SpyGlass single-clock depth256 CDC0errors/2warnings; final lint0errors/467warnings. No broad static waiver.

## 2026-11-13 — Compact SPAD line-stalled CNM Golden closure

On branch `experiment/compact-spad-dv`, preserved the existing uncommitted
fixture/monitor work. Reproduced seed `20261025` mismatch at cycle 39390:
CNM Golden[8] expected `0x12c8`, actual `0x109b`, address `0x14020`. A trace
replay with the original destination captured first corruption at cycle 34660:
CNM tag 5 wrote row 0 output `0x0a58` to `0x14000`, overwriting row 8/K0/lane0
in the live B image `[0x13000,0x15000)`. At cycle 35463 CNM read that location
and returned the overwritten value. Root cause is fixture allocation/lifetime;
no DUT RTL change.

Moved the line-stall CNM output to `[0x16000,0x16040)`, retained workload,
Golden, overlap and stall checks, and corrected compact fixture ranges/lifetimes
found by the full regression. Added a hard 128 KiB bound to `spad_write()`,
restored the original Matrix/CNM input images before parameter-latch tests, and
used parity-consistent descriptor backdoor mutation while scheduler traffic is
active. Full allocation map and transaction evidence:
`docs/compute_cluster/history/COMPUTE_CLUSTER_LINE_STALLED_CNM_FIX_2026-11-13.md`.

VCS `V-2023.12-SP1_Full64`: full Compute Cluster UVM seeds 20261025,
20261026, 20261027 PASS with 0 UVM warnings/errors/fatals per seed; line-stall
checks=92, violations=0, overlap=1840 cycles, seven-engine pair coverage=21/21.
`make ai_smoke` PASS; `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345` PASS.
SpyGlass lint completed with 0 errors/467 warnings/5 infos; CDC setup 0 errors,
1 warning/9 infos; CDC structure 0 errors, 2 warnings/38 infos. RDC was
interrupted after remaining at `Ar_resetcross01` (385/478) with about 6.6 GB
RSS; it has no result. This is a DV bugfix closure, not static-analysis or
ASIC sign-off. Logs, coverage databases and URG report remain under `/tmp`.
# 2026-11-13 Compute Cluster DV Closure Round 2 baseline

- Reviewed `bugfix/compact-spad-line-stalled-cnm` (`76805a45d8914ecdc998d98b419c8a19053b1daa`) against `candidate/frontend-closeout` (`f919bb787dab1a4e3bef44b5308ead56d6e77b72`): two commits ahead, no product RTL changes.
- Recompiled exact source and passed Compute Cluster UVM seeds `20261025/26/27`; each line-stall test observed 92 stability checks, zero violations, and 1840 overlap cycles. UVM severity counts were zero.
- Rebuilt DUT-only Top Smoke coverage from one VCS compile and merged three seeds under `/tmp/nmaforge_round2_dutcov_sha76805a45_20261113`: line 85.74%, condition 76.97%, FSM 43.74%, branch 82.09%. Kept full UVM coverage (69.46/67.13/43.47/66.26%, assertions 72%, groups 83.94%) as a separate database because it contains verification environment hierarchy.
- Existing AXI stall directed test on the same compiled UVM image hit AR/AW/W stall-to-accept covers 14/5/12 times. The main compute-cluster regression had zero AR/AW matches, proving those tests are peripheral DMA stimulus gaps for that test, not unreachable cover properties.
- Added `dv/uvm/tests/check_compact_spad_alloc.py` for compact concurrent live-range bounds/overlap and the row-8 CNM B lane calculation; wired it into the Compute Cluster UVM compile target.
- Initial uncovered-bin triage, compact interval table, SVA disposition, scoped RTM and remaining work are in `docs/compute_cluster/history/COMPUTE_CLUSTER_DV_CLOSURE_ROUND2_2026-11-13.md`. DV remains OPEN; full bin-by-bin disposition, SpyGlass/RDC closure and ASIC readiness remain.
- Reproduction: `make -C dv/uvm/sim uvm_compute_cluster_regress COMPUTE_CLUSTER_UVM_SEEDS='20261025 20261026 20261027' COMPUTE_CLUSTER_UVM_OUT=/tmp/nmaforge_round2_uvm_sha76805a45_20261113`; `make -C dv/subsystem/top_smoke/sim ai_compute_cluster_cov AI_CLUSTER_COV_RUN=/tmp/nmaforge_round2_dutcov_sha76805a45_20261113 AI_CLUSTER_COV_SEEDS='20261025 20261026 20261027'`.

## 2026-11-15 — v2.0 Round 6 H64 FFN Product Top

Isolated `/tmp/nmaforge-v2-round6`, branch `research/nmaforge-v2-round6`, from
`7744ad95d0ddd3eb191c5b5431aeebe01d8faefa`; no product branch or PR was
modified. Expanded the H64 FFN workload to all 16 Up tiles and added sixteen
K=16 Down GEMMs, ordered INT32 partial accumulation using the existing SFU
Residual opcode, and Residual 2. Product Top with VCS V-2023.12-SP1_Full64
passed 80 ordered completions and 12,288 independent Golden words. AXI4 DMA
loaded 43,008 bytes before command issue. Command/end-to-end time was
165,028/176,987 cycles, including DMA; useful/executed/padding MACs were
131,072/524,288/393,216 and SPAD high-water was 103,424 bytes. The manifest
checks allocation bounds, alignment, live alias, and initialized reads. The
standalone FFN uses fixture input, so full Attention-to-FFN H64 Decoder is not
closed. H64 Attention replay, H16 persistent decode replay, SFU `0x3A` A/B and
`make ai_smoke` passed. Round 6 scope, limits, logs and reproduction commands:
`docs/research/NMAFORGE_V2_ROUND6_H64_DECODER_STATUS.md`; raw runs are under
`/tmp/nmaforge_round6_*_20261115*`. No synthesis or formal run was done; SVSE
fault closure and full model integration remain open.

## 2026-11-15 — v2.0 Round 7 unified H64 decoder block

On isolated branch `research/nmaforge-v2-round7`, based on Round 6
`fcb1b72969771b9b5fca504e5f7b6d389b74ffc2`, added a unified seeded H64 graph
using one canonical model package for embedding, LN1/LN2, Q/K/V/O and FFN
weights. Lifetime allocation relocates 158 tensors inside 128 KiB, checks
live-range overlap/initialization/bounds, and reserves 256 CMDQ/CPLQ slots for
189 published descriptors. The Product Top executed Attention through
Residual 1, LN2, packed Matrix-A handoff, 16 FFN Up/GELU tiles, 16 Down K tiles
with INT32 partial accumulation, and Residual 2 in one Top instance without
reset.

VCS `V-2023.12-SP1_Full64`: `FULL_H64_DECODER_BLOCK_RTL_PASS`; 189/189
ordered completions and 5,056 final-image Golden words bit-exact. Command
cycles 259,661; useful/executed/padding MACs 215,040/884,736/669,696;
SPAD reads/writes 348,160/221,184 B. Existing H64 Attention (108 descriptors,
12,288 words, 91,351 cycles), FFN standalone DMA (80 descriptors, 43,008 B
DMA preload) and `make ai_smoke` also pass. Full H64 model uses deterministic
seed weights and testbench SPAD initialization; full-decoder AXI4 weight
streaming, transient per-descriptor readback, KV persistence, four-layer
decode, SVSE fault closure, synthesis and physical implementation remain open.
No product RTL or PR was changed. Detailed map, logs and commands:
`docs/research/NMAFORGE_V2_ROUND7_FULL_H64_DECODER.md`; raw run:
`/tmp/nmaforge_round7_final`.

## 2026-11-15 — v2.0 Round 8 H64 weight DMA and transient checkpoints

On the isolated `research/nmaforge-v2-round8` worktree at exact Round 7 parent
`ba4c6697fcb12245b1141df27938e3aa406d4dd1`, added a DMA-enabled replay of the
existing 189-descriptor one-layer H64 graph. Matrix weight ranges are omitted
from the initial SPAD image; 49 Product-Top AXI4 DMA transactions transfer
53,248 bytes from modeled external memory. All 13,312 destination words are
checked after each DMA completion, before CMDQ publication. Eleven transient
Tensor checkpoints are compared at producer retirement through read-only
behavioral SRAM backdoor access. Final Golden is 5,056/5,056 and completions
189/189. VCS `V-2023.12-SP1_Full64` reports 48,791 host fixture cycles, 15,749
DMA cycles, 259,667 compute cycles, 324,207 total session cycles. Same-seed
host-preload comparison is 128,663 + 259,667 = 388,330 cycles; compute work
is unchanged, so this is setup-path measurement, not operator acceleration.

Gate 2 remains NOT_RUN: the H64 graph contains no KV `0x43/0x44` descriptors
and reports `kv_busy=0`. No H64 incremental planner feeds projected K/V through
the Product KV engine and back into subsequent causal attention. Four-layer,
LM head, real checkpoint, and model-quality gates are also NOT_RUN. No product
RTL was modified. Full details and hashes:
`docs/research/NMAFORGE_V2_ROUND8_GATE1_GATE2_STATUS.md`; reproducible VCS
artifacts are under `/tmp/nmaforge_round8_h64_dma_e2e` and
`/tmp/nmaforge_round8_h64_host_e2e`.

## 2026-11-25 — V1.3 Round 33 overlapped execution and performance closure

Implemented on isolated branch
`research/nmaforge-v1.3-round33-overlapped-execution`, based on verified
Round 32 HEAD `651c32db216c34e653575dbeaddaefd4787a5c91`. The Matrix Core now
overlaps full-tile writeback with next-tile compute using a 1 KiB output
ownership buffer, directly kicks operand prefetch to remove controller
bubbles, and overlaps GEMV K-group fill with valid MAC work. The 16×16 array,
256 MAC count, default 128 KiB SPAD, read limit, ABI, and queue/SPAD ownership
contracts remain unchanged.

With VCS `V-2023.12-SP1_Full64`, fixed-memory GEMM measures 115/159/564/1606
cycles for 16×16×16, 16×16×32, 32×32×64 and 64×64×64. The two large shapes
meet the Round33 stretch targets; the small shapes miss by 10 and 14 cycles.
The three seeded 64×64×64 results are 2205/2209/2204 cycles and meet stretch.
Fixed GEMV measures 130/313/1249/2005 cycles for the four target shapes; the
1×64×256 case misses its 2000-cycle minimum by 5 cycles. Every NMAForge
wide-GEMV INT32 Golden passes. The 64×64 GEMM input traffic remains 8192 B.

A fresh harness runs pinned TinyNPU `8216c22b762011aa20c05fc2768423fd12dda59d`
through its native GEMM controller, array and actual banked SRAM. For the four
matched INT8 L1 GEMMs, NMAForge wins every workload with a 3.503× geometric
mean Tiny/NMA cycle ratio at matched effective 1 B/cycle service. This closes
the specified ≥1.05× GEMM objective only. TinyNPU's 1×64×256 controller fails
its independent Golden because a 4-bit K-tile count truncates 16 to zero;
output precision also differs on other native GEMV cases. Its Product Top
does not instantiate `graph_top`, so TinyNPU GEMV and shared-CNN ratios remain
open or `NOT_COMPARABLE`. No overall TinyNPU superiority claim is made.

Verification: full matrix regression passed 18 numerical and 35 fault cases;
output-overlap stress passed 158 overlap cycles and 132 stalled-line checks;
`make ai_smoke AI_RANDOM_CASES=4 AI_SEED=20261122`,
`make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`, Compute Cluster UVM at
128/256/512 KiB, representative CNN (20,480 Golden words) and the existing
partial DeiT path passed. GEMV request-stability Formal passed one
non-vacuous property and a cover; the new overlap proof closed 2/4 properties
and the FSM guard closed 1/5 before 360 s timeouts. PPA is `BLOCKED_ENV`:
`dc_shell` is unavailable and `TSMC28_STDCELL_DB` is unset. Overall status is
`PERFORMANCE_CLOSURE_PARTIAL`.

The Round33 report, comparison/ablation/resource/verification CSVs, source
hashes, exact command manifest, and compressed raw-log archive are under
`docs/benchmark/NMAFORGE_V1_3_ROUND33_PERFORMANCE_CLOSURE.md` and
`benchmark/performance_dominance/round33/`. GPT-2 retraining and 12-layer DeiT
development were not started.

## NMAForge V1.2 P0 — 2026-11-24

On research branch `feat/shape-adaptive-gemv-v2`, committed capacity-aware Compute Cluster UVM fixture allocation at source SHA `c668479570e182e833146fd4a5f1d15bd06daf6c`. Reproduced the historical 128 KiB `CLUSTER_MEMORY_EMPTY` cause at SHA `f919bb787dab1a4e3bef44b5308ead56d6e77b72` (fixture write `0x7d000` returned SLVERR before an engine transaction). Read `SPAD_INFO`, allocated 46 bounded/disjoint regions and passed three seeds at each 128/256/512 KiB configuration, with 5,368 compared words per seed and zero mismatch/unknown/stale/orphan responses. The exact capacity commands and log hashes are in the P0 manifest. Also ran `make ai_smoke AI_RANDOM_CASES=4 AI_SEED=12345 SEED=20261124` and `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`; both exited 0. Historical 64×64×64 GEMM and 1×64×64 GEMV cycle-profile replay is SHA-bound to `49441dfafa130731c822c43bf2e500023e58423c`; it is not current Product Top timing. See [P0 run report](archive/verification_history/NMAFORGE_V1_2_P0_RUN_REPORT.md), [run manifest](../benchmark/representative/v1_2/p0/run_manifest.json), and the addendum in the [Compute Cluster RTM](compute_cluster/COMPUTE_CLUSTER_EXECUTION_RTM_2026-10-27.md). Full V1.2 remains open.

## NMAForge V1.10 — ASIC Front-End Final Release — 2026-12-18

- **Branch / Stable / Tag**: `nmaforge_v1.10_final_release` / `nmaforge_vfinal_release` / `nmaforge-v1.10-frontend-final`
- **Unified RTL Baseline**: Reconciled the 5-file RTL delta to `7bad77d101bf7df361c6ca6e7816c87b56a0c4c2` (`rtl_sha256 = dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`) + reviewed SpyGlass `W287b` SiLU waiver (`595aa30f`).
- **V1.10 Verification on Unified `7bad77d1` RTL**:
  - `make -C dv/subsystem/top_smoke/sim ai_smoke` -> `TEST PASS`
  - `make -C dv/subsystem/top_smoke/sim ai_profile_asic_check` -> `AI_NO_CNM_PASS cap2=0x7ff vdot=ERR_OP gemv=ERR_OP`
  - `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` -> `TEST PASS`
  - `make -C dv/subsystem/compute_cluster/sim profile_regress PROFILE=asic_product` -> `CCL_PROFILE_REGRESS_PASS profile=asic_product ENABLE_CNM=0 ENABLE_MATRIX_B_CACHE=0 tests=8`
  - `make -C dv/block/dma/sim uvm_regress_32beat` -> `DMA_32BEAT_REGRESS_PASS profile=asic_product DMA_MAX_BURST_BEATS=32 tests=11`
  - `make -C dv/block/control/sim uvm_regress` -> `9/9 PASS`
  - `/usr/bin/python3 asic/gls/scripts/check_models.py --stage` -> `NMA_GLS_MODEL_CHECK status=PASS sha_match=True leaf_types=369 leaf_insts=583392 missing=0`
- **V1.10 Release Deliverables**: `scripts/audit_v110_release.py`, `workloads/README.md`, `docs/architecture/COMPUTE_CLUSTER.md`, `docs/verification/{TRACEABILITY_MATRIX,COVERAGE_REPORT,WAIVER_REGISTER,VERIFICATION_SUMMARY}.md`, `docs/asic/PPA_SUMMARY.md`, `docs/software/README.md`, `docs/release/{REPRODUCIBILITY,FINAL_RELEASE_MANIFEST.yaml,RELEASE_NOTES.md}`, `CHANGELOG.md`, and `README{,_ZH}.md` updates.
- **V1.10 Clean-Clone & Full 300/300 GLS Closure Re-Verification (2026-12-18)**:
  - **Clean Single-Branch Clone (`/tmp/nmaforge_v110_clean_clone`)**: `audit_v110_release.py` (`NMA_V110_RELEASE_AUDIT_PASS`), `ai_smoke` (`TEST PASS`), `ai_profile_asic_check` (`AI_NO_CNM_PASS cap2=0x7ff vdot=ERR_OP gemv=ERR_OP`), `compute_cluster profile_regress PROFILE=asic_product` (`8/8 PASS`), `dma uvm_regress_32beat` (`11/11 PASS`), `control uvm_regress` (`9/9 PASS`).
  - **Full 300/300 Functional GLS & 7/7 Checker Self-Test on Unified `HEAD` RTL**: `compile.sh --mode rtl` (`rtl_commit=HEAD` PASS), `compile.sh --mode func` (`PASS`), `regression.py --profile full300 --jobs 8 --compare-rtl --rtl-max-per-test 0` (`300/300 PASS`, `1,380` txns, `0` mismatches, `51.29 s`), `checker_selftest.py` (`7/7 PASS`).
