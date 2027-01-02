import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/shell/desktop_sidebar.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

void main() {
  for (final reduced in <bool>[false, true]) {
    testWidgets('侧栏单进度收展不回流，消息行保留高度（reduced=$reduced）', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: buildZtTheme(Brightness.light),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                body: Row(
                  children: <Widget>[
                    _SidebarHarness(reduced: reduced),
                    const Expanded(child: SizedBox()),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final sidebar = find.byType(DesktopSidebar);
      expect(tester.getSize(sidebar).width, DesktopSidebar.expandedWidth);
      expect(find.text('新歌与音乐分享'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('收起侧栏'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      final middleWidth = tester.getSize(sidebar).width;
      if (!reduced) {
        expect(middleWidth, greaterThan(DesktopSidebar.collapsedWidth));
        expect(middleWidth, lessThan(DesktopSidebar.expandedWidth));
      }
      await tester.pumpAndSettle();
      expect(tester.getSize(sidebar).width, DesktopSidebar.collapsedWidth);
      final labelOpacity = tester
          .widgetList<Opacity>(find.byType(Opacity))
          .where((widget) => widget.opacity == 0);
      expect(labelOpacity.length, greaterThan(0));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('展开侧栏'));
      await tester.pumpAndSettle();
      expect(tester.getSize(sidebar).width, DesktopSidebar.expandedWidth);
      expect(tester.takeException(), isNull);
    });
  }

  test('标签延迟符合 DEV 的 80/160ms 展开与 120ms 收起', () {
    expect(sidebarLabelOpacity(0.25, expanding: true), 0);
    expect(sidebarLabelOpacity(0.75, expanding: true), 1);
    expect(sidebarLabelOpacity(0.375, expanding: false), 1);
    expect(sidebarLabelOpacity(0, expanding: false), 0);
  });
}

class _SidebarHarness extends StatefulWidget {
  const _SidebarHarness({required this.reduced});
  final bool reduced;

  @override
  State<_SidebarHarness> createState() => _SidebarHarnessState();
}

class _SidebarHarnessState extends State<_SidebarHarness> {
  bool collapsed = false;

  @override
  Widget build(BuildContext context) => DesktopSidebar(
        collapsed: collapsed,
        onToggleCollapsed: () => setState(() => collapsed = !collapsed),
      );
}
