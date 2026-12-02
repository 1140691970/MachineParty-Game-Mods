# 更新日志（Changelog）

所有版本遵循语义化版本规范（`vX.Y.Z`）。

## [v0.0.1] - 2026-12-02

首个公开开源版本。

### 核心能力
- **双向兼容 `mpm-core v0.2.0` 底座与自研加载器**：完整接入 MIT 开源 [`JamesGZM/mpm-core`](https://github.com/JamesGZM/mpm-core) (`v0.2.0`) 与无头校验工具链 `sdk/mpm-core/`（通过 `catalog/mpm-core-lock.json` 锁定 SHA-256 校验），并搭配清洁自研 Godot GDPC v3 加载器（`mpgm_bootstrap.gd` + `pck_loader.rs`），支持外部第三方 `mpm-core` 模组双向兼容。
- **默认 12 人联机自动适配 (`mpgm-multiplayer v0.0.1`)**：默认支持最高 12 人联机，局内依据实际到场人数自动适配（4 人走原版 4 人规则、5–8 人走 8 人规则、9–12 人动态扩容），灵感致谢 `DarkJadeStone/MachineParty-Overtime`。
- **多难度内置房间人机 (`mpgm-bots v0.0.1`)**：全面覆盖官方 16 款小游戏与自定义小游戏，大厅支持一键“添加人机 / 补满房间 / 清空”、全局与单 Bot 难度切换（简单 / 普通 / 困难 / 噩梦）以及防卡死 Watchdog 恢复机制。
- **多款原版小游戏 12 人深层兼容修复**：涵盖凿刻、吸烟小憩（V 型双排错位、双侧独立杀戮推车与原版内凹风扇复刻）、隧道险境（9/10 号全高度门洞复刻）、人工筛选（修复 8–12 人传送带物品排队与材质隔离）、脊柱粉碎者、办公室小刀、旋转迪斯科等。
- **内置 10 款小游戏（自研 + 社区合集 + 开发模板）**：
  - 原创小游戏：`play-dead-gatling`（装死躲加特林，`v0.0.1`）；
  - 按 `GPL-3.0-only` 协议完整引入 `JamesGZM` 7 款社区小游戏：`roller-carnival` (`v0.1.16`)、`bubble-blitz` (`v0.1.10`)、`spike-ring` (`v0.1.8`)、`core-heist` (`v0.1.5`)、`bomb-cart` (`v0.1.5`)、`voltage-greed` (`v0.1.3`)、`bonus-standoff` (`v0.1.3`)；
  - 脚手架模板：`template-sprint` (`v0.0.1`)、`template-arena` (`v0.0.1`)。
- **Arcade Foundry 桌面端 (`v0.0.1`)**：基于 Rust + Tauri 2，自动识别 Steam《Machine Party》副本，支持一键安装/停用模组、SHA-256 校验无损还原纯净版、小游戏封面图库与显示/隐藏切换、作者署名与清单白名单仓库跳转、外部 `.zip` 模组导入/移除、一键启动 Steam 游戏及三语界面（简体中文 / 繁體中文 / English）。
- **开源合规与治理文件**：补齐 `GPL-3.0-only` 开源协议（[LICENSE](LICENSE)）、第三方致谢与免责声明（[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)）、[CONTRIBUTING.md](CONTRIBUTING.md)、[SECURITY.md](SECURITY.md) 与 [SUPPORT.md](SUPPORT.md)。
