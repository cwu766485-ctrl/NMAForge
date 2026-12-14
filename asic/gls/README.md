# gls/ — Gate-Level Simulation

Pure port-level gate-level simulation (`tb_ai_accel_gls.sv`) for `ai_accel_top`
against the DC synthesized netlist (`asic/out/<run>/netlist/ai_accel_top.v`).

## Requirements (`asic/private/env.sh`)

- `NMA_STD_VLG`: space-separated standard-cell Verilog simulation models (SVT + LVT for MVT netlists).
- `NMA_SRAM_VLG`: space-separated SRAM macro Verilog simulation models.

## Usage

```sh
# Functional GLS (no timing checks, +nospecify +notimingchecks +define+UNIT_DELAY)
NMA_PERIOD_NS=2.5 asic/run.sh gls r15_top_2p5ns_dc2p1_v19cg

# Optional pre-layout SDF GLS (export SDF during STA with NMA_WRITE_SDF=1)
NMA_WRITE_SDF=1 NMA_PERIOD_NS=2.5 asic/run.sh sta r15_top_2p5ns_dc2p1_v19cg
NMA_GLS_SDF=asic/out/r15_top_2p5ns_dc2p1_v19cg/sta/SS125/ai_accel_top_SS125.sdf \
  NMA_PERIOD_NS=2.5 asic/run.sh gls r15_top_2p5ns_dc2p1_v19cg
```

## Coverage of the Short Smoke Test

1. Reset release + `REG_VERSION` / `REG_CAP2` AXI-Lite readback.
2. Scratchpad host-window (`0x0001_0000+`) write and readback.
3. DMA DDR-to-SPAD transfer (`REG_DMA_CTRL`).
4. Scalar VDOT (`0x10`) compute + completion check.
5. 200-cycle idle window (allowing ICG clock gating) followed by wakeup and a second Scalar VDOT compute.
6. DMA SPAD-to-DDR store and DDR memory verification (`GLS_PASS`).
