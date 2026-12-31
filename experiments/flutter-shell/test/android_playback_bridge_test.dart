import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/player/android_playback_bridge.dart';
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

const ZtTrack _trackZero = ZtTrack(
  id: 't-zero',
  title: '静默',
  artist: '无',
  album: '无',
  duration: '0',
  coverColors: [Color(0xFF555555), Color(0xFF666666)],
  coverLabel: '0',
);

void main() {
  group('parseDurationMs', () {
    test('0 解析为 0 毫秒', () {
      expect(parseDurationMs('0'), 0);
      expect(parseDurationMs('0:00'), 0);
    });

    test('m:ss 解析', () {
      expect(parseDurationMs('3:42'), 222000);
      expect(parseDurationMs('10:05'), 605000);
      expect(parseDurationMs('0:07'), 7000);
    });

    test('h:mm:ss 与非法输入', () {
      expect(parseDurationMs('1:02:03'), 3723000);
      expect(parseDurationMs(''), 0);
      expect(parseDurationMs('abc'), 0);
      expect(parseDurationMs('3:xx'), 0);
    });
  });

  group('toPlaybackItem', () {
    test('字段映射与时长转换', () {
      final item = toPlaybackItem(_trackB);
      expect(item.id, 't-b');
      expect(item.title, '白昼');
      expect(item.artist, '海岸线');
      expect(item.album, '潮声');
      expect(item.coverUrl, '');
      expect(item.url, '');
      expect(item.durationMs, 605000);
    });

    test('时长为 0 的曲目', () {
      expect(toPlaybackItem(_trackZero).durationMs, 0);
    });
  });

  group('applyNativeState', () {
    PlayerState base({bool playing = false, int positionMs = 0}) => PlayerState(
          queue: const [_trackA, _trackB],
          index: 0,
          playing: playing,
          volume: 0.8,
          positionMs: positionMs,
          durationMs: 222000,
        );

    test('合并 playing/index/position/duration/volume/连接与缓冲', () {
      final next = applyNativeState(
        base(),
        <String, dynamic>{
          'connected': true,
          'playing': true,
          'positionMs': 42000,
          'durationMs': 605000,
          'index': 1,
          'trackId': 't-b',
          'volume': 0.5,
          'buffering': true,
        },
      );
      expect(next.index, 1);
      expect(next.track.id, 't-b');
      expect(next.playing, isTrue);
      expect(next.positionMs, 42000);
      expect(next.durationMs, 605000);
      expect(next.volume, 0.5);
      expect(next.nativeConnected, isTrue);
      expect(next.buffering, isTrue);
    });

    test('trackId 优先于事件 index', () {
      final next = applyNativeState(
        base(),
        <String, dynamic>{
          'index': 1,
          'trackId': 't-a',
          'playing': false,
        },
      );
      expect(next.index, 0);
      expect(next.track.id, 't-a');
    });

    test('未知 trackId 保留原 index/position/duration，只合并播放与音量', () {
      final original = base(playing: false, positionMs: 1500);
      final next = applyNativeState(
        original,
        <String, dynamic>{
          'connected': true,
          'playing': true,
          'positionMs': 99999,
          'durationMs': 123456,
          'index': 1,
          'trackId': 'unknown-track',
          'volume': 0.3,
        },
      );
      expect(next.index, original.index);
      expect(next.positionMs, original.positionMs);
      expect(next.durationMs, original.durationMs);
      expect(next.playing, isTrue);
      expect(next.volume, 0.3);
      expect(next.nativeConnected, isTrue);
    });

    test('无 trackId 时按事件 index 切换，越界保留原值', () {
      final valid = applyNativeState(
        base(),
        <String, dynamic>{'index': 1, 'positionMs': 1000},
      );
      expect(valid.index, 1);

      final outOfRange = applyNativeState(
        base(positionMs: 2000),
        <String, dynamic>{'index': 9, 'positionMs': 5000},
      );
      expect(outOfRange.index, 0);
      expect(outOfRange.positionMs, 5000);
    });

    test('事件缺失字段与 durationMs=0 保留原值，音量夹到 0..1', () {
      final next = applyNativeState(
        base(playing: true, positionMs: 3000),
        <String, dynamic>{
          'positionMs': 3500,
          'durationMs': 0,
          'volume': 1.7,
        },
      );
      expect(next.playing, isTrue);
      expect(next.index, 0);
      expect(next.positionMs, 3500);
      expect(next.durationMs, 222000);
      expect(next.volume, 1.0);
      expect(next.nativeConnected, isFalse);
      expect(next.buffering, isFalse);
    });
  });

  group('AndroidPlaybackBridge（非 Android 降级）', () {
    test('测试进程非 Android，所有命令为 no-op 且不抛异常', () async {
      final bridge = AndroidPlaybackBridge();
      expect(bridge.enabled, isFalse);

      await bridge.prepareQueue(const [_trackA, _trackB], 1);
      await bridge.play();
      await bridge.pause();
      await bridge.seek(1000);
      await bridge.next();
      await bridge.previous();
      await bridge.stop();
      expect(await bridge.states.toList(), isEmpty);
    });

    test('PlayerController 在非 Android 下保持同步状态机行为', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final controller = container.read(playerProvider.notifier);

      expect(container.read(playerProvider).playing, isFalse);
      controller.togglePlay();
      expect(container.read(playerProvider).playing, isTrue);

      final startIndex = container.read(playerProvider).index;
      controller.next();
      expect(container.read(playerProvider).index, (startIndex + 1) % container.read(playerProvider).queue.length);
      controller.previous();
      expect(container.read(playerProvider).index, startIndex);

      controller.playTrack(_trackB);
      final afterPlay = container.read(playerProvider);
      expect(afterPlay.playing, isTrue);
      expect(afterPlay.track.id, _trackB.id);

      controller.seek(1234);
      expect(container.read(playerProvider).positionMs, 1234);

      controller.togglePlay();
      expect(container.read(playerProvider).playing, isFalse);
    });
  });
}
