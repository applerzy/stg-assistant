#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Emulator,
    [ValidatePattern('^[a-z0-9_]+$')][string]$GameId = 'aerofgtab',
    [switch]$ChooseEmulator,
    [switch]$NonInteractive,
    [switch]$PrepareOnly,
    [switch]$NoAutoBomb,
    [switch]$SmallHitbox,
    [switch]$ShowHitpoint
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'NativePaths.ps1')
$pathAliases = New-Object Collections.ArrayList
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
$root = Split-Path -Parent $PSScriptRoot
if ($env:AUTO_BOMB_ROOT) { $root = $env:AUTO_BOMB_ROOT }
$data = Join-Path $root 'Data'
$title = 'aerofgt Auto_Bomb'
$isWindowsHost = $env:OS -eq 'Windows_NT'
$lock = $null

function Quote-ProcessArgument([string]$Value) {
    # Windows CommandLineToArgv/MSVCRT quoting, including a trailing backslash.
    return '"' + [regex]::Replace(
        [regex]::Replace($Value, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
}

function Read-EmulatorInfo([string]$Executable, [string]$Mode) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Executable
    $info.Arguments = $Mode
    $configPlugins = Join-Path (Split-Path -Parent $Executable) 'plugins'
    if (Test-Path -LiteralPath (Join-Path $configPlugins 'cheat\init.lua')) {
        $info.Arguments = '-noplugins -pluginspath ' + (Quote-ProcessArgument (ConvertTo-NativePath $configPlugins $pathAliases)) + ' ' + $Mode
    }
    $info.WorkingDirectory = ConvertTo-NativePath (Split-Path -Parent $Executable) $pathAliases
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $probe = New-Object System.Diagnostics.Process
    $probe.StartInfo = $info
    try {
        if (-not $probe.Start()) { throw '无法读取模拟器配置。' }
        $stdout = $probe.StandardOutput.ReadToEndAsync()
        $stderr = $probe.StandardError.ReadToEndAsync()
        if (-not $probe.WaitForExit(10000)) {
            $probe.Kill()
            $probe.WaitForExit()
            throw ('模拟器未响应 ' + $Mode + '；请选择实际的 ARCADE/MAME EXE，而不是整合包启动器。')
        }
        $text = $stdout.GetAwaiter().GetResult()
        $err = $stderr.GetAwaiter().GetResult()
        if ($probe.ExitCode -ne 0) { throw ('无法读取模拟器配置：' + $err) }
        return $text
    }
    finally { $probe.Dispose() }
}

function Read-EmulatorConfig([string]$Executable) {
    $text = Read-EmulatorInfo $Executable '-showconfig'
    $match = [regex]::Match($text, '(?m)^cfg_directory\s+(.+?)\s*$')
    if (-not $match.Success) { throw '所选程序没有返回 MAME 配置，无法按此方式启动。' }
    return $match.Groups[1].Value.Trim().Trim('"')
}

function Resolve-EmulatorDriver([string]$Executable, $Manifest) {
    if (-not $Manifest.driver_aliases) { return [string]$Manifest.game_driver }
    $listing = Read-EmulatorInfo $Executable '-listfull'
    foreach ($candidate in (@($Manifest.game_driver) + @($Manifest.driver_aliases))) {
        if ($listing -match ('(?m)^\s*' + [regex]::Escape($candidate) + '\s')) { return [string]$candidate }
    }
    throw '此模拟器没有当前 ROM 对应的游戏驱动，请选择支持该版本的模拟器。'
}

try {
    if (-not $isWindowsHost -and -not $PrepareOnly) {
        throw '此启动器用于 Windows。-PrepareOnly 可用于离线验证文件准备流程。'
    }
    [void][IO.Directory]::CreateDirectory($data)
    try {
        $lock = [IO.File]::Open((Join-Path $data 'launcher.lock'),
            [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    }
    catch { throw 'STG Assistant已有一个启动器正在运行；请先退出上一局。' }

    $selectionFile = Join-Path $data 'emulator.txt'
    if (-not $Emulator -and -not $ChooseEmulator -and (Test-Path -LiteralPath $selectionFile)) {
        $Emulator = [IO.File]::ReadAllText($selectionFile).Trim()
        if (-not (Test-Path -LiteralPath $Emulator -PathType Leaf)) {
            throw '上次选择的模拟器已移动，请在 STG Assistant 中重新选择。'
        }
    }
    if (-not $Emulator -or $ChooseEmulator) {
        if ($NonInteractive) { throw '请先选择模拟器程序。' }
        if (-not $isWindowsHost) { throw '离线验证时请使用 -Emulator 指定模拟器路径。' }
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = New-Object System.Windows.Forms.OpenFileDialog
        $dialog.Title = '选择模拟器程序（例如 ARCADE 0.262 的 arcade64.exe）'
        $dialog.Filter = '模拟器程序 (*.exe)|*.exe'
        $dialog.CheckFileExists = $true
        try {
            if ($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) { exit 0 }
            $Emulator = $dialog.FileName
        }
        finally { $dialog.Dispose() }
    }
    $Emulator = (Get-Item -LiteralPath $Emulator).FullName
    $emulatorDir = Split-Path -Parent $Emulator
    $null = New-NativePathAlias $root $pathAliases
    $null = New-NativePathAlias $emulatorDir $pathAliases
    $runtimePath = ConvertTo-NativePath $PSScriptRoot $pathAliases
    if ($runtimePath -match '[^\x00-\x7f]') { $runtimePath = New-NativePathAlias $PSScriptRoot $pathAliases }
    $catalog = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'games.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $entries = @($catalog.games | Where-Object { $_.id -eq $GameId })
    if ($entries.Count -ne 1) { throw '游戏未登记，或游戏目录存在重复项目。' }
    $entry = $entries[0]
    $manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot $entry.manifest) -Raw -Encoding UTF8 | ConvertFrom-Json
    $title = [string]$manifest.display_name
    $driver = Resolve-EmulatorDriver $Emulator $manifest
    $featurePath = Join-Path $PSScriptRoot 'features.json'
    $features = Get-Content -LiteralPath $featurePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $feature = $features.games.PSObject.Properties[$GameId].Value
    if ($SmallHitbox -and -not $feature.verified_small) { throw '此游戏的小判定尚未接入。' }
    if ($ShowHitpoint -and -not $SmallHitbox -and -not $feature.independent_dot) { throw '显示判定点需同时开启小判定。' }
    $memorySmall = $SmallHitbox -and $feature.runtime_small
    Write-Host 'AB_STATUS|正在校验游戏文件…'
    $sourceRom = Join-Path (Join-Path $root 'roms') $manifest.rom_file
    $sourceHash = Get-RomSha256 $sourceRom
    $imports = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'import.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($sourceHash -ne $manifest.rom_sha256 -and -not (Test-RomMembers $sourceRom $imports.PSObject.Properties[$GameId].Value.target)) {
        throw ($manifest.rom_file + ' 与此测试包不一致，请重新导入对应版本的原版 ROM。')
    }

    Write-Host 'AB_STATUS|正在读取模拟器配置…'
    $cfgSource = Read-EmulatorConfig $Emulator
    if (-not [IO.Path]::IsPathRooted($cfgSource)) { $cfgSource = Join-Path $emulatorDir $cfgSource }
    $cfgSource = [IO.Path]::GetFullPath($cfgSource)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $identity = [Text.Encoding]::UTF8.GetBytes($Emulator.ToUpperInvariant())
        $key = ([BitConverter]::ToString($sha.ComputeHash($identity))).Replace('-', '').Substring(0, 12)
    }
    finally { $sha.Dispose() }
    $session = Join-Path (Join-Path (Join-Path $data 'Emulators') $key) $GameId
    Write-Host 'AB_STATUS|正在准备独立的游戏数据…'
    foreach ($name in @('cfg', 'nvram', 'sta', 'inp', 'snap', 'diff')) {
        [void][IO.Directory]::CreateDirectory((Join-Path $session $name))
    }
    # A clean native factory EEPROM permits the first RayStorm boot. Existing sessions retain their data.
    if ($driver -eq 'raystorm') {
        $seedFile = Join-Path $session 'nvram\raystorm\at28c16'
        if (-not (Test-Path -LiteralPath $seedFile)) {
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($seedFile))
            [IO.File]::WriteAllBytes($seedFile, [Convert]::FromBase64String('VEFJVE9fVEeauAcAAgIGwxEREREwAQMAAAAiIiIiAaL//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////w=='))
        }
        $seedFile = Join-Path $session 'nvram\raystorm\fm1208s'
        if (-not (Test-Path -LiteralPath $seedFile)) {
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($seedFile))
            [IO.File]::WriteAllBytes($seedFile, [Convert]::FromBase64String('//////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////////8='))
        }
    }
    # Seed key bindings once, then keep the modified game's configuration separate.
    foreach ($name in @('default.cfg', ($driver + '.cfg'))) {
        $from = Join-Path $cfgSource $name
        $to = Join-Path (Join-Path $session 'cfg') $name
        if ((Test-Path -LiteralPath $from -PathType Leaf) -and -not (Test-Path -LiteralPath $to)) {
            Copy-Item -LiteralPath $from -Destination $to
        }
    }
    $romDirectory = Join-Path (Join-Path $data 'RomCache') $GameId
    [void][IO.Directory]::CreateDirectory($romDirectory)
    $cachedRom = Join-Path $romDirectory ($driver + '.zip')
    $fileAuto = $memorySmall -or -not $NoAutoBomb
    $fileSmall = $SmallHitbox -and -not $memorySmall
    $variant = $sourceHash + ':' + (Get-RomSha256 $featurePath) + ':' + [int]$fileAuto + ':' + [int]$fileSmall
    New-GameRom $sourceRom $cachedRom $feature $variant $fileAuto $fileSmall
    foreach ($bios in @($manifest.bios_file)) {
        if ($bios) { Copy-Item -LiteralPath (Join-Path (Join-Path $root 'roms') $bios) -Destination $romDirectory -Force }
    }
    $arguments = @($driver, '-cheat', '-rompath', (ConvertTo-NativePath $romDirectory $pathAliases),
        '-cfg_directory', (ConvertTo-NativePath (Join-Path $session 'cfg') $pathAliases),
        '-nvram_directory', (ConvertTo-NativePath (Join-Path $session 'nvram') $pathAliases),
        '-state_directory', (ConvertTo-NativePath (Join-Path $session 'sta') $pathAliases),
        '-input_directory', (ConvertTo-NativePath (Join-Path $session 'inp') $pathAliases),
        '-snapshot_directory', (ConvertTo-NativePath (Join-Path $session 'snap') $pathAliases))
    if ($manifest.disk_file) {
        $sourceDisk = Join-Path (Join-Path $root 'roms') $manifest.disk_file
        if (-not (Test-Path -LiteralPath $sourceDisk -PathType Leaf)) { throw ('缺少游戏磁盘：' + $manifest.disk_file) }
        if ((Get-RomSha256 $sourceDisk) -ne $manifest.disk_sha256) { throw ('游戏磁盘版本不匹配：' + $manifest.disk_file) }
        $cachedDisk = Join-Path $romDirectory $manifest.disk_file
        if (-not (Test-Path -LiteralPath $cachedDisk -PathType Leaf) -or (Get-RomSha256 $cachedDisk) -ne $manifest.disk_sha256) {
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($cachedDisk))
            Copy-Item -LiteralPath $sourceDisk -Destination $cachedDisk -Force
        }
        $arguments += @('-diff_directory', (ConvertTo-NativePath (Join-Path $session 'diff') $pathAliases))
    }
    $nativePlugins = Join-Path $emulatorDir 'plugins'
    if (Test-Path -LiteralPath (Join-Path $nativePlugins 'cheat\init.lua')) {
        $arguments += @('-pluginspath', (ConvertTo-NativePath $nativePlugins $pathAliases))
    }
    if ($memorySmall -or $ShowHitpoint -or $feature.runtime_layer -or ($feature.runtime_auto -and -not $NoAutoBomb) -or $feature.runtime_script -in @('batch2.lua', 'batch3.lua')) {
        if (-not $memorySmall -and $driver -eq 'aerofgt') {
            $arguments += @('-autoboot_script', ([IO.Path]::Combine($runtimePath, 'hitpoint.lua')), '-autoboot_delay', '1')
        }
        else {
            $plugins = Join-Path $emulatorDir 'plugins'
            if (-not (Test-Path -LiteralPath (Join-Path $plugins 'cheat\init.lua'))) {
                throw '此功能需要带 Lua 插件的新版 MAME。'
            }
            $optionsFile = Join-Path $session 'options.json'
            $options = @{ control = [bool]$memorySmall; auto = -not $NoAutoBomb; small = [bool]$SmallHitbox; dot = [bool]$ShowHitpoint }
            [IO.File]::WriteAllText($optionsFile, ($options | ConvertTo-Json), (New-Object Text.UTF8Encoding($false)))
            $env:STG_PROFILE = $GameId
            $env:STG_OPTIONS = ConvertTo-NativePath $optionsFile $pathAliases
            $luaFile = if ($feature.runtime_script) { [string]$feature.runtime_script } elseif ($feature.runtime_auto) { 'cave.lua' } else { 'runtime.lua' }
            $arguments += @('-plugins',
                '-autoboot_script', ([IO.Path]::Combine($runtimePath, $luaFile)), '-autoboot_delay', '1')
            if ($memorySmall -and $driver -in @('gunbird2', 's1945ii', 's1945iii', 'dragnblz', 'sbomber')) { $arguments += '-nodrc' }
            if ($driver -in @('sokyugrt', 'misncrft', 'cotton2', 'cottonbm', 'raycris', 'raystorm', 'gdarius2', 'shienryu', 'rsgun', 'nightrai', 'cyvernj')) { $arguments += '-nodrc' }
        }
    }
    if ($driver -eq 'cyvernj') { $arguments += @('-bios', 'japan') }
    if ($driver -eq 'gwing2') { $arguments += @('-bios', 'bios0') }
    if ($driver -in @('cotton2', 'cottonbm')) { $arguments += @('-bios', 'jp') }
    $prepared = [ordered]@{
        display_name = $title
        game_id = $GameId
        source_rom = $sourceRom
        cached_rom = $cachedRom
        emulator = $Emulator
        inherited_cfg_directory = $cfgSource
        data_directory = $session
        arguments = $arguments
    }
    if ($PrepareOnly) {
        $prepared | ConvertTo-Json -Depth 4
        exit 0
    }
    [IO.File]::WriteAllText($selectionFile, $Emulator, (New-Object Text.UTF8Encoding($false)))

    # Only change top-level MAME/SDL game windows belonging to the process we start.
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class AutoBombWindow {
    private delegate bool WindowCallback(IntPtr window, IntPtr parameter);
    [DllImport("user32.dll")] private static extern bool EnumWindows(WindowCallback callback, IntPtr parameter);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassNameW(IntPtr window, StringBuilder text, int capacity);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetWindowTextW(IntPtr window, StringBuilder text, int capacity);
    [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)] private static extern bool SetWindowTextW(IntPtr window, string title);
    public static int Update(uint process, string title) {
        int matches = 0;
        EnumWindows(delegate(IntPtr window, IntPtr ignored) {
            uint owner;
            GetWindowThreadProcessId(window, out owner);
            if (owner != process || !IsWindowVisible(window)) return true;
            StringBuilder name = new StringBuilder(256);
            GetClassNameW(window, name, name.Capacity);
            if (name.ToString() != "MAME" && name.ToString() != "SDL_app") return true;
            StringBuilder current = new StringBuilder(1024);
            GetWindowTextW(window, current, current.Capacity);
            if (current.ToString() == title || SetWindowTextW(window, title)) matches++;
            return true;
        }, IntPtr.Zero);
        return matches;
    }
}
'@
    $argumentLine = ($arguments | ForEach-Object { Quote-ProcessArgument $_ }) -join ' '
    Write-Host ('正在启动：' + $title)
    $game = Start-Process -FilePath $Emulator -ArgumentList $argumentLine -WorkingDirectory (ConvertTo-NativePath $emulatorDir $pathAliases) `
        -RedirectStandardOutput (Join-Path $session 'stdout.log') `
        -RedirectStandardError (Join-Path $session 'stderr.log') -PassThru
    Write-Host 'AB_STATUS|游戏正在运行；请在模拟器内正常退出。'
    $null = $game.Handle
    $captionSeen = $false
    try {
        while (-not $game.HasExited) {
            if ([AutoBombWindow]::Update([uint32]$game.Id, $title) -gt 0) { $captionSeen = $true }
            Start-Sleep -Milliseconds 300
            $game.Refresh()
        }
        $game.WaitForExit()
        $result = $game.ExitCode
    }
    finally { $game.Dispose() }
    if (-not $captionSeen) {
        Write-Warning '未能确认游戏窗口标题已修改；此模拟器的窗口类型可能不同。'
    }
    if ($result -ne 0) {
        $errorLog = Join-Path $session 'stderr.log'
        $tail = (Get-Content -LiteralPath $errorLog -Tail 12 -ErrorAction SilentlyContinue) -join [Environment]::NewLine
        throw ('模拟器退出码：' + $result + [Environment]::NewLine + $tail +
            [Environment]::NewLine + '完整记录：' + $errorLog)
    }
    exit 0
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    if ($isWindowsHost -and -not $NonInteractive) {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, $title,
            [Windows.Forms.MessageBoxButtons]::OK, [Windows.Forms.MessageBoxIcon]::Error)
    }
    exit 1
}
finally {
    Remove-NativePathAliases $pathAliases
    if ($null -ne $lock) { $lock.Dispose() }
}
