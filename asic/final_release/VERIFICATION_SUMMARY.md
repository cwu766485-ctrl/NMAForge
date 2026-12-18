# NMAForge V1.10 — Unified 8-Domain Verification Summary

**Release**: **NMAForge V1.10 — ASIC Front-End Final Release** (`nmaforge-v1.10-frontend-final`)
**Unified RTL Baseline**: `7bad77d101bf7df361c6ca6e7816c87b56a0c4c2` (SHA256 `dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`)
**Profile**: `asic_product` (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, `SPAD_WORDS_PER_BANK=32768`, `400 MHz / 2.5 ns`, `28 nm MVT`)

> **Provenance Guarantee**: In V1.10, the 5-file RTL delta that existed in V1.9 HEAD was reconciled directly to `7bad77d1`, so the repository HEAD RTL, the frozen `r17_top_2p5ns_lec_friendly_cg` netlist, and the RTL-vs-GLS differential reference all share the exact same SHA256 (`dc492e3c...`). Full-NPU vs Module-level results remain strictly separated below.

---

## 1. Full-NPU Evidence (`ai_accel_top`)

| Domain | RTL / Run | Tool & Config | Measured Result | Status |
|---|---|---|---|---|
| **V1.10 Top Smoke & Profile Check** | `7bad77d1` (V1.10 HEAD) | VCS `V-2023.12-SP1` (`asic_product` & default) | `ai_smoke` PASS, `ai_profile_asic_check` `AI_NO_CNM_PASS cap2=0x7ff vdot=ERR_OP gemv=ERR_OP`, `ai_run` (20 cases, seed `12345`) PASS | **PASS** |
| **Top-Level UVM Coverage** | V1.7 (`ac761b9a`, 512 KiB) | VCS UVM `uvm_p2_dut_cov_regress` (24 runs) | 24/24 functional PASS, 25/25 groups hit (94.02%), DUT line/cond/FSM/branch `78.36/69.89/37.54/73.42%` | **OPEN (`R02`)** |
| **Lint / CDC / RDC** | V1.7.1 + `7bad77d1` SiLU waiver | SpyGlass `V-2023.12-SP1` (`a8_static.prj`, 256w SPAD) | `lint_rtl`: 0 Error, 0 unwaived Warn (41 waived); `cdc_verify_struct`: 0/0; `rdc_verify_struct`: 0/0 (`report_all_reset_cross no`) | **PASS (Pre-layout)** |
| **Synthesis (R17)** | `7bad77d1` (`r17_top_2p5ns_lec_friendly_cg`) | DC `V-2023.12-SP1` (`2.1 ns`, `SSM40`, `MVT`, `-no_autoungroup -no_boundary_optimization`) | `1,736,380.8 um^2` (Macro `1,321,077.2 um^2` / 38 SRAMs), `583,392` leaf cells, `2,085` ICGs (`99.09%`), DC WNS `0.000 ns` | **PASS** |
| **5-Corner STA (R19)** | `7bad77d1` (`r17` @ `2.5 ns` / 400 MHz) | PrimeTime `V-2023.12-SP2` (`SS125/SSM40/TT25/FFM40/FF125`, `1.0x`/`1.1x`) | `0` Setup/Recovery/MPW/MaxTrans/MaxCap/Unconstrained viols (`SSM40 +0.482 ns` 1.0x, `+0.445 ns` 1.1x); `2,085/2,085` ICG `EN` Met | **PASS (Setup) / DEFERRED (`R03`, `R04`)** |
| **Formality LEC (R18/R22)** | `7bad77d1` (`r17` vs RTL) | Formality `V-2023.12-SP3` (`8,054` SVF accepted, `0` unprocessed) | **95/96** subdesigns + **Full Top** `SUCCEEDED`; `ai_tensor_matrix_core_0` `28,348P / 432U / 0F / 0A` (`98%`) | **PARTIAL (`R01`)** |
| **PrimePower (R20)** | `7bad77d1` (`r17` CG vs Base, `saif_map=1`) | PrimePower `V-2023.12-SP2` (`decode` 1.14M cyc, `qdma` 79.7K cyc) | `decode` TT25: `49.540 mW` vs `156.087 mW` (**-68.3%**); `qdma` TT25: `19.025 mW` vs `136.136 mW` (**-86.0%**) | **PASS (Pre-layout)** |
| **Full-NPU DFT Audit (R25)** | `7bad77d1` (`r17` netlist) | DC `dft_drc` | `4,208` violations (38 SRAM `TEST-451` + `2,085` unconnected ICG `TE` `TEST-130` + `TIM-134`) | **DEFERRED (`R05`)** |
| **Functional GLS without SDF (V1.10)** | `r17` vs unified `HEAD` RTL (`7bad77d1`) | VCS `V-2023.12-SP1` (`+nospecify +notimingchecks +define+UNIT_DELAY`, LVT shim) | **300/300 PASS** (`1,380` txns, `51.29 s`), **300/300 RTL-vs-GLS diff `0` mismatches**, `0` X/Z/AXI/ICG glitches, **7/7** Checker Self-Test PASS | **PASS (No-SDF; `R06`, `R07` deferred)** |

---

## 2. Module-Level & Subsystem Evidence (Strictly Separated from Full NPU)

| Scope | RTL / Commit | Tool & Config | Measured Result |
|---|---|---|---|
| **Compute Cluster UVM (`asic_product`)** | `7bad77d1` (V1.10 HEAD) | VCS UVM (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`) | **`8/8` PASS** (`CCL_PROFILE_REGRESS_PASS`), 0 UVM warnings/errors/fatals |
| **Compute Cluster UVM (`feature_full`)** | `ce1b7af7` | VCS UVM (`ENABLE_CNM=1`, `ENABLE_MATRIX_B_CACHE=1`) | `8/8` PASS, 0 UVM errors |
| **Compute Cluster UVM (`int8` Cov Closure)** | `7bad77d1` (`nmaforge-v1.9-ccl-cov`) | VCS UVM (`regress`, 128 runs) | `128/128` PASS; 4/4 covergroups `100%`; Line `99.40%` (after 165 reviewed unreachables), Cond `91.13%`, Branch `94.26%` |
| **DMA Block UVM (`32-beat`)** | `7bad77d1` (V1.10 HEAD) | VCS UVM (`DMA_MAX_BURST_BEATS=32`) | **`11/11` PASS** (`DMA_32BEAT_REGRESS_PASS`: `ARLEN/AWLEN=31`, 4-KiB split, backpressure) |
| **Control Block UVM** | `7bad77d1` (V1.10 HEAD) | VCS UVM | **`9/9` PASS**, 0 UVM warnings/errors/fatals |
| **Module-Level DFT & ATPG (`ai_int8_compute_core`)** | `7bad77d1` (`r25_dft_trial`) | DC `-scan` + TestMAX `V-2023.12-SP5` (`400 MHz`) | `588` scan cells, `14/14` ICG `TE` connected to `test_se`, `0` post-DFT DRC, **`99.19%`** stuck-at ATPG (`31,540` faults, `541` patterns) |
