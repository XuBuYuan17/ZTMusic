import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/hover_builder.dart';
import '../../widgets/pressable.dart';

/// 发现页减负区 / 社交预览共用的小卡片，对照 `origin/DEV:src/lib/components/PreviewCard.svelte`：
/// 1:1 封面（移动端 4:5，由 [coverAspectRatio] 决定）、13px 标题（两行）、11.5px 副标题、
/// 悬停/聚焦浮出右下角播放键；渐变占位块代替网络封面。
class PreviewCard extends StatefulWidget {
  const PreviewCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.colors = const <Color>[Color(0xFF7C6CF0), Color(0xFF2E3A8C)],
    this.label = '',
    this.size = 140,
    this.onTap,
    this.onPlay,
    this.badge,
    this.coverAspectRatio = 1,
    this.playSemanticLabel,
  });

  final String title;
  final String subtitle;
  final List<Color> colors;
  final String label;

  /// 卡片宽度；高度由封面比例与文字决定。
  final double size;
  final VoidCallback? onTap;
  final VoidCallback? onPlay;

  /// 封面左上角标文案（如「新碟」）；null 或空串时不显示。
  final String? badge;

  /// 封面宽高比：桌面 1（1:1），移动端发现页 4/5（宽/高 = 0.8）。
  final double coverAspectRatio;

  /// 播放键的无障碍标签；缺省为 `播放 <title>`。
  final String? playSemanticLabel;

  String get _coverLabel {
    if (label.isNotEmpty) return label;
    // 按 rune 取首个码点，避免把 emoji 代理对截成半个字符
    if (title.isNotEmpty) return String.fromCharCode(title.runes.first);
    return '♪';
  }

  @override
  State<PreviewCard> createState() => _PreviewCardState();
}

class _PreviewCardState extends State<PreviewCard> {
  static const Duration _hoverDuration = Duration(milliseconds: 260);
  bool _hovered = false;
  bool _focusWithin = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final reduced = ZtMotion.reduced(context);
    final lifted = _hovered && !reduced;
    final showPlay = widget.onPlay != null && (_hovered || _focusWithin);
    final radius = BorderRadius.circular(ZtRadii.md);

    final cover = TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: lifted ? 1.0 : 0.0),
      duration: reduced ? Duration.zero : _PreviewCardState._hoverDuration,
      curve: ZtMotion.outExpo,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, -4 * t),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: <BoxShadow>[
              BoxShadow.lerp(
                const BoxShadow(
                  color: Color(0x26000000),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
                const BoxShadow(
                  color: Color(0x42000000),
                  blurRadius: 28,
                  offset: Offset(0, 12),
                ),
                t,
              )!,
            ],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: c.divider),
          ),
          child: child,
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: AspectRatio(
          aspectRatio:
              widget.coverAspectRatio <= 0 ? 1 : widget.coverAspectRatio,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: widget.colors,
                  ),
                ),
                child: Center(
                  child: Text(
                    widget._coverLabel,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: 0.92),
                    ),
                  ),
                ),
              ),
              if (widget.badge != null && widget.badge!.isNotEmpty)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      widget.badge!,
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              if (widget.onPlay != null)
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: IgnorePointer(
                    ignoring: !showPlay,
                    child: AnimatedOpacity(
                      duration: reduced ? Duration.zero : ZtMotion.fast,
                      curve: Curves.ease,
                      opacity: showPlay ? 1 : 0,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: showPlay ? 1 : 0),
                        duration: reduced ? Duration.zero : _hoverDuration,
                        curve: ZtMotion.outExpo,
                        builder: (context, t, child) => Transform.translate(
                          offset: Offset(0, 5 * (1 - t)),
                          child: Transform.scale(
                            scale: 0.92 + 0.08 * t,
                            child: child,
                          ),
                        ),
                        child: FocusableActionDetector(
                          actions: <Type, Action<Intent>>{
                            ActivateIntent: CallbackAction<ActivateIntent>(
                              onInvoke: (_) {
                                widget.onPlay?.call();
                                return null;
                              },
                            ),
                          },
                          child: ZtHoverBuilder(
                            builder: (context, hovered, child) {
                              final playBg =
                                  hovered ? c.accent : const Color(0xAD121216);
                              final playBorder = hovered
                                  ? c.accent
                                  : Colors.white.withValues(alpha: 0.24);
                              return ZtPressable(
                                onTap: widget.onPlay,
                                semanticLabel: widget.playSemanticLabel ??
                                    '播放 ${widget.title}',
                                pressedScale: 0.92,
                                borderRadius: BorderRadius.circular(16),
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: playBg,
                                    shape: BoxShape.circle,
                                    border: Border.all(color: playBorder),
                                  ),
                                  child: const Icon(
                                    Icons.play_arrow_rounded,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                              );
                            },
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
    );

    final text = Padding(
      padding: const EdgeInsets.only(top: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            widget.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              height: 1.35,
              color: c.text,
            ),
          ),
          if (widget.subtitle.isNotEmpty) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              widget.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.35,
                color: c.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );

    return FocusableActionDetector(
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      onFocusChange: (value) => setState(() => _focusWithin = value),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: ZtPressable(
          onTap: widget.onTap,
          semanticLabel: '打开 ${widget.title}',
          borderRadius: radius,
          child: SizedBox(
            width: widget.size,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[cover, text],
            ),
          ),
        ),
      ),
    );
  }
}
