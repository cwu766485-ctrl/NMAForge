# `docs/software/` — Software ABI, Compilers & Bare-Metal Index

For full software usage details, see [sw/README.md](../../sw/README.md).

- **Register & Descriptor ABI**: [sw/include/cimforge_regs.h](../../sw/include/cimforge_regs.h) (`VERSION=0x1000000a`, `ABI v7.4`; historical `CIMFORGE_*` macro prefix retained for compatibility; software should query `SPAD_INFO` at runtime).
- **Compilers & Workload Generators**:
  - [sw/compiler/decode_stream_bench.py](../../sw/compiler/decode_stream_bench.py) — INT4 decode stream workload (`290` descriptors, `146` queued DMA).
  - [sw/compiler/qdma_selftest.py](../../sw/compiler/qdma_selftest.py) — Queued DMA + Matrix + SFU self-test (`45` descriptors, `27` queued DMA).
  - [sw/tools/cimforge_mapper.py](../../sw/tools/cimforge_mapper.py) — Transformer micro-workload mapper (`86` descriptors, `60` tensors).
- **Bare-Metal Bring-Up**: [sw/baremetal/cimforge_bringup.c](../../sw/baremetal/cimforge_bringup.c) (FPGA / SoC integration).
- **Workloads**: [workloads/README.md](../../workloads/README.md) and [sw/workloads/transformer_micro/](../../sw/workloads/transformer_micro/README.md).


## V1.11 Software & Validation Docs
- [V1_11_PHASE0_INTERFACE_AUDIT.md](V1_11_PHASE0_INTERFACE_AUDIT.md) — RTL-traced CSR, opcode, descriptor/completion, and address-space audit.
- [../verification/V1_11_SW_VALIDATION_REPORT.md](../verification/V1_11_SW_VALIDATION_REPORT.md) — Phase 3 (300/300 DPI-C+UVM regression) and Phase 4 (host + real-RTL operator library) verification report.
- [../verification/V1_11_FPGA_DEPLOYMENT_GUIDE.md](../verification/V1_11_FPGA_DEPLOYMENT_GUIDE.md) — Phase 5–7 ZU15EG FPGA deployment guide, frequency sweep, and pre-board RTL verification summary.
