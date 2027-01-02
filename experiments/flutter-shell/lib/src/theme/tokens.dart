import 'package:flutter/material.dart';

/// 取自 `origin/DEV:src/app.css`（DEV `f1d159ff`）的深浅两套主题变量。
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
    required this.textDisabled,
    required this.accent,
    required this.accentHover,
    required this.accentSoft,
    required this.accentSoftHover,
    required this.divider,
    required this.borderStrong,
    required this.danger,
    required this.dangerHover,
    required this.accentGradientStart,
    required this.accentGradientEnd,
  });

  /// `--bg`
  final Color bg;

  /// `--bg-surface`
  final Color surface;

  /// `--bg-layer`
  final Color layer;

  /// `--bg-elevated`
  final Color elevated;

  /// `--bg-hover`
  final Color hover;

  /// `--bg-active`
  final Color active;
  final Color text;
  final Color textSecondary;
  final Color textTertiary;
  final Color textDisabled;
  final Color accent;
  final Color accentHover;

  /// `--accent-bg`
  final Color accentSoft;

  /// `--accent-bg-hover`
  final Color accentSoftHover;

  /// `--border`
  final Color divider;

  /// `--border-strong`
  final Color borderStrong;
  final Color danger;
  final Color dangerHover;

  /// `--accent-gradient`（135deg）
  final Color accentGradientStart;
  final Color accentGradientEnd;

  static const dark = ZtColors(
    bg: Color(0xFF0B0B0C),
    surface: Color(0xFF1C1C1E),
    layer: Color(0xFF151516),
    elevated: Color(0xFF2C2C2E),
    hover: Color(0x0FFFFFFF),
    active: Color(0x1AFFFFFF),
    text: Color(0xFFF5F5F7),
    textSecondary: Color(0xFFA1A1A6),
    textTertiary: Color(0xFF8E8E93),
    textDisabled: Color(0xFF48484A),
    accent: Color(0xFFE5484D),
    accentHover: Color(0xFFF06A6E),
    accentSoft: Color(0x24E5484D),
    accentSoftHover: Color(0x38E5484D),
    divider: Color(0x1AFFFFFF),
    borderStrong: Color(0x2EFFFFFF),
    danger: Color(0xFFE5484D),
    dangerHover: Color(0xFFF06A6E),
    accentGradientStart: Color(0xFFE5484D),
    accentGradientEnd: Color(0xFFC82528),
  );

  static const light = ZtColors(
    bg: Color(0xFFE9E8E5),
    surface: Color(0xFFF5F4F1),
    layer: Color(0xFFE4E2DE),
    elevated: Color(0xFFFDFCFA),
    hover: Color(0x0D1D1D1F),
    active: Color(0x141D1D1F),
    text: Color(0xFF1D1D1F),
    textSecondary: Color(0xFF56565B),
    textTertiary: Color(0xFF6E6E73),
    textDisabled: Color(0xFFA1A1A6),
    accent: Color(0xFFC82528),
    accentHover: Color(0xFFA91E21),
    accentSoft: Color(0x12C82528),
    accentSoftHover: Color(0x1FC82528),
    divider: Color(0x1A1D1D1F),
    borderStrong: Color(0x2E1D1D1F),
    danger: Color(0xFFC8372D),
    dangerHover: Color(0xFFA92A22),
    accentGradientStart: Color(0xFFD54A45),
    accentGradientEnd: Color(0xFFB01F22),
  );

  static ZtColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

class ZtRadii {
  /// `--radius-xs`
  static const double xs = 6;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;

  /// `--radius-editorial`
  static const double editorial = 18;
  static const double xl = 20;
  static const double poster = 22;
}

/// `--shadow-sm / md / lg / xl`（CSS 的两层阴影：投影 + 亮色主题的 1px 描边环）。
class ZtShadows {
  static List<BoxShadow> sm({required bool dark}) => dark
      ? const <BoxShadow>[
          BoxShadow(
            color: Color(0x3D000000),
            offset: Offset(0, 1),
            blurRadius: 2,
          ),
        ]
      : const <BoxShadow>[
          BoxShadow(
            color: Color(0x0D141416),
            offset: Offset(0, 1),
            blurRadius: 2,
          ),
          BoxShadow(color: Color(0x0A141416), spreadRadius: 1),
        ];

  static List<BoxShadow> md({required bool dark}) => dark
      ? const <BoxShadow>[
          BoxShadow(
            color: Color(0x52000000),
            offset: Offset(0, 6),
            blurRadius: 18,
          ),
        ]
      : const <BoxShadow>[
          BoxShadow(
            color: Color(0x0F141416),
            offset: Offset(0, 6),
            blurRadius: 18,
          ),
          BoxShadow(color: Color(0x0A141416), spreadRadius: 1),
        ];

  static List<BoxShadow> lg({required bool dark}) => dark
      ? const <BoxShadow>[
          BoxShadow(
            color: Color(0x66000000),
            offset: Offset(0, 12),
            blurRadius: 32,
          ),
        ]
      : const <BoxShadow>[
          BoxShadow(
            color: Color(0x14141416),
            offset: Offset(0, 12),
            blurRadius: 32,
          ),
          BoxShadow(color: Color(0x0A141416), spreadRadius: 1),
        ];

  static List<BoxShadow> xl({required bool dark}) => dark
      ? const <BoxShadow>[
          BoxShadow(
            color: Color(0x80000000),
            offset: Offset(0, 20),
            blurRadius: 48,
          ),
        ]
      : const <BoxShadow>[
          BoxShadow(
            color: Color(0x1A141416),
            offset: Offset(0, 20),
            blurRadius: 48,
          ),
          BoxShadow(color: Color(0x0A141416), spreadRadius: 1),
        ];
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
