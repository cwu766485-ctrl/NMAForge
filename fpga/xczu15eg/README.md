# NMAForge XCZU15EG FPGA integration

This flow targets `xczu15eg-ffvb1156-2-i` with a single 100 MHz PL clock.
NMAForge is connected as an AXI system component, not as a pin-level naked
RTL top:

```text
PS M_AXI_HPM0_FPD -> SmartConnect -> NMAForge S_AXI (AXI4-Lite control)
NMAForge M_AXI    -> SmartConnect -> PS S_AXI_HP0_FPD -> PS DDR4
NMAForge irq      -> pl_ps_irq0
PS pl_clk0/reset  -> proc_sys_reset -> all PL AXI logic
```

The PS DDR/MIO configuration is cloned from a board-owner supplied, known-good
Vivado reference project. That project is private and is not shipped in this
repository; see [BOARD_REFERENCE.md](BOARD_REFERENCE.md).

## Standalone IP closure

Run from the repository root with Vivado 2024.1 (or set `VIVADO_HOME`):

```powershell
vivado -mode batch `
  -source fpga\xczu15eg\scripts\synth_ai_accel_ip.tcl
vivado -mode batch `
  -source fpga\xczu15eg\scripts\implement_ai_accel_ip.tcl
```

The first command performs out-of-context synthesis. The second runs
optimization, placement, routing, post-route setup/hold analysis, DRC,
methodology and power reporting. It exits with an error if either setup or
hold slack is negative. Reports stay under ignored `build/` directories.

The historical 512 KiB profile closed post-route at 100 MHz with setup/hold
slack `+0.836/+0.023 ns` and uses 7,780 LUTs, 4,952 FFs and 128 RAMB36E2.

## Board project, bitstream and XSA

```powershell
fpga\xczu15eg\scripts\run_board_build.ps1
```

`build_board.tcl` creates a fresh block design, assigns a 1 MiB control
aperture at `0xA0000000`, builds the bitstream, exports an XSA and writes ILA
probes for IRQ and accelerator-driven AXI handshakes. The aperture includes the
register page and the host scratchpad window at offset `0x10000`, with the selected profile capacity.

The historical 512 KiB full-board build used 17,624 LUTs, 19,274 FFs and 152 RAMB36E2,
closes setup/hold at `+1.625/+0.012 ns`, and produces the bitstream, XSA and
LTX under the ignored `build/board` directory.

For a fast PS/interface/address-map check without synthesis:

```powershell
$env:NMAFORGE_VALIDATE_ONLY = '1'
fpga\xczu15eg\scripts\run_board_build.ps1
Remove-Item Env:NMAFORGE_VALIDATE_ONLY
```

Set the private reference without editing tracked files:

```powershell
$env:NMAFORGE_VENDOR_XPR = '<path-to-private-board-reference.xpr>'
fpga\xczu15eg\scripts\run_board_build.ps1
```

Generated deliverables are:

- `build/board/cimforge_board.runs/impl_1/*.bit`
- `build/board/cimforge_board.xsa`
- `build/board/cimforge_board.ltx`
- `build/board/reports/` timing, utilization, DRC, methodology and power

## Bare-metal build and board deployment

Build an XSA-matched A53 FSBL and bring-up ELF without requiring the Classic
Vitis IDE:

```powershell
fpga\xczu15eg\scripts\build_baremetal.ps1
```

After connecting and powering the board, run the complete JTAG + UART test:

```powershell
fpga\xczu15eg\scripts\run_baremetal.ps1 -Port COM11
```

The test validates version/capacity readback, cache-maintained DDR DMA
load/store, external descriptor execution, scratchpad completion, VDOT result
and the real PL-to-PS GIC interrupt path. A CPU-independent DAP diagnostic is
also available as `scripts/run_jtag_validate.ps1`; `scripts/run_verify_ila.ps1`
checks the LTX/debug-core match without accessing the PS/DAP. See
`docs/verification/XCZU15EG_BRINGUP.md` and `sw/README.md` for acceptance evidence and
recovery steps.

## Memory and reset rules

- The core AXI master has a 64-bit address ABI. The current PS board profile
  uses a 32-bit-addressable DDR allocation contract, so allocate descriptor and
  data buffers below 4 GiB unless the board integration is upgraded and tested.
- `ai_scratchpad` uses registered XPM true-dual-port RAM in Vivado synthesis;
  `+define+VCS` selects the behavioral simulation model. The Phase 12 default uses 4 banks x 32768 words x 32 bits = 512 KiB.
  Select `NMAFORGE_PROFILE=zu15eg_bringup_128k` for the independent 128 KiB
  product-feature configuration or `fpga_optimized` for the prior feature set.
- Accepted AXI bursts are never truncated. Abort drains an accepted read to
  `RLAST`; an accepted write completes all W beats and B response first.
- Do not use a PL-only asynchronous reset during a live PS AXI transaction.
  The board flow distributes the PS reset through `proc_sys_reset` to the
  accelerator and its AXI interconnects.


## V1.11 Turnkey Deployment (200 MHz + Models + Benchmark)

See [../../docs/verification/V1_11_FPGA_DEPLOYMENT_GUIDE.md](../../docs/verification/V1_11_FPGA_DEPLOYMENT_GUIDE.md) for the complete Phase 5–7 playbook, frequency sweep (`run_freq_sweep.{ps1,sh}`), and unified A53 bare-metal build/run (`build_v111_baremetal.{ps1,sh}`, `run_v111_baremetal.{ps1,sh}`).

## Phase 12 deployment candidate

The single-clock default is `NMAFORGE_PROFILE=zu15eg_bringup` (512 KiB,
CNM=0, B cache=0, DMA burst 32, PL 100 MHz, ILA enabled). Independent
profiles `zu15eg_bringup_128k` and `fpga_optimized` retain the 128 KiB
options. Build, software and JTAG scripts source the same profile. Select
`NMAFORGE_PL_FREQ_MHZ=150` or `200` explicitly for an experiment, and
`NMAFORGE_ENABLE_ILA=0` for a separate debug-resource ablation. The board
builder accepts `NMAFORGE_BOARD_BUILD` for a fresh output directory.
The explicit `zu15eg_bringup_128k_no_ila` profile supports the independent
100 MHz comparison, with identical accelerator parameters and ILA disabled.
Its matched deployment package requires no debug probes file; ILA-enabled
profiles retain the LTX gate.
The explicit 75 MHz backup clock requires matching implementation and software
artifacts, and deployment must specify `-Frequency 75` (Linux `--freq 75`).
`NMAFORGE_INCREMENTAL_CHECKPOINT` optionally supplies a routed reference DCP
to the new implementation run. Set `NMAFORGE_INCREMENTAL_DIRECTIVE=TimingClosure`
for a timing-focused incremental run. Timing acceptance uses the new routed results.

Use the RC deployment entry under `deployment/` (or `deploy/` inside the
portable package). It verifies the manifest and hashes before any board
access. The legacy JTAG diagnostic requires a reserved DDR base supplied by
the operator. Actual board deployment is JTAG-only.

```powershell
.\deploy\deploy.ps1 -Mode Preflight -PackageDir .
.\deploy\deploy.ps1 -Mode DryRun -PackageDir .
.\deploy\deploy.ps1 -Mode Bringup -Port COM11 -ToolDir <vitis-root>
.\deploy\deploy.ps1 -Mode Models -Runtime M3 -Port COM11 -ToolDir <vitis-root>
.\deploy\deploy.ps1 -Mode Benchmark -Runtime M3 -Port COM11 -ToolDir <vitis-root>
```

Linux equivalents use `deploy/deploy.sh --mode Preflight`, `--mode DryRun`,
`--mode Bringup`, `--mode Models --runtime M3`, or `--mode Benchmark`.
Python 3.10+ is needed for the controller and pyserial for actual UART.
See the [readiness report](../../docs/verification/V1_11_FPGA_DEPLOYMENT_READINESS.md)
and [bring-up checklist](../../docs/verification/V1_11_BOARD_BRINGUP_CHECKLIST.md).

### Matrix DSP mapping examination

`probe_matrix_dsp.tcl` runs real OOC synthesis of the standalone array at 4×4 or 16×16 and emits utilization and estimated timing. Supply `NMAFORGE_DSP_PROBE_RTL`, `NMAFORGE_DSP_PROBE_OUT` and optionally `NMAFORGE_DSP_ARRAY_SIZE=16`. Use separate working/output directories for concurrent Vivado sessions. `NMAFORGE_VIVADO_THREADS=8` configures the parent and supported child run hooks, with two simultaneous IP runs in the board flow. `NMAFORGE_IMPL_STRATEGY=Performance_Explore` is an explicit implementation experiment; retain the default strategy for reproducible baseline builds. See the Phase 12 readiness report for measured baseline and DSP-mapped utilization.
