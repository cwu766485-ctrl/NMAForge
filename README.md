# NMAForge — AXI4 Near-Memory Tensor Accelerator

[中文 README](README_ZH.md) · [Architecture](docs/architecture/ARCHITECTURE.md) ·
[Compute Cluster](docs/architecture/COMPUTE_CLUSTER.md) ·
[Specification](docs/spec/SPEC.md) · [Product baseline](docs/PRODUCT_BASELINE.md) ·
[Verification plan](docs/verification/VPLAN.md) ·
[Release notes](docs/release/RELEASE_NOTES.md) · [Changelog](CHANGELOG.md) ·
[Documentation index](docs/README.md)

> **Short description:** A synthesizable AXI4 near-memory tensor accelerator
> with a banked scratchpad, queued DMA and INT8/Transformer primitives.

NMAForge is a synthesizable, all-digital near-memory tensor-accelerator IP.
It is **not** analog compute-in-memory: arithmetic remains digital, while a
four-bank scratchpad keeps tiles close to bank-local compute and reduces
external-memory traffic.

## V1.11 Phase 12 FPGA deployment readiness

The FPGA release candidates use the ASIC functional parameters and a 128 KiB
SPAD with a single PL clock. RC1 is the timing-closed 75 MHz debug profile and
RC2 targets 100 MHz with ILA enabled. The ASIC product configuration retains
512 KiB SPAD. M0 is the
bring-up Runtime, M3 the preferred measured RTL mode, and M4 the
experimental comparison. See [deployment readiness](docs/verification/V1_11_FPGA_DEPLOYMENT_READINESS.md),
[board checklist](docs/verification/V1_11_BOARD_BRINGUP_CHECKLIST.md), and
[debug guide](docs/verification/V1_11_FPGA_DEBUG_GUIDE.md). The portable
JTAG controller and offline tests are under `fpga/xczu15eg/deployment/`.
See [one-click deployment](docs/verification/ONE_CLICK.md) for the portable
bring-up, paired A53 benchmark and repeated model stability commands.

## V1.11 software-driven verification

The V1.11 FPGA prototyping / software validation branch retains the frozen
V1.10 ASIC release. Phase 8 replays the original 300 software-driven VCS
tests and adds 1,000 ASIC-profile tests (100 directed, 900 random), all
passing. Phase 9 runs full-size Tiny GPT-2 and Tiny ViT with four layers
each, independent UVM checks and per-layer CPU Golden comparisons. Both
models passed two seeded runs. The MMIO runtime baseline records actual
RTL cycle and transaction measurements.

- [Phase 8 software closure](docs/verification/V1_11_PHASE8_SW_CLOSURE_REPORT.md)
- [RTL bug tracker with pre/post VCS evidence](docs/verification/V1_11_RTL_BUG_TRACKER.md)
- [Phase 9 full model RTL validation](docs/verification/V1_11_PHASE9_FULL_MODEL_RTL_REPORT.md)
- [Performance baseline CSV](docs/benchmark/V1_11_PERFORMANCE_BASELINE.csv)

Phase 10 adds checked FIFO completion ownership, bounded DMA staging,
batched submission, packed tensor residency and measured double buffering.
Phase 11 records matched-profile model cycles, hardware counters and
independent UVM AXI/overlap observations for M0–M4.

- [Phase 10 Runtime optimization](docs/verification/V1_11_PHASE10_RUNTIME_OPTIMIZATION.md)
- [Phase 11 performance report](docs/benchmark/V1_11_PHASE11_PERFORMANCE_REPORT.md)
- [Runtime ablation](docs/benchmark/V1_11_RUNTIME_ABLATION.csv)
- [Layer performance](docs/benchmark/V1_11_LAYER_PERFORMANCE.csv)
- [SPAD memory map](docs/benchmark/V1_11_SPAD_MEMORY_MAP.md)

From the repository root:

```bash
make -C dv/system/sw_validation/sim sw_val_phase8
make -C dv/system/sw_validation/sim sw_val_phase9 SW_SEED=20261218
make -C sw test
make -C dv/system/sw_validation/sim sw_val_phase10_scan RUNTIME_PROFILE=asic_product
make -C dv/system/sw_validation/sim sw_val_phase10 RUNTIME_PROFILE=asic_product
```

Profiles are under `config/profiles/`. ASIC uses 512 KiB SPAD, CNM=0,
Matrix B cache=0 and 32-beat DMA. FPGA uses the existing XCZU15EG
128 KiB, CNM=1, B cache=1 and 16-beat configuration; physical and board
validation require separate runs. The V1.10 evidence below refers to
its frozen release.

## Architecture at a glance

- 32-bit AXI4-Lite control plane and 128-bit AXI4 memory-master interface.
- 512 KiB default four-bank scratchpad (4 × 128 KiB; 128/256 KiB are
  elaboration options) with a single arbitration point and control-plane
  priority.
- Command/completion queues, scratchpad or external descriptors, dependency
  events, atomic four-word completion publishing, status and IRQ.
- 1D/2D/gather DDR↔scratchpad DMA with 4 KiB boundary splitting, up to four
  tagged read requests, RID/BID-aware response handling, narrow-transfer
  alignment support and abort drain.
- INT8 VDOT/GEMV/GEMM, a physical 16×16 INT8 matrix array (operands keep the
  4×4 tile-major scratchpad layout), bank-local CNM, quantized SFU primitives,
  Conv3x3/depthwise-convolution primitives and KV-cache addressing.
- Transformer micro-workloads assembled from descriptor primitives, including
  QKV projection, QKᵀ, causal Softmax, AV, residual/norm and FFN.

The exact product parameters, source commit and dated tool results are kept in
one place: [`docs/PRODUCT_BASELINE.md`](docs/PRODUCT_BASELINE.md).

## Evidence and current boundary

- VCS directed top-level smoke and Transformer micro-workload regressions have
  passed.
- The top-level UVM platform (512 KiB product configuration, recorded on V1.7) passes its
  24-run regression. All functional groups are hit, but DUT code and functional
  coverage are **not closed**.
- DMA and AXI-Lite control block UVM regressions pass (19 and 9 tests).
- SpyGlass lint and structural CDC/RDC run on the single-clock product top as
  pre-layout RTL evidence; see the
  [static-analysis report](docs/verification/STATIC_ANALYSIS_REPORT.md) for
  counts, waivers and limits.
- The stand-alone compute-cluster UVM environment
  ([test plan](dv/subsystem/compute_cluster/docs/TESTPLAN_ZH.md)) derives its
  test points from the cluster features, including boundary and exception
  cases. Its 112-run regression passes on the V1.7.2 RTL with all four
  functional covergroups at 100% (DUT line/FSM coverage 90.5/87.6%, not closed).
  It found six RTL defects, all fixed.
- TSMC 28 nm **pre-layout** synthesis, STA, LEC, Power, and Functional GLS (**NMAForge V1.10 — ASIC Front-End Final Release**, `r17_top_2p5ns_lec_friendly_cg` @ 400 MHz / `2.5 ns`, `asic_product`: `ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, unified RTL `7bad77d1` / SHA256 `dc492e3c...`): `0` setup violations across 5 corners, Formality `95/96` subdesigns + Top `SUCCEEDED` (`ai_tensor_matrix_core_0` `0F/0A`, `432U`), PrimePower `-68.3%` (`decode`) / `-86.0%` (`qdma`), **300/300 Functional GLS without SDF Annotation** (`1,380` RTL-vs-GLS transactions `0` mismatches, `7/7` Checker Self-Test PASS), and V1.10 re-verified RTL smoke/profile/UVM regressions (`ai_smoke`, `ai_profile_asic_check`, `ai_run`, CCL `asic_product` `8/8`, DMA 32-beat `11/11`, Control `9/9`). See [`docs/verification/VERIFICATION_SUMMARY.md`](docs/verification/VERIFICATION_SUMMARY.md), [`docs/asic/PPA_SUMMARY.md`](docs/asic/PPA_SUMMARY.md), [`docs/verification/COVERAGE_REPORT.md`](docs/verification/COVERAGE_REPORT.md), [`docs/verification/WAIVER_REGISTER.md`](docs/verification/WAIVER_REGISTER.md), and [`docs/release/REPRODUCIBILITY.md`](docs/release/REPRODUCIBILITY.md).
- XCZU15EG FPGA synthesis/implementation and bring-up scripts are included,
  but a clean-clone board deployment still needs the board owner’s private
  reference project and hardware access.

This is a **pre-layout ASIC front-end final release**, **not** full ASIC sign-off, tape-out ready, or a production LLM-serving claim. Deferred items `R01`–`R08` (Matrix LEC residual `432U`, top-level UVM coverage `R02`, pre-CTS hold `R03`, async reset removal `R04`, full-chip DFT `R05`, foundry LVT timing models `R06`, SDF GLS `R07`, and APR/CTS `R08`) remain explicitly tracked in [`docs/verification/WAIVER_REGISTER.md`](docs/verification/WAIVER_REGISTER.md).

## Repository layout

```text
rtl/        Synthesizable accelerator RTL (unified 7bad77d1 baseline)
dv/         Smoke, block UVM, subsystem tests, and SpyGlass static-analysis collateral
dv/uvm/     Reusable UVM agents and top-level UVM bring-up
asic/       DC/PT/Formality/PrimePower/DFT/GLS flows & final_release manifests (no foundry data)
fpga/       Public Vivado flows and board integration scripts
sw/         ABI header, mapper, compilers, and bare-metal bring-up source
workloads/  Index of checked-in workloads & benchmark generators
config/     Unified build profiles (asic_product vs feature_full) & generator
scripts/    Release integrity audit & utility scripts
filelists/  Root-relative RTL source lists
docs/       Architecture, spec, verification, asic, software, and release docs
```

## Public-release policy

No PDK files, SRAM macro models, timing libraries, vendor board schematics,
vendor reference projects, generated bitstreams, waveforms, credentials or
machine-specific EDA settings are included. See
[`docs/PUBLIC_RELEASE.md`](docs/PUBLIC_RELEASE.md) before publishing a fork.

Historical ABI/software identifiers may still use the `CIMFORGE_*` prefix for
compatibility. The public project name is **NMAForge**.
