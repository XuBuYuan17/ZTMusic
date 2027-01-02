import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 页面正文的横向内边距。
///
/// 原版靠负 margin 让报头铺满整块内容卡（`daily-editorial.css` 的 `.editorial-hero` +
/// `.editorial-page { margin: -32px -44px }`）；实验壳的内容区被 `shell/app_shell.dart`
/// 的 `Padding(24,14,24,…)` 和 `_PageTransition` 的 `Stack(fit: StackFit.expand)`
/// （默认 `Clip.hardEdge`）裁死，负偏移会被裁掉，所以报头只能铺满「内容盒」。
/// 桌面 0（外壳已留 24，报头再按 [ztEditorialInset] 内缩文字），手持端 20。
double ztPagePaddingX({required bool mobile}) => mobile ? 20 : 0;

/// 报头内文与正文的横向内缩：桌面 20（外壳已留 24，合计 44 = 原版 `--editorial-gutter`），
/// 手持端 0（页面自己留了 20）。报头铺底仍占满内容盒，只有文字与封面内缩。
double ztEditorialInset({required bool mobile}) => mobile ? 0 : 20;

/// 报头动作行里的次级胶囊，对应原版 `.editorial-shuffle` 那一档玻璃底按钮，
/// 专辑页的「收藏」与歌手页的「关注」都走它。
///
/// [active] 对应原版 `.artist-follow-btn.active` / `.collection-hero` 的已生效态：
/// 反色实底（`--hero-text` 铺底、`--hero-page-bg` 文字）。
class ZtHeroAction {
  const ZtHeroAction({
    required this.label,
    this.icon,
    this.onTap,
    this.enabled = true,
    this.active = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool enabled;
  final bool active;
}

/// 编辑式报头，对照 `components/PlaylistHero.svelte` + `styles/daily-editorial.css`：
/// 封面主色铺满报头并向下淡出、左侧方形封面、右侧 kicker / 大标题 / 元信息 / 简介 / 按钮组，
/// 动作行下方可挂 [trailing]（对应原版 `.editorial-dock-wrap`，历史日推用它放日期胶片条）。
///
/// 配色、断点与 `widgets/editorial_hero.dart`（我喜欢 / 最近播放 / 云盘用的
/// `EditorialCollectionHero`）保持一致，避免同为编辑式报头却长得不一样。
/// 原版封面是网络图，这里仍是渐变占位：铺底用封面双色渐变放大 1.12 倍 +
/// `--hero-blur-opacity` 的透明度，代替 `blur(70px)` 的观感。
class PlaylistHero extends StatelessWidget {
  const PlaylistHero({
    super.key,
    required this.title,
    required this.coverColors,
    required this.coverLabel,
    this.detailType = '歌单',
    this.meta = const <String>[],
    this.description,
    this.compact = false,
    this.loading = false,
    this.playLabel = '播放全部',
    this.playEnabled = true,
    this.shuffleEnabled = true,
    this.showShuffle = true,
    this.actions = const <ZtHeroAction>[],
    this.circularCover = false,
    this.titleSize,
    this.metaSeparator = true,
    this.onPlay,
    this.onShuffle,
    this.onMore,
    this.onBack,
    this.onCover,
    this.moreLabel,
    this.trailing,
  });

  final String title;
  final List<Color> coverColors;
  final String coverLabel;

  /// kicker（原版 `.editorial-tag`）：歌单 / 专辑 / 「MAR · TUE · 今日推荐」。
  final String detailType;

  /// 元信息分段（原版 `.editorial-meta`），组件自己插 `·` 分隔符。
  final List<String> meta;

  /// 简介（原版 `.playlist-desc`），单行省略。
  final String? description;

  final bool compact;

  /// 详情未到：渲染骨架报头（封面块 + 三条占位线），对照原版
  /// `PlaylistHero.svelte` 的 `!detail` 分支（`.playlist-detail-hero--loading`）。
  /// 此时只保留返回按钮，标题 / 元信息 / 按钮组都不渲染。
  final bool loading;

  final String playLabel;
  final bool playEnabled;
  final bool shuffleEnabled;
  final bool showShuffle;

  /// 播放 / 随机之外的次级胶囊（原版 `.artist-follow-btn`、专辑页的收藏按钮），
  /// 排在随机播放之后、更多按钮之前。
  final List<ZtHeroAction> actions;

  /// 封面改圆形，对应原版 `.artist-avatar { border-radius: 50% }`（歌手页用）。
  final bool circularCover;

  /// 覆盖标题字号；null 时用原版 `.editorial-title` 的 `clamp(24px, 3vw, 34px)`。
  /// 只影响宽屏，手持端仍按原版固定 24。
  final double? titleSize;

  /// 元信息分段之间是否插 `·`。false 时分段只用间距分隔（原版桌面
  /// `.artist-meta span { padding: 0; background: transparent }` + `gap: 8px 12px`）。
  final bool metaSeparator;

  final VoidCallback? onPlay;
  final VoidCallback? onShuffle;
  final VoidCallback? onMore;
  final VoidCallback? onBack;

  /// 点击封面（实验壳的封面预览，原版没有）。
  final VoidCallback? onCover;
  final String? moreLabel;

  /// 动作行下方的附加内容（原版 `.editorial-dock-wrap`）。
  final Widget? trailing;

  static const double _minHeight = 312; // `.editorial-hero { min-height }`
  static const double _blurOpacityDark = 0.62; // `--hero-blur-opacity`
  static const double _blurOpacityLight = 0.48;

  @override
  Widget build(BuildContext context) {
    if (loading) return _buildLoading(context);
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final art = coverColors.length >= 2
        ? coverColors
        : <Color>[c.accent, c.accent.withValues(alpha: 0.6)];

    // `.editorial-hero` 的 --hero-text* / --hero-cover-border / --hero-fade-*
    final heroText = dark ? const Color(0xF0FFFFFF) : const Color(0xEB121216);
    final heroSecondary =
        dark ? const Color(0x94FFFFFF) : const Color(0x8F121216);
    final coverBorder =
        dark ? const Color(0x24FFFFFF) : const Color(0x8CFFFFFF);
    final fadeMid = dark ? const Color(0x8F0F0F12) : const Color(0x85FAFAFA);
    final fadeLow = dark ? const Color(0xE60F0F12) : const Color(0xEBFAFAFA);
    final pill = dark
        ? const Color(0x12FFFFFF) // --hero-surface-pill
        : const Color(0x0E000000);
    // `--hero-surface-pill-hover`：玻璃底按钮 hover 提亮一档。
    final hoverPill = dark
        ? const Color(0x22FFFFFF)
        : const Color(0x1A000000);

    // 断点对齐 `@media (max-width: 768px)` / `(max-width: 900px)`
    final width = MediaQuery.sizeOf(context).width;
    final narrow = compact || width < 768;
    final mid = !narrow && width < 900;
    final coverSize = narrow ? 200.0 : (mid ? 168.0 : 192.0);
    final bottom = narrow ? 22.0 : (mid ? 24.0 : 28.0);
    final top = narrow ? 56.0 : 64.0;
    // `.editorial-title { font-size: clamp(24px, 3vw, 34px) }`，[titleSize] 可覆盖
    // （歌手页是 `.artist-info h1 { font-size: clamp(28px, 3.6vw, 44px) }`）；
    // 手持端固定 24（原版 `html.mobile-runtime .artist-info h1 { font-size: 24px }`）。
    final double titleFont =
        narrow ? 24.0 : (titleSize ?? (width * 0.03).clamp(24.0, 34.0).toDouble());

    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: narrow ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(
          detailType,
          textAlign: narrow ? TextAlign.center : TextAlign.left,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.72, // .06em
            height: 1.3,
            color: heroSecondary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          title,
          textAlign: narrow ? TextAlign.center : TextAlign.left,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: titleFont,
            fontWeight: FontWeight.w700,
            height: 1.18,
            color: heroText,
          ),
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 10),
          _MetaRow(
            segments: meta,
            color: heroSecondary,
            narrow: narrow,
            separator: metaSeparator,
          ),
        ],
        if (description != null && description!.isNotEmpty) ...[
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620), // `.playlist-desc`
            child: Text(
              description!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: narrow ? TextAlign.center : TextAlign.left,
              style: TextStyle(
                fontSize: 12,
                height: 1.45,
                color: heroSecondary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: narrow ? WrapAlignment.center : WrapAlignment.start,
          children: [
            _HeroPill(
              icon: Icons.play_arrow_rounded,
              label: playLabel,
              filled: true,
              enabled: playEnabled,
              onTap: onPlay,
            ),
            if (showShuffle)
              _HeroPill(
                icon: Icons.shuffle,
                label: '随机播放',
                filled: false,
                surface: pill,
                foreground: heroText,
                hover: hoverPill,
                enabled: shuffleEnabled,
                onTap: onShuffle,
              ),
            // 次级动作（收藏 / 关注）：原版排在随机之后、更多之前。
            for (final ZtHeroAction action in actions)
              _HeroPill(
                icon: action.icon,
                label: action.label,
                filled: false,
                active: action.active,
                surface: pill,
                foreground: heroText,
                activeSurface: heroText,
                activeForeground: c.layer,
                hover: hoverPill,
                enabled: action.enabled,
                onTap: action.onTap,
              ),
            if (onMore != null)
              ZtPressable(
                pressedScale: 0.94,
                semanticLabel: moreLabel ?? '$detailType操作',
                borderRadius: BorderRadius.circular(999),
                onTap: onMore,
                child: Container(
                  width: 38,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: pill, shape: BoxShape.circle),
                  child: Icon(Icons.more_vert, size: 18, color: heroText),
                ),
              ),
          ],
        ),
        if (trailing != null) ...[
          const SizedBox(height: 18), // `.editorial-dock-wrap { margin-top: 18px }`
          trailing!,
        ],
      ],
    );

    final cover = _HeroCover(
      colors: art,
      label: coverLabel,
      size: coverSize,
      border: coverBorder,
      dark: dark,
      circular: circularCover,
      onTap: onCover,
    );

    final inset = ztEditorialInset(mobile: narrow);
    final content = Padding(
      padding: EdgeInsets.fromLTRB(inset, top, inset, bottom),
      child: narrow
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [cover, const SizedBox(height: 18), info],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [cover, const SizedBox(width: 28), Expanded(child: info)],
            ),
    );

    return Stack(
      children: [
        Positioned.fill(child: ColoredBox(color: c.layer)),
        // `.editorial-poster` + `.editorial-hero-bg`：模糊铺底，transform: scale(1.12)
        Positioned.fill(
          child: IgnorePointer(
            child: Opacity(
              opacity: dark ? _blurOpacityDark : _blurOpacityLight,
              child: ClipRect(
                child: Transform.scale(
                scale: 1.12,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: art,
                    ),
                  ),
                ),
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
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: narrow ? 0 : _minHeight),
          child: content,
        ),
        if (onBack != null)
          // `.editorial-back { top: 12px; left: 16px }`
          Positioned(
            top: narrow ? 28 : 12,
            left: 16,
            child: ZtPressable(
              pressedScale: 0.88,
              semanticLabel: '返回',
              borderRadius: BorderRadius.circular(999),
              onTap: onBack,
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: heroText.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.arrow_back, size: 18, color: heroText),
              ),
            ),
          ),
      ],
    );
  }
}

extension _PlaylistHeroLoading on PlaylistHero {
  /// 详情未到的骨架报头：中性渐变底 + 封面骨架块 + 三条占位线。
  /// 断点 / 内缩与正常报头完全一致，加载完成时布局不跳。
  Widget _buildLoading(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final heroText = dark ? const Color(0xF0FFFFFF) : const Color(0xEB121216);
    final fadeMid = dark ? const Color(0x8F0F0F12) : const Color(0x85FAFAFA);
    final fadeLow = dark ? const Color(0xE60F0F12) : const Color(0xEBFAFAFA);
    final block = dark ? const Color(0x17FFFFFF) : const Color(0x12000000);

    final width = MediaQuery.sizeOf(context).width;
    final narrow = compact || width < 768;
    final mid = !narrow && width < 900;
    final coverSize = narrow ? 200.0 : (mid ? 168.0 : 192.0);
    final bottom = narrow ? 22.0 : (mid ? 24.0 : 28.0);
    final top = narrow ? 56.0 : 64.0;
    final inset = ztEditorialInset(mobile: narrow);

    Widget line(double widthFactor, double height) {
      return Align(
        alignment: narrow ? Alignment.center : Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: widthFactor,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: block,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ),
      );
    }

    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          narrow ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        SizedBox(width: narrow ? 160 : 160, child: line(1, 10)),
        const SizedBox(height: 12),
        SizedBox(width: narrow ? 240 : 320, child: line(1, 34)),
        const SizedBox(height: 12),
        SizedBox(width: narrow ? 140 : 180, child: line(1, 12)),
        const SizedBox(height: 24),
        SizedBox(width: 120, child: line(1, 38)),
      ],
    );

    final cover = Container(
      width: coverSize,
      height: coverSize,
      decoration: BoxDecoration(
        color: block,
        borderRadius: BorderRadius.circular(ZtRadii.md),
      ),
    );

    final content = Padding(
      padding: EdgeInsets.fromLTRB(inset, top, inset, bottom),
      child: narrow
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [cover, const SizedBox(height: 18), info],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [cover, const SizedBox(width: 28), Expanded(child: info)],
            ),
    );

    return Semantics(
      label: '正在加载歌单',
      child: Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: c.layer)),
          // `.playlist-hero-fallback`：详情未到时的中性深色底。
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: dark
                        ? const <Color>[Color(0xFF33363D), Color(0xFF1A1C20)]
                        : const <Color>[Color(0xFFE6E7EC), Color(0xFFCFD2DA)],
                  ),
                ),
              ),
            ),
          ),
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
          ConstrainedBox(
            constraints:
                BoxConstraints(minHeight: narrow ? 0 : PlaylistHero._minHeight),
            child: content,
          ),
          if (onBack != null)
            Positioned(
              top: narrow ? 28 : 12,
              left: 16,
              child: ZtPressable(
                pressedScale: 0.88,
                semanticLabel: '返回',
                borderRadius: BorderRadius.circular(999),
                onTap: onBack,
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: heroText.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.arrow_back, size: 18, color: heroText),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _HeroCover extends StatelessWidget {
  const _HeroCover({
    required this.colors,
    required this.label,
    required this.size,
    required this.border,
    required this.dark,
    this.circular = false,
    this.onTap,
  });

  final List<Color> colors;
  final String label;
  final double size;
  final Color border;
  final bool dark;
  final bool circular;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final radius = circular ? size / 2 : ZtRadii.md;
    final art = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.55 : 0.18),
            blurRadius: dark ? 50 : 44,
            offset: Offset(0, dark ? 22 : 20),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.10),
            blurRadius: dark ? 14 : 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 1),
        child: CoverArt(
          colors: colors,
          label: label,
          size: size - 2,
          radius: radius - 1,
        ),
      ),
    );

    if (onTap == null) return art;
    return ZtPressable(
      pressedScale: 0.98,
      semanticLabel: '查看封面',
      borderRadius: BorderRadius.circular(radius),
      onTap: onTap,
      child: art,
    );
  }
}

/// 元信息行，对应原版 `.editorial-meta` 的 flex + gap 8：分段之间插一个 `·`。
/// [separator] 为 false 时不插分隔符、只用间距 12（原版桌面 `.artist-meta`）。
class _MetaRow extends StatelessWidget {
  const _MetaRow({
    required this.segments,
    required this.color,
    required this.narrow,
    this.separator = true,
  });

  final List<String> segments;
  final Color color;
  final bool narrow;
  final bool separator;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: separator ? 8 : 12,
      runSpacing: 4,
      alignment: narrow ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < segments.length; i++) ...[
          if (separator && i > 0)
            Text('·', style: TextStyle(fontSize: 13.5, color: color)),
          Text(segments[i], style: TextStyle(fontSize: 13.5, color: color)),
        ],
      ],
    );
  }
}

/// 报头胶囊按钮：`.editorial-play`（实心 accent）/ `.editorial-shuffle`、
/// `.artist-follow-btn`（半透明药丸）、`.artist-follow-btn.active`（反色实底）。
/// [icon] 为空时只渲染文字（原版关注按钮没有图标）。
class _HeroPill extends StatelessWidget {
  const _HeroPill({
    required this.label,
    required this.filled,
    required this.enabled,
    this.icon,
    this.active = false,
    this.surface,
    this.foreground,
    this.activeSurface,
    this.activeForeground,
    this.hover,
    this.onTap,
  });

  final IconData? icon;
  final String label;
  final bool filled;
  final bool enabled;
  final bool active;
  final Color? surface;
  final Color? foreground;
  final Color? activeSurface;
  final Color? activeForeground;
  final Color? hover;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final fg = active
        ? (activeForeground ?? c.text)
        : (filled ? Colors.white : (foreground ?? c.text));
    final bg = active
        ? (activeSurface ?? c.elevated)
        : (filled ? c.accent : (surface ?? c.elevated));
    final IconData? glyph = icon;
    return AnimatedOpacity(
      opacity: enabled ? 1 : 0.45,
      duration: const Duration(milliseconds: 150),
      child: ZtPressable(
        pressedScale: 0.96,
        semanticLabel: label,
        borderRadius: BorderRadius.circular(999),
        // 反色实底已经是最终态，hover 只给玻璃底按钮提亮。
        hoverColor: (!filled && !active) ? hover : null,
        onTap: enabled ? onTap : null,
        child: Container(
          height: 38,
          padding: EdgeInsets.symmetric(horizontal: filled ? 22 : 18),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (glyph != null) ...[
                Icon(glyph, size: 16, color: fg),
                const SizedBox(width: 7),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: filled ? FontWeight.w700 : FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
