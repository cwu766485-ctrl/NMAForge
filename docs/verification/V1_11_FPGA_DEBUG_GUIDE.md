# V1.11 FPGA debug guide

## Board interfaces

Use the XSA-matched LTX and BIT together. The System ILA is configured in mixed mode with AXI-Lite on slot 0, 128-bit AXI4 DMA on slot 1, native IRQ on probe 0 and PL peripheral reset on probe 1. The actual pre-implementation hardware handoff verifies these connections, the HPM0/HP0 interconnect path and the active-low reset propagation. Internal probes are configurable with `NMAFORGE_INTERNAL_ILA=1`, `NMAFORGE_ILA_PROBES` (Tcl list) and `NMAFORGE_ILA_DEPTH=1024|2048|4096`. The pre-opt hook requires each selected synthesized net to resolve uniquely before creating the debug core. Actual Vivado 2026.1 insertion against the board accelerator synthesized checkpoint passed all 21 configured probes (including four 32-bit queue pointers and scalar Matrix/DMA/SPAD status). The initial probes `arb_dma_ready` and `arb_dma_line_ready` were optimized to aliases within `dma_u`; the audited list uses `dma_u/arb_dma_ready` and `dma_u/arb_dma_line_ready`. A separate optional internal-ILA board implementation and LTX capture remain required.

| Symptom | Capture / trigger | Correlate |
|---|---|---|
| AXI-Lite error or timeout | Slot 0 `BRESP`/`RRESP` non-OKAY, VALID without READY | MMIO address, PS HPM0 clock/reset, control bridge |
| DMA AXI error | Slot 1 `RRESP`/`BRESP` error, accepted AR/AW and RLAST/WLAST | DMA status/error, transaction ID, burst length, DDR address |
| DMA stall | Slot 1 AR/AW/W/R VALID high and corresponding READY low for extended capture | DMA busy and `dma_spad_valid`, outstanding, host timer |
| Queue timeout | `desc_done` without `cpl_done` in bounded interval | CMDQ head/tail, CPLQ head/tail, event status, completion task ID |
| Engine timeout | `matrix_busy` or `core_busy` asserted beyond watchdog, `core_error` | Last descriptor, engine error, Matrix and SFU busy counters |
| SPAD conflict | `core_spad_valid`, `matrix_line_valid`, `dma_spad_line_valid`, ready counterparts and `banked_read_valid` | Bank/line requests and queue state; request contention is a diagnostic observation |
| IRQ absent/stuck | IRQ probe rising/staying asserted | GIC ID from SDT, ISR log, completion status, IRQ enable/W1C |

Configure comparators in Hardware Manager using the probes actually exported in the candidate LTX. The internal probe names are derived from `ai_accel_top`; a name optimized away requires choosing an existing synthesized net and rerunning the debug implementation. Do not substitute old probes. Keep pre-trigger samples and retain the capture with stage nonce, package hash and profile. A System ILA slot observes accepted AXI transactions at the PL clock. An absent trigger is not evidence of error-free operation.

Use matched board reports to inspect timing paths originating or ending at ILA/debug logic and the ILA hierarchy in resource utilization. A separate ILA-off board build is required for a controlled overhead comparison. Vivado power reports are implementation estimates with the reported activity assumptions. Physical board measurement requires the actual board.
