import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';
import 'package:zt_flutter_exp/src/features/library/library_desktop.dart';
import 'package:zt_flutter_exp/src/pages/settings_page.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';

/// 资料库 PC 版外层是 ListView；侧栏自身也有滚动区且排在前面，需限定在资料库桌面页子树内。
Finder get _verticalScrollable => find
    .descendant(
      of: find.byType(LibraryDesktop),
      matching: find.byWidgetPredicate(
        (Widget w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    )
    .first;

/// 设置页的纵向滚动区（侧栏自身也有滚动容器，需限定到设置页子树）。
Finder get _settingsScrollable => find
    .descendant(
      of: find.byType(SettingsPage),
      matching: find.byWidgetPredicate(
        (Widget w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    )
    .first;

/// flutter test 默认把目标平台报成 android，这里通过 platformProvider 指定平台。
Widget _app(TargetPlatform platform) => ProviderScope(
      overrides: [platformProvider.overrideWithValue(platform)],
      child: const ZtExperimentApp(),
    );

void main() {
  group('桌面外壳', () {
    testWidgets('桌面外壳渲染侧栏与资料库页', (tester) async {
      await tester.pumpWidget(_app(TargetPlatform.windows));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(NavigationBar), findsNothing);
      // 折叠图标侧栏：无文字 logo，用首页图标确认 rail 存在
      expect(find.byIcon(Icons.home_outlined), findsOneWidget);
      // 资料库 PC 版内容是长列表：先滚到歌单柜标题与最近播放区
      await tester.scrollUntilVisible(find.text('私人歌单'), 220, scrollable: _verticalScrollable);
      expect(find.text('私人歌单'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('最近播放'), 220, scrollable: _verticalScrollable);
      expect(find.text('最近播放'), findsWidgets);
      // 底部播放条存在
      expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
    });

    testWidgets('资料库扇形封面可打开歌单详情', (tester) async {
      await tester.pumpWidget(_app(TargetPlatform.windows));
      await tester.pump(const Duration(milliseconds: 300));

      // PC 歌单柜默认网格视图，先滚到模式键切到手牌（browse）视图再点扇形封面
      final browse = find.byKey(const ValueKey('library-mode-browse'));
      await tester.scrollUntilVisible(browse, 220, scrollable: _verticalScrollable);
      await tester.pumpAndSettle();
      await tester.tap(browse);
      await tester.pumpAndSettle();
      final cover = find.byKey(const ValueKey('fan-cover-radar'));
      await tester.scrollUntilVisible(cover, 220, scrollable: _verticalScrollable);
      await tester.pumpAndSettle();
      await tester.tap(cover);
      // 等页面切换的 AnimatedSwitcher 完成，旧页面才会移出树
      await tester.pumpAndSettle();

      expect(find.text('私人雷达'), findsOneWidget);
      expect(find.text('播放全部'), findsOneWidget);
    });

    testWidgets('设置页显示内核检测状态并可切换主题', (tester) async {
      await tester.pumpWidget(_app(TargetPlatform.windows));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();

      expect(find.text('外观'), findsOneWidget);
      // Rust 内核卡片在设置分组卡片下方，滚动到可见
      await tester.scrollUntilVisible(
        find.text('Rust 内核（FFI）'),
        240,
        scrollable: _settingsScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('Rust 内核（FFI）'), findsOneWidget);
      // 测试环境没有 zt_core 动态库，应降级为未加载而不是崩溃
      expect(find.text('未加载（仅界面预览）'), findsOneWidget);
      // 主题切换按钮在左侧图标 rail 上（默认深色主题显示月亮图标；设置页内也有同款图标）
      expect(find.byIcon(Icons.dark_mode_outlined), findsWidgets);
    });
  });

  group('手持端外壳', () {
    testWidgets('四标签与迷你播放条', (tester) async {
      await tester.pumpWidget(_app(TargetPlatform.android));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('发现'), findsWidgets);
      expect(find.text('搜索'), findsWidgets);
      expect(find.text('资料库'), findsWidgets);
      expect(find.text('设置'), findsWidgets);
      // 迷你播放条上的播放按钮
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    });
  });
}
