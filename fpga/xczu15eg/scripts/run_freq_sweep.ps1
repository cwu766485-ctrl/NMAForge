param([string]$Vivado = $env:VIVADO)

if (!$Vivado) {
    $Vivado = (Get-Command vivado -ErrorAction Stop).Source
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
& $Vivado -mode batch -source (Join-Path $scriptDir 'synth_freq_sweep.tcl')
exit $LASTEXITCODE
