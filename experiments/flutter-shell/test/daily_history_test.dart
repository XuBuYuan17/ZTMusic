import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart' show ApiTransport;
import 'package:zt_flutter_exp/src/api/ncm_client.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/daily_history_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/daily_history_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

/// 接口返回的两个历史日期（原版 fixture 用 11 月，避开「今天」的动态性）。
const String _dateA = '2026-11-19';
const String _dateB = '2026-11-18';

const ZtTrack _realTrackOne = ZtTrack(
  id: 'real-daily-1',
  title: '真实的日推一',
  artist: '测试歌手甲',
  album: '真实专辑',
  duration: '3:21',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '真',
);

const ZtTrack _realTrackTwo = ZtTrack(
  id: 'real-daily-2',
  title: '真实的日推二',
  artist: '测试歌手乙',
  album: '真实专辑',
  duration: '4:02',
  coverColors: <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '实',
);

typedef _DatesHandler = Future<ServiceResult<List<String>>> Function();
typedef _DetailHandler = Future<ServiceResult<List<ZtTrack>>> Function(
    String? date);

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

/// 假 MusicService：只覆写历史日推两个方法，记录调用。
class _FakeMusicService extends MusicService {
  _FakeMusicService({required this.onDates, required this.onDetail})
      : super(coreRequest: _unusedCoreRequest);

  final _DatesHandler onDates;
  final _DetailHandler onDetail;

  int datesCalls = 0;
  final List<String?> detailDates = <String?>[];

  @override
  Future<ServiceResult<List<String>>> historyRecommendDates() {
    datesCalls++;
    return onDates();
  }

  @override
  Future<ServiceResult<List<ZtTrack>>> historyRecommendSongsDetail({
    String? date,
  }) {
    detailDates.add(date);
    return onDetail(date);
  }
}

class _FixedAccountController extends AccountController {
  _FixedAccountController(this.fixed);

  final AccountState fixed;

  @override
  AccountState build() => fixed;
}

const AccountState _loggedIn = AccountState(loggedIn: true, uid: '42');

Widget _wrap({
  required bool available,
  required MusicService service,
  AccountState account = const AccountState(),
}) {
  return ProviderScope(
    overrides: <Override>[
      dailyHistoryServiceAvailableProvider.overrideWithValue(available),
      accountProvider.overrideWith(() => _FixedAccountController(account)),
      musicServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: DailyHistoryPage()),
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
  tester.view.physicalSize = const Size(1000, 2400);
}

/// 成功回两个日期的假服务：A 日两首、B 日一首。
_FakeMusicService _okService() {
  return _FakeMusicService(
    onDates: () async =>
        const ServiceResult<List<String>>.ok(<String>[_dateA, _dateB]),
    onDetail: (String? date) async => date == _dateA
        ? const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[
            _realTrackOne,
            _realTrackTwo,
          ])
        : const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
  );
}

// ── 服务层解析：形状对照原仓库 src/lib/services/dailyHistory.ts ──────────────

/// 假核心：记录入参、按顺序回灌预置出参（用尽后重复最后一条）。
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

Map<String, dynamic> _coreResponse({required String body}) {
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

void main() {
  group('MusicService 历史日推解析', () {
    test('日期列表兼容字符串/对象条目并按接口顺序去重', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(
          body:
              '{"code":200,"data":{"dates":[{"date":"$_dateA","weekday":"周四"},"","$_dateA","$_dateB","2026/11/17",42]}}',
        ),
      ]);

      final ServiceResult<List<String>> result =
          await _serviceWith(core).historyRecommendDates();

      expect(result.ok, isTrue);
      expect(result.value, <String>[_dateA, _dateB]);
      expect(core.requests.single['endpoint'], '/history/recommend/songs');
    });

    test('日期形状不符返回失败', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"message":"ok"}'),
      ]);
      final ServiceResult<List<String>> result =
          await _serviceWith(core).historyRecommendDates();
      expect(result.ok, isFalse);
      expect(result.error, contains('缺少'));
    });

    test('某日歌曲取 data.songs 并带上 date 参数', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(
          body:
              '{"code":200,"data":{"songs":[{"id":7001,"name":"当日曲","ar":[{"name":"歌手"}],"al":{"name":"专辑"},"dt":61000}],"total":1}}',
        ),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core).historyRecommendSongsDetail(date: _dateA);

      expect(result.ok, isTrue);
      expect(result.value!.single.title, '当日曲');
      expect(core.requests.single['endpoint'], '/history/recommend/songs/detail');
      expect(
        (core.requests.single['params'] as Map<String, dynamic>)['date'],
        _dateA,
      );
    });

    test('空日期不发请求，直接返回空列表', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200}'),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core).historyRecommendSongsDetail(date: '  ');
      expect(result.ok, isTrue);
      expect(result.value, isEmpty);
      expect(core.requests, isEmpty);
    });
  });

  group('DailyHistoryPage 接线', () {
    testWidgets('服务不可用时渲染演示日期与曲目且不调用接口', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _okService();

      await tester.pumpWidget(_wrap(available: false, service: fake));
      await tester.pumpAndSettle();

      expect(fake.datesCalls, 0);
      expect(fake.detailDates, isEmpty);

      expect(find.text('每日推荐'), findsWidgets);
      expect(find.textContaining('今日推荐'), findsOneWidget);
      expect(find.text('播放全部'), findsOneWidget);
      expect(find.text('随机播放'), findsOneWidget);
      expect(find.text('今天'), findsOneWidget);
      expect(find.textContaining('4 首歌曲'), findsOneWidget);
      expect(find.text('真实的日推一'), findsNothing);
      expect(find.textContaining('已回退演示数据'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('可用且已登录时拉日期、默认选中最新一天并显示真实曲目', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _okService();

      await tester.pumpWidget(
        _wrap(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();

      expect(fake.datesCalls, 1);
      expect(fake.detailDates, <String>[_dateA]);

      // 日期条换成真实日期，今天的「今天」药丸不再出现
      expect(find.text('11.19'), findsOneWidget);
      expect(find.text('11.18'), findsOneWidget);
      expect(find.text('今天'), findsNothing);
      // 报头元信息用选中日期 + 真实曲目数
      expect(find.text(_dateA), findsOneWidget);
      expect(find.textContaining('2 首歌曲'), findsOneWidget);
      expect(find.textContaining('· 历史日推'), findsOneWidget);
      // 曲目换成真实数据
      expect(find.text('真实的日推一'), findsOneWidget);
      expect(find.text('真实的日推二'), findsOneWidget);
      expect(find.text('夜航'), findsNothing);
      expect(find.textContaining('已回退演示数据'), findsNothing);

      // 播放全部播真实列表第一首
      await tester.tap(find.text('播放全部'));
      await tester.pump();
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(DailyHistoryPage)));
      expect(container.read(playerProvider).track.id, 'real-daily-1');
    });

    testWidgets('点第二个日期用对应 date 参数重新拉取并替换曲目', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onDates: () async =>
            const ServiceResult<List<String>>.ok(<String>[_dateA, _dateB]),
        onDetail: (String? date) async => date == _dateA
            ? const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[
                _realTrackOne,
                _realTrackTwo,
              ])
            : const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
      );

      await tester.pumpWidget(
        _wrap(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();
      expect(fake.detailDates, <String>[_dateA]);

      await tester.tap(find.text('11.18'));
      await tester.pumpAndSettle();

      expect(fake.datesCalls, 1, reason: '切日期不应重新拉日期列表');
      expect(fake.detailDates, <String>[_dateA, _dateB]);
      expect(find.text(_dateB), findsOneWidget);
      expect(find.textContaining('1 首歌曲'), findsOneWidget);
      expect(find.text('真实的日推一'), findsOneWidget);
      expect(find.text('真实的日推二'), findsNothing);

      // 重复点已有曲目的当天不再请求
      await tester.tap(find.text('11.18'));
      await tester.pumpAndSettle();
      expect(fake.detailDates, <String>[_dateA, _dateB]);

      // 切回第一天按原 date 参数重拉
      await tester.tap(find.text('11.19'));
      await tester.pumpAndSettle();
      expect(fake.detailDates, <String>[_dateA, _dateB, _dateA]);
      expect(find.textContaining('2 首歌曲'), findsOneWidget);
      expect(find.text('真实的日推二'), findsOneWidget);
    });

    testWidgets('某日歌曲失败时日期条保留真实日期、曲目回退演示并提示', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onDates: () async =>
            const ServiceResult<List<String>>.ok(<String>[_dateA, _dateB]),
        onDetail: (String? date) async =>
            const ServiceResult<List<ZtTrack>>.fail('日推歌曲加载失败'),
      );

      await tester.pumpWidget(
        _wrap(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();

      expect(fake.detailDates, <String>[_dateA]);
      expect(find.text('11.19'), findsOneWidget);
      expect(find.text('11.18'), findsOneWidget);
      expect(find.text(_dateA), findsOneWidget);
      expect(find.textContaining('4 首歌曲'), findsOneWidget);
      expect(find.text('日推歌曲加载失败 · 已回退演示数据'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('日期列表失败时回退演示并提示错误', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onDates: () async =>
            const ServiceResult<List<String>>.fail('历史日期加载失败'),
        onDetail: (String? date) async =>
            const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
      );

      await tester.pumpWidget(
        _wrap(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();

      expect(fake.datesCalls, 1);
      expect(fake.detailDates, isEmpty);
      expect(find.text('历史日期加载失败 · 已回退演示数据'), findsOneWidget);
      expect(find.text('今天'), findsOneWidget);
      expect(find.textContaining('4 首歌曲'), findsOneWidget);
      expect(find.text('真实的日推一'), findsNothing);

      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(DailyHistoryPage)));
      expect(container.read(dailyHistoryProvider).loaded, isTrue);
      expect(container.read(dailyHistoryProvider).error, '历史日期加载失败');
      expect(container.read(dailyHistoryProvider).tracks, isEmpty);
    });

    testWidgets('未登录时不请求接口并提示登录后查看', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _okService();

      await tester.pumpWidget(_wrap(available: true, service: fake));
      await tester.pumpAndSettle();

      expect(fake.datesCalls, 0);
      expect(fake.detailDates, isEmpty);
      expect(find.text('登录后查看历史日推 · 已回退演示数据'), findsOneWidget);
      expect(find.text('今天'), findsOneWidget);
      expect(find.text('真实的日推一'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(DailyHistoryPage)));
      expect(container.read(dailyHistoryProvider).loaded, isTrue);
    });

    testWidgets('某日歌曲为空时回退演示并提示暂无历史日推', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        onDates: () async =>
            const ServiceResult<List<String>>.ok(<String>[_dateA]),
        onDetail: (String? date) async =>
            const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[]),
      );

      await tester.pumpWidget(
        _wrap(available: true, service: fake, account: _loggedIn),
      );
      await tester.pumpAndSettle();

      expect(fake.detailDates, <String>[_dateA]);
      expect(find.text('暂无历史日推，已回退演示数据'), findsOneWidget);
      expect(find.textContaining('4 首歌曲'), findsOneWidget);
    });

    testWidgets('加载中显示状态条，完成后替换为真实日期且无残留计时器', (tester) async {
      _useTallViewport(tester);
      final Completer<ServiceResult<List<String>>> completer =
          Completer<ServiceResult<List<String>>>();
      final _FakeMusicService fake = _FakeMusicService(
        onDates: () => completer.future,
        onDetail: (String? date) async =>
            const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
      );

      await tester.pumpWidget(
        _wrap(available: true, service: fake, account: _loggedIn),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('正在加载历史日推'), findsOneWidget);
      expect(find.textContaining('正在同步'), findsOneWidget);
      expect(find.text('每日推荐'), findsWidgets);
      expect(find.textContaining('已回退演示数据'), findsNothing);

      completer.complete(
        const ServiceResult<List<String>>.ok(<String>[_dateA, _dateB]),
      );
      await tester.pumpAndSettle();

      expect(find.text('正在加载历史日推'), findsNothing);
      expect(find.text('11.19'), findsOneWidget);
      expect(find.text('真实的日推一'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });
  });
}
