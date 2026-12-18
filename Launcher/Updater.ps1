#requires -Version 5.1
# GitHub Release update checker and staged Windows self-updater for STG Assistant.

$script:STG_APP_VERSION = 'v1.0.0'
$script:STG_GITHUB_REPO = 'applerzy/stg-assistant'

function Get-StgAppVersion {
    return $script:STG_APP_VERSION
}

function Resolve-StgGitHubRepo([string]$Override = '') {
    $candidates = @($Override, $env:STG_GITHUB_REPO, $script:STG_GITHUB_REPO)
    foreach ($raw in $candidates) {
        if (-not $raw) { continue }
        $value = $raw.Trim()
        if ($value -match '^https?://(?:www\.)?github\.com/([^/?#]+/[^/?#]+?)(?:\.git)?/?$') {
            $value = $Matches[1]
        }
        $value = $value.TrimEnd('/')
        if ($value.EndsWith('.git', [StringComparison]::OrdinalIgnoreCase)) {
            $value = $value.Substring(0, $value.Length - 4)
        }
        if ($value -match '^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+$') {
            $parts = $value.Split('/', 2)
            if ($parts[1] -ne '.' -and $parts[1] -ne '..') { return $value }
        }
    }
    return ''
}

function ConvertTo-StgVersionParts([string]$Text) {
    if (-not $Text) { return $null }
    if ($Text -match '(?<![\w.])v?([0-9]+)(?:\.([0-9]+))?(?:\.([0-9]+))?(?![0-9.])') {
        $major = [int]$Matches[1]
        $minor = if ($Matches[2]) { [int]$Matches[2] } else { 0 }
        $patch = if ($Matches[3]) { [int]$Matches[3] } else { 0 }
        $isStable = if ($Text -match '(?i)(?:^|[-._])(?:alpha|beta|rc|dev|pre)(?:$|[-._0-9])') { 0 } else { 1 }
        return [pscustomobject]@{
            Major    = $major
            Minor    = $minor
            Patch    = $patch
            IsStable = $isStable
        }
    }
    return $null
}

function Test-StgNewerVersion([string]$Latest, [string]$Current) {
    $newVer = ConvertTo-StgVersionParts $Latest
    $oldVer = ConvertTo-StgVersionParts $Current
    if ($null -eq $newVer -or $null -eq $oldVer) { return $false }
    foreach ($field in @('Major', 'Minor', 'Patch', 'IsStable')) {
        if ($newVer.$field -gt $oldVer.$field) { return $true }
        if ($newVer.$field -lt $oldVer.$field) { return $false }
    }
    return $false
}

function Select-StgReleaseAsset($Assets) {
    $best = $null
    $bestRank = -1
    foreach ($asset in @($Assets)) {
        if ($null -eq $asset) { continue }
        $name = [string]$asset.name
        $url = [string]$asset.browser_download_url
        if (-not $name -or $url -notmatch '^https?://') { continue }
        $lower = $name.ToLowerInvariant()
        if ($lower -match '(?:^|[._ -])(?:linux|ubuntu|debian|macos|darwin|osx|android|appimage)(?:[._ -]|$)') {
            continue
        }
        $ext = [IO.Path]::GetExtension($lower)
        if ($ext -ne '.exe' -and $ext -ne '.zip') { continue }
        $rank = if ($ext -eq '.exe') { 20 } else { 10 }
        if ($lower -match 'stg') { $rank += 4 }
        if ($lower -match '(?:^|[._ -])(?:windows|win(?:32|64)?)(?:[._ -]|$)') { $rank += 2 }
        if ($rank -gt $bestRank) {
            $best = $asset
            $bestRank = $rank
        }
    }
    return $best
}

function Set-StgRequestProxy([Net.HttpWebRequest]$Request) {
    $proxyUrl = $env:HTTPS_PROXY
    if (-not $proxyUrl) { $proxyUrl = $env:https_proxy }
    if (-not $proxyUrl) { $proxyUrl = $env:HTTP_PROXY }
    if (-not $proxyUrl) { $proxyUrl = $env:http_proxy }
    if ($proxyUrl -and $proxyUrl -match '^https?://') {
        $Request.Proxy = New-Object Net.WebProxy($proxyUrl)
    }
    else {
        $Request.Proxy = [Net.WebRequest]::DefaultWebProxy
    }
}

function Enable-StgTls12 {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    }
    catch {
        # Best effort on older runtimes.
    }
}

function Get-StgLatestRelease([string]$CurrentVersion = '', [string]$Repo = '', [int]$TimeoutMs = 10000) {
    if (-not $CurrentVersion) { $CurrentVersion = $script:STG_APP_VERSION }
    $resolved = Resolve-StgGitHubRepo $Repo
    if (-not $resolved) {
        return [pscustomobject]@{
            Status         = 'error'
            CurrentVersion = $CurrentVersion
            LatestVersion  = ''
            ReleaseName    = ''
            ReleaseNotes   = ''
            HtmlUrl        = ''
            AssetName      = ''
            AssetUrl       = ''
            AssetSize      = 0
            Repo           = ''
            Error          = '未配置有效的 GitHub 仓库地址。'
        }
    }
    $fallbackUrl = "https://github.com/$resolved/releases"
    Enable-StgTls12
    $response = $null
    $reader = $null
    try {
        $uri = "https://api.github.com/repos/$resolved/releases/latest"
        $request = [Net.HttpWebRequest]::Create($uri)
        $request.Method = 'GET'
        $request.Timeout = $TimeoutMs
        $request.ReadWriteTimeout = $TimeoutMs
        $request.Accept = 'application/vnd.github+json'
        $request.UserAgent = "STG-Assistant/$CurrentVersion"
        $request.AutomaticDecompression = [Net.DecompressionMethods]::GZip -bor [Net.DecompressionMethods]::Deflate
        Set-StgRequestProxy $request

        $response = $request.GetResponse()
        $stream = $response.GetResponseStream()
        $reader = New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)
        $json = $reader.ReadToEnd()
        $release = $json | ConvertFrom-Json
        $latest = ([string]$release.tag_name).Trim()
        if (-not $latest) { throw '发布信息缺少版本号标签。' }
        $asset = Select-StgReleaseAsset $release.assets
        $isNewer = Test-StgNewerVersion $latest $CurrentVersion
        return [pscustomobject]@{
            Status         = if ($isNewer) { 'update_available' } else { 'up_to_date' }
            CurrentVersion = $CurrentVersion
            LatestVersion  = $latest
            ReleaseName    = [string]$release.name
            ReleaseNotes   = [string]$release.body
            HtmlUrl        = if ($release.html_url) { [string]$release.html_url } else { $fallbackUrl }
            AssetName      = if ($null -ne $asset) { [string]$asset.name } else { '' }
            AssetUrl       = if ($null -ne $asset) { [string]$asset.browser_download_url } else { '' }
            AssetSize      = if ($null -ne $asset -and $null -ne $asset.size) { [int64]$asset.size } else { 0 }
            Repo           = $resolved
            Error          = ''
        }
    }
    catch [Net.WebException] {
        $code = 0
        if ($null -ne $_.Exception.Response) {
            try { $code = [int]$_.Exception.Response.StatusCode } catch { $code = 0 }
        }
        $msg = if ($code -eq 404) {
            'GitHub 上暂时还没有发布版本（404）。'
        }
        elseif ($code -eq 403) {
            'GitHub 接口访问受限（403），请稍后再试或直接打开网页查看。'
        }
        elseif ($code -gt 0) {
            "连接 GitHub 失败（HTTP $code）。"
        }
        else {
            '无法连接到 GitHub，请检查网络或代理设置。'
        }
        return [pscustomobject]@{
            Status         = 'error'
            CurrentVersion = $CurrentVersion
            LatestVersion  = ''
            ReleaseName    = ''
            ReleaseNotes   = ''
            HtmlUrl        = $fallbackUrl
            AssetName      = ''
            AssetUrl       = ''
            AssetSize      = 0
            Repo           = $resolved
            Error          = $msg
        }
    }
    catch {
        return [pscustomobject]@{
            Status         = 'error'
            CurrentVersion = $CurrentVersion
            LatestVersion  = ''
            ReleaseName    = ''
            ReleaseNotes   = ''
            HtmlUrl        = $fallbackUrl
            AssetName      = ''
            AssetUrl       = ''
            AssetSize      = 0
            Repo           = $resolved
            Error          = '检查更新失败：' + $_.Exception.Message
        }
    }
    finally {
        if ($null -ne $reader) { $reader.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
    }
}

function Test-StgExecutableFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $info = Get-Item -LiteralPath $Path
    if ($info.Length -lt 65536) { return $false }
    $stream = [IO.File]::OpenRead($Path)
    try {
        $header = New-Object byte[] 2
        $read = $stream.Read($header, 0, 2)
        return ($read -eq 2 -and $header[0] -eq 0x4D -and $header[1] -eq 0x5A)
    }
    finally {
        $stream.Dispose()
    }
}

function Save-StgReleaseAsset([string]$AssetUrl, [string]$DestDir, [string]$AssetName, [int64]$ExpectedSize = 0, [int]$TimeoutMs = 60000) {
    if ($AssetUrl -notmatch '^https?://') { throw '下载地址无效。' }
    if (-not $AssetName) { $AssetName = 'STG Assistant.exe' }
    $safeName = [IO.Path]::GetFileName($AssetName)
    if (-not $safeName) { throw '下载文件名无效。' }

    Enable-StgTls12
    [void][IO.Directory]::CreateDirectory($DestDir)
    $partPath = Join-Path $DestDir ($safeName + '.part')
    $finalPath = Join-Path $DestDir $safeName
    if (Test-Path -LiteralPath $partPath) { Remove-Item -LiteralPath $partPath -Force -ErrorAction SilentlyContinue }

    $response = $null
    $src = $null
    $dst = $null
    try {
        $request = [Net.HttpWebRequest]::Create($AssetUrl)
        $request.Method = 'GET'
        $request.Timeout = $TimeoutMs
        $request.ReadWriteTimeout = $TimeoutMs
        $request.AllowAutoRedirect = $true
        $request.UserAgent = "STG-Assistant/$($script:STG_APP_VERSION)"
        Set-StgRequestProxy $request

        $response = $request.GetResponse()
        $src = $response.GetResponseStream()
        $dst = [IO.File]::Create($partPath)
        $buffer = New-Object byte[] 65536
        while (($count = $src.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $dst.Write($buffer, 0, $count)
        }
        $dst.Flush()
    }
    catch {
        if (Test-Path -LiteralPath $partPath) { Remove-Item -LiteralPath $partPath -Force -ErrorAction SilentlyContinue }
        throw ('下载新版失败：' + $_.Exception.Message)
    }
    finally {
        if ($null -ne $dst) { $dst.Dispose() }
        if ($null -ne $src) { $src.Dispose() }
        if ($null -ne $response) { $response.Dispose() }
    }

    if ($ExpectedSize -gt 0) {
        $actualSize = (Get-Item -LiteralPath $partPath).Length
        if ($actualSize -ne $ExpectedSize) {
            Remove-Item -LiteralPath $partPath -Force -ErrorAction SilentlyContinue
            throw "下载文件大小不完整（预期 $ExpectedSize 字节，实际 $actualSize 字节）。"
        }
    }

    if (Test-Path -LiteralPath $finalPath) { Remove-Item -LiteralPath $finalPath -Force -ErrorAction SilentlyContinue }
    Move-Item -LiteralPath $partPath -Destination $finalPath -Force

    if ([IO.Path]::GetExtension($finalPath).ToLowerInvariant() -eq '.zip') {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $extractedExe = Join-Path $DestDir 'STG Assistant.extracted.exe'
        if (Test-Path -LiteralPath $extractedExe) { Remove-Item -LiteralPath $extractedExe -Force -ErrorAction SilentlyContinue }
        $zip = [IO.Compression.ZipFile]::OpenRead($finalPath)
        try {
            $exeEntry = $zip.Entries | Where-Object {
                [IO.Path]::GetFileName($_.FullName) -ieq 'STG Assistant.exe'
            } | Select-Object -First 1
            if ($null -eq $exeEntry) {
                $exeEntry = $zip.Entries | Where-Object {
                    $_.FullName.EndsWith('.exe', [StringComparison]::OrdinalIgnoreCase)
                } | Select-Object -First 1
            }
            if ($null -eq $exeEntry) { throw '压缩包内未找到 STG Assistant.exe。' }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($exeEntry, $extractedExe, $true)
        }
        finally {
            $zip.Dispose()
        }
        Remove-Item -LiteralPath $finalPath -Force -ErrorAction SilentlyContinue
        $finalPath = $extractedExe
    }

    if (-not (Test-StgExecutableFile $finalPath)) {
        Remove-Item -LiteralPath $finalPath -Force -ErrorAction SilentlyContinue
        throw '下载的更新文件校验未通过（不是有效的 Windows 可执行程序）。'
    }
    return $finalPath
}

function ConvertTo-StgCmdPath([string]$Path) {
    if (-not $Path) { throw '更新路径为空。' }
    if ($Path -match '["\x00-\x1f\x7f]') { throw '更新路径包含无法处理的字符。' }
    return $Path.Replace('%', '%%')
}

function New-StgSelfUpdateScript([string]$CurrentExe, [string]$DownloadedExe, [string]$ScriptPath, [int]$WaitPid, [int]$ParentPid = 0) {
    $current = [IO.Path]::GetFullPath($CurrentExe)
    $source = [IO.Path]::GetFullPath($DownloadedExe)
    $backup = $current + '.bak'
    $staged = $current + '.update'
    $workDir = [IO.Path]::GetDirectoryName($current)

    $currentCmd = ConvertTo-StgCmdPath $current
    $sourceCmd = ConvertTo-StgCmdPath $source
    $backupCmd = ConvertTo-StgCmdPath $backup
    $stagedCmd = ConvertTo-StgCmdPath $staged
    $workDirCmd = ConvertTo-StgCmdPath $workDir
    $null = ConvertTo-StgCmdPath ([IO.Path]::GetFullPath($ScriptPath))

    $pidList = @($WaitPid)
    if ($ParentPid -gt 0 -and $ParentPid -ne $WaitPid) { $pidList += $ParentPid }
    $pidExpr = ($pidList -join ',')

    $lines = @(
        '@echo off'
        'setlocal EnableExtensions DisableDelayedExpansion'
        '"%SystemRoot%\System32\chcp.com" 65001 >nul || exit /b 1'
        ('set "target=' + $currentCmd + '"')
        ('set "source=' + $sourceCmd + '"')
        ('set "backup=' + $backupCmd + '"')
        ('set "staged=' + $stagedCmd + '"')
        ('"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command "foreach ($id in @(' + $pidExpr + ')) { $p = Get-Process -Id $id -ErrorAction SilentlyContinue; if ($p) { try { Wait-Process -InputObject $p -Timeout 15 -ErrorAction SilentlyContinue } catch {} } }; Start-Sleep -Milliseconds 300; exit 0"')
        'if not exist "%source%" goto failed'
        'if not exist "%target%" goto failed'
        'if exist "%staged%" del /f /q "%staged%" >nul 2>&1'
        'if exist "%backup%" del /f /q "%backup%" >nul 2>&1'
        'copy /b /y "%source%" "%staged%" >nul || goto clean_failed'
        'set /a tries=0'
        ':wait_replace'
        'move /y "%target%" "%backup%" >nul 2>&1 && goto do_swap'
        'set /a tries+=1'
        'if %tries% GEQ 20 goto clean_failed'
        'ping -n 2 127.0.0.1 >nul'
        'goto wait_replace'
        ':do_swap'
        'move /y "%staged%" "%target%" >nul || goto restore'
        'del /f /q "%source%" >nul 2>&1'
        ('start "" /d "' + $workDirCmd + '" "%target%" || goto restore')
        'del /f /q "%~f0" & exit /b 0'
        ':restore'
        'if exist "%backup%" copy /b /y "%backup%" "%target%" >nul'
        ':clean_failed'
        'if exist "%staged%" del /f /q "%staged%" >nul 2>&1'
        ':failed'
        'exit /b 1'
    )

    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($ScriptPath))
    [IO.File]::WriteAllText($ScriptPath, ($lines -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding($false)))
    return $ScriptPath
}

function Remove-StgUpdateLeftovers([string]$ExePath, [string]$DataDir) {
    try {
        if ($ExePath) {
            foreach ($suffix in @('.bak', '.update')) {
                $candidate = $ExePath + $suffix
                if (Test-Path -LiteralPath $candidate -PathType Leaf) {
                    Remove-Item -LiteralPath $candidate -Force -ErrorAction SilentlyContinue
                }
            }
        }
        if ($DataDir) {
            $updateDir = Join-Path $DataDir 'Update'
            if (Test-Path -LiteralPath $updateDir -PathType Container) {
                Get-ChildItem -LiteralPath $updateDir -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
            }
        }
    }
    catch {
        # Cleanup is best effort.
    }
}
