#requires -Version 5.1
[CmdletBinding()]
param([string]$Output, [string]$LauncherDirectory)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$compiler = Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
if (-not (Test-Path -LiteralPath $compiler)) { throw '需要 Windows .NET Framework C# 编译器。' }
if (-not $Output) { $Output = Join-Path $projectRoot 'STG Assistant.exe' }
if (-not $LauncherDirectory) { $LauncherDirectory = Join-Path $projectRoot 'Launcher' }
$resources = @(Get-ChildItem -LiteralPath $LauncherDirectory -File | Where-Object { $_.Extension -in @('.ps1', '.json', '.lua') } | ForEach-Object { '/resource:"' + $_.FullName + '",AB.' + $_.Name })
& $compiler /nologo /target:winexe /platform:anycpu /optimize+ /codepage:65001 @resources `
    (('/win32icon:' + (Join-Path $projectRoot 'Assets\app.ico'))) `
    /reference:System.Windows.Forms.dll `
    (('/out:' + $Output)) `
    (Join-Path $LauncherDirectory 'AutoBombEntry.cs')
if ($LASTEXITCODE -ne 0) { throw 'EXE 构建失败。' }
Get-FileHash -LiteralPath $Output -Algorithm SHA256
