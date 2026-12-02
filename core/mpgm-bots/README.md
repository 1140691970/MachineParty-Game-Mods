# MPGM Lobby Bots（内置人机模组）

`mpgm-bots` 是内置于 **MachineParty Game Mods** 的全关卡人机模组（`priority: -80`）：

- 与 `mpgm-multiplayer` 自动联动，适配 2–16 人房间容量与全部 16 个官方小游戏；
- 大厅提供 **+ 添加人机**、**补满房间**、**清空** 与 **默认难度（简单 / 普通 / 困难 / 噩梦）** 按钮，且支持在人机列表中单独点击切换每个 Bot 的难度（持久化于 `config.json`，局内不设难度快捷键）；
- 内置反应延迟、准确率、操作节奏、空间预判与推搡侵略度参数曲线，以及空间移动/定点交互双模式防卡死 Watchdog；
- 每个机器人拥有独立 ID、随机装扮、就绪状态与输入隔离，自动完成回合加载握手。
- 开源协议：`GPL-3.0-only`；设计思路与 `junk_platform.gd` 参考并改写自 `JamesGZM/machine-party-mod-manager`（`lobby-bots`，GPL-3.0-only）。
