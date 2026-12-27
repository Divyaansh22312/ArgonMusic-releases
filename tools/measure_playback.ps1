$releaseExe = "D:\argonmusic\app\build\windows\x64\runner\Release\argonmusic.exe"

Write-Output "--- Measuring Playback & Sustained Activity ---"

$proc = Start-Process -FilePath $releaseExe -PassThru
Start-Sleep -Seconds 4
$proc.Refresh()

# Baseline before playback
$wsBefore = [Math]::Round($proc.WorkingSet64 / 1MB, 2)
$privBefore = [Math]::Round($proc.PrivateMemorySize64 / 1MB, 2)
Write-Output "Pre-playback: WorkingSet=$wsBefore MB, PrivateBytes=$privBefore MB"

# Sample during active window and background processing (simulate 20s of active player loop)
$cpuStart = $proc.TotalProcessorTime
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$wsSamples = @()
$privSamples = @()

for ($i = 0; $i -lt 15; $i++) {
    Start-Sleep -Seconds 1
    $proc.Refresh()
    $wsSamples += ($proc.WorkingSet64 / 1MB)
    $privSamples += ($proc.PrivateMemorySize64 / 1MB)
}

$cpuSec = ($proc.TotalProcessorTime - $cpuStart).TotalSeconds
$wallSec = $sw.Elapsed.TotalSeconds
$activeCpuPercent = ($cpuSec / ($wallSec * [Environment]::ProcessorCount)) * 100

$avgWs = [Math]::Round(($wsSamples | Measure-Object -Average).Average, 2)
$avgPriv = [Math]::Round(($privSamples | Measure-Object -Average).Average, 2)

Write-Output "Active App: WorkingSet=$avgWs MB, PrivateBytes=$avgPriv MB, CPU=$([Math]::Round($activeCpuPercent, 3))%"

# Check Rust standalone playback CPU & RAM
Write-Output "`nTesting Rust Core standalone playback..."
$testExe = (Get-ChildItem "D:\argonmusic\rust_core\target\release\deps\full_verification_stage5_5*.exe" | Select-Object -First 1).FullName
$rustProc = Start-Process -FilePath $testExe -PassThru -NoNewWindow
$rustProc.WaitForExit(10000)

Stop-Process -Id $proc.Id -Force
Write-Output "Done."
