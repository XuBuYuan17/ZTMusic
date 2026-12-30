import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';

Widget _app() => const ProviderScope(child: ZtExperimentApp());

void main() {
  group('桌面外壳', () {
    // flutter test 默认把目标平台报成 android（手持端外壳），这里显式指定 Windows。
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.windows);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    testWidgets('桌面外壳渲染侧栏与资料库页', (tester) async {
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('哲听'), findsOneWidget);
      expect(find.text('私人歌单'), findsOneWidget);
      expect(find.text('最近播放'), findsWidgets);
      // 底部播放条存在
      expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
    });

    testWidgets('资料库扇形封面可打开歌单详情', (tester) async {
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(milliseconds: 300));

      // 扇形中间那张（私人雷达）压在最上层，点它不会被相邻封面挡住
      await tester.tap(find.byKey(const ValueKey('fan-cover-radar')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('私人雷达'), findsOneWidget);
      expect(find.text('播放全部'), findsOneWidget);
    });

    testWidgets('设置页显示内核检测状态并可切换主题', (tester) async {
      await tester.pumpWidget(_app());
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Rust 内核（FFI）'), findsOneWidget);
      // 测试环境没有 zt_core 动态库，应降级为未加载而不是崩溃
      expect(find.text('未加载（仅界面预览）'), findsOneWidget);
      expect(find.text('切换主题'), findsOneWidget);
    });
  });

  group('手持端外壳', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    testWidgets('四标签与迷你播放条', (tester) async {
      await tester.pumpWidget(_app());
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
