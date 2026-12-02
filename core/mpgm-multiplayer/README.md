# MPGM Multiplayer Capacity（多人联机扩容底座）

`mpgm-multiplayer` 是内置于 **MachineParty Game Mods** 的多人联机扩容底座（`priority: -90`，开源协议：`GPL-3.0-only`），其中 8 人场景布局与坐标兼容部分基于 MIT 协议的 `DarkJadeStone/MachineParty-Overtime`（Copyright (c) 2026 DarkJade335）进行适配并扩展至 16 人：

- 默认支持 **16 人联机**，按实际在线玩家人数自动适配（≤4 人走原版 4 人逻辑、5–8 人走 8 人逻辑、9–16 人按真实人数动态扩展），无需手动切换人数上限；
- 自动扩容 `NetworkManager.max_player_count`、Steam 房间人数上限、大厅座位数组与服装配色池；
- 根据本局实际玩家人数动态适配过场准备页与 3D 计分板排版，避免卡片重叠或溢出；
- 通过 `Engine` Meta `&"mpgm_multiplayer"` 向 `mpgm-bots` 和所有自定义小游戏广播当前房间上限。
