import 'package:flutter/material.dart';

import '../theme/tokens.dart';
import 'cover_art.dart';
import 'pressable.dart';

/// 头图色调，对应原版 `EditorialCollectionHero.svelte` 的 `tone`，
/// 决定「没有封面」时 `.collection-hero__fallback--{tone}` 那组兜底渐变。
enum ZtEditorialTone { recent, liked, cloud, playlist }

/// 编辑式头图（editorial hero），对照原版 `EditorialCollectionHero.svelte` 与
/// `src/styles/daily-editorial.css` 的 `.editorial-hero` 一整套规则：
/// 封面主色铺底 + 向下渐隐融入页面背景、左上角悬浮返回圆钮、
/// 大封面 + 小字 kicker（`.editorial-tag`）+ 大标题 + 元信息 + 动作区。
///
/// 原版 `.editorial-page` 用负 margin 抵消容器内边距让头图通栏，这里由页面把
/// 滚动区的左右内边距收到 0 来达到同样效果；曲目列表再按 [pageGutter] 内缩，
/// 让封面列与头图文字左缘对齐。
class ZtEditorialHero extends StatelessWidget {
  const ZtEditorialHero({
    super.key,
    required this.title,
    required this.tag,
    required this.tone,
    required this.fallbackIcon,
    required this.meta,
    this.coverColors,
    this.coverLabel,
    this.onBack,
    this.actions,
  });

  /// 大标题，对应 `.editorial-title`。
  final String title;

  /// 标题上方那行字距略宽的浅色小字，对应 `.editorial-tag`
  /// （原版取 `statusLabel || kicker`，所以英文 kicker 实际不显示）。
  final String tag;

  final ZtEditorialTone tone;

  /// 无封面时的水印与封面占位图标。
  final IconData fallbackIcon;

  /// 元信息一行，对应 `.editorial-meta`；空串则整行不渲染。
  final String meta;

  /// 首曲封面配色，对应 `posterSource`；为空时退到 [tone] 的兜底渐变。
  final List<Color>? coverColors;

  /// 封面占位首字。
  final String? coverLabel;

  final VoidCallback? onBack;

  /// 动作区（一般是 [ZtEditorialPlayButton]）。
  final Widget? actions;

  /// 原版 `.editorial-page { --editorial-gutter: 44px }`：头图内边距与曲目列表共用。
  static const double gutter = 44;

  /// 桌面外壳给内容区留的左右内边距（`shell/app_shell.dart` 的 `EdgeInsets.fromLTRB(24, 14, 24, …)`）。
  static const double shellGutterX = 24;

  /// 页面坐标系里真正要用的横向内缩：原版 44px gutter 扣掉外壳已经给的 24px，
  /// 这样头图文字与曲目封面列落在和原版一致的绝对位置上。
  static const double pageGutter = gutter - shellGutterX;

  static const double _minHeight = 312;

  /// 有封面时铺底的模糊层透明度：`--hero-blur-opacity`。
  static const double _blurOpacityLight = 0.48;
  static const double _blurOpacityDark = 0.62;

  List<Color> _artOrTone(List<Color>? colors, ZtEditorialTone tone) {
    final List<Color> cover = colors ?? const <Color>[];
    if (cover.length >= 2) return cover;
    return _toneColors(tone);
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final Size screen = MediaQuery.sizeOf(context);
    final double width = screen.width.isFinite ? screen.width : 1280;

    // `.editorial-hero` 的排版色（daily-editorial.css 的 --hero-text*）
    final Color text = dark ? const Color(0xF0FFFFFF) : const Color(0xEB121216);
    final Color textSecondary = dark
        ? const Color(0x94FFFFFF)
        : const Color(0x8F121216);
    final Color textTertiary = dark
        ? const Color(0x5CFFFFFF)
        : const Color(0x61121216);
    final Color fadeMid = dark ? const Color(0x8F0F0F12) : const Color(0x85FAFAFA);
    final Color fadeLow = dark ? const Color(0xE60F0F12) : const Color(0xEBFAFAFA);
    final Color coverBorder = dark
        ? const Color(0x24FFFFFF)
        : const Color(0x8CFFFFFF);

    final List<Color> art = _artOrTone(coverColors, tone);
    final bool hasArt = (coverColors?.length ?? 0) >= 2;

    // 断点对齐 `@media (max-width: 768px)` / `(max-width: 900px)`
    final bool narrow = width < 768;
    final bool mid = !narrow && width < 900;
    final double coverSize = narrow ? 200 : (mid ? 168 : 192);
    final double gutterX = narrow ? 20 : (mid ? 16 : pageGutter);
    final double baseTop = narrow ? 68 : (mid ? 64 : 72);
    final double bottom = narrow ? 22 : (mid ? 24 : 28);
    // 原版 min-height: 312 + justify-content: flex-end，等价于把多出来的高度
    // 全部让给上边距，省掉一次 IntrinsicHeight。
    final double top = narrow
        ? baseTop
        : (baseTop > _minHeight - coverSize - bottom
            ? baseTop
            : _minHeight - coverSize - bottom);
    // `.editorial-title { font-size: clamp(24px, 3vw, 34px) }`
    final double vw = width * 0.03;
    final double titleSize = narrow
        ? 24
        : (vw < 24 ? 24 : (vw > 34 ? 34 : vw));

    final Widget cover = _buildCover(
      coverSize: coverSize,
      coverBorder: coverBorder,
      dark: dark,
      hasArt: hasArt,
      art: art,
      textTertiary: textTertiary,
    );

    final Widget info = Column(
      crossAxisAlignment: narrow ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          tag,
          textAlign: narrow ? TextAlign.center : TextAlign.left,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.72,
            height: 1.3,
            color: textSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          title,
          textAlign: narrow ? TextAlign.center : TextAlign.left,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: titleSize,
            fontWeight: FontWeight.w700,
            height: 1.18,
            color: text,
          ),
        ),
        if (meta.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            meta,
            textAlign: narrow ? TextAlign.center : TextAlign.left,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: textSecondary,
            ),
          ),
        ],
        if (actions != null) ...<Widget>[
          const SizedBox(height: 20),
          actions!,
        ],
      ],
    );

    final Widget inner = Padding(
      padding: EdgeInsets.fromLTRB(gutterX, top, gutterX, bottom),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[cover, const SizedBox(height: 18), info],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                cover,
                const SizedBox(width: 28),
                Expanded(child: info),
              ],
            ),
    );

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: <Widget>[
        Positioned.fill(child: ColoredBox(color: c.layer)),
        // `.editorial-poster`：有封面时是模糊铺底（--hero-blur-opacity），
        // 没封面时是 `.collection-hero__fallback--{tone}` 的实色渐变。
        Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: hasArt
                  ? (dark ? _blurOpacityDark : _blurOpacityLight)
                  : 1.0,
              child: ClipRect(
                child: Transform.scale(
                scale: 1.12,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: art,
                      stops: hasArt ? null : _toneStops(tone),
                    ),
                  ),
                ),
                ),
              ),
            ),
          ),
        ),
        if (!hasArt)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: _toneGlowCenter(tone),
                    radius: 1.2,
                    colors: <Color>[_toneGlow(tone), const Color(0x00FFFFFF)],
                    stops: const <double>[0, 0.5],
                  ),
                ),
              ),
            ),
          ),
        // `.editorial-hero::after`：顶部薄薄一层压暗 + 向下淡出到页面底色
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const <double>[0, 0.48, 0.84, 1],
                  colors: <Color>[
                    const Color(0x14000000),
                    fadeMid,
                    fadeLow,
                    c.layer,
                  ],
                ),
              ),
            ),
          ),
        ),
        inner,
        if (onBack != null)
          Positioned(
            top: 12,
            left: 16,
            child: _OverlayBackButton(onTap: onBack),
          ),
      ],
    );
  }

  Widget _buildCover({
    required double coverSize,
    required Color coverBorder,
    required bool dark,
    required bool hasArt,
    required List<Color> art,
    required Color textTertiary,
  }) {
    return Container(
      width: coverSize,
      height: coverSize,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: coverBorder),
        boxShadow: dark
            ? const <BoxShadow>[
                BoxShadow(
                  color: Color(0x8C000000),
                  blurRadius: 50,
                  offset: Offset(0, 22),
                ),
                BoxShadow(
                  color: Color(0x59000000),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ]
            : const <BoxShadow>[
                BoxShadow(
                  color: Color(0x2E000000),
                  blurRadius: 44,
                  offset: Offset(0, 20),
                ),
                BoxShadow(
                  color: Color(0x1A000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
      ),
      child: hasArt
          ? CoverArt(
              colors: art,
              label: coverLabel ?? '',
              size: coverSize,
              radius: ZtRadii.md,
            )
          : DecoratedBox(
              decoration: const BoxDecoration(color: Color(0xFF1A1A1F)),
              child: Center(
                child: Icon(fallbackIcon, size: 56, color: textTertiary),
              ),
            ),
    );
  }
}

/// `.editorial-back` 里 `BackButton tone="overlay"`：40px 圆钮压在头图上。
class _OverlayBackButton extends StatelessWidget {
  const _OverlayBackButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return ZtPressable(
      pressedScale: 0.92,
      semanticLabel: '返回',
      onTap: onTap,
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0x59000000),
          border: Border.all(color: const Color(0x2EFFFFFF)),
        ),
        child: const Icon(Icons.arrow_back, size: 22, color: Colors.white),
      ),
    );
  }
}

/// 红色胶囊「播放全部 / 播放」，对应 `.editorial-play`。
class ZtEditorialPlayButton extends StatelessWidget {
  const ZtEditorialPlayButton({
    super.key,
    required this.label,
    required this.onTap,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return ZtPressable(
      borderRadius: BorderRadius.circular(999),
      pressedScale: 0.96,
      semanticLabel: semanticLabel ?? label,
      onTap: onTap,
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        decoration: BoxDecoration(
          color: c.accent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.play_arrow_rounded, size: 18, color: Colors.white),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `.collection-hero__fallback--{tone}` 的 linear-gradient(140deg, …) 三段色。
List<Color> _toneColors(ZtEditorialTone tone) {
  return switch (tone) {
    ZtEditorialTone.recent => const <Color>[
        Color(0xFF28354D),
        Color(0xFF1B2230),
        Color(0xFF12151C),
      ],
    ZtEditorialTone.liked => const <Color>[
        Color(0xFFBD2548),
        Color(0xFF6D1633),
        Color(0xFF2B121C),
      ],
    ZtEditorialTone.cloud => const <Color>[
        Color(0xFF1B4A66),
        Color(0xFF173246),
        Color(0xFF101920),
      ],
    ZtEditorialTone.playlist => const <Color>[
        Color(0xFF33363D),
        Color(0xFF1A1C20),
        Color(0xFF111214),
      ],
  };
}

/// 兜底渐变的色标，对应 CSS 里 `#1b2230 62%` 这类写法。
List<double> _toneStops(ZtEditorialTone tone) {
  return switch (tone) {
    ZtEditorialTone.recent => const <double>[0, 0.62, 1],
    ZtEditorialTone.liked => const <double>[0, 0.58, 1],
    ZtEditorialTone.cloud => const <double>[0, 0.62, 1],
    ZtEditorialTone.playlist => const <double>[0, 0.68, 1],
  };
}

/// 同一段规则里的 radial-gradient 高光圆心（CSS 百分比 → Alignment）。
Alignment _toneGlowCenter(ZtEditorialTone tone) {
  return switch (tone) {
    ZtEditorialTone.recent => const Alignment(-0.64, -0.84),
    ZtEditorialTone.liked => const Alignment(-0.56, -0.80),
    ZtEditorialTone.cloud => const Alignment(-0.60, -0.80),
    ZtEditorialTone.playlist => const Alignment(-0.64, -0.84),
  };
}

Color _toneGlow(ZtEditorialTone tone) {
  return switch (tone) {
    ZtEditorialTone.recent => const Color(0x3889B4FA),
    ZtEditorialTone.liked => const Color(0x38FFFFFF),
    ZtEditorialTone.cloud => const Color(0x3867D4FF),
    ZtEditorialTone.playlist => const Color(0x2EFFFFFF),
  };
}
