/// 桌面端播放状态上报到 Rust 媒体会话快照（`zt_core_media_metadata_update` /
/// `zt_core_media_playback_update` / `zt_core_media_reset`）的可注入通道。
///
/// 为以后的 SMTC/MPRIS 平台 sink 铺路：Rust 侧只维护会话数据与 `seq`（见
/// `rust/zt_core/src/native_media.rs` 顶部注释），通道/平台线程由宿主承担，而**调用节奏**
/// （防抖、阈值）按原样留在 Dart——这正是原版把它放在前端的原因。
///
/// 节流规则移植自 Tauri 版 `src/lib/player/native-media.ts`（`syncNativeMedia` /
/// `_doSyncNative` / `destroyNativeMedia`）。那边是「PlayerState 在 timeupdate/切歌时调一次
/// `syncNativeMedia()`，内部读 getter 再判要不要发」；这里拆成 [updateMetadata] /
/// [updatePlayback] 两个入口，但三个游标（`_lastNativeMeta` / `_lastNativePlaying` /
/// `_lastNativePosition`）与阈值、防抖全部沿用原值：
///
/// | 规则 | 原版 | 这里 |
/// |---|---|---|
/// | 元数据指纹 | `title\|artist\|cover\|duration` | [mediaSessionMetadataKey] |
/// | 元数据变化判定 | 指纹 ≠ `_lastNativeMeta` | [MediaSessionThrottle.isMetadataChanged] |
/// | 元数据变化 | 立即 `_doSyncNative()` | 立即发 metadata **并一并发 playback** |
/// | 播放状态变化判定 | 播放态翻转，或进度位移 ≥ `NATIVE_POSITION_THRESHOLD`(0.5s) | [MediaSessionThrottle.isPlaybackChanged]，另加「时长变化必发」（原版把时长折进了指纹，等价） |
/// | 仅播放状态变化 | `setTimeout(..., 500)`，窗口内只保留最后一份 payload | [nativePlaybackDebounce] |
/// | 立即同步吞掉未触发的防抖 | `_doSyncNative` 开头 `clearTimeout` | `ZtCoreMediaSessionReporter._cancelPending` |
/// | 销毁 | `destroyNativeMedia` 清 timer + 游标 | [dispose]（另按 Rust 协议补一次 `zt_core_media_reset`） |
///
/// 单位：Dart 侧一律毫秒，Rust 协议要秒（`12345 → 12.345`），换算见 [msToSessionSeconds]。
library;

import 'dart:async' show Timer;

import '../native/zt_core.dart';

/// 进度同步阈值（秒），原 `PLAYBACK.NATIVE_POSITION_THRESHOLD = 0.5`：
/// SMTC/MPRIS 时间轴够用，又能挡住逐帧进度把 FFI 打满。
const double nativePositionThresholdSeconds = 0.5;

/// 播放状态防抖窗口，原 `native-media.ts` 里写死的 `500`。
const Duration nativePlaybackDebounce = Duration(milliseconds: 500);

/// 毫秒 → 协议里的秒：负数/0 归零，其余保留 3 位小数（12345 → 12.345），
/// 免得二进制浮点噪声（12.345000000000001）写进 JSON。
double msToSessionSeconds(int ms) {
  if (ms <= 0) return 0;
  return double.parse((ms / 1000.0).toStringAsFixed(3));
}

/// 元数据指纹，对应原版的 `_lastNativeMeta` 键（时长用秒，与原版同源：都取自播放状态）。
String mediaSessionMetadataKey({
  required String title,
  required String artist,
  String coverUrl = '',
  required double durationSeconds,
}) {
  return '$title|$artist|$coverUrl|$durationSeconds';
}

/// 纯节流判定，不含 [Timer]：只做原版那三个游标的读写，方便脱离假时钟单测。
class MediaSessionThrottle {
  MediaSessionThrottle({
    this.positionThresholdSeconds = nativePositionThresholdSeconds,
  });

  final double positionThresholdSeconds;

  String _lastMetaKey = '';
  double _lastPositionSeconds = 0;
  double _lastDurationSeconds = 0;
  bool? _lastPlaying;

  /// 曲名/歌手/封面/时长有没有变（不写游标，提交在 [commitMetadata]）。
  bool isMetadataChanged(String metaKey) => metaKey != _lastMetaKey;

  /// 播放态翻转、进度跨越阈值、或时长变化都算「有变化」。
  /// 原版没有第三个条件——它把时长并进了 metaKey，所以时长一变就走立即同步；这里两条路径
  /// 都判到，才不会出现「只报播放状态、时长永远不更新」。
  bool isPlaybackChanged({
    required bool playing,
    required double positionSeconds,
    required double durationSeconds,
  }) {
    if (playing != _lastPlaying) return true;
    if ((positionSeconds - _lastPositionSeconds).abs() >=
        positionThresholdSeconds) {
      return true;
    }
    return durationSeconds != _lastDurationSeconds;
  }

  /// 元数据发送成功后提交（原版在 `_doSyncNative` 里才写 `_lastNativeMeta`）。
  void commitMetadata(String metaKey) {
    _lastMetaKey = metaKey;
  }

  void commitPlayback({
    required bool playing,
    required double positionSeconds,
    required double durationSeconds,
  }) {
    _lastPlaying = playing;
    _lastPositionSeconds = positionSeconds;
    _lastDurationSeconds = durationSeconds;
  }

  /// 回到「什么都没发过」：下一次判定必然为「有变化」。
  void reset() {
    _lastMetaKey = '';
    _lastPositionSeconds = 0;
    _lastDurationSeconds = 0;
    _lastPlaying = null;
  }
}

/// 待发送的播放状态（防抖窗口里被反复覆盖的那份 payload）。
class _PendingPlayback {
  const _PendingPlayback({
    required this.playing,
    required this.positionSeconds,
    required this.durationSeconds,
  });

  final bool playing;
  final double positionSeconds;
  final double durationSeconds;
}

typedef MediaSessionPayloadCall = Map<String, dynamic> Function(
    Map<String, dynamic> payload);
typedef MediaSessionVoidCall = Map<String, dynamic> Function();

/// 防抖计时器工厂：注入点，单测换成手工触发的假计时器（同 `SyncTimerFactory`）。
typedef MediaSessionTimerFactory = Timer Function(
    Duration duration, void Function() callback);

/// 播放状态 → 原生媒体会话的上报出口。`PlayerController` 只认这个接口，测试注入假实现。
abstract class MediaSessionReporter {
  /// 当前曲目元数据。仅在元数据指纹变化时真正下发，否则退化成一次播放状态上报。
  ///
  /// [album] 只是接口留位：Rust 协议的入参是 `{title, artist, coverUrl, duration}`，
  /// 没有专辑字段（将来 Android `MediaMetadata` / 平台 sink 会用到），当前不下发。
  /// [playing] / [positionMs] 用于复刻原版「元数据变化时连带把当前播放状态一起发出去」
  /// ——SMTC 的时间轴长度取的是 playback 里的 `duration`，只发元数据卡片会是 0:00。
  void updateMetadata({
    required String title,
    required String artist,
    String? album,
    String? coverUrl,
    required int durationMs,
    bool playing = false,
    int positionMs = 0,
  });

  /// 播放态/进度变化，走防抖与阈值。
  void updatePlayback({
    required bool playing,
    required int positionMs,
    required int durationMs,
  });

  /// 清空会话（队列里没有可播曲目时）。
  void reset();

  /// 释放：取消未触发的防抖并清空游标。
  void dispose();
}

/// 走 [ZtCore] FFI 门面的默认实现。
///
/// 无核（动态库缺失）或旧核没有媒体符号时全部静默 no-op，不抛异常——媒体会话是锦上添花，
/// 不能反过来打断播放。
///
/// [supportsMedia] 注入点用于能力探测；默认探测会尝试加载 `zt_core` 动态库，所以**单测里注入
/// 任一调用函数时应连探测函数一起注入**（不注入时，只要注入了调用函数就自动视为可用）。
class ZtCoreMediaSessionReporter implements MediaSessionReporter {
  ZtCoreMediaSessionReporter({
    bool Function()? supportsMedia,
    MediaSessionPayloadCall? metadataUpdate,
    MediaSessionPayloadCall? playbackUpdate,
    MediaSessionVoidCall? reset,
    MediaSessionThrottle? throttle,
    MediaSessionTimerFactory? timerFactory,
    Duration debounce = nativePlaybackDebounce,
    bool resetOnDispose = true,
  })  : _supportsMedia = supportsMedia ??
            _injectedSupport(metadataUpdate, playbackUpdate, reset),
        _throttle = throttle ?? MediaSessionThrottle(),
        _timerFactory = timerFactory ?? Timer.new,
        _debounce = debounce,
        _resetOnDispose = resetOnDispose {
    _metadataUpdate = metadataUpdate ?? _invokeMetadataUpdate;
    _playbackUpdate = playbackUpdate ?? _invokePlaybackUpdate;
    _reset = reset ?? _invokeReset;
  }

  final bool Function() _supportsMedia;
  final MediaSessionThrottle _throttle;
  final MediaSessionTimerFactory _timerFactory;
  final Duration _debounce;
  final bool _resetOnDispose;
  late final MediaSessionPayloadCall _metadataUpdate;
  late final MediaSessionPayloadCall _playbackUpdate;
  late final MediaSessionVoidCall _reset;

  Timer? _timer;
  _PendingPlayback? _pending;
  bool _disposed = false;

  static bool _alwaysSupported() => true;

  static bool _defaultSupportsMedia() {
    final ZtCore? core = ZtCore.maybe;
    return core != null && core.supportsMedia;
  }

  /// 只注入调用函数（典型是单测）时不必再操心动态库：视为可用。
  static bool Function() _injectedSupport(
    Object? metadataUpdate,
    Object? playbackUpdate,
    Object? reset,
  ) {
    return (metadataUpdate != null || playbackUpdate != null || reset != null)
        ? _alwaysSupported
        : _defaultSupportsMedia;
  }

  /// 是否已经 [dispose]（防抖 timer 已取消、不再接受上报）。
  bool get isDisposed => _disposed;

  bool get _usable {
    if (_disposed) return false;
    return _supportsMedia();
  }

  @override
  void updateMetadata({
    required String title,
    required String artist,
    String? album,
    String? coverUrl,
    required int durationMs,
    bool playing = false,
    int positionMs = 0,
  }) {
    if (!_usable) return;
    final double durationSeconds = msToSessionSeconds(durationMs);
    final String cover = coverUrl ?? '';
    final String metaKey = mediaSessionMetadataKey(
      title: title,
      artist: artist,
      coverUrl: cover,
      durationSeconds: durationSeconds,
    );
    if (!_throttle.isMetadataChanged(metaKey)) {
      // 元数据没变：按原版语义，同一次快照里继续判播放状态（防抖路径）。
      updatePlayback(
        playing: playing,
        positionMs: positionMs,
        durationMs: durationMs,
      );
      return;
    }
    // 元数据变化：立即同步，并吞掉尚未触发的防抖（原版 `_doSyncNative` 开头 clearTimeout）。
    _cancelPending();
    _throttle.commitMetadata(metaKey);
    _emit(
      _metadataUpdate,
      <String, dynamic>{
        'title': title,
        'artist': artist,
        'coverUrl': cover,
        'duration': durationSeconds,
      },
    );
    _sendPlaybackNow(
      playing: playing,
      positionMs: positionMs,
      durationMs: durationMs,
    );
  }

  @override
  void updatePlayback({
    required bool playing,
    required int positionMs,
    required int durationMs,
  }) {
    if (!_usable) return;
    final double position = msToSessionSeconds(positionMs);
    final double duration = msToSessionSeconds(durationMs);
    if (!_throttle.isPlaybackChanged(
      playing: playing,
      positionSeconds: position,
      durationSeconds: duration,
    )) {
      return;
    }
    // 窗口内的后续调用只覆盖 payload，不续期 timer（与原版一致）。
    _pending = _PendingPlayback(
      playing: playing,
      positionSeconds: position,
      durationSeconds: duration,
    );
    _timer ??= _timerFactory(_debounce, _flushPending);
  }

  @override
  void reset() {
    _cancelPending();
    _throttle.reset();
    if (_disposed || !_supportsMedia()) return;
    _emitVoid(_reset);
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelPending();
    _throttle.reset();
    // 原版 destroy 不发 reset（命令表里没有）；Rust 侧 `zt_core_media_reset` 的注释写明
    // 「清空会话（播放端销毁时用）」，所以这里补一次，别让系统卡片停在最后一首。
    if (_resetOnDispose && _supportsMedia()) _emitVoid(_reset);
  }

  void _flushPending() {
    _timer = null;
    final _PendingPlayback? pending = _pending;
    if (pending == null) return;
    _pending = null;
    _throttle.commitPlayback(
      playing: pending.playing,
      positionSeconds: pending.positionSeconds,
      durationSeconds: pending.durationSeconds,
    );
    _emit(
      _playbackUpdate,
      <String, dynamic>{
        'playing': pending.playing,
        'position': pending.positionSeconds,
        'duration': pending.durationSeconds,
      },
    );
  }

  void _sendPlaybackNow({
    required bool playing,
    required int positionMs,
    required int durationMs,
  }) {
    final double position = msToSessionSeconds(positionMs);
    final double duration = msToSessionSeconds(durationMs);
    _throttle.commitPlayback(
      playing: playing,
      positionSeconds: position,
      durationSeconds: duration,
    );
    _emit(
      _playbackUpdate,
      <String, dynamic>{
        'playing': playing,
        'position': position,
        'duration': duration,
      },
    );
  }

  void _cancelPending() {
    _timer?.cancel();
    _timer = null;
    _pending = null;
  }

  void _emit(MediaSessionPayloadCall fn, Map<String, dynamic> payload) {
    try {
      fn(payload);
    } catch (_) {
      // 上报失败不打断播放（原版 invokeNative 也是 swallowError 后返回 null）。
    }
  }

  void _emitVoid(MediaSessionVoidCall fn) {
    try {
      fn();
    } catch (_) {
      // 同上。
    }
  }

  ZtCore? _core() => _supportsMedia() ? ZtCore.maybe : null;

  Map<String, dynamic> _invokeMetadataUpdate(Map<String, dynamic> payload) {
    final ZtCore? core = _core();
    if (core == null) return _unavailable('zt_core_media_metadata_update');
    try {
      return core.mediaMetadataUpdate(payload);
    } catch (_) {
      return _unavailable('zt_core_media_metadata_update');
    }
  }

  Map<String, dynamic> _invokePlaybackUpdate(Map<String, dynamic> payload) {
    final ZtCore? core = _core();
    if (core == null) return _unavailable('zt_core_media_playback_update');
    try {
      return core.mediaPlaybackUpdate(payload);
    } catch (_) {
      return _unavailable('zt_core_media_playback_update');
    }
  }

  Map<String, dynamic> _invokeReset() {
    final ZtCore? core = _core();
    if (core == null) return _unavailable('zt_core_media_reset');
    try {
      return core.mediaReset();
    } catch (_) {
      return _unavailable('zt_core_media_reset');
    }
  }

  static Map<String, dynamic> _unavailable(String symbol) {
    return <String, dynamic>{'ok': false, 'error': '$symbol unavailable'};
  }
}
