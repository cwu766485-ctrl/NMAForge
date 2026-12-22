# NMAForge TSMC 28 nm pre-layout synthesis evidence

Status: 2026-12-09. All results are **pre-layout** (ideal clock, no routed
parasitics, no CTS). They are not post-route timing sign-off, an ASIC Fmax
claim or a workload power claim. Per-run commands, commits and tool output
summaries are in the [update log](../project_update_log.md).

## Flow and configuration

| Item | Value |
|---|---|
| Top | `ai_accel_top`, ASIC configuration `ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0`, 512 KiB scratchpad (four banks of single-port SRAM macros through `ai_sram_1rw` wrappers) |
| DMA burst | 16 beats (V1.7.1, r9, r10); 32 beats from r11 (`asic/run.sh` default `DMA_MAX_BURST_BEATS=32`) |
| Process | TSMC 28 nm HPC+, 7-track standard cells (SVT; SVT+LVT for the 400 MHz runs), 38 SRAM macros |
| Synthesis | Synopsys DC V-2023.12-SP1, `compile_ultra -no_autoungroup`, at the SSM40 corner, over-constrained (DC period shorter than the PT period) |
| Timing | Synopsys PrimeTime V-2023.12-SP2, five corners: ssg 0.81 V 125 °C / −40 °C, tt 0.9 V 25 °C, ffg 0.99 V −40 °C / 125 °C |
| Margin probe | PT rerun with `NMA_PT_DERATE=1.1` (×1.1 on cell and net delay) as a stand-in for wire delay |
| Entry point | `NMA_PERIOD_NS=<dc> asic/run.sh compile <run>`, then `asic/run.sh sta <run>` (see [`asic/README.md`](../../asic/README.md)) |

Libraries, SRAM macros, the private environment file and run outputs
(`asic/out/`) stay outside Git.

## 250 MHz: V1.7.1 product baseline (`main`)

Over-constrained run: DC at 3.6 ns, PT at 4.0 ns, SVT. Setup WNS (ns):

| ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C |
|---:|---:|---:|---:|---:|
| +0.280 | +0.526 | +1.093 | +1.179 | +1.160 |

Register-to-register WNS +0.400 ns; area 1,712,043 µm²; no design-rule
violations. The first V1.7.1 closure (DC and PT at 4.0 ns) met setup at all
corners with near-zero slow-corner margin; see the
[product baseline](../PRODUCT_BASELINE.md#9-asic-implementation-status).

## 400 MHz: V1.7.2 (`nmaforge-v1.7.2-400mhz`, from `research/nmaforge-v1.7.1-400mhz`)

PT at 2.5 ns, setup WNS (ns). Hold is negative at every corner (ideal clock).

| Run | Commit | DC (ns) | ssg −40C | ssg 125C | tt 25C | ffg −40C | ffg 125C | ssg −40C ×1.1 | Area (µm²) | Vectorless power |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| r9 | 0fbfc425 | 2.3 | +0.163 | +0.234 | +0.506 | +0.586 | +0.559 | −0.016 | 1,732,935 | 94.4 mW |
| r10 | e73bbc24 | 2.2 | +0.211 | +0.278 | +0.575 | +0.638 | +0.621 | +0.030 | 1,739,387 | 98.8 mW |
| r11 (accepted 2026-12-08, superseded by r13) | 8d315f3c | 2.2 | +0.146 | +0.264 | +0.567 | +0.632 | +0.614 | −0.075 | 1,764,466 | 110.9 mW |
| r12 (rejected) | 377c3dc5 | 2.2 | −0.558 | −0.396 | +0.292 | +0.637 | +0.618 | −0.847 | 1,766,443 | 111.4 mW |
| **r13** (accepted, V1.7.2 final pre-layout) | 2074ccb6 (RTL ab25e730) | 2.2 | +0.0002 | +0.127 | +0.576 | +0.638 | +0.621 | −0.236 | 1,766,580 | 110.9 mW |

- r11 adds the 32-beat DMA burst: the DMA read buffer doubles (`dma_u`
  31,865 → 59,888 µm²). The owner accepted r11 on 2026-12-08: the real
  2.5 ns setup closes in all corners; the ×1.1 probe misses by 75 ps on
  1,180 endpoints (SFU, KV, command processor, Matrix, SPAD; DMA only 6).
- r12 synthesizes a9bd9c8b, which pipelined the two worst r11 probe paths
  (dispatcher descriptor validation, SFU softmax multiply). It is worse, not
  better: 8,675 setup-violating endpoints at ssg −40C (r11: 0); DC REG2REG
  slack −0.858 ns / TNS −4,552 at 2.2 ns (r11 −0.154 / −220). The worst path
  is now `v_length` → the new `PIPE=1` registers in the dispatcher's
  `ai_descriptor_validator` (about 70 logic levels of divide/modulo; the
  validator instance area doubles, 6,464 → 13,267 µm²); the next is the SFU
  LayerNorm output `inv_r` → `wr_data_r` (−0.530 ns), which met in r11. The
  three DECODE settle cycles are not described to the tools (no multicycle
  constraint), so the registered divide is still timed in one cycle. r11
  stays the accepted netlist; the a9bd9c8b RTL was reverted on 2026-12-09, so
  the branch RTL equals the r11 source (8d315f3c).
- r13 synthesizes the V1.7.2 RTL with the cluster fixes F1–F5 and F7
  (`ab25e730`, tree 2074ccb6), r11 settings otherwise. Without derate the
  2.5 ns setup closes at all five corners, but the ssg −40C margin is only
  +0.2 ps (r11 +146 ps). With the ×1.1 delay derate, ssg −40C misses by
  236 ps on 3,551 endpoints and ssg 125C by 94 ps on 585 endpoints (Matrix
  1,020, SPAD SRAM inputs 816, SFU 752, KV 247 at ssg −40C; worst paths
  dispatcher `v_length` → `descriptor_invalid`, SFU stream `sum_sq_r`, SFU
  row-cache SRAM → `sa_qest_r`). The misses are spread over many blocks, not
  one path.
- **Accepted on 2026-12-09 as the V1.7.2 pre-layout timing evidence:** 400 MHz
  meets setup without derate; with a flat 10 % derate the design corresponds
  to about **365 MHz** (2.5 ns + 0.236 ns ≈ 2.74 ns, estimated from the
  ssg −40C ×1.1 slack, not a separate run). Pre-layout, ideal clock; not
  sign-off. No further timing-only resynthesis is planned: the next full run
  is the V1.8 LEC/power run on frozen RTL, which must include the Matrix
  changes made after r13 (CCL-BUG-F8, F9, F10).
- Vectorless power is a default-activity estimate, not workload power.

## Not done

- Floorplan, SRAM placement, power grid, clock-tree synthesis and hold fixing;
  a reset tree for `aresetn` removal.
- Routed RC/SI, MMMC and OCV STA; IR/EM.
- LEC, DFT/MBIST, gate-level simulation.
- SAIF-annotated workload power.

## Historical record

An earlier study (TT 0.9 V 25 °C only, 4.0 ns, 32 SRAM macros, zero
setup/hold violations) predates the queued DMA, SFU stream path and Matrix
staging, and its source commit was never recorded. It is superseded by the
results above and kept only in Git history (this file before 2026-12-08).
