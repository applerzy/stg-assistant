<p align="center">
  <img src="Assets/purple-fighter.png" alt="STG Assistant" width="80" />
</p>

<h1 align="center">STG Assistant</h1>

<p align="center">
  <a href="https://github.com/applerzy/stg-assistant/releases/latest">下载最新版</a> ·
  <a href="GAMES.md">支持列表（150 款）</a> ·
  <a href="https://github.com/applerzy/stg-assistant/issues">反馈问题</a>
</p>

给老街机 STG 用的辅助启动器，主要是为了玩起来舒服点，加了自动雷、小判定、判定点显示和敌弹前置。目前支持 150 款游戏，仅支持 Windows。

去 **[Releases](https://github.com/applerzy/stg-assistant/releases/latest)** 下载 `STG Assistant.exe`（约 1.6 MB）就能直接用，也可以下同版本的 `.zip` 压缩包。

<p align="center">
  <img src="docs/media/ui_main.png" alt="STG Assistant 主界面" width="720" />
</p>

## 功能

- **自动雷**：中弹时自动按原版的放雷或防御键，正常扣库存和能量；没库存、冷却中或关掉开关时还是正常扣命。原版没有保命技能的游戏，这一项会自动置灰。
- **小判定**：把老游戏偏大的受击框缩到机身中间，道具拾取和火力保持原版。原本就是点判定的作品不改判定大小。
- **判定点与敌弹前置**：在受击中心画个圆点（P1 红、P2 青），并把被机身盖住的敌弹提到前面显示。
- **不改原文件**：导入 ROM 时只读取原文件并在本目录建副本，按键和存档也单独存放，不动你原来的 ROM 和模拟器配置。工具里顺带放了随机选游戏和检查更新。

具体每款游戏支持哪些开关，打开工具选中游戏就能看到，也可以先看 [GAMES.md](GAMES.md)。

## 用法

本工具不带模拟器和 ROM，需要自备支持 Lua 的 **MAME** 或 **ARCADE**（如 MAME 0.289 / ARCADE 0.262）以及对应版本的原版 ROM。

1. 打开 `STG Assistant.exe`（支持中文路径），点「添加…」选你的 `mame.exe` 或 `arcade64.exe`。
2. 点「导入原版 ROM」，选中放原版游戏 ZIP 的文件夹。需要主板 BIOS 或父集的游戏，把对应文件放同一个文件夹里一起导入就行。
3. 选一款状态为「可玩」的游戏，勾好功能点「开始」。改开关后要退出这一局再重开才会生效。

仅供个人游玩和练习，别拿开了辅助的录像去冒充原版通关或成绩。

## 自己编译

Windows 10/11 下用系统自带的 .NET 编译器就能编：

```powershell
.\Tools\build_launcher.ps1 -Output ".\STG Assistant.exe" -LauncherDirectory ".\Launcher"
.\STG Assistant.exe --check-ui
```

## 协议与反馈

MIT 协议开源，见 [LICENSE](LICENSE)。遇到某款游戏判定不对、自动雷没生效或者报错，直接提 [Issue](https://github.com/applerzy/stg-assistant/issues) 写明游戏名和模拟器版本就行。
