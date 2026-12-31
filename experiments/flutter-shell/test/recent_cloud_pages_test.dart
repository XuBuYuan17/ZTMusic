import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart';
import 'package:zt_flutter_exp/src/api/ncm_client.dart';
import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/cloud_disk_page.dart';
import 'package:zt_flutter_exp/src/pages/recent_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/cloud_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/state/recent_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/widgets/track_tile.dart';

const ZtTrack _realRecentOne = ZtTrack(
  id: 'real-recent-1',
  title: '最近真实一',
  artist: '测试歌手甲',
  album: '真实专辑',
  duration: '3:20',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '最',
);

const ZtTrack _realRecentTwo = ZtTrack(
  id: 'real-recent-2',
  title: '最近真实二',
  artist: '测试歌手乙',
  album: '真实专辑',
  duration: '4:10',
  coverColors: <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '近',
);

const ZtTrack _realCloudOne = ZtTrack(
  id: 'real-cloud-1',
  title: '云盘真实一',
  artist: '云盘歌手甲',
  album: '云盘专辑',
  duration: '3:30',
  coverColors: <Color>[Color(0xFF3AA6A0), Color(0xFF143D4A)],
  coverLabel: '云',
);

const ZtTrack _realCloudTwo = ZtTrack(
  id: 'real-cloud-2',
  title: '云盘真实二',
  artist: '云盘歌手乙',
  album: '云盘专辑',
  duration: '4:40',
  coverColors: <Color>[Color(0xFFD98A3D), Color(0xFF3F2A14)],
  coverLabel: '盘',
);

typedef _LoadHandler = Future<ServiceResult<List<ZtTrack>>> Function();

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

/// 假 MusicService：只覆写 recentPlayedSongs / userCloud，记录调用次数。
class _FakeMusicService extends MusicService {
  _FakeMusicService({this.onRecent, this.onCloud})
      : super(coreRequest: _unusedCoreRequest);

  final _LoadHandler? onRecent;
  final _LoadHandler? onCloud;
  int recentCalls = 0;
  int cloudCalls = 0;
  int? lastRecentLimit;
  int? lastCloudLimit;
  int? lastCloudOffset;

  @override
  Future<ServiceResult<List<ZtTrack>>> recentPlayedSongs({int limit = 100}) {
    recentCalls++;
    lastRecentLimit = limit;
    final _LoadHandler? handler = onRecent;
    if (handler == null) {
      return Future<ServiceResult<List<ZtTrack>>>.value(
        const ServiceResult<List<ZtTrack>>.fail('unused'),
      );
    }
    return handler();
  }

  @override
  Future<ServiceResult<List<ZtTrack>>> userCloud({int limit = 200, int offset = 0}) {
    cloudCalls++;
    lastCloudLimit = limit;
    lastCloudOffset = offset;
    final _LoadHandler? handler = onCloud;
    if (handler == null) {
      return Future<ServiceResult<List<ZtTrack>>>.value(
        const ServiceResult<List<ZtTrack>>.fail('unused'),
      );
    }
    return handler();
  }
}

class _FixedAccountController extends AccountController {
  _FixedAccountController(this.fixed);

  final AccountState fixed;

  @override
  AccountState build() => fixed;
}

const AccountState _loggedIn = AccountState(loggedIn: true, uid: '42');

Widget _wrapRecent({
  required bool available,
  MusicService? service,
  AccountState account = const AccountState(),
}) {
  return ProviderScope(
    overrides: <Override>[
      recentServiceAvailableProvider.overrideWithValue(available),
      accountProvider.overrideWith(() => _FixedAccountController(account)),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: RecentPage()),
    ),
  );
}

Widget _wrapCloud({
  required bool available,
  MusicService? service,
  AccountState account = const AccountState(),
}) {
  return ProviderScope(
    overrides: <Override>[
      cloudServiceAvailableProvider.overrideWithValue(available),
      accountProvider.overrideWith(() => _FixedAccountController(account)),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: CloudDiskPage()),
    ),
  );
}

void _useTallViewport(WidgetTester tester) {
  final Size originalSize = tester.view.physicalSize;
  final double originalRatio = tester.view.devicePixelRatio;
  addTearDown(() {
    tester.view.physicalSize = originalSize;
    tester.view.devicePixelRatio = originalRatio;
  });
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1000, 2000);
}

Finder _trackTileText(String text) =>
    find.descendant(of: find.byType(TrackTile), matching: find.text(text));

/// 假核心：记录每次收到的入参，按顺序回灌预置出参（用尽后重复最后一条）。
class _FakeCore {
  _FakeCore(this.responses);

  final List<Map<String, dynamic>> responses;
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];

  Map<String, dynamic> handle(Map<String, dynamic> request) {
    requests.add(request);
    final int index = requests.length - 1;
    return index < responses.length ? responses[index] : responses.last;
  }
}

Map<String, dynamic> _coreResponse({String body = '{"code":200}'}) {
  return <String, dynamic>{
    'ok': true,
    'status': 200,
    'body': body,
    'cookie': null,
    'error': null,
  };
}

MusicService _serviceWith(_FakeCore core) {
  return MusicService(
    client: NcmClient(
      transport: ApiTransport(coreRequest: core.handle),
      clock: () => DateTime.fromMillisecondsSinceEpoch(1700000000000),
    ),
  );
}

Map<String, dynamic> _paramsOf(Map<String, dynamic> payload) =>
    payload['params'] as Map<String, dynamic>;

const String _recentBody = '''
{"code":200,"data":{"list":[
  {"playTime":1700000000000,"data":{"id":101,"name":"最近一","ar":[{"name":"甲"}],"al":{"name":"专一"},"dt":200000}},
  {"song":{"id":102,"name":"最近二","ar":[{"name":"乙"}],"al":{"name":"专二"},"dt":210000}},
  {"data":{"name":"缺少id"}}
]}}
''';

const String _cloudBody = '''
{"code":200,"count":2,"hasMore":false,"data":[
  {"songId":501,"songName":"云盘之歌","artist":"某歌手","album":"某专辑","duration":180000},
  {"simpleSong":{"id":502,"name":"完整歌","ar":[{"name":"歌手甲"}],"al":{"name":"专辑乙"},"dt":240000}},
  {"songName":"缺id"}
]}
''';

void main() {
  group('MusicService 最近播放与云盘映射', () {
    test('recentPlayedSongs 映射 data.list 并透传 limit', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _recentBody),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core).recentPlayedSongs(limit: 50);

      expect(result.ok, isTrue);
      final List<ZtTrack> tracks = result.value!;
      expect(tracks.length, 2);
      expect(tracks[0].id, '101');
      expect(tracks[0].title, '最近一');
      expect(tracks[0].artist, '甲');
      expect(tracks[0].album, '专一');
      expect(tracks[0].duration, '3:20');
      expect(tracks[1].id, '102');
      expect(tracks[1].title, '最近二');
      expect(tracks[1].artist, '乙');

      final Map<String, dynamic> payload = core.requests.single;
      expect(payload['endpoint'], '/record/recent/song');
      expect(_paramsOf(payload)['limit'], 50);
    });

    test('recentPlayedSongs 缺 data.list 返回 ok=false 且不抛', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"data":null}'),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core).recentPlayedSongs();

      expect(result.ok, isFalse);
      expect(result.value, isNull);
      expect(result.error, contains('data.list'));
    });

    test('userCloud 兼容 simpleSong 与平铺字段并透传 limit/offset', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _cloudBody),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core).userCloud(limit: 100, offset: 20);

      expect(result.ok, isTrue);
      final List<ZtTrack> tracks = result.value!;
      expect(tracks.length, 2);
      expect(tracks[0].id, '501');
      expect(tracks[0].title, '云盘之歌');
      expect(tracks[0].artist, '某歌手');
      expect(tracks[0].album, '某专辑');
      expect(tracks[0].duration, '3:00');
      expect(tracks[1].id, '502');
      expect(tracks[1].title, '完整歌');
      expect(tracks[1].artist, '歌手甲');
      expect(tracks[1].album, '专辑乙');
      expect(tracks[1].duration, '4:00');

      final Map<String, dynamic> payload = core.requests.single;
      expect(payload['endpoint'], '/user/cloud');
      final Map<String, dynamic> params = _paramsOf(payload);
      expect(params['limit'], 100);
      expect(params['offset'], 20);
    });

    test('userCloud 缺 data 或形状不对返回 ok=false 且不抛', () async {
      final _FakeCore missingCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"data":null}'),
      ]);
      final ServiceResult<List<ZtTrack>> missing =
          await _serviceWith(missingCore).userCloud();
      expect(missing.ok, isFalse);
      expect(missing.value, isNull);
      expect(missing.error, contains('data'));

      final _FakeCore badShapeCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"data":{"list":[]}}'),
      ]);
      final ServiceResult<List<ZtTrack>> badShape =
          await _serviceWith(badShapeCore).userCloud();
      expect(badShape.ok, isFalse);
      expect(badShape.error, contains('data'));
    });
  });

  group('RecentPage 接线', () {
    testWidgets('服务不可用时渲染演示数据且不调用接口', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onRecent: () async =>
            const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realRecentOne]),
      );

      await tester.pumpWidget(_wrapRecent(available: false, service: fake));
      await tester.pumpAndSettle();

      expect(fake.recentCalls, 0);
      expect(find.text('RECENTLY PLAYED'), findsOneWidget);
      expect(find.text('最近播放'), findsOneWidget);
      expect(find.text('播放全部'), findsOneWidget);
      expect(find.byType(TrackTile), findsNWidgets(ztRecentTracks.length));
      expect(_trackTileText('夜航'), findsOneWidget);
      expect(_trackTileText('最近真实一'), findsNothing);
      expect(find.textContaining('已回退演示数据'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('服务可用且已登录时显示真实曲目并替换演示', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onRecent: () async => const ServiceResult<List<ZtTrack>>.ok(
          <ZtTrack>[_realRecentOne, _realRecentTwo],
        ),
      );

      await tester.pumpWidget(
        _wrapRecent(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();

      expect(fake.recentCalls, 1);
      expect(find.byType(TrackTile), findsNWidgets(2));
      expect(_trackTileText('最近真实一'), findsOneWidget);
      expect(_trackTileText('最近真实二'), findsOneWidget);
      expect(_trackTileText('夜航'), findsNothing);
      expect(find.textContaining('共 2 首歌曲'), findsOneWidget);
      expect(find.text('曲目 2 首'), findsOneWidget);
      expect(find.textContaining('已回退演示数据'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // 播放全部播真实列表第一首
      await tester.tap(find.text('播放全部'));
      await tester.pump();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(RecentPage)));
      expect(container.read(playerProvider).track.id, 'real-recent-1');
    });

    testWidgets('加载中显示状态条，完成后替换为真实曲目且无残留计时器', (tester) async {
      _useTallViewport(tester);
      final Completer<ServiceResult<List<ZtTrack>>> completer =
          Completer<ServiceResult<List<ZtTrack>>>();
      final _FakeMusicService fake = _FakeMusicService(
        onRecent: () => completer.future,
      );

      await tester.pumpWidget(
        _wrapRecent(available: true, service: fake, account: _loggedIn),
      );
      await tester.pump();

      expect(find.text('正在加载最近播放'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('RECENTLY PLAYED'), findsNothing);

      completer.complete(
        const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realRecentOne]),
      );
      await tester.pumpAndSettle();

      expect(find.text('正在加载最近播放'), findsNothing);
      expect(find.text('RECENTLY PLAYED'), findsOneWidget);
      expect(_trackTileText('最近真实一'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('接口失败时回退演示数据并提示错误', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onRecent: () async => const ServiceResult<List<ZtTrack>>.fail('最近播放超时'),
      );

      await tester.pumpWidget(
        _wrapRecent(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();

      expect(fake.recentCalls, 1);
      expect(find.text('最近播放超时 · 已回退演示数据'), findsOneWidget);
      expect(_trackTileText('夜航'), findsOneWidget);
      expect(_trackTileText('最近真实一'), findsNothing);

      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(RecentPage)));
      final RecentPlayedState state = container.read(recentPlayedProvider);
      expect(state.loaded, isTrue);
      expect(state.error, '最近播放超时');
      expect(state.tracks, isEmpty);
    });

    testWidgets('未登录时不请求接口并回退演示数据', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onRecent: () async =>
            const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realRecentOne]),
      );

      await tester.pumpWidget(_wrapRecent(available: true, service: fake));
      await tester.pumpAndSettle();

      expect(fake.recentCalls, 0);
      expect(find.text('登录后查看最近播放 · 已回退演示数据'), findsOneWidget);
      expect(_trackTileText('夜航'), findsOneWidget);
      expect(_trackTileText('最近真实一'), findsNothing);

      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(RecentPage)));
      expect(container.read(recentPlayedProvider).loaded, isTrue);
      expect(container.read(recentPlayedProvider).error, '登录后查看最近播放');
    });

    testWidgets('结果为空时回退演示数据并提示暂无记录', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onRecent: () async => const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[]),
      );

      await tester.pumpWidget(
        _wrapRecent(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();

      expect(fake.recentCalls, 1);
      expect(find.text('暂无播放记录，已回退演示数据'), findsOneWidget);
      expect(_trackTileText('夜航'), findsOneWidget);
      expect(find.textContaining('共 2 首歌曲'), findsNothing);
    });
  });

  group('CloudDiskPage 接线', () {
    testWidgets('服务不可用时渲染演示云盘且不调用接口', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onCloud: () async =>
            const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realCloudOne]),
      );

      await tester.pumpWidget(_wrapCloud(available: false, service: fake));
      await tester.pumpAndSettle();

      expect(fake.cloudCalls, 0);
      expect(find.text('NETEASE CLOUD'), findsOneWidget);
      expect(find.text('网易云云盘'), findsOneWidget);
      expect(find.textContaining('共 710 首歌曲'), findsOneWidget);
      expect(find.byType(TrackTile), findsNWidgets(ztCloudTracks.length));
      expect(_trackTileText('星星落进咖啡里'), findsOneWidget);
      expect(_trackTileText('云盘真实一'), findsNothing);
      expect(find.textContaining('已回退演示数据'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('服务可用且已登录时显示真实云盘曲目与数量', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onCloud: () async => const ServiceResult<List<ZtTrack>>.ok(
          <ZtTrack>[_realCloudOne, _realCloudTwo],
        ),
      );

      await tester.pumpWidget(
        _wrapCloud(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();

      expect(fake.cloudCalls, 1);
      expect(find.byType(TrackTile), findsNWidgets(2));
      expect(_trackTileText('云盘真实一'), findsOneWidget);
      expect(_trackTileText('云盘真实二'), findsOneWidget);
      expect(_trackTileText('星星落进咖啡里'), findsNothing);
      expect(find.text('共 2 首歌曲 · 我的上传'), findsOneWidget);
      expect(find.text('云盘歌曲 2 首'), findsOneWidget);
      expect(find.textContaining('共 710 首歌曲'), findsNothing);
      expect(find.textContaining('已回退演示数据'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(find.text('播放全部'));
      await tester.pump();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(CloudDiskPage)));
      expect(container.read(playerProvider).track.id, 'real-cloud-1');
    });

    testWidgets('加载中显示状态条，完成后替换为真实云盘曲目', (tester) async {
      _useTallViewport(tester);
      final Completer<ServiceResult<List<ZtTrack>>> completer =
          Completer<ServiceResult<List<ZtTrack>>>();
      final _FakeMusicService fake = _FakeMusicService(
        onCloud: () => completer.future,
      );

      await tester.pumpWidget(
        _wrapCloud(available: true, service: fake, account: _loggedIn),
      );
      await tester.pump();

      expect(find.text('正在加载网易云云盘'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('NETEASE CLOUD'), findsNothing);

      completer.complete(
        const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realCloudOne]),
      );
      await tester.pumpAndSettle();

      expect(find.text('正在加载网易云云盘'), findsNothing);
      expect(find.text('NETEASE CLOUD'), findsOneWidget);
      expect(_trackTileText('云盘真实一'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('接口失败时回退演示云盘并提示错误', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onCloud: () async => const ServiceResult<List<ZtTrack>>.fail('云盘接口异常'),
      );

      await tester.pumpWidget(
        _wrapCloud(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();

      expect(fake.cloudCalls, 1);
      expect(find.text('云盘接口异常 · 已回退演示数据'), findsOneWidget);
      expect(find.textContaining('共 710 首歌曲'), findsOneWidget);
      expect(_trackTileText('星星落进咖啡里'), findsOneWidget);
      expect(_trackTileText('云盘真实一'), findsNothing);

      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(CloudDiskPage)));
      final CloudState state = container.read(cloudProvider);
      expect(state.loaded, isTrue);
      expect(state.error, '云盘接口异常');
      expect(state.tracks, isEmpty);
    });

    testWidgets('未登录时不请求接口并回退演示云盘', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onCloud: () async =>
            const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realCloudOne]),
      );

      await tester.pumpWidget(_wrapCloud(available: true, service: fake));
      await tester.pumpAndSettle();

      expect(fake.cloudCalls, 0);
      expect(find.text('登录后查看网易云云盘 · 已回退演示数据'), findsOneWidget);
      expect(_trackTileText('星星落进咖啡里'), findsOneWidget);
      expect(_trackTileText('云盘真实一'), findsNothing);

      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(CloudDiskPage)));
      expect(container.read(cloudProvider).loaded, isTrue);
      expect(container.read(cloudProvider).error, '登录后查看网易云云盘');
    });
  });
}
