import 'package:flutter/material.dart';

/// 动效角色：逐项取自 `origin/DEV:src/app.css` 与 `lib/app/motion-tokens.ts`。
/// 不把不同表面强行压成同一时长；组件只引用语义角色，不写死 CSS 数值。
abstract final class ZtMotion {
  // app.css：--dur-fast / --dur-base / --dur-slow / --dur-slower。
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration base = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 320);
  static const Duration slower = Duration(milliseconds: 480);

  /// 移动端 tab 的原生时长；保留旧引用名，避免把日历组件误套 PC 时长。
  static const Duration medium = Duration(milliseconds: 260);

  // desktopMotionTiming：desktop-motion.ts 会在菜单退出时用 180ms。
  static const Duration press = Duration(milliseconds: 90);
  static const Duration release = Duration(milliseconds: 280);
  static const Duration menu = Duration(milliseconds: 220);
  static const Duration menuExit = Duration(milliseconds: 180);
  static const Duration panel = Duration(milliseconds: 320);
  static const Duration panelExit = Duration(milliseconds: 220);
  static const Duration page = Duration(milliseconds: 300);
  static const Duration lyrics = Duration(milliseconds: 480);
  static const Duration gestureReturn = Duration(milliseconds: 360);
  static const Duration sidebarIndicator = Duration(milliseconds: 280);
  static const Duration sidebarIconPress = Duration(milliseconds: 180);
  static const Duration pageReduced = Duration(milliseconds: 100);

  // mobileSheetTiming。
  static const Duration sheetEnter = Duration(milliseconds: 420);
  static const Duration sheetExit = Duration(milliseconds: 300);
  static const Duration sheetBackdrop = Duration(milliseconds: 240);

  // app.css：--ease-*。
  static const Curve standard = Cubic(0.25, 0.46, 0.45, 0.94);
  static const Curve outExpo = Cubic(0.22, 1, 0.36, 1);
  static const Curve inOut = Cubic(0.4, 0, 0.2, 1);
  static const Curve emphasized = Cubic(0.32, 0, 0.38, 1);
  static const Curve exit = Cubic(0.4, 0, 0.8, 1);
  static const Curve spring = outExpo;
  static const Curve springSoft = outExpo;

  // desktop-motion.ts：页面、面板与手势使用各自的曲线。
  static const Curve pageCurve = Cubic(0.2, 0.8, 0.2, 1);
  static const Curve panelEnter = Cubic(0.2, 0, 0, 1);
  static const Curve panelExitCurve = Cubic(0.32, 0, 0.2, 1);
  static const Curve gestureReturnCurve = Cubic(0.22, 0.8, 0.2, 1);

  static const Curve pressCurve = Curves.easeOut;
  static const Curve releaseCurve = outExpo;
  static const double pressScale = 0.97;
  static const double cardPressScale = 0.985;
  static const double pageOffset = 16;
  static const double pageInitialOpacity = 0.3;

  /// Reduced-motion 对齐 CSS 全局 .01ms；页面按 desktop-motion 保留 100ms 淡入。
  static Duration effective(BuildContext context, Duration duration) {
    return reduced(context) ? Duration.zero : duration;
  }

  static bool reduced(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);
}
