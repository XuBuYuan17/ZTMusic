# zt_player

哲听 Android 原生播放/歌词能力的 Flutter 插件，逐步替换 `plugins/tauri-plugin-zt-player` 的 Kotlin 侧。
仅 Android 生效；Dart 侧 `ZtPlayer` 在非 Android 平台返回降级值。

已移植：`NativeLyricTimeline`（LRC 解析 + 二分定位）、`Loudness`（响度衰减/增益）、`NativePlaybackStore`（静默快照，只读）。

MethodChannel `com.zheting.zt_player/methods`，返回 JSON 字符串（成功带 `ok:true`）：
`getVersion` / `lyricLookup{raw,positionMs}` / `loudness{gain,peak}` / `playbackSnapshot`。

待移植：`PlaybackService`、`LyricsOverlayService`、`BluetoothLyricsPublisher`、`StreamResolver`、
`NativeLyricsRepository`、`ListeningJournal` + `NativeListeningSync`、`AndroidSystemAdapter`、
`PlaybackDiagnostics`、`ZtStartupHost`（这批要补 Media3 1.10.0 依赖与 manifest 里的 service/permission）。
