/// 桌面端（Windows/Linux）真实音频引擎：把 media_kit 封装成可注入的
/// [DesktopAudioEngine]，并提供与平台无关的换算函数供单测。
library;

import 'dart:async'
    show Stream, StreamController, StreamSubscription, unawaited;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:media_kit/media_kit.dart';

/// 是否处于需要启动桌面真实音频引擎的运行时：非 Android/iOS 且不在 `flutter test`。
/// 测试进程运行在 Windows 上但环境带 `FLUTTER_TEST`，必须禁用真实引擎。
bool get isDesktopAudioRuntime =>
    !Platform.isAndroid &&
    !Platform.isIOS &&
    !Platform.environment.containsKey('FLUTTER_TEST');

/// 0..1 音量 → media_kit 的 0..100（夹取并四舍五入；NaN 按 0）。
int volumeToMediaKit(double volume) {
  if (volume.isNaN) return 0;
  final double clamped = volume.clamp(0.0, 1.0).toDouble();
  return (clamped * 100).round();
}

/// 毫秒 → [Duration]，负数按 0。
Duration msToDuration(int ms) => Duration(milliseconds: ms < 0 ? 0 : ms);

/// [Duration] → 毫秒，负数按 0。
int durationToMs(Duration duration) =>
    duration.isNegative ? 0 : duration.inMilliseconds;

/// 桌面音频引擎抽象：`PlayerController` 只依赖此接口，测试注入假实现。
abstract class DesktopAudioEngine {
  Future<void> open(String url, {bool play = true});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume0to1);
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get playingStream;
  Stream<bool> get completedStream;
  Future<void> dispose();

  /// 引擎是否可用；原生库加载/初始化失败时为 false。
  bool get available;
}

/// 基于 media_kit 的桌面音频引擎。懒创建 [Player]；所有异常吞掉并降级为 no-op。
class MediaKitDesktopAudioEngine implements DesktopAudioEngine {
  static bool _mediaKitInitialized = false;

  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _durationController =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _completedController =
      StreamController<bool>.broadcast();
  final List<StreamSubscription<Object?>> _subscriptions =
      <StreamSubscription<Object?>>[];

  Player? _player;
  bool _initAttempted = false;
  bool _available = false;
  bool _disposed = false;
  double _volume = 0.8;

  @override
  bool get available {
    _ensurePlayer();
    return _available;
  }

  bool _ensurePlayer() {
    if (_disposed) return false;
    if (_initAttempted) return _available;
    _initAttempted = true;
    try {
      if (!_mediaKitInitialized) {
        MediaKit.ensureInitialized();
        _mediaKitInitialized = true;
      }
      final Player player = Player();
      _player = player;
      _subscriptions.add(player.stream.position.listen(
        (Duration value) => _emit(_positionController, value),
      ));
      _subscriptions.add(player.stream.duration.listen(
        (Duration value) => _emit(_durationController, value),
      ));
      _subscriptions.add(player.stream.playing.listen(
        (bool value) => _emit(_playingController, value),
      ));
      _subscriptions.add(player.stream.completed.listen(
        (bool value) => _emit(_completedController, value),
      ));
      _available = true;
      unawaited(_guard(() => player.setVolume(volumeToMediaKit(_volume).toDouble())));
    } catch (e) {
      debugPrint('[desktop_audio] init failed: $e');
      _available = false;
    }
    return _available;
  }

  void _emit<T>(StreamController<T> controller, T value) {
    if (_disposed || controller.isClosed) return;
    controller.add(value);
  }

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration> get durationStream => _durationController.stream;

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<bool> get completedStream => _completedController.stream;

  @override
  Future<void> open(String url, {bool play = true}) async {
    if (!_ensurePlayer()) return;
    final Player? player = _player;
    if (player == null) return;
    try {
      await player.setVolume(volumeToMediaKit(_volume).toDouble());
      await player.open(Media(url), play: play);
    } catch (e) {
      debugPrint('[desktop_audio] open failed: $e');
    }
  }

  @override
  Future<void> play() async {
    final Player? player = _player;
    if (player == null) return;
    await _guard(player.play);
  }

  @override
  Future<void> pause() async {
    final Player? player = _player;
    if (player == null) return;
    await _guard(player.pause);
  }

  @override
  Future<void> seek(Duration position) async {
    final Player? player = _player;
    if (player == null) return;
    await _guard(() => player.seek(position));
  }

  @override
  Future<void> setVolume(double volume0to1) async {
    final double clamped =
        volume0to1.isNaN ? 0.0 : volume0to1.clamp(0.0, 1.0).toDouble();
    _volume = clamped;
    final Player? player = _player;
    if (player == null) return;
    await _guard(() => player.setVolume(volumeToMediaKit(clamped).toDouble()));
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final StreamSubscription<Object?> subscription in _subscriptions) {
      try {
        await subscription.cancel();
      } catch (_) {
        // 忽略取消订阅异常
      }
    }
    _subscriptions.clear();
    final Player? player = _player;
    _player = null;
    if (player != null) {
      try {
        await player.dispose();
      } catch (e) {
        debugPrint('[desktop_audio] dispose failed: $e');
      }
    }
    try {
      await _positionController.close();
      await _durationController.close();
      await _playingController.close();
      await _completedController.close();
    } catch (_) {
      // 忽略关闭流异常
    }
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('[desktop_audio] command failed: $e');
    }
  }
}
