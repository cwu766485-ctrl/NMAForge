# V1.11 RC1b on ZU15EG, 2026-12-30

**Actual FPGA measurement.** One JTAG bring-up sequence passed PS Hello,
reserved DDR, probe, polling compute, DMA loopback and IRQ. Both default
models passed the M0 and M3 layer and final checks. FSBL printed a PMU
firmware warning. Power cycling and boot stability were not tested.

The hardware revision was `6087ca7a34896b7638451aabbe088ff8b37fd46d`
and the base software revision was `50c5753451d3fbf9b1525e76ab3ae0decd961d0f`.
This was the 128 KiB RC1b platform with PL configured at 74,999,252 Hz,
A53 configured at 1,333,320,068 Hz and the A53 timer at 33,333,000 Hz.
The measurements do not qualify a 100 MHz build. Vitis 2026.1, AArch64
GCC 13.4.0, -O2. The benchmark uses one A53 core.

## Model results

Median warm forward latency in ms. Five warmups precede 30 rotating-order
trials. The initial released application run is in [baseline.csv](baseline.csv).
It includes a post-validation sample (phase 0), warmups (1) and steady trials (2).
TinyGPT2 took 6.641 / 128.308 / 37.572 ms and TinyViT took
6.387 / 125.202 / 36.611 ms for A53 C / M0 / M3.

A separate [inference run](inference.csv) compares the four paths below.
A53 NEON vectorizes eligible GEMMs. M3_DIRECT issues a whole GEMM for
aligned, fitting operands and retains the tiled M3 path otherwise.
Each model used 57 whole GEMMs and zero CPU GEMM fallback.

| Default model | A53 C | A53 NEON | M3 | M3_DIRECT | M3 / direct | NEON / direct |
|---|---:|---:|---:|---:|---:|---:|
| TinyGPT2 | 6.639 | 3.618 | 37.583 | 20.001 | 1.879× | 0.181× |
| TinyViT | 6.386 | 3.537 | 36.616 | 19.911 | 1.839× | 0.178× |

Seed 20261218. TinyGPT2 measures one 16-token forward pass. Both models
use prepared weights and inputs. Timers cover the forward function,
including staging, non-GEMM work and output retrieval. Setup, UART and
Golden comparison are excluded. A separate validation pass checks four
layers and final outputs. Every timed output is checked. The NEON path
is faster than either FPGA model path on these workloads.

## INT8 GEMM only

[Run 1](gemm1.csv) and [run 2](gemm2.csv) used identical signed INT8
inputs per shape with INT32 output, five warmups and 30 timed repeats.
Each output was compared element by element with the scalar reference.
Ratios use same-run median A53 NEON time divided by DIRECT_DMA wall time.
DIRECT_DMA includes packing, DMA in, submission, retirement and DMA out.
Buffer reservation and descriptor preparation precede timing. RESIDENT
excludes staging and readback and must be reported separately.

| M×N×K | NEON µs, run 1 | DIRECT_DMA µs, run 1 | Run 1 | Run 2 |
|---|---:|---:|---:|---:|
| 16×256×64 | 204.02 | 195.27 | 1.045× | 1.046× |
| 64×64×256 | 797.27 | 342.47 | 2.328× | 2.330× |
| 96×96×384 | 2999.08 | 866.09 | 3.463× | 3.465× |
| 128×128×128 | 1604.82 | 713.08 | 2.251× | 2.250× |

## Separate profiled firmware

[All modes](profile.csv) and [exclusive host scopes](profile_scopes.csv).
Host APIs charge elapsed time to their outermost wrapper. Move includes
copies, cache work and polling within staging calls. Wait includes engine
execution. Outside includes unwrapped work and profiling overhead.
Medians are computed independently. Matrix busy overlaps wall-clock scopes.

| Model / mode | Total ms | Move ms | Submit ms | Wait ms | Outside ms | Move / submit / wait calls |
|---|---:|---:|---:|---:|---:|---:|
| TinyGPT2 M3 | 37.772 | 9.669 | 9.494 | 10.058 | 8.550 | 1476 / 825 / 825 |
| TinyGPT2 M3_DIRECT | 20.158 | 8.923 | 3.767 | 4.782 | 2.688 | 1341 / 534 / 534 |
| TinyViT M3 | 36.800 | 9.536 | 9.187 | 9.773 | 8.304 | 1462 / 807 / 807 |
| TinyViT M3_DIRECT | 20.054 | 8.856 | 3.744 | 4.771 | 2.683 | 1339 / 528 / 528 |

These counts describe host calls. Actual AXI DMA bytes are separate CSV
fields. The unprofiled direct runs measured 0.454 and 0.438 ms of matrix
busy time. Other engines and software both contribute to forward latency.

## Offline replay

From the repository root run `python3 fpga/xczu15eg/rc1b_bench/replay.py`.
It checks normalized sample hashes, pair coverage and scope accounting,
then prints medians and nearest-rank P95 values. [Metadata](runs.json)
binds the experimental captures to their XSA and ELF hashes.
The 2026-12-31 offline review re-parsed the archived UART data and
matched the CSVs, including 540 baseline records, 1,200 GEMM trials,
240 inference trials and 240 instrumented trials. The 120 scope records
describe a subset of the instrumented trials. Raw host logs, board
identifiers, proprietary artifacts and binaries remain outside Git.
[Experimental firmware and build instructions](../../../fpga/xczu15eg/rc1b_bench/).
