import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/features/explore/discover_song_row.dart';
import 'package:zt_flutter_exp/src/features/explore/editorial_cards.dart';
import 'package:zt_flutter_exp/src/features/explore/eq_wave.dart';
import 'package:zt_flutter_exp/src/features/explore/song_radio.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/explore_page.dart';
import 'package:zt_flutter_exp/src/state/feed_providers.dart';
import 'package:zt_flutter_exp/src/state/like_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget child, {
  bool reduced = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1200, 4000);
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: <Override>[
      feedServiceAvailableProvider.overrideWithValue(false),
      likeServiceAvailableProvider.overrideWithValue(false),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildZtTheme(Brightness.dark),
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: app!,
        ),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  return mouse;
}

Finder _card(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(ZtEditorialCard));

double _playOpacity(WidgetTester tester, String title) => tester
    .widget<AnimatedOpacity>(
      find.descendant(
        of: _card(title),
        matching: find.byKey(const ValueKey<String>('editorial-play')),
      ),
    )
    .opacity;

Widget _radio({
  required List<ZtTrack> songs,
  ValueChanged<List<ZtTrack>>? onPlayAll,
  Future<void> Function()? onRefresh,
}) =>
    ZtSongRadioModule(
      title: '新歌',
      songs: songs,
      onPlayTrack: (_) {},
      onPlayAll: onPlayAll ?? (_) {},
      onRefresh: onRefresh,
    );

void main() {
  testWidgets('专属歌单：悬停出播放键，播放后常显均衡条，再点暂停', (tester) async {
    final container = await _pump(tester, const ExplorePage());
    final size = tester.getSize(_card('每日推荐'));
    expect(size.width / size.height, closeTo(4 / 5, 0.01));
    expect(_playOpacity(tester, '每日推荐'), 0);

    final mouse = await _mouse(tester);
    await mouse.moveTo(tester.getCenter(_card('每日推荐')));
    await tester.pumpAndSettle();
    expect(_playOpacity(tester, '每日推荐'), 1);

    await tester.tap(find.bySemanticsLabel('播放 每日推荐'));
    await tester.pumpAndSettle();
    expect(
      container.read(playerProvider).queue.map((t) => t.id),
      ztDailyPlaylist.tracks.map((t) => t.id),
    );
    expect(container.read(openedPlaylistProvider), isNull);

    // 鼠标移走后，播放中的卡片仍显示暂停键，其他卡片不显示。
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(_playOpacity(tester, '每日推荐'), 1);
    expect(_playOpacity(tester, '心动模式'), 0);
    expect(
      find.descendant(of: _card('每日推荐'), matching: find.byType(ZtEqWave)),
      findsOneWidget,
    );

    await tester.tap(find.bySemanticsLabel('暂停 每日推荐'));
    await tester.pumpAndSettle();
    expect(container.read(playerProvider).playing, isFalse);
    expect(_playOpacity(tester, '每日推荐'), 0);
  });

  testWidgets('减少动态效果时播放键仍会出现；回车可打开卡片', (tester) async {
    final container = await _pump(tester, const ExplorePage(), reduced: true);
    final mouse = await _mouse(tester);
    await mouse.moveTo(tester.getCenter(_card('私人雷达')));
    await tester.pumpAndSettle();
    expect(_playOpacity(tester, '私人雷达'), 1);

    Focus.of(tester.element(find.text('私人雷达'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(container.read(openedPlaylistProvider)?.id, 'radar');
  });

  testWidgets('播放全部整批入列，换一批切到剩余曲目', (tester) async {
    List<ZtTrack>? played;
    await _pump(
      tester,
      _radio(songs: ztTracks, onPlayAll: (list) => played = list),
    );
    expect(ztTracks.length, greaterThan(6));
    await tester.tap(find.text('播放全部'));
    await tester.pumpAndSettle();
    expect(played!.map((t) => t.id), ztTracks.take(6).map((t) => t.id));

    await tester.tap(find.text('换一批'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    final shown = tester
        .widgetList<ZtDiscoverSongRow>(find.byType(ZtDiscoverSongRow))
        .map((row) => row.track.id);
    expect(shown, ztTracks.skip(6).take(6).map((t) => t.id));
  });

  testWidgets('只有一批时换一批改为重新请求，失败保留当前曲目', (tester) async {
    var calls = 0;
    await _pump(
      tester,
      _radio(
        songs: ztTracks.take(3).toList(),
        onRefresh: () async {
          calls++;
          throw StateError('offline');
        },
      ),
    );
    await tester.tap(find.text('换一批'));
    await tester.tap(find.text('换一批'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(ZtDiscoverSongRow), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('曲目行：悬停显露红心与更多，点红心只切喜欢、不触发播放', (tester) async {
    final track = ztTracks.firstWhere((t) => !t.liked);
    var plays = 0;
    final container = await _pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 320,
          child: ZtDiscoverSongRow(track: track, onPlay: (_) => plays++),
        ),
      ),
    );
    expect(find.bySemanticsLabel('收藏 ${track.title}'), findsNothing);

    final mouse = await _mouse(tester);
    await mouse.moveTo(tester.getCenter(find.byType(ZtDiscoverSongRow)));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('更多操作 ${track.title}'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('收藏 ${track.title}'));
    await tester.pumpAndSettle();
    expect(container.read(likeProvider)[track.id], isTrue);
    expect(plays, 0);

    // 已喜欢：移开鼠标后红心仍显示，更多收起。
    await mouse.moveTo(const Offset(900, 900));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('取消收藏 ${track.title}'), findsOneWidget);
    double opacityOf(IconData icon) => tester
        .widget<AnimatedOpacity>(
          find
              .ancestor(
                of: find.byIcon(icon),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(opacityOf(Icons.favorite), 1);
    expect(opacityOf(Icons.more_horiz), 0);

    await tester.tap(find.text(track.title));
    expect(plays, 1);
  });
}
