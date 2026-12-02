# 新增与替换小游戏指南（面向百/千款游戏扩展）

## 1. 替换初始的两个模板游戏

初始仓库内置了两个极简占位游戏：
- `games/template-sprint/`
- `games/template-arena/`

当你准备好自己的新游戏时：
1. 删除这两个目录，并从 `catalog/games.json` 的 `games` 数组中移除对应条目；
2. 使用脚手架命令添加你的新游戏：
   ```bash
   npm run new-game -- laser-tag "激光捉迷藏" "Laser Tag" survival
   ```
3. 在 `games/laser-tag/game.gd` 中实现你的游戏逻辑（可选：将封面图放置于 `apps/desktop/ui/covers/<id>.png` 并在 `catalog/games.json` 中配置 `cover`）；
4. 运行 `npm test` 与 `npm run lint:mods` 验证清单、脚本规范与打包完整性；
5. 运行 `npm run build:release` 生成最新安装包与生产包。

## 2. 小游戏开发约定

- **懒加载**：在 `main.gd` 中只向 `mpm-core` 注册元数据与 `scene_factory: Callable`，不要在 `_mod_init` 阶段编译重型场景或网格。
- **动态人数**：永远从 `PlayerManager.player_presences.keys()` 读取实际参赛者列表，不写死 4 人或 8 人，确保在 8 / 10 / 12 / 16 人局及人机局中都能正常运行。
- **标准信号**：游戏节点需声明并发射 `host_loaded`、`minigame_loaded`、`minigame_ready`、`player_scored`、`player_scores_finalized`、`minigame_finished` 信号以及 `cleanup_rpc()`。
