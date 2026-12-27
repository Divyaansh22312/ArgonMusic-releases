Add-Type -TypeDefinition @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;

public class WinPerf {
    [DllImport("user32.dll")]
    public static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
}
"@

$releaseExe = "D:\argonmusic\app\build\windows\x64\runner\Release\argonmusic.exe"

Write-Output "--- ArgonMusic Stage 1 Performance Baseline Measurement ---"

# 1. Cold Start
$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$process = Start-Process -FilePath $releaseExe -PassThru
while ($process.MainWindowHandle -eq 0 -and $stopwatch.ElapsedMilliseconds -lt 15000) {
    Start-Sleep -Milliseconds 25
    $process.Refresh()
}
$coldStartMs = $stopwatch.ElapsedMilliseconds
Write-Output "Cold Start: $coldStartMs ms"

# Settle down
Start-Sleep -Seconds 5
$process.Refresh()

# 2. Idle State Sampling (10 seconds)
$cpuStart = $process.TotalProcessorTime
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$samplesWorkingSet = @()
$samplesPrivateBytes = @()

for ($i = 0; $i -lt 10; $i++) {
    Start-Sleep -Seconds 1
    $process.Refresh()
    $samplesWorkingSet += ($process.WorkingSet64 / 1MB)
    $samplesPrivateBytes += ($process.PrivateMemorySize64 / 1MB)
}
$cpuElapsedSec = ($process.TotalProcessorTime - $cpuStart).TotalSeconds
$wallElapsedSec = $sw.Elapsed.TotalSeconds
$idleCpuPercent = ($cpuElapsedSec / ($wallElapsedSec * [Environment]::ProcessorCount)) * 100

$avgIdleWs = ($samplesWorkingSet | Measure-Object -Average).Average
$avgIdlePriv = ($samplesPrivateBytes | Measure-Object -Average).Average

Write-Output "Idle Working Set: $([Math]::Round($avgIdleWs, 2)) MB"
Write-Output "Idle Private Bytes: $([Math]::Round($avgIdlePriv, 2)) MB"
Write-Output "Idle CPU: $([Math]::Round($idleCpuPercent, 3))%"

# Clean up initial process
Stop-Process -Id $process.Id -Force
Start-Sleep -Seconds 2
