# NMAForge V1.10 Verification Coverage Report

- **Baseline**: V1.10 (`7bad77d1`, RTL SHA256 `dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`)
- **Profile**: `asic_product` (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, `SPAD_WORDS_PER_BANK=32768`)

---

## 1. Code Coverage & Functional Coverage Summary

Each scope below is reported with its exact RTL commit, run count, and tool (`VCS V-2023.12-SP1` / `URG`).

### 1.1 Subsystem & Block UVM Coverage (Primary Closure Evidence)

| Scope | RTL Commit | Runs | Functional Covergroups | Line | Cond | Toggle | FSM | Branch | Source / Notes |
|---|---|---:|---|---:|---:|---:|---:|---:|---|
| **Compute Cluster UVM (`int8`)** | `7bad77d1` (`nmaforge-v1.9-ccl-cov`) | 128 | **4/4 (100%)** (`ccl_cg`, `ccl_err_cg`, `ccl_lat_cg`, `ccl_cross_cg`) | **99.40%** (after 165 reviewed unreachables) | **91.13%** (Matrix `93.09%` after 58 reviewed unreachables) | — | — | **94.26%** | `ccl_line_gaps.py` & `ccl_cond_gaps.py` classified all gaps |
| **Compute Cluster UVM (V1.7.2)** | `ab25e730` | 112 | **4/4 (100%)** | 90.47% | 86.29% | 84.68% | 87.62% | 89.69% | [PRODUCT_BASELINE.md](../PRODUCT_BASELINE.md) |
| **Compute Cluster UVM (`asic_product`)** | `7bad77d1` (V1.10) | 8 | Profile regression | — | — | — | — | — | **8/8 PASS** (`ccl_smoke`..`ccl_v181_edge`) |
| **Command Processor UVM** | `2f991dd` (200-seed) | 200 | `cp_cg` **63/63 vars + 34/34 crosses (100%)** | 100.00% | 94.05% | 13.21% | 100.00% | 100.00% | [A10_DV_RTM.md](A10_DV_RTM.md) |
| **DMA Block UVM (`32-beat`)** | `7bad77d1` (V1.10) | 11 | `DMA_32BEAT_PASS` (`ARLEN/AWLEN=31`, 4-KiB split) | — | — | — | — | — | **11/11 PASS** (+ `19/19` default + `output_gate1`) |
| **Control Block UVM** | `7bad77d1` (V1.10) | 9 | AXI-Lite RAL, AW/W split, IRQ, SLVERR | — | — | — | — | — | **9/9 PASS** |

### 1.2 Top-Level UVM Coverage (`ai_accel_top`, Historical V1.7 Record — Open `R02`)

| Scope | RTL Commit | Runs | Functional Groups | Line | Cond | Toggle | FSM | Branch | Status |
|---|---|---:|---|---:|---:|---:|---:|---:|---|
| **Top-Level UVM (`uvm_p2_dut_cov_regress`)** | V1.7 (`ac761b9a`) | 24 | **25/25 hit**, 17/25 at 100%, score **94.02%** | 78.36% | 69.89% | 68.88% | **37.54%** | 73.42% | **NOT CLOSED (`R02`)** |
| **Top-Level Cluster UVM (`uvm_compute_cluster_regress`)** | V1.7 (`ac761b9a`) | 3 | `focused_compute_cg_applicable = 80.0%` (gate failed) | — | — | — | — | — | **OPEN (`R02`)** |

### 1.3 Functional GLS Coverage Counters (`r17` vs `7bad77d1` RTL)

- **300/300** Gate1–Gate5 runs PASS (`1,380` transactions, `0` RTL-vs-GLS mismatches):
  - `6` enabled compute engines exercised (`ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`)
  - `7` ICG probes active (`0` glitches, `0` `EN` X/Z)
  - `22` trace opcodes exercised

---

## 2. Coverage Hole Classification

Uncovered items across the repository fall into three explicit categories:

1. **Config-Disabled / Out-of-Profile Logic**:
   - `ai_banked_cnm_core` / `ai_bank_local_controller` (`ENABLE_CNM=0` in `asic_product`; separately verified under `feature_full` `8/8` PASS).
   - Matrix B-tile reuse cache (`ENABLE_MATRIX_B_CACHE=0` in `asic_product`; verified under `feature_full`).
   - Dual-clock experimental CDC files (`ai_accel_dual_clock_*`, not instantiated in `ai_accel_top`).
2. **Structurally Unreachable / Formally Waived**:
   - `dut_cov_waivers.el`: 3 Matrix FSM exclusions backed by pre-V1.7 VC Formal proofs.
   - `ai_compute_cluster_coverage.svh`: `cpl_read` (`ignore_bins completion_read_response_not_applicable = {1}` because `ai_completion_writer` only emits SPAD writes).
   - CCL UVM (`int7`/`int8` on `7bad77d1`): 165 unreachable lines (classified by `ccl_line_gaps.py`) and 58 unreachable Matrix condition rows (classified by `ccl_cond_gaps.py`).
3. **Open / Deferred Reachable Holes (`R02`)**:
   - Top-level UVM DUT FSM (`37.54%`), reset phase (`59.52%`), P1 fault recovery (`74.83%`), and the 19 timing-dependent Matrix lines in standalone CCL UVM.

---

## 3. Final Disposition on V1.7 `uvm_compute_cluster_regress` Coverage Gate (`R02`)

- **Observed Failure**: In V1.7 (`ac761b9a`), `make -C dv/uvm/sim uvm_compute_cluster_regress` passed all functional, memory-scoreboard, and SVA checks, but failed its Makefile coverage gate at `focused_compute_cg_applicable=80.0%` because two bins never hit in that top-level sequence:
  1. `cp_matrix_banked_fault_cancel` (`parity_response_cancels_held_unaccepted_read`): requires a SPAD parity error response to arrive on the exact cycle a held unaccepted Matrix banked read is stalled by the arbiter.
  2. `cp_cplq_full` (`full_completion_queue`): requires filling the completion queue during that specific cluster sequence.
- **Subsystem Mitigation**: Both behaviors are thoroughly exercised at their owning verification layers — Matrix banked parity & fault-cancel in standalone CCL UVM (`TP07`, `TP35`, `TP40`), and CPLQ full backpressure in Command Processor block UVM (`cp_cg` 100%).
- **Honest V1.10 Conclusion**: Top-level UVM coverage closure is **NOT** silently waived or marked PASS. It remains explicitly registered as **`R02` (OPEN / DEFERRED)** in [WAIVER_REGISTER.md](WAIVER_REGISTER.md) and is non-blocking for this pre-layout ASIC front-end release.

---

## 4. Checker Integrity & Mutation Qualification

| Qualification Campaign | Scope | Result |
|---|---|---|
| **GLS Error-Injection Self-Test (`checker_selftest.py`)** | `EI01`–`EI07` (scoreboard corruption, RTL trace tamper, X/Z inject, AXI stall drop, ICG glitch, netlist SHA tamper, missing LVT model) | **7 / 7 PASS** |
| **Top-Level UVM Monitor Mutation (`uvm_compute_cluster_mutation`)** | 28 passive-monitor mutations across address, data, owner, wstrb, completion, lifecycle | **28 / 28 PASS** |
| **CCL UVM Self-Check & Stimulus Mutation** | `ccl_selfcheck_test` (1-bit response flip) + `ccl_stimulus_mutation_test` | **PASS** |
