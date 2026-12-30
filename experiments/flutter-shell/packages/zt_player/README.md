# zt_player

哲听 Android 原生播放/歌词能力的 Flutter 插件，逐步替换 `plugins/tauri-plugin-zt-player` 的 Kotlin 侧。
仅 Android 生效；Dart 侧 `ZtPlayer` 在非 Android 平台返回降级值。

## 已移植（Kotlin，包名 `com.zheting.player` → `com.zheting.zt_player`）

- 纯逻辑：`NativeLyricTimeline`（LRC 解析 + 二分定位）、`Loudness`（响度衰减/增益）、`NativePlaybackStore`（静默快照，只读）、
  `StreamResolver`（音源解析，实现 Media3 `ResolvingDataSource.Resolver`）、`NativeListeningSync`（网易云红心上报）、
  `ListeningJournal`（SQLite 听歌日志）、`AndroidSystemAdapter`（含 `LiveActivityRouter`/`LivePlayerState`/`OemFeatures`）、
  `PlaybackDiagnostics`、`ZtStartupHost`（接口）、`ZtShareFileProvider`。
- Media3 服务：`PlaybackService`（`MediaSessionService` 前台服务）、`NativeLyricsRepository`（共享歌词缓存 + 兜底拉取）、
  `BluetoothLyricsPublisher`（AVRCP 歌词进 session metadata）、`LyricsOverlayService`（悬浮窗歌词）。

除包名外唯一改动：`PlaybackService.COMMAND` 常量改为 `com.zheting.zt_player.EXECUTE`（自定义会话命令，仅本模块内部使用）。
其余类逐行与 `origin/main` 一致。注意 `PlaybackService` 等已注册进 Manifest 并能编译，但 Dart 侧还没有
`MediaController` 桥接，服务不会被启动——`diagnosticsStatus.serviceActive` 恒为 false。

## Gradle / Manifest 改动

- `android/build.gradle.kts`：新增 `androidx.media3:media3-exoplayer:1.10.0`、`media3-session:1.10.0`、`media3-common:1.10.0`、
  `androidx.appcompat:appcompat:1.6.1`（appcompat 供 `LyricsOverlayService` 的 `AppCompatTextView`，并传递引入 `androidx.core` 的 `FileProvider`；
  guava、media3-datasource 由 media3-session / media3-exoplayer 传递引入）。
- `android/src/main/AndroidManifest.xml`：补 `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PLAYBACK` / `POST_NOTIFICATIONS` /
  `SYSTEM_ALERT_WINDOW` 权限与两个 service、share FileProvider；新增 `res/xml/zt_share_paths.xml`（缓存目录 `zt-share/`）。

## MethodChannel

`com.zheting.zt_player/methods`，返回 JSON 字符串（成功带 `ok:true`）：
`getVersion` / `lyricLookup{raw,positionMs}` / `loudness{gain,peak}` / `playbackSnapshot` /
`systemCapabilities` / `streamResolverProbe{id,choice,base}` / `listeningJournal{cursor}` / `diagnosticsStatus`。
后四个是本轮新增的演示方法：纯本地读取（系统属性、正则判定、SQLite），不发网络请求、不弹授权框。

## 待办

- Dart→Native 播放命令桥：照原 `ZtPlayerPlugin.kt` 的 `MediaController` + `sendCustomCommand` 流程接 `PlaybackService`，
  状态推送 `trigger("state")` 换成 EventChannel（下一轮的主要工作）。
- `shareImage`（Activity chooser + FileProvider URI 授权）与 `cacheStatus` / `cacheChunk`（本地音频缓存写入）。
- `ZtStartupHost` 需宿主 Activity 实现接口才有意义（涉及 android/app 侧，超出本插件范围）。
- 原 `PlaybackStartupProbe`（Tauri 插件专用的调试 A/B 探针）不移植：它挂在原 `execute` 命令流上，Flutter 壳暂无对应入口。
