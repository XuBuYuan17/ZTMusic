# 任务看板

> 状态：`待办 / 进行中 / 待验收 / 已完成 / 搁置`。每个任务写清关联 ID 与验收方式；状态变化当天更新。

## 进行中

| ID | 任务 | 关联 | 状态 | 验收 |
|---|---|---|---|---|
| T-001 | 项目管理文档 v0：结构、目标、播放链路样张 | DEC-0005 | 待验收 | 页面/控件/接口/后端/链路可互相反查；你确认结构 |
| T-010 | “流畅丝滑”量化验收指标确认 | 00-goal PERF-* | 待验收 | 你确认数值与验收方式 |
| T-006 | 移动端拆分：同仓 monorepo，独立 app + 共享 core | DEC-0002 / FLOW-mobile-split | 进行中（M1/M2/M3a 已完成；M3b 进行中：布局上下文已落地，剩余移动组件/AppleMusicPlayer 待拆；M4/M5 待办） | M1/M2/M3a 已通过 build/check/守卫测试；M2 APK 待 CI 验证；后续见迁移文档 |

## 待办

| ID | 任务 | 关联 | 优先级 | 备注/验收 |
|---|---|---|---|---|
| T-002 | 补全频道/页面清单细节（store 依赖、状态、返回路径） | PAGE-* | 中 | 每页空/错/加载状态可查 |
| T-003 | 补全控件清单（资料库/发现/搜索/歌单/设置/通知/本地/队列/菜单每一项） | UI-* | 高 | 每个按钮有 aria-label、动作、归属页面与测试 |
| T-004 | 补全 API/后端/存储清单（字段、错误码、存储键） | API-*/BE-* | 中 | 每个接口有调用方与实现位置 |
| T-005 | 侧栏歌单区：只显示用户固定到侧栏的歌单，菜单可固定/取消，持久化 | PAGE-library, CMP-sidebar | 中 | 本地持久化 + 桌面/移动回归 |
| T-007 | 歌词滚动改动真机验证（Android 真机 + Windows WebView2） | FLOW-playback §6 | 高 | 手势跟手/点击不误触/切行闪烁 已列清单 |
| T-008 | 同步/修正旧 UI 文档（ui-design.md 中侧栏过渡、LyricsPageV2、动效 token 数值等过时项） | DEC-0003/0004 | 中 | 旧文档标注状态，不继续误导 |
| T-009 | 播放器/歌词/转场按“流畅丝滑”指标做基线测量 | 00-goal PERF-* | 中 | 真机帧诊断记录 |

## 已完成（本轮）

| ID | 任务 | 关联 | 证据 |
|---|---|---|---|
| T-011 | 侧栏收起/展开宽度过渡 + 标签淡出 + 播放条 left 同步 | DEC-0003 | 工作区修改，测试全绿；待浏览器目视 |
| T-012 | 歌词手动滚动冻结自动跟随、松手点击抑制、点击跳转连续、空闲停 rAF、屏外跳过 transform | DEC-0004 | 工作区修改 + `lyric-manual-input.test.ts`；待真机 |
| T-013 | 项目管理文档结构方案选定（方案 A） | DEC-0005 | 本目录 |
| T-014 | Android/CI 构建切到 `apps/mobile/dist`：`tauri.android.conf.json` + CI bundle 校验 + `verify` 增加 `build:mobile` | DEC-0002 / FLOW-mobile-split | 工作区修改 + 测试全绿；待 CI Android 手动 dispatch 验证 APK |
| T-015 | M3a：移动专属 5 个组件 + 移动 CSS 迁入 `apps/mobile/src`；测试/架构预算/CSS 兼容扫描纳入 `apps/mobile/src` | DEC-0002 / FLOW-mobile-split | 工作区修改 + 232 测试、svelte-check、双 build、CSS 兼容通过；待浏览器/真机目视 |
| T-016 | M3b 第一批：布局形态由 app 入口固定（`layout-surface` 上下文），14 个共享页面/组件去掉 `$responsive.isMobile`；经典底栏与迷你播放条对齐 10 月版（实色背景 + 2px 顶边） | DEC-0002 / FLOW-mobile-split | 工作区修改 + 232 测试、svelte-check 0 errors、双 build、CSS 兼容/预算通过；手机预览已验证 Explore/Settings/Library；剩余移动组件与 AppleMusicPlayer 待办 |
| T-018 | 移动端播放器上拉不再带动底栏：移除播放器过渡里对 `.mobile-tab-bar` 的 translateY 动画与 expanded 位移样式，底栏保持原位 | T-006 / FLOW-mobile-split | 手机预览拖动时底栏 transform=none；`mobile-player-sheet-transition.test.mjs` 更新；测试全绿 |
| T-017 | 启动加载动画重做：按预览稿 1:1 实现御币×播放键 4 阶段（拉弦/折纸/音刃/落位）+ Canvas 粒子 + 主题联动 + 点击/键盘跳过 + 二次进入秒进 + 可选默认关闭音效；阶段 0/520/1250/1880ms，总时长 2.7s+0.24s 淡出（阶段四留足落位停留）；刷新完整重播，同会话二次挂载秒进 260ms（内存标记，不用 sessionStorage）；恢复斜向拉弦、播放键斜切揭示、五线谱环描线、品牌压缩入场 | 任务要求（2027-01-01，2027-01-01 按反馈放慢） | 浏览器/手机预览逐阶段截图验证（浅/深色）、跳过与秒进验证、手机 CDP 实测阶段时间（+521/+1053/+1565ms）；233 测试、svelte-check 0 errors、双 build、CSS 兼容、预算通过；Android 真机与 Tauri 桌面窗口未验证 |

## 待决策

| 事项 | 选项/备注 |
|---|---|
| 项目目标与范围终稿 | 见 `00-goal.md`，需要你确认 |
| M3b 移动页面拆分方式 | 已决定（2027-01-01）：移动端与 PC 布局分开，移动端不再有任何 PC 布局路径；当前以 `layout-surface` 上下文由 app 入口固定布局形态，后续继续把移动专属组件/页面迁入 `apps/mobile` |
| 旧 `docs/design/ui-design.md` 处置 | 改写为规范 or 标注过时并指向新基线 |
