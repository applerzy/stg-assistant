#requires -Version 5.1
function Get-RomSha256([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    $hash = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($hash.ComputeHash($stream))).Replace('-', '').ToLowerInvariant() }
    finally { $hash.Dispose(); $stream.Dispose() }
}

function New-GameRom([string]$Source, [string]$Target, $Feature, [string]$Stamp,
                     [bool]$AutoBombEnabled, [bool]$SmallEnabled) {
    $stampFile = $Target + '.variant'
    if ((Test-Path -LiteralPath $Target) -and (Test-Path -LiteralPath $stampFile) -and
        [IO.File]::ReadAllText($stampFile) -eq $Stamp) { return }
    Copy-Item -LiteralPath $Source -Destination $Target -Force
    $patches = @()
    if (-not $AutoBombEnabled) { $patches += @($Feature.restore) }
    if ($SmallEnabled) { $patches += @($Feature.small) }
    if ($patches.Count -gt 0) { Set-RomBytes $Target $patches }
    [IO.File]::WriteAllText($stampFile, $Stamp)
}

function Set-RomBytes([string]$Target, $patches) {
        if (@($patches).Count -eq 0) { return }
        Add-Type -AssemblyName System.IO.Compression
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::Open($Target, [IO.Compression.ZipArchiveMode]::Update)
        try {
            foreach ($file in $patches) {
                $entry = $zip.GetEntry($file.name)
                if ($null -ne $entry) {
                $buffer = New-Object IO.MemoryStream
                $stream = $entry.Open()
                try { $stream.CopyTo($buffer); $bytes = $buffer.ToArray() }
                finally { $stream.Dispose(); $buffer.Dispose() }
                } else { $bytes = New-Object byte[] $file.size }
                foreach ($patch in $file.patches) {
                    for ($i = 0; $i -lt $patch.data.Length; $i += 2) {
                        $bytes[$patch.offset + $i / 2] = [Convert]::ToByte($patch.data.Substring($i, 2), 16)
                    }
                }
                if ($null -ne $entry) { $entry.Delete() }
                $entry = $zip.CreateEntry($file.name, [IO.Compression.CompressionLevel]::Optimal)
                $stream = $entry.Open()
                try { $stream.Write($bytes, 0, $bytes.Length) }
                finally { $stream.Dispose() }
            }
        }
        finally { $zip.Dispose() }
    }

function Get-BytesHash([byte[]]$Bytes) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try { return ([BitConverter]::ToString($hash.ComputeHash($Bytes))).Replace('-', '').ToLowerInvariant() }
    finally { $hash.Dispose() }
}

function Test-RomMembers([string]$Path, $Members, [string]$HashField = 'sha256') {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        foreach ($file in $Members) {
            $entry = $zip.GetEntry($file.name)
            if ($null -eq $entry) { return $false }
            $buffer = New-Object IO.MemoryStream
            $stream = $entry.Open()
            try { $stream.CopyTo($buffer); $actual = Get-BytesHash $buffer.ToArray() }
            finally { $stream.Dispose(); $buffer.Dispose() }
            if ($actual -ne $file.$HashField) { return $false }
        }
        return $true
    } finally { $zip.Dispose() }
}

function Import-OriginalRoms([string]$Folder, [string]$Root, $Profiles) {
    $roms = Join-Path $Root 'roms'
    [void][IO.Directory]::CreateDirectory($roms)
    $count = 0
    $failed = @()
    foreach ($property in $Profiles.PSObject.Properties) {
        $profile = $property.Value
        $target = Join-Path $roms $profile.output
        if (Test-Path -LiteralPath $target) {
            if (-not $profile.disk) { continue }
            $existingDisk = Join-Path $roms $profile.disk.file
            if ((Test-Path -LiteralPath $existingDisk -PathType Leaf) -and (Get-RomSha256 $existingDisk) -eq $profile.disk.sha256) { continue }
        }
        $source = $null
        $found = $false
        foreach ($name in (@($profile.input) + @($profile.aliases))) {
            if (-not $name) { continue }
            $candidate = Join-Path $Folder $name
            if (-not (Test-Path -LiteralPath $candidate)) { continue }
            $found = $true
            if (Test-RomMembers $candidate $profile.files) { $source = $candidate; break }
        }
        if (-not $source) { if ($found) { $failed += $profile.input }; continue }
        $missingBios = @($profile.bios | Where-Object { $_ -and -not (Test-Path -LiteralPath (Join-Path $Folder $_)) -and -not (Test-Path -LiteralPath (Join-Path $roms $_)) })
        if ($missingBios.Count -gt 0) { $failed += $missingBios; continue }
        $diskSource = $null
        if ($profile.disk) {
            foreach ($base in @($roms, $Folder)) {
                $candidate = Join-Path $base $profile.disk.file
                if ((Test-Path -LiteralPath $candidate -PathType Leaf) -and (Get-RomSha256 $candidate) -eq $profile.disk.sha256) { $diskSource = $candidate; break }
            }
            if (-not $diskSource) { $failed += $profile.disk.file; continue }
        }
        Copy-Item -LiteralPath $source -Destination $target
        $patches = @($profile.files | Where-Object { $_.patches.Count -gt 0 }) + @($profile.extra)
        Set-RomBytes $target $patches
        if (-not (Test-RomMembers $target $profile.target)) { throw ('生成校验失败：' + $profile.output) }
        foreach ($bios in @($profile.bios)) {
            if ($bios -and -not (Test-Path -LiteralPath (Join-Path $roms $bios))) {
                Copy-Item -LiteralPath (Join-Path $Folder $bios) -Destination $roms
            }
        }
        if ($diskSource) {
            $diskTarget = Join-Path $roms $profile.disk.file
            if ([IO.Path]::GetFullPath($diskSource) -ne [IO.Path]::GetFullPath($diskTarget)) {
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($diskTarget))
                Copy-Item -LiteralPath $diskSource -Destination $diskTarget -Force
            }
        }
        $count++
    }
    return [pscustomobject]@{ count=$count; failed=$failed }
}

function New-CleanPackage([string]$Executable, [string]$Destination) {
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $stream = [IO.File]::Open($Destination, [IO.FileMode]::Create, [IO.FileAccess]::ReadWrite)
    $zip = New-Object IO.Compression.ZipArchive($stream, [IO.Compression.ZipArchiveMode]::Create)
    try {
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $Executable, 'STG Assistant/STG Assistant.exe')
        $entry = $zip.CreateEntry('STG Assistant/使用说明.txt')
        $writer = New-Object IO.StreamWriter($entry.Open(), (New-Object Text.UTF8Encoding($true)))
        try { $writer.Write(@'
STG Assistant v1.0.0

这是什么
专门给老街机 STG 做的体验优化工具，核心功能是【自动雷 + 小判定】（同时提供自机判定点显示和敌弹前置），目前支持 150 款经典街机 STG。
项目主页：https://github.com/applerzy/stg-assistant

怎么使用
1. 完整解压后打开 STG Assistant.exe（支持中文路径），点「添加…」选择你电脑上的 MAME 或 ARCADE 模拟器。
2. 点「导入原版 ROM」，选择存放原版游戏 ZIP 的文件夹。程序只会读取原文件并在工具目录内生成副本，不改动原文件，已导入的游戏也不会被覆盖。
3. 在列表里选中「可玩」的游戏，按需勾选功能开关，点「开始」即可。更改功能开关后，需要退出当前这一局再重新启动才会生效。

主要功能
- 自动雷 / 自动防御：中弹瞬间按原版规则自动触发游戏自带的放雷或防御技能，正常消耗库存或能量；没库存、冷却中或关闭开关时照常受伤。部分原版没有独立保命技能的游戏，对应开关会自动置灰。
- 小判定：缩小自机受击核心，保留原版道具拾取、火力及其他机制；原本就是点判定的作品默认保持原大小。
- 显示判定点与敌弹前置：在自机受击中心显示圆点（P1 红、P2 青），并尽量避免敌弹被机身遮挡。
- 今天玩什么：随机抽一款游戏和机体编号。
- 生成分享包：只打包程序和本说明，不带 ROM、BIOS、模拟器或个人设置。
- 检查更新：点右上角「检查更新」可检测 GitHub 新版本，有新版时支持一键下载并自动重启更新。

具体每款游戏支持哪些开关与机体信息，打开工具在列表里直接查看即可。

注意事项
- 本工具不含模拟器、游戏 ROM 或主板 BIOS，请自备支持 Lua 的 MAME / ARCADE 及原版 ROM。
- 需要主板 BIOS、父集或 CHD 的游戏，把对应文件和游戏 ROM 放在同一个文件夹里一起导入即可。
- Data 目录保存本工具的运行组件、独立按键和存档，roms 目录保存导入后的游戏副本；不会改动你原模拟器的配置和存档。删除 Data 会一并清空助手内的设置与存档。
- 本工具仅用于个人爽玩和练习，请勿用开启辅助的录像冒充原版纪录。
'@) }
        finally { $writer.Dispose() }
    } finally { $zip.Dispose() }
}
