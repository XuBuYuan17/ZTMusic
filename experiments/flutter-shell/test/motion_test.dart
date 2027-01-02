import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/theme/motion.dart';
import 'package:zt_flutter_exp/src/widgets/pressable.dart';

void main() {
  test('DEV 动效角色与曲线保持独立', () {
    expect(ZtMotion.fast, const Duration(milliseconds: 160));
    expect(ZtMotion.base, const Duration(milliseconds: 240));
    expect(ZtMotion.slow, const Duration(milliseconds: 320));
    expect(ZtMotion.slower, const Duration(milliseconds: 480));
    expect(ZtMotion.press, const Duration(milliseconds: 90));
    expect(ZtMotion.release, const Duration(milliseconds: 280));
    expect(ZtMotion.menu, const Duration(milliseconds: 220));
    expect(ZtMotion.panel, const Duration(milliseconds: 320));
    expect(ZtMotion.page, const Duration(milliseconds: 300));
    expect(ZtMotion.lyrics, const Duration(milliseconds: 480));
    expect(ZtMotion.gestureReturn, const Duration(milliseconds: 360));
    expect(ZtMotion.outExpo, const Cubic(0.22, 1, 0.36, 1));
    expect(ZtMotion.pageCurve, const Cubic(0.2, 0.8, 0.2, 1));
  });

  testWidgets('按压 90ms、松开 280ms，Reduced Motion 关闭缩放', (
    WidgetTester tester,
  ) async {
    for (final bool reduced in <bool>[false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildZtTheme(Brightness.light),
          home: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: ZtPressable(
                  onTap: () {},
                  child: const SizedBox(width: 80, height: 44),
                ),
              ),
            ),
          ),
        ),
      );
      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.byType(ZtPressable)),
      );
      await tester.pump();
      double scale() => tester
          .widget<ScaleTransition>(find.byType(ScaleTransition))
          .scale
          .value;
      await tester.pump(const Duration(milliseconds: 90));
      expect(scale(), reduced ? 1 : 0.97);
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      expect(scale(), reduced ? 1 : greaterThan(0.97));
      await tester.pump(const Duration(milliseconds: 120));
      expect(scale(), 1);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
