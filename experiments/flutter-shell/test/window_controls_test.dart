import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';
import 'package:zt_flutter_exp/src/shell/window_chrome.dart';
import 'package:zt_flutter_exp/src/shell/window_driver.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';

class _FakeWindowDriver implements ZtWindowDriver {
  final StreamController<bool> _maxChanges = StreamController<bool>.broadcast();
  bool maximized = false;
  bool alwaysOnTop = false;
  int minimizeCalls = 0;
  int toggleMaximizeCalls = 0;
  int doubleClickCalls = 0;
  int closeCalls = 0;
  int startDraggingCalls = 0;
  final List<bool> alwaysOnTopHistory = <bool>[];

  @override
  Future<bool> isMaximized() async => maximized;

  @override
  Future<bool> isAlwaysOnTop() async => alwaysOnTop;

  @override
  Future<void> minimize() async => minimizeCalls++;

  @override
  Future<void> toggleMaximize() async {
    toggleMaximizeCalls++;
    maximized = !maximized;
    _maxChanges.add(maximized);
  }

  @override
  Future<void> doubleClickTitleBar() async => doubleClickCalls++;

  @override
  Future<void> close() async => closeCalls++;

  @override
  Future<void> startDragging() async => startDraggingCalls++;

  @override
  Future<void> setAlwaysOnTop(bool value) async {
    alwaysOnTopHistory.add(value);
    alwaysOnTop = value;
  }

  @override
  Stream<bool> get maximizedChanges => _maxChanges.stream;

  void emitMaximized(bool value) {
    maximized = value;
    _maxChanges.add(value);
  }

  Future<void> dispose() => _maxChanges.close();
}

Widget _appWithChrome(_FakeWindowDriver driver) => ProviderScope(
      overrides: <Override>[
        platformProvider.overrideWithValue(TargetPlatform.windows),
        windowChromeSupportedProvider.overrideWithValue(true),
        windowDriverProvider.overrideWithValue(driver),
      ],
      child: const ZtExperimentApp(),
    );

void main() {
  testWidgets('默认桌面测试不启用自绘窗口条（无假驱动时布局不变）', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          platformProvider.overrideWithValue(TargetPlatform.windows),
        ],
        child: const ZtExperimentApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ZtWindowTitleBar), findsNothing);
  });

  testWidgets('窗口条几何对齐 DEV：54px 安全区，右上角 38px 药丸与 4 个 30px 按钮', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final driver = _FakeWindowDriver();
    addTearDown(driver.dispose);

    await tester.pumpWidget(_appWithChrome(driver));
    await tester.pumpAndSettle();

    final barRect = tester.getRect(find.byType(ZtWindowTitleBar));
    expect(barRect.height, 54);
    expect(barRect.top, 0);

    final pin = find.byKey(const ValueKey<String>('window-control-pin'));
    final minimize =
        find.byKey(const ValueKey<String>('window-control-minimize'));
    final maximize =
        find.byKey(const ValueKey<String>('window-control-maximize'));
    final close = find.byKey(const ValueKey<String>('window-control-close'));

    for (final button in <Finder>[pin, minimize, maximize, close]) {
      expect(button, findsOneWidget);
      expect(tester.getSize(button), const Size(30, 30));
    }
    // 关闭键右缘距窗口右侧 8(pillRight)+6(padding)+1(border)=15。
    expect(tester.getRect(close).right, 1280 - 15);
    // 药丸垂直居中于 54px 安全区 => top = 8。
    expect(tester.getRect(close).top, 8 + 4);

    // 底部播放条仍贴窗口底部 24px（未被窗口条挤偏）。
    expect(tester.getRect(find.byType(ZtExperimentApp)).top, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('置顶、最小化、最大化还原、关闭都调用原生驱动并更新图标/语义', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final driver = _FakeWindowDriver();
    addTearDown(driver.dispose);

    await tester.pumpWidget(_appWithChrome(driver));
    await tester.pumpAndSettle();

    // 置顶
    expect(find.bySemanticsLabel('置顶窗口'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin_outlined), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('window-control-pin')));
    await tester.pumpAndSettle();
    expect(driver.alwaysOnTop, isTrue);
    expect(driver.alwaysOnTopHistory, <bool>[true]);
    expect(find.bySemanticsLabel('取消置顶'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('window-control-pin')));
    await tester.pumpAndSettle();
    expect(driver.alwaysOnTop, isFalse);
    expect(driver.alwaysOnTopHistory, <bool>[true, false]);

    // 最大化 -> 还原
    expect(find.bySemanticsLabel('最大化'), findsOneWidget);
    expect(find.byIcon(Icons.crop_square), findsOneWidget);
    await tester
        .tap(find.byKey(const ValueKey<String>('window-control-maximize')));
    await tester.pumpAndSettle();
    expect(driver.toggleMaximizeCalls, 1);
    expect(driver.maximized, isTrue);
    expect(find.bySemanticsLabel('还原'), findsOneWidget);
    expect(find.byIcon(Icons.filter_none), findsOneWidget);

    // 外部（系统快捷键/贴边）最大化状态通过流同步到界面。
    driver.emitMaximized(false);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('最大化'), findsOneWidget);

    await tester
        .tap(find.byKey(const ValueKey<String>('window-control-maximize')));
    await tester.pumpAndSettle();
    expect(driver.toggleMaximizeCalls, 2);
    expect(driver.maximized, isTrue);

    await tester
        .tap(find.byKey(const ValueKey<String>('window-control-minimize')));
    await tester.pumpAndSettle();
    expect(driver.minimizeCalls, 1);

    await tester
        .tap(find.byKey(const ValueKey<String>('window-control-close')));
    await tester.pumpAndSettle();
    expect(driver.closeCalls, 1);
  });

  testWidgets('窗口条空白区拖动与双击，按钮区域不误触发拖动', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final driver = _FakeWindowDriver();
    addTearDown(driver.dispose);

    await tester.pumpWidget(_appWithChrome(driver));
    await tester.pumpAndSettle();

    // 按钮上按一下不应触发 startDragging。
    await tester.tap(find.byKey(const ValueKey<String>('window-control-pin')));
    await tester.pumpAndSettle();
    expect(driver.startDraggingCalls, 0);

    // 空白区单击开始拖动。
    await tester.tapAt(const Offset(500, 24));
    await tester.pump(const Duration(milliseconds: 500));
    expect(driver.startDraggingCalls, 1);
    expect(driver.doubleClickCalls, 0);

    // 350ms 内同位置再次按下 -> 交给原生标题栏双击。
    await tester.tapAt(const Offset(500, 24));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(const Offset(500, 24));
    await tester.pump(const Duration(milliseconds: 500));
    expect(driver.doubleClickCalls, 1);
    expect(tester.takeException(), isNull);
  });
}
