param(
    [Parameter(Mandatory=$true)][string]$BuildRoot,
    [ValidateRange(1,1440)][int]$MaxChecks=144,
    [ValidateRange(1,60)][int]$IntervalMinutes=5
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path -LiteralPath $BuildRoot).Path
$lock=[IO.File]::Open((Join-Path $root 'monitor.lock'),'OpenOrCreate','ReadWrite','None')
try {
    for($i=1;$i -le $MaxChecks;$i++) {
        $os=Get-CimInstance Win32_OperatingSystem
        $processes=@(Get-CimInstance Win32_Process)
        $ids=@($processes | Where-Object {$_.Name -eq 'vivado.exe' -and $_.CommandLine -like "*$root*"} | ForEach-Object {$_.ProcessId})
        do {
            $new=@($processes | Where-Object {$_.ParentProcessId -in $ids -and $_.ProcessId -notin $ids} | ForEach-Object {$_.ProcessId})
            $ids+=@($new)
        } while($new.Count -gt 0)
        $procs=@($processes | Where-Object {$_.ProcessId -in $ids -and $_.Name -eq 'vivado.exe'} | Select ProcessId,KernelModeTime,UserModeTime,WorkingSetSize,PeakWorkingSetSize,PrivatePageCount,ReadTransferCount,WriteTransferCount)
        $files=@(Get-ChildItem "$root\board.log","$root\board\cimforge_board.runs\*\runme.log","$root\board\cimforge_board.runs\impl_1\*.vdi","$root\board\cimforge_board.runs\impl_1\*.dcp" -ErrorAction SilentlyContinue | Select FullName,Length,LastWriteTimeUtc)
        $route=Get-ChildItem "$root\board\cimforge_board.runs\impl_1\*.vdi" -ErrorAction SilentlyContinue | Select -First 1
        $last=@()
        if($route){$last=@(Select-String -LiteralPath $route.FullName -Pattern 'Number of Nodes with overlaps|Intermediate Timing Summary|congestion|Phase [0-9]' | Select -Last 6 | ForEach-Object {$_.Line})}
        $state=if(Test-Path "$root\board.exit"){'BUILD_EXIT_REVIEW'}elseif($i -eq $MaxChecks){'MONITOR_LIMIT_REVIEW'}else{'RUNNING'}
        $record=[ordered]@{time=(Get-Date).ToString('o');check=$i;state=$state;free_physical_kib=$os.FreePhysicalMemory;free_virtual_kib=$os.FreeVirtualMemory;processes=$procs;files=$files;route=$last;disk_free=(Get-Item $root).PSDrive.Free}
        $record|ConvertTo-Json -Depth 6 -Compress|Add-Content "$root\monitor.jsonl" -Encoding UTF8
        $record|ConvertTo-Json -Depth 6|Set-Content "$root\monitor_status.json" -Encoding UTF8
        # A timeout or quiet log alone cannot establish a hung implementation.
        # The controller reviews CPU, IO, memory and routing progress before acting.
        if($state -ne 'RUNNING'){break}
        Start-Sleep -Seconds ($IntervalMinutes*60)
    }
}finally{$lock.Dispose()}
