$releaseExe = "D:\argonmusic\app\build\windows\x64\runner\Release\argonmusic.exe"

Write-Output "=== Starting ArgonMusic Release Benchmark ==="

# Cold Start Measurement
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$proc = Start-Process -FilePath $releaseExe -PassThru
$coldStartMs = 0

# Wait for MainWindowHandle to be populated and responsive
while ($proc.MainWindowHandle -eq 0 -and $sw.ElapsedMilliseconds -lt 10000) {
    Start-Sleep -Milliseconds 50
    $proc.Refresh()
}
$coldStartMs = $sw.ElapsedMilliseconds
Write-Output "Cold start time: $coldStartMs ms"

# Let the process settle into idle state (3 seconds)
Start-Sleep -Seconds 3
$proc.Refresh()

# Measure Idle Memory & CPU over 5 seconds
$prevCpu = $proc.TotalProcessorTime
$swCpu = [System.Diagnostics.Stopwatch]::StartNew()
Start-Sleep -Seconds 5
$proc.Refresh()
$cpuUsedSec = ($proc.TotalProcessorTime - $prevCpu).TotalSeconds
$elapsedSec = $swCpu.Elapsed.TotalSeconds
$idleCpuPercent = ($cpuUsedSec / ($elapsedSec * [Environment]::ProcessorCount)) * 100

$workingSetMb = [Math]::Round($proc.WorkingSet64 / 1MB, 2)
$privateBytesMb = [Math]::Round($proc.PrivateMemorySize64 / 1MB, 2)
$pagedMemoryMb = [Math]::Round($proc.PagedMemorySize64 / 1MB, 2)

Write-Output "Idle Metrics:"
Write-Output "  Working Set (RAM): $workingSetMb MB"
Write-Output "  Private Bytes: $privateBytesMb MB"
Write-Output "  Paged Memory: $pagedMemoryMb MB"
Write-Output "  Idle CPU: $([Math]::Round($idleCpuPercent, 2))%"

# Check loaded modules breakdown
Write-Output "`n=== Memory Module Breakdown ==="
$modules = $proc.Modules | Select-Object ModuleName, Size, FileName
$flutterDll = $modules | Where-Object { $_.ModuleName -like "*flutter_windows*" }
$rustDll = $modules | Where-Object { $_.ModuleName -like "*rust_core*" }
$sqliteDll = $modules | Where-Object { $_.ModuleName -like "*sqlite3*" }
$mainExe = $modules | Where-Object { $_.ModuleName -like "*argonmusic.exe*" }

Write-Output "  flutter_windows.dll: $([Math]::Round($flutterDll.Size / 1MB, 2)) MB mapped"
Write-Output "  rust_core.dll: $([Math]::Round($rustDll.Size / 1MB, 2)) MB mapped"
Write-Output "  sqlite3.dll: $([Math]::Round($sqliteDll.Size / 1MB, 2)) MB mapped"
Write-Output "  argonmusic.exe (AOT code/data): $([Math]::Round($mainExe.Size / 1MB, 2)) MB mapped"

# Terminate benchmark process cleanly
Stop-Process -Id $proc.Id -Force
Write-Output "`n=== Benchmark Complete ==="
