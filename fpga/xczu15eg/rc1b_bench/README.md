# RC1b experimental board benchmarks

[Measurements and sample files](../../../docs/benchmark/rc1b_20261230/).
Run `python3 fpga/xczu15eg/rc1b_bench/replay.py` from the repository root
for offline analysis using only the Python 3.10+ standard library.

The three C entry points are the measured stage-8 variants. The model
variants replace the CPU baseline and matrix operator only in separate
staging trees. Production M0–M4, the original RC1b package and RTL remain
unchanged. The build and JTAG scripts have been consolidated for this
archive. Offline staging was checked against all 75 GEMM source hashes and
the three replacement source hashes from each model build. The consolidated
wrappers have not been rerun through Vitis or JTAG.

## Optional Windows reproduction

Use the locally retained, trusted, extracted RC1b BoardScripts package
(ZIP SHA256 `5f610a06f243d5ba53ea46dd1ccd657a8309b8ac3f62d41d5f3eaa7730664625`),
matching BSP tools in Vitis 2026.1 and a fresh short path. This package
includes the paired protocol from base software `50c57534`. Its deployment
scripts and the package manifest must stay together. The hash is for the
original local archive. The ZIP is not distributed here.

Set `RC_PACKAGE` to the extracted directory containing `deploy` and `hw`,
and `NMA_VITIS` to the Vitis installation directory. In this script
directory, run the following with native Python.

```powershell
python stage.py D:\nma_trial --build
```

Omitting `--build` stages sources only. Building creates the GEMM BSP first
and relinks the two model apps using the same XSA and common objects.
Use a new directory for each attempt. To run a board trial, connect a
single verified XCZU15 target, start hw_server, set `RC_SERVER` to its
XSDB URL and `NMA_BOARD_UART` to the board UART. Each invocation resets
the board and programs volatile PL state via JTAG. Run one at a time.

```powershell
python D:\nma_trial\gemm\run_board.py
python D:\nma_trial\inference\run_board.py
python D:\nma_trial\profile\run_board.py
```

For each command, use its fresh timestamped evidence directory. Assign
these directory paths to the PowerShell variables below. Never use
optimized Python for validation. Retain the raw captures locally.

```powershell
python summarize_gemm.py $gemmCapture
python summarize_inference.py $inferenceCapture
python summarize_profile.py $profileCapture (Join-Path $inferenceCapture inference_summary.json)
```

Repeat the GEMM board command separately for an independent second capture.
The profile linker wraps staging, submission and completion APIs. Only
unprofiled measurements should be used for headline speedups.

## Phase 13 opt-in trial

The [Phase 13 report](../../../docs/benchmark/phase13/) separates software
transaction counts from board measurements. Start with the verified package,
Vitis environment and matching GEMM BSP workspace described above. Choose a
new trial path outside both. From this directory in native Windows PowerShell:

```powershell
python build_phase13.py D:\nma13_trial --base D:\nma_trial\gemm\build
python D:\nma13_trial\run_board.py --preflight
```

Preflight has no board access. Verify the UART and single board first, then
set RC_SERVER and NMA_BOARD_UART as above. The next command resets the PS
and programs only volatile JTAG state. Preserve the emitted evidence directory
including build_status.json, run.json and both logs.

```powershell
python D:\nma13_trial\run_board.py
python summarize_inference.py $newCapture
```

This 75 MHz firmware accepts only the original RC1b XSA and clocks. It
rotates A53_REF, A53_NEON, M3, M3_DIRECT and five cumulative M3 experiments
across five warmups and 30 steady repetitions per model. Check 18 layer
validation records and 540 samples. All forwards check final outputs.
Timing covers the forward function with tensor staging and waits. Model
initialization, prepacking, output checking and UART logging are outside
the steady timer. Report the one-time prepack cost separately. Ratios
divide the reference median by each mode median, including values below 1.
Use the A53 timer for elapsed time and the PL clock for matrix counters.
