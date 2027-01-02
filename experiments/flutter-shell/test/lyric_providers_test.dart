import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/lyric_providers.dart';
import 'package:zt_flutter_exp/src/widgets/lyric_view.dart' show ZtLyricLine, ztDemoLyricLines;

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

/// 只覆写 lyricWithTranslation 的假服务：记录请求 id，响应由 [handler] 决定。
class _FakeLyricService extends MusicService {
  _FakeLyricService() : super(coreRequest: _unusedCoreRequest);

  final List<String> requestedIds = <String>[];

  Future<ServiceResult<ZtLyric>> Function(String id) handler =
      (String id) async => ServiceResult<ZtLyric>.ok(const ZtLyric(lrc: ''));

  @override
  Future<ServiceResult<ZtLyric>> lyricWithTranslation(String id) {
    requestedIds.add(id);
    return handler(id);
  }
}

typedef _Harness = ({ProviderContainer container, _FakeLyricService service});

_Harness _harness({bool available = true}) {
  final _FakeLyricService service = _FakeLyricService();
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      lyricServiceAvailableProvider.overrideWithValue(available),
      musicServiceProvider.overrideWithValue(service),
    ],
  );
  // 挂一个监听保持 provider 存活，并让断言读到最新状态。
  final ProviderSubscription<LyricState> subscription =
      container.listen<LyricState>(lyricProvider, (LyricState? previous, LyricState next) {});
  addTearDown(subscription.close);
  addTearDown(container.dispose);
  return (container: container, service: service);
}

LyricState _stateOf(ProviderContainer container) => container.read(lyricProvider);

LyricController _notifier(ProviderContainer container) => container.read(lyricProvider.notifier);

ZtTrack _track(String id) => ZtTrack(
      id: id,
      title: '测试曲',
      artist: '测试者',
      album: '测试专',
      duration: '3:00',
      coverColors: const <Color>[Color(0xFF123456), Color(0xFF654321)],
      coverLabel: '测',
    );

List<String> _texts(List<ZtLyricLine> lines) =>
    lines.map((ZtLyricLine line) => line.text).toList();

ServiceResult<ZtLyric> _ok(String lrc, {String? tlyric}) =>
    ServiceResult<ZtLyric>.ok(ZtLyric(lrc: lrc, tlyric: tlyric));

void main() {
  group('真实 id 判定', () {
    test('纯数字 id 认作网易云曲目，假 id 不认', () {
      expect(looksLikeNeteaseTrackId('123456789'), isTrue);
      expect(looksLikeNeteaseTrackId(' 123456789 '), isTrue);
      expect(looksLikeNeteaseTrackId('t1'), isFalse);
      expect(looksLikeNeteaseTrackId('liked'), isFalse);
      expect(looksLikeNeteaseTrackId(''), isFalse);
      expect(looksLikeNeteaseTrackId('123456789abc'), isFalse);
    });
  });

  group('LyricController 回退', () {
    test('真核不可用时回退演示歌词且不发请求', () async {
      final harness = _harness(available: false);

      await _notifier(harness.container).loadFor(_track('123456789'));

      final LyricState state = _stateOf(harness.container);
      expect(harness.service.requestedIds, isEmpty);
      expect(state.source, LyricSource.demo);
      expect(state.lines, same(ztDemoLyricLines));
      expect(state.loading, isFalse);
      expect(state.loaded, isTrue);
      expect(state.error, isNull);
    });

    test('演示曲目 id 不发请求，直接演示歌词', () async {
      final harness = _harness();

      await _notifier(harness.container).loadFor(_track('t1'));

      final LyricState state = _stateOf(harness.container);
      expect(harness.service.requestedIds, isEmpty);
      expect(state.trackId, 't1');
      expect(state.source, LyricSource.demo);
      expect(state.lines, same(ztDemoLyricLines));
      expect(state.loaded, isTrue);
    });

    test('请求失败时回退演示歌词并记录 error', () async {
      final harness = _harness();
      harness.service.handler = (String id) async =>
          ServiceResult<ZtLyric>.fail('歌词接口异常', status: 500);

      await _notifier(harness.container).loadById('123456789');

      final LyricState state = _stateOf(harness.container);
      expect(state.source, LyricSource.demo);
      expect(state.lines, same(ztDemoLyricLines));
      expect(state.loaded, isTrue);
      expect(state.error, '歌词接口异常');
    });

    test('服务抛异常同样回退演示歌词', () async {
      final harness = _harness();
      harness.service.handler = (String id) => throw StateError('boom');

      await _notifier(harness.container).loadById('123456789');

      final LyricState state = _stateOf(harness.container);
      expect(state.source, LyricSource.demo);
      expect(state.lines, same(ztDemoLyricLines));
      expect(state.error, contains('boom'));
    });
  });

  group('LyricController 真实歌词', () {
    test('解析 lrc + tlyric 并按来源 netease 落状态', () async {
      final harness = _harness();
      harness.service.handler = (String id) async => _ok(
            '[00:12.00]第一句\n[00:20.00]第二句',
            tlyric: '[00:20.00]second line',
          );

      await _notifier(harness.container).loadById('123456789');

      final LyricState state = _stateOf(harness.container);
      expect(harness.service.requestedIds, <String>['123456789']);
      expect(state.source, LyricSource.netease);
      expect(state.trackId, '123456789');
      expect(state.loading, isFalse);
      expect(state.loaded, isTrue);
      expect(_texts(state.lines), <String>['第一句', '第二句']);
      expect(state.lines[0].translation, isNull);
      expect(state.lines[1].translation, 'second line');
      expect(state.error, isNull);
    });

    test('lrc 为空串（纯音乐）→ 来源 none 且无行', () async {
      final harness = _harness();
      harness.service.handler = (String id) async => _ok('', tlyric: '[00:01.00]');

      await _notifier(harness.container).loadById('123456789');

      final LyricState state = _stateOf(harness.container);
      expect(state.source, LyricSource.none);
      expect(state.lines, isEmpty);
      expect(state.loaded, isTrue);
      expect(state.loading, isFalse);
      expect(state.error, isNull);
    });

    test('有 lrc 但没有时间标签也算无歌词', () async {
      final harness = _harness();
      harness.service.handler = (String id) async => _ok('自由文本，没有时间轴');

      await _notifier(harness.container).loadById('123456789');

      final LyricState state = _stateOf(harness.container);
      expect(state.source, LyricSource.none);
      expect(state.lines, isEmpty);
      expect(state.instrumental, isFalse);
    });

    test('无时间轴且标明纯音乐的 lrc → instrumental 且无行', () async {
      final harness = _harness();
      harness.service.handler = (String id) async => _ok('纯音乐，请欣赏');

      await _notifier(harness.container).loadById('123456789');

      final LyricState state = _stateOf(harness.container);
      expect(state.source, LyricSource.none);
      expect(state.lines, isEmpty);
      expect(state.instrumental, isTrue);
      expect(state.loaded, isTrue);
    });

    test('applyManual 覆盖歌词并标记 manual（来源行显示手动匹配）', () async {
      final harness = _harness();
      harness.service.handler = (String id) async => _ok('[00:05.00]自动句');
      final LyricController controller = _notifier(harness.container);

      await controller.loadById('111');
      expect(_stateOf(harness.container).manual, isFalse);

      controller.applyManual(
        lines: const <ZtLyricLine>[
          ZtLyricLine(time: 3, text: '手动句一'),
          ZtLyricLine(time: 9, text: '手动句二'),
        ],
        source: LyricSource.netease,
      );

      final LyricState manual = _stateOf(harness.container);
      expect(manual.trackId, '111');
      expect(manual.manual, isTrue);
      expect(manual.source, LyricSource.netease);
      expect(manual.loaded, isTrue);
      expect(manual.loading, isFalse);
      expect(_texts(manual.lines), <String>['手动句一', '手动句二']);

      // 切走再切回：缓存保留 manual 标记，重新请求不会抹掉。
      harness.service.handler = (String id) async => _ok('[00:05.00]$id');
      await controller.loadById('222');
      await controller.loadById('111');
      final LyricState restored = _stateOf(harness.container);
      expect(restored.manual, isTrue);
      expect(_texts(restored.lines), <String>['手动句一', '手动句二']);
    });

    test('真核不可用时未加载过，applyManual 也能按传入曲目写入并标记 manual', () async {
      final harness = _harness(available: false);
      final LyricController controller = _notifier(harness.container);

      controller.applyManual(
        lines: ztDemoLyricLines,
        trackId: 't1',
        source: LyricSource.demo,
      );

      final LyricState state = _stateOf(harness.container);
      expect(state.trackId, 't1');
      expect(state.manual, isTrue);
      expect(state.lines, same(ztDemoLyricLines));
      expect(harness.service.requestedIds, isEmpty);
    });

    test('请求期间处于 loading 态', () async {
      final harness = _harness();
      final Completer<ServiceResult<ZtLyric>> completer =
          Completer<ServiceResult<ZtLyric>>();
      harness.service.handler = (String id) => completer.future;

      final Future<void> loading = _notifier(harness.container).loadById('123456789');
      await Future<void>.delayed(Duration.zero);

      final LyricState pending = _stateOf(harness.container);
      expect(pending.trackId, '123456789');
      expect(pending.loading, isTrue);
      expect(pending.loaded, isFalse);
      expect(pending.lines, isEmpty);

      completer.complete(_ok('[00:05.00]到了'));
      await loading;
      expect(_stateOf(harness.container).source, LyricSource.netease);
    });
  });

  group('LyricController 复用与竞态', () {
    test('同一曲目重复加载跳过，force 会重发', () async {
      final harness = _harness();
      harness.service.handler = (String id) async => _ok('[00:05.00]$id');
      final LyricController controller = _notifier(harness.container);

      await controller.loadById('111');
      await controller.loadById('111');
      expect(harness.service.requestedIds, <String>['111']);

      await controller.loadById('111', force: true);
      expect(harness.service.requestedIds, <String>['111', '111']);
    });

    test('force 重载期间保留已显示的歌词行', () async {
      final harness = _harness();
      final Completer<ServiceResult<ZtLyric>> second = Completer<ServiceResult<ZtLyric>>();
      int calls = 0;
      harness.service.handler = (String id) {
        calls++;
        return calls == 1
            ? Future<ServiceResult<ZtLyric>>.value(_ok('[00:05.00]旧句子'))
            : second.future;
      };
      final LyricController controller = _notifier(harness.container);

      await controller.loadById('111');
      expect(_texts(_stateOf(harness.container).lines), <String>['旧句子']);

      final Future<void> reloading = controller.retry();
      await Future<void>.delayed(Duration.zero);

      final LyricState pending = _stateOf(harness.container);
      expect(pending.loading, isTrue);
      expect(pending.loaded, isFalse);
      expect(_texts(pending.lines), <String>['旧句子']);

      second.complete(_ok('[00:06.00]新句子'));
      await reloading;

      final LyricState done = _stateOf(harness.container);
      expect(_texts(done.lines), <String>['新句子']);
      expect(done.loading, isFalse);
      expect(done.loaded, isTrue);
    });

    test('retry 忽略 loaded 与缓存重新请求', () async {
      final harness = _harness();
      harness.service.handler = (String id) async => _ok('[00:05.00]$id');
      final LyricController controller = _notifier(harness.container);

      await controller.loadById('111');
      await controller.retry();

      expect(harness.service.requestedIds, <String>['111', '111']);
      expect(_stateOf(harness.container).source, LyricSource.netease);
    });

    test('未加载过时 retry 不发请求', () async {
      final harness = _harness();

      await _notifier(harness.container).retry();

      expect(harness.service.requestedIds, isEmpty);
      expect(_stateOf(harness.container).trackId, isNull);
    });

    test('切到别的曲目后，旧请求的结果被丢弃', () async {
      final harness = _harness();
      final Completer<ServiceResult<ZtLyric>> stale = Completer<ServiceResult<ZtLyric>>();
      harness.service.handler = (String id) => id == '111'
          ? stale.future
          : Future<ServiceResult<ZtLyric>>.value(_ok('[00:05.00]$id'));
      final LyricController controller = _notifier(harness.container);

      final Future<void> first = controller.loadById('111');
      await controller.loadById('222');

      expect(_stateOf(harness.container).trackId, '222');
      expect(_texts(_stateOf(harness.container).lines), <String>['222']);

      stale.complete(_ok('[00:01.00]旧曲歌词'));
      await first;

      final LyricState state = _stateOf(harness.container);
      expect(state.trackId, '222');
      expect(_texts(state.lines), <String>['222']);
    });

    test('切走的曲目走缓存，不再发请求', () async {
      final harness = _harness();
      harness.service.handler = (String id) async => _ok('[00:05.00]$id');
      final LyricController controller = _notifier(harness.container);

      await controller.loadById('111');
      await controller.loadById('222');
      await controller.loadById('111');

      expect(harness.service.requestedIds, <String>['111', '222']);
      final LyricState state = _stateOf(harness.container);
      expect(state.trackId, '111');
      expect(state.source, LyricSource.netease);
      expect(_texts(state.lines), <String>['111']);
    });

    test('clear 清空状态与缓存，并作废在途请求', () async {
      final harness = _harness();
      final Completer<ServiceResult<ZtLyric>> inflight = Completer<ServiceResult<ZtLyric>>();
      harness.service.handler = (String id) => inflight.future;
      final LyricController controller = _notifier(harness.container);

      final Future<void> loading = controller.loadById('111');
      controller.clear();
      expect(_stateOf(harness.container).trackId, isNull);

      inflight.complete(_ok('[00:01.00]不该回来'));
      await loading;

      final LyricState cleared = _stateOf(harness.container);
      expect(cleared.trackId, isNull);
      expect(cleared.lines, isEmpty);
      expect(cleared.source, LyricSource.none);

      // 缓存也清了：再次加载会重新发请求。
      harness.service.handler = (String id) async => _ok('[00:02.00]新数据');
      await controller.loadById('111');
      expect(harness.service.requestedIds, <String>['111', '111']);
      expect(_texts(_stateOf(harness.container).lines), <String>['新数据']);
    });

    test('空 id 直接落空状态', () async {
      final harness = _harness();

      await _notifier(harness.container).loadById('   ');

      expect(harness.service.requestedIds, isEmpty);
      expect(_stateOf(harness.container).trackId, isNull);
      expect(_stateOf(harness.container).source, LyricSource.none);
    });
  });
}
