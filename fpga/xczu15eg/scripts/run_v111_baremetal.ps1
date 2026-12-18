param(
    [string]$Xsct = $env:XSCT,
    [string]$VitisRoot = $env:VITIS_ROOT,
    [string]$Port = 'COM11',
    [int]$Baud = 115200,
    [int]$TimeoutSeconds = 300
)

if (!$Xsct) {
    $Xsct = (Get-Command xsct -ErrorAction Stop).Source
}
if (!$VitisRoot) {
    $VitisRoot = Split-Path (Split-Path $Xsct -Parent) -Parent
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$fpgaDir = Split-Path -Parent $scriptDir
$repoRoot = Split-Path -Parent (Split-Path -Parent $fpgaDir)
$uartLog = Join-Path $fpgaDir 'build\board\v111_uart.log'
$jtagLog = Join-Path $fpgaDir 'build\board\v111_jtag.log'
$benchMd = Join-Path $fpgaDir 'build\board\v111_fpga_bench_report.md'

$env:NMAFORGE_APP = Join-Path $fpgaDir 'build\baremetal_v111\nma_v111_fpga_app.elf'
$env:NMAFORGE_FSBL = Join-Path $fpgaDir 'build\baremetal_v111\cimforge_fsbl.elf'
$env:NMAFORGE_JTAG_LOG = $jtagLog
$env:NMAFORGE_RUN_TIMEOUT_S = [string]$TimeoutSeconds
if (!$env:NMAFORGE_NM) {
    $env:NMAFORGE_NM = Join-Path $VitisRoot 'gnu\aarch64\nt\aarch64-none\bin\aarch64-none-elf-nm.exe'
}

$serialJob = Start-Job -ArgumentList $Port,$Baud,$TimeoutSeconds -ScriptBlock {
    param($PortName, $BaudRate, $Timeout)
    $serial = [IO.Ports.SerialPort]::new(
        $PortName, $BaudRate, [IO.Ports.Parity]::None, 8, [IO.Ports.StopBits]::One)
    $serial.ReadTimeout = 500
    $serial.NewLine = "`n"
    try {
        $serial.Open()
        $deadline = [DateTime]::UtcNow.AddSeconds($Timeout)
        while ([DateTime]::UtcNow -lt $deadline) {
            try {
                $line = $serial.ReadLine().TrimEnd("`r")
                Write-Output $line
                if ($line -match '^(PASS|FAIL): NMAForge V1\.11 FPGA') { break }
            } catch [TimeoutException] {
            }
        }
    } finally {
        if ($serial.IsOpen) { $serial.Close() }
        $serial.Dispose()
    }
}
Start-Sleep -Milliseconds 500

& $Xsct (Join-Path $scriptDir 'jtag_run_baremetal.tcl')
$xsctStatus = $LASTEXITCODE
$jtagFailedEarly = (Test-Path $jtagLog) -and
    (Select-String -Quiet -Path $jtagLog -Pattern '^CIMFORGE_BAREMETAL_FAIL=')
if ($jtagFailedEarly) {
    Stop-Job -Job $serialJob
} else {
    Wait-Job -Job $serialJob -Timeout $TimeoutSeconds | Out-Null
}
$serialOutput = @(Receive-Job -Job $serialJob)
Remove-Job -Job $serialJob -Force
$serialOutput | Set-Content -LiteralPath $uartLog
$serialOutput | ForEach-Object { Write-Host $_ }

$jtagPassed = (Test-Path $jtagLog) -and
    (Select-String -Quiet -Path $jtagLog -Pattern '^CIMFORGE_BAREMETAL_PASS$')
$uartPassed = $serialOutput -match '^PASS: NMAForge V1\.11 FPGA'
if ($xsctStatus -ne 0 -or !$jtagPassed -or !$uartPassed) {
    Write-Error "NMAForge V1.11 FPGA validation failed; inspect $jtagLog and $uartLog"
    exit 1
}

$parser = Join-Path $repoRoot 'sw\tools\parse_fpga_bench.py'
if ((Get-Command python -ErrorAction SilentlyContinue) -and (Test-Path $parser)) {
    & python $parser $uartLog --out $benchMd
    Write-Host "Generated FPGA benchmark report: $benchMd"
}
exit 0
