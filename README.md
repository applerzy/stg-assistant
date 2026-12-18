<p align="center">
  <img src="Assets/purple-fighter.png" alt="STG Assistant 图标" width="88" />
</p>

<h1 align="center">STG Assistant</h1>

<p align="center">
  <strong>专门给老街机 STG 做的体验优化工具：自动雷 + 小判定，已支持 150 款经典打飞机</strong>
</p>

<p align="center">
  <a href="https://github.com/applerzy/stg-assistant/releases/latest">下载最新版</a> ·
  <a href="GAMES.md">150 款游戏清单</a> ·
  <a href="使用说明.txt">详细说明</a> ·
  <a href="https://github.com/applerzy/stg-assistant/issues">反馈问题</a>
</p>

---

## 这是干嘛的？

很多老街机 STG（彩京、东亚企划、Taito、Irem、Konami、Seibu、Capcom 等）其实特别好玩，但放到今天打起来往往有两个最劝退的地方：
- **判定大到离谱**：子弹擦到机翼边就炸，还没看清自己判定在哪；
- **经常揣雷暴毙**：明明手里还攥着好几颗雷，被冷箭偷袭来不及按就白交一命。

**STG Assistant** 就是为了给这些老 STG **更好的游玩体验** 而做的小工具，核心就干两件事：**自动雷 + 小判定**（外加跟着自机走的判定点、把敌弹放到机身前面不被遮挡），让你能用更舒服的手感去享受老 STG，又尽量不破坏原版规则。

直接去 **[Releases](https://github.com/applerzy/stg-assistant/releases/latest)** 下载 `STG Assistant.exe`（不到 2 MB）就能用，不用安装；也可以下 `.zip` 压缩包（里面带一份 `使用说明.txt`）。

<p align="center">
  <img src="docs/media/ui_main.png" alt="STG Assistant 主界面" width="760" />
</p>

## 主要功能

- **自动雷 / 自动保命（遵循原版机制）**
  - 中弹瞬间自动帮你按下游戏原本的放雷/护盾/保命键，**正常扣你手里的雷或能量**。
  - 没雷了、在冷却中、或者关掉自动雷时，依然照常受伤扣命——不是无脑锁血开挂，纯粹帮你治好“揣雷暴毙”。
  - 部分老游戏本身没有可独立调用的保命技能，对应开关会自动置灰，具体支持哪些效果进工具选中游戏就能直接看到。
- **小判定**
  - 把老游戏硕大的机身受击框缩到机身核心区域，但**保留原版的道具拾取范围、火力与地形/特殊机制**，不乱改别的判定。
  - CAVE 等本来就是点判定的作品默认保持原判定大小。
- **跟着自机走的判定点 + 敌弹前置**
  - 在自机真正受击的中心画一个小圆点（P1 红、P2 青），方便看清自己的核心位置；支持竖屏翻转、双人同屏。
  - 针对很多老游戏“敌弹画在机身下面看不见”的问题，只把真实敌弹提到自机前方，不破坏地面、阴影和背景层次。
- **已适配 150 款经典街机 STG**
  - 覆盖 **Taito、Toaplan、Konami、CAVE、彩京、Irem、Eighting、Seibu、Video System、NMK、Capcom、Jaleco、UPL、Visco、Takumi、Treasure** 等 150 款作品，完整列表见 [GAMES.md](GAMES.md)。
- **不碰你的原版文件和存档**
  - 导入 ROM 时只读取原文件并在工具目录内建立副本，不改坏你原来的 ROM 包、模拟器按键和存档。
  - 内置**「今天玩什么」**（随机抽游戏+抽机体）和**「生成分享包」**（只打包程序和说明，不夹带任何 ROM 和个人配置）。
- **内置检查更新**
  - 点右上角**「检查更新」**就能连 GitHub 检测新版，发现新版后支持一键下载、自动替换并重启。

## 怎么上手（三步开打）

> **前提**：本工具**不包含任何模拟器程序和游戏 ROM**，请自备支持 Lua 脚本的 **MAME**（如 MAME 0.289）或 **ARCADE**（如 ARCADE 0.262），以及你自己合法拥有的原版游戏 ROM。

1. **选模拟器**：打开 `STG Assistant.exe`（支持中文路径），点「添加…」选中你电脑上的 `mame.exe` 或 `arcade64.exe`。
2. **导原版 ROM**：点「导入原版 ROM」，选中你放原版游戏 ZIP 的文件夹。程序会自动识别已适配的版本并生成独立副本，已有文件不会被覆盖。
3. **勾功能开玩**：在列表里选一款状态为「可玩」的游戏，勾选想开的「自动雷 / 小判定 / 显示判定点」，点**「开始」**就行。
   - 改勾选功能后，需要退出当前这一局再重新点「开始」才会生效。

### 常见小提示

- **缺主板 BIOS / 父集**：部分游戏（如 Neo Geo、Sega ST-V、Konami GX、NMK004、SKNS、NAOMI 等基板）需要把对应的 BIOS 或父集 ZIP 和游戏 ROM 放在同一个文件夹里一起导入，具体每款需要哪些文件可以直接查 [GAMES.md](GAMES.md)。
- **为什么只支持特定版本的 ROM？**：小判定和自动雷需要精准定位游戏程序的内存和指令地址，所以导入时会校验 ROM 哈希，确保不会因为版本对不上导致死机或判定错位。
- **MAME vs ARCADE 兼容**：绝大部分游戏同时支持 MAME 0.289 和 ARCADE 0.262；极少数较老 ROM 版本因芯片校验差异需配合对应版本的模拟器。
- **关于练习与录像**：本工具只为单人爽玩和练习服务，请勿用开了小判定或自动雷的录像去冒充原版一币通关（1CC）或高分纪录。

## 自己编译

完全不需要装 Python、VS 或第三方依赖——只要是 Windows 10/11，直接用系统自带的 .NET 编译器就能几秒编出完全一样的 `STG Assistant.exe`：

```powershell
# 1. 编译单文件 STG Assistant.exe（把 Launcher 下的脚本、Lua 和配置自动内嵌进 EXE）
.\Tools\build_launcher.ps1 -Output ".\STG Assistant.exe" -LauncherDirectory ".\Launcher"

# 2. 跑一次界面自检
.\STG Assistant.exe --check-ui
```

也可以参考 [.github/workflows/ci.yml](.github/workflows/ci.yml) 查看完整的自动化校验与打包流程。

## 开源协议与反馈

使用 **MIT** 协议开源，见 [LICENSE](LICENSE)。

- 遇到某款游戏判定点偏了、自动雷没触发、或者新版本报错，欢迎直接提 [Issue](https://github.com/applerzy/stg-assistant/issues)，附上**游戏名、模拟器版本和简单现象**就行。
