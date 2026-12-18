# NMAForge Compute Cluster Microarchitecture (`ai_accel_compute_cluster`)

- **Module**: [`rtl/top/fabric/compute/ai_accel_compute_cluster.v`](../../rtl/top/fabric/compute/ai_accel_compute_cluster.v)
- **Baseline**: V1.10 (`7bad77d1`, RTL SHA256 `dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`)
- **Product Profile (`asic_product`)**: `ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `6` active compute engines, `400 MHz / 2.5 ns`, 28 nm MVT

---

## 1. Subsystem Overview & Port Architecture

`ai_accel_compute_cluster` is the structural wrapper integrating all compute engines behind a unified launch interface (`core_start`, `launch_*`, `core_abort`, `watchdog_limit`) and connecting them to the scratchpad subsystem through [`ai_compute_spad_mux`](../../rtl/top/fabric/compute/ai_compute_spad_mux.v) and [`ai_spad_arbiter`](../../rtl/memory/ai_spad_arbiter.v).

```mermaid
flowchart TD
    DISP["ai_parallel_compute_dispatcher / ai_command_processor"] -->|"core_start, launch_op/src/dst/flags, core_abort"| CCL["ai_accel_compute_cluster"]
    CCL -->|"scalar_spad_* / fp_spad_* / sfu_spad_* / conv_spad_* / kv_spad_* / matrix_spad_*"| MUX["ai_compute_spad_mux (Round-Robin 32-bit Core Port)"]
    MUX -->|"core_spad_req / rsp"| ARB["ai_spad_arbiter (Sole Scheduler Admission Point)"]
    CCL -->|"matrix_banked_read_valid/addr (4-word 128-bit read)"| ARB
    CCL -->|"matrix_line_valid/write/addr/wdata/wstrb (128-bit line write)"| ARB
    CCL -.->|"ENABLE_CNM=1 only: cnm_read_valid[3:0] / addr0..3"| ARB

    subgraph Engines["6 Active Engines in asic_product (CNM Disabled)"]
        E0["core_u: ai_int8_compute_core (0x10-0x15)"]
        E1["mixed_precision_dot_core_u: ai_mixed_precision_dot_fp32_core (0x50/0x51)"]
        E3["tensor_matrix_u: ai_tensor_matrix_core + 16x16 Array (0x30/0x31/0x52/0x53)"]
        E4["tensor_sfu_u: ai_tensor_sfu_core + stream + math (0x32-0x39)"]
        E5["conv_linebuffer_u: ai_conv3x3_linebuffer_core (0x16/0x17)"]
        E6["kv_cache_u: ai_kv_cache_engine (0x43/0x44)"]
        E2["cnm_u: ai_banked_cnm_core (0x20/0x21, tied off -> ERR_OP when ENABLE_CNM=0)"]
    end
```

### Launch & Field-Latching Contract
- `ai_parallel_compute_dispatcher` issues at most one in-flight task per engine (`7` compute slots + engine `7` queued DMA `0x60`).
- Each engine latches `launch_*` fields (`src0`, `src1`, `dst`, `length`, `m`, `n`, `k`, `shift`, `activation`, `bias_base`, `bias_enable`, `flags`, `aux0`, strides, `instance_count`) on its `start` cycle so concurrent launches to other engines cannot corrupt in-flight parameters.
- Each engine reports independent `busy`, `done`, `error`, `error_code[7:0]`, `result[31:0]`, `cycle_count[31:0]`, and `element_count[31:0]`.

---

## 2. Compute Engine Microarchitecture

### 2.1 `tensor_matrix_u` — `ai_tensor_matrix_core` + `ai_tensor_matrix_array` (`0x30`, `0x31`, `0x52`, `0x53`)
- **Physical Array**: `16×16` INT8 systolic/MAC array (`ARRAY_SIZE=16`, `PRODUCT_PIPELINE=1`) consuming 4×4 tile-major SPAD operands.
- **Memory Ports**:
  1. **Banked Read Port** (`matrix_banked_read_valid/addr`): 16-byte aligned 4-word reads via `ai_spad_arbiter`, supporting up to **`MAX_OUTSTANDING_READS=8`** in-flight reads tracked by an ordered `read_response_meta_fifo` (encodes A/B/bias/acc-old target, tile group, K-group, and address).
  2. **128-bit Line Write Port** (`matrix_line_valid/write/addr/wdata/wstrb`): full 16-byte aligned row writeback (`WSTRB=16'hffff`), with automatic fallback to the 32-bit scalar port when `dst` is 4-byte aligned but non-16-byte aligned (except accumulate mode, which requires 16-byte alignment).
- **Prefetch & Staging Pipeline**:
  - Ping-pong A/B operand buffers (`g % 2`) allow next-K-group prefetching while the current K-group executes MACs.
  - `ENABLE_GEMM_OPERAND_STAGE=1` stages 32 A/B words at lane 0 so operand buffers free immediately when MAC begins.
  - **K≤64 A-tile reuse cache** caches A macro-tiles across adjacent N macro-tiles.
  - **`ENABLE_MATRIX_B_CACHE=0` (`asic_product`)**: disables the 4 KiB command-local B-tile reuse cache to save area/power while preserving identical numerical results.
- **Key Opcodes & Extensions**:
  - `0x30` / `0x31` GEMM / Batched GEMM, including **Accumulate Epilogue (`flags[7]`)**: reads old `dst` line via banked port (tagged in metadata FIFO) and writes `sat32(C_old + R)` while returning pre-accumulation `R` in completion `result`.
  - `0x52` GEMV (`N=16..256` 16-column panel mapping, advancing panels cleanly via `ST_NEXT`).
  - `0x53` Tile-forwarding / fused epilogue (`aux0[5]` capture, `aux0[6]` consume, `aux0[7]` linear output).
- **First-Error Preservation (O2)**: Once `ST_ERROR` or `ST_ERROR_DRAIN` is entered, `error_code` is frozen to the first sampled fault while remaining accepted banked reads drain cleanly before `done` asserts.

### 2.2 `tensor_sfu_u` — `ai_tensor_sfu_core` + `ai_tensor_sfu_stream` + `ai_tensor_sfu_math` (`0x32`–`0x39`)
- **Dual-Path Execution**:
  - **Streaming Fast Path (`ai_tensor_sfu_stream`)**: Executes Residual, GELU, Requant, and `≤256`-element LayerNorm/Softmax using multi-outstanding sequential reads over the 32-bit SFU port and **2 internal SRAM macros** (`2048×64` and `2048×32`, wrapped via `ai_sram_1rw_asic` in ASIC synthesis).
  - **Legacy FSM Path (`ai_tensor_sfu_core`)**: Handles arbitrary lengths (`>256` Softmax/LayerNorm, `>1024` RMSNorm), overlapping `dst`/`src0`, and SiLU (`0x37`).
- **400 MHz Timing Optimizations (`7bad77d1`)**:
  - `ai_tensor_sfu_stream`: Pipelined output stage (`sa_*` / `sb_*` / `wr_*`) breaks the long combinational multiply-shift-clamp-write path.
  - `ai_tensor_sfu_core`: SiLU `x*(x+768)/1536` (used only for `-768 < x < 768`) uses a 12-bit input / **24-bit constant divider** instead of a 64-bit divider, closing 400 MHz timing with identical numerical output (Formality `32/32` equivalent; `silu_q8_8_value` on `ai_tensor_sfu_math` waived via `W287b`).
- **ABI Features**: `flags[7]` selects round-to-nearest on `0x36` `REQUANT_I8` and programmable 256-entry INT8 LUT on `0x35` `GELU_Q8_8`; `flags[4]`/`flags[5]` select linear or Matrix-A 4×4 tile-major INT8 packing.

### 2.3 `core_u` — `ai_int8_compute_core` (`0x10`–`0x15`)
- Scalar/baseline INT8 VDOT, GEMV, GEMM tile, and Conv1x1 controller using `ai_int8_datapath` and the 32-bit `ai_compute_spad_mux` port.
- Used as the **R25 DFT/ATPG Proof-of-Concept** target: `588` scan cells, `14/14` ICG `TE` pins connected to `test_se`, `0` post-DFT DRC violations, **`99.19%`** stuck-at ATPG coverage (`541` patterns in TestMAX).

### 2.4 `mixed_precision_dot_core_u` — `ai_mixed_precision_dot_fp32_core` (`0x50`, `0x51`)
- Executes `0x50` `BF16_DOT_ACC_FP32` and `0x51` `FP16_DOT_ACC_FP32` with sequential non-fused FP32 accumulation (`ai_bf16_mul_fp32`, `ai_fp16_mul_fp32`, `ai_fp32_add`, `ai_fp32_accumulator`).
- Supports up to 2 outstanding ordered 32-bit SPAD reads via two operand-pair buffer slots; handles NaN, ±Inf, ±0, subnormals, and odd-element masking (`REQ-CL-026`).

### 2.5 `conv_linebuffer_u` & `kv_cache_u` (`0x16`/`0x17`, `0x43`/`0x44`)
- `ai_conv3x3_linebuffer_core`: Conv3x3 and Depthwise Conv3x3 with internal linebuffer (`width ≤ 128`, `REQ-CL-024`).
- `ai_kv_cache_engine`: `KV_WRITE` (`0x43`) and `KV_READ` (`0x44`) including Matrix-B append (`flags=0x01`), QK byte-scatter append (`flags=0x02`), and 32-bit address overflow pre-check (`REQ-CL-025`).

### 2.6 `cnm_u` — `ai_banked_cnm_core` (`0x20`/`0x21`, Disabled in `asic_product`)
- When `ENABLE_CNM=0`, `ai_accel_compute_cluster` ties off `cnm_u` outputs, `REG_CAP2[11]` reads `0` (`CAP2=0x7ff`), and `0x20`/`0x21` complete immediately with `ERR_OP` without hanging or accessing SPAD.

---

## 3. Fault, Abort, Watchdog & SPAD Request Contracts

- **Fault-to-Idle Write Guard**: Once an engine observes a SPAD protection error, parity error, or `core_abort`, it may drop unaccepted `valid` requests (without mutating them into a different request), drains all already-accepted reads, and issues no new result writes.
- **Error Prefix (`SPEC §4.2.3`)**: Any writes already accepted before a fault/abort form a contiguous prefix starting from output index 0 matching golden values.
- **Same-Cycle Priority (`SPEC §4.2.2`, `REQ-CL-029`)**:
  - Scalar / Matrix / SFU / CNM: `abort` > `watchdog` (with first-sampled SPAD fault vs abort/watchdog strictly ordered).
  - Conv / KV: `watchdog` > `abort`.
  - FP: first-pending fault wins; same-cycle `abort` > `watchdog`.
  - Terminal writeback states (FP `ST_WRITE`, SFU stream `P_FINISH`) ignore late `abort`/`watchdog` so committed writeback completes atomically.

---

## 4. 28 nm / 400 MHz Hierarchical PPA (`r17_top_2p5ns_lec_friendly_cg` vs Base)

Pre-layout measurements on frozen `7bad77d1` RTL (`DC V-2023.12-SP1` @ `2.1 ns` `SSM40`, `PT V-2023.12-SP2` @ `2.5 ns`, `PrimePower` real SAIF `saif_map=1`):

| Hierarchy | Leaf Cells (`CG`) | Seq Regs (`CG`) | ICGs (`CG`) | Total Area `CG` ($\mu\text{m}^2$) | Area vs Base | `SSM40` Setup WNS (ns) | `decode` `TT25` Power (mW) | `qdma` `TT25` Power (mW) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Full NPU (`ai_accel_top`)** | 418,060 | 13,715 | 2,085 | 1,736,380.8 | -2.6% | +0.2475 (0 viol) | 49.540 (-68.3%) | 19.025 (-86.0%) |
| **Compute Cluster (`compute_cluster_u`)** | 352,973 | 11,033 | 1,382 | 372,871.2 | -7.0% | +0.2475 (0 viol) | 22.000 (-74.9%) | 5.400 (-93.4%) |
| ├─ `tensor_matrix_u` | 286,599 | 9,820 | 747 | 250,236.9 | -8.8% | +0.2475 (0 viol) | 20.800 (-70.9%) | 1.910 (-97.0%) |
| ├─ `tensor_sfu_u` | 44,919 | 670 | 186 | 98,991.7 | -2.6% | +0.4042 (0 viol) | 0.701 (-92.7%) | 2.970 (-72.8%) |
| ├─ `conv_linebuffer_u` | 9,118 | 246 | 404 | 12,507.6 | -8.2% | +0.6190 (0 viol) | 0.409 (-90.8%) | 0.409 (-90.8%) |
| ├─ `kv_cache_u` | 5,251 | 69 | 10 | 4,890.3 | +5.9% | +0.6180 (0 viol) | 0.029 (-94.3%) | 0.029 (-94.2%) |
| ├─ `mixed_precision_dot_core_u` | 3,559 | 180 | 19 | 3,100.7 | -9.0% | +0.9644 (0 viol) | 0.048 (-93.5%) | 0.048 (-93.5%) |
| └─ `core_u` | 2,613 | 47 | 16 | 2,763.0 | -13.1% | +0.7353 (0 viol) | 0.031 (-96.6%) | 0.031 (-96.6%) |

*(Note: `area_hier.rpt` includes 38 SRAM macros at top/SFU/SPAD; `pt_cluster_ppa.tcl` counts non-ICG sequential registers and ICGs recursively. Detailed corner/leakage breakdown in [COMPUTE_CLUSTER_PPA_REPORT.md](../verification/COMPUTE_CLUSTER_PPA_REPORT.md) and [PPA_SUMMARY.md](../asic/PPA_SUMMARY.md).)*

---

## 5. Key Front-End Design Tradeoffs (Interview Reference)

1. **Dual-Profile Isolation (`asic_product` vs `feature_full`)**: Rather than editing `rtl/` parameter defaults (which would break `feature_full` backward compatibility), `config/profiles/*.json` generates SVH/TCL headers so UVM, smoke, and DC/PT/Formality share one exact configuration source.
2. **Why ICG Saved Both Power (`-68.3%`/`-86.0%`) and Area (`-2.6%` Top / `-7.0%` Cluster)**: Shared latch-based ICGs eliminate per-bit `Q -> mux -> D` feedback loops on enable-gated datapath registers while collapsing idle engine `clock_network` dynamic power by `90.8%–97.0%`.
3. **LEC-Friendly Hierarchy Preservation**: Compiling with `-no_autoungroup -no_boundary_optimization` (and without `-retime`) traded `+1.49%` area vs `r15`, improved `SSM40` 2.5 ns setup margin from `+0.281 ns` to `+0.482 ns`, and enabled `100%` SVF processing with `95/96` subdesigns + Top `Verification SUCCEEDED` in Formality.
