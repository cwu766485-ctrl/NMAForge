# NMAForge V1.10 Requirement Traceability Matrix

- **Baseline**: V1.10 (`7bad77d1`, RTL SHA256 `dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`)
- **Profile**: `asic_product` (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, `SPAD_WORDS_PER_BANK=32768`)

This matrix traces **Specification → Requirement → Feature → Testpoint → Test/Sequence → Checker/SVA/Formal → Evidence & Status** across all subsystems.

---

## 1. Control & AXI4-Lite Register Subsystem

| Req ID | Feature | Testpoint | Test / Sequence | Checker / SVA / Formal | V1.10 Status & Evidence |
|---|---|---|---|---|---|
| `REQ-CTRL-001` | AXI4-Lite 5-channel protocol & AW/W split handling | Valid/ready handshakes, AW-before-W, W-before-AW, same-cycle AW/W, SLVERR on invalid addr | `dv/block/control` (`9/9` tests), `tb_ai_accel_smoke` | `ai_axil_control_sva.sv`, `control_scoreboard` | **PASS** (V1.10 `7bad77d1` Control UVM `9/9`) |
| `REQ-CTRL-002` | Register Abstraction Layer (RAL) & reset values | `REG_VERSION=0x1000_000a`, `REG_ABI_INFO`, `SPAD_INFO=0x80000`, `CAP2=0x7ff` (`CNM=0`) | `control_ral_access_test`, `ai_ral_sanity_test`, `ai_profile_asic_check`, GLS Gate1 | UVM RAL hw_reset/bit_bash, `check_models`/GLS scoreboard | **PASS** (V1.10 Control UVM + `ai_profile_asic_check` + GLS 300/300) |
| `REQ-CTRL-003` | Sticky IRQ & W1C clear semantics | Completion/error IRQ assertion and write-1-to-clear | `control_irq_*`, `ai_p1_system_stress_test` | `control_scoreboard`, top scoreboard | **PASS** (V1.10 Control UVM `9/9`, Top UVM) |
| `REQ-CTRL-004` | 4-region SPAD protection (`BASE`/`LIMIT`/`PERM`) | Host/compute/DMA/line read/write allow & deny, region boundary | `ai_smoke`, `ai_run`, `ccl_prot_test` (`TP06`), `ccl_boundary_test` (`TP20`) | Protection ledger & error-code check (`ERR_PROTECTION` / `SLVERR`) | **PASS** (V1.10 `ai_smoke` + `ai_run` + CCL `asic_product`) |

---

## 2. Command/Completion Queues & Parallel Dispatcher

| Req ID | Feature | Testpoint | Test / Sequence | Checker / SVA / Formal | V1.10 Status & Evidence |
|---|---|---|---|---|---|
| `REQ-Q-001` | CMDQ/CPLQ pointer ownership & ring wrap | `CMDQ_TAIL` append while busy, `CMDQ_HEAD`/`CPLQ_TAIL` HW update | `dv/block/command_processor` (200-seed), `ai_v181_arb_dma_ccl_e2e_test` | `cp_scoreboard`, `ai_parallel_compute_dispatcher` SVA | **PASS** (CP 200-seed + Top Smoke/E2E) |
| `REQ-Q-002` | Atomic 4-word completion publishing | All 4 completion words written before `CPLQ_TAIL` advances | `ai_compute_cluster_e2e_test`, `ai_smoke`, GLS Gate1–5 | `ai_completion_writer` protocol check & `CLUSTER_TASK_LIFECYCLE` | **PASS** (Top Smoke + GLS 300/300) |
| `REQ-Q-003` | Multi-engine parallel dispatch & ordered retirement | Up to 6 compute engines + engine 7 (`0x60` DMA) active; CMDQ-order retirement | `ai_v17_matrix_sfu_qdma_e2e_test`, `ai_v181_arb_dma_ccl_e2e_test`, `ai_run` | `ai_task_lifecycle_scoreboard` (`duplicate=0`, `unmatched=0`) | **PASS** (V1.10 `ai_run` + V1.9 GLS 300/300) |
| `REQ-Q-004` | Descriptor validation (`ERR_DESC`) & external fetch | Invalid opcode/version/dim/align/stride/flags; external DDR `axi_desc_fetch` | `ai_external_macro_ddr_e2e_test`, `ai_smoke`, `ccl_config_test` (`TP21`) | `MACRO_AXI_DESC_FETCH_PASS`, `ERR_DESC` zero-write check | **PASS** (V1.10 `ai_smoke`, CCL `asic_product`) |
| `REQ-Q-005` | CPLQ full backpressure (`cp_cplq_full`) | Completion stall when CPLQ is full | `cp_cg` (CP block UVM), `uvm_compute_cluster_regress` | CP scoreboard vs Top `cluster_cg` | **PARTIAL (`R02`)** — closed in CP block UVM; unhit in V1.7 top-level `uvm_compute_cluster_regress` |

---

## 3. AXI4 128-Bit DMA (`ai_axi128_dma` & `ai_dma_queue_engine`)

| Req ID | Feature | Testpoint | Test / Sequence | Checker / SVA / Formal | V1.10 Status & Evidence |
|---|---|---|---|---|---|
| `REQ-DMA-001` | 32-beat AXI4 bursts (`asic_product`) | `ARLEN/AWLEN=31` (32 beats), 4-KiB boundary split, backpressure | `dma_32beat_burst_test` + `uvm_regress_32beat` (`11/11`) | `ai_axi128_dma_sva.sv`, `dma_scoreboard` | **PASS** (V1.10 `7bad77d1` DMA 32-beat `11/11`) |
| `REQ-DMA-002` | 4-outstanding tagged read & RID/BID OOO | Out-of-order R/B responses, 1D/2D/gather/narrow alignment | `dv/block/dma` `uvm_regress` (`19/19`) | `dma_scoreboard`, `ai_axi128_dma_sva.sv` | **PASS** (DMA UVM `19/19` + `11/11`) |
| `REQ-DMA-003` | Queued DMA (`0x60`) & INT4 expansion (`flags[1]`) | Super-block INT4→INT8 SPAD expansion, `qdma` & `decode` workloads | `decode` (290 desc), `qdma` (45 desc), `ai_v17_matrix_sfu_qdma_e2e_test` | Golden workload check + PrimePower SAIF traces | **PASS** (R21 + V1.9 GLS) |
| `REQ-DMA-004` | Abort & SPAD-fault drain | `abort` / `SLVERR` / `SPAD` error drains outstanding AXI reads/writes cleanly | `dma_abort_read_test`, `dma_abort_write_test`, `dma_spad_error_drain_test`, `output_gate1` | `output_gate1` scoreboard, `ai_axi128_dma_sva.sv` | **PASS** (DMA UVM) |

---

## 4. Scratchpad & Arbiter (`ai_spad_arbiter`, `ai_scratchpad`)

| Req ID | Feature | Testpoint | Test / Sequence | Checker / SVA / Formal | V1.10 Status & Evidence |
|---|---|---|---|---|---|
| `REQ-SPAD-001` | Sole scheduler admission & priority policy | Control-plane priority (desc/cpl) + data-plane round-robin | `ai_smoke`, `ai_run`, `ai_compute_cluster_e2e_test` | VC Formal (`14/14` proven pre-V1.7), `ap_single_response_owner` | **PASS** (V1.10 `ai_smoke`/`ai_run`; formal pre-V1.7) |
| `REQ-SPAD-002` | Registered 2-cycle read & parity/protection | Host/scheduler conflict, per-word parity, 2-cycle latency | `asic/syn/tb/run_spad_checks.sh` (3 seeds × 400k cyc + 20 shadow + foundry macro) | `SPAD_ASIC_UNIT_PASS`, `SPAD_ASIC_SHADOW_PASS` | **PASS** (R21) |

---

## 5. Compute Cluster (`ai_accel_compute_cluster` — 6 Active Engines)

| Req ID | Feature | Testpoint | Test / Sequence | Checker / SVA / Formal | V1.10 Status & Evidence |
|---|---|---|---|---|---|
| `REQ-CL-001` | Engine launch, decode, `CNM=0` `ERR_OP` | All 26 opcodes + `0x20`/`0x21` returning `ERR_OP` under `ENABLE_CNM=0` | `ccl_smoke_test`, `ccl_opcode_test`, `ai_profile_asic_check` | `ccl_scoreboard`, `AI_NO_CNM_PASS` | **PASS** (V1.10 `7bad77d1` CCL `8/8` + `ai_profile_asic_check`) |
| `REQ-CL-002` | Launch field latching & SPAD request stability | Field scrambling post-launch (`TP13`), stalled valid/payload stability (`TP04`) | `ccl_opcode_test`, `ccl_stress_test`, `ccl_kv_append_test` | `ccl_launch_if` SVA (`g_word_stable`, `a_banked_stable`), `ccl_stimulus_checker` | **PASS** (V1.10 CCL `asic_product` `8/8`) |
| `REQ-CL-003` | Protection, parity, abort, watchdog & error prefix | Fault-to-idle write guard, contiguous prefix (`TP06`–`TP10`, `TP15`, `TP16`) | `ccl_mixed_test`, `ccl_err_sweep_test` (`TP32`), `ccl_v181_edge_test` | `ccl_scoreboard` (write ledger, `late_writes=0`, `early_done=0`, `prefix`) | **PASS** (V1.10 CCL `asic_product` `8/8` + V1.9 `int8` `128/128`) |
| `REQ-CL-004` | Same-cycle priority & first-error preservation (`O2`) | `abort` × `watchdog` × `protection` × `parity` sweep (`TP28`, `TP35`, `TP40`) | `ccl_prio_test`, `ccl_prio2_test`, `ccl_mx_cov_test` | `tb_ccl_top` priority monitor (`CCL_PRIO_SUMMARY errors=0`) | **PASS** (V1.9 `int8` on `7bad77d1`) |
| `REQ-CL-005` | Exact `cycle_count` & stimulus integrity | `cycle_count == launch_to_done - 1` (`TP37`); 3-level stimulus CRC32 + mutation | All CCL tests + `ccl_stimulus_mutation_test` | `ccl_mem_integrity_checker`, `ccl_stimulus_checker` | **PASS** (V1.10 CCL `asic_product` `8/8`) |
| `REQ-CL-006` | Matrix banked fault-cancel (`matrix_banked_fault_cancel`) | Parity response cancelling held unaccepted Matrix banked read | CCL `TP07`/`TP35`/`TP40` vs Top `uvm_compute_cluster_regress` | `ccl_scoreboard` vs Top `cluster_cg` | **PARTIAL (`R02`)** — verified at CCL; unhit in V1.7 top-level test |

---

## 6. ASIC Front-End & Gate-Level Verification (`r17_top_2p5ns_lec_friendly_cg`)

| Req ID | Feature | Testpoint | Test / Sequence | Checker / SVA / Formal | V1.10 Status & Evidence |
|---|---|---|---|---|---|
| `REQ-ASIC-001` | 400 MHz (`2.5 ns`) 5-corner setup timing | `SS125/SSM40/TT25/FFM40/FF125` at `1.0x` & `1.1x` derate | `asic/run.sh sta r17_top_2p5ns_lec_friendly_cg` | PrimeTime `0` Setup/Recovery/MPW/MaxTrans/MaxCap viols | **PASS** (Hold `R03` & Reset Removal `R04` deferred to APR) |
| `REQ-ASIC-002` | ICG functional timing & power reduction | `2,085` ICGs `EN` setup/hold; `decode` & `qdma` SAIF power | `sta_audit` + `power` (`r17` CG vs Base) | `2,085/2,085` Met; `-68.3%` (`decode`) / `-86.0%` (`qdma`) | **PASS** (`TE` DFT check registered in `R05`) |
| `REQ-ASIC-003` | Formal RTL-to-Gate Equivalence (LEC) | `8,054` SVF, `96` subdesigns + Top `ai_accel_top` | `asic/run.sh lec` & `lec_hier` | `95/96` + Top `SUCCEEDED`; Matrix `28,348P/432U/0F/0A` | **PARTIAL (`R01` — 432U deferred)** |
| `REQ-ASIC-004` | Functional GLS without SDF + RTL Differential | 5 gates (`300` runs, `1,380` txns), `0` X/Z, `0` ICG glitches | `asic/gls/scripts/regression.py --profile full300 --compare-rtl` | `300/300` PASS, `0` diff mismatches, `7/7` Error Injection PASS | **PASS (No-SDF; `R06`/`R07` deferred)** |
| `REQ-ASIC-005` | DFT Scan & ATPG Readiness | Full-NPU `dft_drc` audit + `ai_int8_compute_core` scan/ATPG PoC | `asic/dft/run_dft_trial.sh` (`r25_dft_trial`) | `588` scan cells, `0` post-DFT DRC, `99.19%` stuck-at ATPG | **PoC PASS / Full-NPU DEFERRED (`R05`)** |
