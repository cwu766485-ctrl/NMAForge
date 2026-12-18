# NMAForge V1.10 — ASIC Front-End PPA & Implementation Audit Summary

- **Frozen Netlist**: `r17_top_2p5ns_lec_friendly_cg` (`ai_accel_top`, SHA256 `b7dc91be72f06c921cc893a17e1f0b7cbfd116731fd2aa7ff4ab5d0cc40b8824`)
- **Fair Comparator**: `r17_top_2p5ns_lec_friendly_base` (identical RTL, constraints, corner, VT, and compile options; `NMA_CLOCK_GATING=0`)
- **Unified RTL**: `7bad77d101bf7df361c6ca6e7816c87b56a0c4c2` (`rtl_sha256`: `dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`)
- **Technology & Target**: `28 nm MVT`, `400 MHz` (`2.5 ns`; DC target `2.1 ns`, `SSM40`), `asic_product` (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, `512 KiB` SPAD)
- **Scope**: Pre-layout (ideal clock, zero wire load). Physical implementation (`R08`), pre-CTS hold (`R03`), reset removal (`R04`), full-NPU DFT (`R05`), LVT timing models (`R06`), and SDF GLS (`R07`) remain deferred.

---

## 1. Design Compiler Synthesis (`V-2023.12-SP1`)

Compiled without `-retime` using `-no_autoungroup -no_boundary_optimization` (`cg_min_bits=4`, `cg_max_fanout=64`):

| Metric | `r17_top_2p5ns_lec_friendly_cg` (Official) | `r17_top_2p5ns_lec_friendly_base` (No-CG) | Delta (CG − Base) |
|---|---:|---:|---:|
| Total Cell Area ($\mu\text{m}^2$) | **1,736,380.811** | 1,783,566.047 | **-47,185.2 (-2.6%)** |
| Combinational Area ($\mu\text{m}^2$) | 250,864.518 | 301,041.106 | -50,176.6 (-16.7%) |
| Noncombinational Area ($\mu\text{m}^2$) | 164,439.100 | 161,447.748 | +2,991.4 |
| Macro / Blackbox Area ($\mu\text{m}^2$) | 1,321,077.193 (`38` SRAMs) | 1,321,077.193 (`38` SRAMs) | 0 |
| Leaf Cell Count | 583,392 | 680,327 | -96,935 |
| Integrated Clock Gates (ICG) | **2,085** (`99.09%` flops gated) | 0 | +2,085 |
| DC Synthesis WNS (`2.1 ns`, `SSM40`) | `0.000 ns` | `0.001 ns` | — |

---

## 2. Five-Corner PrimeTime STA & SDC Audit (`V-2023.12-SP2`, `2.5 ns` / `400 MHz`)

- **SDC Audit ([ai_accel_top.sdc](../../asic/syn/sdc/ai_accel_top.sdc))**: Single clock `aclk` (`2.5 ns`), `clock_uncertainty -setup 0.15 -hold 0.05`, `clock_transition 0.08`, 30% I/O delay budget, **zero** false paths, multicycle paths, or disabled arcs. `aresetn` is timed for recovery/removal with `set_ideal_network` and `input_delay -min 0.10`.
- **Setup / Recovery / MPW / DRV / Unconstrained**: **`0` violations** across all 5 corners at both `1.0x` and `1.1x` derate.

| Corner | Setup WNS (`1.0x`) | Setup WNS (`1.1x`) | Setup Viol | Pre-CTS Hold WNS (`R03`) | Async Reset Removal (`R04`) |
|---|---:|---:|---:|---:|---|
| `SS125` | `+0.512861 ns` | `+0.479148 ns` | 0 | `-0.019314 ns` (11,885) | `-0.019 ns` (11,885 endpoints) |
| `SSM40` | **`+0.481560 ns`** | **`+0.444717 ns`** | 0 | `-0.033958 ns` (11,885) | Negative (11,885 endpoints) |
| `TT25` | `+0.599469 ns` | `+0.574416 ns` | 0 | `-0.007960 ns` (11,890) | Negative (11,883 endpoints) |
| `FFM40` | `+0.655516 ns` | `+0.636068 ns` | 0 | `-0.033074 ns` (44) | `0` violations |
| `FF125` | `+0.642528 ns` | `+0.621781 ns` | 0 | `-0.033886 ns` (42) | `0` violations |

- **ICG Functional Audit (`sta_audit`)**: `2,085 / 2,085` ICG `EN` setup and hold checks **Met (`0` Violated)** across all 5 corners; `2,085` `TE` checks are `constant_disabled` in mission mode and registered in `R05` for DFT Test-Mode STA.
- **Compute Cluster 6-Engine Setup Margin (`SSM40`)**: All 6 active engines meet `400 MHz` (`+0.2475 ns` in `tensor_matrix_u` up to `+0.9644 ns` in `mixed_precision_dot_core_u`; see [COMPUTE_CLUSTER.md](../architecture/COMPUTE_CLUSTER.md)).

---

## 3. Formality Formal LEC (`V-2023.12-SP3`)

- **SVF Guidance**: `8,054` Accepted / `13` Rejected / `0` Unsupported / **`0` Unprocessed** (`213` boundary commands matched `1:1`).
- **Verification**: **`95 / 96` subdesigns + Full Top `ai_accel_top` = `Verification SUCCEEDED`** (`0` Failing / `0` Aborted).
- **`R01` Residual**: `ai_tensor_matrix_core_0` closed `28,348` Passing / **`432` Unverified** / `0` Failing / `0` Aborted (`98%` proved; Formality `match` timeout on 747 ICG-gated arrays `tile_forward_lines_r`, `read_response_meta_fifo`, `fused_line_buffer{,1}_r`). Mitigated by `300/300` RTL-vs-GLS differential equivalence (`0` mismatches).

---

## 4. PrimePower Real-SAIF Power & Activity Audit (`V-2023.12-SP2`)

- **SAIF Mapping (`saif_map=1`)**: `253/253` (`100%`) primary inputs from activity file; `75,067` (`83.96%`) sequential flops directly from activity file + `14,336` (`16.04%`) propagated + `0` (`0.00%`) default; `2,085` (`100%`) ICGs propagated. On SRAM macros (`1,248` memory nets), input pins (`A`, `D`, `CEB`, `WEB`) carry live SAIF toggles (`~0.14–0.17` on `decode`) while Q outputs (`92.31%`) use default activity due to `mirror_scratchpad.v` in `saif_sim.sh`.

| Workload | Window (`400 MHz`) | Corner | `r17` CG Total (mW) | `r17` Base Total (mW) | CG Reduction | CG Energy (uJ) |
|---|---|---|---:|---:|---:|---:|
| **`decode`** (`290` desc, `146` QDMA) | `1,144,336` cyc (`2.861 ms`) | `TT25` | **49.540** | 156.087 | **-68.3%** (`-69.7%` dyn) | 141.726 |
| **`decode`** | `1,144,336` cyc (`2.861 ms`) | `FF125` | **333.233** | 522.863 | **-36.3%** (`-73.4%` dyn) | 953.326 |
| **`qdma`** (`45` desc, `27` QDMA) | `79,749` cyc (`0.199 ms`) | `TT25` | **19.025** | 136.136 | **-86.0%** (`-88.1%` dyn) | 3.793 |
| **`qdma`** | `79,749` cyc (`0.199 ms`) | `FF125` | **287.724** | 495.609 | **-41.9%** (`-89.9%` dyn) | 57.364 |

---

## 5. DFT Scope & Functional GLS

- **DFT (`R05`)**: Full-NPU `r17` baseline `dft_drc` reports `4,208` violations (38 SRAM black-box + `2,085` `TE=0` ICGs + reset/clk). Module-level PoC on `ai_int8_compute_core` (`r25_dft_trial`) achieved `588` scan cells, `14/14` ICG `TE` connected to `test_se`, `0` post-DFT DRC violations, and **`99.19%` TestMAX stuck-at ATPG** (`541` patterns).
- **Functional GLS without SDF (`R06`/`R07`)**: `300/300 PASS` across Gate1–Gate5 (`1,380` transactions, `0` RTL-vs-GLS mismatches, `0` X/Z/AXI/ICG glitches) + `7/7` Error-Injection Checker Self-Test PASS.
