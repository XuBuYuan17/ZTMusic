import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/features/library/library_account_card.dart';
import 'package:zt_flutter_exp/src/features/library/library_bento.dart';
import 'package:zt_flutter_exp/src/features/library/library_desktop.dart';
import 'package:zt_flutter_exp/src/features/library/library_track_row.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/theme/tokens.dart';

Widget _desktop(ProviderContainer container,
    {ValueChanged<ZtPlaylist>? onOpen}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: Scaffold(body: LibraryDesktop(onOpenPlaylist: onOpen)),
    ),
  );
}

Finder _desktopScrollable() => find
    .descendant(
        of: find.byType(LibraryDesktop), matching: find.byType(Scrollable))
    .first;

void main() {
  testWidgets('保留个人卡和骨架顺序，播放/打开分开且宿主回调优先', (tester) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final opened = <ZtPlaylist>[];

    await tester.pumpWidget(_desktop(container, onOpen: opened.add));
    await tester.pumpAndSettle();

    expect(find.byType(LibraryAccountCard), findsOneWidget);
    expect(find.byType(LibraryBento), findsOneWidget);
    final accountTop = tester.getTopLeft(find.byType(LibraryAccountCard)).dy;
    final likedTop =
        tester.getTopLeft(find.byKey(const ValueKey('library-liked-card'))).dy;
    final card = find.byKey(const ValueKey('cabinet-card-daily'));
    await tester.scrollUntilVisible(card, 120,
        scrollable: _desktopScrollable());
    await tester.pumpAndSettle();
    // 网格排在收藏横幅之后，并且主题保持基准版的 14/18px 间距体系。
    expect(accountTop, lessThan(likedTop));
    expect(find.text('私人歌单'), findsOneWidget);
    expect(find.text('04'), findsOneWidget);
    expect(find.byKey(const ValueKey('library-bili-guide')), findsOneWidget);

    await tester
        .ensureVisible(find.byKey(const ValueKey('library-liked-play')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-liked-play')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(container.read(playerProvider).queue.length,
        ztLikedPlaylist.tracks.length);
    expect(container.read(playerProvider).playing, isTrue);
    await tester.tap(find.byKey(const ValueKey('library-liked-open')));
    await tester.pumpAndSettle();
    expect(container.read(activeViewProvider), ZtView.liked);
    expect(container.read(openedPlaylistProvider), isNull);
    expect(opened, isEmpty);

    await tester.scrollUntilVisible(card, 120,
        scrollable: _desktopScrollable());
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(opened.single.id, 'daily');
    expect(container.read(openedPlaylistProvider), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('三张快捷入口逐个导航，筛选/网格/手牌共用结果且手牌可横拖选卡', (tester) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final opened = <ZtPlaylist>[];

    await tester.pumpWidget(_desktop(container, onOpen: opened.add));
    await tester.pumpAndSettle();
    for (final (key, view) in const [
      ('library-cloud-open', ZtView.cloudDisk),
      ('library-daily-open', ZtView.dailyHistory),
      ('library-stats-open', ZtView.listeningStats),
    ]) {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
      expect(container.read(activeViewProvider), view);
      expect(container.read(openedPlaylistProvider), isNull);
    }
    expect(opened, isEmpty);

    final groupBili = find.byKey(const ValueKey('library-group-bili'));
    await tester.scrollUntilVisible(groupBili, 180,
        scrollable: _desktopScrollable());
    await tester.tap(groupBili);
    await tester.pumpAndSettle();
    expect(find.text('B 站收藏夹'), findsOneWidget);
    expect(find.byKey(const ValueKey('cabinet-card-daily')), findsNothing);
    expect(find.byKey(const ValueKey('library-bili-connect')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-create-playlist')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('library-group-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cabinet-card-daily')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-mode-browse')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library-hand-stage')), findsOneWidget);
    expect(find.text('私人雷达'), findsOneWidget);

    await tester.drag(
        find.byKey(const ValueKey('library-hand-stage')), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(find.text('漫游模式'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-hand-play')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(container.read(playerProvider).queue.length,
        ztRoamPlaylist.tracks.length);
    await tester.tap(find.byKey(const ValueKey('library-hand-open')));
    await tester.pumpAndSettle();
    expect(opened.last.id, 'roam');
    expect(container.read(openedPlaylistProvider), isNull);

    await tester.tap(find.byKey(const ValueKey('library-hand-dot-0')));
    await tester.pumpAndSettle();
    expect(find.text('每日推荐'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('最近播放行采用 58px 桌面两列结构，暂停保留状态位但标题退出强调色', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final track = ztRecentTracks.first;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildZtTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
              child:
                  SizedBox(width: 600, child: LibraryTrackRow(track: track))),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(LibraryTrackRow)).height, 58);
    expect(find.text('Hi-Res'), findsOneWidget);

    container.read(playerProvider.notifier).playTrack(track);
    await tester.pump();
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget);
    expect(tester.widget<Text>(find.text(track.title)).style!.color,
        ZtColors.dark.accent);

    container.read(playerProvider.notifier).togglePlay();
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(tester.widget<Text>(find.text(track.title)).style!.color,
        ZtColors.dark.text);

    await tester.tap(find.byKey(ValueKey('library-recent-more-${track.id}')));
    await tester.pumpAndSettle();
    expect(find.text('立即播放'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final width in [420.0, 560.0]) {
    testWidgets('${width.toInt()}px 紧凑桌面仍保留三张快捷卡，不溢出且可滚完整页', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(_desktop(container));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final shortcuts = [
        find.byKey(const ValueKey('library-cloud-open')),
        find.byKey(const ValueKey('library-daily-open')),
        find.byKey(const ValueKey('library-stats-open')),
      ];
      for (final shortcut in shortcuts) {
        expect(shortcut, findsOneWidget);
      }
      final rects = shortcuts.map(tester.getRect).toList();
      expect(rects[0].top, closeTo(rects[1].top, 0.5));
      expect(rects[1].top, closeTo(rects[2].top, 0.5));
      expect(rects[0].right, lessThanOrEqualTo(width));
      expect(rects[2].right, lessThanOrEqualTo(width));
      expect(find.text('收藏的每一首歌，都在这里安静地等你。'), findsNothing);

      await tester.scrollUntilVisible(find.text('最近播放'), 200,
          scrollable: _desktopScrollable());
      await tester.pumpAndSettle();
      expect(find.text('最近播放'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
