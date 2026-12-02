# 装死躲加特林（Play Dead Gatling）

80m 废墟逃生关卡小游戏模组，支持 2–16 人（含内置人机）。

## 玩法

从 Z=0 起点出发，躲避空中加特林无人机扫射，穿越四段式废墟关卡，在防爆门闭合前逃入终点安全屋。

- **四段式关卡**（`Z: 0 → 80m`）：
  - **区域 A（0–12m）起点废料装卸台**：后方履带碎石墙开局 6 秒后启动追击，起跑木栅栏可翻越。
  - **区域 B（12–42m）拆车废墟场**：梅花桩掩体（硬质防弹车壳 + 软质木箱），生锈铁皮斜坡滑行增益，废墟中散布着倒下的机械狂欢工人。
  - **区域 C（42–64m）熔渣断桥**：悬空工字钢桥通行，落入熔渣深坑即淘汰。
  - **区域 D（64–80m）终点防爆门**：液压落闸防爆门，最后 3 秒底部留缝 0.85m，仅低姿滑铲可钻入。

- **核心机制**：按住 `Shift / Ctrl / C` 装死（低姿）躲过加特林射线；硬质掩体可挡射线。

- **8/16 人动态扩容**：`≤8` 人走 StandardMode（16m 宽、单排出生、2 主桥、5m 门、1 无人机），`>8` 人走 ExpandedMode（24m 宽、双排出生、3 主桥、8m 门、2 无人机）。

## 操作

以追尾相机（朝 +Z / 终点方向看）为参照的标准 WASD：

| 按键 | 功能 | 世界方向 |
| --- | --- | --- |
| `W` / `↑` | 前（朝终点冲刺） | `+Z` |
| `S` / `↓` | 后 | `-Z` |
| `A` / `←` | 左（屏幕左） | `+X` |
| `D` / `→` | 右（屏幕右） | `-X` |
| `Shift` / `Ctrl` / `C` | 装死（低姿躲扫射、滑铲） | — |

> 相机朝 +Z 时其 right 轴为世界 `-X`，因此「屏幕左 = 世界 +X」「屏幕右 = 世界 -X」。
> 同时支持手柄左摇杆，与键盘方向一致；角色朝向会随移动方向平滑转动。

## 架构（遵循本项目 template-sprint / template-arena 惯例）

**完全自包含单文件 `game.gd`**——不加载任何兄弟脚本、不使用 `_load_sibling_script` 懒加载（该写法在本项目 loader 下会因路径未注册而返回 null，是首轮闪退根因）。本项目所有小游戏（`template-sprint` / `template-arena` / `play-dead-gatling`）均用同一份内联的官方角色建模块。

- **角色：机械狂欢官方人物模型**（与参考项目 roller-carnival 一致）
  - `res://minigames/exploding_collar_race/models/main character2/main character2.glb` 官方 GLB 骨架，34 骨骼，含 `hat` / `head` 挂点。
  - 官方西装 / 手靴 / 眼睛纹理（按玩家索引轮换 6 色西装）、官方帽子（`tophat` / `hard hat` / `cap blade`）、官方墨镜、`Terminal F4` 名字牌、`standing_idle_dynamic` 待机动画。
  - 所有官方资源一律先 `ResourceLoader.exists()` 探测再 `load()`：**真实游戏内 `Machine Party.pck` 天然挂载，必定渲染官方 GLB 人物**；仅当官方 pck 未挂载（独立预览 / 无游戏本体）时才退回程序化人形（非胶囊体）兜底，绝不崩溃。
  - 关卡几何仍用程序化几何体（`StandardMaterial3D` + `BoxMesh` / `CylinderMesh`）；场景中的「倒下工人」也用官方 GLB 躺倒摆放。
- `official_minigame.gd`：官方 Minigame 生命周期（局内选择游戏），与 template-sprint 一致。
- `main.gd`：通过 `mpm-core` 元数据轻注册 + `scene_factory` 懒加载接入 Hub（与 template-sprint 一致）。

## 后续可选优化

- 联机移动输入同步（当前简化：本地角色读输入，其余角色走简化 AI 驱动，AI 朝终点 +Z 前进）。
- 白盒机关（履带碎石墙 / 掩体 / 断桥 / 防爆门 / 无人机）替换为正式美术资源。
