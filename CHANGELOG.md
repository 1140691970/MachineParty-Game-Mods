# 更新日志（Changelog）

所有版本遵循语义化版本规范（`vX.Y.Z`）。

## [v0.0.2] - 2026-12-03

全面稳定性、多人联机性能优化、人机共存修复与多人数公平计分平衡版本。

### 公平与平衡计分（参考原版 2–4 人体系）
- **新增共享 N 人计分平衡引擎 (`core/mpgm-multiplayer/score_balancer.gd`)**：保持 2–4 人局与原版分差完全一致（0–3 / 1–4 分），5–8 人封顶基础分 4 分（含奖励上限 5 分），9–12 人封顶基础分 5 分（含奖励上限 6 分），杜绝单局小游戏直接拿 12–22 分破坏整场总分平衡；并在服务器 `player_scores_finalized` 链路加装安全兜底归一化。
- **修复多款官方小游戏多人扩分**：修复 `override_escalator_pit.gd`（原 2*i 高达 22 分）、`override_exploding_collar_race.gd`、`override_green_pea.gd`、`override_spine_breaker.gd`（不再将断线玩家算作加分人头）、`override_forklift_certified.gd`（改为队伍名次计分）、`override_knife_at_the_office.gd` 与 `override_duck_hunt.gd`。
- **修复全部自定义小游戏多人计分**：统一平衡 `play-dead-gatling`（含同分并列与断线 0 分）、`roller-carnival`、`bubble-blitz`、`spike-ring`、`voltage-greed`、`bonus-standoff`（去除团队 2 倍放大）、`bomb-cart`（时间到结算封顶 4 分）、`template-sprint` 与 `template-arena`。

### 人机与真人共存 & 防互斥修复
- **真人加入自动腾位踢出人机**：`override_enet_backend.gd`、`override_steam_backend.gd` 与 `mpgm-bots/main.gd` 在真人加入接近满房时优先腾出多余人机席位；修复容量缩减未同步客户端、客户端进大厅清零名册竞态、大厅 3D 席位被刷新隐藏冲突以及 `mpm-core` 检测 `FIRST_ID` 常量失败（始终返回 0 个人机）的问题。
- **修复人机细节与非主机误判**：`roller_carnival_game.gd` 显式区分 Bot 与断线真人；`override_duck_hunt.gd` 在猎手池耗尽时自动补池（修复 6 人局第 4 轮无猎手）；修复简报自动准备键缺失卡死与 Bot 身份启发式误判。

### 多人联机性能与防闪退优化
- **消除节点挂载级联与客户端高帧率卡顿**：收窄 `mpgm-multiplayer/main.gd` `_on_node_added` 钩子仅匹配小游戏根节点；开启 `net_perf_optimizer.gd` Tier 1（5–8 人）同步节流并纳入 Bot 数量；消除 `override_duck_hunt_duck.gd` 与 `override_exploding_collar_race_player.gd` 客户端 600Hz 全子树 DFS；缓存 `ForkliftCertifiedBrain`、`JunkPlatformBrain`、`ScavengerChairsBrain`、`SmokeBreakBrain`、`ExplodingCollarBrain` 与 `DuckHuntHunterBrain` 的节点扫描和射线检测；批量化 `_fill()` / `_clear_all()` 大厅刷新；`play-dead-gatling` 解决每轮网格泄漏、60Hz 按键 RPC 刷屏、20Hz 相机/角色瞬移卡顿并缓存材质。
- **全面防闪退空指针/越界保护**：补齐计分板残影隐藏与 `is_instance_valid` 校验（`override_score_screen.gd`、`override_order_manager.gd`、`override_briefing.gd` ENet 邀请崩溃、`override_chisel_round_eliminate.gd` `await` 后对象失效、`override_manufacture_gun_player.gd`、`override_junk_platform.gd`、`override_forklift_certified.gd`、`override_burn_recycle_player.gd`、`override_smoke_break_trolley.gd`、7 个自定义游戏 `official_minigame.gd` 离线/无 peer 保护）。

### 桌面端与打包安全修复
- 修复 `suite.rs` 中 `remove_external_mod` 路径校验与内置游戏误删风险、`set_max_players` / `toggle_mod` 缺少游戏运行检查与核心保护、`extract_zip_safe` 解压体积上限（256 MiB）及 `entry_rel` 路径检查；修复 `app.js` 开关失败回滚、`maxPlayers` 状态同步与按钮防连点；`pack-mods.mjs` 打包前清理旧版本 `.zip`。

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
