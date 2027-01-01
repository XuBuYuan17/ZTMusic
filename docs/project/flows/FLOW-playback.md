# FLOW-playback：点击歌曲到声音出来与歌词滚动

基线：DEV `8d857cb9`（2026-01-01）。用于验证“页面 → 控件 → store → service → API → 后端实现 → UI 反馈”能逐环反查。

## 触发入口

| 入口 | 页面/控件 | 调用 |
|---|---|---|
| 列表点歌/播放全部 | PAGE-playlist / PAGE-album / PAGE-recommendation / PAGE-liked / PAGE-recent 等 `SongList` 等 | `router.playTrack` / `router.playAll` → `player.playQueue` / `player.playInQueue` |
| 每日推荐/发现卡 | PAGE-explore | `router.playDiscovery` / `router.playExploreSong` |
| 本地/WebDAV | PAGE-localMusic | `player.playTrack` → `_playLocalTrack` / `_playWebDavTrack` |
| 迷你条 | UI-bar-prev/next/play | 无（先有当前曲）→ `player.prev/next/togglePlay` |

## 主链路

1. **页面/控件** → `src/lib/stores/player.svelte.ts`
   - `playTrack`(:663) / `playQueue`(:900) / `playInQueue`(:908)；队列推进 `next`(:939)/`prev`(:993)；暂停/继续 `play`(:1016)/`pause`(:1028)/`togglePlay`(:1043)。
   - 新请求会 `abortAllRequests()` 并带 `requestId` 防串台；`_startLoadingTimeout()`(:481) 15s 兜底。
2. **播放状态 store**：`player.id/currentTrack/currentTime/duration/playing/loading/error/queue/mode/volume/preferredLevel/quality...`。所有播放 UI（PlayerBar、PlayerCore 的控制/进度、歌词、标题）都读同一 store。
3. **取可播放 URL** → `src/lib/player/url-resolver.ts`
   - `getPlayableUrls(:457)` / `getOriginalPlayableUrls(:428)` / `fillFallbackUrls(:277)` / `refreshSongUrlsBg(:221)`，按曲目来源与音质解析、缓存、回退；`invalidatePlayableUrl(:214)` 失效重取。
   - 走 `src/lib/music/service.ts` 门面 → `musicProviders` → `src/lib/music/providers/netease.ts:getStream(:234)` → `src/lib/api/client.ts` 的 `API-netease-song-url-v1` / `API-netease-song-url`。
   - 传输：浏览器开发走 `/ncm-api` Vite 代理；Windows/Linux Tauri 走 `INVOKE-api-request`（`src-tauri/src/api.rs:54`）。
   - 失败/空 URL：`player._sourceFailed(:556)`、`_fallbackNext(:602)`、`_advanceAfterFailure(:644)`。
4. **交给播放引擎**（`src/lib/player/engine.ts:341` 选择）
   - 桌面/Web：`AudioEngine`（`engine.ts:30`）。
   - Android：`AndroidEngine`（`android-engine.ts:12`）→ `INVOKE-zt-player-execute`（`plugin:zt-player|execute`）→ `plugins/tauri-plugin-zt-player/.../ZtPlayerPlugin.kt` → `PlaybackService.kt`（Media3）；取流对齐 `StreamResolver.kt`；状态经 `EVENT-zt-player-state` 回传。
   - 原生队列：`engine.setQueue` 路径，先 `playbackDiagnostics.mark('native-dispatched')`。
5. **UI 反馈**
   - 迷你条 `CMP-player-bar` / `CMP-mobile-mini`；展开后 `OVERLAY-player`（桌面 `PlayerMorph`→`PCPlayer`，移动 `MobilePlayerSurface`→`AppleMusicPlayer`→`PlayerCore`）。
   - 控件：`UI-player-playpause` / `UI-player-prev` / `UI-player-next` / `UI-player-mode` / `UI-player-queue` / `UI-progress`（`PlaybackControls.svelte`、`ProgressBar.svelte`）。
   - 播放开始后 `_prefetchNextTrack(:833)`、`_fillFallbackInBackground(:851)` 预热与兜底。
6. **歌词链路**
   - `useSurfaceLyrics()` → `src/lib/services/lyrics-loader.ts` → `musicService.getLyrics` → `providers/netease.ts:getLyrics(:208)` → `API-netease-lyric` / `API-netease-lyric-new`。
   - 渲染：`PlayerLyrics.svelte`（时间轴 `lyric-timeline.ts`、弹簧 `lyric-spring.ts`、渲染 `lyric-render.ts`、手动输入 `lyric-manual-input.ts`）。
   - 手动交互：滚轮/触摸 → `LyricManualScroll` 改 `offset`；手动期间 `hold` 冻结自动跟随/间奏伸缩；2.5s 后回弹并 `syncActiveToPlayback`；松手 350ms 内抑制 click；点击行 → `jumpToLine` → `player.seek`。
7. **持久化与系统集成**
   - 队列/当前曲/时间：`player._persistState(:520)`、`_debouncedSaveTime(:468)`（存储键待补）。
   - 桌面系统媒体控制：BE-native-media（SMTC/MPRIS）；Web Media Session：`player._initMediaSession(:364)`。

## 失败与降级矩阵（待补全）

| 场景 | 当前处理 | 代码 |
|---|---|---|
| URL 解析失败/空 | `_sourceFailed` → `_fallbackNext` | `player.svelte.ts:556,602` |
| 播放 loading 超时 | 15s guard | `player.svelte.ts:481` |
| 音源/音质切换 | `selectAudioSource(:1118)`、`_reloadCurrentAtPreferredLevel(:1130)` | |
| 曲目中途失败 | `_advanceAfterFailure(:644)` | |

## 相关测试 / 验收（v0 已查）

- 单元/自检：`src/lib/player/lyric-spring.test.ts`、`lyric-timeline.test.ts`、`lyric-render.test.ts`、`lyric-manual-input.test.ts`、`lyrics-touch.test.mjs`、`src/lib/player/*fallback*`、`src/lib/player/track-source-binding.test.ts`、`scripts/ui-polish.test.mjs`、`scripts/player-surface-shared.test.mjs`。
- 真机/浏览器：Windows WebView2、Android WebView 的播放/切歌/歌词滚动/后台待补验收记录（§见 board T-004）。
