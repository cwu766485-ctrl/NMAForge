param([string]$Vivado = $env:VIVADO)

if (!$Vivado) {
    $Vivado = (Get-Command vivado -ErrorAction Stop).Source
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

& $Vivado -mode batch -source (Join-Path $scriptDir 'synth_ai_accel_ip.tcl')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

exit $LASTEXITCODE
