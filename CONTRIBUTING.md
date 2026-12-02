# 参与贡献指南（Contributing）

[English](docs/readme/README.en.md) · **简体中文**

欢迎提交 Bug 反馈、Windows 实机测试结果、自研小游戏模组、翻译修正与代码 PR！提交前请先阅读以下约定，以便快速评审与合并。

## 开始之前

- 使用疑问或安装问题请先查看 [SUPPORT.md](SUPPORT.md)。
- 安全漏洞请勿公开提交 Issue，请按 [SECURITY.md](SECURITY.md) 所述流程私密反馈。
- 大型架构调整或新增核心模块前建议先提 Issue 讨论；小修、小游戏 Bug 修复与文档完善可直接提交 PR。

## 开发与测试命令

在修改代码后、提交 PR 前，请务必在仓库根目录运行并通过以下检查：

```bash
npm test
npm run test:rust
npm run lint:rust
```

## 工程与安全规范

1. **绝不提交游戏原版受版权保护文件**：严禁向仓库上传《Machine Party》原版 `.pck`、`Machine Party.exe`、解包模型/贴图/音频等任何游戏本体资产。
2. **玩家文件安全原则**：涉及读写游戏目录的改动必须保留“关闭游戏检查 + 指纹校验 + 可还原备份”机制，绝不静默覆盖未知第三方文件。
3. **无遥测、无未声明网络请求**：禁止私自接入统计分析、遥测上报或未知远程端点；禁止提交个人路径、Steam ID、密钥或个人备份日志。
4. **模板与自研小游戏规范**：新增小游戏请使用 `npm run new-game` 脚手架生成，详见 [docs/ADDING-GAMES.md](docs/ADDING-GAMES.md)。
5. **界面改动需附截图**：桌面端 UI 或局内视觉调整请附带实机截图，并说明所测试的 Windows 与游戏版本。

## 开源协议与署名要求

- 本仓库贡献代码统一遵循 [GNU General Public License v3.0 only](LICENSE)（`GPL-3.0-only`）。
- 请仅提交您拥有合法权利公开贡献的代码或原创素材；若借鉴或改编任何第三方开源实现，必须保留原版权声明并在 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) 中完整署名出处。
