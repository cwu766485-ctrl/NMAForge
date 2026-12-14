# NMAForge CCL UVM v1.8.1 — Stimulus Integrity Specification

## 1. Architecture Overview

Stimulus Integrity v1.0 separates verification trust into three independent boundaries:

1. **Level 1 — Command Integrity (`ccl_stimulus_pkg.sv`, `ccl_stimulus_checker.svh`)**
   - `Sequence Intent` -> `Driver Received` (`ccl_launch_record`, immutable snapshot via `driver_item_ap`) -> `DUT Accepted Launch` (`attempt_ap` observing `launch_valid`, `core_start`, `start_engine`).
   - Every launch carries a testbench-internal `intent_id` (assigned after `start_item()`, before `finish_item()`) and `expect_accept`.
   - Detects missing transactions, duplicate launches, orphan launches, field corruption, ordering errors, engine selection mismatches, and unexpected acceptance of illegal commands.

2. **Level 2 — Memory Integrity (`ccl_mem_pkg.sv`, `ccl_mem_integrity_checker.svh`)**
   - Separates `intended_mem` (populated by sequences) from `mem` (served by `ccl_spad_bfm` to the DUT).
   - `preload_spad_image()` transfers registered `preload_regions` and computes CRC32; `ccl_mem_integrity_checker` verifies CRC32 and byte-by-byte equality before each launch.

3. **Level 3 — SPAD Transaction & Read Response Integrity (`tb_ccl_top.sv`, `ccl_spad_transaction_t`)**
   - Independent wire-level monitor on `tb_ccl_top` samples accepted read/write requests and responses directly on the DUT-BFM interface (never trusting driver or BFM internal claims).
   - Shadow queues verify Word (7 engines), Banked, and CNM read response data, ordering, and completion.
   - `ccl_spad_transaction_t` (`engine`, `write`, `addr`, `data`, `strb`, `accept_cycle`, `response_cycle`) cross-checks every wire-observed write against the final SPAD image.
