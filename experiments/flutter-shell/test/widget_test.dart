import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';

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
      expect(find.text('哲听'), findsOneWidget);
      expect(find.text('私人歌单'), findsOneWidget);
      expect(find.text('最近播放'), findsWidgets);
      // 底部播放条存在
      expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
    });

    testWidgets('资料库扇形封面可打开歌单详情', (tester) async {
      await tester.pumpWidget(_app(TargetPlatform.windows));
      await tester.pump(const Duration(milliseconds: 300));

      // 扇形中间那张（私人雷达）压在最上层，点它不会被相邻封面挡住
      await tester.tap(find.byKey(const ValueKey('fan-cover-radar')));
      await tester.pump(const Duration(milliseconds: 300));
      // 再 pump 一帧让 AnimatedSwitcher 移除旧页面
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('私人雷达'), findsOneWidget);
      expect(find.text('播放全部'), findsOneWidget);
    });

    testWidgets('设置页显示内核检测状态并可切换主题', (tester) async {
      await tester.pumpWidget(_app(TargetPlatform.windows));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('外观与主题'), findsOneWidget);
      // Rust 内核卡片在设置入口卡片下方，滚动到可见
      await tester.drag(find.byType(ListView).last, const Offset(0, -320));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Rust 内核（FFI）'), findsOneWidget);
      // 测试环境没有 zt_core 动态库，应降级为未加载而不是崩溃
      expect(find.text('未加载（仅界面预览）'), findsOneWidget);
      expect(find.text('切换主题'), findsOneWidget);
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
