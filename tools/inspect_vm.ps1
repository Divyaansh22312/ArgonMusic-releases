$releaseExe = "D:\argonmusic\app\build\windows\x64\runner\Release\argonmusic.exe"
$proc = Start-Process -FilePath $releaseExe -PassThru
Start-Sleep -Seconds 3

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public class VmInspector {
    [StructLayout(LayoutKind.Sequential)]
    public struct MEMORY_BASIC_INFORMATION {
        public IntPtr BaseAddress;
        public IntPtr AllocationBase;
        public uint AllocationProtect;
        public ushort PartitionId;
        public IntPtr RegionSize;
        public uint State;
        public uint Protect;
        public uint Type;
    }

    [DllImport("kernel32.dll")]
    public static extern int VirtualQueryEx(IntPtr hProcess, IntPtr lpAddress, out MEMORY_BASIC_INFORMATION lpBuffer, uint dwLength);
}
"@

$hProc = $proc.Handle
$address = [IntPtr]::Zero
$mbi = New-Object VmInspector+MEMORY_BASIC_INFORMATION
$mbiSize = [System.Runtime.InteropServices.Marshal]::SizeOf($mbi)

$committedByType = @{}
$largeRegions = @()

while ([VmInspector]::VirtualQueryEx($hProc, $address, [ref]$mbi, $mbiSize) -ne 0) {
    if ($mbi.State -eq 0x1000) { # MEM_COMMIT
        $typeStr = switch ($mbi.Type) {
            0x20000 { "MEM_PRIVATE" }
            0x40000 { "MEM_MAPPED" }
            0x1000000 { "MEM_IMAGE" }
            Default { "OTHER" }
        }
        $sz = [int64]$mbi.RegionSize
        if (-not $committedByType.ContainsKey($typeStr)) {
            $committedByType[$typeStr] = 0
        }
        $committedByType[$typeStr] += $sz
        if ($sz -ge 10MB) {
            $largeRegions += [PSCustomObject]@{
                Address = "0x{0:X}" -f [int64]$mbi.BaseAddress
                SizeMb = [Math]::Round($sz / 1MB, 2)
                Type = $typeStr
                Protect = "0x{0:X}" -f $mbi.Protect
            }
        }
    }
    $address = [IntPtr]([int64]$mbi.BaseAddress + [int64]$mbi.RegionSize)
}

Write-Output "Committed Memory by Type:"
foreach ($k in $committedByType.Keys) {
    Write-Output "  $k : $([Math]::Round($committedByType[$k] / 1MB, 2)) MB"
}

Write-Output "`nCommitted Regions >= 10 MB:"
$largeRegions | Format-Table -AutoSize

Stop-Process -Id $proc.Id -Force
