param(
    [Parameter(Mandatory=$true)][string]$VendorXpr,
    [Parameter(Mandatory=$true)][string]$Vivado,
    [switch]$Execute
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$vendor = Get-Item -LiteralPath $VendorXpr
$tool = Get-Item -LiteralPath $Vivado
$revision = (Get-Content -LiteralPath (Join-Path $root 'source_revision.txt') -Raw).Trim()
if ($revision -ne '51a28a9ad1a175d5923bc6cc15affbcaaed1bb88') {
    throw 'Unexpected staged revision'
}
if ($vendor.Extension -ne '.xpr' -or
    !(Select-String -LiteralPath $vendor.FullName -SimpleMatch 'xczu15eg-ffvb1156-2-i' -Quiet)) {
    throw 'Expected a private working copy of an XCZU15EG vendor reference XPR'
}
$bd = @(Get-ChildItem -LiteralPath (Join-Path $vendor.DirectoryName ($vendor.BaseName + '.srcs')) -Recurse -Filter design_1.bd -File)
if ($bd.Count -ne 1) { throw 'Expected a unique design_1.bd in the vendor source tree' }
$script = Join-Path $root 'src\fpga\xczu15eg\scripts\build_board.tcl'
$driver = Join-Path $root 'routed-reports.tcl'
$monitor = Join-Path $root 'src\fpga\xczu15eg\scripts\monitor_implementation.ps1'
$null = Get-Item -LiteralPath $script, $driver, $monitor
if (!$Execute) {
    Write-Output "Preflight file checks passed for $revision. No Vivado launched."
    exit 0
}
if ($root -notmatch '^[A-Za-z]:\\') { throw 'Use a native Windows stage directory' }

$lock = [IO.File]::Open((Join-Path ([IO.Path]::GetTempPath()) 'nmaforge-vivado-single.lock'),
    'OpenOrCreate', 'ReadWrite', 'None')
$watch = $null
$pushed = $false
try {
    if (Get-Process -Name vivado -ErrorAction SilentlyContinue) {
        throw 'A Vivado process is already active. Review it before launching.'
    }
    if (Test-Path -LiteralPath (Join-Path $root 'board.attempted')) {
        throw 'This stage already attempted a build. Review the evidence before deciding on a new stage.'
    }
    if (Test-Path -LiteralPath (Join-Path $root 'board')) {
        throw 'The board output directory is occupied. Use a clean stage.'
    }

    # Clear inherited build knobs so this is a fresh, non-incremental run.
    Get-ChildItem Env:NMAFORGE_* | ForEach-Object {
        Remove-Item -LiteralPath ('Env:' + $_.Name)
    }
    Remove-Item Env:SPAD_WORDS_PER_BANK, Env:CIMFORGE_VENDOR_XPR -ErrorAction SilentlyContinue
    $env:NMAFORGE_PROFILE = 'zu15eg_bringup_128k'
    $env:NMAFORGE_PL_FREQ_MHZ = '100'
    $env:NMAFORGE_ENABLE_ILA = '1'
    $env:NMAFORGE_VIVADO_THREADS = '2'
    $env:NMAFORGE_PLACE_DIRECTIVE = 'AltSpreadLogic_high'
    $env:NMAFORGE_PHYS_OPT_DIRECTIVE = 'Explore'
    $env:NMAFORGE_ROUTE_DIRECTIVE = 'Default'
    $env:NMAFORGE_VENDOR_XPR = $vendor.FullName
    $env:NMAFORGE_BOARD_BUILD = Join-Path $root 'board'

    Push-Location -LiteralPath $root
    $pushed = $true
    (Get-Date).ToString('o') | Set-Content board.attempted
    $exitCode = 1
    try {
        $watch = Start-Job -ScriptBlock {
            param($MonitorScript, $BuildRoot)
            & $MonitorScript -BuildRoot $BuildRoot -MaxChecks 144 -IntervalMinutes 5
        } -ArgumentList $monitor, $root
        & $tool.FullName -mode batch -source $driver -log (Join-Path $root 'board.log') -journal (Join-Path $root 'board.jou')
        $exitCode = $LASTEXITCODE
    } finally {
        $exitCode | Set-Content board.exit
    }
    Write-Output "Vivado exit code $exitCode. Review routed timing, constraints, route status and DRC."
    exit $exitCode
} finally {
    try {
        if ($watch) {
            Stop-Job -Job $watch
            Receive-Job -Job $watch -ErrorAction Continue
            Remove-Job -Job $watch
        }
    } finally {
        if ($pushed) { Pop-Location }
        $lock.Dispose()
    }
}
