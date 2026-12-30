import 'package:flutter/material.dart';

/// 取自 Tauri 版 `src/app.css` 的深浅两套主题变量。
class ZtColors {
  const ZtColors({
    required this.bg,
    required this.surface,
    required this.layer,
    required this.elevated,
    required this.hover,
    required this.active,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentSoft,
    required this.divider,
  });

  final Color bg;
  final Color surface;
  final Color layer;
  final Color elevated;
  final Color hover;
  final Color active;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentSoft;
  final Color divider;

  static const dark = ZtColors(
    bg: Color(0xFF0A0A0A),
    surface: Color(0xFF1A1A1A),
    layer: Color(0xFF141414),
    elevated: Color(0xFF242424),
    hover: Color(0x0FFFFFFF),
    active: Color(0x1AFFFFFF),
    text: Color(0xFFF2F2F7),
    textSecondary: Color(0xFFB4B4BA),
    textTertiary: Color(0xFF96969D),
    accent: Color(0xFFFF3B30),
    accentSoft: Color(0x1FFF3B30),
    divider: Color(0x14FFFFFF),
  );

  static const light = ZtColors(
    bg: Color(0xFFD2D6DF),
    surface: Color(0xFFE7EAF0),
    layer: Color(0xFFDDE1E9),
    elevated: Color(0xFFF1F3F7),
    hover: Color(0x0F0F172A),
    active: Color(0x160F172A),
    text: Color(0xFF1A1B1F),
    textSecondary: Color(0xFF4B4C52),
    textTertiary: Color(0xFF5F6167),
    accent: Color(0xFFE60012),
    accentSoft: Color(0x14E60012),
    divider: Color(0x140F172A),
  );

  static ZtColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

class ZtRadii {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double poster = 22;
}

/// 与 Tauri 版 `utils/layout-mode.ts` 的 `shouldUseMobileLayout` 对齐：
/// Android 固定手持端；桌面 auto 模式下 宽 > 高 用 PC 外壳，否则用手持端外壳。
bool shouldUseMobileLayout({
  required double width,
  required double height,
  bool isAndroid = false,
}) {
  if (isAndroid) return true;
  if (width <= 0 || height <= 0) return false;
  return !(width > height);
}
