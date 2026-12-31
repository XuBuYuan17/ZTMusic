# lib/src/player —— 纯 Dart 播放逻辑层（M2 第一步）

从 Tauri 版 `src/lib/player/` 移植**不依赖网络与音频输出**的那部分逻辑：候选 URL 遍历、
播放队列、音质档位解析。全部可单测，随机源与时钟都能注入。本目录不做 UI、不发请求；
引擎的双 Audio 预加载状态机与封面取色（`engine.ts` / `colors.ts`）留到
接真实播放器时再移（需要音频与图像解码能力，纯 Dart 段无法等价验证）。

> 上面那句只适用于最初三行。接真实播放时补进来的 `desktop_audio_engine.dart` 与
> `android_playback_bridge.dart` 会碰 media_kit / 平台通道，`playback_url_fetcher.dart`
> 会经 `MusicService` 发请求——它们都把通道做成可注入的抽象，纯映射与节流函数仍可单测。

| 文件 | 来源 | 公开入口 |
|---|---|---|
| `fallback.dart` | `fallback.ts` | `FallbackMachine`、`FallbackNextResult`、`FallbackState`、`FallbackStatus`、`defaultMaxConsecutiveFailures` |
| `queue.dart` | `queue.ts` | `QueueTrack`/`QueueArtist`/`QueueAlbum`、`compactQueue`、`ShuffleState`、`QueueController`、`nextQueueIndex`/`commitNextIndex`/`prevQueueIndex`/`commitPrevIndex`、`PlayMode`、`maxQueueLength` |
| `url_resolver.dart` | `url-resolver.ts` | `UrlResolver`、`ResolvedUrl`、`UrlSourceKind`、`UrlFetcher`、`UrlCacheStore`、`UrlCacheEntry`、`UrlMemoryCache`、`UrlFillResult`、`normalizePlayUrl`、`isPlayableUrl`、`defaultFallbackUrlTemplate`、`qualityOrder`、`orderedLevels`、`isBetterThanLevel`、`sourceKindForLevel` |
| `lrc_parser.dart` | `utils/lyrics.ts`（`parseLRC` / `parseLyricResponse`） | `looksLikeLrc`、`parseLrc`；`state/lyric_providers.dart` 用它解析 `/lyric` 响应 |
| `desktop_audio_engine.dart` | `engine.ts` 的桌面侧 | `isDesktopAudioRuntime`、`volumeToMediaKit`、`durationToMs`、`DesktopAudioEngine`、`MediaKitDesktopAudioEngine` |
| `playback_url_fetcher.dart` | 接 `MusicService.songUrl` | `TrackUrlFetcher`、`MusicServiceUrlFetcher`、`fetchCurrentTrackUrlMap`、`PrepareSequence` |
| `android_playback_bridge.dart` | Android 原生 `zt_player` 桥 | `parseDurationMs`、`toPlaybackItem`/`toPlaybackItems`、`applyNativeState`、`AndroidPlaybackBridge` |
| `media_session_reporter.dart` | `native-media.ts` | `nativePositionThresholdSeconds`、`nativePlaybackDebounce`、`MediaSessionThrottle`、`MediaSessionReporter`、`ZtCoreMediaSessionReporter` |

测试：`test/player_fallback_test.dart`（5 个 group、44 个 `test()`，覆盖遍历/重试/耗尽、
队列增删与三种模式的下一首上一首、解析阶段顺序、LRU 与 TTL）；后续文件各有
`lrc_parser_test.dart` / `desktop_audio_engine_test.dart` /
`media_session_reporter_test.dart` / `android_playback_bridge_test.dart`。

## 接线方式

```dart
final UrlResolver resolver = UrlResolver(fetcher: myFetcher, cacheStore: mySqliteStore);
final ResolvedUrl r = await resolver.resolve(track, quality: 'higher');
final FallbackMachine machine = FallbackMachine(r.urls);

final FallbackNextResult first = machine.next();
if (first.isPlaying) engine.load(first.url);
// 播放报错回调里：machine.markFailed(first.url)，然后再 machine.next()
//   playing   → 换下一个候选重新 load
//   waiting   → 后台还没填充完，先挂住
//   exhausted → 报「当前歌曲暂无可用音源」，并按 failureLimitReached 决定是否停自动跳歌

// 后台填充（切歌后异步跑，不阻塞当前播放）
machine.setFillPending(true);
final UrlFillResult filled = await resolver.fillUrls(track, currentUrls: r.urls, firstUrlLevel: r.level);
machine.mergeUrls(filled.discovered);
machine.setFillPending(false);
```

队列侧沿用 Tauri 的两段式：预取用 `peekNext()`（幂等，不动游标），真正切歌用
`advanceNext()` 或 `commitNext()`，否则会像 TS 版那样「隔一首跳歌」。

## 与 TS 版的差异（逐条，其余 1:1）

- `FallbackMachine`：候选入口去重去空、`next()` 跳过空白/已失败项；新增 `failures` /
  `attempts` / `failureLimitReached`（阈值取 `PLAYBACK.MAX_CONSECUTIVE_PLAY_FAILURES = 3`）
  和一次性 `onExhausted` 回调。TS 靠 caller 读返回值，没有这两样。
- `QueueController` 原地改状态（TS 为 Svelte 返回新对象），所以 `shuffleState` 实例恒定，
  `replace/move/remove` 用 `reset()` 清随机历史而不是换新对象。
- 单条 `insertAt` 拒绝空 id 曲目；批量入口（`replace`/`append`）保留 TS 的宽松行为，
  空 id 行仍然入队（历史数据里有这种行）。
- `append` 里往随机数组插入新下标时对插入位置做上界裁剪（JS 的 `splice` 越界会落到末尾，
  Dart 的 `insert` 会抛异常）。
- 新增 `insertNext` / `moveItem` / `removeAt` / `selectTrack` 等方法名，语义分别对应
  TS 的 `queueIndex + 1` 插入、`moveQueueItemState`、`removeQueueItemState`、
  `resolveQueueSelection`（后者依赖 `track-identity.ts` 的 identity 规则，已在
  `QueueTrack.identity` 内联实现）。
- 图片地址只做了影响队列的三条规范化（放行 http/https、网易域升 https、`pN` 归一 `p1`），
  裁掉 `imageView/thumbnail/param` 这类处理参数属于 UI 层。
- `UrlResolver.resolve` 的试听分支保留 `level` 字符串（TS 在该分支把 `firstUrlLevel` 留空），
  否则 `UrlSourceKind` 无从归类。
- `fillUrls` 只移植了官方链路的三步（偏好档位 → unblock → 模板兜底）+ 升级判定；
  `source-plugins`、match 解灰、老 `/song/url` 这三步只在主解析路径里出现，
  外部音源（Bilibili、洛雪）整体不在 M2 范围内。
- TS 的 `AbortSignal` 换成 `isStale` 闭包；`withTimeout` 换成 `Future.timeout`，
  超时与音源异常都记进 `trace` 后当作该档失败，不向上抛——与 TS 的
  `logPlayUrlAttempt('error') → null` 一致。缓存读写失败同样只记 `trace`。
- `dbCache` 的命名空间/跨登录态失效不在本层，交由注入的 `UrlCacheStore` 实现负责，
  本层只按 `expiresAt` 判过期。

## 注意

- `url_resolver.dart` 依赖 `../models/models.dart` 的 `ZtTrack`（音源接口签名按 M2 约定用
  曲目模型），所以它不是「零 Flutter 依赖」；`fallback.dart` 与 `queue.dart` 只依赖 `dart:math`。
  后补的文件依赖更重：`lrc_parser.dart` 用 `widgets/lyric_view.dart` 的 `ZtLyricLine`，
  `desktop_audio_engine.dart` 引 media_kit，`android_playback_bridge.dart` 引 `zt_player`
  插件与 `state/providers.dart` 的 `PlayerState`，`media_session_reporter.dart` 引
  `native/zt_core.dart`——真通道都由宿主注入或在非目标平台降级，测试仍只测纯函数与节流。
- 本机无 Flutter/Dart SDK，本目录代码未经本地 `analyze`/`test` 验证，正确性依赖 CI
  （`flutter analyze --no-fatal-infos` + `flutter test`）。
