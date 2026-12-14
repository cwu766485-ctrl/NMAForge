# Compute cluster stand-alone UVM bench (NMAForge CCL UVM v1.8.1)

The DUT is `ai_accel_compute_cluster` alone: the seven compute engines (scalar
INT8, FP16/BF16 dot, banked CNM, Matrix, SFU, 3x3 Conv, KV cache) and their
SPAD request ports. The full-chip cluster test in `dv/uvm/`
(`ai_compute_cluster_e2e_test`) drives the same RTL through `ai_accel_top`;
this bench drives the cluster's launch interface directly. It can therefore
choose SPAD timing and inject faults the full chip cannot produce. The test
plan is [docs/TESTPLAN_ZH.md](docs/TESTPLAN_ZH.md).

## Structure

```
tb/  ccl_mem_pkg.sv     SPAD image and responder knobs (shared by BFM and UVM)
     ccl_spad_bfm.sv    reactive SPAD responder for every cluster SPAD port
     ccl_launch_if.sv   launch/status interface and request-stability SVA
     tb_ccl_top.sv      DUT + ai_accel_opcode_decode + responder
uvm/ ccl_pkg.sv         package; reuses dv/uvm/env/model golden models
     ccl_launch_agent   driver (reset, launch, abort), monitor
     ccl_scoreboard     predicts each launch on a SPAD snapshot and checks
                        completion code and every expected SPAD word
     ccl_coverage       launch/completion covergroups
     ccl_sequences      per-engine legal launches, random mix
     ccl_tests          smoke, selfcheck, random, stress, prot, parity, abort,
                        watchdog, reset, opcode, directed
sim/ Makefile, ccl.f, regress.sh
```

- **SPAD responder.** It replaces `ai_compute_spad_mux`, `ai_spad_arbiter` and
  the scratchpad subsystem. It serves the seven engine word ports, the Matrix
  banked 4-word reads, the four CNM lanes and the Matrix line writes.
  - Admission is combinational on valid, as in the arbiter.
  - `single_grant=1` admits one port per cycle; 0 lets every requesting port
    in.
  - `ready_pct` gates admission at random.
  - Read data returns `lat_min..lat_max` cycles after admission (product
    timing: 2).
  - Protection and range errors come back in the admission cycle (CNM: with
    the response).
- **Scoreboard.** It uses `ai_golden_model_registry`, the same exact models
  as the full-chip environment, at the cluster launch fields. Checks are
  skipped only for opcodes without an exact model; skipped launches are
  reported, never counted as checked.
- **Self-check.** `ccl_selfcheck_test` flips one bit of one result write in
  the responder. The test passes only if the scoreboard reports exactly that
  mismatch.
- **Fault injection.** `ccl_prot_test`, `ccl_parity_test` and `ccl_abort_test`
  inject protection faults, parity errors and aborts under random
  back-pressure. Each faulted launch must end with the expected error code and
  must not start new result writes after the fault (the responder keeps a
  per-engine fault ledger). Each test ends with a smoke pass to prove recovery.
  SPAD request-protocol SVA failures fail the test.
- **Other checks.** `ccl_watchdog_test`, `ccl_reset_test` and `ccl_opcode_test`
  (all 18 remaining opcodes, boundary values, launch fields scrambled right
  after each launch). Every successful launch must write only expected bytes
  (write ledger), and no engine may complete while its accepted reads are
  still in flight. Known RTL failures are listed in `docs/TESTPLAN_ZH.md`
  section 6.

## Use

Run from `dv/subsystem/compute_cluster/sim` (VCS with UVM 1.2):

```sh
make smoke                                   # compile + ccl_smoke_test
make run TEST=ccl_random_test SEED=7         # 40 concurrent random launches
make run TEST=ccl_stress_test SEED=7         # random + back-pressure/latency
make run TEST=ccl_random_test CCL_READY_PCT=30 CCL_LAT_MAX=8 CCL_SINGLE_GRANT=0
make run TEST=ccl_prot_test SEED=3           # TP06 protection faults (also ccl_parity_test, ccl_abort_test)
make run TEST=ccl_directed_test KNOBS="+CCL_OP=52 +CCL_M=5 +CCL_N=32 +CCL_K=16"   # one directed launch
make regress                                 # 42 default-build runs + 2 option builds (3 runs each), merged coverage
```

Build options: `ENABLE_CNM` and `ENABLE_MATRIX_B_CACHE` (default 1, the RTL
default). Logs go to `runs/compute_cluster_uvm/` (ignored); the merged coverage
report is `runs/compute_cluster_uvm/build_*/urg/dashboard.txt`.

Each test ends with `CCL_TEST_PASS` or `CCL_TEST_FAIL`, a scoreboard summary
(`CCL_SB_SUMMARY`) and SPAD traffic statistics (`CCL_SPAD_STATS`).
