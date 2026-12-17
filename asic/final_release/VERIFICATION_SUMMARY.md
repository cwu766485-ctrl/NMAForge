# NMAForge V1.9 — Unified 8-Domain Verification Summary

**Release**: **NMAForge V1.9 — Pre-layout ASIC Functional Verification Release**

> **Baseline Provenance Note**: All Full-NPU ASIC synthesis, 5-corner STA, Formality LEC, PrimePower, and V1.9 RTL-vs-GLS differential evidence anchor strictly to frozen RTL commit `7bad77d101bf7df361c6ca6e7816c87b56a0c4c2` (SHA256 `dc492e3c...`, `r17_top_2p5ns_lec_friendly_cg`, `ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`). Branch HEAD (`ce1b7af7`) contains a 5-file `rtl/` delta (`63e446eb...`) verified by UVM/smoke regressions; Full-NPU vs Module-level results are strictly separated below.

---

## 1. Full-NPU Evidence (`ai_accel_top`)

| Domain | Source Commit / Run | Tool & Config | Measured Result | Status |
|---|---|---|---|---|
| **RTL & Top Smoke** | `ce1b7af7` (`asic_product`) | VCS `V-2023.12-SP1` (`ENABLE_CNM=0`, 512 KiB) | `ai_profile_asic_check` PASS (`AI_NO_CNM_PASS cap2=0x7ff vdot=ERR_OP gemv=ERR_OP`) | **PASS** |
| **Top-Level UVM Coverage** | V1.7 (`ac761b9a`, 512 KiB) | VCS UVM `uvm_p2_dut_cov_regress` (24 runs) | 24/24 functional PASS, 25/25 groups hit (94.02%), DUT line/cond/FSM/branch `78.36/69.89/37.54/73.42%` (**coverage not closed**) | **PARTIAL** |
| **Lint / CDC / RDC** | V1.7.1 (`59144409`, `SPAD_WORDS_PER_BANK=256` model) | SpyGlass `V-2023.12-SP1` (`a8_static.prj`) | `lint_rtl`: 0 Error, 0 Reported Warning (40 waived); `cdc_verify_struct`: 0 Error/Warn; `rdc_verify_struct`: 0 Error/Warn (`report_all_reset_cross no`) | **PASS (Pre-layout)** |
| **Synthesis (R17)** | `7bad77d1` (`r17_top_2p5ns_lec_friendly_cg`) | DC `V-2023.12-SP1` (`2.1 ns`, `SSM40`, `MVT`, `-no_autoungroup -no_boundary_optimization`) | `1,736,380.8 um^2` (Macro `1,321,077.2 um^2` / 38 macros), `583,392` leaf cells, `2,085` ICGs (`99.09%`), DC WNS `0.000 ns` | **PASS** |
| **5-Corner STA (R19)** | `7bad77d1` (`r17` @ `2.5 ns` / 400 MHz) | PrimeTime `V-2023.12-SP2` (`SS125/SSM40/TT25/FFM40/FF125`, `1.0x`/`1.1x`) | `0` Setup/Recovery/MPW/MaxTrans/MaxCap/Unconstrained viols (`SSM40 +0.482 ns` 1.0x, `+0.445 ns` 1.1x); `2,085/2,085` ICG `EN` Met. Pre-CTS hold (`-0.008` to `-0.034 ns`) & `CDN` removal (`-0.019 ns`) open for APR | **PASS (Setup) / DEFERRED (Hold/CTS)** |
| **Formality LEC (R18/R22)** | `7bad77d1` (`r17` vs RTL) | Formality `V-2023.12-SP3` (`8,054` SVF accepted, `0` unprocessed) | **95/96** subdesigns + **Full Top** `SUCCEEDED`; `ai_tensor_matrix_core_0` `0` Failing / `0` Aborted (`28,348P / 432U`, `98%`) | **PARTIAL (432U)** |
| **PrimePower (R20)** | `7bad77d1` (`r17` CG vs Base, `saif_map=1`) | PrimePower `V-2023.12-SP2` (`decode` 1.14M cyc, `qdma` 79.7K cyc) | `decode` TT25: `49.54 mW` vs `156.09 mW` (**-68.3%**); `qdma` TT25: `19.03 mW` vs `136.14 mW` (**-86.0%**) | **PASS (Pre-layout)** |
| **Full-NPU DFT Audit (R25)** | `7bad77d1` (`r17` functional netlist) | DC `dft_drc` | `4,208` violations (38 SRAM black-box `TEST-451` + `2,085` unconnected ICG `TE` `TEST-130` + reset/clk `TIM-134`) | **OPEN / DEFERRED** |
| **Functional GLS without SDF Annotation (V1.9)** | `r17` vs `7bad77d1` RTL | VCS `V-2023.12-SP1` (`+nospecify +notimingchecks +define+UNIT_DELAY`, LVT shim) | **300/300 PASS** (`1,380` txns), **300/300 RTL-vs-GLS diff `0` mismatches**, `0` X/Z/AXI/ICG glitches, **7/7** Checker Self-Test PASS | **PASS (No-SDF)** |

---

## 2. Module-Level & Subsystem Evidence (Strictly Separated from Full NPU)

| Scope | Source Commit | Tool & Config | Measured Result |
|---|---|---|---|
| **Compute Cluster UVM (`asic_product`)** | `ce1b7af7` | VCS UVM (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`) | `8/8` profile tests PASS (`ccl_smoke`..`ccl_v181_edge`), 0 UVM errors |
| **Compute Cluster UVM (`feature_full`)** | `ce1b7af7` | VCS UVM (`ENABLE_CNM=1`, `ENABLE_MATRIX_B_CACHE=1`) | `8/8` profile tests PASS, 0 UVM errors |
| **Compute Cluster UVM (V1.7.2 Baseline)** | `ab25e730` | VCS UVM (`regress`, 112 runs) | `112/112` PASS; 4/4 functional covergroups `100%`; DUT line/cond/toggle/FSM/branch `90.47/86.29/84.68/87.62/89.69%` |
| **DMA Block UVM (`32-beat`)** | `ce1b7af7` | VCS UVM (`DMA_MAX_BURST_BEATS=32`) | `11/11` PASS (`DMA_32BEAT_PASS`: 32-beat `ARLEN/AWLEN=31`, 4-KiB split, backpressure) |
| **Control Block UVM** | V1.7 (`ac761b9a`) | VCS UVM | `9/9` PASS |
| **Module-Level DFT & ATPG (`ai_int8_compute_core`)** | `7bad77d1` (`r25_dft_trial`) | DC `-scan` + TestMAX `V-2023.12-SP5` (`400 MHz`) | `588` scan flops, `14/14` ICG `TE` connected to `test_se`, `0` post-DFT DRC viols, **`99.19%`** stuck-at ATPG (`31,540` faults, `541` patterns) |
