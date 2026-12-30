import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';

void main() {
  testWidgets('壳子能渲染三个标签页', (tester) async {
    await tester.pumpWidget(const ZtExperimentApp());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);
    expect(find.text('正在播放'), findsOneWidget);
  });

  testWidgets('设置页显示内核检测状态', (tester) async {
    await tester.pumpWidget(const ZtExperimentApp());
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Rust 内核（FFI）'), findsOneWidget);
    // 测试环境没有 zt_core 动态库，应降级为未加载而不是崩溃
    expect(find.text('未加载（仅界面预览）'), findsOneWidget);
  });
}
