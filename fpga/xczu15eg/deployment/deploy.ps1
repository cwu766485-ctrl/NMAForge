param(
  [ValidateSet('Preflight','DryRun','Bringup','Models','Benchmark','Stability')][string]$Mode='Preflight',
  [ValidateSet('M0','M3','M4')][string]$Runtime='M3',
  [string]$PackageDir=(Split-Path -Parent $PSScriptRoot), [string]$Profile,
  [int]$Frequency=0, [int]$Spad=0, [string]$Port, [string]$HwServer='tcp:127.0.0.1:3121',
  [string]$ToolDir=$env:VITIS_ROOT, [string]$Xsct, [string]$Nm, [int]$TimeoutSeconds=1800, [string]$Out='deployment_runs',
  [int]$Baud=115200, [int]$Repeats=100, [int]$ColdRuns=1, [string]$Python
)
$ErrorActionPreference='Stop'
if (!$Python) {
    $cmd=Get-Command python -ErrorAction SilentlyContinue
    if ($cmd) { $Python=$cmd.Source }
    elseif ($ToolDir) {
        $roots=@((Join-Path $ToolDir 'tps\win64'),(Join-Path (Split-Path -Parent $ToolDir) 'tps\win64'))
        foreach($r in $roots){
            foreach($d in (Get-ChildItem -Path $r -Filter 'python-*' -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)){
                $candidate=Join-Path $d.FullName 'python.exe'
                if(Test-Path -LiteralPath $candidate){$Python=$candidate;break}
            }
            if($Python){break}
        }
    }
    if(!$Python){throw 'Python 3.10+ or the Vitis bundled Python is required; set -Python or -ToolDir'}
}
$cli=@((Join-Path $PSScriptRoot 'deploy.py'),'--mode',$Mode,'--runtime',$Runtime,'--package',$PackageDir,'--hw-server',$HwServer,'--timeout',"$TimeoutSeconds",'--baud',"$Baud",'--out',$Out,'--repeats',"$Repeats",'--cold-runs',"$ColdRuns")
if($PSBoundParameters.ContainsKey('Profile')){$cli+=@('--profile',$Profile)}; if($PSBoundParameters.ContainsKey('Frequency')){$cli+=@('--freq',"$Frequency")}; if($PSBoundParameters.ContainsKey('Spad')){$cli+=@('--spad',"$Spad")}; if($Port){$cli+=@('--port',$Port)}; if($ToolDir){$cli+=@('--tool-dir',$ToolDir)}; if($Xsct){$cli+=@('--xsct',$Xsct)}; if($Nm){$cli+=@('--nm',$Nm)}
& $Python @cli
exit $LASTEXITCODE
