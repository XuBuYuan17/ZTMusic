import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';

Widget _app() => const ProviderScope(child: ZtExperimentApp());

void main() {
  testWidgets('桌面外壳渲染侧栏与资料库页', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('哲听'), findsOneWidget);
    expect(find.text('私人歌单'), findsOneWidget);
    expect(find.text('最近播放'), findsWidgets);
    // 底部播放条存在
    expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
  });

  testWidgets('资料库扇形封面可打开歌单详情', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.text('喜'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('我喜欢的音乐'), findsOneWidget);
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
}
