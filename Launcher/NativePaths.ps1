#requires -Version 5.1
# Legacy MAME Lua/JSON readers need ASCII paths. Windows resolves these temporary
# per-user DOS aliases with Unicode APIs; no files are moved or copied.
function New-NativePathAlias([string]$Directory, $Aliases) {
    $source = [IO.Path]::GetFullPath($Directory).TrimEnd('\')
    foreach ($alias in $Aliases) {
        if ($source.Equals($alias.source, [StringComparison]::OrdinalIgnoreCase)) { return $alias.device + '\' }
    }
    if ($source -notmatch '[^\x00-\x7f]') { return $source }
    if (-not ('StgNativePaths' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class StgNativePaths {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    public static extern bool DefineDosDeviceW(uint flags, string device, string target);
    [DllImport("kernel32.dll")] public static extern uint GetLogicalDrives();
}
'@
    }
    $target = if ($source.StartsWith('\\')) { '\??\UNC\' + $source.TrimStart('\') } else { '\??\' + $source }
    $mutex = New-Object Threading.Mutex($false, 'Local\STGAssistant.NativePaths')
    $held = $false
    try {
        $held = $mutex.WaitOne(10000)
        if (-not $held) { throw '创建中文路径兼容入口超时。' }
        $used = [StgNativePaths]::GetLogicalDrives()
        foreach ($index in 25..3) {
            if (($used -band (1 -shl $index)) -ne 0) { continue }
            $device = [string][char](65 + $index) + ':'
            if (-not [StgNativePaths]::DefineDosDeviceW(9, $device, $target)) {
                throw (New-Object ComponentModel.Win32Exception([Runtime.InteropServices.Marshal]::GetLastWin32Error()))
            }
            [void]$Aliases.Add([pscustomobject]@{ source=$source; device=$device; target=$target })
            return $device + '\'
        }
        throw '没有可用盘符创建中文路径兼容入口，请释放一个临时盘符后重试。'
    }
    finally {
        if ($held) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}

function ConvertTo-NativePath([string]$Path, $Aliases) {
    $full = [IO.Path]::GetFullPath($Path)
    foreach ($alias in ($Aliases | Sort-Object { $_.source.Length } -Descending)) {
        if ($full.Equals($alias.source, [StringComparison]::OrdinalIgnoreCase)) { return $alias.device + '\' }
        if ($full.StartsWith($alias.source + '\', [StringComparison]::OrdinalIgnoreCase)) {
            return $alias.device + $full.Substring($alias.source.Length)
        }
    }
    return $full
}

function Remove-NativePathAliases($Aliases) {
    foreach ($alias in @($Aliases)) {
        if (-not [StgNativePaths]::DefineDosDeviceW(15, $alias.device, $alias.target)) {
            Write-Warning ('临时路径入口未能释放：' + $alias.device)
        }
    }
}
