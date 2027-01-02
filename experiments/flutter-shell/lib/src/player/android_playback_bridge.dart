/// Dart 播放状态到 Android 原生插件 `zt_player` 的桥接层。
///
/// 纯映射函数（[toPlaybackItem] / [parseDurationMs] / [applyNativeState]）不依赖平台，可直接单测；
/// [AndroidPlaybackBridge] 只在 Android 上调用原生通道，其他平台或通道异常时静默降级为 no-op。
library;

import '../utils/platform_env.dart';

import 'package:zt_player/zt_player.dart';

import '../models/models.dart';
import '../state/providers.dart';

/// 把 `ZtTrack.duration`（`m:ss`，兼容 `h:mm:ss`）解析成毫秒；非法输入返回 0。
int parseDurationMs(String text) {
  final String trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  int totalSeconds = 0;
  for (final String part in trimmed.split(':')) {
    final int? value = int.tryParse(part.trim());
    if (value == null || value < 0) return 0;
    totalSeconds = totalSeconds * 60 + value;
  }
  return totalSeconds * 1000;
}

/// `ZtTrack` → 原生队列项。封面是渐变占位，没有真实 URL，[ZtPlaybackItem.coverUrl] 留空；
/// [url] 为空时 [ZtPlaybackItem.url] 也留空，由原生 `StreamResolver` 按 [id] 解析音源；
/// 传入 http(s)/file/content 直链时原生跳过解析直接播放。
ZtPlaybackItem toPlaybackItem(ZtTrack track, {String url = ''}) {
  return ZtPlaybackItem(
    id: track.id,
    title: track.title,
    artist: track.artist,
    album: track.album,
    coverUrl: '',
    durationMs: parseDurationMs(track.duration),
    url: url,
  );
}

/// 按 `track.id → url` 映射生成整条原生队列；未命中或空串的曲目 url 留空，
/// 由原生 `StreamResolver` 按 id 解析。
List<ZtPlaybackItem> toPlaybackItems(
  List<ZtTrack> queue, {
  Map<String, String>? urls,
}) {
  return <ZtPlaybackItem>[
    for (final ZtTrack track in queue)
      toPlaybackItem(track, url: urls?[track.id] ?? ''),
  ];
}

bool _boolField(Map<String, dynamic> event, String key, bool fallback) {
  final Object? value = event[key];
  return value is bool ? value : fallback;
}

int? _intField(Map<String, dynamic> event, String key) {
  final Object? value = event[key];
  return value is num ? value.toInt() : null;
}

/// 把原生状态事件合并回 [PlayerState] 的可比较字段。
///
/// 规则：
/// - `trackId` 能在当前队列里找到时以它为准确定 `index`（队列是 Dart 侧权威来源）；
/// - `trackId` 为空时退回事件的 `index`（越界则保留原值）；
/// - `trackId` 非空但不在队列里（例如原生仍在放旧队列/未知曲目）时保留原 `index`、
///   `positionMs`、`durationMs`，只合并 `playing`/`volume`/连接与缓冲标志；
/// - `durationMs` 为 0 或缺失时保留原值（原生准备阶段常报 0）；
/// - 事件里缺失的字段一律保留原值。
PlayerState applyNativeState(PlayerState state, Map<String, dynamic> event) {
  bool playing = state.playing;
  bool nativeConnected = state.nativeConnected;
  bool buffering = state.buffering;
  double volume = state.volume;
  int positionMs = state.positionMs;
  int durationMs = state.durationMs;
  int index = state.index;

  playing = _boolField(event, 'playing', playing);
  nativeConnected = _boolField(event, 'connected', nativeConnected);
  buffering = _boolField(event, 'buffering', buffering);

  final Object? rawVolume = event['volume'];
  if (rawVolume is num) {
    volume = rawVolume.toDouble().clamp(0.0, 1.0).toDouble();
  }

  final Object? rawTrackId = event['trackId'];
  final String trackId = rawTrackId is String ? rawTrackId : '';
  final int? eventIndex = _intField(event, 'index');

  bool trackKnown = true;
  if (trackId.isNotEmpty) {
    final int matched = state.queue.indexWhere((ZtTrack t) => t.id == trackId);
    if (matched >= 0) {
      index = matched;
    } else {
      trackKnown = false;
    }
  } else if (eventIndex != null &&
      eventIndex >= 0 &&
      eventIndex < state.queue.length) {
    index = eventIndex;
  }

  if (trackKnown) {
    final int? eventPosition = _intField(event, 'positionMs');
    if (eventPosition != null && eventPosition >= 0) {
      positionMs = eventPosition;
    }
    final int? eventDuration = _intField(event, 'durationMs');
    if (eventDuration != null && eventDuration > 0) {
      durationMs = eventDuration;
    }
  }

  return state.copyWith(
    index: index,
    playing: playing,
    volume: volume,
    positionMs: positionMs,
    durationMs: durationMs,
    nativeConnected: nativeConnected,
    buffering: buffering,
  );
}

/// Android 原生播放桥。非 Android（Windows 桌面、测试进程）下 [enabled] 为 false，
/// 所有命令直接返回、不碰通道；[states] 返回空流。
class AndroidPlaybackBridge {
  bool get enabled => isAndroidHost;

  List<ZtTrack> _lastQueue = const <ZtTrack>[];
  int _lastIndex = 0;
  bool _lastPlayWhenReady = true;
  Map<String, String> _lastUrls = const <String, String>{};

  Stream<Map<String, dynamic>> get states => enabled
      ? ZtPlayer.states
      : const Stream<Map<String, dynamic>>.empty();

  Future<void> prepareQueue(
    List<ZtTrack> queue,
    int startIndex, {
    bool playWhenReady = true,
    Map<String, String>? urls,
  }) async {
    if (!enabled || queue.isEmpty) return;
    final int clamped = startIndex.clamp(0, queue.length - 1).toInt();
    _lastQueue = List<ZtTrack>.unmodifiable(queue);
    _lastIndex = clamped;
    _lastPlayWhenReady = playWhenReady;
    _lastUrls = urls == null
        ? const <String, String>{}
        : Map<String, String>.unmodifiable(urls);
    await _guard(() => ZtPlayer.prepare(
          toPlaybackItems(_lastQueue, urls: _lastUrls),
          startIndex: clamped,
          playWhenReady: playWhenReady,
        ));
  }

  Future<void> play() async {
    if (!enabled) return;
    await _guard(() => ZtPlayer.play());
  }

  Future<void> pause() async {
    if (!enabled) return;
    await _guard(() => ZtPlayer.pause());
  }

  Future<void> seek(int ms) async {
    if (!enabled) return;
    await _guard(() => ZtPlayer.seek(ms < 0 ? 0 : ms));
  }

  /// 按最近一次 [prepareQueue] 的队列切到下一首并重新下发（保持播放态）。
  Future<void> next() => _step(1);

  /// 按最近一次 [prepareQueue] 的队列切到上一首并重新下发（保持播放态）。
  Future<void> previous() => _step(-1);

  Future<void> _step(int delta) async {
    if (!enabled || _lastQueue.isEmpty) return;
    final int length = _lastQueue.length;
    final int target = (_lastIndex + delta + length) % length;
    _lastIndex = target;
    await _guard(() => ZtPlayer.prepare(
          toPlaybackItems(_lastQueue, urls: _lastUrls),
          startIndex: target,
          playWhenReady: _lastPlayWhenReady,
        ));
  }

  Future<void> stop() async {
    if (!enabled) return;
    await _guard(() => ZtPlayer.stop());
  }

  Future<void> _guard(Future<Object?> Function() action) async {
    try {
      await action();
    } catch (_) {
      // 原生不可用或通道异常时静默降级，由 Dart 侧状态机兜底。
    }
  }
}
