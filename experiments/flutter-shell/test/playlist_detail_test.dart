import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/playlist_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/playlist_detail_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

const ZtTrack _realTrackOne = ZtTrack(
  id: 'real-track-1',
  title: '真实曲目一',
  artist: '真实歌手甲',
  album: '真实专辑',
  duration: '3:21',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '真',
);

const ZtTrack _realTrackTwo = ZtTrack(
  id: 'real-track-2',
  title: '真实曲目二',
  artist: '真实歌手乙',
  album: '真实专辑',
  duration: '4:02',
  coverColors: <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '实',
);

const ZtTrack _demoTrack = ZtTrack(
  id: 'demo-track-1',
  title: '演示曲目',
  artist: '演示歌手',
  album: '演示专辑',
  duration: '2:30',
  coverColors: <Color>[Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
  coverLabel: '演',
);

const ZtPlaylist _passedPlaylist = ZtPlaylist(
  id: 'real-pl-1',
  name: '演示歌单',
  subtitle: '演示副标题',
  trackCount: 1,
  coverColors: <Color>[Color(0xFF7C6CF0), Color(0xFF2E3A8C)],
  coverLabel: '演',
  tracks: <ZtTrack>[_demoTrack],
);

const ZtPlaylist _realPlaylist = ZtPlaylist(
  id: 'real-pl-1',
  name: '真实歌单',
  subtitle: '真实副标题',
  trackCount: 2,
  coverColors: <Color>[Color(0xFF2FA27A), Color(0xFF12372C)],
  coverLabel: '真',
  tracks: <ZtTrack>[_realTrackOne, _realTrackTwo],
);

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

typedef _PlaylistDetailHandler = Future<ServiceResult<ZtPlaylist>> Function(String id);

/// 假 MusicService：只覆写 playlistDetail，记录请求的 id。
class _FakeMusicService extends MusicService {
  _FakeMusicService(this.onDetail) : super(coreRequest: _unusedCoreRequest);

  final _PlaylistDetailHandler onDetail;
  final List<String> requestedIds = <String>[];

  @override
  Future<ServiceResult<ZtPlaylist>> playlistDetail(String id) {
    requestedIds.add(id);
    return onDetail(id);
  }
}

List<Override> _overrides({required bool available, MusicService? service}) {
  return <Override>[
    playlistServiceAvailableProvider.overrideWithValue(available),
    if (service != null) musicServiceProvider.overrideWithValue(service),
  ];
}

Widget _wrap(List<Override> overrides, Widget page) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: Scaffold(body: page),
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

void main() {
  testWidgets('服务不可用时渲染演示歌单且不调用接口', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      (String id) async =>
          const ServiceResult<ZtPlaylist>.ok(_realPlaylist),
    );

    await tester.pumpWidget(
      _wrap(_overrides(available: false, service: fake),
          const PlaylistPage(playlist: ztLikedPlaylist)),
    );
    await tester.pumpAndSettle();

    expect(fake.requestedIds, isEmpty);
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    // 曲目《夜航》的专辑名也是「夜航」，标题与专辑列各出现一次。
    expect(find.text('夜航'), findsWidgets);
    expect(find.textContaining('歌单详情加载失败'), findsNothing);
    expect(find.text('正在加载歌单详情'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(PlaylistPage)));
    expect(container.read(playlistDetailProvider).id, isNull);
    expect(container.read(playlistDetailProvider).loaded, isFalse);
  });

  testWidgets('服务可用时按 id 拉取真实详情并替换名称与曲目', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      (String id) async =>
          const ServiceResult<ZtPlaylist>.ok(_realPlaylist),
    );

    await tester.pumpWidget(
      _wrap(_overrides(available: true, service: fake),
          const PlaylistPage(playlist: _passedPlaylist)),
    );
    await tester.pumpAndSettle();

    expect(fake.requestedIds, <String>['real-pl-1']);
    expect(find.text('真实歌单'), findsOneWidget);
    expect(find.text('演示歌单'), findsNothing);
    expect(find.text('真实副标题'), findsOneWidget);
    expect(find.text('2 首歌曲'), findsOneWidget);
    expect(find.text('歌曲 2 首'), findsOneWidget);
    expect(find.text('真实曲目一'), findsOneWidget);
    expect(find.text('真实曲目二'), findsOneWidget);
    expect(find.text('演示曲目'), findsNothing);
    expect(find.textContaining('歌单详情加载失败'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(PlaylistPage)));
    expect(container.read(playlistDetailProvider).id, 'real-pl-1');
    expect(container.read(playlistDetailProvider).loaded, isTrue);
    expect(container.read(playlistDetailProvider).error, isNull);
    expect(container.read(playlistDetailProvider).detail?.name, '真实歌单');
  });

  testWidgets('加载中显示 loading 状态条，完成后替换为真实详情', (tester) async {
    _useTallViewport(tester);
    final completer = Completer<ServiceResult<ZtPlaylist>>();
    final fake = _FakeMusicService((String id) => completer.future);

    await tester.pumpWidget(
      _wrap(_overrides(available: true, service: fake),
          const PlaylistPage(playlist: _passedPlaylist)),
    );
    await tester.pump();

    expect(fake.requestedIds, <String>['real-pl-1']);
    expect(find.text('正在加载歌单详情'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('演示曲目'), findsNothing);

    completer.complete(const ServiceResult<ZtPlaylist>.ok(_realPlaylist));
    await tester.pumpAndSettle();

    expect(find.text('正在加载歌单详情'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('真实歌单'), findsOneWidget);
    expect(find.text('真实曲目一'), findsOneWidget);
  });

  testWidgets('接口失败时回退传入歌单并展示失败提示', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      (String id) async =>
          const ServiceResult<ZtPlaylist>.fail('网络超时'),
    );

    await tester.pumpWidget(
      _wrap(_overrides(available: true, service: fake),
          const PlaylistPage(playlist: _passedPlaylist)),
    );
    await tester.pumpAndSettle();

    expect(fake.requestedIds, <String>['real-pl-1']);
    expect(find.text('演示歌单'), findsOneWidget);
    expect(find.text('演示副标题'), findsOneWidget);
    expect(find.text('演示曲目'), findsOneWidget);
    expect(find.text('真实歌单'), findsNothing);
    expect(find.textContaining('歌单详情加载失败，显示演示数据'), findsOneWidget);
    expect(find.textContaining('网络超时'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(PlaylistPage)));
    expect(container.read(playlistDetailProvider).loaded, isTrue);
    expect(container.read(playlistDetailProvider).error, '网络超时');
    expect(container.read(playlistDetailProvider).detail, isNull);
    expect(find.text('播放全部'), findsOneWidget);
  });

  testWidgets('歌单 id 变化时重新拉取并替换展示', (tester) async {
    _useTallViewport(tester);
    final Map<String, ZtPlaylist> byId = <String, ZtPlaylist>{
      '100': const ZtPlaylist(
        id: '100',
        name: '歌单甲',
        subtitle: '甲',
        trackCount: 1,
        coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
        coverLabel: '甲',
        tracks: <ZtTrack>[_realTrackOne],
      ),
      '200': const ZtPlaylist(
        id: '200',
        name: '歌单乙',
        subtitle: '乙',
        trackCount: 1,
        coverColors: <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
        coverLabel: '乙',
        tracks: <ZtTrack>[_realTrackTwo],
      ),
    };
    final fake = _FakeMusicService(
      (String id) async => ServiceResult<ZtPlaylist>.ok(byId[id]!),
    );
    final List<Override> overrides = _overrides(available: true, service: fake);
    const ZtPlaylist passedA = ZtPlaylist(
      id: '100',
      name: '占位甲',
      subtitle: '',
      trackCount: 0,
      coverColors: <Color>[Color(0xFF101010), Color(0xFF000000)],
      coverLabel: '占',
      tracks: <ZtTrack>[],
    );
    const ZtPlaylist passedB = ZtPlaylist(
      id: '200',
      name: '占位乙',
      subtitle: '',
      trackCount: 0,
      coverColors: <Color>[Color(0xFF101010), Color(0xFF000000)],
      coverLabel: '占',
      tracks: <ZtTrack>[],
    );

    await tester.pumpWidget(
      _wrap(overrides, const PlaylistPage(playlist: passedA)),
    );
    await tester.pumpAndSettle();
    expect(fake.requestedIds, <String>['100']);
    expect(find.text('歌单甲'), findsOneWidget);
    expect(find.text('真实曲目一'), findsOneWidget);

    await tester.pumpWidget(
      _wrap(overrides, const PlaylistPage(playlist: passedB)),
    );
    await tester.pumpAndSettle();

    expect(fake.requestedIds, <String>['100', '200']);
    expect(find.text('歌单乙'), findsOneWidget);
    expect(find.text('真实曲目二'), findsOneWidget);
    expect(find.text('歌单甲'), findsNothing);
    expect(find.text('真实曲目一'), findsNothing);
  });
}
