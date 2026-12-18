#requires -Version 5.1
[CmdletBinding()]
param(
    [string]$RenderPreview,
    [switch]$CheckUi
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'RandomGame.ps1')
. (Join-Path $PSScriptRoot 'Updater.ps1')
[Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
$appVersion = Get-StgAppVersion
$root = Split-Path -Parent $PSScriptRoot
if ($env:AUTO_BOMB_ROOT) { $root = $env:AUTO_BOMB_ROOT }
$data = Join-Path $root 'Data'
$uiLock = $null
$script:running = $null
$script:timer = $null
$script:updateTimer = $null
$script:updateJob = $null
$script:latestRelease = $null
$form = $null

function Quote-ProcessArgument([string]$Value) {
    return '"' + [regex]::Replace(
        [regex]::Replace($Value, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
}

try {
    if ($env:OS -ne 'Windows_NT') { throw '此可视化程序用于 Windows。' }
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    # Give the taskbar our own identity instead of the PowerShell host's icon.
    Add-Type @'
using System.Runtime.InteropServices;
public static class STGTaskbar {
    [DllImport("shell32.dll", CharSet = CharSet.Unicode, PreserveSig = false)]
    public static extern void SetCurrentProcessExplicitAppUserModelID(string appID);
}
'@
    [STGTaskbar]::SetCurrentProcessExplicitAppUserModelID('STGAssistant.Launcher')
    [Windows.Forms.Application]::EnableVisualStyles()
    [void][IO.Directory]::CreateDirectory($data)
    try {
        $uiLock = [IO.File]::Open((Join-Path $data 'manager.lock'),
            [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    }
    catch { throw 'STG Assistant已打开，请切换到已有窗口。' }

    $catalog = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'games.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $games = @($catalog.games)
    $features = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'features.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($games.Count -eq 0) { throw '当前包没有已适配游戏。' }

    $settingsFile = Join-Path $data 'manager.json'
    $saved = $null
    if (Test-Path -LiteralPath $settingsFile) {
        $saved = Get-Content -LiteralPath $settingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
    }

    $form = New-Object Windows.Forms.Form
    $form.Text = 'STG Assistant ' + $appVersion
    if ($env:AUTO_BOMB_EXE) { $form.Icon = [Drawing.Icon]::ExtractAssociatedIcon($env:AUTO_BOMB_EXE) }
    if (-not $CheckUi -and -not $RenderPreview) { Remove-StgUpdateLeftovers $env:AUTO_BOMB_EXE $data }
    $form.ClientSize = New-Object Drawing.Size(920, 620)
    $form.MinimumSize = New-Object Drawing.Size(870, 560)
    $form.StartPosition = 'CenterScreen'
    $form.Font = New-Object Drawing.Font('Microsoft YaHei UI', 10)
    $form.AutoScaleMode = 'Dpi'
    $form.BackColor = [Drawing.Color]::FromArgb(245, 247, 251)
    $form.ForeColor = [Drawing.Color]::FromArgb(28, 39, 59)

    $layout = New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'
    $layout.Padding = New-Object Windows.Forms.Padding(28)
    $layout.ColumnCount = 1
    $layout.RowCount = 9
    foreach ($height in @(52, 26, 42, 34, 0, 42, 30, 6, 50)) {
        $row = New-Object Windows.Forms.RowStyle
        if ($height -eq 0) { $row.SizeType = 'Percent'; $row.Height = 100 }
        else { $row.SizeType = 'Absolute'; $row.Height = $height }
        [void]$layout.RowStyles.Add($row)
    }
    $form.Controls.Add($layout)

    $headerRow = New-Object Windows.Forms.TableLayoutPanel
    $headerRow.Dock = 'Fill'
    $headerRow.ColumnCount = 3
    $headerRow.Margin = New-Object Windows.Forms.Padding(0)
    [void]$headerRow.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))
    [void]$headerRow.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
    [void]$headerRow.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 142)))
    $heading = New-Object Windows.Forms.Label
    $heading.Text = 'STG Assistant'
    $heading.Font = New-Object Drawing.Font('Microsoft YaHei UI', 19, [Drawing.FontStyle]::Bold)
    $heading.AutoSize = $true
    $heading.Anchor = 'Left'
    $versionLabel = New-Object Windows.Forms.Label
    $versionLabel.Text = $appVersion
    $versionLabel.Font = New-Object Drawing.Font('Microsoft YaHei UI', 10)
    $versionLabel.ForeColor = [Drawing.Color]::FromArgb(105, 118, 138)
    $versionLabel.AutoSize = $true
    $versionLabel.Anchor = 'Left'
    $versionLabel.Padding = New-Object Windows.Forms.Padding(6, 8, 0, 0)
    $checkUpdate = New-Object Windows.Forms.Button
    $checkUpdate.Text = '检查更新'
    $checkUpdate.Dock = 'Fill'
    $checkUpdate.Margin = New-Object Windows.Forms.Padding(0, 6, 0, 8)
    $checkUpdate.FlatStyle = 'Flat'
    $checkUpdate.BackColor = [Drawing.Color]::White
    $headerRow.Controls.Add($heading, 0, 0)
    $headerRow.Controls.Add($versionLabel, 1, 0)
    $headerRow.Controls.Add($checkUpdate, 2, 0)
    $layout.Controls.Add($headerRow, 0, 0)

    $emulatorLabel = New-Object Windows.Forms.Label
    $emulatorLabel.Text = '模拟器'
    $emulatorLabel.Dock = 'Fill'
    $layout.Controls.Add($emulatorLabel, 0, 1)

    $emulatorRow = New-Object Windows.Forms.TableLayoutPanel
    $emulatorRow.Dock = 'Fill'
    $emulatorRow.ColumnCount = 4
    [void]$emulatorRow.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
    [void]$emulatorRow.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 132)))
    [void]$emulatorRow.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 142)))
    [void]$emulatorRow.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute', 132)))
    $emulatorCombo = New-Object Windows.Forms.ComboBox
    $emulatorCombo.DropDownStyle = 'DropDownList'
    $emulatorCombo.Dock = 'Fill'
    $emulatorCombo.DisplayMember = 'label'
    $browse = New-Object Windows.Forms.Button
    $browse.Text = '添加…'
    $browse.Dock = 'Fill'
    $browse.FlatStyle = 'Flat'
    $browse.BackColor = [Drawing.Color]::White
    $emulatorRow.Controls.Add($emulatorCombo, 0, 0)
    $emulatorRow.Controls.Add($browse, 1, 0)
    $importRoms = New-Object Windows.Forms.Button
    $importRoms.Text = '导入原版 ROM'
    $importRoms.Dock = 'Fill'
    $share = New-Object Windows.Forms.Button
    $share.Text = '生成分享包'
    $share.Dock = 'Fill'
    $emulatorRow.Controls.Add($importRoms, 2, 0)
    $emulatorRow.Controls.Add($share, 3, 0)
    $layout.Controls.Add($emulatorRow, 0, 2)

    $pathLabel = New-Object Windows.Forms.Label
    $pathLabel.Text = '选择 MAME / ARCADE / ShmupMAME 的 EXE。'
    $pathLabel.Dock = 'Fill'
    $pathLabel.AutoEllipsis = $true
    $pathLabel.ForeColor = [Drawing.Color]::DimGray
    $layout.Controls.Add($pathLabel, 0, 3)

    $list = New-Object Windows.Forms.ListView
    $list.View = 'Details'
    $list.Dock = 'Fill'
    $list.FullRowSelect = $true
    $list.MultiSelect = $false
    $list.ShowItemToolTips = $true
    $list.HideSelection = $false
    $list.BorderStyle = 'FixedSingle'
    $list.HeaderStyle = 'Nonclickable'
    $list.Font = New-Object Drawing.Font('Microsoft YaHei UI', 11)
    [void]$list.Columns.Add(('游戏（已支持 {0} 款）' -f $games.Count), 460)
    [void]$list.Columns.Add('状态', 110)
    [void]$list.Columns.Add('机体', 260)
    $gameGroups = @{}
    foreach ($entry in $games) {
        $group = [string]$entry.group
        if (-not $group) { $group = '彩京' }
        if (-not $gameGroups.ContainsKey($group)) {
            $gameGroups[$group] = New-Object Windows.Forms.ListViewGroup($group)
            [void]$list.Groups.Add($gameGroups[$group])
        }
        $item = New-Object Windows.Forms.ListViewItem([string]$entry.name)
        if ($entry.ready -eq $false) {
            [void]$item.SubItems.Add('适配中')
            $item.ForeColor = [Drawing.Color]::FromArgb(116, 125, 143)
        }
        elseif (-not (Test-Path -LiteralPath (Join-Path (Join-Path $root 'roms') $entry.rom_file) -PathType Leaf)) {
            [void]$item.SubItems.Add('待导入')
            $item.ForeColor = [Drawing.Color]::Firebrick
        }
        else {
            [void]$item.SubItems.Add('可玩')
            $item.ForeColor = [Drawing.Color]::FromArgb(26, 105, 81)
        }
        [void]$item.SubItems.Add([string]$entry.status)
        $item.Group = $gameGroups[$group]
        $item.Tag = $entry
        $item.ToolTipText = [string]$entry.status
        if ($entry.description) { $item.ToolTipText += [Environment]::NewLine + [string]$entry.description }
        [void]$list.Items.Add($item)
    }
    $layout.Controls.Add($list, 0, 4)

    $options = New-Object Windows.Forms.FlowLayoutPanel
    $options.Dock = 'Fill'
    $autoBomb = New-Object Windows.Forms.CheckBox
    $autoBomb.Text = '自动雷'
    $autoBomb.AutoSize = $true
    $autoBomb.Checked = ($null -eq $saved -or $saved.auto_bomb -ne $false)
    $smallHitbox = New-Object Windows.Forms.CheckBox
    $smallHitbox.Text = '小判定'
    $smallHitbox.AutoSize = $true
    $smallHitbox.Checked = ($null -ne $saved -and $saved.small_hitbox -eq $true)
    $hitpoint = New-Object Windows.Forms.CheckBox
    $hitpoint.Text = '显示判定点'
    $hitpoint.AutoSize = $true
    $hitpoint.Checked = ($null -eq $saved -or $saved.show_hitpoint -ne $false)
    $options.Controls.AddRange(@($autoBomb, $smallHitbox, $hitpoint))
    $layout.Controls.Add($options, 0, 5)

    $status = New-Object Windows.Forms.Label
    $status.Text = '请选择模拟器'
    $status.Dock = 'Fill'
    $status.ForeColor = [Drawing.Color]::FromArgb(32, 92, 176)
    $layout.Controls.Add($status, 0, 6)

    $progress = New-Object Windows.Forms.ProgressBar
    $progress.Dock = 'Fill'
    $progress.Style = 'Marquee'
    $progress.MarqueeAnimationSpeed = 30
    $progress.Visible = $false
    $layout.Controls.Add($progress, 0, 7)

    $actions = New-Object Windows.Forms.FlowLayoutPanel
    $actions.Dock = 'Fill'
    $actions.FlowDirection = 'RightToLeft'
    $start = New-Object Windows.Forms.Button
    $start.Text = '开始'
    $start.Size = New-Object Drawing.Size(170, 42)
    $start.FlatStyle = 'Flat'
    $start.BackColor = [Drawing.Color]::FromArgb(38, 99, 211)
    $start.ForeColor = [Drawing.Color]::White
    $start.Enabled = $false
    $actions.Controls.Add($start)
    $randomChoice = New-Object Windows.Forms.Button
    $randomChoice.Text = '今天玩什么'
    $randomChoice.Size = New-Object Drawing.Size(140, 42)
    $randomChoice.FlatStyle = 'Flat'
    $randomChoice.BackColor = [Drawing.Color]::White
    $actions.Controls.Add($randomChoice)
    $suggestion = New-Object Windows.Forms.Label
    $suggestion.Size = New-Object Drawing.Size(460, 42)
    $suggestion.TextAlign = 'MiddleLeft'
    $suggestion.AutoEllipsis = $true
    $actions.Controls.Add($suggestion)
    function Update-RandomChoice {
        $choice = Get-RandomGameChoice $games
        $suggestion.Text = $choice.text
        foreach ($item in @($list.SelectedItems)) { $item.Selected = $false }
        foreach ($item in $list.Items) {
            if ($item.Tag.id -eq $choice.game.id) {
                $item.Selected = $true
                $item.Focused = $true
                $item.EnsureVisible()
                break
            }
        }
        Update-Selection
    }
    $randomChoice.add_Click({ Update-RandomChoice })
    $layout.Controls.Add($actions, 0, 8)

    function Save-ManagerSettings {
        $paths = @($emulatorCombo.Items | ForEach-Object { $_.path })
        $selected = ''
        if ($null -ne $emulatorCombo.SelectedItem) { $selected = $emulatorCombo.SelectedItem.path }
        $lastGame = ''
        if ($list.SelectedItems.Count -eq 1) { $lastGame = $list.SelectedItems[0].Tag.id }
        $state = [ordered]@{ emulator_paths = $paths; selected_emulator = $selected; game_id = $lastGame
            auto_bomb = $autoBomb.Checked; small_hitbox = $smallHitbox.Checked; show_hitpoint = $hitpoint.Checked }
        [IO.File]::WriteAllText($settingsFile, ($state | ConvertTo-Json -Depth 4),
            (New-Object Text.UTF8Encoding($false)))
    }

    function Update-Selection {
        $validEmulator = $false
        $luaAvailable = $false
        if ($null -ne $emulatorCombo.SelectedItem) {
            $path = $emulatorCombo.SelectedItem.path
            $luaAvailable = Test-Path -LiteralPath (Join-Path (Split-Path -Parent $path) 'plugins\cheat\init.lua')
            $pathLabel.Text = $path
            $validEmulator = Test-Path -LiteralPath $path -PathType Leaf
            if (-not $validEmulator) { $pathLabel.Text = '文件已移动，请重新添加：' + $path }
        }
        else { $pathLabel.Text = '选择 MAME / ARCADE / ShmupMAME 的 EXE。' }
        $readyGame = $false
        $smallAvailable = $false
        $runtimeSmall = $false
        $autoAvailable = $true
        $independentDot = $false
        if ($list.SelectedItems.Count -eq 1) {
            $selectedGame = $list.SelectedItems[0].Tag
            $feature = $features.games.PSObject.Properties[$selectedGame.id].Value
            $runtimeSmall = $feature.runtime_small -eq $true
            $autoAvailable = $feature.auto_available -ne $false -and (-not $feature.runtime_auto -or $luaAvailable)
            $independentDot = $feature.independent_dot -eq $true
            $smallAvailable = $feature.verified_small -eq $true -and (-not $runtimeSmall -or $luaAvailable)
            $readyGame = ($selectedGame.ready -ne $false -and
                (Test-Path -LiteralPath (Join-Path (Join-Path $root 'roms') $selectedGame.rom_file) -PathType Leaf))
            if ($null -eq $script:running) {
                if (-not $readyGame) { $status.Text = '请导入原版 ROM' }
                elseif (-not $validEmulator) { $status.Text = '请选择模拟器' }
                else { $status.Text = '就绪' }
            }
        }
        $randomChoice.Enabled = ($null -eq $script:running -and $null -eq $script:updateJob)
        $start.Enabled = ($null -eq $script:running -and $null -eq $script:updateJob -and $validEmulator -and $readyGame)
        $checkUpdate.Enabled = ($null -eq $script:running -and $null -eq $script:updateJob)
        $autoBomb.Enabled = ($null -eq $script:running -and $autoAvailable)
        $autoBomb.Text = if ($list.SelectedItems.Count -eq 1 -and $feature.auto_label) { [string]$feature.auto_label } else { '自动雷' }
        $smallHitbox.Enabled = ($null -eq $script:running -and $smallAvailable)
        $smallHitbox.Text = if ($list.SelectedItems.Count -eq 1 -and $feature.native_point) { '原生点判定' } else { '小判定' }
        $hitpoint.Enabled = ($null -eq $script:running -and $luaAvailable -and ($independentDot -or ($smallHitbox.Enabled -and $smallHitbox.Checked)))
    }

    $emulatorCombo.add_SelectedIndexChanged({ Update-Selection })
    $list.add_SelectedIndexChanged({ Update-Selection })
    $smallHitbox.add_CheckedChanged({ Update-Selection })
    $browse.add_Click({
        $dialog = New-Object Windows.Forms.OpenFileDialog
        $dialog.Title = '选择实际的 MAME / ARCADE 模拟器程序'
        $dialog.Filter = '模拟器程序 (*.exe)|*.exe'
        $dialog.CheckFileExists = $true
        try {
            if ($dialog.ShowDialog($form) -eq [Windows.Forms.DialogResult]::OK) {
                $path = $dialog.FileName
                $index = -1
                for ($i = 0; $i -lt $emulatorCombo.Items.Count; $i++) {
                    if ($emulatorCombo.Items[$i].path -eq $path) { $index = $i; break }
                }
                if ($index -lt 0) {
                    $parent = Split-Path -Leaf (Split-Path -Parent $path)
                    $label = $parent + ' / ' + [IO.Path]::GetFileName($path)
                    $index = $emulatorCombo.Items.Add([pscustomobject]@{ label = $label; path = $path })
                }
                $emulatorCombo.SelectedIndex = $index
                Save-ManagerSettings
            }
        }
        catch { [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, '无法保存选择') }
        finally { $dialog.Dispose() }
    })
    $importRoms.add_Click({
        $dialog = New-Object Windows.Forms.FolderBrowserDialog
        $dialog.Description = '选择原版 ZIP 所在的 ROM 文件夹'
        try {
            if ($dialog.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
            $form.UseWaitCursor = $true
            $profiles = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'import.json') -Raw -Encoding UTF8 | ConvertFrom-Json
            $result = Import-OriginalRoms $dialog.SelectedPath $root $profiles
            foreach ($item in $list.Items) {
                if (Test-Path -LiteralPath (Join-Path (Join-Path $root 'roms') $item.Tag.rom_file)) {
                    $item.SubItems[1].Text = '可玩'
                    $item.ForeColor = [Drawing.Color]::FromArgb(26, 105, 81)
                }
            }
            Update-Selection
            $message = '已导入 ' + $result.count + ' 款，已有文件保留。'
            if ($result.failed.Count) { $message += "`n版本不符或缺少：" + ($result.failed -join '、') }
            [void][Windows.Forms.MessageBox]::Show($form, $message, '导入完成')
        } catch { [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, '导入失败') }
        finally { $form.UseWaitCursor = $false; $dialog.Dispose() }
    })
    $share.add_Click({
        $dialog = New-Object Windows.Forms.SaveFileDialog
        $dialog.Title = '生成纯净分享包'
        $dialog.Filter = 'ZIP 压缩包 (*.zip)|*.zip'
        $dialog.FileName = 'STG Assistant.zip'
        $dialog.OverwritePrompt = $true
        try {
            if ($dialog.ShowDialog($form) -ne [Windows.Forms.DialogResult]::OK) { return }
            $executable = $env:AUTO_BOMB_EXE
            if (-not $executable) { $executable = Join-Path $root 'STG Assistant.exe' }
            New-CleanPackage $executable $dialog.FileName
            [void][Windows.Forms.MessageBox]::Show($form, '已生成，只含程序和说明。', '完成')
        } catch { [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, '生成失败') }
        finally { $dialog.Dispose() }
    })

    function Set-UiBusyForUpdate([bool]$Busy) {
        $enabled = (-not $Busy)
        $browse.Enabled = $enabled
        $importRoms.Enabled = $enabled
        $share.Enabled = $enabled
        $emulatorCombo.Enabled = $enabled
        $list.Enabled = $enabled
        if ($Busy) {
            $start.Enabled = $false
            $randomChoice.Enabled = $false
            $autoBomb.Enabled = $false
            $smallHitbox.Enabled = $false
            $hitpoint.Enabled = $false
            $checkUpdate.Enabled = $false
            $progress.Visible = $true
        }
        else {
            $progress.Visible = $false
            Update-Selection
        }
    }

    function Start-StgUpdateDownload($Release) {
        if ($null -ne $script:updateJob -or $null -ne $script:running) { return }
        Set-UiBusyForUpdate $true
        $status.Text = '正在下载新版 ' + $Release.LatestVersion + '…'
        $ps = [powershell]::Create()
        [void]$ps.AddScript({
            param($updaterPath, $assetUrl, $destDir, $assetName, $expectedSize)
            . $updaterPath
            Save-StgReleaseAsset -AssetUrl $assetUrl -DestDir $destDir -AssetName $assetName -ExpectedSize $expectedSize
        }).AddArgument((Join-Path $PSScriptRoot 'Updater.ps1')).AddArgument([string]$Release.AssetUrl).AddArgument((Join-Path $data 'Update')).AddArgument([string]$Release.AssetName).AddArgument([int64]$Release.AssetSize)
        $handle = $ps.BeginInvoke()
        $script:updateJob = [pscustomobject]@{
            Kind    = 'download'
            Ps      = $ps
            Handle  = $handle
            Silent  = $false
            Release = $Release
        }
        $script:updateTimer.Start()
    }

    function Show-StgUpdatePrompt($Release) {
        $lines = @(
            ('发现新版本：' + $Release.LatestVersion + '（当前版本：' + $appVersion + '）')
        )
        $notes = ([string]$Release.ReleaseNotes).Trim()
        if ($notes) {
            if ($notes.Length -gt 480) { $notes = $notes.Substring(0, 480).TrimEnd() + '…' }
            $lines += ''
            $lines += '更新说明：'
            $lines += $notes
        }
        $canSelfUpdate = ($env:AUTO_BOMB_EXE -and (Test-Path -LiteralPath $env:AUTO_BOMB_EXE -PathType Leaf) -and
            ([IO.Path]::GetExtension($env:AUTO_BOMB_EXE).ToLowerInvariant() -eq '.exe') -and [string]$Release.AssetUrl)
        $lines += ''
        if ($canSelfUpdate) {
            $sizeText = ''
            if ($Release.AssetSize -gt 0) {
                $sizeText = ('（约 {0:N1} MB）' -f ($Release.AssetSize / 1MB))
            }
            $lines += ('是否立即下载新版' + $sizeText + '并自动重启替换？')
            $answer = [Windows.Forms.MessageBox]::Show($form, ($lines -join [Environment]::NewLine), '发现新版本',
                [Windows.Forms.MessageBoxButtons]::YesNo, [Windows.Forms.MessageBoxIcon]::Information)
            if ($answer -eq [Windows.Forms.DialogResult]::Yes) {
                Start-StgUpdateDownload $Release
            }
        }
        else {
            $lines += '是否打开 GitHub 发布页面手动下载？'
            $answer = [Windows.Forms.MessageBox]::Show($form, ($lines -join [Environment]::NewLine), '发现新版本',
                [Windows.Forms.MessageBoxButtons]::YesNo, [Windows.Forms.MessageBoxIcon]::Information)
            if ($answer -eq [Windows.Forms.DialogResult]::Yes -and $Release.HtmlUrl) {
                Start-Process $Release.HtmlUrl
            }
        }
    }

    function Start-StgUpdateCheck([bool]$Silent) {
        if ($null -ne $script:updateJob -or $null -ne $script:running) { return }
        if (-not $Silent) {
            $checkUpdate.Enabled = $false
            $checkUpdate.Text = '检查中…'
            $status.Text = '正在检查 GitHub 最新版本…'
        }
        $timeoutMs = if ($Silent) { 5000 } else { 10000 }
        $ps = [powershell]::Create()
        [void]$ps.AddScript({
            param($updaterPath, $version, $timeout)
            . $updaterPath
            Get-StgLatestRelease -CurrentVersion $version -TimeoutMs $timeout
        }).AddArgument((Join-Path $PSScriptRoot 'Updater.ps1')).AddArgument($appVersion).AddArgument($timeoutMs)
        $handle = $ps.BeginInvoke()
        $script:updateJob = [pscustomobject]@{
            Kind    = 'check'
            Ps      = $ps
            Handle  = $handle
            Silent  = $Silent
            Release = $null
        }
        $script:updateTimer.Start()
    }

    $script:updateTimer = New-Object Windows.Forms.Timer
    $script:updateTimer.Interval = 200
    $script:updateTimer.add_Tick({
        if ($null -eq $script:updateJob -or -not $script:updateJob.Handle.IsCompleted) { return }
        $job = $script:updateJob
        $script:updateJob = $null
        $script:updateTimer.Stop()
        $result = $null
        $errMsg = ''
        try {
            $output = $job.Ps.EndInvoke($job.Handle)
            if ($output.Count -gt 0) { $result = $output[$output.Count - 1] }
            elseif ($job.Ps.Streams.Error.Count -gt 0) { $errMsg = [string]$job.Ps.Streams.Error[0].Exception.Message }
        }
        catch {
            $errMsg = $_.Exception.Message
        }
        finally {
            try { $job.Ps.Dispose() } catch {}
        }

        if ($job.Kind -eq 'check') {
            if ($null -ne $result -and $result.Status -eq 'update_available') {
                $script:latestRelease = $result
                $checkUpdate.Text = '发现新版 ' + $result.LatestVersion
                $checkUpdate.BackColor = [Drawing.Color]::FromArgb(230, 244, 236)
                $checkUpdate.ForeColor = [Drawing.Color]::FromArgb(20, 110, 74)
                $checkUpdate.Enabled = ($null -eq $script:running)
                if (-not $job.Silent) {
                    Update-Selection
                    Show-StgUpdatePrompt $result
                }
            }
            elseif (-not $job.Silent) {
                $checkUpdate.Text = '检查更新'
                $checkUpdate.BackColor = [Drawing.Color]::White
                $checkUpdate.ForeColor = [Drawing.Color]::FromArgb(28, 39, 59)
                Update-Selection
                if ($null -ne $result -and $result.Status -eq 'up_to_date') {
                    [void][Windows.Forms.MessageBox]::Show($form, ('当前已是最新版本（' + $appVersion + '）。'), '检查更新',
                        [Windows.Forms.MessageBoxButtons]::OK, [Windows.Forms.MessageBoxIcon]::Information)
                }
                else {
                    $detail = if ($null -ne $result -and $result.Error) { [string]$result.Error } elseif ($errMsg) { $errMsg } else { '无法获取更新信息。' }
                    $openUrl = if ($null -ne $result -and $result.HtmlUrl) { [string]$result.HtmlUrl } else { 'https://github.com/applerzy/stg-assistant/releases' }
                    $ask = [Windows.Forms.MessageBox]::Show($form, ($detail + [Environment]::NewLine + [Environment]::NewLine + '是否打开 GitHub 发布页面手动查看？'), '检查更新',
                        [Windows.Forms.MessageBoxButtons]::YesNo, [Windows.Forms.MessageBoxIcon]::Warning)
                    if ($ask -eq [Windows.Forms.DialogResult]::Yes) { Start-Process $openUrl }
                }
            }
        }
        elseif ($job.Kind -eq 'download') {
            if ($errMsg -or -not $result) {
                Set-UiBusyForUpdate $false
                $detail = if ($errMsg) { $errMsg } else { '下载新版失败。' }
                $ask = [Windows.Forms.MessageBox]::Show($form, ($detail + [Environment]::NewLine + [Environment]::NewLine + '是否改为打开 GitHub 发布页面手动下载？'), '更新失败',
                    [Windows.Forms.MessageBoxButtons]::YesNo, [Windows.Forms.MessageBoxIcon]::Warning)
                if ($ask -eq [Windows.Forms.DialogResult]::Yes -and $job.Release.HtmlUrl) {
                    Start-Process $job.Release.HtmlUrl
                }
            }
            else {
                try {
                    $parentPid = 0
                    if ($env:AUTO_BOMB_PARENT_PID) { [void][int]::TryParse($env:AUTO_BOMB_PARENT_PID, [ref]$parentPid) }
                    $updateScript = Join-Path (Join-Path $data 'Update') 'apply_update.cmd'
                    $null = New-StgSelfUpdateScript -CurrentExe $env:AUTO_BOMB_EXE -DownloadedExe ([string]$result) -ScriptPath $updateScript -WaitPid $PID -ParentPid $parentPid
                    $status.Text = '下载完成，正在重启并应用更新…'
                    Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\cmd.exe') `
                        -ArgumentList ('/c ' + (Quote-ProcessArgument $updateScript)) -WindowStyle Hidden
                    $form.Close()
                }
                catch {
                    Set-UiBusyForUpdate $false
                    [void][Windows.Forms.MessageBox]::Show($form, ('准备替换程序失败：' + $_.Exception.Message), '更新失败',
                        [Windows.Forms.MessageBoxButtons]::OK, [Windows.Forms.MessageBoxIcon]::Error)
                }
            }
        }
    })

    $checkUpdate.add_Click({
        if ($null -ne $script:latestRelease -and $script:latestRelease.Status -eq 'update_available') {
            Show-StgUpdatePrompt $script:latestRelease
        }
        else {
            Start-StgUpdateCheck $false
        }
    })
    $script:timer = New-Object Windows.Forms.Timer
    $script:timer.Interval = 400
    $script:timer.add_Tick({
        try {
            if ($null -ne $script:running) {
                $stageFile = Join-Path $data 'manager-launch.stdout.log'
                if (Test-Path -LiteralPath $stageFile) {
                    $stage = Get-Content -LiteralPath $stageFile -Encoding UTF8 -Tail 8 -ErrorAction SilentlyContinue |
                        Where-Object { $_ -like 'AB_STATUS|*' } | Select-Object -Last 1
                    if ($stage) { $status.Text = $stage.Substring(10) }
                }
                $script:running.Refresh()
                if ($script:running.HasExited) {
                    $script:running.WaitForExit()
                    $code = $script:running.ExitCode
                    $script:running.Dispose()
                    $script:running = $null
                    $script:timer.Stop()
                    $browse.Enabled = $true
                    $importRoms.Enabled = $true
                    $share.Enabled = $true
                    $emulatorCombo.Enabled = $true
                    $list.Enabled = $true
                    $progress.Visible = $false
                    Update-Selection
                    if ($code -eq 0) { $status.Text = '游戏已结束' }
                    else {
                        $status.Text = '启动失败'
                        $reason = (Get-Content -LiteralPath (Join-Path $data 'manager-launch.stderr.log') -Encoding UTF8 -Tail 20 -ErrorAction SilentlyContinue) -join [Environment]::NewLine
                        if (-not $reason) { $reason = '启动器意外退出。请打开运行记录检查本次启动日志。' }
                        [void][Windows.Forms.MessageBox]::Show($form, $reason, '游戏启动失败')
                    }
                }
            }
        }
        catch {
            $script:timer.Stop()
            $progress.Visible = $false
            $status.Text = '无法读取运行状态：' + $_.Exception.Message
        }
    })

    $start.add_Click({
        try {
            if ($null -ne $script:running -or -not $start.Enabled -or $list.SelectedItems.Count -ne 1) { return }
            $entry = $list.SelectedItems[0].Tag
            Save-ManagerSettings
            $arguments = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA',
                '-File', (Join-Path $PSScriptRoot 'Start-AutoBomb.ps1'),
                '-Emulator', $emulatorCombo.SelectedItem.path, '-GameId', $entry.id, '-NonInteractive')
            if (-not $autoBomb.Enabled -or -not $autoBomb.Checked) { $arguments += '-NoAutoBomb' }
            if ($smallHitbox.Enabled -and $smallHitbox.Checked) {
                $arguments += '-SmallHitbox'
            }
            if ($hitpoint.Enabled -and $hitpoint.Checked) { $arguments += '-ShowHitpoint' }
            $line = ($arguments | ForEach-Object { Quote-ProcessArgument $_ }) -join ' '
            $script:running = Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') `
                -ArgumentList $line -WorkingDirectory $root -WindowStyle Hidden `
                -RedirectStandardOutput (Join-Path $data 'manager-launch.stdout.log') `
                -RedirectStandardError (Join-Path $data 'manager-launch.stderr.log') -PassThru
            $null = $script:running.Handle
            $start.Enabled = $false
            $randomChoice.Enabled = $false
            $browse.Enabled = $false
            $importRoms.Enabled = $false
            $share.Enabled = $false
            $checkUpdate.Enabled = $false
            $emulatorCombo.Enabled = $false
            $list.Enabled = $false
            $autoBomb.Enabled = $false
            $smallHitbox.Enabled = $false
            $hitpoint.Enabled = $false
            $progress.Visible = $true
            $status.Text = '正在准备：' + $entry.name
            $script:timer.Start()
        }
        catch {
            if ($null -ne $script:running) { $script:running.Dispose(); $script:running = $null }
            Update-Selection
            [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, '启动失败')
        }
    })
    $form.add_FormClosing({
        param($sender, $eventArgs)
        if ($null -ne $script:running) {
            $eventArgs.Cancel = $true
            [void][Windows.Forms.MessageBox]::Show($form, '请先在模拟器内退出游戏，再关闭管理器。', '游戏正在运行')
        }
        else {
            try { Save-ManagerSettings }
            catch { [void][Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, '选择未能保存') }
        }
    })

    $initialPaths = @()
    if ($null -ne $saved) { $initialPaths = @($saved.emulator_paths) }
    $legacyFile = Join-Path $data 'emulator.txt'
    if (Test-Path -LiteralPath $legacyFile) { $initialPaths += [IO.File]::ReadAllText($legacyFile).Trim() }
    foreach ($path in ($initialPaths | Where-Object { $_ } | Select-Object -Unique)) {
        $parent = Split-Path -Leaf (Split-Path -Parent $path)
        [void]$emulatorCombo.Items.Add([pscustomobject]@{
            label = ($parent + ' / ' + [IO.Path]::GetFileName($path)); path = [string]$path
        })
    }
    if ($emulatorCombo.Items.Count -gt 0) {
        $emulatorCombo.SelectedIndex = 0
        for ($i = 0; $i -lt $emulatorCombo.Items.Count; $i++) {
            if ($null -ne $saved -and $emulatorCombo.Items[$i].path -eq $saved.selected_emulator) {
                $emulatorCombo.SelectedIndex = $i
                break
            }
        }
    }
    $selectedIndex = 0
    for ($i = 0; $i -lt $list.Items.Count; $i++) {
        if ($null -ne $saved -and $list.Items[$i].Tag.id -eq $saved.game_id) { $selectedIndex = $i; break }
    }
    $form.add_Shown({
        $list.Items[$selectedIndex].Selected = $true
        $list.Items[$selectedIndex].Focused = $true
        Update-Selection
        if (-not $CheckUi -and -not $RenderPreview) { Start-StgUpdateCheck $true }
    })
    if ($RenderPreview -or $CheckUi) {
        # Offscreen rendering uses our own controls without opening a desktop window.
        $null = $form.Handle
        $form.PerformLayout()
        foreach ($control in @($layout.Controls)) { $null = $control.Handle }
        $list.Items[0].Selected = $true
        $emulatorCombo.SelectedIndex = -1
        Update-Selection
        if ($start.Enabled) { throw '初始状态不应允许在没有模拟器时启动。' }
        $testIndex = $emulatorCombo.Items.Add([pscustomobject]@{ label = '界面状态测试'; path = (Join-Path $PSHOME 'powershell.exe') })
        $emulatorCombo.SelectedIndex = $testIndex
        Update-Selection
        $firstPresent = Test-Path -LiteralPath (Join-Path (Join-Path $root 'roms') $games[0].rom_file)
        if ($start.Enabled -ne $firstPresent) { throw '首款游戏的启动状态错误。' }
        $list.Items[0].Selected = $false
        $list.Items[$list.Items.Count - 1].Selected = $true
        Update-Selection
        $lastPresent = Test-Path -LiteralPath (Join-Path (Join-Path $root 'roms') $games[$games.Count - 1].rom_file)
        if ($start.Enabled -ne $lastPresent) { throw '末款游戏的启动状态错误。' }
        $list.Items[$list.Items.Count - 1].Selected = $false
        $list.Items[0].Selected = $true
        $emulatorCombo.Items.RemoveAt($testIndex)
        Update-Selection
        Update-RandomChoice
        if ($suggestion.Text -notlike '今天玩：*，*号*') { throw '随机推荐未显示。' }
        if ($list.SelectedItems.Count -ne 1 -or $suggestion.Text -notlike ('今天玩：' + ($list.SelectedItems[0].Tag.name -split ' / ', 2)[0] + '，*')) {
            throw '随机结果与选中游戏不一致。'
        }
        if ($RenderPreview) {
            # A detached visible control can render offscreen without showing a Form.
            $layout.Parent = $null
            $layout.Size = $form.ClientSize
            $layout.Font = $form.Font
            $layout.BackColor = $form.BackColor
            $layout.ForeColor = $form.ForeColor
            $layout.Visible = $true
            $layout.CreateControl()
            $layout.PerformLayout()
            $bitmap = New-Object Drawing.Bitmap($layout.Width, $layout.Height)
            try {
                $layout.DrawToBitmap($bitmap, (New-Object Drawing.Rectangle(0, 0, $layout.Width, $layout.Height)))
                $bitmap.Save($RenderPreview, [Drawing.Imaging.ImageFormat]::Png)
            }
            finally { $bitmap.Dispose() }
        }
        Write-Output ('UI_STATE_PASS: ' + $list.Items.Count + ' games; start states checked.')
    }
    else { [void]$form.ShowDialog() }
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    if ($env:OS -eq 'Windows_NT' -and -not $CheckUi -and -not $RenderPreview) {
        Add-Type -AssemblyName System.Windows.Forms
        [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'STG Assistant',
            [Windows.Forms.MessageBoxButtons]::OK, [Windows.Forms.MessageBoxIcon]::Error)
    }
    exit 1
}
finally {
    if ($null -ne $script:updateTimer) { $script:updateTimer.Dispose() }
    if ($null -ne $script:updateJob) { try { $script:updateJob.Ps.Dispose() } catch {} }
    if ($null -ne $script:timer) { $script:timer.Dispose() }
    if ($null -ne $script:running) { $script:running.Dispose() }
    if ($null -ne $form) { $form.Dispose() }
    if ($null -ne $uiLock) { $uiLock.Dispose() }
}
