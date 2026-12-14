<div align="center">

<img src="apps/desktop/src-tauri/icons/128x128@2x.png" width="80" alt="MachineParty Game Mods 图标">

# MachineParty Game Mods · 机械狂欢游戏模组中心

### 面向《Machine Party》的独立开源 12 人联机扩容、多难度内置人机与可扩展小游戏套件。

自动识别本机 Steam [《Machine Party》](https://store.steampowered.com/app/4108000/Machine_Party/) 副本，支持一键安装模组套件、无损校验还原纯净版，并提供面向海量自研及社区小游戏的按需懒加载架构。

<p align="center">
  <a href="CHANGELOG.md"><img src="https://img.shields.io/badge/release-v0.0.2-C99A49?style=flat-square" height="24" alt="Release: v0.0.2"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--only-64748B?style=flat-square" height="24" alt="License: GPL-3.0-only"></a>
</p>

<p align="center">
  <a href="#快速开始"><img src="https://img.shields.io/badge/Windows-x64-D99A24?style=flat-square" height="24" alt="Windows: x64"></a>
  <a href="catalog/games.json"><img src="https://img.shields.io/badge/Steam-Machine%20Party%20v2.1.2-7A2431?style=flat-square" height="24" alt="Steam: Machine Party v2.1.2"></a>
  <a href="https://github.com/1140691970/MachineParty-Game-Mods"><img src="https://img.shields.io/badge/GitHub-MachineParty--Game--Mods-1F2937?style=flat-square" height="24" alt="GitHub Repository"></a>
</p>

**[核心特性](#核心特性)** · **[快速开始](#快速开始)** · **[新增小游戏](docs/ADDING-GAMES.md)** · **[调试指南](docs/DEBUG-GUIDE.md)** · **[更新日志](CHANGELOG.md)**

**简体中文** · [English](docs/readme/README.en.md)

</div>

---

## 核心特性

| 12 人联机动态适配                                                                                               | 内置安全加载与无损还原                                                                 | 面向海量小游戏的懒加载中心                                                            |
| --------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| 默认支持最高 **12 人联机**，局内根据实际到场人数自动适配（4 人局走原版 4 人、5–8 人走 8 人、9–12 人动态扩容）。 | 修改前自动检测游戏进程关闭与文件指纹，创建可完整还原的本地备份；支持“一键还原纯净版”。 | 基于 `mpm-core` Hub v3 与按需懒加载注册机制，支持持续扩展海量自研与第三方社区小游戏。 |

- **完全独立运行**：内置洁净自研 Godot `GDPC v3` 无损补丁加载器（`apps/desktop/src-tauri/assets/mpgm_bootstrap.gd` + `src/pck_loader.rs`，支持 MPML API v2 与 `minLoaderApi` / `requireVersions` 校验），不分发任何游戏原版文件。
- **双向生态兼容**：底层全面接入官方 MIT 开源 [`JamesGZM/mpm-core`](https://github.com/JamesGZM/mpm-core) (`v0.2.0`) 与无头校验工具链（`sdk/mpm-core/`），并通过 SHA-256 锁定构建校验。本仓库产出小游戏可直接被外部基于 `mpm-core` 的项目引用，外部第三方 `mpm-core` 小游戏也可无缝导入运行。
- **多难度内置人机 (`mpgm-bots`)**：与 12 人联机上限实时联动，覆盖全官方小游戏及新小游戏，提供 **简单 / 普通 / 困难 / 噩梦** 四档难度、单 Bot 难度切换及防卡死 Watchdog，房主可在大厅一键“+ 添加人机 / 补满房间 / 清空”。
- **Arcade Foundry 桌面管理端**：基于 Rust + Tauri 2 + 原生 ES 模块，内置简体中文 / 繁體中文 / English 三语界面，支持小游戏封面预览与一键显示/隐藏切换、作者署名与白名单仓库跳转、外部 `.zip` 模组导入/移除以及一键启动 Steam《Machine Party》。

## 目录结构

| 目录                                     | 说明                                                                                                                  |
| ---------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `core/mpm-core/`                         | 官方 MIT 开源 `mpm-core v0.2.0` 共享运行库（Hub v3、Team Party 适配、对象池、事件总线、Hook 链）                      |
| `sdk/mpm-core/`                          | `mpm-core` 开发与无头验证工具链（`mock_loader.gd`、`mock_game_env.gd`、`lint.mjs`、MIT `LICENSE`）                    |
| `core/mpgm-multiplayer/`                 | 12 人联机扩容底座（默认 12 人，按实际人数自动适配 2–12 人与原版小游戏场景）                                           |
| `core/mpgm-bots/`                        | 内置房间人机模组（多难度 AI 行为树与防卡死 Watchdog，单机/联机随时开局）                                              |
| `games/rail-eist/`                       | 原创高空悬崖过山车夺盔混战小游戏（铁轨夺宝，含官方 GLB 人物模型与 8/12 人动态扩容）                                   |
| `games/cut-off-chaos/`                   | 原创 1200m 工业高架暴力摩托竞速小游戏（别车大乱斗，含官方 GLB 人物模型与 1–12 人动态扩容）                            |
| `games/roller-carnival/` 等 7 款社区游戏 | 按 `GPL-3.0-only` 协议引入的 `JamesGZM` 社区小游戏合集（详见下表与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)） |
| `apps/desktop/`                          | 独立桌面安装器（Rust + Tauri 2 + 原生 ES 模块 + 小游戏封面图库）                                                      |
| `catalog/games.json`                     | 统一模组与小游戏注册清单（当前套件版本 `v0.0.2`）                                                                     |
| `scripts/`                               | 确定性打包、发布构建、契约测试、本地调试与新游戏脚手架                                                                |

## 内置核心模块与小游戏

清单定义于 [catalog/games.json](catalog/games.json)（套件版本 **`v0.0.2`**）：

### 核心模块（3 个）

| 模块                    | 版本     | 作者     | 说明                                                                                |
| ----------------------- | -------- | -------- | ----------------------------------------------------------------------------------- |
| `core/mpm-core`         | `v0.2.0` | JamesGZM | 官方 MIT 共享运行库（Hub v3、`team_support`、`fx_pool`、`event_bus`、`hook_chain`） |
| `core/mpgm-multiplayer` | `v0.0.2` | k        | 12 人联机扩容底座（8 人场景兼容适配致谢 MIT 协议 `MachineParty-Overtime`）          |
| `core/mpgm-bots`        | `v0.0.2` | k        | 2–12 人大厅内置多难度人机与自动补满                                                 |

### 内置小游戏（10 款）

| 小游戏                  | 版本      | 作者     | 类型 | 说明                                                            |
| ----------------------- | --------- | -------- | ---- | --------------------------------------------------------------- |
| `games/rail-eist`       | `v0.0.2`  | k        | 竞速 | 铁轨夺宝：悬崖过山车夺盔战，躲激光与摆锤、抢盔乘车开炮返程得分   |
| `games/roller-carnival` | `v0.1.16` | JamesGZM | 竞速 | 滚筒嘉年华：按实际人数自动开局，跳跃与短蹲躲避加速滚筒          |
| `games/bubble-blitz`    | `v0.1.10` | JamesGZM | 派对 | 泡泡爆破：3 滴血结合版泡泡堂对抗，含 4 套随机地图与传送带       |
| `games/spike-ring`      | `v0.1.8`  | JamesGZM | 生存 | 尖刺圆环：60 秒重工业环形生存赛，躲激光与缩圈并推搡抢空投       |
| `games/core-heist`      | `v0.1.5`  | JamesGZM | 派对 | 能源抢夺战：纯组队 75 秒对抗（需 Team Party），双人合抬核心加速 |
| `games/bomb-cart`       | `v0.1.5`  | JamesGZM | 派对 | 炸弹推车：2–4 队 75 秒轨道攻防（需 Team Party），抢占蒸汽阀助推 |
| `games/voltage-greed`   | `v0.1.3`  | JamesGZM | 生存 | 高压绩效：3 轮电椅贪心博弈，按住刷分、松手锁分或踹踏陷害对手    |
| `games/bonus-standoff`  | `v0.1.3`  | JamesGZM | 派对 | 暗枪分红：5 轮地下金库纯鼠标圆桌对峙，抢金、开枪或缩盾诱骗      |
| `games/cut-off-chaos`   | `v0.0.2`  | k        | 竞速 | 别车大乱斗：1200m 工业高架暴力摩托竞速，躲路障积水、挥拳与丢香蕉皮 |
| `games/mingle-doors`    | `v0.0.1`  | kk       | 生存 | 绝命抢房：2–12 人环形转盘与数字安全门生存淘汰战，凑够门牌人数并在5秒内撤离 |

## 快速开始

### 1. 运行自动化测试与静态检查

```bash
npm test
npm run lint:mods
npm run test:rust
npm run lint:rust
```

### 2. 启动桌面安装器开发模式

```bash
npm run dev
```

### 3. 一键打包（产出便携安装包与正式生产包）

```bash
npm run build:release
```

产出目录（构建产物均被 `.gitignore` 忽略，不会误提交至代码仓）：

- `dist/installer/MachineParty-Game-Mods-Portable-v0.0.2/` — **便携版桌面安装器**（含 `.exe` 与内置 `payload/`）
- `dist/production/MachineParty-Game-Mods-Prod-v0.0.2.zip` — **正式生产整合包**（标准 `mods/` 目录 + SHA-256 清单）
- `dist/production/packages/*.zip` — **单游戏确定性生产包**

### 4. 快速新增或调试小游戏

详见 [docs/ADDING-GAMES.md](docs/ADDING-GAMES.md) 与 [docs/DEBUG-GUIDE.md](docs/DEBUG-GUIDE.md)，或使用脚手架一键生成：

```bash
npm run new-game -- my-awesome-game "我的新游戏" "My Awesome Game" party
```

## 隐私与本地数据说明

本桌面端**不包含任何遥测、统计分析或静默网络上报**。用户选择的游戏路径、每副本安装状态与还原备份均仅保存在本机磁盘；未经过用户确认且确认游戏已关闭前，不会修改任何游戏目录文件。外部链接跳转仅限 `catalog/games.json` 与桌面端白名单登记的作者主页。提交问题与诊断日志前请先参阅 [SECURITY.md](SECURITY.md)。

## 参与贡献与支持

- 参与开发与提 PR 请先阅读 [CONTRIBUTING.md](CONTRIBUTING.md)；
- 安装或运行排查请见 [SUPPORT.md](SUPPORT.md)；
- 安全漏洞请遵循 [SECURITY.md](SECURITY.md) 私密报告。

## 开源协议与免责声明

本项目依据 [GNU General Public License v3.0 only](LICENSE)（SPDX: `GPL-3.0-only`）开源发布，永久免费提供源码与社区构建。

MachineParty Game Mods 为非官方社区开源项目，与《Machine Party》原游戏开发者及发行商无任何从属、合作或官方授权关系。**《Machine Party》游戏本体及相关美术/模型/音频等资产版权均归原权利人所有；本仓库不分发、不包含任何原版游戏文件或受版权保护资产**，仅提供运行期模组脚本与本地安全补丁工具。详细第三方版权与依赖声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 致谢

- **特别感谢 [JamesGZM（machine-party-mod-manager）](https://github.com/JamesGZM/machine-party-mod-manager)**（GPL-3.0-only）：本项目主要参考了其创建与注册自定义小游戏的方法（`mpm-core` Hub / 懒加载小游戏架构约定）、使用了其内置房间人机实现思路（`lobby-bots`），并借鉴了其开源治理规范与玩家文件指纹/无损备份还原设计，同时按 `GPL-3.0-only` 协议完整引入了其 7 款社区小游戏模组。
- **特别感谢 [DarkJadeStone（MachineParty-Overtime）](https://github.com/DarkJadeStone/MachineParty-Overtime)**（MIT License）：本项目将联机上限从 8 人进一步拓展至 **12 人** 的核心灵感源自 `MachineParty-Overtime` 作者的开创性工作。
- **感谢 [Krunk-theduck（MPML）](https://github.com/Krunk-theduck/MachinePartyModLoader)**：确立了《Machine Party》社区模组包加载入口规范。
- 感谢 [Tauri](https://tauri.app/) 与 `apps/desktop/src-tauri/Cargo.lock` 中列出的开源 Rust 生态组件。
