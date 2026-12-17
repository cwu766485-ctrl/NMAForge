# NMAForge — AXI4 Near-Memory Tensor Accelerator

[中文 README](README_ZH.md) · [Architecture](docs/architecture/ARCHITECTURE.md) ·
[Specification](docs/spec/SPEC.md) · [Product baseline](docs/PRODUCT_BASELINE.md) ·
[Verification plan](docs/verification/VPLAN.md) ·
[Documentation index](docs/README.md)

> **Short description:** A synthesizable AXI4 near-memory tensor accelerator
> with a banked scratchpad, queued DMA and INT8/Transformer primitives.

NMAForge is a synthesizable, all-digital near-memory tensor-accelerator IP.
It is **not** analog compute-in-memory: arithmetic remains digital, while a
four-bank scratchpad keeps tiles close to bank-local compute and reduces
external-memory traffic.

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
- TSMC 28 nm **pre-layout** synthesis, STA, LEC, Power, and Functional GLS (**NMAForge V1.9 — Pre-layout ASIC Functional Verification Release**, `r17_top_2p5ns_lec_friendly_cg` @ 400 MHz / `2.5 ns`, `ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`): 0 setup violations across 5 corners, Formality 95/96 subdesigns + Top `SUCCEEDED` (`ai_tensor_matrix_core_0` `0F/0A`, `432U`), PrimePower `-68.3%` (`decode`) / `-86.0%` (`qdma`), and **300/300 Functional GLS without SDF Annotation** (`1,380` RTL-vs-GLS transactions `0` mismatches, `7/7` Checker Self-Test PASS). See [`asic/final_release/V1.9_RELEASE_AUDIT_REPORT.md`](asic/final_release/V1.9_RELEASE_AUDIT_REPORT.md) and [`asic/final_release/VERIFICATION_SUMMARY.md`](asic/final_release/VERIFICATION_SUMMARY.md).
- XCZU15EG FPGA synthesis/implementation and bring-up scripts are included,
  but a clean-clone board deployment still needs the board owner’s private
  reference project and hardware access.

This is a **pre-layout ASIC functional verification release**, **not** full ASIC sign-off, tape-out ready, or a production LLM-serving claim. Top-level UVM coverage closure, Matrix LEC residual `432U`, full-chip DFT scan/test-mode STA, foundry LVT timing models, timing-annotated SDF GLS, APR/CTS/hold closure, and real-board workload measurements remain open.

## Repository layout

```text
rtl/       Synthesizable accelerator RTL
dv/     Smoke, block UVM, subsystem tests and static-analysis collateral
dv/uvm/ Reusable UVM agents and top-level UVM bring-up
sw/        ABI header, mapper and bare-metal bring-up source
fpga/      Public Vivado flows and board integration scripts
asic/      DC/PrimeTime flow and implementation placeholders (no foundry data)
filelists/ Root-relative RTL source lists
docs/      Architecture, specification, verification and public-release notes
```

## Public-release policy

No PDK files, SRAM macro models, timing libraries, vendor board schematics,
vendor reference projects, generated bitstreams, waveforms, credentials or
machine-specific EDA settings are included. See
[`docs/PUBLIC_RELEASE.md`](docs/PUBLIC_RELEASE.md) before publishing a fork.

Historical ABI/software identifiers may still use the `CIMFORGE_*` prefix for
compatibility. The public project name is **NMAForge**.
