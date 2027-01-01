# 组件清单（CMP）

> v0：播放器与壳层核心组件；其余共享组件（SongList、MobileSheet、PageState、Icon、BackButton 等）待补。

| ID | 组件/文件 | 职责 | 被谁使用 | 样式归属 |
|---|---|---|---|---|
| CMP-launch | `src/lib/components/LaunchAnimation.svelte` + `launch/` | 启动加载动画：4 阶段时间线、御币×播放键 SVG、Canvas 粒子、品牌落位、跳过/秒进/可选音效 | `src/main.js` / `apps/mobile/src/main.ts` | 组件内 scoped CSS（复用主题变量） |
| CMP-player-surface | `src/lib/components/PlayerSurface.svelte` | 决定移动/桌面沉浸表面并注入歌词状态 | `App.svelte` | 无独立样式 |
| CMP-player-morph | `PlayerMorph.svelte` | PC 沉浸播放变形层/封面 FLIP | `PlayerSurface` | `styles/lyrics/player.css`、`app-pc.css` |
| CMP-mobile-player-surface | `apps/mobile/src/components/MobilePlayerSurface.svelte` | 移动全屏播放容器、收起手势 | `MobileRoot` / 旧 `PlayerSurface` 兜底 | `apps/mobile/src/styles/mobile/lyrics.css` |
| CMP-pc-player | `PCPlayer.svelte` | 桌面沉浸布局与菜单 | `PlayerMorph` | `app-pc.css` |
| CMP-apple-player | `apps/mobile/src/components/AppleMusicPlayer.svelte` | 移动播放页布局、歌词模式切换 | `MobilePlayerSurface` | `apps/mobile/src/styles/app-mobile.css`、`apps/mobile/src/styles/mobile/lyrics.css` |
| CMP-player-core | `PlayerCore.svelte` | 共享封面/元数据/控制/歌词 DOM 模板 | PC 与移动两侧 | 由父级布局选中 |
| CMP-player-lyrics | `PlayerLyrics.svelte` | 歌词列表、弹簧跟随、手动滚动与点击跳转 | `PlayerCore` | `styles/lyrics.css`、`styles/lyrics/*`、`apps/mobile/src/styles/mobile/lyrics.css` |
| CMP-lyric-manual | `src/lib/player/lyric-manual-input.ts` | 歌词滚轮/触摸/惯性/回弹状态控制器 | `PlayerLyrics` | 无 |
| CMP-lyric-spring | `src/lib/player/lyric-spring.ts` | 歌词行弹簧引擎 | `PlayerLyrics` | 无 |
| CMP-lyric-render | `src/lib/player/lyric-render.ts` | 歌词行 transform/可见性/间奏点渲染 | `PlayerLyrics` | 无 |
| CMP-playback-controls | `PlaybackControls.svelte` | 上一首/播放/下一首/模式/队列 | `PlayerCore` | 共享/变量 |
| CMP-progress-bar | `ProgressBar.svelte` | 进度拖动、键盘、剩余时间 | `PlayerCore` | 共享 |
| CMP-player-bar | `PlayerBar.svelte` | 桌面底部迷你播放条 | `App.svelte` | `styles/player-bar.css` |
| CMP-mobile-mini | `MobileMiniPlayer.svelte` | 移动底部迷你条与上拉手势 | `App.svelte` / `apps/mobile/src/MobileRoot.svelte` | `apps/mobile/src/styles/app-mobile.css` |
| CMP-sidebar | `Sidebar.svelte` | 桌面侧栏 / 移动抽屉导航 | `App.svelte` / `apps/mobile/src/MobileRoot.svelte` | `styles/shell.css`、`apps/mobile/src/styles/app-mobile.css` |
| CMP-desktop-host | `layout/DesktopPageHost.svelte` | 桌面页面懒加载、缓存与转场 | `App.svelte` | — |
| CMP-mobile-app | `apps/mobile/src/components/MobileApp.svelte` | 移动页面宿主、底栏、路由缓存 | `MobileRoot` / 旧 `App.svelte` 兜底 | `apps/mobile/src/styles/app-mobile.css`、`apps/mobile/src/styles/mobile/*` |
| CMP-queue-panel | `QueuePanel.svelte` | 播放队列浮层 | `App.svelte` / `MobileRoot` | `apps/mobile/src/styles/app-mobile.css` 等 |
| CMP-more-menu | `PlayerMoreMenu.svelte` | 播放器更多菜单 | PC/移动播放页 | 共享 |
