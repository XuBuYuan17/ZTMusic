import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';
import 'package:zt_flutter_exp/src/features/search/search_overlay.dart';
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
    expect(find.text('搜索歌曲、歌手或歌单'), findsOneWidget);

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
}
