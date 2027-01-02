import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';
import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_hero.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/shell/desktop_sidebar.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/state/sidebar_pins_provider.dart';

void main() {
  test('置顶歌单默认空、新置顶在前、可取消且忽略空 id', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(sidebarPinsProvider), isEmpty);

    final pins = container.read(sidebarPinsProvider.notifier);
    pins.toggle(ztRadarPlaylist);
    pins.toggle(ztDailyPlaylist);
    expect(container.read(sidebarPinsProvider), ['daily', 'radar']);
    expect(
      container.read(sidebarPlaylistsProvider).map((p) => p.name),
      ['每日推荐', '私人雷达'],
    );

    pins.toggle(ztRadarPlaylist);
    expect(container.read(sidebarPinsProvider), ['daily']);
    pins.toggle(const ZtPlaylist(
      id: '  ',
      name: '无效',
      subtitle: '',
      trackCount: 0,
      coverColors: [Colors.grey, Colors.black],
      coverLabel: '空',
      tracks: [],
    ));
    expect(container.read(sidebarPinsProvider), ['daily']);
  });

  testWidgets('歌单操作可置顶和取消置顶，侧栏与侧拉面板都可打开置顶歌单', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [platformProvider.overrideWithValue(TargetPlatform.windows)],
      child: const ZtExperimentApp(),
    ));
    await tester.pumpAndSettle();
    final container =
        ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    final mainSidebar = find.byType(DesktopSidebar).first;
    expect(
      find.descendant(of: mainSidebar, matching: find.text('置顶歌单')),
      findsOneWidget,
    );

    container.read(openedPlaylistProvider.notifier).state = ztRadarPlaylist;
    await tester.pumpAndSettle();
    Future<void> openMore() async {
      await tester.tap(find.descendant(
        of: find.byType(PlaylistHero),
        matching: find.byIcon(Icons.more_vert),
      ));
      await tester.pumpAndSettle();
    }

    await openMore();
    await tester.tap(find.text('置顶到侧栏'));
    await tester.pumpAndSettle();
    expect(container.read(sidebarPinsProvider), ['radar']);
    final pinnedRow =
        find.descendant(of: mainSidebar, matching: find.text('私人雷达'));
    expect(pinnedRow, findsOneWidget);

    container.read(activeViewProvider.notifier).state = ZtView.search;
    container.read(openedPlaylistProvider.notifier).state = null;
    await tester.pumpAndSettle();
    await tester.ensureVisible(pinnedRow);
    await tester.pumpAndSettle();
    await tester.tap(pinnedRow);
    await tester.pumpAndSettle();
    expect(container.read(activeViewProvider), ZtView.library);
    expect(container.read(openedPlaylistProvider)?.id, 'radar');

    await tester.tap(find.byTooltip('打开侧拉面板'));
    await tester.pumpAndSettle();
    final drawer = find.byType(DesktopSidebar).last;
    final drawerPin = find.descendant(of: drawer, matching: find.text('私人雷达'));
    await tester.ensureVisible(drawerPin);
    await tester.pumpAndSettle();
    await tester.tap(drawerPin);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSidebar), findsOneWidget);
    expect(container.read(openedPlaylistProvider)?.id, 'radar');

    await openMore();
    expect(find.text('取消置顶'), findsOneWidget);
    await tester.tap(find.text('取消置顶'));
    await tester.pumpAndSettle();
    expect(container.read(sidebarPinsProvider), isEmpty);
    expect(
      find.descendant(of: mainSidebar, matching: find.text('私人雷达')),
      findsNothing,
    );
    await openMore();
    expect(find.text('置顶到侧栏'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
