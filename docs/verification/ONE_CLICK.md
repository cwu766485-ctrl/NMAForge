# ZU15EG deployment from an extracted release

Use an archive with `release_status: PASS` in `V1_11_BUILD_MANIFEST.json`. The
75 MHz RC1 debug archive is an independently frozen matching build. RC1b and
100 MHz RC2 add paired A53 measurements when released. The manifest provides the
configured PL clock, SPAD size, profile, and hardware/software source commits.

## Windows

Open PowerShell in the extracted package. Set the actual tool installation and
UART port. Offline preflight and dry run do not touch hardware.

```powershell
$env:VITIS_ROOT='D:\AMDDesignTools\2026.1\Vitis'
$env:NMA_UART='COM4' # replace with the enumerated board UART
function Invoke-Nma([string]$Mode,[string]$Runtime='M3',[int]$ColdRuns=1) {
    & .\deploy\deploy.ps1 -Mode $Mode -Runtime $Runtime -ColdRuns $ColdRuns `
        -ToolDir $env:VITIS_ROOT -Port $env:NMA_UART
    if ($LASTEXITCODE -ne 0) { throw "Stopped at $Mode / $Runtime" }
}
Invoke-Nma Preflight
Invoke-Nma DryRun
```

Once the repaired, correctly powered target is connected, execute the remaining
commands in order. They program volatile JTAG state only.

```powershell
Invoke-Nma Bringup M0 3
Invoke-Nma Models M0
Invoke-Nma Models M3
Invoke-Nma Benchmark M3
Invoke-Nma Stability M3 3
```

The last command runs 100 alternating GPT-2 and ViT checks per JTAG reset.
Each of three restart epochs has separate nonce-bound UART and JTAG logs. The
optional `Invoke-Nma Models M4` provides the experimental comparison.

The original RC1 wrapper needs explicit `-Profile zu15eg_bringup_128k
-Frequency 75 -Spad 131072`; it supports the six bring-up stages, Models and the
original single-run Benchmark protocol. Use RC1b/RC2 for paired A53 data and
Stability. A stage failure stops the sequence before subsequent measurements.

## Linux

From the extracted release, run the same phases with the Linux wrapper:

```bash
./deploy/deploy.sh --mode Preflight --tool-dir "$VITIS_ROOT"
./deploy/deploy.sh --mode DryRun --tool-dir "$VITIS_ROOT"
# After connecting and confirming the repaired target:
./deploy/deploy.sh --mode Bringup --runtime M0 --cold-runs 3 --tool-dir "$VITIS_ROOT" --port "$NMA_UART"
./deploy/deploy.sh --mode Models --runtime M0 --tool-dir "$VITIS_ROOT" --port "$NMA_UART"
./deploy/deploy.sh --mode Models --runtime M3 --tool-dir "$VITIS_ROOT" --port "$NMA_UART"
./deploy/deploy.sh --mode Benchmark --runtime M3 --tool-dir "$VITIS_ROOT" --port "$NMA_UART"
./deploy/deploy.sh --mode Stability --runtime M3 --cold-runs 3 --tool-dir "$VITIS_ROOT" --port "$NMA_UART"
```

`Benchmark` retains the original instrumented `RC_BENCH` results and adds five
workloads with CPU, M0 and M3. Each path has a checked initial timed sample,
five warmups and thirty paired steady-state samples. The output directory
contains nonce-bound logs, `all_samples.csv`, `paired_samples.csv`, `kernel.csv`
and `paired_summary.json` only after complete validation. The A53 timestamp
frequency converts wall ticks. The configured PL frequency converts matrix
busy cycles. Pure CPU GEMM versus device matrix busy and full GEMM operation
speedups are separate metrics. Model ratios include required runtime staging,
cache maintenance, computation and result retrieval. No board measurements
exist until these commands actually execute on the target.
