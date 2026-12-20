# Board speedup acceptance

Status: **BOARD REQUIRED**. No CPU-versus-accelerator speedup, throughput,
physical PL clock or power measurement is available prior to actual JTAG/UART
execution. RC1b supports the complete measurement protocol.

Run `Benchmark` from the released portable package after successful Bringup and
M0/M3 model checks. Each fixed fixture uses CPU, M0 and M3 with a checked initial
sample, five warmups, and thirty paired steady-state measurements. The actual
stage validates all logits, model layer checkpoints before timing, GEMM results,
queue ownership, hardware counters and zero CPU GEMM fallback. The UART parser
requires matched nonce, software build ID, actual fixture CRC, timer frequency,
configured PL frequency, and all 540 ordered samples.

The output includes `all_samples.csv`, `paired_samples.csv`, `kernel.csv` and
`paired_summary.json`. These are created only after complete physical-run
validation. `speedup.py` calculates median/P95/min/max, CPU/M3 and CPU/M0 end-to-end
ratios, and M0/M3 runtime ratios. The kernel table additionally derives the
matrix-engine busy interval from PL cycles, separately from A53-timer GEMM
operation duration. CPU time uses the A53 timestamp frequency, with the
configured CPU core frequency recorded independently. GPT reports prefill
16 tokens per full inference; ViT reports one image per inference. Ratios below
one remain valid evidence of slowdown.

The benchmark uses the project's GCC -O2 C reference. Run the optional M4 model
comparison separately and preserve its logs. The RC1b hardware uses nominal
75 MHz, actual configured 74,999,252 Hz. The 100 MHz RC2 requires its own matched
release gate before collecting samples.
