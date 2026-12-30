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
其余类逐行与 `origin/main` 一致。`ZtPlayerPlugin` 已用 `MediaController` 接上服务：第一次下发播放命令或订阅状态流时
绑定 `PlaybackService`（`SessionToken` + `MediaController.Builder`），之后 `diagnosticsStatus` 会报出
`serviceActive` / `controllerConnected`。

## Gradle / Manifest 改动

- `android/build.gradle.kts`：新增 `androidx.media3:media3-exoplayer:1.10.0`、`media3-session:1.10.0`、`media3-common:1.10.0`、
  `androidx.appcompat:appcompat:1.6.1`（appcompat 供 `LyricsOverlayService` 的 `AppCompatTextView`，并传递引入 `androidx.core` 的 `FileProvider`；
  guava、media3-datasource 由 media3-session / media3-exoplayer 传递引入）。
- `android/src/main/AndroidManifest.xml`：补 `FOREGROUND_SERVICE` / `FOREGROUND_SERVICE_MEDIA_PLAYBACK` / `POST_NOTIFICATIONS` /
  `SYSTEM_ALERT_WINDOW` 权限与两个 service、share FileProvider；新增 `res/xml/zt_share_paths.xml`（缓存目录 `zt-share/`）。

## MethodChannel

`com.zheting.zt_player/methods`，返回 JSON 字符串（成功带 `ok:true`），异常一律 `result.error`，Dart 侧降级为 null。

只读演示方法（上一轮）：`getVersion` / `lyricLookup{raw,positionMs}` / `loudness{gain,peak}` / `playbackSnapshot` /
`systemCapabilities` / `streamResolverProbe{id,choice,base}` / `listeningJournal{cursor}` / `diagnosticsStatus`（本轮加了
`controllerConnected`）。

播放控制方法（本轮，Dart 门面 `ZtPlayer.prepare/play/pause/seek/stop/getState`）：

| 方法 | 入参 | 原生动作 | 返回 |
|---|---|---|---|
| `prepare` | `queue:[{id,title,artist,album,coverUrl,durationMs,url,headers}]`, `startIndex`, `positionMs?`, `playWhenReady?`, `mode?`, `base?`/`cookie?`/`quality?` | 会话命令 `start`（`{action:"start",data:{tracks,index,position,playWhenReady,mode,base,cookie,quality}}`）；被拒或队列带直链时退回 `MediaController.setMediaItems + prepare + setPlayWhenReady`（+ controller 的 shuffle/repeat） | `{state:{…}}` |
| `play` | — | 会话命令 `play`；被拒时 `controller.prepare()/play()` | `{state:{…}}` |
| `pause` | — | 会话命令 `pause`；被拒时 `controller.pause()` | `{state:{…}}` |
| `seek` | `positionMs` | 会话命令 `seek{position}`；被拒时 `controller.seekTo()` | `{state:{…}}` |
| `stop` | — | 会话命令 `stop`（关悬浮歌词/蓝牙歌词会话、清队列）；被拒时 `controller.stop()+clearMediaItems()` | `{state:{…}}` |
| `getState` | — | 会话命令 `state` | `{state:{…, snapshot:{…}}}` |

`state` 字段：`connected, playing, positionMs, durationMs, index, trackId, title, artist, queueLength,
buffering, ended, volume, error`；来自服务快照时另有 `mode`、`revision`（`getState` 还会内嵌完整 `snapshot`）。

## EventChannel

`com.zheting.zt_player/state` → `ZtPlayer.states`（广播流，门面缓存同一实例，多处 `listen` 共用一个原生订阅）。
事件是 `state` 形状的 JSON 字符串，源自
`MediaController` 上的 `Player.Listener.onEvents` + 每秒采样；内容不变不重发。只有 Dart 侧订阅时才启采样，
`onCancel` 立即停表并丢 sink；控制器还没连上时推 `connected:false` 的归零状态。

实现要点：`PlaybackService` 的控制面是自定义会话命令（`com.zheting.zt_player.EXECUTE`，payload 为
`{action,data}` JSON），`onConnect` 只授予同 UID 的控制器——插件在同一进程，所以拿得到；被拒时全部退回
`MediaController` 的标准 Player 命令。两条路径都会触发服务自己的 `Player.Listener`，听歌日志与
`NativePlaybackStore` 检查点照常写盘。

## 已知限制

- 服务侧 `mediaItem()` 只接受 `ztmusic://song|bili|local/<id>`：带 http(s)/file/content 直链的队列走 `setMediaItems`
  直接下发，能播、能进听歌日志，但**进程重启后不会被 `restorePausedQueue` 恢复**（恢复逻辑只认 `ztmusic://`）。
- `headers` 只随曲目元数据透传进 `track` JSON，不注入 HTTP 数据源：media3 1.10 没有公开的按曲目请求头接口，
  全局 UA 固定为 `StreamResolver.BROWSER_UA`。
- `start` 会话命令受服务限制（≤5000 首、队列 JSON ≤192KB）；超限自动走直接下发路径，播放模式改由 controller 的
  `setShuffleModeEnabled` / `setRepeatMode` 补齐。未传 `mode` 时按服务语义回到 `list`（每次 prepare 复位播放模式）。
- 服务每次 `start` 都会 `resolver.configure(data)`，`base`/`cookie`/`quality` 缺省即被重置；插件会从
  `NativePlaybackStore.configuration()` 继承上一次的同名字段（显式传入优先），所以配置只需设一次。
  Dart 侧还没暴露这三个入参，账号/音源配置属于后续里程碑。
- 会话命令与控制器连接各有超时（连接 6s、命令 8s），超时回 `result.error`，Dart 侧降级为 null，不会让 Future 悬死。
- 未桥接的原生能力：`switchSource`、`volume`、`loudness{enabled}`、`overlay`、`bluetoothLyrics`、`journal` 写、
  `lyricsSync`/`lyricsInvalidate`（`shareImage` / `cacheChunk` 同理，见待办）。

## 待办

- `shareImage`（Activity chooser + FileProvider URI 授权）与 `cacheStatus` / `cacheChunk`（本地音频缓存写入）。
- 播放控制面补全：`next` / `previous`（`controller.seekToNextMediaItem()`）、`switchSource`（换音源，UI 需要）、
  `volume` / `loudness` / `overlay` / `bluetoothLyrics` / `lyricsSync`，都复用同一套 `sendServiceCommand`。
- 把 `base` / `cookie` / `quality` 提到 `ZtPlayer.prepare` 的具名参数上（原生侧已支持透传与继承），跟账号里程碑一起做。
- 队列带直链时的检查点恢复：要么让 Dart 侧只传稳定 `id`，要么给 `PlaybackService.mediaItem()` 加直链分支（会破坏
  与 `origin/main` 的逐行一致，需先定夺）。
- `ZtStartupHost` 需宿主 Activity 实现接口才有意义（涉及 android/app 侧，超出本插件范围）。
- 原 `PlaybackStartupProbe`（Tauri 插件专用的调试 A/B 探针）不移植：它挂在原 `execute` 命令流上，Flutter 壳暂无对应入口。
