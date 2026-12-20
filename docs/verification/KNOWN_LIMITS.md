# V1.11 deployment limits

- The original 128 KiB/75 MHz/ILA-on RC1 archive is frozen and has passed actual
  routed timing, matching BSP/ELF build and offline rehearsal. Physical board
  behavior remains BOARD REQUIRED.
- The 100 MHz RC2 gate requires a fully routed current source snapshot, zero
  setup/hold/pulse violations, zero DRC errors, verified BSP/ELFs, and independent
  extraction and offline preflight. A negative WNS remains FAIL.
- The A53 comparison uses the project's C reference implementation compiled
  with GCC -O2. It measures warm-cache fixed-input prefill and image inference.
  It does not establish optimal ARM software performance or autoregressive
  single-token decode performance. Configured CPU and PL clock values are
  recorded from generated platform data.
- CPU and accelerator timings, throughput, real power and observed board clock
  frequency remain BOARD REQUIRED. The ASIC signoff and frozen V1.10 baseline
  are outside this FPGA release.
