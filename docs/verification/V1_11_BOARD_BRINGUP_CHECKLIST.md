# V1.11 ZU15EG board bring-up checklist

The primary deployment target uses `zu15eg_bringup`, 512 KiB SPAD, CNM=0, Matrix B cache=0, DMA burst 32, nominal PL 100 MHz, ILA on, MMIO 0xA0000000, ABI version 0x1000000A. A separately implemented 128 KiB, 75 MHz fallback has passed routed timing and matching A53 build checks. M0 is the first model bring-up, M3 the measured preferred Runtime, M4 the experimental comparison. The board owner must use the candidate manifest and matched assets.

| Sequence | Entry | Acceptance | Status before board |
|---|---|---|---|
| 0 | `Preflight` | SHA256SUMS and manifest agree; profile, XSA, BIT, LTX, PSU_INIT, FSBL, ELF and model data match; nonnegative setup/hold and DRC pass | BLOCKED until RC release gates pass |
| 1 | `DryRun` | Ordered JTAG and UART plan, no hardware access | Offline rehearsal |
| 2 | JTAG / UART | Check power, cable, correct XCZU15EG device and available serial port 115200 baud; fresh UART log | BOARD REQUIRED |
| 3 | `01_ps_hello.elf` | PS timer frequency and fresh nonce result; prefer free OCM derived from FSBL load ranges | BOARD REQUIRED |
| 4 | `02_ddr_test.elf` | Exact write/cache flush/invalidate/read of linker-owned test buffer | BOARD REQUIRED |
| 5 | `03_nma_probe.elf` | Version/capabilities, manifest SPAD geometry, 64-bit address ABI; no queue activation on wrong hardware | BOARD REQUIRED |
| 6 | `04_nma_compute.elf` | Polling VDOT result 70, correct completion owner | BOARD REQUIRED |
| 7 | `05_nma_dma.elf` | 4 KiB DDR→SPAD→DDR match, cache maintenance, reject overflowing address | BOARD REQUIRED |
| 8 | `06_nma_irq.elf` | Actual GIC level interrupt and sticky clear; independent from polling | BOARD REQUIRED |
| 9 | `07_nma_models.elf` M0/M3/M4 | TinyGPT2 and TinyViT, all four layer tensors and final logits bit-exact; no CPU GEMM fallback | BOARD REQUIRED |
| 10 | `nma_v111_full_demo.elf` | Polling + DDR + compute + DMA + both models, explicit return | BOARD REQUIRED |
| 11 | `Benchmark` | Fresh valid per-model rows, actual timer ticks and HW counters; result tied to profile and nonce | BOARD REQUIRED |

## Commands

Unpack the RC into a new folder. Run PowerShell from that folder (Python 3.10+ and pyserial for real UART).

```powershell
.\deploy\deploy.ps1 -Mode Preflight -PackageDir .
.\deploy\deploy.ps1 -Mode DryRun -PackageDir .
.\deploy\deploy.ps1 -Mode Bringup -Port COM11 -ToolDir <vitis-root>
.\deploy\deploy.ps1 -Mode Models -Runtime M0 -Port COM11 -ToolDir <vitis-root>
.\deploy\deploy.ps1 -Mode Models -Runtime M3 -Port COM11 -ToolDir <vitis-root>
.\deploy\deploy.ps1 -Mode Benchmark -Runtime M3 -Port COM11 -ToolDir <vitis-root>
```

Linux uses `deploy/deploy.sh --mode Bringup --port /dev/ttyUSB0 --tool-dir /path/to/Vitis`. Use `--xsct` (XSDB Tcl executable is also accepted) and `--nm` for explicit tool paths, `--hw-server` for a remote server and `--timeout` for a bounded stage. `--mode Models --runtime M4` is the experimental comparison. Each deployment run creates a distinct report directory, captures UART and JTAG logs, and injects a fresh 32-bit nonce at `main` before running. A previous PASS line cannot satisfy the new run. A failure stops subsequent stages and retains the evidence.

For the 128 KiB, 75 MHz fallback package, append `-Profile zu15eg_bringup_128k -Frequency 75 -Spad 131072` to each PowerShell command (Linux `--profile zu15eg_bringup_128k --freq 75 --spad 131072`). The actual configured clock is 74,999,252 Hz. All board checks remain BOARD REQUIRED.

All operations use volatile JTAG loading. If the board fails a stage, preserve the logs and stop before changing clock, reset or memory parameters. Use a separately verified profile package for the smaller SPAD option.

## RC1b / RC2 paired verification

Follow [ONE_CLICK.md](ONE_CLICK.md) from an independently extracted, released
archive. Benchmark requires CPU, M0 and M3 for both full models and all three
GEMM shapes. Stability alternates the two model checks 100 times per restart
epoch; use three separate restart epochs. Both remain BOARD REQUIRED.
