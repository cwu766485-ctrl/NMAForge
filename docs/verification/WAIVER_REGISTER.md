# NMAForge V1.10 Waiver & Release Risk Register

- **Baseline**: V1.10 (`7bad77d1`, RTL SHA256 `dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`)
- **Frozen Netlist**: `r17_top_2p5ns_lec_friendly_cg` (`400 MHz / 2.5 ns`, `28 nm MVT`, `asic_product`)

This register separates **(1) Active Technical Waivers** from **(2) Open / Deferred Release Items (`R01`–`R08`)**. Unclosed items are never marked `PASS`.

---

## 1. Active Technical Waivers

| Waiver ID | Scope / Tool | Condition / Rule | Justification & Enforcement |
|---|---|---|---|
| `W01_TFIPC` | Functional GLS (`vcs` compile) | `Warning-[TFIPC]` on DC-generated half/full-adders & unused module output ports | Compile-stage only; 0 mismatches across `300/300` RTL-vs-GLS runs (`1,380` txns). |
| `W02_SRAM_T0_WAKEUP` | Functional GLS (`vcs` sim) | Foundry SRAM behavioral `Invalid Wake Up Sequence` strictly at `t = 0.0` | Initial power-up before reset release (`38` macros × `300` runs = `11,400` instances at `t=0`). **Hard-fail enforced for any occurrence at `t > 0` (`0` observed).** |
| `W03_VCS_ASLR` | VCS Simulation | `ASLR_DETECTED_INFO` host OS notice | Host environment informational notice only. |
| `W04_SPYGLASS_A8` | SpyGlass (`a8_lint_waivers.swl`) | `41` reviewed lint waivers (40 prior + 1 `W287b` on `ai_tensor_sfu_core` leaving `ai_tensor_sfu_math.silu_q8_8_value` unconnected) | SiLU uses 24-bit local divider on `x[11:0]` for 400 MHz closure (`7bad77d1`, Formality 32/32 equivalent). |
| `W05_COV_EXCL` | Coverage (`dut_cov_waivers.el`, `ai_compute_cluster_coverage.svh`) | 3 Matrix FSM exclusions (pre-V1.7 formal) + `cpl_read` N/A bin (`ai_completion_writer` only writes SPAD) | Runtime checker enforces `cpl_read == 0`. |

---

## 2. V1.10 Release Risk & Deferred Register (`R01`–`R08`)

| ID | Item | Measured State | Disposition | Root Cause & Mitigation / Re-Entry Criteria |
|---|---|---|---|---|
| **`R01`** | **Matrix LEC Residual (`432U`)** | `ai_tensor_matrix_core_0`: `28,348` Passing / `432` Unverified / `0` Failing / `0` Aborted (`98%` proved); `95/96` subdesigns + Top `SUCCEEDED` | **DEFERRED** (Non-blocking for pre-layout front-end release) | Formality `match` timeout on 747 ICG-gated register arrays (`tile_forward_lines_r`, `read_response_meta_fifo`, `fused_line_buffer_r`, `fused_line_buffer1_r`). Mitigated by `0F/0A`, `100%` SVF acceptance, and `300/300` RTL-vs-GLS differential equivalence (`0` mismatches). Re-entry: bounded sub-cone equivalence or Formality constraint tuning. |
| **`R02`** | **Historical Top-Level UVM Coverage** | V1.7 `uvm_p2_dut_cov_regress` DUT FSM `37.54%`; `uvm_compute_cluster_regress` `80.0%` gate (`matrix_banked_fault_cancel`, `cplq_full`) | **OPEN / DEFERRED** (Audited in V1.10) | Functional checks pass; fault-cancel verified in CCL UVM (`TP07`/`TP35`/`TP40`) and CPLQ full in CP UVM (`cp_cg` 100%). Re-entry: add directed top-level fault-cancel & CPLQ-backpressure scenarios. |
| **`R03`** | **Pre-CTS Hold Violations** | `-0.008` to `-0.034 ns` across 5 corners (`11,885`–`11,890` slow/typ endpoints, `42`–`44` fast endpoints) | **DEFERRED TO APR / CTS** | Expected pre-layout artifact under ideal clocks (`0` wire load, `0.05 ns` hold uncertainty). Re-entry: CTS & APR hold buffer insertion. |
| **`R04`** | **Async Reset Removal (`aresetn -> */CDN`)** | `-0.019 ns` worst at `SS125` (`11,885` endpoints at `SS125`/`SSM40`, `11,883` at `TT25`, `0` at `FFM40`/`FF125`) | **OPEN TIMING RISK / DEFERRED TO APR & INTEGRATOR** | Audited `ai_accel_top.sdc`: `aresetn` uses `set_ideal_network`, `set_input_delay -min 0.10`, `clock_uncertainty -hold 0.05`, and `ai_accel_top` has no internal reset synchronizer ([PRODUCT_BASELINE.md](../PRODUCT_BASELINE.md) §6). Re-entry: APR reset-tree synthesis and SoC integrator synchronous reset-release timing closure. |
| **`R05`** | **Full-NPU DFT Scan Insertion & Test-Mode STA** | `r17` baseline `dft_drc`: `4,208` violations (38 SRAM black-box `TEST-451`, `2,085` `TE=0` ICG `TEST-130`, `TIM-134`); `sta_audit` `TE` `constant_disabled` | **DEFERRED** | Module-level PoC on `ai_int8_compute_core` (`r25_dft_trial`) closed `0` post-DFT DRC and `99.19%` stuck-at ATPG (`541` patterns). Full-NPU scan stitching, SRAM bypass/wrapper DFT, and DFT Test-Mode STA are deferred to physical implementation prep. |
| **`R06`** | **Foundry LVT Verilog Timing Models** | Local PDK lacks foundry LVT Verilog timing models; functional GLS used an LVT-to-RVT behavioral shim (`245` cell types) | **BLOCKED / WAITING FOR FOUNDRY MODELS** | Sufficient for no-SDF functional equivalence (`+nospecify +notimingchecks +define+UNIT_DELAY`); blocks timing-annotated SDF GLS until foundry LVT Verilog models are provisioned. |
| **`R07`** | **Timing-Annotated SDF GLS** | Not run | **DEFERRED** | Depends on `R03`, `R04`, `R06`, and `R08` (post-CTS/post-route SDF + LVT Verilog models). |
| **`R08`** | **Physical Implementation (APR / CTS / Sign-Off)** | Not run | **OUT OF SCOPE** | Floorplan, placement, CTS, routing, parasitic extraction (StarRC), post-layout STA, DRC/LVS belong to a separate back-end phase. |
