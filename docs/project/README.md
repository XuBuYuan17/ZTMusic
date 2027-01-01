# ZT 项目管理文档（v0）

轻量、可检索、与代码同仓的项目台账。回答：**哪个页面、哪个按钮、哪个组件、哪个状态、哪个接口、哪个后端实现、哪条测试**。

> 状态：v0（2026-01-01 建）。先生成播放链路样张和页面总表，其余目录逐步补全。文档描述现状与计划，不代替代码；发现与代码不符请直接提 PR 修改本文档并注明 commit。

## 目录

| 文件 | 内容 |
|---|---|
| [00-goal.md](00-goal.md) | 产品目标与“流畅丝滑”验收标准（草案） |
| [10-map.md](10-map.md) | 分层地图与查找方法 |
| [catalog/pages.md](catalog/pages.md) | 页面/视图清单（`PAGE-*`） |
| [catalog/controls.md](catalog/controls.md) | 按钮/手势清单（`UI-*`），v0 先覆盖播放链路与壳层 |
| [catalog/components.md](catalog/components.md) | 共享组件与样式归属（`CMP-*`） |
| [catalog/apis.md](catalog/apis.md) | 接口/命令清单（`API-*` / `INVOKE-*`） |
| [catalog/backends.md](catalog/backends.md) | Rust / Android / 存储 / 外部服务模块（`BE-*`） |
| [flows/FLOW-playback.md](flows/FLOW-playback.md) | 播放链路端到端样张 |
| [flows/FLOW-mobile-split.md](flows/FLOW-mobile-split.md) | 移动端拆分迁移阶段与进度 |
| [board.md](board.md) | 任务看板与待决策事项 |
| [decisions/](decisions/README.md) | 架构/产品决策记录（`DEC-*`） |

## ID 规则

- `PAGE-<view>`：路由视图（沿用 `router.activeView` 的 view 名），如 `PAGE-library`、`PAGE-playlist`。
- `UI-<area>-<name>`：按钮、菜单项、手势、可操作控件，如 `UI-player-playpause`。
- `CMP-<name>`：组件或共享模块。
- `API-<name>`：HTTP endpoint 或外部接口；`INVOKE-<name>`：Tauri command / 原生插件桥。
- `BE-<name>`：Rust 模块、Kotlin 插件、存储表/键、外部服务。
- `FLOW-<name>`：端到端链路。
- `DEC-<nnnn>`：决策记录；`T-<nnn>`：看板任务。

所有引用写 ID，不重复写长标题；改代码时顺手改对应台账。

## 维护规则

- 新页面/新按钮/新接口必须同时登记对应 catalog 条目；删除或改名同步删除/标注废弃。
- 文档更新与代码改动同一提交；`docs/project/board.md` 的任务状态随进展更新。
- 项目级记忆（sqlite-memory `scope=ztmusic` 与自动记忆）在决策或阶段结论变化时同步更新。
