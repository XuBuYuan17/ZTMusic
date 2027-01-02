import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/features/library/library_account_card.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/theme/tokens.dart';

Widget _host({
  required double width,
  int slide = 0,
  ValueChanged<int>? onSlide,
  Brightness brightness = Brightness.dark,
}) {
  return MaterialApp(
    theme: buildZtTheme(brightness),
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          child: LibraryAccountCard(
            slide: slide,
            onSlide: onSlide ?? (_) {},
          ),
        ),
      ),
    ),
  );
}

Future<void> _pumpCard(
  WidgetTester tester, {
  required double width,
  int slide = 0,
  ValueChanged<int>? onSlide,
  Brightness brightness = Brightness.dark,
  bool settle = true,
}) async {
  tester.view.physicalSize = Size(width + 80, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_host(
      width: width, slide: slide, onSlide: onSlide, brightness: brightness));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

void main() {
  testWidgets('窄版纵向：身份 → 统计 → 整宽分段 pill，字号取原版默认档', (tester) async {
    await _pumpCard(tester, width: 420);

    expect(tester.takeException(), isNull);
    // `.account-card h1` 18px、`dt` 11px、头像 64px。
    expect(tester.widget<Text>(find.text(ztProfileName)).style!.fontSize, 18);
    expect(tester.widget<Text>(find.text('累计听歌')).style!.fontSize, 11);
    expect(find.text('Lv.9'), findsOneWidget);
    expect(tester.widget<Text>(find.text(ztProfileTagline)).style!.fontSize, 12);

    final Rect bio = tester.getRect(find.text(ztProfileTagline));
    final Rect statLabel = tester.getRect(find.text('累计听歌'));
    final Rect source = tester.getRect(find.byKey(const ValueKey('library-source-0')));
    expect(statLabel.top, greaterThan(bio.bottom));
    expect(source.top, greaterThan(statLabel.bottom));

    // `.account-card__switcher--mobile .pill { grid-template-columns: 1fr 1fr }`：
    // 卡宽 420 - 2px 边框 - 28px 内边距 - 2px pill 边框 - 8px pill 内边距 = 380 → 每格 190。
    expect(source.width, closeTo(190, 1));
    expect(tester.getSize(find.byKey(const ValueKey('library-source-1'))).width,
        closeTo(190, 1));
    expect(find.text('· 已连接'), findsNothing);
  });

  testWidgets('宽版容器查询：560 起三列横排，820 起再放大一档', (tester) async {
    for (final (width, nameSize, valueSize) in const [
      (600.0, 20.0, 22.0),
      (900.0, 22.0, 26.0),
    ]) {
      await _pumpCard(tester, width: width);
      expect(tester.takeException(), isNull);

      expect(tester.widget<Text>(find.text(ztProfileName)).style!.fontSize,
          nameSize);
      expect(tester.widget<Text>(find.text('累计听歌')).style!.fontSize, 12);
      expect(tester.widget<Text>(find.text('1.5万')).style!.fontSize,
          valueSize);

      // 统计列在身份列右侧，pill 收进身份列底部而不是整宽。
      final Rect name = tester.getRect(find.text(ztProfileName));
      final Rect stats = tester.getRect(find.text('累计听歌'));
      final Rect bio = tester.getRect(find.text(ztProfileTagline));
      final Rect source =
          tester.getRect(find.byKey(const ValueKey('library-source-0')));
      expect(stats.left, greaterThan(name.right));
      expect(source.top, greaterThan(bio.bottom));
      expect(source.right, lessThan(stats.left));

      // `.account-card__plat-state` 只在 is-wider（820+）出现。
      expect(find.text('· 已连接'), width == 900 ? findsOneWidget : findsNothing);
      expect(find.text('· 未连接'), width == 900 ? findsOneWidget : findsNothing);
    }
  });

  testWidgets('分段 pill 换源回调与 B 站未连接资料卡', (tester) async {
    final calls = <int>[];
    await _pumpCard(tester, width: 420, onSlide: calls.add);

    await tester.tap(find.byKey(const ValueKey('library-source-1')));
    await tester.pumpAndSettle();
    expect(calls, [1]);

    await _pumpCard(tester, width: 420, slide: 1, onSlide: calls.add);
    expect(find.text('尚未连接 B 站'), findsOneWidget);
    expect(find.text(ztProfileName), findsNothing);
    expect(find.text('Lv.9'), findsNothing);
    // 名字旁的 B 站角色徽标 + pill 文案。
    expect(find.text('B站'), findsNWidgets(2));
    expect(find.text('连接后可查看 B 站资料、粉丝数据与收藏夹'), findsOneWidget);
    expect(find.text('关注'), findsOneWidget);
    expect(find.text('粉丝'), findsOneWidget);
    expect(find.text('收藏夹'), findsOneWidget);
    expect(find.text('—'), findsNWidgets(3));
    expect(find.text('累计听歌'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('library-source-0')));
    await tester.pumpAndSettle();
    expect(calls, [1, 0]);
  });

  testWidgets('横拖超过 max(44px, 14% 宽) 与 ←/→ 键同样换源', (tester) async {
    final calls = <int>[];
    await _pumpCard(tester, width: 420, onSlide: calls.add);

    // 14% * 420 = 58.8 > 44，向右拖是上一档，已在 0 不重复回调。
    await tester.drag(find.byType(LibraryAccountCard), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);

    await tester.drag(find.byType(LibraryAccountCard), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(calls, [1]);

    // 点一下卡内拿到焦点后 ←/→ 生效。
    await tester.tap(find.text(ztProfileName));
    await tester.pumpAndSettle();
    expect(calls, [1]);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(calls, [1, 1]);
  });

  testWidgets('换源后统计数字从 0 滚动到终值，首帧不滚', (tester) async {
    await _pumpCard(tester, width: 420);
    expect(find.text('220'), findsOneWidget);
    expect(find.text('1.5万'), findsOneWidget);

    await _pumpCard(tester, width: 420, slide: 1, settle: false);
    expect(find.text('220'), findsNothing);
    await tester.pumpAndSettle();

    await _pumpCard(tester, width: 420, slide: 0, settle: false);
    expect(find.text('0'), findsWidgets);
    expect(find.text('0.0万'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('220'), findsOneWidget);
    expect(find.text('1.5万'), findsOneWidget);
  });

  testWidgets('浅色主题走 ZtColors 令牌，不写死 brightness', (tester) async {
    await _pumpCard(tester, width: 900, brightness: Brightness.light);
    expect(tester.takeException(), isNull);
    expect(tester.widget<Text>(find.text(ztProfileName)).style!.color,
        ZtColors.light.text);
    // 当前来源（网易云）用强调色，未选中的 B 站回落次要文字色。
    final Finder active = find.byWidgetPredicate((Widget w) =>
        w is AnimatedDefaultTextStyle &&
        w.style.color == ZtColors.light.accent &&
        w.style.fontWeight == FontWeight.w700);
    expect(
      find.ancestor(of: find.text('网易云'), matching: active),
      findsOneWidget,
    );
    final Finder inactive = find.byWidgetPredicate((Widget w) =>
        w is AnimatedDefaultTextStyle &&
        w.style.color == ZtColors.light.textSecondary);
    expect(find.ancestor(of: find.text('B站'), matching: inactive),
        findsOneWidget);
  });
}
