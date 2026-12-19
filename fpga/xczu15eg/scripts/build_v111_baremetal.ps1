param(
    [string]$Xsct = $env:XSCT,
    [string]$VitisRoot = $env:VITIS_ROOT
)

if (!$Xsct) {
    $Xsct = (Get-Command xsct -ErrorAction Stop).Source
}
if (!$VitisRoot) {
    $VitisRoot = Split-Path (Split-Path $Xsct -Parent) -Parent
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$fpgaDir = Split-Path -Parent $scriptDir
$buildRoot = [IO.Path]::GetFullPath((Join-Path $fpgaDir 'build'))
$outputDir = [IO.Path]::GetFullPath((Join-Path $buildRoot 'baremetal_v111'))
if (!$outputDir.StartsWith($buildRoot + [IO.Path]::DirectorySeparatorChar,
                          [StringComparison]::OrdinalIgnoreCase)) {
    throw "Refusing to replace software output outside FPGA build root: $outputDir"
}
if (Test-Path -LiteralPath $outputDir) {
    throw "Existing output directory; select a new build path before rebuilding: $outputDir"
}

& $Xsct (Join-Path $scriptDir 'generate_v111_app.tcl')
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
$toolchain = Join-Path $VitisRoot 'gnu\aarch64\nt\aarch64-none\bin'
$finalApp = Join-Path $outputDir 'nma_v111_fpga_app.elf'
$finalFsbl = Join-Path $outputDir 'cimforge_fsbl.elf'
if (!(Test-Path $finalApp) -or !(Test-Path $finalFsbl)) {
    throw "HSI did not generate expected V1.11 ELFs under $outputDir"
}

$readelf = Join-Path $toolchain 'aarch64-none-elf-readelf.exe'
$segments = & $readelf -l $finalApp
if ($LASTEXITCODE -ne 0 -or !($segments -match 'Entry point 0x[1-9a-fA-F]')) {
    throw "Unable to verify V1.11 ELF load address"
}
$segments | Set-Content -LiteralPath (Join-Path $outputDir 'nma_v111_fpga_app.readelf.txt')
Write-Host "Generated $finalFsbl"
Write-Host "Generated $finalApp"
