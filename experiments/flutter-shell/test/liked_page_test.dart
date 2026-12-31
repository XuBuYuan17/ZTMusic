import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/liked_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/liked_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/widgets/track_tile.dart';

const ZtTrack _realTrackOne = ZtTrack(
  id: 'real-like-1',
  title: '真实的喜欢一',
  artist: '测试歌手甲',
  album: '真实专辑',
  duration: '3:21',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '真',
);

const ZtTrack _realTrackTwo = ZtTrack(
  id: 'real-like-2',
  title: '真实的喜欢二',
  artist: '测试歌手乙',
  album: '真实专辑',
  duration: '4:02',
  coverColors: <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '实',
);

typedef _LikelistHandler = Future<ServiceResult<List<String>>> Function(String uid);
typedef _SongDetailHandler = Future<ServiceResult<List<ZtTrack>>> Function(List<String> ids);

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

/// 假 MusicService：只覆写 likelist / songDetail，记录调用参数。
class _FakeMusicService extends MusicService {
  _FakeMusicService({
    required this.onLikelist,
    required this.onSongDetail,
  }) : super(coreRequest: _unusedCoreRequest);

  final _LikelistHandler onLikelist;
  final _SongDetailHandler onSongDetail;
  final List<String> likelistUids = <String>[];
  final List<List<String>> detailIds = <List<String>>[];

  @override
  Future<ServiceResult<List<String>>> likelist(String uid) {
    likelistUids.add(uid);
    return onLikelist(uid);
  }

  @override
  Future<ServiceResult<List<ZtTrack>>> songDetail(List<String> ids) {
    detailIds.add(ids);
    return onSongDetail(ids);
  }
}

class _FixedAccountController extends AccountController {
  _FixedAccountController(this.fixed);

  final AccountState fixed;

  @override
  AccountState build() => fixed;
}

Widget _wrap({
  required bool available,
  MusicService? service,
  AccountState account = const AccountState(),
}) {
  return ProviderScope(
    overrides: <Override>[
      likedServiceAvailableProvider.overrideWithValue(available),
      accountProvider.overrideWith(() => _FixedAccountController(account)),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: LikedPage()),
    ),
  );
}

const AccountState _loggedIn = AccountState(loggedIn: true, uid: '42');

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

void main() {
  testWidgets('服务不可用时渲染演示喜欢列表且不调用接口', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onLikelist: (String uid) async =>
          const ServiceResult<List<String>>.ok(<String>['real-like-1']),
      onSongDetail: (List<String> ids) async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
    );

    await tester.pumpWidget(_wrap(available: false, service: fake));
    await tester.pumpAndSettle();

    expect(fake.likelistUids, isEmpty);
    expect(fake.detailIds, isEmpty);

    expect(find.text('FAVORITES'), findsOneWidget);
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);
    expect(find.byType(TrackTile), findsNWidgets(ztLikedPlaylist.tracks.length));
    expect(_trackTileText('夜航'), findsOneWidget);
    expect(_trackTileText('真实的喜欢一'), findsNothing);
    expect(find.textContaining('已回退演示数据'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('服务可用且已登录时显示真实曲目并替换演示', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onLikelist: (String uid) async =>
          const ServiceResult<List<String>>.ok(<String>['real-like-1', 'real-like-2']),
      onSongDetail: (List<String> ids) async => const ServiceResult<List<ZtTrack>>.ok(
        <ZtTrack>[_realTrackOne, _realTrackTwo],
      ),
    );

    await tester.pumpWidget(
      _wrap(available: true, service: fake, account: _loggedIn),
    );
    await tester.pumpAndSettle();

    expect(fake.likelistUids, <String>['42']);
    expect(fake.detailIds, <List<String>>[
      <String>['real-like-1', 'real-like-2'],
    ]);

    expect(find.byType(TrackTile), findsNWidgets(2));
    expect(_trackTileText('真实的喜欢一'), findsOneWidget);
    expect(_trackTileText('真实的喜欢二'), findsOneWidget);
    expect(_trackTileText('夜航'), findsNothing);
    expect(find.textContaining('2 首歌曲'), findsOneWidget);
    expect(find.text('歌曲 2 首'), findsOneWidget);
    expect(find.textContaining('已回退演示数据'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // 播放按钮播真实列表第一首
    await tester.tap(find.text('播放'));
    await tester.pump();
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(LikedPage)));
    expect(container.read(playerProvider).track.id, 'real-like-1');
  });

  testWidgets('未登录时不请求接口并回退演示数据', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onLikelist: (String uid) async =>
          const ServiceResult<List<String>>.ok(<String>['real-like-1']),
      onSongDetail: (List<String> ids) async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
    );

    await tester.pumpWidget(_wrap(available: true, service: fake));
    await tester.pumpAndSettle();

    expect(fake.likelistUids, isEmpty);
    expect(fake.detailIds, isEmpty);
    expect(find.text('FAVORITES'), findsOneWidget);
    expect(find.text('登录后查看我喜欢的音乐 · 已回退演示数据'), findsOneWidget);
    expect(_trackTileText('真实的喜欢一'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(LikedPage)));
    expect(container.read(likedProvider).loaded, isTrue);
    expect(container.read(likedProvider).error, '登录后查看我喜欢的音乐');
  });

  testWidgets('接口失败时回退演示数据并记录错误', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onLikelist: (String uid) async =>
          const ServiceResult<List<String>>.fail('喜欢列表超时'),
      onSongDetail: (List<String> ids) async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
    );

    await tester.pumpWidget(
      _wrap(available: true, service: fake, account: _loggedIn),
    );
    await tester.pumpAndSettle();

    expect(fake.likelistUids, <String>['42']);
    expect(fake.detailIds, isEmpty);
    expect(find.text('FAVORITES'), findsOneWidget);
    expect(find.text('喜欢列表超时 · 已回退演示数据'), findsOneWidget);
    expect(_trackTileText('夜航'), findsOneWidget);
    expect(_trackTileText('真实的喜欢一'), findsNothing);

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(LikedPage)));
    expect(container.read(likedProvider).loaded, isTrue);
    expect(container.read(likedProvider).error, '喜欢列表超时');
    expect(container.read(likedProvider).tracks, isEmpty);
  });

  testWidgets('加载中显示状态条，完成后替换为真实曲目且无残留计时器', (tester) async {
    _useTallViewport(tester);
    final completer = Completer<ServiceResult<List<String>>>();
    final fake = _FakeMusicService(
      onLikelist: (String uid) => completer.future,
      onSongDetail: (List<String> ids) async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
    );

    await tester.pumpWidget(
      _wrap(available: true, service: fake, account: _loggedIn),
    );
    await tester.pump();

    expect(find.text('正在加载我喜欢的音乐'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('FAVORITES'), findsNothing);

    completer.complete(
      const ServiceResult<List<String>>.ok(<String>['real-like-1']),
    );
    await tester.pumpAndSettle();

    expect(find.text('正在加载我喜欢的音乐'), findsNothing);
    expect(find.text('FAVORITES'), findsOneWidget);
    expect(_trackTileText('真实的喜欢一'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('喜欢列表为空时回退演示数据且不请求歌曲详情', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onLikelist: (String uid) async =>
          const ServiceResult<List<String>>.ok(<String>[]),
      onSongDetail: (List<String> ids) async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
    );

    await tester.pumpWidget(
      _wrap(available: true, service: fake, account: _loggedIn),
    );
    await tester.pumpAndSettle();

    expect(fake.likelistUids, <String>['42']);
    expect(fake.detailIds, isEmpty);
    expect(find.text('喜欢列表为空，已回退演示数据'), findsOneWidget);
    expect(_trackTileText('夜航'), findsOneWidget);
    expect(_trackTileText('真实的喜欢一'), findsNothing);
  });
}
