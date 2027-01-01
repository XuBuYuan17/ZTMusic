# 后端与实现索引（BE）

> v0 索引，不替代代码；待补每个模块的入口函数、数据表/键、失败模式和测试。

## Rust 桌面后端（`src-tauri/src/`）

| ID | 模块 | 职责 | 主要入口/配套 |
|---|---|---|---|
| BE-api | `api.rs` | 统一 HTTP 代理（`api_request`）；SSRF 白名单、Referer、重定向 | `INVOKE-api-request`；前端 `api/client.ts` |
| BE-bilibili | `bilibili.rs` | B 站登录/搜索/详情/字幕/收藏/解析 | `INVOKE-bili-*` |
| BE-bili-audio | `bili_audio.rs` | B 站音频代理/回退（Windows 保留 Schannel 回退） | 见 `docs/design/music-provider-contract.md` |
| BE-commands | `commands.rs` | 本地账户/收藏/歌单/源/同步等命令 | `INVOKE-account-*`、`INVOKE-playlist-*` 等 |
| BE-db | `db/` | SQLite 本地持久化（schema v4、prefs、accounts、library、outbox 等） | `account_*`、`playlist_*` 等 |
| BE-sync | `sync.rs` | ZT 跨设备同步（PocketBase 推拉、outbox） | `INVOKE-sync-set-session`；设计见 `docs/design/zt-sync.md` |
| BE-webdav | `webdav.rs` | WebDAV 目录/缓存 | `INVOKE-webdav-*` |
| BE-sources | `sources/` | 跨端统一音源契约（`contract.rs`、`registry.rs`、`netease/`） | `docs/design/music-provider-contract.md`、PR-5 |
| BE-native-media | `media_playback.rs`、`media_metadata.rs`、`windows_smtc.rs`、`linux_mprs.rs` | 系统媒体控制/元数据 | Windows SMTC / Linux MPRIS |
| BE-nagi | `nagi_bridge.rs` | Nagi 桌面联动快照 | `INVOKE-nagi-bridge-publish` |
| BE-lyrics-pref | `lyrics_pref.rs` | 歌词匹配偏好 | 与 ZT 同步联动 |
| BE-pending-action | `pending_action.rs` | 待执行动作/启动衔接 | |
| BE-playback-capture | `playback_capture.rs` | 播放诊断采集（debug 门控） | PR-4 |
| BE-tray | `tray.rs` | 系统托盘 | |

## Android 原生插件（`plugins/tauri-plugin-zt-player/android/src/main/java/`）

见 [apis.md](apis.md) 的 Android 桥表；核心文件：`ZtPlayerPlugin.kt`、`PlaybackService.kt`、`StreamResolver.kt`、`NativeLyricsRepository.kt`、`NativeLyricTimeline.kt`、`LyricsOverlayService.kt`、`BluetoothLyricsPublisher.kt`、`ListeningJournal.kt`、`NativePlaybackStore.kt`、`PlaybackDiagnostics.kt`。

## 前端存储 / 外部服务

| ID | 存储/服务 | 位置/键 | 说明 |
|---|---|---|---|
| BE-store-sqlite | SQLite（Tauri） | `src-tauri/src/db/`、`src/lib/db/` | schema v4；签名直链仅内存 LRU |
| BE-store-web | IndexedDB / localStorage / sessionStorage | `src/lib/db/`、`src/lib/utils/storage` 等 | 键名清单待补 |
| BE-service-pocketbase | PocketBase（ZT 同步） | `src/lib/services/zt-sync.ts`、`zt-local-sync.ts`、`docs/design/zt-sync.md` | 账号、偏好、本地曲库同步 |
| BE-service-netease | 网易云 API（第三方 Enhanced 服务） | `src/lib/api/client.ts`、`src/lib/music/providers/netease.ts` | 经代理或 `api_request` |
| BE-service-bilibili | B 站 API | `src/lib/player/bilibili-*.ts`、`src-tauri/src/bilibili.rs` | |
| BE-service-lx | LX 自定义源（Web 实验） | `src/lib/player/lx-*.ts` | |
| BE-service-local | 本地文件/WebDAV | `src/lib/local-music/`、`src-tauri/src/webdav.rs` | |

> 待补：本地存储键/表字段清单、PocketBase 集合名、每个后端的错误码与超时策略。
