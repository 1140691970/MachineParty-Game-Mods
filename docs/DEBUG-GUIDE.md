# 本地 Debug 直开调试指南（PowerShell）

本指南介绍如何在 **Windows PowerShell** 中通过 `scripts/debug-game.mjs`（`npm run debug:game`）直接拉起自定义 Mod 小游戏调试窗口，用于本地联调、断点与日志排查。

> [!IMPORTANT] > **CMD 与 PowerShell 写法区别**：
>
> - **CMD 命令提示符**（提示符为 `C:\...>`）：**不要加单引号**，直接写 `--`：  
>   `npm run debug:game -- template-arena --players=8`
> - **PowerShell**（提示符为 `PS C:\...>`）：`--` 需要加单引号 **`'--'`**：  
>   `npm run debug:game '--' template-arena --players=8`
> - **通用推荐（CMD / PowerShell 均完全一致）**：直接调用 `node`，无需任何 `--`：  
>   `node scripts/debug-game.mjs template-arena --players=8`

---

## 1. 进入项目根目录

所有命令均在仓库根目录执行：

```powershell
cd <仓库根目录> # 例如 cd path\to\MachineParty-Game-Mods
```

### 环境自动探测与常用路径覆盖

启动器会自动按顺序探测以下路径；如你的机器路径不同，可通过参数或环境变量显式指定：

- **Godot 4.5+ 可执行文件**：
  - 优先：`--godot=<路径>` > 环境变量 `$env:GODOT_BIN` > 本地工具目录 / `PATH` 中的 `godot`
- **官方 `Machine Party.pck`**（用于挂载官方 GLB 人物模型与道具资源）：
  - 优先：`--pck=<路径>` > 环境变量 `$env:MP_PCK_PATH` > 自动扫描 `C:`–`H:` 盘常见 Steam 安装目录

```powershell
# 示例：临时在当前 PowerShell 会话指定路径（可选）
$env:GODOT_BIN = "C:\Tools\Godot\Godot_v4.5.2-stable_win64_console.exe"
$env:MP_PCK_PATH = "C:\Program Files (x86)\Steam\steamapps\common\party project\Machine Party_Windows\Machine Party.pck"
```

---

## 2. 调试自定义 Mod 小游戏

Mod 小游戏定义在 `catalog/games.json`，通过临时独立 Godot 工程直接运行 `games/<game-id>/game.gd` 并自动挂载官方 `Machine Party.pck`，与正式 Mod 代码及打包流程完全解耦。

### 查看所有可调试的 Mod 小游戏

```powershell
npm run debug:game '--' --list
```

该命令会列出 `catalog/games.json` 中注册的全部小游戏（默认为 `play-dead-gatling`，同时包含模板小游戏与社区小游戏）。

### 常用启动示例

```powershell
# 1. 默认拉起 play-dead-gatling（8 人，1280x720 窗口）
npm run debug:game

# 2. 指定 Mod 小游戏、模拟人数（1~12）与分辨率
npm run debug:game '--' play-dead-gatling --players=12 --resolution=1280x720
npm run debug:game '--' template-arena --players=8
npm run debug:game '--' template-sprint --players=12

# 3. 显式传入 Godot 与 PCK 路径
npm run debug:game '--' play-dead-gatling --players=8 --godot="C:\Tools\Godot\Godot_v4.5.2-stable_win64_console.exe" --pck="C:\Program Files (x86)\Steam\steamapps\common\party project\Machine Party_Windows\Machine Party.pck"

# 4. 启动后自动截图并退出（适合快速验证画面）
npm run debug:game '--' play-dead-gatling --players=8 --screenshot="dist/debug-screenshots/gatling.png"

# 5. 无头 Smoke 自检（校验所有角色官方 GLB 模型加载且无脚本报错）
npm run debug:game '--' play-dead-gatling --players=8 --smoke
npm run debug:game '--' play-dead-gatling --players=12 --smoke
```

### 调试窗口内快捷键

| 按键  | 功能                                                    |
| :---- | :------------------------------------------------------ |
| `F5`  | 重新开始当前回合                                        |
| `F6`  | 切换 `8P` / `12P` 模拟玩家人数                          |
| `F8`  | 切换鼠标捕获 / 显示光标（第一人称关卡推荐用于切出鼠标） |
| `F12` | 保存当前画面 PNG 截图到 `dist/debug-screenshots/`       |

---

## 3. 完整 CLI 参数速查

查看脚本内置帮助：

```powershell
npm run debug:game '--' --help
```

等价的直接 `node` 调用方式（不需要写 `'--'`）：

```powershell
node scripts/debug-game.mjs --list
node scripts/debug-game.mjs play-dead-gatling --players=8
```
