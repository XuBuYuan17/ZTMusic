import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/hover_builder.dart';
import '../../widgets/pressable.dart';
import 'eq_wave.dart';

/// 发现页分区标题字号 `--discover-title-size: clamp(17px, 2.3vw, 22px)`；手持端保持 22。
double ztDiscoverTitleSize(BuildContext context, {bool isMobile = false}) {
  if (isMobile) return 22;
  return (MediaQuery.sizeOf(context).width * 0.023)
      .clamp(17.0, 22.0)
      .toDouble();
}

/// 「专属歌单」四个卡位。对照 `components/DiscoveryPlaylists.svelte` 的 `cardMeta`
/// 与 `app/discovery-playlists.ts`：kicker 是卡位属性，不随歌单数据变化。
class ZtDiscoverySlot {
  const ZtDiscoverySlot({
    required this.id,
    required this.kicker,
    required this.glow,
  });

  final String id;
  final String kicker;
  final Color glow;
}

const ztDiscoverySlots = <ZtDiscoverySlot>[
  ZtDiscoverySlot(id: 'daily', kicker: 'DAILY MIX', glow: Color(0x57E9B875)),
  ZtDiscoverySlot(id: 'heart', kicker: 'HEARTBEAT', glow: Color(0x57CF856F)),
  ZtDiscoverySlot(id: 'roam', kicker: 'DISCOVERY', glow: Color(0x616D9590)),
  ZtDiscoverySlot(
    id: 'radar',
    kicker: 'PERSONAL RADAR',
    glow: Color(0x579694D2),
  ),
];

/// 编辑感大图卡（4:5），对照 `.editorial-card`：满幅渐变底 + 底部压暗 scrim +
/// 英文 kicker / 中文标题 / 副标题；悬停、键盘聚焦或播放中时右下角显示播放键。
///
/// 原版底部还有一层 `.card-art-blur` 封面模糊延伸；目前封面是渐变占位，模糊后
/// 看不出区别，等接入真实封面图再补。
class ZtEditorialCard extends StatefulWidget {
  const ZtEditorialCard({
    super.key,
    required this.kicker,
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.glow,
    required this.onTap,
    this.onPlay,
    this.isPlaying = false,
  });

  final String kicker;
  final String title;
  final String subtitle;
  final List<Color> colors;
  final Color glow;
  final VoidCallback onTap;

  /// 播放 / 暂停；为 null 时不显示播放键（原版手持端没有这个按钮）。
  final VoidCallback? onPlay;
  final bool isPlaying;

  @override
  State<ZtEditorialCard> createState() => _ZtEditorialCardState();
}

class _ZtEditorialCardState extends State<ZtEditorialCard> {
  /// `.editorial-card` `transition: transform .32s cubic-bezier(.22,1,.36,1)`，
  /// `:hover` `translateY(-6px)`，阴影由 `0 14px 32px` 过渡到 `0 24px 48px` + 卡位辉光。
  static const Duration _liftDuration = Duration(milliseconds: 320);
  static const double _liftY = 6.0;

  bool _hovered = false;
  bool _focusWithin = false;
  bool _focusRing = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final reduced = ZtMotion.reduced(context);
    // 减少动态效果只去掉位移与缩放，播放键仍要能出现。
    final lifted = _hovered && !reduced;
    final showPlay = _hovered || _focusWithin || widget.isPlaying;
    final onPlay = widget.onPlay;
    final radius = BorderRadius.circular(ZtRadii.md);

    final Widget card = FocusableActionDetector(
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      onFocusChange: (value) => setState(() => _focusWithin = value),
      onShowFocusHighlight: (value) => setState(() => _focusRing = value),
      child: ZtPressable(
        onTap: widget.onTap,
        semanticLabel: '打开${widget.title}',
        pressedScale: ZtMotion.cardPressScale,
        borderRadius: radius,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.0, end: lifted ? 1.0 : 0.0),
          duration: reduced ? Duration.zero : _liftDuration,
          curve: ZtMotion.outExpo,
          builder: (context, t, child) => Transform.translate(
            offset: Offset(0, -_liftY * t),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: radius,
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
              foregroundDecoration: BoxDecoration(
                borderRadius: radius,
                border: _focusRing
                    ? Border.all(color: c.accent, width: 2)
                    : Border.all(color: Colors.white.withValues(alpha: 0.12)),
              ),
              child: child,
            ),
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                // `.card-art-main`：transform .55s，hover `scale(1.055)`。
                AnimatedScale(
                  scale: lifted ? 1.055 : 1.0,
                  duration: reduced
                      ? Duration.zero
                      : const Duration(milliseconds: 550),
                  curve: ZtMotion.outExpo,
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
                // `.card-specular`：1px 顶部内高光。
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 1,
                  child: ColoredBox(
                    color: Colors.white.withValues(alpha: 0.28),
                  ),
                ),
                // `.card-bottom-scrim`（to bottom：顶部轻压暗、底部最暗）。
                const Positioned.fill(
                  child: DecoratedBox(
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
                  left: 16,
                  right: 60,
                  bottom: 15,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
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
                            Shadow(
                              color: Color(0x40000000),
                              offset: Offset(0, 2),
                              blurRadius: 10,
                            ),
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
                if (onPlay != null)
                  Positioned(
                    right: 14,
                    bottom: 13,
                    child: _CardPlayButton(
                      title: widget.title,
                      visible: showPlay,
                      isPlaying: widget.isPlaying,
                      onTap: onPlay,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    // 悬停单独监听：FocusableActionDetector 在触屏高亮模式下不上报悬停。
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: card,
    );
  }
}

/// `.editorial-play`：38px 圆键。隐藏态 `translateY(6px) scale(.92)`；悬停变强调色并放大到
/// 1.07；播放中常显强调色底与均衡条，点击暂停。
class _CardPlayButton extends StatelessWidget {
  const _CardPlayButton({
    required this.title,
    required this.visible,
    required this.isPlaying,
    required this.onTap,
  });

  final String title;
  final bool visible;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final reduced = ZtMotion.reduced(context);
    Duration d(int ms) => reduced ? Duration.zero : Duration(milliseconds: ms);

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        key: const ValueKey<String>('editorial-play'),
        duration: d(220),
        curve: Curves.ease,
        opacity: visible ? 1.0 : 0.0,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.0, end: visible ? 1.0 : 0.0),
          duration: d(260),
          curve: ZtMotion.outExpo,
          builder: (context, t, child) => Transform.translate(
            offset: Offset(0, 6.0 * (1 - t)),
            child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
          ),
          child: FocusableActionDetector(
            actions: <Type, Action<Intent>>{
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  onTap();
                  return null;
                },
              ),
            },
            child: ZtPressable(
              onTap: onTap,
              semanticLabel: '${isPlaying ? '暂停' : '播放'} $title',
              pressedScale: 0.92,
              child: ZtHoverBuilder(
                builder: (context, hovered, child) => AnimatedScale(
                  scale: hovered ? 1.07 : 1.0,
                  duration: d(260),
                  curve: ZtMotion.outExpo,
                  child: AnimatedContainer(
                    duration: d(160),
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: hovered || isPlaying
                          ? c.accent
                          : const Color(0x8F18181E),
                      border: Border.all(
                        color: isPlaying
                            ? Colors.white.withValues(alpha: 0.3)
                            : (hovered
                                ? c.accent
                                : Colors.white.withValues(alpha: 0.24)),
                      ),
                      boxShadow: const <BoxShadow>[
                        BoxShadow(
                          color: Color(0x59000000),
                          blurRadius: 20,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: child,
                  ),
                ),
                child: isPlaying
                    ? const ZtEqWave()
                    : const Icon(
                        Icons.play_arrow_rounded,
                        size: 20,
                        color: Colors.white,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 药丸按钮，对照 `.guess-action`：默认 elevated 底 + 描边，primary 用 accent 实底；
/// [onTap] 为 null 时禁用并降到 50% 透明度。
class ZtPillButton extends StatelessWidget {
  const ZtPillButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.iconTurns = 0,
    this.primary = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  /// 图标累计旋转圈数，每加 1 就转一整圈（`.is-spinning`：rotate 360deg .5s）。
  final double iconTurns;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final iconData = icon;
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: ZtPressable(
        onTap: onTap,
        semanticLabel: label,
        pressedScale: 0.95,
        borderRadius: BorderRadius.circular(999),
        child: ZtHoverBuilder(
          builder: (context, hovered, _) {
            final active = hovered && enabled;
            final foreground =
                primary ? Colors.white : (active ? c.text : c.textSecondary);
            // primary 悬停 `filter: brightness(1.06)`。
            final background = primary
                ? (active
                    ? Color.lerp(c.accent, Colors.white, 0.06)!
                    : c.accent)
                : (active ? c.hover : c.elevated);
            return AnimatedContainer(
              duration: ZtMotion.effective(
                context,
                const Duration(milliseconds: 150),
              ),
              curve: Curves.ease,
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: primary ? c.accent : c.divider),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (iconData != null) ...<Widget>[
                    AnimatedRotation(
                      turns: iconTurns,
                      duration: ZtMotion.effective(
                        context,
                        const Duration(milliseconds: 500),
                      ),
                      curve: ZtMotion.outExpo,
                      child: Icon(iconData, size: 14, color: foreground),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: foreground,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
