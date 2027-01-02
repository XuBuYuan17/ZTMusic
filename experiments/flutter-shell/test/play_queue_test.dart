import 'dart:async' show Completer, StreamController;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/player/desktop_audio_engine.dart';
import 'package:zt_flutter_exp/src/player/media_session_reporter.dart';
import 'package:zt_flutter_exp/src/player/playback_url_fetcher.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';

const ZtTrack _trackA = ZtTrack(
  id: 'q-a',
  title: '甲',
  artist: '歌手甲',
  album: '整队列',
  duration: '3:00',
  coverColors: [Color(0xFF101010), Color(0xFF202020)],
  coverLabel: 'A',
);

const ZtTrack _trackB = ZtTrack(
  id: 'q-b',
  title: '乙',
  artist: '歌手乙',
  album: '整队列',
  duration: '4:20',
  coverColors: [Color(0xFF303030), Color(0xFF404040)],
  coverLabel: 'B',
);

const ZtTrack _trackC = ZtTrack(
  id: 'q-c',
  title: '丙',
  artist: '歌手丙',
  album: '整队列',
  duration: '5:30',
  coverColors: [Color(0xFF505050), Color(0xFF606060)],
  coverLabel: 'C',
);

/// 用来验证 playTrack「未命中则追加」的新曲，不在任何测试队列里。
const ZtTrack _trackD = ZtTrack(
  id: 'q-d',
  title: '丁',
  artist: '歌手丁',
  album: '整队列',
  duration: '1:45',
  coverColors: [Color(0xFF707070), Color(0xFF808080)],
  coverLabel: 'D',
);

List<ZtTrack> _abc() => <ZtTrack>[_trackA, _trackB, _trackC];

List<String> _ids(PlayerState state) =>
    state.queue.map((ZtTrack t) => t.id).toList(growable: false);

class _FakeEngine implements DesktopAudioEngine {
  final StreamController<Duration> _position =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _duration =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _playing = StreamController<bool>.broadcast();
  final StreamController<bool> _completed = StreamController<bool>.broadcast();

  final List<String> openedUrls = <String>[];
  final List<bool> openedPlay = <bool>[];

  @override
  bool get available => true;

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
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume0to1) async {}

  @override
  Future<void> dispose() async {
    await _position.close();
    await _duration.close();
    await _playing.close();
    await _completed.close();
  }

  void emitDuration(Duration value) => _duration.add(value);
}

class _FakeReporter implements MediaSessionReporter {
  final List<String> metadataTitles = <String>[];
  final List<int> metadataDurationMs = <int>[];
  int playbackCalls = 0;
  int resetCalls = 0;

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
    metadataTitles.add(title);
    metadataDurationMs.add(durationMs);
  }

  @override
  void updatePlayback({
    required bool playing,
    required int positionMs,
    required int durationMs,
  }) {
    playbackCalls++;
  }

  @override
  void reset() => resetCalls++;

  @override
  void dispose() {}
}

Future<void> _flush() async {
  for (int i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ProviderContainer _container({
  DesktopAudioEngine? engine,
  MediaSessionReporter? reporter,
  TrackUrlFetcher? urlFetcher,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: [
      playerProvider.overrideWith(
        () => PlayerController(
          desktopEngine: engine,
          mediaSessionReporter: reporter,
          urlFetcher: urlFetcher,
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('playQueue 状态机', () {
    test('整张列表入列并从 startIndex 起播', () {
      final container = _container();
      final controller = container.read(playerProvider.notifier);

      controller.playQueue(_abc(), startIndex: 1);

      final PlayerState state = container.read(playerProvider);
      expect(_ids(state), <String>['q-a', 'q-b', 'q-c']);
      expect(state.index, 1);
      expect(state.track.id, 'q-b');
      expect(state.playing, isTrue);
      expect(state.positionMs, 0);
      expect(state.durationMs, 0);
      expect(state.nativeConnected, isFalse);
      expect(state.buffering, isFalse);
    });

    test('默认从第一首起播', () {
      final container = _container();
      final controller = container.read(playerProvider.notifier);

      controller.playQueue(_abc());

      final PlayerState state = container.read(playerProvider);
      expect(state.index, 0);
      expect(state.track.id, 'q-a');
      expect(state.playing, isTrue);
    });

    test('空列表 no-op：队列、播放态、进度全部不变', () {
      final container = _container();
      final controller = container.read(playerProvider.notifier);

      controller.playQueue(_abc(), startIndex: 2);
      controller.seek(4321);
      final PlayerState before = container.read(playerProvider);

      controller.playQueue(const <ZtTrack>[]);

      final PlayerState after = container.read(playerProvider);
      expect(after.index, before.index);
      expect(after.track.id, before.track.id);
      expect(after.playing, before.playing);
      expect(after.positionMs, 4321);
      expect(_ids(after), _ids(before));
    });

    test('startIndex 越界夹取到队列两端', () {
      final overflow = _container();
      overflow
          .read(playerProvider.notifier)
          .playQueue(_abc(), startIndex: 99);
      expect(overflow.read(playerProvider).track.id, 'q-c');
      expect(overflow.read(playerProvider).index, 2);

      final underflow = _container();
      underflow
          .read(playerProvider.notifier)
          .playQueue(_abc(), startIndex: -5);
      expect(underflow.read(playerProvider).track.id, 'q-a');
      expect(underflow.read(playerProvider).index, 0);
    });

    test('next/previous 沿用新队列并循环', () {
      final container = _container();
      final controller = container.read(playerProvider.notifier);

      controller.playQueue(_abc());

      controller.next();
      expect(container.read(playerProvider).track.id, 'q-b');
      controller.next();
      expect(container.read(playerProvider).track.id, 'q-c');
      controller.next();
      expect(container.read(playerProvider).track.id, 'q-a');
      controller.previous();
      expect(container.read(playerProvider).track.id, 'q-c');
      expect(_ids(container.read(playerProvider)),
          <String>['q-a', 'q-b', 'q-c']);
    });

    test('入参列表被拷贝，调用方后续增删不影响队列', () {
      final container = _container();
      final List<ZtTrack> mutable = _abc();

      container.read(playerProvider.notifier).playQueue(mutable);
      mutable.add(_trackD);
      mutable.removeAt(0);

      expect(_ids(container.read(playerProvider)),
          <String>['q-a', 'q-b', 'q-c']);
    });

    test('保留音量，清零进度', () {
      final container = _container();
      final controller = container.read(playerProvider.notifier);

      controller.setVolume(0.3);
      controller.seek(9000);
      controller.playQueue(_abc());

      final PlayerState state = container.read(playerProvider);
      expect(state.volume, closeTo(0.3, 1e-9));
      expect(state.positionMs, 0);
    });

    test('playTrack 不回归：命中现队列只跳位、未命中追加队尾', () {
      final container = _container();
      final controller = container.read(playerProvider.notifier);

      controller.playQueue(_abc());

      // 命中：保留整队列，只把游标挪过去。
      controller.playTrack(_trackC);
      final PlayerState jumped = container.read(playerProvider);
      expect(jumped.index, 2);
      expect(jumped.track.id, 'q-c');
      expect(_ids(jumped), <String>['q-a', 'q-b', 'q-c']);

      // 未命中：追加到队尾并起播，原队列不丢。
      controller.playTrack(_trackD);
      final PlayerState appended = container.read(playerProvider);
      expect(appended.index, 3);
      expect(appended.track.id, 'q-d');
      expect(
        _ids(appended),
        <String>['q-a', 'q-b', 'q-c', 'q-d'],
      );
    });
  });

  group('队列编辑与桌面引擎保持一致', () {
    test('移除当前曲目接着播下一首；撤销只恢复该行，不切走正在播放的曲目', () async {
      final engine = _FakeEngine();
      final container = _container(
        engine: engine,
        urlFetcher: (ZtTrack t) async => 'https://cdn.test/${t.id}.mp3',
      );
      final controller = container.read(playerProvider.notifier);
      controller.playQueue(_abc(), startIndex: 1);
      await _flush();

      expect(controller.removeQueueItem(1), isTrue);
      await _flush();
      expect(container.read(playerProvider).track.id, 'q-c');
      expect(container.read(playerProvider).playing, isTrue);
      expect(engine.openedUrls.last, 'https://cdn.test/q-c.mp3');
      final int opened = engine.openedUrls.length;

      controller.insertQueueItem(1, _trackB);
      await _flush();
      final state = container.read(playerProvider);
      expect(_ids(state), <String>['q-a', 'q-b', 'q-c']);
      expect(state.track.id, 'q-c');
      expect(engine.openedUrls.length, opened);
    });

    test('清空队列会作废在途取链，旧曲目不会再被打开', () async {
      final engine = _FakeEngine();
      final Completer<String?> pending = Completer<String?>();
      final container = _container(
        engine: engine,
        urlFetcher: (ZtTrack t) => pending.future,
      );
      final controller = container.read(playerProvider.notifier);
      controller.playQueue(_abc());
      await _flush();
      controller.clearQueue();
      pending.complete('https://cdn.test/late.mp3');
      await _flush();

      expect(engine.openedUrls, isEmpty);
      expect(container.read(playerProvider).queue, isEmpty);
    });
  });

  group('playQueue 引擎与媒体会话接线', () {
    test('只取起播曲目的直链交给桌面引擎', () async {
      final engine = _FakeEngine();
      final List<String> fetched = <String>[];
      final container = _container(
        engine: engine,
        urlFetcher: (ZtTrack track) async {
          fetched.add(track.id);
          return 'https://cdn.example.com/${track.id}.mp3';
        },
      );

      container
          .read(playerProvider.notifier)
          .playQueue(_abc(), startIndex: 1);

      // 状态先同步更新，不等直链。
      expect(container.read(playerProvider).track.id, 'q-b');
      expect(container.read(playerProvider).nativeConnected, isFalse);

      await _flush();

      expect(fetched, <String>['q-b']);
      expect(engine.openedUrls, <String>['https://cdn.example.com/q-b.mp3']);
      expect(engine.openedPlay, <bool>[true]);
      expect(container.read(playerProvider).nativeConnected, isTrue);
    });

    test('空列表不碰引擎、不上报媒体会话', () async {
      final engine = _FakeEngine();
      final reporter = _FakeReporter();
      final List<String> fetched = <String>[];
      final container = _container(
        engine: engine,
        reporter: reporter,
        urlFetcher: (ZtTrack track) async {
          fetched.add(track.id);
          return 'https://cdn.example.com/${track.id}.mp3';
        },
      );

      container.read(playerProvider.notifier).playQueue(const <ZtTrack>[]);
      await _flush();

      expect(fetched, isEmpty);
      expect(engine.openedUrls, isEmpty);
      expect(reporter.metadataTitles, isEmpty);
      expect(reporter.resetCalls, 0);
    });

    test('新队列重建时清零引擎回报的时长', () async {
      final engine = _FakeEngine();
      final container = _container(
        engine: engine,
        urlFetcher: (ZtTrack track) async =>
            'https://cdn.example.com/${track.id}.mp3',
      );
      final controller = container.read(playerProvider.notifier);

      controller.playQueue(_abc());
      await _flush();
      engine.emitDuration(const Duration(seconds: 250));
      await _flush();
      expect(container.read(playerProvider).durationMs, 250000);

      controller.playQueue(<ZtTrack>[_trackC]);
      final PlayerState state = container.read(playerProvider);
      expect(state.durationMs, 0);
      expect(state.positionMs, 0);
      expect(state.nativeConnected, isFalse);
      expect(_ids(state), <String>['q-c']);
    });

    test('媒体会话元数据跟上起播曲目（时长回退曲目自带）', () {
      final reporter = _FakeReporter();
      final container = _container(reporter: reporter);

      container
          .read(playerProvider.notifier)
          .playQueue(_abc(), startIndex: 2);

      expect(reporter.metadataTitles, <String>['丙']);
      // 引擎还没回报时长，退回解析 `5:30` = 330000ms。
      expect(reporter.metadataDurationMs, <int>[330000]);
      expect(reporter.resetCalls, 0);
      // 整队列起播只报元数据，播放态由 updateMetadata 自己带上，不另发一次。
      expect(reporter.playbackCalls, 0);
    });
  });
}
