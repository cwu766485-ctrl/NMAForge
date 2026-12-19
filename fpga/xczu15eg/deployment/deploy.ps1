param(
  [ValidateSet('Preflight','DryRun','Bringup','Models','Benchmark')][string]$Mode='Preflight',
  [ValidateSet('M0','M3','M4')][string]$Runtime='M3',
  [string]$PackageDir=(Split-Path -Parent $PSScriptRoot), [string]$Profile='zu15eg_bringup',
  [int]$Frequency=100, [int]$Spad=0, [string]$Port, [string]$HwServer='tcp:127.0.0.1:3121',
  [string]$ToolDir, [string]$Xsct, [string]$Nm, [int]$TimeoutSeconds=600, [string]$Out='deployment_runs',
  [string]$Python='python'
)
$ErrorActionPreference='Stop'
$cli=@((Join-Path $PSScriptRoot 'deploy.py'),'--mode',$Mode,'--runtime',$Runtime,'--package',$PackageDir,'--profile',$Profile,'--freq',"$Frequency",'--hw-server',$HwServer,'--timeout',"$TimeoutSeconds",'--out',$Out)
if($Spad){$cli+=@('--spad',"$Spad")}; if($Port){$cli+=@('--port',$Port)}; if($ToolDir){$cli+=@('--tool-dir',$ToolDir)}; if($Xsct){$cli+=@('--xsct',$Xsct)}; if($Nm){$cli+=@('--nm',$Nm)}
& $Python @cli
exit $LASTEXITCODE
