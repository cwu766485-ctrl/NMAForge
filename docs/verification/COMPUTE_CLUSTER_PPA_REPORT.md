# NMAForge V1.8 — Compute Cluster Hierarchical PPA Report (R23)

- **Baseline Run**: `r17_top_2p5ns_lec_friendly_cg` (with clock gating) vs `r17_top_2p5ns_lec_friendly_base` (fair no-clock-gating control)
- **Frozen RTL**: `7bad77d1` (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, `SPAD_WORDS_PER_BANK=32768`, 16×16 INT8 Matrix)
- **Target Clock**: `400 MHz` (`2.5 ns`), 28nm MVT, pre-layout (ideal clock, zero wire load)
- **Tools**: Design Compiler `V-2023.12-SP1` (`area_hier.rpt`), PrimeTime `V-2023.12-SP2` (`pt_cluster_ppa.tcl` + PrimePower `power_hier.rpt` with real SAIF + `saif_map=1`)

---

## 1. Hierarchical Area, Register, ICG & Timing Summary (`r17` CG vs Base)

> Note: `area_hier.rpt` reports `Total` inclusive of sub-blocks, while `Comb` and `Seq` columns at parent levels exclude child sub-blocks; `pt_cluster_ppa.tcl` queries all leaf cells (`LeafCells`), non-ICG sequential registers (`SeqRegs`), and ICG cells (`ICGs`) recursively within each hierarchy.

| Module | Hierarchy | Leaf Cells (`r17` CG) | Seq Regs (`r17` CG) | ICG Count (`r17` CG) | `r17` CG Total Area ($\mu\text{m}^2$) | `r17` Base Total Area ($\mu\text{m}^2$) | Area Delta (CG − Base) | Setup WNS `SSM40` (ns) | Setup WNS `FF125` (ns) | Hold WNS `SSM40` (ns) | Hold WNS `FF125` (ns) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Full NPU** | `ai_accel_top` | 418,060 | 13,715 | 2,085 | 1,736,380.8 | 1,783,566.0 | -47,185.2 (-2.6%) | +0.2475 (0 viol) | +0.4825 (0 viol) | -0.0340 | -0.0339 |
| **Compute Cluster** | `compute_cluster_u` | 352,973 | 11,033 | 1,382 | 372,871.2 | 401,062.8 | -28,191.6 (-7.0%) | +0.2475 (0 viol) | +1.0990 (0 viol) | -0.0340 | -0.0339 |
| **Matrix Core** | `compute_cluster_u/tensor_matrix_u` | 286,599 | 9,820 | 747 | 250,236.9 | 274,331.8 | -24,094.9 (-8.8%) | +0.2475 (0 viol) | +1.0990 (0 viol) | -0.0327 | -0.0085 |
| **Scalar INT8** | `compute_cluster_u/core_u` | 2,613 | 47 | 16 | 2,763.0 | 3,180.8 | -417.8 (-13.1%) | +0.7353 (0 viol) | +1.3383 (0 viol) | -0.0327 | +0.0054 (0 viol) |
| **Mixed Precision FPU** | `compute_cluster_u/mixed_precision_dot_core_u` | 3,559 | 180 | 19 | 3,100.7 | 3,406.4 | -305.7 (-9.0%) | +0.9644 (0 viol) | +1.3511 (0 viol) | -0.0327 | +0.0113 (0 viol) |
| **SFU** | `compute_cluster_u/tensor_sfu_u` | 44,919 | 670 | 186 | 98,991.7 | 101,601.2 | -2,609.5 (-2.6%) | +0.4042 (0 viol) | +1.2196 (0 viol) | -0.0340 | -0.0339 |
| **CNN** | `compute_cluster_u/conv_linebuffer_u` | 9,118 | 246 | 404 | 12,507.6 | 13,631.9 | -1,124.3 (-8.2%) | +0.6190 (0 viol) | +1.3040 (0 viol) | -0.0327 | +0.0013 (0 viol) |
| **KV Cache** | `compute_cluster_u/kv_cache_u` | 5,251 | 69 | 10 | 4,890.3 | 4,618.5 | +271.8 (+5.9%) | +0.6180 (0 viol) | +1.2996 (0 viol) | -0.0327 | -0.0004 |

Key architectural findings:
- **Zero Setup Violations**: All 8 hierarchies meet `400 MHz` (`2.5 ns`) with positive margin (`+0.2475 ns` to `+0.9644 ns` at `SSM40`, `+0.4825 ns` to `+1.3511 ns` at `FF125`). The chip-level critical path resides inside `tensor_matrix_u` (`+0.2475 ns` at `SSM40`).
- **Pre-CTS Hold**: Small negative hold values (`-0.0004 ns` to `-0.0340 ns`) are expected pre-layout artifacts under ideal clocks (`0` clock skew / zero wire load) and are deferred to APR CTS/hold fixing.
- **ICG Distribution & Area Savings**: Clock gating eliminates mux-feedback hold logic on idle registers, reducing `compute_cluster_u` area by `-28,191.6 um^2` (`-7.0%`) and `tensor_matrix_u` by `-24,094.9 um^2` (`-8.8%`).

---

## 2. Hierarchical Workload Power (`decode` vs `qdma`, CG vs Base)

### 2.1 `decode` Workload (`1,144,336` cycles, INT4 decode stream)

| Module | `TT25` Int (mW) | `TT25` Sw (mW) | `TT25` Leak (mW) | `TT25` CG Total (mW) | `TT25` Share | `TT25` Base Total (mW) | `TT25` CG Reduction | `FF125` CG Total (mW) | `FF125` Base Total (mW) | `FF125` CG Reduction |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Full NPU** | 41.300 | 5.030 | 3.200 | **49.500** | 100.0% | 156.000 | **-68.3%** | **333.000** | 523.000 | **-36.3%** |
| **Compute Cluster** | 16.800 | 4.410 | 0.756 | **22.000** | 44.4% | 87.600 | **-74.9%** | **104.000** | 222.000 | **-53.2%** |
| **Matrix Core** | 15.800 | 4.400 | 0.510 | **20.800** | 41.9% | 71.400 | **-70.9%** | **80.600** | 171.000 | **-52.9%** |
| **Scalar INT8** | 0.024 | 0.000 | 0.007 | **0.031** | 0.1% | 0.894 | **-96.6%** | **0.676** | 2.280 | **-70.4%** |
| **Mixed Precision FPU** | 0.040 | 0.002 | 0.007 | **0.048** | 0.1% | 0.747 | **-93.5%** | **0.757** | 2.050 | **-63.1%** |
| **SFU** | 0.514 | 0.003 | 0.184 | **0.701** | 1.4% | 9.570 | **-92.7%** | **17.000** | 33.100 | **-48.6%** |
| **CNN** | 0.369 | 0.001 | 0.039 | **0.409** | 0.8% | 4.460 | **-90.8%** | **4.310** | 11.300 | **-61.9%** |
| **KV Cache** | 0.020 | 0.001 | 0.008 | **0.029** | 0.1% | 0.506 | **-94.3%** | **0.871** | 1.720 | **-49.4%** |

### 2.2 `qdma` Workload (`79,749` cycles, DMA/SFU-dominated transfer + elementwise)

| Module | `TT25` Int (mW) | `TT25` Sw (mW) | `TT25` Leak (mW) | `TT25` CG Total (mW) | `TT25` Share | `TT25` Base Total (mW) | `TT25` CG Reduction | `FF125` CG Total (mW) | `FF125` Base Total (mW) | `FF125` CG Reduction |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| **Full NPU** | 14.800 | 1.020 | 3.180 | **19.000** | 100.0% | 136.000 | **-86.0%** | **288.000** | 496.000 | **-41.9%** |
| **Compute Cluster** | 3.910 | 0.757 | 0.735 | **5.400** | 28.4% | 81.300 | **-93.4%** | **76.800** | 212.000 | **-63.8%** |
| **Matrix Core** | 1.330 | 0.085 | 0.487 | **1.910** | 10.0% | 63.800 | **-97.0%** | **49.600** | 160.000 | **-69.0%** |
| **Scalar INT8** | 0.024 | 0.000 | 0.007 | **0.031** | 0.2% | 0.894 | **-96.6%** | **0.674** | 2.280 | **-70.4%** |
| **Mixed Precision FPU** | 0.040 | 0.002 | 0.007 | **0.048** | 0.3% | 0.747 | **-93.5%** | **0.756** | 2.050 | **-63.1%** |
| **SFU** | 2.120 | 0.661 | 0.186 | **2.970** | 15.6% | 10.900 | **-72.8%** | **20.500** | 34.800 | **-41.1%** |
| **CNN** | 0.369 | 0.001 | 0.039 | **0.409** | 2.1% | 4.460 | **-90.8%** | **4.310** | 11.300 | **-61.9%** |
| **KV Cache** | 0.020 | 0.001 | 0.008 | **0.029** | 0.2% | 0.506 | **-94.2%** | **0.873** | 1.720 | **-49.2%** |

### 2.3 Engineering Takeaways

1. **Compute Cluster Dominates Active Compute, Idle Engines Collapse to Micro-Watt Dynamic Power**: In `decode` (`TT25`), `compute_cluster_u` accounts for `44.4%` (`22.000 mW`) of total chip power, dominated by `tensor_matrix_u` (`20.800 mW`, `41.9%`), while idle engines (`Scalar INT8`, `Mixed Precision FPU`, `KV Cache`, `CNN`, `SFU`) drop by `-90.8%` to `-96.6%` under clock gating.
2. **Matrix Core Dynamic Power Collapses During `qdma`**: When `tensor_matrix_u` is idle during `qdma` (`TT25`), its power drops from `63.800 mW` (Base) to `1.910 mW` (CG, **-97.0%**).
3. **High-Temp Leakage (`FF125`)**: At `FF125`, static leakage (`266 mW` top, `48.7 mW` in `tensor_matrix_u`) becomes the largest component, indicating that power gating / retention sleep for `tensor_matrix_u` and SRAM macros is the natural next-stage low-power lever if ultra-low standby power is targeted.

## 3. Reproducible Extraction Commands

```sh
python3 asic/power/extract_cluster_ppa.py
# PrimeTime SSM40 & FF125 timing/ICG extraction:
# asic/sta/pt_cluster_ppa.tcl -> asic/out/r17_top_2p5ns_lec_friendly_cg/reports/cluster_ppa_{SSM40,FF125}.rpt
```
