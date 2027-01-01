# 接口与命令清单（API / INVOKE）

> v0：播放链路相关接口已登记；其余业务接口（歌单、搜索、通知、同步、WebDAV、本地音乐、B 站全量）待补。所有文件路径相对仓库根。

## 网易云 HTTP（经 `src/lib/api/client.ts`）

| ID | Endpoint | 方法/参数 | 前端方法 | 后端/传输 | 主要调用方 |
|---|---|---|---|---|---|
| API-netease-song-url-v1 | `/song/url/v1` | GET `id, level, unblock` | `client.ts` `songUrl`（约 :37） | 浏览器 `/ncm-api` 代理；Tauri → INVOKE-api-request | `url-resolver.ts`、`providers/netease.ts:getStream` |
| API-netease-song-url | `/song/url` | GET `id, br` | 老版兜底（:41） | 同上 | `url-resolver.ts` / 兜底链路 |
| API-netease-song-url-match | `/song/url/match` | GET `id` | 手动匹配（:45） | 同上 | 歌词/音源匹配流程 |
| API-netease-lyric | `/lyric` | GET `id` | `lyric(id)`（:53） | 同上 | `providers/netease.ts:getLyrics` |
| API-netease-lyric-new | `/lyric/new` | GET `id` | `lyricNew(id)`（:57） | 同上 | 新版歌词/翻译获取 |
| API-netease-song-detail | `/song/detail` | GET `ids` | `songDetail`（:61） | 同上 | 曲目详情 |
| API-netease-search | `/cloudsearch` 等（待逐条登记） | — | — | 同上 | 搜索页/发现 |
| API-netease-playlist-detail | 歌单/专辑/艺人详情（待逐条登记） | — | — | 同上 | `router.svelte.ts` |

## Tauri 命令（`invoke`）

| ID | 命令 | 前端调用方 | Rust 实现 | 说明 |
|---|---|---|---|---|
| INVOKE-api-request | `api_request` | `src/lib/api/client.ts` Tauri 分支 | `src-tauri/src/api.rs:54` | 桌面统一 HTTP 代理；SSRF 白名单/Referer/重定向在 Rust |
| INVOKE-bili-resolve | `bili_resolve` | B 站取流（`src/lib/player/bilibili-transport.ts` 等） | `src-tauri/src/bilibili.rs:458` | B 站播放地址解析 |
| INVOKE-bili-search | `bili_search` | B 站搜索 | `bilibili.rs:308` | |
| INVOKE-bili-view-detail | `bili_view_detail` | B 站视频详情 | `bilibili.rs:343` | |
| INVOKE-bili-subtitles | `bili_subtitles` | B 站字幕/歌词 | `bilibili.rs:391` | |
| INVOKE-bili-qr-* / session / logout | `bili_qr_start` 等 | B 站登录 | `bilibili.rs:129` 等 | |
| INVOKE-bili-favorites-* | `bili_favorites` 等 | B 站收藏夹 | `bilibili.rs:264` 等 | |
| INVOKE-webdav-list-audio | `webdav_list_audio` | `src/lib/local-music/webdav.ts:182` | `src-tauri/src/webdav.rs` | |
| INVOKE-webdav-cache-audio | `webdav_cache_audio` | `webdav.ts:256` | `webdav.rs` | |
| INVOKE-account-* | `account_login/create/current/logout` 等 | `src/lib/services/zt-local-sync.ts` | `src-tauri/src/commands.rs` | 本地账户（argon2） |
| INVOKE-playlist-* / favorite-* | `playlist_*` / `favorite*` | 本地库/歌单服务 | `commands.rs` | SQLite |
| INVOKE-sync-set-session | `sync_set_session` | `zt-local-sync.ts` | `src-tauri/src/sync.rs` | ZT 同步会话 |
| INVOKE-source-* | `source_search` / `source_set_token` 等 | 自定义源 | `commands.rs` | |
| INVOKE-nagi-bridge-publish | `nagi_bridge_publish` | `src/lib/player/nagi-bridge.ts` | `src-tauri/src/nagi_bridge.rs` | Nagi 桌面联动 |

## Android 原生插件桥（`plugins/tauri-plugin-zt-player`）

| ID | 桥 | 前端调用方 | Kotlin 实现 | 说明 |
|---|---|---|---|---|
| INVOKE-zt-player-execute | `plugin:zt-player|execute`（action/data） | `src/lib/player/android-engine.ts:10` `androidCommand` | `plugins/tauri-plugin-zt-player/android/src/main/java/ZtPlayerPlugin.kt` | 播放控制/查询统一入口 |
| EVENT-zt-player-state | 插件事件 `state` | `android-engine.ts` `addPluginListener('zt-player','state')` | `PlaybackService.kt` 等 | 原生播放状态回传 |
| BE-android-playback | Media3 播放服务 | — | `PlaybackService.kt` | Android 播放引擎 |
| BE-android-stream-resolver | 取流解析 | 插件内部 | `StreamResolver.kt` | 对齐 `docs/design/music-provider-contract.md` |
| BE-android-lyrics | 歌词仓库/时间轴/悬浮歌词/蓝牙歌词 | 插件内部 | `NativeLyricsRepository.kt`、`NativeLyricTimeline.kt`、`LyricsOverlayService.kt`、`BluetoothLyricsPublisher.kt` | |

> 待补：每个 API 的请求/响应字段、错误码、缓存与降级策略、单测/真机覆盖状态。
