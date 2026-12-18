# NMAForge AXI4 Near-Memory Tensor Accelerator Specification

**RTL release:** A10 (V1.10 baseline `7bad77d1` / `asic_product`)　**Software ABI:** v7.4　**Version register:** `0x1000_000a`
**Canonical top:** `rtl/top/ai_accel_top.v`　**Scope date:** 2026-12-18

This file is the English compatibility entry point for the current A10
specification. The complete, detailed specification is maintained in
[SPEC_ZH.md](SPEC_ZH.md). It covers the same RTL contract: AXI4-Lite control,
128-bit AXI4 DMA, 512 KiB default four-bank scratchpad (128/256 KiB variants; capacity reported by `SPAD_INFO`), CMDQ/CPLQ, ABI v7.4 descriptors,
INT8/BF16/FP16/matrix/SFU/CNN/KV operators, protection, performance counters, verification
evidence, and commercial-28-nm pre-layout limitations. It is the English companion of the
Chinese source-of-truth document, not a second ABI definition.

Round 35 compatible extension (ABI v7.4): SFU descriptor `flags[7]` selects
round-to-nearest for `REQUANT_I8` (0x36) and a programmable 256-entry INT8 LUT
activation for `GELU_Q8_8` (0x35; LUT at `src1`, `code = sat8((x + 2^(s-1)) >>
s)`, output `LUT[code+128]`, REQUANT output layouts). Configurations the
streaming SFU cannot execute return `ERR_CONFIG`; see SPEC_ZH for details.

SPAD request handshake after a fault (clarified 2026-12-07, all compute
engines): once an engine detects a SPAD fault of its task (protection error at
acceptance, read parity error or line write error), it may drop any request
that has not been accepted yet by deasserting `valid`; it may not change such a
request into a different one. Accepted reads still drain, and the failed task
starts no new result writes after the fault. The Matrix banked parity rule in
SPEC_ZH is a special case. Without a fault, ordinary back-pressure still
requires stable requests.

Round 37 compatible extension (ABI v7.4, `CAP2=0x1ff`): opcode `0x60`
`DMA_COPY` runs the payload DMA as dispatcher engine 7 inside the parallel
CMDQ (`{src1,src0}` external address, `dst` SPAD address, `length` words per
row, `m_size` rows with 0 = 1D, `src0_stride`/`dst_stride` 2D row strides,
`flags[0]` store; all other fields reserved; serial command processor rejects
it). `CMD_CTRL[1]` (event-on-complete, default 0, latched at queue start)
publishes a successful command's `signal_mask` at engine completion instead
of in-order retirement; completions still retire in CMDQ order. The Product
Top dispatcher keeps 32 in-flight records. `CMD_TAIL` is now writable while
busy (append-only); if the queue drained before the append, software rings
`DOORBELL` again. See SPEC_ZH for details.

Round 41: `CAP2[11]` reports the bank-local CNM engine (opcodes `0x20/0x21`). The
default build reads `CAP2=0xfff`. A build with `ENABLE_CNM=0` omits the engine:
`CAP2=0x7ff`, and `0x20/0x21` complete with `ERR_OP` instead of hanging.

Round 38 compatible extensions (`CAP2=0x7ff` before Round 41). INT4 expansion (`CAP2[10]`):
`flags[1]` on a `0x60` load expands 256-byte super-blocks (one beat of 32
4-bit line shifts plus 15 beats of packed signed INT4) into 30 INT8 SPAD lines
(480 bytes), byte = `sat8(sext4(n) << min(shift, 4))`; 1D load only, source
256-byte aligned, `length` a multiple of 64 source words, `dst` 16-byte
aligned. Each expanded line is one 4x4 block of the packed matrix layouts.
GEMM accumulate epilogue (`CAP2[9]`):
`flags[7]` on `0x30`/`0x31` makes the matrix core read the old destination
line through its banked port before each 4-word row write and store
`C = sat32(C_old + R)`, where `R` is the value the command would write
without the bit. The sum matches `RESIDUAL_I32` (shift 0), so "GEMM to PART +
RESIDUAL" becomes one descriptor with bit-identical results. `dst` (and the
`0x31` batch `dst_stride`) must be 16-byte aligned; `flags[7]` stays reserved
on `0x52`/`0x53`. Software keeps `dst` disjoint from A, B and bias.
The completion `result` word is `R` of the last output word written (the
value before accumulation), not the stored `C`; software that needs the sum
reads it from `dst`.

Opcode `0x50` (`BF16_DOT_ACC_FP32`) remains unchanged. A10 adds opcode `0x51`
(`FP16_DOT_ACC_FP32`); both use the existing command lifecycle, scratchpad
arbiter and completion writer, with sequential non-fused FP32 accumulation.
The core presents at most one new scratchpad request per cycle, while its two
operand-pair buffer slots allow up to two accepted reads to remain outstanding.
The core relies on in-order scratchpad responses because this port has no
per-read ID; it does not support response reordering.
They are advertised by `CAP2[6]` and `CAP2[7]`, respectively. ABI major remains
7; descriptors remain 64 bytes and completions 16 bytes. A8 remains identifiable
as version `0x1000_0008` / ABI v7.2 with `CAP2=0x3f`; A9 is `0x1000_0009` /
ABI v7.3 with `CAP2=0x7f`; A10 reports `0x1000_000a` / ABI v7.4 with
`CAP2=0xff`.

The four SPAD protection regions use inclusive `BASE` and exclusive `LIMIT`
byte addresses. `PERM[0..3]` means read, write, execute, and enable. An enabled
region must individually contain the full byte range of a valid request;
adjacent regions cannot be stitched together, while any one matching region is
sufficient. With all regions disabled, protection is in compatibility/open
mode; with any region enabled, a zero-byte request is denied. Invalid requests
are not accesses and pass this checker. End-address arithmetic is 33-bit, so a
range that wraps beyond the 32-bit SPAD address space cannot match. The checker
returns allow/deny; the integrating fabric reports and retires rejected
transactions.

Macro opcodes `0x40`–`0x42` support v4 compatibility addressing and ABI v7
addressing. Version 4 takes a 32-bit child-list base from `src0`; v7 takes the
64-bit base from `{src1,src0}`. The list base must be 64-byte aligned,
`length` is the child count, and `flags[3]` selects external-memory fetch (1)
versus scratchpad fetch (0). In v7, `src1` is the upper address word, not an
independent data pointer, so byte alignment is checked on the full address via
the low bits in `src0`, not on `src1` separately. A macro parent emits one
completion; children execute in order and stop on the first failure.

KV-cache opcodes `0x43/0x44` retain the ABI-v7 descriptor size and legacy
`flags=0` behavior. For `0x43`, `aux0={head_index,token_index}` selects a cache
position; `src0_stride` and `src1_stride` are the token and head strides. The
optional `0x43 flags=8'h01` Matrix-B token-append mode accepts 4–16 INT8
features in multiples of four, `src0_stride=16`, and a per-head cache span in
`src1_stride` that yields a 4–16-token capacity in multiples of four. It reads
a packed Matrix-A token row and performs byte-lane read/modify/write into the
Matrix-B `[token,feature]` layout while preserving other tokens. Invalid
dimensions, strides, token positions, or address ranges complete with a
configuration error before writes begin. `0x44` and the old `flags=0` copy path
are unchanged. The detailed field contract is in [SPEC_ZH.md](SPEC_ZH.md).

### Parallel compute CMDQ dispatch

Normal compute descriptors are fetched, validated, and issued in CMDQ order.
Commands assigned to different compute engines may overlap, with at most one
in-flight command per engine. If an engine is busy, its next descriptor remains
queued. `CMDQ_HEAD` advances when a descriptor is issued or rejected. Results
may finish out of order, but completion entries retire in descriptor order;
`CPLQ_TAIL` advances only after all four completion words are committed.

Dependency events become visible only when the successful command retires in
order. Macro descriptors are handed to the serial command processor after
earlier parallel work drains; direct and tile modes do not overlap CMDQ work.
The round-robin core-SPAD sub-arbiter preserves request/response ownership but
does not provide inter-command data dependencies or address locks. Software
must prevent conflicting SPAD reads and writes among commands that can overlap;
read-only inputs may be shared if no active command writes those locations.

Writing `ABORT` stops new dispatch, aborts all issued compute engines, and
drains their accepted SPAD operations. An in-progress descriptor fetch is
completed and classified as `ERR_ABORT`; an issued task retains the error code
reported by its engine. When CPLQ is enabled, all records still retire in CMDQ
order. Descriptors not yet fetched remain in CMDQ for software recovery.

The current top-level UVM slice runs queued FP16 `0x51`, BF16 `0x50`, and INT8
VDOT `0x10` through DDR-model DMA loads, SPAD compute, shared completion, and
DMA stores. Six reproducible runs exhaust all six legal operation-order
permutations and check results against independent references. Each run then
submits one invalid FP16 descriptor selected by the run: unsupported opcode,
version, dimensions, alignment, stride, or flags. Each case checks `ERR_DESC`,
completion status, queue-pointer wrap, and error IRQ W1C. These are directed
validator cases; normal descriptor addresses and remaining fields stay fixed,
so broad random descriptor, AXI-error, and reset-recovery closure is still open. See the
[A10 DV RTM](../verification/A10_DV_RTM.md).

## What the IP is—and is not

NMAForge is a synthesizable, **digital compute-near-memory (CNM)** accelerator.
It moves tiles between external memory and a four-bank scratchpad, then keeps
bank-local address generation, operand buffering and partial accumulation close
to each SRAM bank. It is not analog in-SRAM compute: the SRAM bit-cell, bit-line
and sense amplifier are not redesigned, and there is no ADC/DAC in the IP.

The supported architectural primitives are INT8 VDOT/GEMV/GEMM, tensor
GEMM/batched GEMM (4×4 tile-major layout on a 16×16 array), Conv1x1/Conv3x3/depthwise Conv, Q15 Softmax/causal Softmax,
RMSNorm/LayerNorm, residual, GELU, SiLU, requantization and KV-cache read/write.
QKV/MHA/FFN are descriptor-composed micro-workloads. They are valuable end-to-end
RTL integration tests, but are not a claim of a production fused Transformer or
LLM-serving stack.

SFU `GELU_Q8_8` (`0x35`) and `SILU_Q8_8` (`0x37`) consume and produce signed
32-bit Q8.8 integers. GELU is defined piecewise as `x<=-512: 0`, `x>=512: x`,
and otherwise `(x*(x+512)) >>> 10`. SiLU is `x<=-768: 0`, `x>=768: x`, and
otherwise `trunc_toward_zero(x*(x+768)/1536)`. Boundary comparisons use the raw
Q8.8 integer encoding.

`CAUSAL_SOFTMAX_Q15` (`0x39`) interprets descriptor `aux0` (or the direct-mode
SFU epsilon input) as a zero-based query-token index. It is inclusive: score
indices greater than the query index are masked before Q15 Softmax. Thus query
token zero keeps only score 0 and produces `[32768, 0, ...]`; normalization's
nonzero epsilon default does not apply to this opcode. Software must provide a
query index smaller than the vector length.

Product Matrix GEMV opcode `0x52` uses the shared 16×16 INT8 array and keeps
the 64-byte ABI-v7 descriptor. `1<=M<=16`, `K>0`, and `1<=N<=16` are accepted;
wide output shapes additionally accept `N=32,48,...,256`. It reads signed INT8
A as row-major `[M,K]` with each row padded to 16 bytes, B as row-major `[K,N]`
with each row padded to `ceil(N/16)*16` bytes, and writes contiguous INT32
`[M,N]` output. Operand/output aliasing, unsupported strides, transpose,
batching, and reserved fields are rejected. Padding lanes are not logical
elements. The wide-N path is a Round 32 extension of the existing opcode; it
does not add a Matrix array or change descriptor size.

## Digital CNM datapath

For banked VDOT/GEMV opcodes `0x20/0x21`, NMAForge implements a digital
compute-near-memory (CNM) datapath. `ai_banked_cnm_core` instantiates four
`ai_bank_local_controller` blocks. Each controller owns its bank-local address
generation, A/B request, ready/response-valid lane, ping-pong operand buffer,
64-bit local accumulator and event counters. Only the four completed local
sums cross to the output-level Global Reducer.

`ai_spad_arbiter` remains the only scheduler-side scratchpad admission point.
A CNM admission carries four independent bank-lane addresses/masks; it does
not bypass the arbiter. Fine-grained simultaneous accesses by distinct clients
to different banks are not implemented and must not be inferred from this
interface. This is a digital near-memory architecture, not analog in-SRAM CIM.

Source-of-truth files are `rtl/top/ai_accel_top.v`,
`rtl/control/axi_lite/ai_accel_regs.v`,
`rtl/control/queue/ai_parallel_compute_dispatcher.v`,
`rtl/control/queue/ai_command_processor.v`,
`rtl/top/fabric/compute/ai_compute_spad_mux.v`,
`rtl/dma/ai_axi128_dma.v`, `rtl/memory/ai_spad_arbiter.v`,
`rtl/memory/ai_scratchpad.v`, and `sw/include/cimforge_regs.h`.

## Evidence boundary as of 2026-10-17

Historical snapshot. Current configuration and verification status are in the
[product baseline](../PRODUCT_BASELINE.md).

- Dynamic regression and directed CNM benchmarks are a functional baseline; they
  are not UVM coverage closure.
- The shared top-level UVM environment passes seeded queued FP16 (`0x51`),
  BF16 (`0x50`), and INT8 VDOT (`0x10`) DDR-to-DDR checks, plus six directed
  invalid-descriptor validator cases (opcode/version/dimensions/alignment/FP
  stride/FP flags) with `ERR_DESC` completion and queue wrap. It remains an MVP,
  not broad randomized descriptor, AXI-error, or reset/IRQ closure.
- Latest mixed BF16/FP16 dot UVM worktree rerun passed seeds `712345`, `987654`,
  and `20261015` with 484/484 scoreboard transactions per seed (430 numeric +
  54 fault/reset/error-transition), zero UVM warnings/errors/fatals, and peak
  read outstanding=2. Selected numeric/fault/reset and odd-tail parity coverage
  is 100%.
  The latest three-seed run extends randomized numerical coverage to lengths
  1..16 in both formats: 420 rows × 35 fields per seed, 215 BF16 and 215 FP16
  numeric transactions per seed; merged URG `cp_length` is 16/16 and
  `format_length_cross` is 32/32 (both 100%). This is dirty-worktree evidence,
  not a frozen-SHA replay, and does not establish full-length parity
  lifecycle/writeback. Short formal remains constrained to lengths 1..4; V1
  and A10 remain open. Artifacts: `/tmp/nmaforge_a10_fp_length16_20261017/`.
  DUT line/condition/FSM/branch coverage is 97.96%/97.00%/85.71%/92.86%. The FP
  core canonical formal harness proved 12/12 selected assertions and reached
  both covers with clean setup. A fresh length-1..4 bounded parity proof passed
  5/5 non-vacuous assertions and 2/2 covers at depth 5 with a 360-second
  solver budget. Across all nonzero 16-bit lengths,
  read accounting, request-word-index bounds, parity-cutoff compute blocking,
  and drain-to-error proved;
  three remaining cutoff/progress/writeback properties did not converge within
  240 seconds and produced no counterexample. Full-domain parity closure remains
  open, as do reset-release/RDC signoff, the parity prior-error transition
  disposition, and residual URG bins. The ready-pair/error-cutoff case is also
  hit by the targeted late-B protection test (two hits per seed). The latest
  `ai_smoke` and seeded 20-case `ai_run` passed on the 2026-10-17 worktree. The
  testbench-only vector/stimulus/formal-harness updates did not change production
  RTL. Exact commands, coverage limits, and dirty-worktree caveat are in the
  [A10 DV RTM](../verification/A10_DV_RTM.md) and
  [A10 RTM](../verification/A10_DV_RTM.md).
- A commercial 28 nm TT/0.9 V/25 C, 4.0 ns (250 MHz) pre-layout DC study met
  setup and hold with 32 SRAM macros. This is not post-route ASIC sign-off or proof of
  400 MHz.

- SpyGlass lint has 0 errors; CDC/RDC are structural-only checks blocked from
  advanced sign-off by missing licenses.
- XCZU15EG has an OOC implementation result and a bring-up runbook, but no
  board-level end-to-end acceptance claim.

## 2026-10-23 compute verification update

The full 16-bit-length `ap_writeback_excludes_pending_parity` property now
proves non-vacuously on the production FP core and arithmetic RTL, with 2/2
parity reachability covers. BF16/FP16 length-65535 final-word parity and
recovery simulations also pass. Cutoff validity separately proves under the
response-index bound; the unassisted six-property aggregate remains partial
(3/6), with progress-bound proof open. Normal CMDQ compute dispatch
now permits one in-flight command per engine while preserving completion
order; directed Matrix+SFU overlap, same-engine queueing, SPAD response
ownership, and abort/drain pass. Coverage and formal boundaries are tracked in
the [compute-engine status page](../verification/COMPUTE_ENGINE_STATUS.md) and
[interaction run record](../archive/verification_history/COMPUTE_ENGINE_INTERACTION_FOLLOWUP_2026-10-23.md).

See [TSMC28_SYNTHESIS_REPORT.md](../verification/TSMC28_SYNTHESIS_REPORT.md),
[ARCHITECTURE.md](../architecture/ARCHITECTURE.md) and [VPLAN.md](../verification/VPLAN.md) for conditions,
measured values and open gates.
