# NMAForge V1.11 XCZU15EG FPGA Deployment Guide (Phase 5–7 Readiness)

This guide documents everything prepared in-repository for **Phase 5 (ZU15EG FPGA Prototyping)**, **Phase 6 (Tiny GPT-2 & Tiny ViT)**, and **Phase 7 (Performance Benchmark)** on branch `nmaforge_v1.11_fpga_prototyping_software_validation` with frozen `A10` RTL (`VERSION=0x1000000a`, `ABI v7.4`).

---

## 1. Board Materials Inventory (What Is Ready vs. Local Prerequisites)

| Item | Status | Location / Notes |
|---|---|---|
| Accelerator RTL (`ai_accel_top`, 512 KiB / 128 KiB XPM BRAM) | **Ready (frozen A10)** | `fpga/xczu15eg/ai_accel_rtl.tcl`, `rtl/memory/ai_scratchpad.v` |
| PS-PL Block Design + ILA + Bitstream/XSA Tcl | **Ready (bugs fixed)** | `fpga/xczu15eg/scripts/build_board.tcl`, `run_board_build.{ps1,sh}` |
| OOC Frequency Sweep (100 / 150 / 200 / 250 MHz) | **Ready** | `fpga/xczu15eg/scripts/synth_freq_sweep.tcl`, `run_freq_sweep.{ps1,sh}` |
| JTAG DAP & Bare-metal Deploy Scripts | **Ready (A10 updated)** | `jtag_validate.tcl`, `jtag_run_baremetal.tcl`, `run_v111_baremetal.{ps1,sh}` |
| Unified V1.11 A53 Bare-Metal App (Driver + Models + Bench) | **Ready (host-compiled)** | `sw/baremetal/nma_v111_fpga_app.c`, `generate_v111_app.tcl` |
| UART CSV -> Markdown Benchmark Report Parser | **Ready (verified)** | `sw/tools/parse_fpga_bench.py` |
| **Private ZU15EG Board Reference `.xpr`** | **User Local Prerequisite** | Set `NMAFORGE_VENDOR_XPR=<path-to-reference.xpr>` (excluded from public repo per `BOARD_REFERENCE.md`) |
| **Vivado / Vitis / XSCT 2024.1 + Physical Board** | **User Local Prerequisite** | Required on board-connected workstation to synthesize bitstream and run JTAG/UART |

---

## 2. Phase 5 FPGA Adaptation Audit & Frequency Plan

1. **SRAM (`ai_scratchpad.v` & `ai_sram_1rw.v`)**:
   - `ai_scratchpad.v` uses explicit `xpm_memory_tdpram` (`block`, `READ_LATENCY=2`) when `VCS` is undefined.
   - `ai_sram_1rw.v` uses `(* ram_style = "block" *)` synchronous inference for engine-local SRAMs.
   - Default `SPAD_WORDS_PER_BANK=32768` (512 KiB) in `run_board_build.sh` / `run_freq_sweep.sh`, or `8192` (128 KiB) via `spad_config.tcl`.
2. **Clock Gating & Reset**:
   - `ai_accel_top` operates in a single PL clock domain (`ps8/pl_clk0`, default `200 MHz` via `NMAFORGE_PL_FREQ_MHZ=200`) with `proc_sys_reset` synchronous active-low reset (`peripheral_aresetn`).
3. **PS-PL AXI Architecture**:
   - `ps8/M_AXI_HPM0_FPD` -> `axi_interconnect` -> `accel_0/S_AXI` (`0xA0000000`, 1 MiB aperture).
   - `accel_0/M_AXI` (built-in AXI4 master DMA) -> `smartconnect` -> `ps8/S_AXI_HP0_FPD` -> PS DDR4 (no extra Xilinx AXI DMA needed).
   - `accel_0/irq` -> `xlconcat` -> `ps8/pl_ps_irq0` (level-high sticky interrupt).
4. **ARM Cache Coherency & Below-4GiB Buffers**:
   - `nma_hal_xilinx.c` calls `Xil_DCacheFlushRange` before DMA load / descriptor read and `Xil_DCacheInvalidateRange` before DMA store readback.
   - `generate_v111_app.tcl` patches `lscript.ld` to `ORIGIN = 0x100000, LENGTH = 0x7FE00000` with 64 MiB heap and 4 MiB stack below 4 GiB.
5. **Frequency Sweep Plan (`synth_freq_sweep.tcl`)**:
   - Targets: `100 MHz` (10.0 ns bring-up fallback), `150 MHz` (6.667 ns), **`200 MHz` (5.0 ns primary target)**, `250 MHz` (4.0 ns stretch target).
   - `build_board.tcl` supports `NMAFORGE_ENABLE_ILA=0` to strip ILA/System-ILA overhead if needed for 200/250 MHz timing closure.
6. **Script Fixes Applied in V1.11**:
   - Fixed `build_board.tcl` broken path `filelists/ai_accel_rtl.tcl` -> `ai_accel_rtl.tcl`.
   - Updated `jtag_validate.tcl` and `jtag_run_baremetal.tcl` from stale `VERSION=0x10000002` to `0x1000000a` and parameterized `SPAD_BYTES - 4`.

---

## 3. Turnkey Board-Arrival Deployment Playbook

### Step A: Optional OOC Frequency Sweep (100 / 150 / 200 / 250 MHz)
```powershell
# Windows PowerShell
$env:SPAD_WORDS_PER_BANK = '32768'
.\fpga\xczu15eg\scripts\run_freq_sweep.ps1
```
```bash
# Linux bash
SPAD_WORDS_PER_BANK=32768 ./fpga/xczu15eg/scripts/run_freq_sweep.sh
```
Check `fpga/xczu15eg/build/freq_sweep/freq_sweep_summary.csv` for WNS/TNS/Hold and resource usage.

### Step B: Build Full Board Bitstream & XSA (at 200 MHz, 512 KiB SPAD)
```powershell
# Windows PowerShell
$env:NMAFORGE_VENDOR_XPR = 'D:\path\to\zu15eg_ref.xpr'
$env:SPAD_WORDS_PER_BANK = '32768'
$env:NMAFORGE_PL_FREQ_MHZ = '200'
.\fpga\xczu15eg\scripts\run_board_build.ps1
```
```bash
# Linux bash
NMAFORGE_VENDOR_XPR=/path/to/zu15eg_ref.xpr SPAD_WORDS_PER_BANK=32768 NMAFORGE_PL_FREQ_MHZ=200 \
  ./fpga/xczu15eg/scripts/run_board_build.sh
```

### Step C: Build & Run Unified V1.11 Bare-Metal App (Models + Benchmark)
```powershell
# Windows PowerShell (connect USB-JTAG + UART, SW1=0000)
.\fpga\xczu15eg\scripts\build_v111_baremetal.ps1
.\fpga\xczu15eg\scripts\run_v111_baremetal.ps1 -Port COM11
```
```bash
# Linux bash
./fpga/xczu15eg/scripts/build_v111_baremetal.sh
UART_LOG=/path/to/uart_capture.log ./fpga/xczu15eg/scripts/run_v111_baremetal.sh
```
Outputs:
- `fpga/xczu15eg/build/board/v111_jtag.log` (`CIMFORGE_BAREMETAL_PASS`)
- `fpga/xczu15eg/build/board/v111_uart.log` (`PASS: NMAForge V1.11 FPGA bringup/models/benchmark all verified`)
- `fpga/xczu15eg/build/board/v111_fpga_bench_report.md` (auto-generated by `sw/tools/parse_fpga_bench.py`)

---

## 4. Phase 6 & Phase 7 Pre-Board Verification Results (Host + Real RTL)

### 4.1 Full-Scale Models on Host Mock (`make -C sw test`)
- **Tiny GPT-2** (`L=4, d_model=64, n_heads=4, d_ff=256, seq_len=16, vocab=256`): `max_abs_err=0`, `top1_match=1`, `hw_ops=95.2%`, `hw_macs=100.0%`, `cpu_fallback_ops=0`.
- **Tiny ViT** (`16x16, patch=4, L=4, d_model=64, n_heads=4, d_ff=256, classes=16`): `max_abs_err=0`, `top1_match=1`, `hw_ops=95.0%`, `hw_macs=100.0%`, `cpu_fallback_ops=0`.

### 4.2 Real-RTL DPI-C + UVM Verification (`sw_val_phase6_models`)
Executed on frozen `ai_accel_top` RTL (`VCS V-2023.12-SP1`, `100 MHz` simulation clock, `launches=119`, `completions=119`, `err_cpls=0`, `mismatches=0`, `UVM_WARNING=0`, `UVM_ERROR=0`, `UVM_FATAL=0`):

| Workload | MACs | Kernel Cyc | MAC/cyc | GOPS (@100MHz sim) | Array Util% | DMA MB/s | BankCnfl% | CmdLat (us) | HW Ops% | HW MACs% | MaxErr |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `GEMM_20x20x20` | 8000 | 708 | 11.30 | 2.26 | 11.30% | 0.00 | 1.13% | 2.83 | 100.00% | 100.00% | 0 |
| `DMA_1024B` | 0 | 0 | 0.00 | 0.00 | 0.00% | 285.13 | 0.00% | 0.00 | 100.00% | 0.00% | 0 |
| `TinyGPT2_L1_H16_S4` | 9728 | 588 | 16.54 | 3.31 | 28.57% | 0.00 | 2.55% | 0.00 | 91.38% | 100.00% | 0 |
| `TinyViT_8x8_L1_H16` | 9856 | 624 | 15.79 | 3.16 | 29.49% | 0.00 | 2.56% | 0.00 | 89.83% | 100.00% | 0 |

> **Note**: In DPI-C simulation, host C execution uses simulation clock ticks (`cpu_total_ticks=0`), so `Kernel Speedup` and `End-to-End Speedup` against Cortex-A53 (`-O3`) are populated on real ZU15EG silicon via `XTime_GetTime()`.
