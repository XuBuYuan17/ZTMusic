# DEC-0002 移动端拆为同仓独立 app + 共享 core

- 状态：采纳，未实施（2027-01-01）
- 背景：当前桌面/移动共用一个 Svelte 应用，靠 `html.mobile-runtime` 运行时分支共用组件与样式，移动端调试牵动桌面（歌词滚动问题为此类）。
- 决定：同仓库 monorepo 形态：独立移动 app（独立入口、页面、组件、样式、构建/调试）+ 共享 core（API/stores/player 逻辑/db/同步/类型等非 DOM 层）；桌面端保持 Tauri 2 + Svelte。
- 影响：需先盘点边界清单再迁移；旧文档“跨端同语义同应用运行时门控”的表述将过时；见 T-006。
- 进度（2027-01-01）：M1 独立入口骨架完成（`apps/mobile/`，`data-app="mobile"` 恒用手持布局，`dev:mobile`/`build:mobile`）；M2 Android/CI 切换完成（`src-tauri/tauri.android.conf.json` 指向 `apps/mobile/dist`，CI Android job 校验 mobile bundle，`pnpm verify` 包含 `build:mobile`；APK 待 CI 手动 dispatch 验证）；M3 进行中（M3a 已把 `MobileApp`/`MobileQuickMenu`/`MobilePageBar`/`AppleMusicPlayer`/`MobilePlayerSurface` 与移动 CSS 迁入 `apps/mobile/src`；M3b 第一批：新增 `src/lib/app/layout-surface.ts`，14 个共享页面/组件改用显式布局上下文，移动端不再有 PC 布局路径，经典底栏对齐 10 月版；剩余移动组件/AppleMusicPlayer 待拆）；M4 `packages/core`、M5 清理旧壳待办，详见 [FLOW-mobile-split](../flows/FLOW-mobile-split.md)。
