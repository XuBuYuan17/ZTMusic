import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';
import 'package:zt_flutter_exp/src/features/library/library_desktop.dart';
import 'package:zt_flutter_exp/src/shell/desktop_sidebar.dart';
import 'package:zt_flutter_exp/src/shell/sidebar_drawer.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

Widget _app() => ProviderScope(
      overrides: [platformProvider.overrideWithValue(TargetPlatform.windows)],
      child: const ZtExperimentApp(),
    );

void main() {
  testWidgets('侧拉面板覆盖主区不改变侧栏宽度，支持 Esc、遮罩和面板按钮关闭', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    final sidebar = find.byType(DesktopSidebar);
    final desktop = find.byType(LibraryDesktop);
    expect(tester.getSize(sidebar).width, DesktopSidebar.expandedWidth);
    final Rect before = tester.getRect(desktop);

    await tester.tap(find.byTooltip('打开侧拉面板'));
    await tester.pumpAndSettle();

    expect(find.byType(DesktopSidebar), findsNWidgets(2));
    expect(tester.getSize(sidebar.first).width, DesktopSidebar.expandedWidth);
    expect(tester.getSize(sidebar.last).width, 320);
    expect(tester.getRect(desktop), before, reason: '遮罩层不挤压主区');
    expect(find.text('置顶歌单'), findsNWidgets(2));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSidebar), findsOneWidget);

    await tester.tap(find.byTooltip('打开侧拉面板'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(700, 450));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSidebar), findsOneWidget);

    await tester.tap(find.byTooltip('打开侧拉面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭侧拉面板'));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSidebar), findsOneWidget);

    final container =
        ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    await tester.tap(find.byTooltip('打开侧拉面板'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(DesktopSidebar).last,
      matching: find.byTooltip('设置'),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSidebar), findsOneWidget);
    expect(container.read(activeViewProvider), ZtView.settings);
    expect(tester.takeException(), isNull);
  });

  for (final reduced in <bool>[false, true]) {
    testWidgets('侧拉面板入场动效尊重 reduced motion（reduced=$reduced）', (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          theme: buildZtTheme(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSidebarDrawer(context),
                child: const Text('打开侧拉'),
              ),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('打开侧拉'));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopSidebar), findsOneWidget);
      expect(
        find.ancestor(
          of: find.byKey(sidebarDrawerPanelKey),
          matching: find.byType(SlideTransition),
        ),
        reduced ? findsNothing : findsOneWidget,
      );
      expect(tester.getRect(find.byType(DesktopSidebar)).left, 0);
      expect(tester.takeException(), isNull);
    });
  }
}
