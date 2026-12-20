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
