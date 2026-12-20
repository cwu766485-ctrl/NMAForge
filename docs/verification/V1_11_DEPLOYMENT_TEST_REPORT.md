# V1.11 deployment test report

2026-12-19. Evidence directory `runs/v111_phase12_1219/` (local, ignored). No physical board is connected in this task.

| Domain | Check | Actual result |
|---|---|---|
| RTL Simulation | ASIC profile Phase 10 ownership / overlap + gather focused VCS replay (3 cases) | PASS 3/3 |
| RTL Simulation | 128 KiB bring-up profile focused VCS replay (same 3 cases) | PASS 3/3 |
| Host Mock | Existing `make -C sw test` | PASS |
| Host Mock | Deployment fixture, M0/M3/M4 × both SPAD profiles × GPT and ViT | PASS 12 model executions |
| Offline Deployment Rehearsal | Python unit tests Linux | PASS 15/15 |
| Offline Deployment Rehearsal | Python unit tests Windows Python 3.13 | PASS 15/15 |
| Offline Deployment Rehearsal | PowerShell parser, shell/Tcl syntax and three profile selections; mismatched SPAD rejected | PASS |
| Offline Deployment Rehearsal | Five Tcl mock JTAG scenarios (success, wrong part, timeout, bad PC, app failure) | PASS 5/5 expected outcomes |
| Offline Deployment Rehearsal | Windows tool discovery (XSDB 2026.1, nm, pyserial 3.5); incomplete package dry-run | PASS tool checks, BLOCKED deployment as expected |
| A53 cross-object build | Actual GCC 13.4.0, Runtime library and stage objects (REL); BSP-independent compile check | PASS 24 objects |
| Full Board Implementation | XCZU15EG private reference and corrected PS+PL BD, actual preimplementation XSA and metadata check | PASS for BD/XSA preimplementation |
| A53 BSP/ELF Build | Actual Vitis 2026.1 standalone platform and FSBL for preimplementation XSA; eight independent AArch64 executables with maps | PASS 8/8 |
| A53 BSP/ELF Build | OCM hello link from FSBL-disjoint available gap | FAIL, OCM overflow 26,624 bytes; DDR fallback PASS |
| Vivado synthesized debug audit | Actual internal ILA insertion on accelerator DCP, 21 probes | PASS, optional routed debug build NOT RUN |
| Actual FPGA Measurement | JTAG enumeration, programming, physical UART/IRQ/models/benchmark | BOARD REQUIRED |

## Actual current synthesis evidence

| Build | LUT | FF | BRAM tile | DSP | Estimated WNS (ns) | Estimated TNS (ns) |
|---|---:|---:|---:|---:|---:|---:|
| OOC, 512 KiB, 100 MHz | 174831 | 69377 | 131 | 121 | -3.105 | -32065.105 |
| Full PS+PL, 512 KiB, 100 MHz, System ILA | 182028 | 78963 | 203 | 121 | -3.369 | -41465.578 |

Both synthesis processes completed. These timing estimates precede physical implementation. Full-board synthesized clock checks report 4,833 no-clock pins (4,825 on the debug-hub root) and 7,415 unconstrained internal endpoints. Their routed check is a mandatory release gate. The System ILA hierarchy alone uses 3,961 LUT, 6,071 FF and 72 BRAM tiles. The worst pre-route path in both builds is the Matrix `n_r_reg[3]` to `dst_row_addr_r_reg[0]/CE`.

## Actual preimplementation software link evidence

Actual FSBL PT_LOAD segments checked in OCM. `XFsbl_Exit` symbol is present. All applications are statically linked ELF64 AArch64 executables with `main`, `_exit`, `nma_rc_nonce`, `nma_rc_runtime`, and `nma_rc_result`. Low DDR starts at `0x00100000` and ends before `0x7FF00000`. The actual BSP reports `XPAR_CPU_TIMESTAMP_CLK_FREQ=33333000`; generated SDT gives PL IRQ SPI 89, yielding GIC ID 121. No arbitrary DDR test pointer is used. Actual full-demo linked buffers from `nm -S` occupy `[0x145a00, 0x1a5a00)` for 384 KiB DMA workspace and `[0x1a5a00, 0x1b5a00)` for 64 KiB DDR test. Heap is 8 MiB and EL3 stack 1 MiB; the ELF symbols and map confirm disjoint allocations and all PT_LOAD ranges within DDR. These measurements describe the current preimplementation XSA build, not a physical run.

Logs `vitis_pre_driver.log`, `vitis_pre_b_driver.log`, `vitis_clean_pre.log`, `vitis_clean_retry2.log` retain the actual initial tool/region/timer/OCM failures and successful retry. `preimpl_sw/` contains genuine preliminary ELFs, maps, linker scripts, symbols and segment reports. The final release package must match the actual implemented XSA. No mock output is counted as a physical FPGA benchmark.

## Actual routed results (2026-12-19 16:29 CST)

| Domain | Target | WNS (ns) | TNS (ns) | WHS (ns) | THS (ns) | Status |
|---|---|---:|---:|---:|---:|---|
| Vivado OOC | 100 MHz, 512 KiB | -3.631 | -92941.594 | +0.039 | 0 | FAIL |
| Full Board Implementation | 100 MHz, 512 KiB, System ILA | -2.602 | -64179.184 | +0.012 | 0 | FAIL |

OOC completed at 14:45 and reported failure at the timing gate. Actual OOC routed utilization is 174,296 LUT, 70,032 FF, 131 BRAM and 121 DSP. The board run produced the routed checkpoint and BIT at 15:49/15:52; Vivado bitstream DRC reported zero errors. The routed board report identifies zero no-clock and unconstrained internal endpoints. The methodology report has 2,848 warnings (1,838 DPIR-2, 8 LUTAR-1, 1,000 TIMING-16, 2 XDCB-5). Setup remains negative. The board process continues post-bitstream work and has not produced the final matched XSA/LTX/PSU_INIT export as of this check. The final implemented-XSA software build remains BLOCKED pending export; the preimplementation BSP, FSBL and 8 ELFs remain genuine independent results. 150/200 MHz implementation is NOT RUN because the 100 MHz timing target failed.

A local Windows background monitor started at 16:28. It checks file timestamps/sizes and process CPU every 5 minutes, stops for review after 15 minutes without CPU/log progress or 30 minutes without log progress, and has a maximum 24 checks. The monitor starts the final Vitis build once matched XSA and board summary exist, without restarting synthesis or implementation. Its state and history are stored in `phase12_monitor_status.json` and `phase12_monitor.jsonl` in the local EDA work directory.

### Final baseline artifact export (18:18 CST)

The original failed-timing board run exported BIT, XSA, LTX and PSU_INIT at 16:50. An actual fresh Vitis Unified build against the implemented XSA completed all eight executables and FSBL at 18:14. Actual linker map, ELF architecture, program ranges, BSP timer and XSA SHA checks passed. The nominal 100 MHz baseline is packaged with a clean, byte-matched source snapshot (`a3af4098`) as `NMAForge_V1.11_ZU15EG_RC1.zip`, with the matched board and software assets under `nondeployable/`. The manifest and ZIP CRC checks passed; deployment Preflight and DryRun correctly returned BLOCKED. The package is a diagnostic artifact because setup timing failed.

### Optimized 128 KiB implementation (2026-12-20)

Actual 100 MHz routed WNS/TNS −1.355/−18,820.039 ns, WHS/THS +0.012/0 ns, 37,129 setup-failing endpoints, zero routing and DRC errors, zero no-clock or unconstrained internal endpoints. Diagnostic BIT/XSA/LTX/PSU_INIT export completed at 02:16. The 100 MHz release gate remains FAIL. The 75 MHz backup build launched at 02:17 with nominal clock override, ILA ON, the same functional parameters and a routed incremental reference. Its own timing and final matched software artifacts remain pending. See the readiness report for the response-address optimization and actual VCS/Formality evidence.

The actual 75 MHz fallback routed timing passed (WNS +1.966 ns, WHS +0.012 ns; TNS/THS 0), with all 167,110 routable nets routed, zero DRC errors, zero no-clock/unconstrained endpoints. The successful recovery exported the exact BIT/XSA/LTX/PSU_INIT from the completed routed result. Vitis 2026.1 then built the A53 BSP, FSBL and 8/8 applications against that actual XSA. All architecture, linker and hash checks passed. Physical board deployment and performance measurement remain BOARD REQUIRED.

The portable 75 MHz fallback RC1 manifest records PASS for full board implementation, A53 build, DRC and release, with zero missing artifacts. Its actual ZIP CRC test and Linux and native Windows Preflight/DryRun all passed using the explicit 128 KiB/75 MHz profile. Native Windows tool detection reported XSDB 2026.1, GNU nm 2.32 and pyserial 3.5. The offline rehearsal performs no JTAG or UART operations. Archive SHA256 is recorded in the readiness report.

### 100 MHz bounded timing investigation completion (2026-12-20 12:48 CST)

The two additional full-board routing experiments (128 KiB with and without ILA) were stopped under the documented monitor/resource limits. Both final routed timing results are NOT RUN. An actual independent post-route physical optimization of the preceding fully routed 100 MHz ILA-on checkpoint completed successfully. The final setup WNS/TNS are −0.470/−1,650.893 ns with 12,094 setup-failing endpoints; WHS/THS 0.000/0 with zero hold-failing endpoints. All 167,124 routable nets routed, zero DRC errors and zero no-clock/unconstrained internal endpoints. The timing release gate is FAIL. The diagnostic updated DCP is retained without a new deployment package. The actual 75 MHz RC1 ZIP was rechecked by SHA256 and ZIP CRC and remains the deployment artifact that passes the offline release gate. No physical-board measurements were performed.

### RC1b actual matched 75 MHz rebuild (2026-12-20 18:03 CST)

The independent RC1b deployment package is PASS. It retains the original
128 KiB/75 MHz/ILA-on hardware and its exact XSA/bitstream/PSU_INIT/ILA assets
from commit `6087ca7a`. Vitis Unified 2026.1 regenerated the actual Standalone
BSP and FSBL and compiled all eight AArch64 applications from software commit
`50c5753451d3fbf9b1525e76ab3ae0decd961d0f`. GCC 13.4.0, actual `-O2` compile
command, linker maps, ELF symbols, load segments, board configuration header,
software source hashes and model fixture hash were reviewed. Configured PL
clock 74,999,252 Hz, A53 BSP timer 33,333,000 Hz, configured CPU clock
1,333,320,068 Hz. The actual reserved DDR range is unchanged.

`NMAForge_V1.11_ZU15EG_RC1b.zip` has SHA256
`4fd320bf76b2a21eaec453ff4364f39dc23120c81f66ebf881c904daffb123e7`.
ZIP CRC, manifest and SHA checks, fresh Linux Preflight/DryRun and fresh native
Windows Preflight/DryRun all passed. Windows tool detection was actual XSDB
2026.1, GNU nm 2.32 and pyserial 3.5. Eight actual-package negative rehearsals
rejected wrong profile/SPAD/frequency, missing ELF, wrong hash, an ELF swapped
with its manifest hash updated, the wrong build configuration header and a zero
timer. Separate synthetic parser tests also passed. The original RC1 ZIP hash
was rechecked and is unchanged. The new archive does not require a Vivado
project directory or Vitis build at deployment time.

The package provides Stage 8 paired CPU/M0/M3 Benchmark and Stage 7 repeated
model Stability. Both are BOARD REQUIRED. The exact archived manifest is
`V1_11_BUILD_MANIFEST_RC1b.json`. Its actual hardware timing and software
compilation evidence are offline; acceleration factors and board frequency
measurements remain unmeasured.
