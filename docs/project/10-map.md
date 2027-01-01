# 分层地图与查找方法

## 分层

```
用户界面（Svelte 组件 / CSS 令牌 / 动效）
  ↕ 事件、绑定
前端状态与动作（src/lib/stores、src/lib/pages、src/lib/app、src/lib/player-motion）
  ↕ 服务门面
前端服务与业务（src/lib/services、src/lib/music、src/lib/player、src/lib/db、src/lib/settings）
  ↕ API / invoke / 原生桥
传输与后端（src/lib/api/client.ts、src-tauri/src/*.rs、plugins/tauri-plugin-zt-player）
  ↕ 存储 / 外部
SQLite / IndexedDB / localStorage / PocketBase / 网易云 API / B 站 API / 本地文件 / WebDAV
```

## 查找路径示例

- 找某个按钮：先看 [catalog/controls.md](catalog/controls.md) → 所属页面 [catalog/pages.md](catalog/pages.md) → 组件 [catalog/components.md](catalog/components.md) → 调用的 store/service → [catalog/apis.md](catalog/apis.md) / [catalog/backends.md](catalog/backends.md) → 测试/真机状态。
- 找某个接口：看 [catalog/apis.md](catalog/apis.md) 的调用方，再反查页面与按钮。
- 找某条端到端行为：看 [flows/](flows/FLOW-playback.md) 的完整链路；新链路照同样格式补。

## 关键入口（基线提交）

| 职责 | 文件 |
|---|---|
| 应用外壳、布局切换 | `src/App.svelte` |
| 路由/视图状态 | `src/lib/stores/router.svelte.ts`（`activeView`，`TOP_LEVEL_VIEWS`） |
| 桌面页面宿主 | `src/lib/components/layout/DesktopPageHost.svelte` |
| 移动壳 | `apps/mobile/src/components/MobileApp.svelte`（M3 已迁入移动 app） |
| 独立移动入口/根 | `apps/mobile/src/main.ts`、`apps/mobile/src/MobileRoot.svelte`、`apps/mobile/src/components/*`、`apps/mobile/src/styles/*`（`apps/mobile/vite.config.mjs`） |
| Android 前端路由 | `src-tauri/tauri.android.conf.json`（`frontendDist=../apps/mobile/dist`） |
| 侧栏/导航 | `src/lib/components/Sidebar.svelte`、`src/lib/settings/mobile-dock.ts` |
| 播放状态 | `src/lib/stores/player.svelte.ts`（`player`） |
| 播放引擎选择 | `src/lib/player/engine.ts`（`engine`）、`src/lib/player/android-engine.ts` |
| 播放 UI | 共享 `src/lib/components/{PlayerBar,MobileMiniPlayer,PlayerSurface,PlayerMorph,PCPlayer,PlayerCore,PlayerLyrics,PlaybackControls,ProgressBar}.svelte`；移动 `apps/mobile/src/components/{MobilePlayerSurface,AppleMusicPlayer}.svelte` |
| 样式入口 | `src/main.js` 顺序加载全局 CSS；见 `docs/development/css-ownership.md` |
| 全局约束 | `.github/copilot-instructions.md`、`CLAUDE.md`、自检测试 |
