# V1.11 SPAD memory map and lifetimes

Actual guarded model traces, seed 20261218, from `runs/v111_phase10_1218/asic20/` and `fpga20/`. The model suite uses the same queue geometry on both profiles. Byte addresses in this document are SPAD offsets; all ranges use a half-open end.

## Static reservations

| Region | Start | End | Bytes | Lifetime |
|---|---:|---:|---:|---|
| Internal CMDQ | 0 | 4160 | 4160 | Device configuration, 65 × 64 B |
| Reserved gap | 4160 | 8192 | 4032 | Queue separation |
| CPLQ | 8192 | 9232 | 1040 | Device configuration, 65 × 16 B |
| Alignment gap | 9232 | 9280 | 48 | 64-byte arena alignment |
| Dynamic arena (ASIC) | 9280 | 524284 | 515004 | Nested model/operation marks |
| Dynamic arena (FPGA profile) | 9280 | 131068 | 121788 | Same planner with profile capacity |
| SPAD end canary (ASIC) | 524284 | 524288 | 4 | Full test |
| SPAD end canary (FPGA profile) | 131068 | 131072 | 4 | Full test |

External CMDQ configurations reserve CPLQ and any other local queue regions from the SPAD arena; DDR arena mapping also checks overlap against the external queue. The main tests use a caller-owned DDR arena `[0x10000, 0x70000)` separate from SPAD. DDR and SPAD offsets belong to distinct address spaces.

## Static model state and dynamic lifetime

The GPT guarded trace allocates the 288-byte KV object at 9296, with key storage at 9312 through 9568. Four layer slots of 64 bytes each begin at 9312, 9376, 9440 and 9504. The fourth layer ends exactly at 9568. The inner manual canaries at 9308 and 9568 and the outer allocation canaries survive the checked write/read in each layer, including layer four. Packed operation scratch begins above this object. The model rolls the cursor back to the saved KV mark after each layer and releases the KV reservation at model completion. ViT has no KV reservation. This GPT fixture exercises token-zero key-vector storage indexed by layer; its address map does not represent a full autoregressive K/V history.

Guarded allocation records the logical size, padded size, prior cursor and generation. `[SPAD_OBJECT]` records allocation/release and the exact offset, size and layer. `[SPAD_MAP]` identifies packed A, packed B or B double-buffer, C accumulators and requant scratch. Each GEMM has resident packed weights and activations scoped to its operation; C accumulators remain live across all K tiles and selected post-processing. The A/B owners are retired before reuse, and C remains live through host reads. M4's B slots share a single allocation and have disjoint offsets. DMA signals readiness, the first dependent GEMM clears the corresponding event, and the pair's completions must retire before the slots are overwritten. Failure quarantines the arena until recovery and generation renewal.

## Observed allocation map, fourth GPT layer

Sample actual roles from `phase10_case6` (M3) and `phase10_case8` (M4), first QKV projection and larger FFN up projection. Both traces share the above KV prefix.

| Mode | Operation | Object | Start | End | Bytes |
|---|---|---|---:|---:|---:|
| M3 | QKV first projection | A_packed | 9600 | 10624 | 1024 |
| M3 | QKV first projection | B_packed | 10640 | 14736 | 4096 |
| M3 | QKV first projection | C_accumulator | 14752 | 18848 | 4096 |
| M3 | QKV first projection | requant | 18864 | 19120 | 256 |
| M3 | FFN up | A_packed | 9600 | 10624 | 1024 |
| M3 | FFN up | B_packed | 10640 | 27024 | 16384 |
| M3 | FFN up | C_accumulator | 27040 | 43424 | 16384 |
| M3 | FFN up | requant | 43440 | 43696 | 256 |
| M4 | QKV first projection | A_packed | 9600 | 10624 | 1024 |
| M4 | QKV first projection | B slot 0 | 10640 | 11664 | 1024 |
| M4 | QKV first projection | B slot 1 | 11664 | 12688 | 1024 |
| M4 | QKV first projection | C_accumulator | 12704 | 16800 | 4096 |
| M4 | QKV first projection | requant | 16816 | 17072 | 256 |
| M4 | FFN up | A_packed | 9600 | 10624 | 1024 |
| M4 | FFN up | B slot 0 | 10640 | 11664 | 1024 |
| M4 | FFN up | B slot 1 | 11664 | 12688 | 1024 |
| M4 | FFN up | C_accumulator | 12704 | 29088 | 16384 |
| M4 | FFN up | requant | 29104 | 29360 | 256 |

## Actual per-layer highwater and reuse

Absolute peak allocator cursor in bytes, per-layer allocation count and reuse count. The profile rows independently originate from distinct RTL simulation traces. All profiles and modes fit the 128 KiB capacity. The complete traces also include layer 0 (embedding/model state) and layer 5 (head).

| Profile | Model | Mode | L1/L2/L3/L4 peak B | L1/L2/L3/L4 allocations | L1/L2/L3/L4 reuses | L1/L2/L3/L4 intermediate saved B |
|---|---|---|---|---|---|---|
| asic_product | TinyGPT2 | M0 | 21924 / 21924 / 21924 / 21924 | 396 / 396 / 396 / 396 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| asic_product | TinyGPT2 | M1 | 21924 / 21924 / 21924 / 21924 | 396 / 396 / 396 / 396 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| asic_product | TinyGPT2 | M2 | 21924 / 21924 / 21924 / 21924 | 396 / 396 / 396 / 396 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| asic_product | TinyGPT2 | M3 | 43700 / 43700 / 43700 / 43700 | 326 / 326 / 326 / 326 | 156 / 156 / 156 / 156 | 98304 / 98304 / 98304 / 98304 |
| asic_product | TinyGPT2 | M4 | 29364 / 29364 / 29364 / 29364 | 326 / 326 / 326 / 326 | 156 / 156 / 156 / 156 | 98304 / 98304 / 98304 / 98304 |
| asic_product | TinyViT | M0 | 21620 / 21620 / 21620 / 21620 | 394 / 394 / 394 / 394 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| asic_product | TinyViT | M1 | 21620 / 21620 / 21620 / 21620 | 394 / 394 / 394 / 394 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| asic_product | TinyViT | M2 | 21620 / 21620 / 21620 / 21620 | 394 / 394 / 394 / 394 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| asic_product | TinyViT | M3 | 43396 / 43396 / 43396 / 43396 | 324 / 324 / 324 / 324 | 156 / 156 / 156 / 156 | 98304 / 98304 / 98304 / 98304 |
| asic_product | TinyViT | M4 | 29060 / 29060 / 29060 / 29060 | 324 / 324 / 324 / 324 | 156 / 156 / 156 / 156 | 98304 / 98304 / 98304 / 98304 |
| fpga_optimized | TinyGPT2 | M0 | 21924 / 21924 / 21924 / 21924 | 396 / 396 / 396 / 396 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| fpga_optimized | TinyGPT2 | M1 | 21924 / 21924 / 21924 / 21924 | 396 / 396 / 396 / 396 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| fpga_optimized | TinyGPT2 | M2 | 21924 / 21924 / 21924 / 21924 | 396 / 396 / 396 / 396 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| fpga_optimized | TinyGPT2 | M3 | 43700 / 43700 / 43700 / 43700 | 326 / 326 / 326 / 326 | 156 / 156 / 156 / 156 | 98304 / 98304 / 98304 / 98304 |
| fpga_optimized | TinyGPT2 | M4 | 29364 / 29364 / 29364 / 29364 | 326 / 326 / 326 / 326 | 156 / 156 / 156 / 156 | 98304 / 98304 / 98304 / 98304 |
| fpga_optimized | TinyViT | M0 | 21620 / 21620 / 21620 / 21620 | 394 / 394 / 394 / 394 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| fpga_optimized | TinyViT | M1 | 21620 / 21620 / 21620 / 21620 | 394 / 394 / 394 / 394 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| fpga_optimized | TinyViT | M2 | 21620 / 21620 / 21620 / 21620 | 394 / 394 / 394 / 394 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 |
| fpga_optimized | TinyViT | M3 | 43396 / 43396 / 43396 / 43396 | 324 / 324 / 324 / 324 | 156 / 156 / 156 / 156 | 98304 / 98304 / 98304 / 98304 |
| fpga_optimized | TinyViT | M4 | 29060 / 29060 / 29060 / 29060 | 324 / 324 / 324 / 324 | 156 / 156 / 156 / 156 | 98304 / 98304 / 98304 / 98304 |

## Full-model absolute highwater

| Profile | Model | Mode | Peak cursor B | Free bytes below end guard |
|---|---|---|---:|---:|
| asic_product | TinyGPT2 | M0 | 21924 | 502360 |
| asic_product | TinyGPT2 | M1 | 21924 | 502360 |
| asic_product | TinyGPT2 | M2 | 21924 | 502360 |
| asic_product | TinyGPT2 | M3 | 43700 | 480584 |
| asic_product | TinyGPT2 | M4 | 29364 | 494920 |
| asic_product | TinyViT | M0 | 21620 | 502664 |
| asic_product | TinyViT | M1 | 21620 | 502664 |
| asic_product | TinyViT | M2 | 21620 | 502664 |
| asic_product | TinyViT | M3 | 43396 | 480888 |
| asic_product | TinyViT | M4 | 29060 | 495224 |
| fpga_optimized | TinyGPT2 | M0 | 21924 | 109144 |
| fpga_optimized | TinyGPT2 | M1 | 21924 | 109144 |
| fpga_optimized | TinyGPT2 | M2 | 21924 | 109144 |
| fpga_optimized | TinyGPT2 | M3 | 43700 | 87368 |
| fpga_optimized | TinyGPT2 | M4 | 29364 | 101704 |
| fpga_optimized | TinyViT | M0 | 21620 | 109448 |
| fpga_optimized | TinyViT | M1 | 21620 | 109448 |
| fpga_optimized | TinyViT | M2 | 21620 | 109448 |
| fpga_optimized | TinyViT | M3 | 43396 | 87672 |
| fpga_optimized | TinyViT | M4 | 29060 | 102008 |

The [layer performance CSV](V1_11_LAYER_PERFORMANCE.csv) retains all measured seeds, timing, highwater, allocation and reuse counts. Exact per-object lifecycle is available in the referenced guarded stdout logs.
