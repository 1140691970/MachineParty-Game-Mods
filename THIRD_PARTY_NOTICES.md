# 第三方声明与版权归属（Third-Party Notices）

[English](docs/readme/README.en.md#license--legal-notices) · **简体中文**

**MachineParty Game Mods（机械狂欢游戏模组中心）** 依据 [GNU General Public License v3.0 only](LICENSE)（SPDX: `GPL-3.0-only`）开源发布，免费向社区提供。下列游戏本体、开源上游作品、封面图片、社区规范及第三方依赖分别归其各自权利人所有，并保留各自原有协议与权利。

---

## 1. 原版游戏与素材版权（Machine Party）

- **《Machine Party》**（Steam App ID：`4108000`）及其全部游戏本体程序、美术资源、模型、贴图、音效与商标版权均归原游戏开发者与发行商所有。
- 本项目为**非官方社区开源模组套件**，与原游戏开发者及发行商**无任何关联、赞助或官方授权关系**。
- 本仓库**不分发、不包含任何《Machine Party》原版游戏文件、`.pck` 资源包、受版权保护的二进制或解包资产**；桌面端与加载器仅在用户本地已合法拥有的 Steam 游戏副本上以运行时脚本覆写的方式工作，并在修改前校验指纹与创建可完整还原的备份。

---

## 2. 开源上游集成、适配与版权声明

### JamesGZM / mpm-core（MIT License）

- 仓库地址：<https://github.com/JamesGZM/mpm-core>
- 版权声明：`Copyright (c) 2026 MachineParty Mod Team / JamesGZM`
- **无修改完整集成**：本项目在 [core/mpm-core](core/mpm-core/) 与 [sdk/mpm-core](sdk/mpm-core/) 中依据 MIT 许可证完整集成了官方 `mpm-core v0.2.0` 共享运行库、无头测试沙盒（`mock_loader.gd` / `mock_game_env.gd`）与静态检查工具（`lint.mjs`），并通过 [catalog/mpm-core-lock.json](catalog/mpm-core-lock.json) 锁定构建校验（SHA-256），确保本仓库开发的小游戏可被外部项目直接引用，同时外部基于 `mpm-core` 开发的小游戏与工具也可在本项目中无缝运行。

### JamesGZM / machine-party-mod-manager（GPL-3.0-only）

- 仓库地址：<https://github.com/JamesGZM/machine-party-mod-manager>
- **社区小游戏模组引入与修改声明（GPL-3.0-only）**：本项目依据 `GPL-3.0-only` 协议完整引入了其全部 7 款社区小游戏模组（未引入其扩展/工具类模组），并在导入时保留原版权与作者署名（于 `2026-12-02` 仅对 `games/spike-ring/DESIGN.md` 执行本机路径脱敏，对各小游戏 `main.gd`/`mod.json` 适配 `mpm-core v0.2.0` 接口）：
  - `roller-carnival` (`v0.1.16`) — 滚筒嘉年华
  - `bubble-blitz` (`v0.1.10`) — 泡泡爆破
  - `spike-ring` (`v0.1.8`) — 尖刺圆环
  - `core-heist` (`v0.1.5`) — 能源抢夺战
  - `bomb-cart` (`v0.1.5`) — 炸弹推车
  - `voltage-greed` (`v0.1.3`) — 高压绩效
  - `bonus-standoff` (`v0.1.3`) — 暗枪分红
- **内置房间人机参考与派生声明（GPL-3.0-only）**：本项目 [core/mpgm-bots](core/mpgm-bots/) 的大厅人机机制参考了其 `lobby-bots` 设计思路，其中 [core/mpgm-bots/junk_platform.gd](core/mpgm-bots/junk_platform.gd) 派生并修改自其 `mods/lobby-bots/junk_platform.gd`（于 `2026-12-02` 适配 2–16 人扩容逻辑，遵循 `GPL-3.0-only`）。同时项目对齐了其开源治理结构与本地安全备份/指纹校验原则。

### DarkJadeStone / MachineParty-Overtime（MIT License）

- 仓库地址：<https://github.com/DarkJadeStone/MachineParty-Overtime>
- 版权声明：`Copyright (c) 2026 DarkJade335`
- **适配与扩展声明（MIT License）**：本项目中 [core/mpgm-multiplayer](core/mpgm-multiplayer/) 依据 MIT 许可证借鉴并适配了 `DarkJadeStone/MachineParty-Overtime` 的 8 人场景布局、座位坐标与多人兼容方案，并在其基础上独立扩展至 **16 人**动态自适应（2–4 人原版、5–8 人兼容 8 人布局、9–16 人动态扩容），无需下游编译载荷即可直接以运行时脚本方式运行。完整的原 MIT 许可文本见第 5 节。

### Krunk-theduck / MachinePartyModLoader（MPML）

- 仓库地址：<https://github.com/Krunk-theduck/MachinePartyModLoader>
- 感谢其确立的《Machine Party》社区模组加载器入口约定（`mod.json` / `_mod_init(loader)` 生态兼容习惯）。

---

## 3. 封面图片与游戏画面声明（Cover Images）

| 文件路径                                                                                                                                                                                                                                                                                                               | 来源                                 | 权利归属与说明                                                                                                             |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------ | -------------------------------------------------------------------------------------------------------------------------- |
| `apps/desktop/ui/covers/bomb-cart.png`<br>`apps/desktop/ui/covers/bonus-standoff.png`<br>`apps/desktop/ui/covers/bubble-blitz.png`<br>`apps/desktop/ui/covers/core-heist.png`<br>`apps/desktop/ui/covers/roller-carnival.png`<br>`apps/desktop/ui/covers/spike-ring.png`<br>`apps/desktop/ui/covers/voltage-greed.png` | `JamesGZM/machine-party-mod-manager` | 模组界面截图遵循 `GPL-3.0-only`；画面中所渲染的《Machine Party》游戏内角色、材质与环境资产版权归原游戏开发者与发行商所有。 |
| `apps/desktop/ui/covers/rail-eist.png`                                                                                                                                                                                                                                                                                 | 本仓库实机预览自截图                 | 模组界面截图遵循 `GPL-3.0-only`；画面中所渲染的《Machine Party》官方人物模型等游戏资产版权归原游戏开发者与发行商所有。     |

---

## 4. 软件与开源依赖声明

- 桌面安装器基于 [Tauri 2](https://tauri.app/) 构建，所使用的 Rust crate（包含 `serde`、`serde_json`、`rfd`、`steamlocate`、`sha2`、`hex`、`zip`、`sysinfo`、`windows-sys`、`file-id` 等）详见 [Cargo.toml](apps/desktop/src-tauri/Cargo.toml) 与 `Cargo.lock`，分别受其各自开源许可协议（主要为 MIT 或 Apache-2.0）约束。
- 桌面端图标（`apps/desktop/src-tauri/icons/*` 与 `apps/desktop/ui/logo.svg`）由本仓库自研脚本 [scripts/generate-icons.py](scripts/generate-icons.py) 原创生成，遵循 `GPL-3.0-only`。
- Windows 桌面端运行依赖系统组件 **Microsoft Edge WebView2**。
- 打包与测试脚本使用标准 **Node.js** 内置模块，无额外第三方 npm 运行时依赖。

---

## 5. 完整上游 MIT 许可文本

### 5.1 JamesGZM / mpm-core (`MIT License`)

```text
MIT License

Copyright (c) 2026 MachineParty Mod Team / JamesGZM

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### 5.2 DarkJadeStone / MachineParty-Overtime (`MIT License`)

```text
MIT License

Copyright (c) 2026 DarkJade335

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

## 6. 版权与合规反馈

如果您是原游戏权利人、模组作者或相关贡献者，认为本仓库中存在任何版权标注遗漏、署名方式需要调整或应当移除的内容，请通过仓库 Issues 联系维护者，我们将在核实后第一时间配合修改或删除。
