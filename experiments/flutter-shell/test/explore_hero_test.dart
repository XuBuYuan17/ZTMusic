import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:zt_flutter_exp/src/features/explore/explore_hero.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/theme/tokens.dart';

Widget _host(Widget child, {Size size = const Size(1200, 800)}) {
  return MaterialApp(
    theme: buildZtTheme(Brightness.dark),
    home: MediaQuery(
      data: MediaQueryData(size: size),
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: SizedBox(width: 960, child: child),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('桌面轮播对齐 DEV 尺寸：clamp 高度、196x196 右侧封面与按条回调', (tester) async {
    ZtBanner? selected;
    await tester.pumpWidget(
      _host(
        ZtBannerCarousel(
          banners: ztExploreBanners,
          onPlay: () {},
          onSelectBanner: (b) => selected = b,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1200 * 0.24 = 288 ∈ [280, 300]
    expect(tester.getSize(find.byType(ZtBannerCarousel)).height, 288);
    final art = find.byKey(const ValueKey<String>('explore-hero-square-art'));
    expect(art, findsOneWidget);
    expect(tester.getSize(art), const Size(196, 196));

    await tester.tap(find.text('立即聆听'));
    await tester.pumpAndSettle();
    expect(selected?.title, ztExploreBanners.first.title);
  });

  testWidgets('「立即聆听」悬停时实际换成悬停强调色', (tester) async {
    await tester.pumpWidget(
      _host(ZtBannerCarousel(banners: ztExploreBanners, onPlay: () {})),
    );
    await tester.pumpAndSettle();
    Color? background() {
      final box = tester.widget<AnimatedContainer>(
        find.byKey(const ValueKey<String>('explore-hero-action')),
      );
      return (box.decoration! as BoxDecoration).color;
    }

    expect(background(), ZtColors.dark.accent);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.text('立即聆听')));
    await tester.pumpAndSettle();
    expect(background(), ZtColors.dark.accentHover);
  });

  testWidgets('悬停显露「轮播已暂停」并在移出后隐藏；手动暂停移出后保持显示', (tester) async {
    await tester.pumpWidget(
      _host(
        ZtBannerCarousel(
          banners: ztExploreBanners,
          onPlay: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final badgeKey =
        find.byKey(const ValueKey<String>('explore-hero-paused-badge'));
    expect(tester.widget<AnimatedOpacity>(badgeKey).opacity, 0);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    await mouse.moveTo(tester.getCenter(find.byType(ZtBannerCarousel)));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(badgeKey).opacity, 1);

    await mouse.moveTo(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(badgeKey).opacity, 0);

    // 点击手动暂停键后，移开鼠标仍保持暂停提示且图标切换为播放。
    await tester.tap(find.bySemanticsLabel('暂停轮播'));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(badgeKey).opacity, 1);
    expect(find.bySemanticsLabel('继续轮播'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('继续轮播'));
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedOpacity>(badgeKey).opacity, 0);
  });

  testWidgets('横向拖拽、轮播点与方向键可切换精选并置为手动暂停', (tester) async {
    await tester.pumpWidget(
      _host(
        ZtBannerCarousel(
          banners: ztExploreBanners,
          onPlay: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(ztExploreBanners[0].title), findsOneWidget);

    // 左滑切到第 2 条并自动置手动暂停。
    await tester.drag(find.byType(ZtBannerCarousel), const Offset(-140, 0));
    await tester.pumpAndSettle();
    expect(find.text(ztExploreBanners[1].title), findsOneWidget);
    expect(find.bySemanticsLabel('继续轮播'), findsOneWidget);

    // 右滑回到第 1 条。
    await tester.drag(find.byType(ZtBannerCarousel), const Offset(140, 0));
    await tester.pumpAndSettle();
    expect(find.text(ztExploreBanners[0].title), findsOneWidget);

    // 点第 3 个轮播点。
    await tester.tap(
      find.bySemanticsLabel('第 3 项：${ztExploreBanners[2].title}'),
    );
    await tester.pumpAndSettle();
    expect(find.text(ztExploreBanners[2].title), findsOneWidget);

    // 聚焦后按方向键右移循环回第 1 条。
    Focus.of(tester.element(find.text(ztExploreBanners[2].title)))
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text(ztExploreBanners[0].title), findsOneWidget);
  });

  testWidgets('无数据加载态显示骨架占位行', (tester) async {
    await tester.pumpWidget(
      _host(
        ZtBannerCarousel(
          banners: const <ZtBanner>[],
          loading: true,
          onPlay: () {},
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('explore-hero-skeleton')),
      findsOneWidget,
    );
    expect(find.text('今日精选'), findsOneWidget);
  });
}
