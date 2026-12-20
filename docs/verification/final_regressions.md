# V1.11 RC2 final regression evidence

## Existing exact RTL snapshot

The RTL tree in R1 matches the previously verified `c665128b` writeback
pipeline. Existing actual VCS core evidence covers two seeds, 36 core checks,
80 faults, 12 GEMV shape bins, 51,948 independent buffered-payload checker
hits, top smoke and the 128 KiB/512 KiB model and M3 replays (8/8).
The current replay extends the matching 128 KiB simulator to the remaining
model seeds and M4 comparisons. The original 300 and 1,000-case replays
remain part of the closure plan.

## A53 benchmark implementation

Host Mock: the paired benchmark passed 15 validation paths and 540 repeated
functional sample records across CPU, M0 and M3, both fixed models and three
GEMM dimensions. The synthetic timing is excluded from performance results.
The deployment Python suite passed 22 tests, including missing/duplicate
samples, malformed counters, mismatched metadata, nonce and Golden checks,
regression, and stability sequence validation. The native AArch64 GCC 13.4
cross-object compile against the real 75 MHz BSP passed. A complete final-XSA
BSP/FSBL and application build remains pending. Actual board correctness,
stability and paired performance remain BOARD REQUIRED.

At 17:22 CST the matching 128 KiB VCS simulator completed eight additional
full-model runs (8/8), covering the remaining M0 and M3 seeds and both M4 seeds.
The initial 128 KiB Phase 8 replay completed 988/1,000. The twelve failures were
exactly the original 65,533–65,535-word DMA tests, which request 256 KiB transfers
into a 128 KiB SPAD. Actual C returned NMA_ERR_RANGE before AXI transfer. The
profile-specific test now checks rejection of both oversized load/store without
DMA counter changes, then performs a real maximum-capacity transfer, full
roundtrip comparison, final-word read and normal VDOT checker. The original
512 KiB full-length branch remains active. All twelve targeted tests passed.
The effective 128 KiB suite has 1,000/1,000 passing cases with 295,458 AXI4,
285,481 AXI-Lite checker observations, 2,086 launches, 2,088 completions and
1,003 Golden checks. Initial failure logs and both sets of telemetry are
retained. The separate ASIC-capacity 1,000-case replay is running. `make -C sw
 test` also completed successfully in Host Mock.
