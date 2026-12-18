# NMAForge Front-End Engineering Brief (V1.8 Closure)

## 1. Architecture & Dual-Profile Configuration

- **Design**: Synthesizable AXI4-Lite (control/MMIO) + AXI4 128-bit DMA + 512 KiB 4-bank Scratchpad (`16` subbanks × `32768` words) + 6-engine Compute Cluster (`Scalar INT8`, `Mixed Precision FPU`, `Matrix 16×16 INT8`, `SFU`, `3×3 Conv Linebuffer`, `KV Cache`) + optional `CNM` bank-local engines (`ai_accel_top`).
- **Dual-Profile Single Source of Truth (`config/`)**:
  - **Profile A (`asic_product`)**: `ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, `SPAD_WORDS_PER_BANK=32768`, `clock_gating=1` — matches the frozen 28nm 400 MHz ASIC signoff netlist (`r17_top_2p5ns_lec_friendly_cg`).
  - **Profile B (`feature_full`)**: `ENABLE_CNM=1`, `ENABLE_MATRIX_B_CACHE=1`, `DMA_MAX_BURST_BEATS=16`, `SPAD_WORDS_PER_BANK=32768` — full architectural feature set without breaking `rtl/` default parameters.

---

## 2. Verification Closure (UVM + Mutation + GLS)

- **Compute Cluster UVM (`dv/subsystem/compute_cluster/`)**:
  - 3-level Stimulus Integrity (`Command` → `Memory Preload CRC32` → `SPAD Wire Transaction` cross-check) + Cycle-accurate Scoreboard + SVA Protocol Assertions.
  - **Profile A (`asic_product`)**: `8 / 8` UVM tests PASS (`ccl_smoke_test`, `ccl_random_test`, `ccl_opcode_test`, `ccl_mixed_test`, `ccl_config_test`, `ccl_boundary2_test`, `ccl_same_done_test`, `ccl_v181_edge_test`).
  - **Profile B (`feature_full`)**: `8 / 8` UVM tests PASS.
- **DMA Block UVM (`dv/block/dma/`)**:
  - Default `MAX_BURST_BEATS=2` smoke PASS (backward compatibility), plus `11 / 11` 32-beat UVM regression PASS (`DMA_32BEAT_PASS`: `ARLEN/AWLEN=31`, 4-KiB boundary split, backpressure).
- **Gate-Level Simulation (`r17_top_2p5ns_lec_friendly_cg`, R24)**:
  - Pure port-level VCS GLS (`400 MHz` / `2.5 ns`) PASS (`GLS_PASS`): MMIO `REG_VERSION`/`REG_CAP2=0x7ff`, SPAD R/W, DMA load/store, Scalar VDOT, 200-cycle ICG sleep/wakeup, 4×4 Matrix GEMM (`0x30`, `GLS_MATRIX_4X4_PASS`), and mid-run hard-reset recovery (`GLS_RESET_RECOVERY_PASS`).

---

## 3. Synthesis, 5-Corner STA & Compute Cluster PPA (28nm, 400 MHz)

- **LEC-Friendly Synthesis (`r17` CG vs fair `r17` Base)**:
  - Compiled without `-retime` using `-no_autoungroup -no_boundary_optimization` (`DC V-2023.12-SP1`, `2.1 ns` synth target, `SSM40`, MVT).
  - `r17` CG: `1,736,380.8 um^2` total area (`583,392` DC leaf cells, `2,085` ICGs covering `99.09%` flops) vs Base `1,783,566.0 um^2` (`-2.6%` area reduction from eliminating mux-feedback hold logic).
- **5-Corner STA (`PT V-2023.12-SP2`, `2.5 ns` / `400 MHz`, `1.0x` & `1.1x` derate)**:
  - `0` Setup / Out-Setup / Recovery / Min-Period / Min-Pulse-Width / Max-Trans / Max-Cap / Unconstrained violations across `SS125`, `SSM40`, `TT25`, `FFM40`, `FF125`.
  - Worst setup slack at `SSM40`: `+0.2475 ns` (`tensor_matrix_u` critical path); all 6 compute engines meet `400 MHz` with positive margin (`+0.2475 ns` to `+0.9644 ns`).
  - Pre-CTS ideal-clock hold (`-0.008` to `-0.034 ns`) and async reset `CDN` removal (`-0.019 ns` at `SS125`) tracked for APR CTS closure.
- **Real-SAIF PrimePower (`saif_map=1`, `83.96%` direct + `16.04%` propagated seq annotation, `0.00%` default)**:
  - **`decode` (`1,144,336` cycles, `TT25`)**: `49.540 mW` (`141.726 uJ`) vs Base `156.087 mW` (**`-68.3%` total / `-69.7%` dynamic**).
  - **`qdma` (`79,749` cycles, `TT25`)**: `19.025 mW` (`3.793 uJ`) vs Base `136.136 mW` (**`-86.0%` total / `-88.1%` dynamic**).
  - Idle compute engines drop by `-90.8%` to `-97.0%` under ICG gating; at `FF125`, static leakage (`266 mW` top) dominates, motivating power gating / retention sleep for future ultra-low-standby derivatives.

---

## 4. Formal LEC & DFT Readiness

- **Hierarchical Formality LEC (`V-2023.12-SP3`)**:
  - `100%` SVF processed (`8,054` Accepted / `13` Rejected / `0` Unsupported / `0` Unprocessed), `95,953` compare points matched by name, `0` unmatched primary/blackbox ports.
  - **`95 / 96` subdesigns + Full Top `ai_accel_top` = `Verification SUCCEEDED`** (`0` failing / `0` aborted). `ai_tensor_matrix_core_0` closed `0` failing / `0` aborted (`28,348P / 432U`, `98%`), with deep ICG-gated register arrays cross-verified by gate-level Matrix 4×4 GLS.
- **Simplified DFT & TestMAX ATPG (R25)**:
  - `r17` baseline `dft_drc` identified `4,208` items (SRAM black-box + `2,085` functional ICG `TE` tie-offs).
  - `ai_int8_compute_core` scan trial (`-gate_clock -scan`): `588` scan flops in `1` chain, `14/14` ICG `TE` pins connected to `test_se`, `0` post-DFT DRC violations, and **`99.19%` stuck-at test coverage** (`31,540` faults / `541` patterns in Synopsys TestMAX).

---

## 5. High-Frequency Interview Talking Points

1. **Why disable `-retime`, `-autoungroup`, and `-boundary_optimization` in `r17`?**
   In `r15` (compiled with `-retime`), Formality hit SVF datapath/retimed-register bottlenecks (`81%` SVF hang / `2,901` failing under blackbox). Removing `-retime` and preserving hierarchy (`-no_autoungroup -no_boundary_optimization`) enabled `100%` SVF processing (`0` failing across all `96` blocks + Full Top) while still closing `400 MHz` with `+0.2475 ns` setup margin.
2. **Why did ICG reduce BOTH power AND area (`-2.6%` top, `-7.0%` cluster)?**
   Without ICG, DC synthesizes explicit mux-feedback loops (`Q -> mux -> D`) around every enable-gated flip-flop. Replacing multi-bit mux loops with shared ICG latches removes combinational mux area while cutting `clock_network` dynamic power by `~88–97%` on idle engines.
3. **What is the difference between functional `sta_audit` (`2,085` `TE` untested) and DFT-ready scan (`r25_dft_trial`)?**
   In functional synthesis, `test_mode` / `TE` is tied low, so PrimeTime reports `TE` checks as `constant_disabled` (`untested`). Connecting `test_se` to ICG `TE` during scan insertion (`r25_dft_trial`) makes `98.81%+` of gated flops shiftable and achieves `99.19%` stuck-at ATPG coverage with `0` DRC violations.
