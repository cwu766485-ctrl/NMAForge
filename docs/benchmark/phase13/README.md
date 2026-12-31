# Phase 13 inference experiments on V1.11

2026-12-31. These changes target host overhead and tensor movement on the
existing single-clock 128 KiB interface. [RC1b measurements](../rc1b_20261230/)
remain the last board baseline. They show warm M3_DIRECT forward latency
of 20.001 ms and 19.911 ms versus A53 NEON at 3.618 ms and 3.537 ms.
No Phase 13 board speedup has been measured.

## Cumulative M3 experiments

The default build keeps the M0–M4 paths. The benchmark selects the separate
whole-GEMM implementation and builds with `NMA_PHASE13`. Modes apply to
one model at a time, with one owner of the device, scratch and packing plan.

| Mode | Added work | Checked per forward |
|---|---|---|
| DIRECT | M3_DIRECT baseline | 57 whole GEMMs |
| LN | Batch 16 LayerNorm rows sharing gamma and beta, retain output for requantization | 9 groups |
| LN_SM | Batch 16 Softmax rows with the original causal position for each GPT row | 16 groups |
| FFN | Chain projection, GELU, rounded tile-A packing, down projection and residual via events in SPAD | 4 chains |
| ATTENTION | Share QKV input, retain scores and probabilities through AV, combine output projection and residual | 16 heads |
| PREPACK | Prepare six immutable weight matrices per layer in DDR | 24 hits |

The head split, transpose and concatenation still use the host. ViT still
reads the last normalization for mean pooling. The packed plan takes 192 KiB
of DDR payload outside the runtime DMA workspace. Release it before mutating
or freeing the source weights. Pointer checks cannot detect in-place mutation.
The FFN workspace uses per-call allocations with an ordered release after
completion. A failed wait quarantines allocations until device recovery and
runtime reinitialization. No command or descriptor ABI changed.

## Host Mock results

[Raw transaction counts](host_transactions.csv) from the guarded default
models use seed 20261218 and RC1b weights with CRCs 3c8534c0 and 813becd1.
Each row checks four 1,024-element checkpoints, all 4,096 GPT or 16 ViT
outputs, both guards on each allocation, queue balance, MAC counts and
zero CPU GEMM fallback. All 12 rows passed.

| Model | DIRECT → PREPACK tail writes | DMA starts | DMA payload bytes | Retired descriptors | Peak allocated SPAD bytes |
|---|---:|---:|---:|---:|---:|
| TinyGPT2 | 534 → 91 | 821 → 135 | 677888 → 387584 | 534 → 534 | 38260 → 66996 |
| TinyViT | 528 → 85 | 826 → 142 | 663040 → 380928 | 531 → 531 | 37956 → 66692 |

The HAL tracer counts ring pointer writes and distances, direct DMA starts
and requested lengths. Runtime counters omit operations calling the driver
directly. SPAD high water excludes the reserved queue prefix. Instrumented
MMIO includes canary checks. These are software transaction counts. AXI
handshakes, board time and bandwidth require separate observations.
PREPACK avoids repeated layout conversion and has the same traffic as ATTENTION.

## Verification record

| Domain | Result | Evidence and limitations |
|---|---|---|
| Host Mock | PASS | Standard software tests, separate DIRECT-only build, 12 cases above, malformed plan, row bounds, failed batch, injected command error and guard corruption. Valgrind reported 0 errors and 0 live bytes at exit. |
| RTL Simulation, XSim 2026.1 | PASS | SFU block only, 111 cases per seed. Seeds 20261218 and 20261219 compared 11,949 and 12,266 output words. Includes 16×256, 16×16 and 16×64 rounded tile-A paths. |
| RTL Simulation, VCS + DPI + UVM | BLOCKED | License connection failed before elaboration. Zero model cases ran. GCC syntax checks passed for 29 C translation units in each mode. |
| A53 BSP reuse and ELF | PASS | RC1b XSA and matching existing BSP, GCC 13.4.0 -O2, 19 objects. ELF, load windows, required symbols and offline preflight checked. Existing GCC warning about possibly uninitialized kt8 in nma_golden_attention_i8 at nma_golden.c:625 remains open. |
| Offline deployment rehearsal | PASS | 18 deployment tests, synthetic parser tests with 11 corruptions and byte-identical historical inference JSON replay. |
| Actual FPGA Measurement | BOARD REQUIRED | No matching FTDI device in this session. No JTAG programming, A53 execution, speedup or power claim. |
| Vivado OOC | NOT RUN | No separate accelerator OOC result claimed. |
| Full Board Implementation | NOT RUN for routed acceptance | Independent RC2 synthesis launched. No routed verdict at publication. |

The locally built trial ELF SHA256 is
`3120f3b4b6256be90fe2c2a01e4bad8826e850400f4effaf06227c72bca95cc2`.
The binary includes debug paths. Rebuilds in another directory can have
different hashes. Retain the per-build manifest with its own ELF.

## Reproduction

From the repository root with an extracted, verified RC1b package, use a
new output directory per run.

```bash
make -C sw test
bench=fpga/xczu15eg/rc1b_bench
python3 "$bench/test_phase13_mock.py" --fixture "$RC_PACKAGE/models" --baseline-only
python3 "$bench/test_phase13_mock.py" --fixture "$RC_PACKAGE/models" > host.out
grep '^TRANSACTIONS,' host.out | cut -d, -f2- | cmp - docs/benchmark/phase13/host_transactions.csv
python3 "$bench/test_phase13_parser.py"
python3 fpga/xczu15eg/deployment/test_deploy.py
python3 dv/system/sw_validation/scripts/run_phase13.py --mode 5 --out runs/phase13_prepack
```

Modes 1 through 5 run LN through PREPACK. Add `--prepare-only` to inspect
the simulator command and hashes without a license. The DPI bench retains
the Phase 10 generated inputs, cases 6 and 7, and separate layer comparison.
These inputs differ from the board fixture. For XSim use the eight sources
in the SFU Makefile's act-modes-regress target in order, then run
`xelab --mt 2 tb_sfu_act_modes -s act`. Generate each vector file with
`python3 dv/block/compute/sfu/model/generate_act_mode_vectors.py --seed 20261218 --output vectors.txt`
and use `xsim act -testplusarg "VECTORS=vectors.txt" -R` in a native shell.
Check the seed and the full SFU_ACT_MODES_PASS record.

See the [board procedure](../../../fpga/xczu15eg/rc1b_bench/README.md)
and [independent timing trial](../../../fpga/xczu15eg/rc2_trial/README.md).
