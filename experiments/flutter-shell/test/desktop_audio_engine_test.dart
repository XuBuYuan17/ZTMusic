import 'dart:async' show Completer, StreamController;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/player/desktop_audio_engine.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';

const ZtTrack _trackA = ZtTrack(
  id: 't-a',
  title: '夜航',
  artist: '林间信',
  album: '潮声',
  duration: '3:42',
  coverColors: [Color(0xFF111111), Color(0xFF222222)],
  coverLabel: 'A',
);

const ZtTrack _trackB = ZtTrack(
  id: 't-b',
  title: '白昼',
  artist: '海岸线',
  album: '潮声',
  duration: '10:05',
  coverColors: [Color(0xFF333333), Color(0xFF444444)],
  coverLabel: 'B',
);

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

class _FakeMusicService extends MusicService {
  _FakeMusicService(this.onSongUrl) : super(coreRequest: _unusedCoreRequest);

  final Future<ServiceResult<String>> Function(String id, String level)
      onSongUrl;
  final List<String> ids = <String>[];
  final List<String> levels = <String>[];

  @override
  Future<ServiceResult<String>> songUrl(String id, {String level = 'standard'}) {
    ids.add(id);
    levels.add(level);
    return onSongUrl(id, level);
  }
}

class _FakeDesktopAudioEngine implements DesktopAudioEngine {
  final StreamController<Duration> _position =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _duration =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _playing =
      StreamController<bool>.broadcast();
  final StreamController<bool> _completed =
      StreamController<bool>.broadcast();

  final List<String> openedUrls = <String>[];
  final List<bool> openedPlay = <bool>[];
  final List<Duration> seeks = <Duration>[];
  final List<double> volumes = <double>[];
  int playCalls = 0;
  int pauseCalls = 0;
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
    openedPlay.add(play);
  }

  @override
  Future<void> play() async {
    playCalls++;
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
  }

  @override
  Future<void> setVolume(double volume0to1) async {
    volumes.add(volume0to1);
  }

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

Future<void> _flush() async {
  for (int i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ProviderContainer _container({
  required _FakeDesktopAudioEngine engine,
  required _FakeMusicService service,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: [
      playerProvider.overrideWith(
        () => PlayerController(desktopEngine: engine),
      ),
      musicServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

_FakeMusicService _okService() => _FakeMusicService(
      (String id, String level) async =>
          ServiceResult<String>.ok('https://cdn.example.com/$id.mp3'),
    );

void main() {
  group('纯函数换算', () {
    test('volumeToMediaKit：0..1 映射到 0..100 并夹取', () {
      expect(volumeToMediaKit(0), 0);
      expect(volumeToMediaKit(0.8), 80);
      expect(volumeToMediaKit(1), 100);
      expect(volumeToMediaKit(0.125), 13);
      expect(volumeToMediaKit(1.5), 100);
      expect(volumeToMediaKit(-0.2), 0);
      expect(volumeToMediaKit(double.nan), 0);
    });

    test('msToDuration / durationToMs 往返与负数归零', () {
      expect(msToDuration(1234), const Duration(milliseconds: 1234));
      expect(msToDuration(0), Duration.zero);
      expect(msToDuration(-50), Duration.zero);
      expect(durationToMs(const Duration(milliseconds: 222000)), 222000);
      expect(durationToMs(Duration.zero), 0);
      expect(durationToMs(const Duration(milliseconds: -10)), 0);
    });

    test('测试进程禁用了桌面真实引擎', () {
      expect(isDesktopAudioRuntime, isFalse);
    });
  });

  group('PlayerController 桌面引擎接线', () {
    test('playTrack 同步更新状态，异步取直链并 open(play: true)', () async {
      final engine = _FakeDesktopAudioEngine();
      final service = _okService();
      final container = _container(engine: engine, service: service);
      final controller = container.read(playerProvider.notifier);

      controller.playTrack(_trackA);
      // 状态先同步更新，不等待取直链。
      expect(container.read(playerProvider).playing, isTrue);
      expect(container.read(playerProvider).track.id, 't-a');

      await _flush();

      expect(service.ids, ['t-a']);
      expect(service.levels, ['standard']);
      expect(engine.openedUrls, ['https://cdn.example.com/t-a.mp3']);
      expect(engine.openedPlay, [true]);
      expect(engine.volumes, contains(0.8));
      expect(container.read(playerProvider).nativeConnected, isTrue);
    });

    test('togglePlay 在已打开媒体时调用 play/pause', () async {
      final engine = _FakeDesktopAudioEngine();
      final container = _container(engine: engine, service: _okService());
      final controller = container.read(playerProvider.notifier);

      controller.playTrack(_trackA);
      await _flush();
      expect(engine.openedUrls, hasLength(1));

      controller.togglePlay();
      await _flush();
      expect(container.read(playerProvider).playing, isFalse);
      expect(engine.pauseCalls, 1);
      expect(engine.playCalls, 0);

      controller.togglePlay();
      await _flush();
      expect(container.read(playerProvider).playing, isTrue);
      expect(engine.playCalls, 1);
    });

    test('next 以当前播放态打开下一首直链；暂停时 play: false', () async {
      final engine = _FakeDesktopAudioEngine();
      final service = _okService();
      final container = _container(engine: engine, service: service);
      final controller = container.read(playerProvider.notifier);

      controller.playTrack(_trackA);
      await _flush();
      controller.togglePlay();
      await _flush();

      final queueBefore = container.read(playerProvider).queue;
      final indexBefore = container.read(playerProvider).index;
      controller.next();
      expect(
        container.read(playerProvider).index,
        (indexBefore + 1) % queueBefore.length,
      );
      await _flush();

      final expectedNextId =
          queueBefore[(indexBefore + 1) % queueBefore.length].id;
      expect(engine.openedUrls.last, 'https://cdn.example.com/$expectedNextId.mp3');
      expect(engine.openedPlay.last, isFalse);
      expect(container.read(playerProvider).positionMs, 0);
      expect(container.read(playerProvider).durationMs, 0);
    });

    test('seek 更新状态并调用 engine.seek', () async {
      final engine = _FakeDesktopAudioEngine();
      final container = _container(engine: engine, service: _okService());
      final controller = container.read(playerProvider.notifier);

      controller.seek(1234);
      await _flush();

      expect(container.read(playerProvider).positionMs, 1234);
      expect(engine.seeks, [const Duration(milliseconds: 1234)]);

      controller.seek(-5);
      await _flush();
      expect(container.read(playerProvider).positionMs, 0);
      expect(engine.seeks.last, Duration.zero);
    });

    test('引擎流回写 positionMs/durationMs/playing', () async {
      final engine = _FakeDesktopAudioEngine();
      final container = _container(engine: engine, service: _okService());
      final controller = container.read(playerProvider.notifier);

      controller.playTrack(_trackB);
      await _flush();
      expect(container.read(playerProvider).nativeConnected, isTrue);

      engine.emitPosition(const Duration(seconds: 5));
      engine.emitDuration(const Duration(seconds: 120));
      await _flush();
      expect(container.read(playerProvider).positionMs, 5000);
      expect(container.read(playerProvider).durationMs, 120000);

      engine.emitDuration(Duration.zero);
      await _flush();
      expect(container.read(playerProvider).durationMs, 120000);

      engine.emitPlaying(false);
      await _flush();
      expect(container.read(playerProvider).playing, isFalse);

      engine.emitPlaying(true);
      await _flush();
      expect(container.read(playerProvider).playing, isTrue);
    });

    test('completedStream 为 true 时切下一首并打开新直链', () async {
      final engine = _FakeDesktopAudioEngine();
      final service = _okService();
      final container = _container(engine: engine, service: service);
      final controller = container.read(playerProvider.notifier);

      controller.playTrack(_trackB);
      await _flush();
      final appendedIndex = container.read(playerProvider).index;
      expect(container.read(playerProvider).track.id, 't-b');

      engine.emitCompleted(true);
      await _flush();

      final state = container.read(playerProvider);
      expect(state.index, (appendedIndex + 1) % state.queue.length);
      expect(engine.openedUrls, hasLength(2));
      expect(
        engine.openedUrls.last,
        'https://cdn.example.com/${state.track.id}.mp3',
      );
      expect(engine.openedPlay.last, isTrue);
    });

    test('取不到直链时不调用 open、不抛异常、保留状态机', () async {
      final engine = _FakeDesktopAudioEngine();
      final failing = _FakeMusicService(
        (String id, String level) async =>
            const ServiceResult<String>.fail('未登录'),
      );
      final container = _container(engine: engine, service: failing);
      final controller = container.read(playerProvider.notifier);

      controller.playTrack(_trackA);
      await _flush();

      expect(engine.openedUrls, isEmpty);
      expect(engine.volumes, isEmpty);
      final state = container.read(playerProvider);
      expect(state.track.id, 't-a');
      expect(state.playing, isTrue);
      expect(state.nativeConnected, isFalse);
    });

    test('取直链抛异常时同样不调用 open', () async {
      final engine = _FakeDesktopAudioEngine();
      final throwing = _FakeMusicService(
        (String id, String level) => throw StateError('boom'),
      );
      final container = _container(engine: engine, service: throwing);
      final controller = container.read(playerProvider.notifier);

      controller.next();
      await _flush();

      expect(engine.openedUrls, isEmpty);
      expect(container.read(playerProvider).nativeConnected, isFalse);
    });

    test('加载中再次切歌：旧直链结果按序号丢弃', () async {
      final engine = _FakeDesktopAudioEngine();
      final Completer<ServiceResult<String>> slowA =
          Completer<ServiceResult<String>>();
      final service = _FakeMusicService((String id, String level) {
        if (id == 't-a') return slowA.future;
        return Future<ServiceResult<String>>.value(
          ServiceResult<String>.ok('https://cdn.example.com/$id.mp3'),
        );
      });
      final container = _container(engine: engine, service: service);
      final controller = container.read(playerProvider.notifier);

      controller.playTrack(_trackA);
      controller.next();
      await _flush();

      expect(engine.openedUrls, hasLength(1));
      expect(engine.openedUrls.single, isNot('https://cdn.example.com/t-a.mp3'));

      slowA.complete(const ServiceResult<String>.ok('https://cdn.example.com/t-a.mp3'));
      await _flush();

      expect(engine.openedUrls, hasLength(1));
      expect(engine.openedUrls.single, isNot('https://cdn.example.com/t-a.mp3'));
    });

    test('setVolume/adjustVolume/toggleMute 同步到引擎', () async {
      final engine = _FakeDesktopAudioEngine();
      final container = _container(engine: engine, service: _okService());
      final controller = container.read(playerProvider.notifier);

      controller.setVolume(0.35);
      await _flush();
      expect(container.read(playerProvider).volume, 0.35);
      expect(engine.volumes.last, 0.35);

      controller.adjustVolume(0.1);
      await _flush();
      expect(container.read(playerProvider).volume, closeTo(0.45, 1e-9));
      expect(engine.volumes.last, closeTo(0.45, 1e-9));

      controller.toggleMute();
      await _flush();
      expect(container.read(playerProvider).volume, 0);
      expect(engine.volumes.last, 0);

      controller.toggleMute();
      await _flush();
      expect(container.read(playerProvider).volume, closeTo(0.45, 1e-9));
      expect(engine.volumes.last, closeTo(0.45, 1e-9));
    });

    test('dispose 后取消订阅并释放引擎，后续流事件被忽略', () async {
      final engine = _FakeDesktopAudioEngine();
      final container = ProviderContainer(
        overrides: [
          playerProvider.overrideWith(
            () => PlayerController(desktopEngine: engine),
          ),
          musicServiceProvider.overrideWithValue(_okService()),
        ],
      );
      final controller = container.read(playerProvider.notifier);
      controller.playTrack(_trackA);
      await _flush();
      expect(engine.openedUrls, hasLength(1));

      container.dispose();
      await _flush();
      expect(engine.disposed, isTrue);
    });
  });
}
