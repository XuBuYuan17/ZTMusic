import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/search_providers.dart';

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

/// 按顺序回灌响应体的假核心传输层（供 MusicService.searchHot 解析测试）。
MusicService _serviceReturning(Map<String, dynamic> payload) {
  return MusicService(
    coreRequest: (Map<String, dynamic> request) => <String, dynamic>{
      'ok': true,
      'status': 200,
      'body': jsonEncode(payload),
      'cookie': null,
      'error': null,
    },
  );
}

class _FakeHotService extends MusicService {
  _FakeHotService(this.handler) : super(coreRequest: _unusedCoreRequest);

  Future<ServiceResult<List<ZtHotSearch>>> Function() handler;
  int calls = 0;

  @override
  Future<ServiceResult<List<ZtHotSearch>>> searchHot() {
    calls++;
    return handler();
  }
}

/// 可记录写回的可持久 store（控制器层测试注入用）。
class _RecordingStore implements SearchHistoryStore {
  _RecordingStore({List<String>? initial, this.throwOnRead = false})
      : _items = List<String>.of(initial ?? const <String>[]);

  final List<String> _items;
  final bool throwOnRead;
  final List<List<String>> writes = <List<String>>[];

  @override
  bool get persistent => true;

  @override
  Future<List<String>> read() async {
    if (throwOnRead) throw StateError('db down');
    return List<String>.of(_items);
  }

  @override
  Future<void> write(List<String> items) async {
    writes.add(List<String>.of(items));
  }
}

/// 只覆写 playlistDetail 的假服务（热歌榜控制器测试用）。
class _FakeChartService extends MusicService {
  _FakeChartService(this.handler) : super(coreRequest: _unusedCoreRequest);

  Future<ServiceResult<ZtPlaylist>> Function(String id) handler;
  final List<String> ids = <String>[];

  @override
  Future<ServiceResult<ZtPlaylist>> playlistDetail(String id) {
    ids.add(id);
    return handler(id);
  }
}

ProviderContainer _container({
  bool hotAvailable = true,
  MusicService? service,
  SearchHistoryStore? store,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      searchHotServiceAvailableProvider.overrideWithValue(hotAvailable),
      hotChartAvailableProvider.overrideWithValue(hotAvailable),
      if (service != null) musicServiceProvider.overrideWithValue(service),
      if (store != null) searchHistoryStoreProvider.overrideWithValue(store),
    ],
  );
  addTearDown(container.dispose);
  // 挂空监听保住 Notifier 元素，避免 read 后无监听被回收（lyric 测试同款）。
  container.listen<SearchHotState>(
      searchHotProvider, (SearchHotState? previous, SearchHotState next) {});
  container.listen<HotChartState>(
      hotChartProvider, (HotChartState? previous, HotChartState next) {});
  container.listen<List<String>>(
      searchHistoryProvider, (List<String>? previous, List<String> next) {});
  return container;
}

const List<ZtHotSearch> _twoHot = <ZtHotSearch>[
  ZtHotSearch(title: '晴天', subtitle: '周杰伦'),
  ZtHotSearch(title: '稻香', subtitle: '周杰伦'),
];

List<ZtHotSearch> _manyHot(int n) => <ZtHotSearch>[
      for (var i = 1; i <= n; i++) ZtHotSearch(title: '热榜词$i'),
    ];

const List<Color> _chartCover = <Color>[Color(0xFF6E8FBF), Color(0xFF1F2C44)];

ZtTrack _chartTrack(int i) => ZtTrack(
      id: 'chart-$i',
      title: '榜歌$i',
      artist: '榜手$i',
      album: '热歌榜',
      duration: '3:0$i',
      coverColors: _chartCover,
      coverLabel: '榜',
    );

List<ZtTrack> _chartTracks(int n) =>
    <ZtTrack>[for (var i = 1; i <= n; i++) _chartTrack(i)];

ZtPlaylist _chartPlaylist(List<ZtTrack> tracks) => ZtPlaylist(
      id: kHotChartPlaylistId,
      name: '热歌榜',
      subtitle: '${tracks.length} 首',
      trackCount: tracks.length,
      coverColors: _chartCover,
      coverLabel: '热',
      tracks: tracks,
    );

void main() {
  group('MusicService.searchHot 解析', () {
    test('result.hots 形状：first/second → title/subtitle，跳过无效条目',
        () async {
      final ServiceResult<List<ZtHotSearch>> result =
          await _serviceReturning(<String, dynamic>{
        'code': 200,
        'result': <String, dynamic>{
          'hots': <Object?>[
            <String, dynamic>{'first': '晴天', 'second': '周杰伦', 'iconType': 1},
            <String, dynamic>{'first': ' 空歌手 ', 'second': ''},
            <String, dynamic>{'second': '缺名字'},
            '非对象条目',
          ],
        },
      }).searchHot();

      expect(result.ok, isTrue);
      final List<ZtHotSearch> items = result.value!;
      expect(items.length, 2);
      expect(items[0].title, '晴天');
      expect(items[0].subtitle, '周杰伦');
      expect(items[1].title, '空歌手');
      expect(items[1].subtitle, '');
    });

    test('data 形状：searchWord/score → title/subtitle', () async {
      final ServiceResult<List<ZtHotSearch>> result =
          await _serviceReturning(<String, dynamic>{
        'code': 200,
        'data': <Object?>[
          <String, dynamic>{'searchWord': '夜航', 'score': 987654},
          <String, dynamic>{'searchWord': ' 霓虹海 ', 'content': 'x'},
        ],
      }).searchHot();

      expect(result.ok, isTrue);
      final List<ZtHotSearch> items = result.value!;
      expect(items.length, 2);
      expect(items[0].title, '夜航');
      expect(items[0].subtitle, '987654');
      expect(items[1].title, '霓虹海');
      expect(items[1].subtitle, '');
    });

    test('最多保留 10 条', () async {
      final ServiceResult<List<ZtHotSearch>> result =
          await _serviceReturning(<String, dynamic>{
        'code': 200,
        'result': <String, dynamic>{
          'hots': <Object?>[
            for (var i = 1; i <= 12; i++)
              <String, dynamic>{'first': '热榜词$i'},
          ],
        },
      }).searchHot();

      expect(result.ok, isTrue);
      expect(result.value!.length, 10);
      expect(result.value!.last.title, '热榜词10');
    });

    test('两种形状都缺失 → fail 且提示缺少', () async {
      final ServiceResult<List<ZtHotSearch>> result =
          await _serviceReturning(<String, dynamic>{'code': 200}).searchHot();
      expect(result.ok, isFalse);
      expect(result.error, contains('缺少'));
    });

    test('hots 存在但一条有效词条都没有 → fail', () async {
      final ServiceResult<List<ZtHotSearch>> result =
          await _serviceReturning(<String, dynamic>{
        'code': 200,
        'result': <String, dynamic>{'hots': <Object?>[]},
      }).searchHot();
      expect(result.ok, isFalse);
      expect(result.error, contains('缺少有效词条'));
    });

    test('传输失败透传错误', () async {
      final MusicService service = MusicService(
        coreRequest: (Map<String, dynamic> request) => <String, dynamic>{
          'ok': false,
          'status': 0,
          'body': '',
          'error': 'zt_core unavailable',
        },
      );
      final ServiceResult<List<ZtHotSearch>> result =
          await service.searchHot();
      expect(result.ok, isFalse);
      expect(result.error, contains('zt_core unavailable'));
    });
  });

  group('SearchHotController', () {
    test('核不可用时不发请求，状态保持初始', () async {
      final _FakeHotService service = _FakeHotService(
        () async => const ServiceResult<List<ZtHotSearch>>.ok(_twoHot),
      );
      final ProviderContainer container =
          _container(hotAvailable: false, service: service);

      await container.read(searchHotProvider.notifier).load();

      final SearchHotState state = container.read(searchHotProvider);
      expect(service.calls, 0);
      expect(state.loading, isFalse);
      expect(state.loaded, isFalse);
      expect(state.items, isEmpty);
      expect(state.error, isNull);
    });

    test('成功后取前 10 条并置 loaded', () async {
      final _FakeHotService service = _FakeHotService(
        () async => ServiceResult<List<ZtHotSearch>>.ok(_manyHot(12)),
      );
      final ProviderContainer container = _container(service: service);

      await container.read(searchHotProvider.notifier).load();

      final SearchHotState state = container.read(searchHotProvider);
      expect(service.calls, 1);
      expect(state.loaded, isTrue);
      expect(state.loading, isFalse);
      expect(state.items.length, 10);
      expect(state.items.first.title, '热榜词1');
      expect(state.error, isNull);
    });

    test('失败记录 error 不抛异常', () async {
      final _FakeHotService service = _FakeHotService(
        () async => const ServiceResult<List<ZtHotSearch>>.fail('接口 502'),
      );
      final ProviderContainer container = _container(service: service);

      await container.read(searchHotProvider.notifier).load();

      final SearchHotState state = container.read(searchHotProvider);
      expect(state.loaded, isTrue);
      expect(state.items, isEmpty);
      expect(state.error, '接口 502');
    });

    test('在途时重复 load 被防重入拦住', () async {
      final Completer<ServiceResult<List<ZtHotSearch>>> completer =
          Completer<ServiceResult<List<ZtHotSearch>>>();
      final _FakeHotService service = _FakeHotService(() => completer.future);
      final ProviderContainer container = _container(service: service);
      final SearchHotController notifier =
          container.read(searchHotProvider.notifier);

      final Future<void> first = notifier.load();
      final Future<void> second = notifier.load();
      expect(container.read(searchHotProvider).loading, isTrue);

      completer.complete(const ServiceResult<List<ZtHotSearch>>.ok(_twoHot));
      await first;
      await second;

      expect(service.calls, 1);
      expect(container.read(searchHotProvider).items.length, 2);
    });

    test('loaded 后 load 跳过，retry 强制重拉', () async {
      int round = 0;
      final _FakeHotService service = _FakeHotService(() async {
        round++;
        if (round == 1) {
          return const ServiceResult<List<ZtHotSearch>>.fail('先失败');
        }
        return const ServiceResult<List<ZtHotSearch>>.ok(_twoHot);
      });
      final ProviderContainer container = _container(service: service);
      final SearchHotController notifier =
          container.read(searchHotProvider.notifier);

      await notifier.load();
      expect(container.read(searchHotProvider).error, '先失败');

      await notifier.load();
      expect(service.calls, 1, reason: 'loaded 后普通 load 跳过');

      await notifier.retry();
      expect(service.calls, 2);
      final SearchHotState state = container.read(searchHotProvider);
      expect(state.items.length, 2);
      expect(state.error, isNull);
    });

    test('控制器抛异常时兜底为 fail', () async {
      final _FakeHotService service = _FakeHotService(
        () => throw StateError('炸了'),
      );
      final ProviderContainer container = _container(service: service);

      await container.read(searchHotProvider.notifier).load();

      final SearchHotState state = container.read(searchHotProvider);
      expect(state.loaded, isTrue);
      expect(state.error, contains('热榜请求失败'));
    });
  });

  group('HotChartController', () {
    test('核不可用时不发请求，状态保持初始', () async {
      final _FakeChartService service =
          _FakeChartService((String id) async =>
              ServiceResult<ZtPlaylist>.ok(_chartPlaylist(_chartTracks(3))));
      final ProviderContainer container =
          _container(hotAvailable: false, service: service);

      await container.read(hotChartProvider.notifier).load();

      final HotChartState state = container.read(hotChartProvider);
      expect(service.ids, isEmpty);
      expect(state.loading, isFalse);
      expect(state.loaded, isFalse);
      expect(state.tracks, isEmpty);
      expect(state.error, isNull);
    });

    test('按原版歌单 id 请求，成功后只留前 10 首', () async {
      final _FakeChartService service =
          _FakeChartService((String id) async =>
              ServiceResult<ZtPlaylist>.ok(_chartPlaylist(_chartTracks(12))));
      final ProviderContainer container = _container(service: service);

      await container.read(hotChartProvider.notifier).load();

      expect(service.ids, <String>[kHotChartPlaylistId]);
      final HotChartState state = container.read(hotChartProvider);
      expect(state.loaded, isTrue);
      expect(state.loading, isFalse);
      expect(state.tracks.length, HotChartController.trackLimit);
      expect(state.tracks.first.id, 'chart-1');
      expect(state.tracks.last.id, 'chart-${HotChartController.trackLimit}');
      expect(state.error, isNull);
    });

    test('失败记录 error 不抛异常', () async {
      final _FakeChartService service = _FakeChartService(
        (String id) async => const ServiceResult<ZtPlaylist>.fail('接口 502'),
      );
      final ProviderContainer container = _container(service: service);

      await container.read(hotChartProvider.notifier).load();

      final HotChartState state = container.read(hotChartProvider);
      expect(state.loaded, isTrue);
      expect(state.tracks, isEmpty);
      expect(state.error, '接口 502');
    });

    test('歌单能拉到但没有曲目 → 按失败处理', () async {
      final _FakeChartService service = _FakeChartService(
        (String id) async =>
            ServiceResult<ZtPlaylist>.ok(_chartPlaylist(const <ZtTrack>[])),
      );
      final ProviderContainer container = _container(service: service);

      await container.read(hotChartProvider.notifier).load();

      final HotChartState state = container.read(hotChartProvider);
      expect(state.loaded, isTrue);
      expect(state.tracks, isEmpty);
      expect(state.error, isNotNull);
    });

    test('控制器抛异常时兜底为 fail', () async {
      final _FakeChartService service = _FakeChartService(
        (String id) => throw StateError('炸了'),
      );
      final ProviderContainer container = _container(service: service);

      await container.read(hotChartProvider.notifier).load();

      final HotChartState state = container.read(hotChartProvider);
      expect(state.loaded, isTrue);
      expect(state.error, contains('热歌榜请求失败'));
    });

    test('在途时重复 load 被防重入拦住', () async {
      final Completer<ServiceResult<ZtPlaylist>> completer =
          Completer<ServiceResult<ZtPlaylist>>();
      final _FakeChartService service =
          _FakeChartService((String id) => completer.future);
      final ProviderContainer container = _container(service: service);
      final HotChartController notifier =
          container.read(hotChartProvider.notifier);

      final Future<void> first = notifier.load();
      final Future<void> second = notifier.load();
      expect(container.read(hotChartProvider).loading, isTrue);

      completer.complete(
          ServiceResult<ZtPlaylist>.ok(_chartPlaylist(_chartTracks(2))));
      await first;
      await second;

      expect(service.ids.length, 1);
      expect(container.read(hotChartProvider).tracks.length, 2);
    });

    test('loaded 后 load 跳过，retry 强制重拉', () async {
      int round = 0;
      final _FakeChartService service = _FakeChartService((String id) async {
        round++;
        if (round == 1) {
          return const ServiceResult<ZtPlaylist>.fail('先失败');
        }
        return ServiceResult<ZtPlaylist>.ok(_chartPlaylist(_chartTracks(3)));
      });
      final ProviderContainer container = _container(service: service);
      final HotChartController notifier =
          container.read(hotChartProvider.notifier);

      await notifier.load();
      expect(container.read(hotChartProvider).error, '先失败');

      await notifier.load();
      expect(service.ids.length, 1, reason: 'loaded 后普通 load 跳过');

      await notifier.retry();
      expect(service.ids.length, 2);
      final HotChartState state = container.read(hotChartProvider);
      expect(state.tracks.length, 3);
      expect(state.error, isNull);
    });
  });

  group('SearchHistoryController', () {
    test('内存 store：首帧即为演示历史', () {
      final ProviderContainer container = _container(hotAvailable: false);
      expect(container.read(searchHistoryProvider), ztSearchHistoryDemo);
    });

    test('持久 store：初始为空，load 读回并去重', () async {
      final _RecordingStore store =
          _RecordingStore(initial: <String>['夜航', ' 夜航 ', '', '风的形状']);
      final ProviderContainer container = _container(store: store);
      expect(container.read(searchHistoryProvider), isEmpty);

      await container.read(searchHistoryProvider.notifier).load();

      expect(container.read(searchHistoryProvider), <String>['夜航', '风的形状']);
      expect(store.writes, isEmpty, reason: 'load 不算用户变更，不写回');
    });

    test('add 去重前移并写回 store', () async {
      final _RecordingStore store =
          _RecordingStore(initial: <String>['a', 'b', 'c']);
      final ProviderContainer container = _container(store: store);
      final SearchHistoryController notifier =
          container.read(searchHistoryProvider.notifier);
      await notifier.load();

      notifier.add('b');
      expect(container.read(searchHistoryProvider), <String>['b', 'a', 'c']);
      expect(store.writes.last, <String>['b', 'a', 'c']);

      notifier.add('新词');
      expect(container.read(searchHistoryProvider),
          <String>['新词', 'b', 'a', 'c']);
      expect(store.writes.length, 2);

      // 已在首位 / 空词：不产生新的写回
      notifier.add('新词');
      notifier.add('   ');
      expect(store.writes.length, 2);
    });

    test('add 截断到上限', () async {
      final _RecordingStore store = _RecordingStore(
        initial: <String>[for (var i = 1; i <= SearchHistoryController.limit; i++) '词$i'],
      );
      final ProviderContainer container = _container(store: store);
      final SearchHistoryController notifier =
          container.read(searchHistoryProvider.notifier);
      await notifier.load();
      expect(container.read(searchHistoryProvider).length,
          SearchHistoryController.limit);

      notifier.add('挤进来');
      final List<String> state = container.read(searchHistoryProvider);
      expect(state.length, SearchHistoryController.limit);
      expect(state.first, '挤进来');
      expect(state.any((String t) => t == '词${SearchHistoryController.limit}'),
          isFalse);
    });

    test('remove 与 clear 更新状态并写回', () async {
      final _RecordingStore store =
          _RecordingStore(initial: <String>['a', 'b']);
      final ProviderContainer container = _container(store: store);
      final SearchHistoryController notifier =
          container.read(searchHistoryProvider.notifier);
      await notifier.load();

      notifier.remove('a');
      expect(container.read(searchHistoryProvider), <String>['b']);
      expect(store.writes.last, <String>['b']);

      notifier.remove('不存在');
      expect(store.writes.length, 1, reason: '没删掉就不写回');

      notifier.clear();
      expect(container.read(searchHistoryProvider), isEmpty);
      expect(store.writes.length, 2);
      expect(store.writes.last, isEmpty);

      notifier.clear();
      expect(store.writes.length, 2, reason: '已空不再重复写');
    });

    test('store 读取异常：吞掉并保持空历史', () async {
      final _RecordingStore store = _RecordingStore(throwOnRead: true);
      final ProviderContainer container = _container(store: store);

      await container.read(searchHistoryProvider.notifier).load();

      expect(container.read(searchHistoryProvider), isEmpty);
    });

    test('load 完成前用户改过历史，则以用户改动为准', () async {
      final _RecordingStore store =
          _RecordingStore(initial: <String>['库里词']);
      final ProviderContainer container = _container(store: store);
      final SearchHistoryController notifier =
          container.read(searchHistoryProvider.notifier);

      notifier.add('手输词');
      await notifier.load();

      expect(container.read(searchHistoryProvider), <String>['手输词']);
    });

    test('内存 store 的 load 是 no-op，变更后仍写回内存 store', () async {
      final MemorySearchHistoryStore store = MemorySearchHistoryStore();
      final ProviderContainer container = _container(store: store);
      final SearchHistoryController notifier =
          container.read(searchHistoryProvider.notifier);
      expect(container.read(searchHistoryProvider), ztSearchHistoryDemo);

      await notifier.load();
      expect(container.read(searchHistoryProvider), ztSearchHistoryDemo);

      notifier.add('新词');
      await Future<void>(() {});
      expect(store.lastWritten, <String>['新词', ...ztSearchHistoryDemo]);
    });
  });
}
