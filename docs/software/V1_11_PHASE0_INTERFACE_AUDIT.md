# NMAForge V1.11 Phase 0: Software Audit & Interface Freeze

- **Branch**: `nmaforge_v1.11_fpga_prototyping_software_validation` (branched from `nmaforge_vfinal_release` / `d6e96311`)
- **RTL Baseline**: `A10`, `VERSION = 0x1000_000a`, `ABI v7.4` (`ABI_INFO = 0x10400407`), `CAP = 0x001f_ff17`, `CAP2 = 0x0000_0fff` (`ENABLE_CNM=1`), default `SPAD_INFO = 0x0008_0000` (512 KiB).
- **Authoritative RTL Sources**:
  - `rtl/top/ai_accel_top.v`
  - `rtl/control/axi_lite/ai_accel_regs.v`
  - `rtl/control/descriptor/ai_accel_opcode_decode.v`
  - `rtl/control/descriptor/ai_descriptor_validator.v`
  - `rtl/control/queue/ai_parallel_compute_dispatcher.v`
  - `rtl/control/queue/ai_command_processor.v`
  - `rtl/control/queue/ai_completion_writer.v`
  - `rtl/dma/ai_axi128_dma.v`
  - `rtl/memory/ai_spad_protection.v`
  - `rtl/memory/ai_scratchpad.v`

---

## 1. Existing Software Asset Audit & Gaps

| Asset Path | Status | Findings & Gaps vs Frozen RTL |
|---|---|---|
| `sw/include/cimforge_regs.h` | Legacy ABI header | Preserves `0xA000_0000` base & `CIMFORGE_*` macros, defines `VERSION_A10`, `ABI_MAJOR=7, MINOR=4`, `CAP2[11:0]`, most CSR offsets. **Gaps**: omits `R0..R3` (`0x0d4..0x100`), `PERF_TOTAL..TILE_COMPLETED` (`0x14c..0x160`), `OP_DMA_COPY` (`0x60`), `CMD_CTRL` bit definitions, `QUEUE_STATUS` bit definitions, command/DMA error code enums; embeds ARM64-only `__asm__ volatile("dmb sy")` inline MMIO helpers which prevent host GCC / DPI-C compilation. |
| `sw/baremetal/cimforge_bringup.c` | Legacy XCZU15EG bring-up | Exercises V1.4/A5 `VERSION`, `SPAD_INFO`, GIC IRQ, 32-bit DMA, `0x10` VDOT, `0x30` direct GEMM, and A5 perf counters. Assumes 128 KiB SPAD (`CIMFORGE_SPAD_BYTES_DEFAULT`) and `<4 GiB` DMA buffers; lacks portable HAL, queue wrap/recovery, and multi-engine coverage. |
| `sw/tools/cimforge_mapper.py` | Python descriptor mapper | Generates 86-descriptor Transformer micro-workload (`workloads/transformer_micro/`). |
| `sw/compiler/nmaf/program.py`, `intops.py` | Python compiler & bit-exact NumPy golden | Authoritative reference for `pack_a`, `pack_b`, `pack_i4_stream`, `OP_DMA_COPY=0x60`, `FLAG_GEMM_ACC=0x80`, and SFU fixed-point contracts. |
| `fpga/xczu15eg/scripts/` | Vivado IP synthesis/OOC | `synth_ai_accel_ip.tcl` provides standalone IP OOC synthesis; board XSA/BSP are external to the public repo. |
| `config/` | Build profile generator | `profiles/` + `scripts/generate_build_config.py` parameterize `SPAD_WORDS_PER_BANK`, `ENABLE_CNM`, `ENABLE_MATRIX_B_CACHE`, `DMA_MAX_BURST_BEATS`. |
| `dv/uvm/` | Top-level UVM environment | Complete `ai_accel_env`, `ai_axil_agent`, `ai_axi4_agent`, `ai_descriptor_predictor`, `ai_compute_cluster_scoreboard`, `ai_fault_oracle`, `axi_memory_model.sv`. Ready for DPI-C bridge integration. |

---

## 2. CSR Register Map (`rtl/control/axi_lite/ai_accel_regs.v`)

AXI4-Lite slave decodes local 20-bit aperture `reg_req_addr[19:0]`:
- `0x00000 .. 0x001ff`: CSR Register Page (word-aligned, 32-bit; writes require `wstrb == 4'hf`; unmapped or misaligned or non-full-strobe or RO/locked writes return `SLVERR`).
- `0x00200 .. 0x0ffff`: Unmapped (`SLVERR`).
- `0x10000 .. 0x10000 + SPAD_INFO - 1`: Host Scratchpad Window (default 512 KiB: `0x10000 .. 0x8ffff`).

### Busy-Writable Exception (`cfg_locked`)
When `processor_busy || dma_busy`, writes to all RW registers return `SLVERR` **except**:
`STATUS (0x004)`, `IRQ_STATUS (0x03c)`, `DMA_STATUS (0x0b4)`, `ABORT (0x0a4)`, `CPL_HEAD (0x0cc)`, `CMD_TAIL (0x0c8)`.

### Complete Register Table

| Offset | Name | Access | Reset | Bit / Field Definition (RTL Traced) |
|---:|---|---|---|---|
| `0x000` | `CTRL` | RW | `0` | `[0]` direct_start (WO pulse if idle), `[1]` irq_enable |
| `0x004` | `STATUS` | RW1C/RO | `0` | `[0]` processor_busy (RO), `[1]` sticky done (W1C), `[2]` sticky error (W1C) |
| `0x008` | `OP` | RW | `0` | `[7:0]` direct op_mode |
| `0x00c` | `SRC0` | RW | `0` | `[31:0]` direct src0_base (SPAD) |
| `0x010` | `SRC1` | RW | `0` | `[31:0]` direct src1_base (SPAD) |
| `0x014` | `DST` | RW | `0` | `[31:0]` direct dst_base (SPAD) |
| `0x018` | `LENGTH` | RW | `0` | `[15:0]` direct length |
| `0x01c` | `M` | RW | `0` | `[15:0]` direct m_size |
| `0x020` | `N` | RW | `0` | `[15:0]` direct n_size |
| `0x024` | `K` | RW | `0` | `[15:0]` direct k_words |
| `0x028` | `QUANT` | RW | `0` | `[4:0]` scale_shift, `[6:5]` activation (`0=NONE,1=RELU,2=RELU6`) |
| `0x02c` | `RESULT` | RO | `0` | `[31:0]` last event result |
| `0x030` | `ERROR` | RO | `0` | `[3:0]` last error_code |
| `0x034` | `CYCLES` | RO | `0` | `[31:0]` last event cycles |
| `0x038` | `ELEMENTS` | RO | `0` | `[31:0]` last event elements |
| `0x03c` | `IRQ_STATUS` | RW1C | `0` | `[0]` sticky IRQ status (W1C) |
| `0x040` | `IRQ_ENABLE` | RW | `0` | `[0]` IRQ mask (`irq = irq_enable & irq_status`) |
| `0x044` | `VERSION` | RO | `0x1000000a` | RTL version A10 (`0x1000_000a`) |
| `0x048` | `CAP` | RO | `0x001fff17` | Capability bitmask (tensor matrix/sfu, desc v3, burst64, layernorm, macro v4, gather, rd_outstanding, A5 perf) |
| `0x080` | `CMD_BASE` | RW | `0` | `[31:0]` CMDQ base low 32 bits (SPAD or DDR) |
| `0x084` | `CMD_HI` | RW | `0` | `[31:0]` CMDQ base high 32 bits (external DDR) |
| `0x088` | `CMD_SIZE` | RW | `0` | `[31:0]` CMDQ ring entry count |
| `0x08c` | `CMD_HEAD` | RW (seed) | `0` | Read: `processor_cmdq_head`; Write: `cmdq_head_load` seed (idle/reset only) |
| `0x090` | `CPL_BASE` | RW | `0` | `[31:0]` CPLQ base (32-bit SPAD-relative) |
| `0x094` | `CPL_HI` | RW | `0` | `[31:0]` stored (CPLQ remains SPAD-resident in A10) |
| `0x098` | `CPL_SIZE` | RW | `0` | `[31:0]` CPLQ ring entry count |
| `0x09c` | `CPL_TAIL` | RW (seed) | `0` | Read: `processor_cplq_tail`; Write: `cplq_tail_load` seed (idle/reset only) |
| `0x0a0` | `DOORBELL` | WO | `0` | Write (when idle): pulses `submit` & clears sticky done/error/irq |
| `0x0a4` | `ABORT` | WO | `0` | `[0]=1` pulses `core_abort` (allowed while busy) |
| `0x0a8` | `WATCHDOG` | RW | `0` | `[31:0]` watchdog cycle limit (`0` disables) |
| `0x0ac` | `CMD_CTRL` | RW | `0` | `[0]` cmdq_external (1=DDR, 0=SPAD), `[1]` event_on_complete |
| `0x0b0` | `DMA_CTRL` | RW | `0` | `[0]` start (WO pulse if idle), `[1]` store (`0=DDR->SPAD, 1=SPAD->DDR`) |
| `0x0b4` | `DMA_STATUS` | RW1C/RO | `0` | `[0]` dma_busy (RO), `[1]` sticky dma_done (W1C), `[2]` sticky dma_error (W1C) |
| `0x0b8` | `DMA_EXT` | RW | `0` | `[31:0]` 64-bit external DDR byte address low |
| `0x0bc` | `DMA_SPAD` | RW | `0` | `[31:0]` 32-bit SPAD byte address |
| `0x0c0` | `DMA_LEN` | RW | `0` | `[15:0]` 1D transfer length in 32-bit words |
| `0x0c4` | `DMA_ERROR` | RO | `0` | `[3:0]` DMA error code (`0..5`) |
| `0x0c8` | `CMD_TAIL` | RW (live) | `0` | `[31:0]` SW-published CMDQ tail (writable while busy for live append) |
| `0x0cc` | `CPL_HEAD` | RW (live) | `0` | `[31:0]` SW-published CPLQ head (writable while busy) |
| `0x0d0` | `QUEUE_STATUS` | RO | `0` | `[0]` cmd_empty, `[1]` cpl_empty, `[2]` cpl_full, `[3]` processor_busy |
| `0x0d4..0x100` | `R0..R3_{BASE,LIMIT,PERM}` | RW | `0` | 4 SPAD protection regions: `BASE` (incl), `LIMIT` (excl), `PERM[3:0]={enable,exec,write,read}` |
| `0x104` | `DMA_ROW_WORDS` | RW | `0` | `[15:0]` 2D words per row |
| `0x108` | `DMA_ROW_COUNT` | RW | `0` | `[15:0]` 2D row count (`0`=1D) |
| `0x10c` | `DMA_EXT_STRIDE` | RW | `0` | `[31:0]` 2D external byte stride |
| `0x110` | `DMA_SPAD_STRIDE` | RW | `0` | `[31:0]` 2D SPAD byte stride |
| `0x114` | `BIAS_BASE` | RW | `0` | `[31:0]` direct bias_base (SPAD) |
| `0x118` | `POST_CTRL` | RW | `0` | `[0]` direct bias_enable |
| `0x120..0x148` | `TILE_*` | RW | `0` | Tile-pipeline control, counts, 64-bit ext_in/out, strides, buf0/1, words, offset |
| `0x14c..0x160` | `PERF_* / TILE_COMPLETED` | RO | `0` | `PERF_TOTAL`, `PERF_DMA`, `PERF_COMPUTE`, `PERF_OVERLAP`, `PERF_STALL`, `TILE_COMPLETED` |
| `0x164` | `SPAD_INFO` | RO | `0x80000` | Total SPAD bytes (`4 * SPAD_WORDS_PER_BANK * 4`) |
| `0x168` | `EVENT_STATUS` | RO | `0` | `[15:0]` `processor_dependency_events` |
| `0x16c` | `DMA_CFG` | RW | `0x402` | `[0]` gather_enable, `[1]` wide128 (RO=1), `[10:8]` read_outstanding (reset=4) |
| `0x170` | `DMA_GATHER_INDEX` | RW | `0` | `[31:0]` SPAD base of 32-bit gather byte-offset table |
| `0x174` | `PERF_CTRL` | WO | `0` | `[0]=1` clears performance counters |
| `0x178..0x198` | `PERF_MATRIX_* / PERF_DMA_*` | RO | `0` | Matrix cycles/MAC/stall; DMA read/write bytes, AR/AW counts, RD_STATE, R_STALL |
| `0x19c` | `DMA_EXT_HI` | RW | `0` | `[31:0]` 64-bit external DDR byte address high |
| `0x1a0` | `ABI_INFO` | RO | `0x10400407` | `{cpl_bytes=16, desc_bytes=64, minor=4, major=7}` |
| `0x1a4` | `ERROR_INFO` | RO | `0` | `[3:0]` error_code, `[7:4]` error_source (`0=NONE, 1=COMMAND, 2=DMA`) |
| `0x1a8` | `CAP2` | RO | `0xfff` | `[11]` `ENABLE_CNM`, `[10]` `DMA_EXPAND_I4`, `[9]` `GEMM_ACC`, `[8]` `QUEUED_DMA`, `[7]` `FP16_DOT`, `[6]` `BF16_DOT`, `[5:0]` `PACK_I8/DESC_V7/ADDR64/LINE_STORE/LINE128/UNIFIED_DMA` |
| `0x1ac..0x1b0` | `TILE_EXT_IN/OUT_HI` | RW | `0` | High 32 bits of 64-bit tile DDR addresses |

---

## 3. Opcode & Engine Dispatch Table

Traced to `ai_parallel_compute_dispatcher.v` (`engine_for_op`) and `ai_descriptor_validator.v`:

| Engine | Name | Opcodes | Notes / Capability Gating |
|---:|---|---|---|
| `0` | INT8 Compute Core | `0x10` VDOT, `0x11` GEMV, `0x12` GEMM, `0x13` CONV1X1, `0x14` CONV3X3, `0x15` DWCONV3X3 | General scalar/word INT8 compute (always present, independent of CNM) |
| `1` | Mixed-Precision FP Dot | `0x50` BF16_DOT_ACC_FP32, `0x51` FP16_DOT_ACC_FP32 | `CAP2[6]`, `CAP2[7]`; `m=1, n=1, length>0`, reserved fields must be 0 |
| `2` | Banked CNM Engine | `0x20` BANKED_VDOT, `0x21` BANKED_GEMV | Gated by `CAP2[11]` (`ENABLE_CNM`); if `ENABLE_CNM=0`, completes with `ERR_OP (2)` |
| `3` | Tensor Matrix Core (16x16) | `0x30` TENSOR_GEMM, `0x31` BATCH_GEMM, `0x52` TENSOR_GEMV_KFOLD, `0x53` TENSOR_GEMM_REQUANT_TILE_A | `0x30/0x31` support `flags[7]` accumulate (`CAP2[9]`); `0x52` supports `1<=M<=16`, `1<=N<=16` or `N=32..256` (`N%16==0`), 16B-aligned `src0/src1` |
| `4` | Tensor SFU Core | `0x32` SOFTMAX_Q15, `0x33` RMSNORM_Q15, `0x34` RESIDUAL_I32, `0x35` GELU_Q8_8, `0x36` REQUANT_I8, `0x37` SILU_Q8_8, `0x38` LAYERNORM_Q15, `0x39` CAUSAL_SOFTMAX_Q15 | `0x3a`/`0x3b` are research-only; `0x35 flags[7]` = LUT activation; `0x36 flags[7]` = round-nearest; `flags[4]` = pack I8; `flags[5]` = Tile-A |
| `5` | CNN Linebuffer Core | `0x16` CONV3X3_LINEBUF, `0x17` DWCONV3X3_LINEBUF | `m>=3, n>=3, n<=MAX_WIDTH(128)`, `version=5 or 7` |
| `6` | KV Cache Engine | `0x43` KV_WRITE, `0x44` KV_READ | `0x43 flags=0` legacy, `flags=1` Matrix-B append, `flags=2` QK-compat (`version=6`) |
| `7` | Queued DMA Engine | `0x60` DMA_COPY | Parallel CMDQ only (`CAP2[8]`); `flags[0]` store, `flags[1]` INT4 expand (`CAP2[10]`); rejected by serial processor |
| Handoff | Macro Processor | `0x40` QKV_PROJ, `0x41` MHA, `0x42` FFN | Drains parallel FIFO, hands off to `ai_command_processor`; `v7` uses 64-bit `{src1,src0}` child list |

---

## 4. ABI v7.4 Descriptor (64B) & Completion (16B)

### Descriptor (`64 B`, 64-byte aligned, 16 x LE `uint32_t`)
- `w[0]`: `task_id[31:16] | opcode[7:0]`
- `w[1]`: `src0` (SPAD 32b, or DDR low 32b for `0x60` / v7 macro)
- `w[2]`: `src1` (SPAD 32b, or DDR high 32b for `0x60` / v7 macro)
- `w[3]`: `bias_base` (SPAD 32b)
- `w[4]`: `dst` (SPAD 32b)
- `w[5]`: `n_size[31:16] | m_size[15:0]`
- `w[6]`: `k_or_length[15:0]`
- `w[7]`: `flags[7:0]` (`bit0=BIAS, bit1=TRANSPOSE_A, bit2=TRANSPOSE_B, bit3=MACRO_EXTERNAL, bit4=PACK_I8, bit5=PACK_I8_TILE_A, bit6=LN_TILE_A, bit7=GEMM_ACC / SFU_LUT_OR_RND`)
- `w[8]`: `aux0` (e.g. KV `{head[15:0], token[15:0]}`, Causal Softmax query index)
- `w[9]`: `activation[6:5] | shift[4:0]`
- `w[10..12]`: `src0_stride`, `src1_stride`, `dst_stride`
- `w[13]`: `head_count[31:16] | batch_count[15:0]`
- `w[14]`: `signal_mask[31:16] | wait_mask[15:0]`
- `w[15]`: `clear_mask[31:16] | version[7:0]` (`7` for ABI v7)

### Completion (`16 B`, 4 x LE `uint32_t`, always SPAD-resident)
- `w[0]`: `task_id[15:0]`
- `w[1]`: `error_code[7:4] | status[3:0]` (`status: 1=DONE, 2=ERROR`)
- `w[2]`: `result` (for `0x60` error: `result[31:28]=2` indicates DMA source)
- `w[3]`: `element_count`

---

## 5. Address Width Separation (Critical Invariant)
- **64-bit External DDR Addresses**: `CMD_BASE/CMD_HI` (when `CMD_CTRL[0]=1`), `DMA_EXT/DMA_EXT_HI`, `TILE_EXT_IN/HI`, `TILE_EXT_OUT/HI`, `0x60` `{src1, src0}`, v7 Macro `{src1, src0}`.
- **32-bit SPAD-Relative Byte Addresses**: `CPL_BASE` (always SPAD), `DMA_SPAD`, `DMA_GATHER_INDEX`, all compute `src0/src1/bias/dst`, `0x60 dst`. Valid range: `0 .. SPAD_INFO - 1`.

---

## 6. Error Codes, Interrupts, Reset/Abort & Events

- **Command / Compute Error Codes (`ERROR` / Completion `w[1][7:4]`)**:
  - `0` `ERR_NONE`, `1` `ERR_CONFIG`, `2` `ERR_OP`, `3` `ERR_ABORT`, `4` `ERR_WATCHDOG`, `5` `ERR_PARITY`, `6` `ERR_FETCH`, `7` `ERR_DESC`, `8` `ERR_EMPTY`, `9` `ERR_CPL`, `10` `ERR_PROT`, `12` `ERR_DEPENDENCY` (triggers after 65,535 cycles waiting on `wait_mask`).
- **DMA Error Codes (`DMA_ERROR`, or `0x60` completion error)**:
  - `0` `DMA_ERR_NONE`, `1` `DMA_ERR_CONFIG`, `2` `DMA_ERR_AXI_RD`, `3` `DMA_ERR_AXI_WR`, `4` `DMA_ERR_SPAD`, `5` `DMA_ERR_ABORT`.
- **IRQ Contract**: `irq = IRQ_ENABLE[0] & IRQ_STATUS[0]`. `IRQ_STATUS[0]` is sticky and set on `processor_event_valid` or `(dma_done && dma_error)`. Cleared by W1C (`IRQ_STATUS=1`) or starting a new `CTRL`/`DOORBELL`/`TILE_CTRL` job.
- **Live `CMD_TAIL` Append Race**: Software may update `CMD_TAIL` while `STATUS.busy=1`. After writing `CMD_TAIL`, software must re-read `STATUS` and `CMD_HEAD`; if `!STATUS.busy && CMD_HEAD != CMD_TAIL`, software must ring `DOORBELL` so the queue does not stall.
- **Wait/Signal & `CMD_CTRL[1]`**: By default (`CMD_CTRL[1]=0`), `signal_mask` is published at in-order retirement. With `CMD_CTRL[1]=1` (latched at queue start), `signal_mask` is published as soon as the engine completes without error, unblocking independent downstream tasks while completion retirement stays in CMDQ order.
