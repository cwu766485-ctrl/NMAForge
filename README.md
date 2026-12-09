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
  cases. Its 124-run regression passes on the V1.7.2 RTL with all four
  functional covergroups at 100% (DUT line/branch/FSM coverage
  94.6/93.8/92.7%, not closed). It found nine RTL defects, all fixed.
- TSMC 28 nm **pre-layout** synthesis (DC + five-corner PrimeTime, ideal
  clock): V1.7.1 meets setup at 250 MHz, and the V1.7.2 400 MHz configuration
  (2.5 ns) meets setup at all five corners without derate (r13, ssg −40 °C
  margin about 0); with a flat 10 % delay derate it corresponds to about
  365 MHz. r13 predates the Matrix fixes F8–F10. See
  [`docs/verification/TSMC28_SYNTHESIS_REPORT.md`](docs/verification/TSMC28_SYNTHESIS_REPORT.md).
- XCZU15EG FPGA synthesis/implementation and bring-up scripts are included,
  but a clean-clone board deployment still needs the board owner’s private
  reference project and hardware access.

This is not ASIC sign-off or a production LLM-serving claim. Coverage closure,
project-wide formal, CDC/RDC sign-off, place and route with post-layout STA,
LEC/DFT, and real-board workload measurements remain open.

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
