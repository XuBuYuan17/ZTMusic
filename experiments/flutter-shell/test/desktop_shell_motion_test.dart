import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';
import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/features/messages/chat_page.dart';
import 'package:zt_flutter_exp/src/features/search/search_overlay.dart';
import 'package:zt_flutter_exp/src/pages/messages_page.dart';
import 'package:zt_flutter_exp/src/pages/playlist_page.dart';
import 'package:zt_flutter_exp/src/features/library/library_desktop.dart';
import 'package:zt_flutter_exp/src/shell/desktop_sidebar.dart';
import 'package:zt_flutter_exp/src/shell/player_bar.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';

Widget _desktopApp() => ProviderScope(
      overrides: [platformProvider.overrideWithValue(TargetPlatform.windows)],
      child: const ZtExperimentApp(),
    );

void main() {
  testWidgets('紧凑桌面保持 rail、贴底播放条和共享搜索快捷键', (tester) async {
    tester.view.physicalSize = const Size(1020, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final SemanticsHandle semantics = tester.ensureSemantics();

    await tester.pumpWidget(_desktopApp());
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byType(DesktopSidebar)).width,
        DesktopSidebar.collapsedWidth);
    final Rect compactBar = tester.getRect(find.byType(PlayerBar));
    expect(compactBar.bottom, 800);
    expect(compactBar.left, greaterThan(DesktopSidebar.collapsedWidth));

    // 使用真实指针验证侧栏切换，随后验证焦点不再阻断共享搜索快捷键。
    await tester.tapAt(const Offset(28, 32));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    expect(
      tester.getSize(find.byType(DesktopSidebar)).width,
      inExclusiveRange(
        DesktopSidebar.collapsedWidth,
        DesktopSidebar.expandedWidth,
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.byType(SearchOverlay), findsOneWidget);
    expect(find.text('搜索歌曲、歌手或歌单（网易云 · B站）'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SearchOverlay), findsNothing);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(1440, 900);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(PlayerBar)).bottom, 900 - 24);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('详情切换保留资料库来源状态与滚动，隐藏页不参与命中或语义', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final SemanticsHandle semantics = tester.ensureSemantics();
    await tester.pumpWidget(_desktopApp());
    await tester.pumpAndSettle();
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    final Finder libraryList = find.descendant(
      of: find.byKey(
        const PageStorageKey('library-desktop'),
        skipOffstage: false,
      ),
      matching: find.byType(Scrollable),
      skipOffstage: false,
    );
    final State sourceState = tester.state(find.byType(LibraryDesktop));

    final Finder dailyCard = find.descendant(
      of: find.byType(LibraryDesktop),
      matching: find.text('每日推荐'),
    );
    await tester.ensureVisible(dailyCard);
    await tester.pumpAndSettle();
    // 外层悬浮播放条不计入 ensureVisible；把卡片再抬到它上方。
    await tester.drag(libraryList, const Offset(0, -120));
    await tester.pumpAndSettle();
    final ScrollableState listScroll = tester.state(libraryList);
    final double savedOffset = listScroll.position.pixels;
    expect(savedOffset, greaterThan(0));
    final Offset hiddenHitPoint = tester.getCenter(dailyCard);

    await tester.tap(dailyCard);
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistPage), findsOneWidget);
    expect(container.read(openedPlaylistProvider)?.id, 'daily');
    expect(tester.state(find.byType(LibraryDesktop, skipOffstage: false)),
        same(sourceState));
    expect(listScroll.mounted, isTrue);
    expect(listScroll.position.pixels, savedOffset);
    final Finder hiddenSource =
        find.byType(LibraryDesktop, skipOffstage: false);
    expect(
      tester
          .widget<Offstage>(
            find
                .ancestor(of: hiddenSource, matching: find.byType(Offstage))
                .first,
          )
          .offstage,
      isTrue,
    );
    expect(
      tester
          .widget<ExcludeFocus>(
            find
                .ancestor(
                  of: hiddenSource,
                  matching: find.byType(ExcludeFocus, skipOffstage: false),
                )
                .first,
          )
          .excluding,
      isTrue,
    );
    expect(
      tester
          .widget<ExcludeSemantics>(
            find
                .ancestor(
                  of: hiddenSource,
                  matching: find.byType(ExcludeSemantics, skipOffstage: false),
                )
                .first,
          )
          .excluding,
      isTrue,
    );
    expect(
      find.descendant(
        of: hiddenSource,
        matching: find.bySemanticsLabel(RegExp('资料库')),
      ),
      findsNothing,
    );
    await tester.tapAt(hiddenHitPoint);
    await tester.pumpAndSettle();
    expect(container.read(openedPlaylistProvider)?.id, 'daily');

    container.read(openedPlaylistProvider.notifier).state = ztRoamPlaylist;
    await tester.pumpAndSettle();
    expect(find.text('漫游模式'), findsOneWidget);
    expect(tester.state(hiddenSource), same(sourceState));
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistPage), findsNothing);
    expect(tester.state(find.byType(LibraryDesktop)), same(sourceState));
    expect(listScroll.position.pixels, savedOffset);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('聊天详情按对象重建输入状态，返回后保留来源消息页', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final SemanticsHandle semantics = tester.ensureSemantics();
    await tester.pumpWidget(_desktopApp());
    await tester.pumpAndSettle();
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    container.read(activeViewProvider.notifier).state = ZtView.messages;
    await tester.pumpAndSettle();
    container.read(openedChatProvider.notifier).state = '岑野';
    await tester.pumpAndSettle();
    final State sourceState = tester.state(
      find.byType(MessagesPage, skipOffstage: false),
    );

    await tester.enterText(find.byType(TextField), '只发给岑野的草稿');
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(find.text('只发给岑野的草稿'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('刷新通知')), findsNothing);
    container.read(openedChatProvider.notifier).state = '另一位朋友';
    await tester.pumpAndSettle();
    expect(find.text('另一位朋友'), findsOneWidget);
    expect(find.text('只发给岑野的草稿'), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    expect(tester.state(find.byType(MessagesPage, skipOffstage: false)),
        same(sourceState));

    await tester.enterText(find.byType(TextField), '第二位对象的草稿');
    await tester.pump();
    container.read(openedChatProvider.notifier).state = null;
    await tester.pumpAndSettle();
    expect(find.byType(ChatPage), findsNothing);
    expect(tester.state(find.byType(MessagesPage)), same(sourceState));
    expect(
      find.descendant(
        of: find.byType(MessagesPage),
        matching: find.text('查看新歌提醒、系统通知与音乐分享'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}
