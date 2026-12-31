import 'dart:async' show StreamController, Timer;

import 'package:flutter/material.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/player/desktop_audio_engine.dart';
import 'package:zt_flutter_exp/src/player/media_session_reporter.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';

const ZtTrack _trackA = ZtTrack(
  id: 'unit-a',
  title: '夜航',
  artist: '林间信',
  album: '潮声',
  duration: '3:42',
  coverColors: [Color(0xFF111111), Color(0xFF222222)],
  coverLabel: 'A',
);

const ZtTrack _trackB = ZtTrack(
  id: 'unit-b',
  title: '白昼',
  artist: '海岸线',
  album: '潮声',
  duration: '10:05',
  coverColors: [Color(0xFF333333), Color(0xFF444444)],
  coverLabel: 'B',
);

/// 手工触发的假计时器（同 `sync_scheduler_test.dart` 的写法）：防抖窗口不靠真时钟。
class _FakeTimer implements Timer {
  _FakeTimer(this.interval, this.callback);

  final Duration interval;
  final void Function() callback;
  bool _active = true;
  int cancelCalls = 0;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() {
    cancelCalls += 1;
    _active = false;
  }

  void fire() {
    if (!_active) return;
    callback();
  }
}

class _ManualTimerFactory {
  final List<_FakeTimer> timers = <_FakeTimer>[];

  _FakeTimer get latest => timers.last;
  int get count => timers.length;

  Timer call(Duration interval, void Function() callback) {
    final _FakeTimer timer = _FakeTimer(interval, callback);
    timers.add(timer);
    return timer;
  }
}

/// 记录型上报器：只做参数收集，节流由真实实现去测（它自己带防抖）。
class _FakeMediaSessionReporter implements MediaSessionReporter {
  final List<Map<String, dynamic>> metadataCalls = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> playbackCalls = <Map<String, dynamic>>[];
  int resetCalls = 0;
  bool disposed = false;

  Map<String, dynamic> get lastMetadata => metadataCalls.last;
  Map<String, dynamic> get lastPlayback => playbackCalls.last;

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
    metadataCalls.add(<String, dynamic>{
      'title': title,
      'artist': artist,
      'album': album,
      'coverUrl': coverUrl,
      'durationMs': durationMs,
      'playing': playing,
      'positionMs': positionMs,
    });
  }

  @override
  void updatePlayback({
    required bool playing,
    required int positionMs,
    required int durationMs,
  }) {
    playbackCalls.add(<String, dynamic>{
      'playing': playing,
      'positionMs': positionMs,
      'durationMs': durationMs,
    });
  }

  @override
  void reset() {
    resetCalls++;
  }

  @override
  void dispose() {
    disposed = true;
  }
}

class _FakeDesktopAudioEngine implements DesktopAudioEngine {
  final StreamController<Duration> _position =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _duration =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _playing = StreamController<bool>.broadcast();
  final StreamController<bool> _completed = StreamController<bool>.broadcast();
  final List<String> openedUrls = <String>[];
  bool disposed = false;

  @override
  bool get available => !disposed;

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<Duration> get durationStream => _duration.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<bool> get completedStream => _completed.stream;

  @override
  Future<void> open(String url, {bool play = true}) async {
    openedUrls.add(url);
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume0to1) async {}

  @override
  Future<void> dispose() async {
    if (disposed) return;
    disposed = true;
    await _position.close();
    await _duration.close();
    await _playing.close();
    await _completed.close();
  }

  void emitPosition(Duration value) => _position.add(value);
  void emitDuration(Duration value) => _duration.add(value);
  void emitPlaying(bool value) => _playing.add(value);
  void emitCompleted(bool value) => _completed.add(value);
}

/// 把 `ZtCoreMediaSessionReporter` 的四个 FFI 出入口换成日志。
class _CoreSpy {
  _CoreSpy({this.supports = true});

  /// 能力探测的返回值；false 模拟「没有核 / 旧核没有媒体符号」。
  final bool supports;
  final List<Map<String, dynamic>> metadata = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> playback = <Map<String, dynamic>>[];
  final _ManualTimerFactory timers = _ManualTimerFactory();
  int resets = 0;

  ZtCoreMediaSessionReporter reporter({
    bool resetOnDispose = true,
    MediaSessionPayloadCall? metadataUpdate,
  }) {
    return ZtCoreMediaSessionReporter(
      supportsMedia: () => supports,
      metadataUpdate: metadataUpdate ??
          (Map<String, dynamic> payload) {
            metadata.add(payload);
            return const <String, dynamic>{'ok': true};
          },
      playbackUpdate: (Map<String, dynamic> payload) {
        playback.add(payload);
        return const <String, dynamic>{'ok': true};
      },
      reset: () {
        resets++;
        return const <String, dynamic>{'ok': true};
      },
      timerFactory: timers,
      resetOnDispose: resetOnDispose,
    );
  }
}

Future<void> _flush() async {
  for (int i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('纯函数与节流判定', () {
    test('msToSessionSeconds：毫秒换算成秒，三位小数，负数归零', () {
      expect(msToSessionSeconds(0), 0);
      expect(msToSessionSeconds(-100), 0);
      expect(msToSessionSeconds(500), 0.5);
      expect(msToSessionSeconds(12345), 12.345);
      expect(msToSessionSeconds(222000), 222.0);
      expect(msToSessionSeconds(1), 0.001);
    });

    test('mediaSessionMetadataKey 与原版指纹组成一致', () {
      expect(
        mediaSessionMetadataKey(
          title: '夜航',
          artist: '林间信',
          coverUrl: '',
          durationSeconds: 222.0,
        ),
        '夜航|林间信||222.0',
      );
      expect(
        mediaSessionMetadataKey(title: 'a', artist: 'b', durationSeconds: 1),
        'a|b||1.0',
      );
    });

    test('MediaSessionThrottle：首次必变，之后按指纹/阈值/播放态/时长判定', () {
      final MediaSessionThrottle throttle = MediaSessionThrottle();
      expect(throttle.isMetadataChanged('a|b||222.0'), isTrue);
      throttle.commitMetadata('a|b||222.0');
      expect(throttle.isMetadataChanged('a|b||222.0'), isFalse);
      expect(throttle.isMetadataChanged('a|b||223.0'), isTrue);

      // 未提交过播放态 → 第一次必然算变化（原版 `_lastNativePlaying` 初值是 null）。
      expect(
        throttle.isPlaybackChanged(
          playing: true,
          positionSeconds: 0,
          durationSeconds: 222.0,
        ),
        isTrue,
      );
      throttle.commitPlayback(
        playing: true,
        positionSeconds: 0,
        durationSeconds: 222.0,
      );
      expect(
        throttle.isPlaybackChanged(
          playing: true,
          positionSeconds: 0.4,
          durationSeconds: 222.0,
        ),
        isFalse,
      );
      expect(
        throttle.isPlaybackChanged(
          playing: true,
          positionSeconds: 0.5,
          durationSeconds: 222.0,
        ),
        isTrue,
      );
      expect(
        throttle.isPlaybackChanged(
          playing: false,
          positionSeconds: 0.1,
          durationSeconds: 222.0,
        ),
        isTrue,
      );
      throttle.commitPlayback(
        playing: false,
        positionSeconds: 0.1,
        durationSeconds: 222.0,
      );
      expect(
        throttle.isPlaybackChanged(
          playing: false,
          positionSeconds: 0.1,
          durationSeconds: 300.0,
        ),
        isTrue,
      );
    });

    test('MediaSessionThrottle.reset 后回到「什么都没发过」', () {
      final MediaSessionThrottle throttle = MediaSessionThrottle();
      throttle.commitMetadata('a|b||222.0');
      throttle.commitPlayback(
        playing: true,
        positionSeconds: 10,
        durationSeconds: 222.0,
      );
      expect(throttle.isMetadataChanged('a|b||222.0'), isFalse);
      throttle.reset();
      expect(throttle.isMetadataChanged('a|b||222.0'), isTrue);
      expect(
        throttle.isPlaybackChanged(
          playing: true,
          positionSeconds: 10,
          durationSeconds: 222.0,
        ),
        isTrue,
      );
    });
  });

  group('ZtCoreMediaSessionReporter 节流', () {
    test('元数据变化立即下发 metadata，并一并发 playback', () {
      final _CoreSpy spy = _CoreSpy();
      final ZtCoreMediaSessionReporter reporter = spy.reporter();
      addTearDown(reporter.dispose);

      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        album: '潮声',
        durationMs: 222000,
        playing: true,
        positionMs: 1000,
      );

      expect(spy.metadata, <Map<String, dynamic>>[
        <String, dynamic>{
          'title': '夜航',
          'artist': '林间信',
          'coverUrl': '',
          'duration': 222.0,
        },
      ]);
      expect(spy.playback, <Map<String, dynamic>>[
        <String, dynamic>{
          'playing': true,
          'position': 1.0,
          'duration': 222.0,
        },
      ]);
      // 立即同步路径不排防抖。
      expect(spy.timers.count, 0);

      // 指纹没变、进度位移 0.1s < 0.5s 阈值 → 整体静默。
      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        durationMs: 222000,
        playing: true,
        positionMs: 1100,
      );
      expect(spy.metadata, hasLength(1));
      expect(spy.playback, hasLength(1));
      expect(spy.timers.count, 0);

      // 换歌 → 立即再发一组，不等防抖。
      reporter.updateMetadata(
        title: '白昼',
        artist: '海岸线',
        durationMs: 605000,
        playing: true,
        positionMs: 0,
      );
      expect(spy.metadata, hasLength(2));
      expect(spy.playback, hasLength(2));
      expect(spy.playback.last['position'], 0.0);
      expect(spy.playback.last['duration'], 605.0);
    });

    test('播放状态走 500ms 防抖，窗口内只保留最后一次', () {
      final _CoreSpy spy = _CoreSpy();
      final ZtCoreMediaSessionReporter reporter = spy.reporter();
      addTearDown(reporter.dispose);

      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        durationMs: 222000,
        playing: true,
        positionMs: 0,
      );
      expect(spy.playback, hasLength(1));

      reporter.updatePlayback(
        playing: false,
        positionMs: 1000,
        durationMs: 222000,
      );
      expect(spy.timers.count, 1);
      expect(spy.timers.latest.interval, nativePlaybackDebounce);
      expect(spy.playback, hasLength(1), reason: '防抖窗口内不该已经发出去');

      // 窗口内又变回播放态：payload 被覆盖，计时器不续期（仍然只有一个）。
      reporter.updatePlayback(
        playing: true,
        positionMs: 1200,
        durationMs: 222000,
      );
      expect(spy.timers.count, 1);

      spy.timers.latest.fire();
      expect(spy.playback, hasLength(2));
      expect(spy.playback.last, <String, dynamic>{
        'playing': true,
        'position': 1.2,
        'duration': 222.0,
      });
    });

    test('进度位移不足阈值且播放态/时长未变时不排防抖', () {
      final _CoreSpy spy = _CoreSpy();
      final ZtCoreMediaSessionReporter reporter = spy.reporter();
      addTearDown(reporter.dispose);

      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        durationMs: 222000,
        playing: true,
        positionMs: 0,
      );

      reporter.updatePlayback(
        playing: true,
        positionMs: 300,
        durationMs: 222000,
      );
      reporter.updatePlayback(
        playing: true,
        positionMs: 400,
        durationMs: 222000,
      );
      expect(spy.timers.count, 0);
      expect(spy.playback, hasLength(1));

      // 跨过 0.5s 阈值才发，且以「上次已发的 0s」为基准比较。
      reporter.updatePlayback(
        playing: true,
        positionMs: 600,
        durationMs: 222000,
      );
      expect(spy.timers.count, 1);
      spy.timers.latest.fire();
      expect(spy.playback, hasLength(2));
      expect(spy.playback.last['position'], 0.6);
    });

    test('播放/暂停翻转与时长变化都必发', () {
      final _CoreSpy spy = _CoreSpy();
      final ZtCoreMediaSessionReporter reporter = spy.reporter();
      addTearDown(reporter.dispose);

      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        durationMs: 222000,
        playing: true,
        positionMs: 0,
      );

      reporter.updatePlayback(
        playing: false,
        positionMs: 0,
        durationMs: 222000,
      );
      spy.timers.latest.fire();
      expect(spy.playback, hasLength(2));
      expect(spy.playback.last['playing'], isFalse);

      // 播放态与进度都不动，只有时长变 → 仍然要发（否则系统卡片永远 3:42）。
      reporter.updatePlayback(
        playing: false,
        positionMs: 0,
        durationMs: 240000,
      );
      expect(spy.timers.count, 2);
      spy.timers.latest.fire();
      expect(spy.playback, hasLength(3));
      expect(spy.playback.last['duration'], 240.0);
    });

    test('reset 清空游标并取消待发的防抖', () {
      final _CoreSpy spy = _CoreSpy();
      final ZtCoreMediaSessionReporter reporter = spy.reporter();
      addTearDown(reporter.dispose);

      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        durationMs: 222000,
        playing: true,
        positionMs: 0,
      );
      reporter.updatePlayback(
        playing: false,
        positionMs: 5000,
        durationMs: 222000,
      );
      reporter.reset();
      expect(spy.resets, 1);
      expect(spy.timers.latest.isActive, isFalse);
      expect(spy.timers.latest.cancelCalls, 1);

      // 手动 fire 也不该再补发（计时器已取消）。
      spy.timers.latest.fire();
      expect(spy.playback, hasLength(1));

      // 游标归零 → 同样的值也算变化，会重新排一次防抖。
      reporter.updatePlayback(
        playing: true,
        positionMs: 0,
        durationMs: 222000,
      );
      expect(spy.timers.count, 2);
      spy.timers.latest.fire();
      expect(spy.playback, hasLength(2));
      expect(spy.playback.last['playing'], isTrue);

      // 元数据指纹同样归零，再报同一首会重新下发。
      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        durationMs: 222000,
        playing: true,
        positionMs: 0,
      );
      expect(spy.metadata, hasLength(2));
    });

    test('dispose 取消待发防抖、之后不再上报，并清空原生会话', () {
      final _CoreSpy spy = _CoreSpy();
      final ZtCoreMediaSessionReporter reporter = spy.reporter();

      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        durationMs: 222000,
        playing: true,
        positionMs: 0,
      );
      reporter.updatePlayback(
        playing: false,
        positionMs: 9000,
        durationMs: 222000,
      );
      reporter.dispose();

      expect(reporter.isDisposed, isTrue);
      expect(spy.timers.latest.isActive, isFalse);
      expect(spy.resets, 1, reason: 'Rust 侧 zt_core_media_reset 用于播放端销毁');
      spy.timers.latest.fire();
      expect(spy.playback, hasLength(1), reason: 'dispose 后不得有生效的防抖');

      reporter.updateMetadata(
        title: '白昼',
        artist: '海岸线',
        durationMs: 605000,
      );
      reporter.updatePlayback(
        playing: true,
        positionMs: 30000,
        durationMs: 605000,
      );
      reporter.reset();
      expect(spy.metadata, hasLength(1));
      expect(spy.playback, hasLength(1));
      expect(spy.timers.count, 1);
      expect(spy.resets, 1);
    });

    test('resetOnDispose: false 时 dispose 不动原生会话', () {
      final _CoreSpy spy = _CoreSpy();
      final ZtCoreMediaSessionReporter reporter =
          spy.reporter(resetOnDispose: false);
      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        durationMs: 222000,
      );
      reporter.dispose();
      expect(spy.resets, 0);
    });

    test('能力探测为 false 时整体静默', () {
      final _CoreSpy spy = _CoreSpy(supports: false);
      final ZtCoreMediaSessionReporter reporter = spy.reporter();
      addTearDown(reporter.dispose);

      reporter.updateMetadata(
        title: '夜航',
        artist: '林间信',
        durationMs: 222000,
        playing: true,
      );
      reporter.updatePlayback(
        playing: false,
        positionMs: 10000,
        durationMs: 222000,
      );
      reporter.reset();
      expect(spy.metadata, isEmpty);
      expect(spy.playback, isEmpty);
      expect(spy.timers.count, 0);
      expect(spy.resets, 0);
    });

    test('注入的调用函数抛异常时被吞掉，不影响后续上报', () {
      final _CoreSpy spy = _CoreSpy();
      final ZtCoreMediaSessionReporter reporter = spy.reporter(
        metadataUpdate: (Map<String, dynamic> payload) {
          throw StateError('ffi boom');
        },
      );
      addTearDown(reporter.dispose);

      expect(
        () => reporter.updateMetadata(
          title: '夜航',
          artist: '林间信',
          durationMs: 222000,
          playing: true,
        ),
        returnsNormally,
      );
      // metadata 抛了，playback 仍按原版语义发出去。
      expect(spy.playback, hasLength(1));
    });
  });

  group('PlayerController 接线', () {
    ProviderContainer containerWith({
      required _FakeMediaSessionReporter reporter,
      _FakeDesktopAudioEngine? engine,
    }) {
      final ProviderContainer container = ProviderContainer(
        overrides: [
          playerProvider.overrideWith(
            () => PlayerController(
              mediaSessionReporter: reporter,
              desktopEngine: engine,
              urlFetcher: (ZtTrack track) async =>
                  'https://cdn.example.com/${track.id}.mp3',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('切歌上报元数据：title/artist/durationMs 取自当前曲目', () {
      final _FakeMediaSessionReporter reporter = _FakeMediaSessionReporter();
      final ProviderContainer container =
          containerWith(reporter: reporter);
      final PlayerController controller =
          container.read(playerProvider.notifier);

      controller.playTrack(_trackA);
      expect(reporter.metadataCalls, hasLength(1));
      expect(reporter.lastMetadata['title'], '夜航');
      expect(reporter.lastMetadata['artist'], '林间信');
      expect(reporter.lastMetadata['album'], '潮声');
      expect(reporter.lastMetadata['durationMs'], 222000);
      expect(reporter.lastMetadata['playing'], isTrue);
      expect(reporter.lastMetadata['positionMs'], 0);

      controller.playTrack(_trackB);
      expect(reporter.metadataCalls, hasLength(2));
      expect(reporter.lastMetadata['title'], '白昼');
      expect(reporter.lastMetadata['durationMs'], 605000);

      controller.next();
      expect(reporter.metadataCalls, hasLength(3));
      expect(reporter.lastMetadata['title'],
          container.read(playerProvider).track.title);

      controller.previous();
      expect(reporter.metadataCalls, hasLength(4));
      expect(reporter.lastMetadata['title'],
          container.read(playerProvider).track.title);
    });

    test('togglePlay / seek 上报播放状态', () {
      final _FakeMediaSessionReporter reporter = _FakeMediaSessionReporter();
      final ProviderContainer container = containerWith(reporter: reporter);
      final PlayerController controller =
          container.read(playerProvider.notifier);

      controller.playTrack(_trackA);
      expect(reporter.metadataCalls, hasLength(1));
      // 假上报器只记录控制器递交的东西：metadata 与 playback 是两个独立入口。
      expect(reporter.playbackCalls, isEmpty);

      controller.togglePlay();
      expect(reporter.playbackCalls, hasLength(1));
      expect(reporter.lastPlayback['playing'], isFalse);
      // 引擎还没回报时长，控制器退回 `3:42` 的解析值，不喂 0 给系统卡片。
      expect(reporter.lastPlayback['durationMs'], 222000);
      expect(reporter.lastPlayback['positionMs'], 0);

      controller.togglePlay();
      expect(reporter.lastPlayback['playing'], isTrue);

      controller.seek(45000);
      expect(reporter.playbackCalls, hasLength(3));
      expect(reporter.lastPlayback['playing'], isTrue);
      expect(reporter.lastPlayback['positionMs'], 45000);
    });

    test('引擎打开后再报一次元数据，流回写驱动 playback', () async {
      final _FakeMediaSessionReporter reporter = _FakeMediaSessionReporter();
      final _FakeDesktopAudioEngine engine = _FakeDesktopAudioEngine();
      final ProviderContainer container =
          containerWith(reporter: reporter, engine: engine);
      final PlayerController controller =
          container.read(playerProvider.notifier);

      controller.playTrack(_trackA);
      await _flush();

      expect(engine.openedUrls, <String>[
        'https://cdn.example.com/unit-a.mp3',
      ]);
      // 状态先报一次、直链真正交给引擎后再报一次；真实上报器按指纹去重，不多打 FFI。
      expect(reporter.metadataCalls, hasLength(2));
      expect(reporter.playbackCalls, isEmpty);

      engine.emitDuration(const Duration(seconds: 250));
      await _flush();
      expect(container.read(playerProvider).durationMs, 250000);
      expect(reporter.lastPlayback['durationMs'], 250000);
      expect(reporter.lastPlayback['playing'], isTrue);

      engine.emitPosition(const Duration(seconds: 9));
      await _flush();
      expect(reporter.lastPlayback['positionMs'], 9000);

      engine.emitPlaying(false);
      await _flush();
      expect(reporter.lastPlayback['playing'], isFalse);
    });

    test('completed 切下一首时上报新曲目的元数据', () async {
      final _FakeMediaSessionReporter reporter = _FakeMediaSessionReporter();
      final _FakeDesktopAudioEngine engine = _FakeDesktopAudioEngine();
      final ProviderContainer container =
          containerWith(reporter: reporter, engine: engine);
      final PlayerController controller =
          container.read(playerProvider.notifier);

      controller.playTrack(_trackA);
      await _flush();
      expect(reporter.metadataCalls, hasLength(2));

      // 队列里不止一首，completed 走 next() → 报的是新曲目的元数据。
      engine.emitCompleted(true);
      await _flush();
      expect(container.read(playerProvider).track.id, isNot('unit-a'));
      expect(reporter.lastMetadata['title'],
          container.read(playerProvider).track.title);
      expect(reporter.metadataCalls.length, greaterThan(2));
    });

    test('容器销毁时 dispose 上报器', () {
      final _FakeMediaSessionReporter reporter = _FakeMediaSessionReporter();
      final ProviderContainer container = ProviderContainer(
        overrides: [
          playerProvider.overrideWith(
            () => PlayerController(mediaSessionReporter: reporter),
          ),
        ],
      );
      container.read(playerProvider);
      // 先跑一次上报把上报器解析出来（它是懒创建的）。
      container.read(playerProvider.notifier).playTrack(_trackA);
      expect(reporter.metadataCalls, hasLength(1));
      expect(reporter.disposed, isFalse);
      container.dispose();
      expect(reporter.disposed, isTrue);
    });

    test('未注入上报器（测试环境非桌面运行时）时接线全部静默', () async {
      expect(isDesktopAudioRuntime, isFalse);
      final ProviderContainer container = ProviderContainer(
        overrides: [
          playerProvider.overrideWith(
            () => PlayerController(
              urlFetcher: (ZtTrack track) async =>
                  'https://cdn.example.com/${track.id}.mp3',
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final PlayerController controller =
          container.read(playerProvider.notifier);

      expect(() {
        controller.playTrack(_trackA);
        controller.next();
        controller.previous();
        controller.togglePlay();
        controller.seek(3000);
      }, returnsNormally);
      await _flush();

      final PlayerState state = container.read(playerProvider);
      expect(state.track.id, _trackA.id);
      // 上面最后一次 togglePlay 把播放态翻成了暂停，与是否接入上报器无关。
      expect(state.playing, isFalse);
      expect(state.positionMs, 3000);
    });
  });
}
