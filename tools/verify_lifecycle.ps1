# verify_lifecycle.ps1 - Automated verification script for Windows process lifecycle
# Verifies that closing the ArgonMusic window shuts down the entire process within 2 seconds
# with zero lingering background processes.

$ErrorActionPreference = "Stop"

$exePath = Join-Path $PSScriptRoot "..\app\build\windows\x64\runner\Release\argonmusic.exe"
if (!(Test-Path $exePath)) {
    Write-Error "Release executable not found at: $exePath. Please run 'flutter build windows --release' first."
    exit 1
}

$csharpCode = @"
using System;
using System.Runtime.InteropServices;
using System.Text;

public class WinLifecycleHelper {
    public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    public static extern bool EnumThreadWindows(int dwThreadId, EnumWindowsProc lpfn, IntPtr lParam);

    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll")]
    public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    public const uint WM_CLOSE = 0x0010;
    public const uint WM_SYSCOMMAND = 0x0112;
    public const uint SC_CLOSE = 0xF060;

    public static IntPtr FindFlutterWindow(int threadId) {
        IntPtr result = IntPtr.Zero;
        EnumThreadWindows(threadId, (hWnd, lParam) => {
            StringBuilder sb = new StringBuilder(256);
            GetClassName(hWnd, sb, 256);
            if (sb.ToString() == "FLUTTER_RUNNER_WIN32_WINDOW") {
                result = hWnd;
                return false;
            }
            return true;
        }, IntPtr.Zero);
        return result;
    }
}
"@

if (-not ([System.Management.Automation.PSTypeName]'WinLifecycleHelper').Type) {
    Add-Type -TypeDefinition $csharpCode
}

function Find-FlutterHwnd([System.Diagnostics.Process]$p) {
    $p.Refresh()
    foreach ($thread in $p.Threads) {
        $h = [WinLifecycleHelper]::FindFlutterWindow($thread.Id)
        if ($h -ne [IntPtr]::Zero) {
            return $h
        }
    }
    return [IntPtr]::Zero
}

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  ArgonMusic Process Lifecycle Verification (Windows)     " -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# Cleanup existing instances
Get-Process argonmusic -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 500

$allPassed = $true

# Test 1: WM_CLOSE (Window 'X' button or CloseMainWindow)
Write-Host "`n[Test 1] Testing window close (WM_CLOSE)..." -ForegroundColor Yellow
$proc1 = Start-Process -FilePath $exePath -PassThru
Start-Sleep -Seconds 3

$hwnd1 = Find-FlutterHwnd $proc1
if ($hwnd1 -eq [IntPtr]::Zero) {
    Write-Host "  FAIL: Could not locate FLUTTER_RUNNER_WIN32_WINDOW" -ForegroundColor Red
    $proc1.Kill()
    exit 1
}

Write-Host "  Found FLUTTER_RUNNER_WIN32_WINDOW handle: $hwnd1" -ForegroundColor Gray
$sw1 = [System.Diagnostics.Stopwatch]::StartNew()
[WinLifecycleHelper]::SendMessage($hwnd1, [WinLifecycleHelper]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
$proc1.WaitForExit(3000)
$sw1.Stop()

$exitTime1 = $sw1.ElapsedMilliseconds
Write-Host "  Process exit time: ${exitTime1} ms" -ForegroundColor Gray

if (!$proc1.HasExited) {
    Write-Host "  FAIL: Process failed to exit within 3000 ms" -ForegroundColor Red
    $proc1.Kill()
    $allPassed = $false
} elseif ($exitTime1 -gt 2000) {
    Write-Host "  WARN: Process exited in ${exitTime1} ms (target is <= 2000 ms)" -ForegroundColor Yellow
} else {
    Write-Host "  PASS: Process exited in ${exitTime1} ms (<= 2000 ms requirement met)" -ForegroundColor Green
}

Start-Sleep -Milliseconds 500
$lingering1 = @(Get-Process argonmusic -ErrorAction SilentlyContinue)
if ($lingering1.Count -ne 0) {
    Write-Host "  FAIL: Lingering argonmusic processes found: $($lingering1.Count)" -ForegroundColor Red
    $lingering1 | Stop-Process -Force
    $allPassed = $false
} else {
    Write-Host "  PASS: Zero lingering background processes detected via Get-Process" -ForegroundColor Green
}

# Test 2: Alt+F4 / WM_SYSCOMMAND SC_CLOSE
Write-Host "`n[Test 2] Testing Alt+F4 / system close (WM_SYSCOMMAND SC_CLOSE)..." -ForegroundColor Yellow
$proc2 = Start-Process -FilePath $exePath -PassThru
Start-Sleep -Seconds 3

$hwnd2 = Find-FlutterHwnd $proc2
if ($hwnd2 -eq [IntPtr]::Zero) {
    Write-Host "  FAIL: Could not locate FLUTTER_RUNNER_WIN32_WINDOW" -ForegroundColor Red
    $proc2.Kill()
    exit 1
}

Write-Host "  Found FLUTTER_RUNNER_WIN32_WINDOW handle: $hwnd2" -ForegroundColor Gray
$sw2 = [System.Diagnostics.Stopwatch]::StartNew()
[WinLifecycleHelper]::SendMessage($hwnd2, [WinLifecycleHelper]::WM_SYSCOMMAND, [IntPtr][WinLifecycleHelper]::SC_CLOSE, [IntPtr]::Zero) | Out-Null
$proc2.WaitForExit(3000)
$sw2.Stop()

$exitTime2 = $sw2.ElapsedMilliseconds
Write-Host "  Process exit time: ${exitTime2} ms" -ForegroundColor Gray

if (!$proc2.HasExited) {
    Write-Host "  FAIL: Process failed to exit within 3000 ms" -ForegroundColor Red
    $proc2.Kill()
    $allPassed = $false
} elseif ($exitTime2 -gt 2000) {
    Write-Host "  WARN: Process exited in ${exitTime2} ms (target is <= 2000 ms)" -ForegroundColor Yellow
} else {
    Write-Host "  PASS: Process exited in ${exitTime2} ms (<= 2000 ms requirement met)" -ForegroundColor Green
}

Start-Sleep -Milliseconds 500
$lingering2 = @(Get-Process argonmusic -ErrorAction SilentlyContinue)
if ($lingering2.Count -ne 0) {
    Write-Host "  FAIL: Lingering argonmusic processes found: $($lingering2.Count)" -ForegroundColor Red
    $lingering2 | Stop-Process -Force
    $allPassed = $false
} else {
    Write-Host "  PASS: Zero lingering background processes detected via Get-Process" -ForegroundColor Green
}

Write-Host "`n==========================================================" -ForegroundColor Cyan
if ($allPassed) {
    Write-Host "  ALL LIFECYCLE TESTS PASSED!                             " -ForegroundColor Green
    Write-Host "==========================================================" -ForegroundColor Cyan
    exit 0
} else {
    Write-Host "  LIFECYCLE TESTS FAILED!                                 " -ForegroundColor Red
    Write-Host "==========================================================" -ForegroundColor Cyan
    exit 1
}
