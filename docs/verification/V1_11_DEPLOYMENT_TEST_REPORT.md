# V1.11 deployment test report

2026-12-19. Evidence directory `runs/v111_phase12_1219/` (local, ignored). No physical board is connected in this task.

| Domain | Check | Actual result |
|---|---|---|
| RTL Simulation | ASIC profile Phase 10 ownership / overlap + gather focused VCS replay (3 cases) | PASS 3/3 |
| Host Mock | Existing `make -C sw test` | PASS |
| Host Mock | Deployment fixture, M0/M3/M4 × both SPAD profiles × GPT and ViT | PASS 12 model executions |
| Offline Deployment Rehearsal | Python unit tests Linux | PASS 15/15 |
| Offline Deployment Rehearsal | Python unit tests Windows Python 3.13 | PASS 15/15 |
| Offline Deployment Rehearsal | PowerShell parser, shell/Tcl syntax and three profile selections; mismatched SPAD rejected | PASS |
| A53 cross-object build | Actual GCC 13.4.0, Runtime library and stage objects (REL); BSP-independent compile check | PASS 24 objects |
| Full Board Implementation | XCZU15EG private reference and corrected PS+PL BD, actual preimplementation XSA and metadata check | PASS for BD/XSA preimplementation |
| A53 BSP/ELF Build | Actual Vitis 2026.1 standalone platform and FSBL for preimplementation XSA; eight independent AArch64 executables with maps | PASS 8/8 |
| A53 BSP/ELF Build | OCM hello link from FSBL-disjoint available gap | FAIL, OCM overflow 26,624 bytes; DDR fallback PASS |
| Actual FPGA Measurement | JTAG enumeration, programming, physical UART/IRQ/models/benchmark | BOARD REQUIRED |

## Actual preimplementation software link evidence

Actual FSBL PT_LOAD segments checked in OCM. `XFsbl_Exit` symbol is present. All applications are statically linked ELF64 AArch64 executables with `main`, `_exit`, `nma_rc_nonce`, `nma_rc_runtime`, and `nma_rc_result`. Low DDR starts at `0x00100000` and ends before `0x7FF00000`. The actual BSP reports `XPAR_CPU_TIMESTAMP_CLK_FREQ=33333000`; generated SDT gives PL IRQ SPI 89, yielding GIC ID 121. No arbitrary DDR test pointer is used. Actual full-demo linked buffers from `nm -S` occupy `[0x145a00, 0x1a5a00)` for 384 KiB DMA workspace and `[0x1a5a00, 0x1b5a00)` for 64 KiB DDR test. Heap is 8 MiB and EL3 stack 1 MiB; the ELF symbols and map confirm disjoint allocations and all PT_LOAD ranges within DDR. These measurements describe the current preimplementation XSA build, not a physical run.

Logs `vitis_pre_driver.log`, `vitis_pre_b_driver.log`, `vitis_clean_pre.log`, `vitis_clean_retry2.log` retain the actual initial tool/region/timer/OCM failures and successful retry. `preimpl_sw/` contains genuine preliminary ELFs, maps, linker scripts, symbols and segment reports. The final release package must match the actual implemented XSA. No mock output is counted as a physical FPGA benchmark.
