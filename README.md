# Rime 输入法：安装 · 备份 · 排障 一站式教程

Windows 上小狼毫（Weasel）+ 雾凇拼音（rime-ice）的完整实践指南合集，来自真实踩坑经验。

## 文档列表

| 文档 | 说明 | 适用场景 |
|---|---|---|
| [weasel-rime-ice-install-guide.md](weasel-rime-ice-install-guide.md) | 小狼毫 + 雾凇拼音 Windows 10 安装指南 | 从零安装，含 64 位残留清理、部署排障 |
| [rime-github-backup-manual.md](rime-github-backup-manual.md) | Rime 配置备份到 GitHub 私有仓库的执行手册 | 备份配置、换电脑一键恢复 |
| [ghost-ime-cleanup-guide.md](ghost-ime-cleanup-guide.md) | 微软拼音「幽灵输入法」彻底清理教程 | 卸载输入法后残留幽灵项的处理 |
| [weasel-update-fix-guide.md](weasel-update-fix-guide.md) | 小狼毫更新失败与升级后候选窗消失的排障复盘 | 「检索更新信息时发生错误」、release 下载失败、升级后 `IPC exception` |

附带脚本（见 `scripts/`）：

| 文件 | 说明 |
|---|---|
| [scripts/fix-weasel-update.ps1](scripts/fix-weasel-update.ps1) | 探测可用 IP → 写 hosts → 验证更新链路；`-Install` 可下载、校验 SHA-256 并静默升级 |
| [scripts/RUN-AS-ADMIN.cmd](scripts/RUN-AS-ADMIN.cmd) | 双击自动提权运行脚本 |

## 背景

小狼毫（Weasel）是 Rime 输入法引擎在 Windows 上的前端；雾凇拼音（rime-ice）是一套开箱即用的 Rime 配置方案。二者搭配能获得干净、可定制、无广告的输入体验，但安装与排障过程有不少坑。

这四份文档记录了完整的安装、备份、排障流程，均经过真实环境验证。

## 相关链接

- 小狼毫（Weasel）：https://github.com/rime/weasel
- 雾凇拼音（rime-ice）：https://github.com/iDvel/rime-ice
