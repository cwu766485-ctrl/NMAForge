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
register page and the 128 KiB host scratchpad window of the default board
profile at offsets `0x10000..0x2ffff`.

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
  `+define+VCS` selects the behavioral simulation model. The XCZU15EG scripts
  default to a board profile of 4 banks x 8192 words x 32 bits = 128 KiB. This
  differs from the product RTL default of 512 KiB
  ([product baseline](../../docs/PRODUCT_BASELINE.md)); set the environment
  variable `SPAD_WORDS_PER_BANK=32768` for synthesis, board build, bare-metal
  build and JTAG validation to select it.
- Accepted AXI bursts are never truncated. Abort drains an accepted read to
  `RLAST`; an accepted write completes all W beats and B response first.
- Do not use a PL-only asynchronous reset during a live PS AXI transaction.
  The board flow distributes the PS reset through `proc_sys_reset` to the
  accelerator and its AXI interconnects.


## V1.11 Turnkey Deployment (200 MHz + Models + Benchmark)

See [../../docs/verification/V1_11_FPGA_DEPLOYMENT_GUIDE.md](../../docs/verification/V1_11_FPGA_DEPLOYMENT_GUIDE.md) for the complete Phase 5–7 playbook, frequency sweep (`run_freq_sweep.{ps1,sh}`), and unified A53 bare-metal build/run (`build_v111_baremetal.{ps1,sh}`, `run_v111_baremetal.{ps1,sh}`).
