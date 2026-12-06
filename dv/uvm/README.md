# NMAForge top-level UVM platform

`dv/uvm/` owns the top-level UVM environment for `rtl/top/ai_accel_top.v` and
the AXI agents, transaction types and interfaces that other suites reuse.
Block-level environments live in [`dv/block/`](../block/README.md).

The product configuration and the latest dated regression and coverage results
are in the [product baseline](../../docs/PRODUCT_BASELINE.md). This file
describes the structure and how to run it.

## Directory ownership

| Directory | Contents |
|---|---|
| `agent/` | AXI4-Lite active agent, AXI4 agent (passive monitor plus reactive slave driver), interfaces and transaction items |
| `env/` | Environment, virtual sequencer and reset/fault agent |
| `env/model/` | Descriptor predictor, DMA predictor, reference model and golden-model registry |
| `env/scoreboard/` | Protocol and compute-cluster scoreboards, AXI4 and write ledgers, fault oracle, IRQ checker |
| `env/monitor/` | Compute-cluster monitor and semantic event translator |
| `env/coverage/` | AXI-Lite, AXI4, compute-cluster, system-stress, mixed-precision and platform covergroups |
| `env/ral/` | Register model and AXI-Lite adapter |
| `tests/` | `base/`, `smoke/`, `e2e/` tests and their `sequences/` |
| `tb/` | Top-level testbench and the whitebox bind that feeds the compute monitor |
| `formal/` | Property template only; see [`formal/README.md`](formal/README.md) |
| `sim/` | VCS file list, Makefile, DUT coverage hierarchy and coverage exclusions |

Package files (`*_pkg.sv`) include their `.svh` classes in dependency order. Do
not compile the `.svh` files individually.

## Environment

```text
tests / virtual sequencer
  ├─ active AXI-Lite agent ──────► ai_accel_top ◄── whitebox bind ── compute monitor
  ├─ reset/fault agent ──────────►      │
  └─ AXI4 agent (monitor + reactive slave, DDR image)
                                        │
monitors ─► descriptor predictor ─► golden-model registry ─► compute-cluster scoreboard
         ├► DMA predictor           (expected SPAD image, completion result, write ledger)
         ├► AXI4 ledger, fault oracle, IRQ checker
         └► semantic event translator ─► platform coverage
```

- The descriptor predictor decodes the 64-byte ABI v7.4 descriptor from the
  AXI4 read channel and compares every field with the DUT launch.
- The golden-model registry predicts full tensor outputs for 26 opcodes. The
  DMA predictor covers queued DMA `0x60`, and the scoreboard checks the child
  sequence of the three macro opcodes `0x40`–`0x42`. That is 30 opcodes in total.
- `strict_golden_mode` turns an opcode without a supported prediction into an
  error. Only `ai_crv_system_test` and `ai_v17_matrix_sfu_qdma_e2e_test` set it;
  in other tests such a command is counted in `golden_skips`.

## SPAD geometry

`SPAD_KIB` selects the DUT and testbench geometry. The default is `512`, the
product configuration. `128` and `256` are supported alternatives:

```bash
make -C dv/uvm/sim uvm_smoke               # 512 KiB, product default
make -C dv/uvm/sim uvm_smoke SPAD_KIB=128  # parameterized alternative
```

## Run targets

Run from the repository root in the Linux/VCS environment. The test targets check
that UVM warning, error and fatal counts are zero.

| Target | Purpose |
|---|---|
| `make -C dv/uvm/sim uvm_smoke` | Version/ABI register smoke |
| `make -C dv/uvm/sim uvm_ral_sanity` | RAL hardware-reset and bit-bash checks |
| `make -C dv/uvm/sim uvm_p0_vseq_reactive` | Out-of-order DMA responses, DECERR and IRQ |
| `make -C dv/uvm/sim uvm_p1_system_stress` | Queue wrap, completion-queue full, DMA boundaries, fault × recovery |
| `make -C dv/uvm/sim uvm_crv_system` | Constrained-random workload graphs with strict golden checks |
| `make -C dv/uvm/sim uvm_run UVM_TEST=ai_v17_matrix_sfu_qdma_e2e_test` | Matrix, SFU, CNN, queued DMA and macro end-to-end, strict golden |
| `make -C dv/uvm/sim uvm_mixed_precision_ddr_e2e` | Mixed INT8/BF16/FP16 workload from external DDR |
| `make -C dv/uvm/sim uvm_external_macro_ddr_e2e` | Macro descriptor lists fetched from external DDR |
| `make -C dv/uvm/sim uvm_compute_cluster_regress` | Multi-seed compute-cluster regression on the real top |
| `make -C dv/uvm/sim uvm_compute_cluster_mutation` | Checker-sensitivity (DUT mutation) campaign |
| `make -C dv/uvm/sim uvm_xprop` | Constrained-random test with `-xprop=tmerge` |
| `make -C dv/uvm/sim uvm_p2_dut_cov_regress P2_DUT_COV_OUT=<dir>` | 24-run regression with merged DUT-only code coverage and functional coverage |

`uvm_p2_dut_cov_regress` fails if a functional group is never hit. It does not
apply a percentage threshold, so a pass is **not** coverage closure.

## Open items

- DUT code coverage and several functional groups are below target.
- `ai_compute_cluster_e2e_test` still reports golden skips.
- `sim/dut_cov_waivers.el` excludes three Matrix FSM items on the strength of
  formal proofs made before the V1.7 Matrix changes. Rerun those proofs before
  using the exclusions for closure.
