import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/explore_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/feed_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/features/explore/discover_song_row.dart';

const ZtPlaylist _realPlaylist = ZtPlaylist(
  id: 'real-pl-1',
  name: '云端专属歌单',
  subtitle: '来自真实接口',
  trackCount: 18,
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '云',
  tracks: <ZtTrack>[],
);

const ZtTrack _realTrackOne = ZtTrack(
  id: 'real-track-1',
  title: '真实推荐一',
  artist: '测试歌手甲',
  album: '真实专辑',
  duration: '3:30',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '真',
);

const ZtTrack _realTrackTwo = ZtTrack(
  id: 'real-track-2',
  title: '真实推荐二',
  artist: '测试歌手乙',
  album: '真实专辑',
  duration: '4:05',
  coverColors: <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '实',
);

typedef _PersonalizedHandler = Future<ServiceResult<List<ZtPlaylist>>> Function();
typedef _RecommendHandler = Future<ServiceResult<List<ZtTrack>>> Function();

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

/// 假 MusicService：只覆写 personalized / recommendSongs，记录调用次数。
class _FakeMusicService extends MusicService {
  _FakeMusicService({
    required this.onPersonalized,
    required this.onRecommendSongs,
  }) : super(coreRequest: _unusedCoreRequest);

  final _PersonalizedHandler onPersonalized;
  final _RecommendHandler onRecommendSongs;
  int personalizedCalls = 0;
  int recommendCalls = 0;

  @override
  Future<ServiceResult<List<ZtPlaylist>>> personalized() {
    personalizedCalls++;
    return onPersonalized();
  }

  @override
  Future<ServiceResult<List<ZtTrack>>> recommendSongs() {
    recommendCalls++;
    return onRecommendSongs();
  }
}

Widget _wrap({required bool available, MusicService? service}) {
  return ProviderScope(
    overrides: <Override>[
      feedServiceAvailableProvider.overrideWithValue(available),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: ExplorePage()),
    ),
  );
}

/// 默认视口只有 600 高，发现页「新歌速递」在折叠下方；把视口拉高避免依赖滚动。
void _useTallViewport(WidgetTester tester) {
  final Size originalSize = tester.view.physicalSize;
  final double originalRatio = tester.view.devicePixelRatio;
  addTearDown(() {
    tester.view.physicalSize = originalSize;
    tester.view.devicePixelRatio = originalRatio;
  });
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1000, 4000);
}

Finder _trackTileText(String text) => find.descendant(
    of: find.byType(ZtDiscoverSongRow), matching: find.text(text));

void main() {
  testWidgets('服务不可用时显示演示专属歌单与新歌速递', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onPersonalized: () async =>
          const ServiceResult<List<ZtPlaylist>>.ok(<ZtPlaylist>[_realPlaylist]),
      onRecommendSongs: () async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
    );

    await tester.pumpWidget(_wrap(available: false, service: fake));
    await tester.pump();

    expect(fake.personalizedCalls, 0);
    expect(fake.recommendCalls, 0);

    // 顶部 banner 轮播（演示内容）
    expect(find.text('立即聆听'), findsOneWidget);
    expect(find.text('今日精选'), findsOneWidget);
    expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

    // 专属歌单：演示四个卡位，kicker 按原版固定
    expect(find.text('每日推荐'), findsOneWidget);
    expect(find.text('心动模式'), findsOneWidget);
    expect(find.text('漫游模式'), findsOneWidget);
    expect(find.text('私人雷达'), findsOneWidget);
    expect(find.text('DAILY MIX'), findsOneWidget);
    expect(find.text('PERSONAL RADAR'), findsOneWidget);
    expect(find.text('云端专属歌单'), findsNothing);

    // 多元旋律之旅：演示前 6 首
    expect(find.text('多元旋律之旅'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.text('换一批'), findsOneWidget);
    expect(find.byType(ZtDiscoverSongRow), findsNWidgets(6));
    expect(_trackTileText('夜航'), findsOneWidget);
    expect(_trackTileText('风的形状'), findsOneWidget);
    expect(_trackTileText('雾中来信'), findsOneWidget);
    expect(_trackTileText('真实推荐一'), findsNothing);

    // 不回退提示、无加载态
    expect(find.textContaining('已回退演示数据'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('服务可用时用真实歌单与歌曲替换演示项', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onPersonalized: () async =>
          const ServiceResult<List<ZtPlaylist>>.ok(<ZtPlaylist>[_realPlaylist]),
      onRecommendSongs: () async => const ServiceResult<List<ZtTrack>>.ok(
        <ZtTrack>[_realTrackOne, _realTrackTwo],
      ),
    );

    await tester.pumpWidget(_wrap(available: true, service: fake));
    await tester.pumpAndSettle();

    expect(fake.personalizedCalls, 1);
    expect(fake.recommendCalls, 1);

    // 真实个性化歌单只顶掉「每日推荐」卡位，其余三个卡位仍是演示卡片
    expect(find.text('云端专属歌单'), findsOneWidget);
    expect(find.text('每日推荐'), findsNothing);
    expect(find.text('心动模式'), findsOneWidget);
    expect(find.text('漫游模式'), findsOneWidget);
    expect(find.text('私人雷达'), findsOneWidget);

    // 多元旋律之旅填入真实推荐歌曲
    expect(find.byType(ZtDiscoverSongRow), findsNWidgets(2));
    expect(_trackTileText('真实推荐一'), findsOneWidget);
    expect(_trackTileText('真实推荐二'), findsOneWidget);
    expect(_trackTileText('夜航'), findsNothing);

    expect(find.textContaining('已回退演示数据'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // 点击真实歌单写入 openedPlaylistProvider
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ExplorePage)));
    await tester.tap(find.text('云端专属歌单'));
    await tester.pump();
    expect(container.read(openedPlaylistProvider)?.id, 'real-pl-1');
  });

  testWidgets('推荐歌单失败时该区块回退演示、推荐歌曲仍正常显示', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onPersonalized: () async =>
          const ServiceResult<List<ZtPlaylist>>.fail('推荐歌单接口超时'),
      onRecommendSongs: () async => const ServiceResult<List<ZtTrack>>.ok(
        <ZtTrack>[_realTrackOne, _realTrackTwo],
      ),
    );

    await tester.pumpWidget(_wrap(available: true, service: fake));
    await tester.pumpAndSettle();

    // 专属歌单回退演示并给出提示
    expect(find.text('每日推荐'), findsOneWidget);
    expect(find.text('私人雷达'), findsOneWidget);
    expect(find.text('推荐歌单已回退演示数据'), findsOneWidget);
    expect(find.text('推荐歌曲已回退演示数据'), findsNothing);

    // 新歌速递仍显示真实结果
    expect(find.byType(ZtDiscoverSongRow), findsNWidgets(2));
    expect(_trackTileText('真实推荐一'), findsOneWidget);
    expect(_trackTileText('夜航'), findsNothing);

    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ExplorePage)));
    expect(container.read(feedProvider).error, '推荐歌单接口超时');
    expect(container.read(feedProvider).loaded, isTrue);
  });

  testWidgets('加载中显示状态条，完成后替换为真实数据且无残留计时器', (tester) async {
    _useTallViewport(tester);
    final personalizedCompleter = Completer<ServiceResult<List<ZtPlaylist>>>();
    final songsCompleter = Completer<ServiceResult<List<ZtTrack>>>();
    final fake = _FakeMusicService(
      onPersonalized: () => personalizedCompleter.future,
      onRecommendSongs: () => songsCompleter.future,
    );

    await tester.pumpWidget(_wrap(available: true, service: fake));
    await tester.pump();

    expect(find.text('正在加载专属歌单'), findsOneWidget);
    // 新歌区首载显示 6 行骨架，不提前露出演示曲目。
    expect(find.byKey(const ValueKey<String>('discover-skeleton-5')),
        findsOneWidget);
    expect(find.byType(ZtDiscoverSongRow), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsWidgets);

    personalizedCompleter.complete(
      const ServiceResult<List<ZtPlaylist>>.ok(<ZtPlaylist>[_realPlaylist]),
    );
    songsCompleter.complete(
      const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_realTrackOne]),
    );
    await tester.pumpAndSettle();

    expect(find.text('正在加载专属歌单'), findsNothing);
    expect(find.byKey(const ValueKey<String>('discover-skeleton-0')),
        findsNothing);
    expect(find.text('云端专属歌单'), findsOneWidget);
    expect(_trackTileText('真实推荐一'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
