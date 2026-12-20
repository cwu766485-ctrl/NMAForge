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

The separate actual 512 KiB ASIC-profile Phase 8 suite completed 1,000/1,000.
It observed 527,010 AXI4 and 373,369 AXI-Lite checker observations, with
1,003 Golden checks. The original three 65,533–65,535-word transfer tests
passed at their full lengths. The initial 300-case feature-full replay then
revealed one GEMV failure (299/300, `gate5:7:50007`, shape 6×32×7). Both write
ledger and Golden tensor checkers reported eight wrong words. The incorrect
outputs exactly matched the first four K products, excluding the remaining
three. The RTL function reading the accumulator vector had a hidden nonlocal
data dependency while the initial writeback coordinates stayed constant.
Formality explicitly reported FMR_VLOG-091 / FM-089 for this pre-fix function.
No verification warning was suppressed.

The minimal fix passes the accumulator vector as an explicit function input.
The original failing seed then passed real VCS (1/1). A separate Formality
check of the four signed-lane sum at a fixed group passed 64/64 compare points;
this is a local arithmetic proof, with dynamic coordinates covered by the
actual VCS tests. The updated core checker independently sums the four lanes.
Two core seeds passed 36/36 cases, 80 faults, 12 GEMV shape bins and 51,948
payload checks. Top smoke also passed. The fresh legacy replay is running.

At 18:01 CST the corrected full feature-full legacy regression completed
300/300 with actual merged URG coverage: line 79.97%, condition 66.81%,
branch 71.72%, toggle 60.79%, FSM 30.18% and group 74.83%. The first 299/300
run and independent Golden failure are preserved. The corrected 128 KiB
1,000-case coverage replay has been launched. The matching 75 MHz RC1b BSP,
FSBL and all eight AArch64 ELF builds have also passed actual build review.

At 18:26 CST the full corrected 128 KiB Phase 8 regression (including the
capacity-aware tests and corrected GEMV dependency) completed 1,000/1,000
with actual merged URG coverage: line 49.51%, condition 39.56%, branch 40.07%,
toggle 8.77%, FSM 9.61% and group 61.53%. The corrected full-model replay
uses this same compiled simulator with the actual 128 KiB RTL profile and
both fixed seeds, covering M0, M3 and M4. It is currently running one case at
a time. The final profile-specific coverage numbers remain separate from the
feature-full 300 and ASIC-capacity historical coverage.

At 19:17 CST the corrected full 128 KiB RTL model replay completed 12/12:
TinyGPT2 and TinyViT, each M0/M3/M4, seeds 20261218 and 20261219. All used the
full default configurations with per-layer Golden and final exact checks,
zero CPU GEMM fallback and zero UVM ERROR/FATAL. Actual independent checker
counts and hardware observations are in `final_model_replay.csv`. M4 retains
its slightly higher total cycle count in these matched runs. These are RTL
simulation observations, independent of A53 board speedup measurements.

The new actual product synthesis also reproduced the preceding utilization
exactly: 103,797 LUTs, 67,535 registers, 35 BRAM tiles, 374 DSPs. This is a
separate synthesis of the corrected explicit accumulator dependency, with its
own DCP and source snapshot. Final board timing remains pending.
