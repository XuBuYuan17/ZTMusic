import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app.dart';
import 'package:zt_flutter_exp/src/shell/desktop_sidebar.dart';
import 'package:zt_flutter_exp/src/shell/player_bar.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/motion.dart';
import 'package:zt_flutter_exp/src/theme/tokens.dart';
import 'package:zt_flutter_exp/src/widgets/page_title.dart';

Future<ProviderContainer> _desktop(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [platformProvider.overrideWithValue(TargetPlatform.windows)],
    child: const ZtExperimentApp(),
  ));
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(DesktopSidebar)));
}

void main() {
  testWidgets('桌面主壳、侧栏、播放条与页头同步插值，中途反向从当前帧开始', (tester) async {
    final container = await _desktop(tester);
    final mode = container.read(themeModeProvider.notifier);
    ZtColors palette() =>
        ZtColors.of(tester.element(find.byType(DesktopSidebar)));
    expect(palette(), same(ZtColors.dark));
    mode.state = ThemeMode.light;
    await tester.pump();
    await tester.pump(ZtMotion.slower ~/ 2);

    final t = ZtMotion.inOut.transform(0.5);
    final colors = palette();
    expect(colors.bg, Color.lerp(ZtColors.dark.bg, ZtColors.light.bg, t));
    expect(colors.accentSoft,
        Color.lerp(ZtColors.dark.accentSoft, ZtColors.light.accentSoft, t));
    expect(tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor,
        colors.bg);
    final title = find.descendant(
      of: find.byType(ZtPageTitle),
      matching: find.byType(Text),
    );
    expect(tester.widget<Text>(title.first).style!.color,
        Color.lerp(ZtColors.dark.text, ZtColors.light.text, t));
    final filter = tester.widget<BackdropFilter>(find.descendant(
      of: find.byType(PlayerBar),
      matching: find.byType(BackdropFilter),
    ));
    final glass = (filter.child! as DecoratedBox).decoration as BoxDecoration;
    expect(glass.color,
        Color.lerp(const Color(0xF71C1C1E), const Color(0xF7FAF9F7), t));

    mode.state = ThemeMode.dark;
    await tester.pump();
    expect(palette().bg, colors.bg);
    await tester.pump(ZtMotion.slower ~/ 2);
    expect(palette().bg, Color.lerp(colors.bg, ZtColors.dark.bg, t));
    await tester.pumpAndSettle();
    expect(palette(), same(ZtColors.dark));
  });

  testWidgets('减少动态效果时首帧即切换完整主题', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final container = await _desktop(tester);
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      container.read(themeModeProvider.notifier).state = mode;
      await tester.pump();
      final context = tester.element(find.byType(PlayerBar));
      expect(ZtColors.of(context),
          same(mode == ThemeMode.light ? ZtColors.light : ZtColors.dark));
    }
  });
}
