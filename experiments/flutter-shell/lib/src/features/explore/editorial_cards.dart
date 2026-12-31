import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 「专属歌单」四个卡位。对照 `components/DiscoveryPlaylists.svelte` 的 `cardMeta`
/// 与 `app/discovery-playlists.ts`：kicker 是卡位属性，不随歌单数据变化。
class ZtDiscoverySlot {
  const ZtDiscoverySlot({
    required this.id,
    required this.kicker,
    required this.icon,
    required this.glow,
  });

  final String id;
  final String kicker;
  final IconData icon;
  final Color glow;
}

const ztDiscoverySlots = <ZtDiscoverySlot>[
  ZtDiscoverySlot(
    id: 'daily',
    kicker: 'DAILY MIX',
    icon: Icons.calendar_today_outlined,
    glow: Color(0x57E9B875),
  ),
  ZtDiscoverySlot(
    id: 'heart',
    kicker: 'HEARTBEAT',
    icon: Icons.favorite,
    glow: Color(0x57CF856F),
  ),
  ZtDiscoverySlot(
    id: 'roam',
    kicker: 'DISCOVERY',
    icon: Icons.explore,
    glow: Color(0x616D9590),
  ),
  ZtDiscoverySlot(
    id: 'radar',
    kicker: 'PERSONAL RADAR',
    icon: Icons.equalizer,
    glow: Color(0x579694D2),
  ),
];

/// 编辑感大图卡（4:5），对照 `.editorial-card`：满幅渐变底 + 底部压暗 scrim +
/// 英文 kicker / 中文标题 / 副标题，悬停时右下角浮出播放按钮。
class ZtEditorialCard extends StatefulWidget {
  const ZtEditorialCard({
    super.key,
    required this.kicker,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.glow,
    required this.icon,
    required this.onTap,
    this.onPlay,
  });

  final String kicker;
  final String title;
  final String subtitle;
  final List<Color> colors;
  final Color glow;
  final IconData icon;
  final VoidCallback onTap;
  final VoidCallback? onPlay;

  @override
  State<ZtEditorialCard> createState() => _ZtEditorialCardState();
}

class _ZtEditorialCardState extends State<ZtEditorialCard> {
  /// 对照 `components/DiscoveryPlaylists.svelte`：
  /// `.editorial-card`（136 行）`transition: transform .32s cubic-bezier(.22,1,.36,1),
  /// box-shadow .32s ease`，基础阴影 `0 14px 32px rgba(0,0,0,.28)`；
  /// `:hover`（277 行）`transform: translateY(-6px)` + `0 24px 48px rgba(0,0,0,.42)`
  /// 与 `0 10px 28px var(--card-glow)` 双阴影。
  static const Duration _liftDuration = Duration(milliseconds: 320);
  static const Curve _liftCurve = Cubic(0.22, 1, 0.36, 1);
  static const double _liftY = 6.0;

  /// `.editorial-play`（252 行）：`opacity 0 / translateY(6px) scale(.92)`，
  /// hover 时 `opacity 1 / translateY(0) scale(1)`，
  /// `transition: opacity .22s ease, transform .26s cubic-bezier(.22,1,.36,1)`。
  static const Duration _playOpacityDuration = Duration(milliseconds: 220);
  static const Duration _playTransformDuration = Duration(milliseconds: 260);

  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final reduced = ZtMotion.reduced(context);
    final hovered = _hovered && !reduced;
    final duration = reduced ? Duration.zero : _liftDuration;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: ZtPressable(
        onTap: widget.onTap,
        semanticLabel: '打开${widget.title}',
        pressedScale: 0.985,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.0, end: hovered ? 1.0 : 0.0),
          duration: duration,
          curve: _liftCurve,
          builder: (context, t, child) => Transform.translate(
            offset: Offset(0, -_liftY * t),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ZtRadii.md),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12 + 0.08 * t),
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow.lerp(
                    const BoxShadow(
                      color: Color(0x47000000),
                      blurRadius: 32,
                      offset: Offset(0, 14),
                    ),
                    const BoxShadow(
                      color: Color(0x6B000000),
                      blurRadius: 48,
                      offset: Offset(0, 24),
                    ),
                    t,
                  )!,
                  // `--card-glow` 只在 hover 时叠上，null → 目标按 t 缩放出现。
                  BoxShadow.lerp(
                    null,
                    BoxShadow(
                      color: widget.glow,
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                    t,
                  )!,
                ],
              ),
              child: child,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(ZtRadii.md),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 满幅封面位：无网络图，用双色渐变 + 高光模拟。
                // `.card-art-main`（同文件 169 行）`transition: transform 0.55s
                // cubic-bezier(0.22, 1, 0.36, 1)`，hover `scale(1.055)`。
                AnimatedScale(
                  scale: hovered ? 1.055 : 1.0,
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 550),
                  curve: _liftCurve,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: widget.colors,
                      ),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 1,
                  child: ColoredBox(
                    color: Colors.white.withValues(alpha: 0.28),
                  ),
                ),
                // 对照 .card-bottom-scrim（CSS 的 to bottom：顶部轻压暗、底部最暗）
                Positioned.fill(
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: <double>[0, 0.28, 0.48, 0.72, 1],
                        colors: <Color>[
                          Color(0x29000000),
                          Color(0x000C0C10),
                          Color(0x000C0C10),
                          Color(0x940C0C10),
                          Color(0xDB0C0C10),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 14,
                  top: 14,
                  child: Icon(
                    widget.icon,
                    size: 26,
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 56,
                  bottom: 15,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.kicker,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: Colors.white.withValues(alpha: 0.62),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          color: Colors.white,
                          shadows: <Shadow>[
                            Shadow(color: Color(0x40000000), blurRadius: 10),
                          ],
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.76),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  right: 14,
                  bottom: 13,
                  child: IgnorePointer(
                    ignoring: !hovered,
                    child: AnimatedOpacity(
                      duration: reduced ? Duration.zero : _playOpacityDuration,
                      curve: Curves.ease,
                      opacity: hovered ? 1.0 : 0.0,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: 0.0,
                          end: hovered ? 1.0 : 0.0,
                        ),
                        duration: reduced
                            ? Duration.zero
                            : _playTransformDuration,
                        curve: _liftCurve,
                        builder: (context, t, child) => Transform.scale(
                          scale: 0.92 + 0.08 * t,
                          child: Transform.translate(
                            offset: Offset(0, 6.0 * (1 - t)),
                            child: child,
                          ),
                        ),
                        child: ZtPressable(
                          onTap: widget.onPlay ?? widget.onTap,
                          semanticLabel: '播放${widget.title}',
                          pressedScale: 0.92,
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0x8F18181E),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.24),
                              ),
                              boxShadow: const <BoxShadow>[
                                BoxShadow(
                                  color: Color(0x59000000),
                                  blurRadius: 20,
                                  offset: Offset(0, 8),
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              size: 20,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 药丸按钮，对照 `.guess-action`：默认走 elevated 底 + 描边，primary 用 accent 实底。
class ZtPillButton extends StatelessWidget {
  const ZtPillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.showLabel = true,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool primary;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    final iconData = icon;
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      pressedScale: 0.95,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: duration,
        curve: ZtMotion.standard,
        height: 30,
        padding: EdgeInsets.symmetric(horizontal: showLabel ? 12.0 : 0.0),
        decoration: BoxDecoration(
          color: primary ? c.accent : c.elevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: primary ? c.accent : c.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (iconData != null)
              Icon(
                iconData,
                size: 14,
                color: primary ? Colors.white : c.textSecondary,
              ),
            if (iconData != null && showLabel) const SizedBox(width: 5),
            if (showLabel)
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: primary ? FontWeight.w600 : FontWeight.w500,
                  color: primary ? Colors.white : c.textSecondary,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
