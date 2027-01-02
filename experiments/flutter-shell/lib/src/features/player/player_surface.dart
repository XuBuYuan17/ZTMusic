import 'dart:async' show Timer;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 进度条拇指缩放曲线（原版 `.pb-thumb` / `.am-progress-thumb` 的 ease-spring）。
const Curve _thumbSpringCurve = Cubic(0.22, 0.82, 0.28, 1.04);

/// 播放模式：对应原版 `PlayMode` 的 list / repeat / shuffle 三态循环。
enum PlayerControlMode { list, repeat, shuffle }

String formatPlayerClock(double seconds) {
  final total = seconds.isFinite ? seconds.floor() : 0;
  final safe = total < 0 ? 0 : total;
  final m = safe ~/ 60;
  final s = safe % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// 封面：双色渐变 + 首字占位（暂无网络封面）。桌面对应 `.ly-cover`（圆角 20、投影），
/// 移动端对应 `.am-flying-cover`（radius-artwork = 8%、无投影）。
class PlayerCover extends StatelessWidget {
  const PlayerCover({
    super.key,
    required this.colors,
    required this.label,
    required this.size,
    required this.radius,
    this.playing = true,
    this.shadow = true,
  });

  final List<Color> colors;
  final String label;
  final double size;
  final double radius;
  final bool playing;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final gradColors = colors.length >= 2
        ? colors
        : [colors.isEmpty ? const Color(0xFF3A3A44) : colors.first, const Color(0xFF16161C)];
    return AnimatedOpacity(
      opacity: playing ? 1 : 0.94,
      duration: ZtMotion.effective(context, const Duration(milliseconds: 420)),
      curve: ZtMotion.standard,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: gradColors,
          ),
          boxShadow: shadow
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.34),
                    blurRadius: 42,
                    offset: const Offset(0, 18),
                  ),
                ]
              : null,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: EdgeInsets.all(size * 0.08),
            child: Text(
              label,
              style: TextStyle(
                fontSize: size * 0.34,
                fontWeight: FontWeight.w800,
                color: Colors.white.withValues(alpha: 0.72),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 圆形按压按钮：对应 `.ly-ctrl-btn` / `.ly-star-btn` / `.zt-more-button` 等圆形图标按钮。
///
/// hover 与按压都在这里自己走：原版桌面控制键是
/// `transition: color .18s, background-color .18s, scale .26s cubic-bezier(.22,.82,.28,1.04)`
/// 且 `:active { scale: .88 }`；移动端 `:active` 用 `--motion-press`（100ms）+ `scale(.94)`。
class PlayerPressableCircle extends StatefulWidget {
  const PlayerPressableCircle({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.size,
    this.color,
    this.hoverColor,
    this.pressedColor,
    this.foreground,
    this.hoverForeground,
    this.pressedScale = 0.88,
    this.pressDuration,
    this.pressCurve = Curves.easeOut,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final double? size;
  final Color? color;
  final Color? hoverColor;

  /// 按下时的底色（移动端 `.am-ctrl-btn:active { background: rgba(255,255,255,.12) }`）。
  final Color? pressedColor;

  /// 图标/文字基色。只在没有硬编码颜色的子节点上生效（Icon 显式 color 会优先）。
  final Color? foreground;

  /// hover 提亮色：原版 `.ly-ctrl-btn:hover { color: #fff }`。
  final Color? hoverForeground;
  final double pressedScale;
  final Duration? pressDuration;
  final Curve pressCurve;
  final bool enabled;

  @override
  State<PlayerPressableCircle> createState() => _PlayerPressableCircleState();
}

class _PlayerPressableCircleState extends State<PlayerPressableCircle> {
  bool _hovered = false;
  bool _pressed = false;

  bool get _interactive => widget.enabled && widget.onTap != null;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final hovered = _hovered && _interactive;
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    final reduced = ZtMotion.reduced(context);
    Color? foreground = widget.foreground;
    if (hovered && widget.hoverForeground != null) foreground = widget.hoverForeground;

    Widget content = widget.child;
    if (foreground != null) {
      content = DefaultTextStyle.merge(
        style: TextStyle(color: foreground),
        child: IconTheme(data: IconThemeData(color: foreground), child: content),
      );
    }

    Color? background = hovered && widget.hoverColor != null ? widget.hoverColor : widget.color;
    if (_pressed && widget.pressedColor != null) background = widget.pressedColor;

    Widget body = AnimatedContainer(
      duration: duration,
      curve: ZtMotion.standard,
      width: widget.size,
      height: widget.size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: background,
      ),
      child: content,
    );

    body = AnimatedScale(
      scale: _pressed && !reduced ? widget.pressedScale : 1.0,
      duration: reduced ? Duration.zero : (widget.pressDuration ?? const Duration(milliseconds: 110)),
      curve: widget.pressCurve,
      child: body,
    );

    return MouseRegion(
      onEnter: (_) {
        if (!_hovered) setState(() => _hovered = true);
      },
      onExit: (_) {
        if (_hovered || _pressed) {
          setState(() {
            _hovered = false;
            _pressed = false;
          });
        }
      },
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (_interactive) _setPressed(true);
        },
        onPointerUp: (_) => _setPressed(false),
        onPointerCancel: (_) => _setPressed(false),
        child: ZtPressable(
          onTap: widget.enabled ? widget.onTap : null,
          onLongPress: null,
          semanticLabel: widget.semanticLabel,
          // 按压缩放交给上面的 AnimatedScale（时长/曲线按原版），这里只管点击与语义。
          pressedScale: 1.0,
          borderRadius: BorderRadius.circular(999),
          child: body,
        ),
      ),
    );
  }
}

/// 44px 半透明圆形操作按钮（喜欢 / 更多），对应 `.ly-track-actions :is(.ly-star-btn, .zt-more-button)`
/// 与移动端 `.am-mobile-like` / `.am-more-btn`。
/// 原版：底色 `.14 → hover .20`，图标基色 `.92`（喜欢键为 `#fff`/主色）→ hover `#fff`。
class PlayerActionCircle extends StatelessWidget {
  const PlayerActionCircle({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
    this.iconSize = 22,
    this.color,
    this.hoverColor,
    this.iconQuarterTurns = 0,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;
  final double iconSize;
  final Color? color;

  /// hover 时图标的提亮色（默认 `#fff`；喜欢态红心传主色，保持 hover 不变色）。
  final Color? hoverColor;

  /// 原版 `.zt-more-glyph { transform: rotate(90deg) }`：三点图标旋转为竖向。
  final int iconQuarterTurns;

  @override
  Widget build(BuildContext context) {
    Widget glyph = Icon(icon, size: iconSize);
    if (iconQuarterTurns != 0) {
      glyph = RotatedBox(quarterTurns: iconQuarterTurns, child: glyph);
    }
    return PlayerPressableCircle(
      size: 44,
      onTap: onTap,
      semanticLabel: semanticLabel,
      color: Colors.white.withValues(alpha: 0.14),
      hoverColor: Colors.white.withValues(alpha: 0.20),
      pressedScale: 0.92,
      pressDuration: const Duration(milliseconds: 260),
      pressCurve: _thumbSpringCurve,
      foreground: color ?? Colors.white.withValues(alpha: 0.92),
      hoverForeground: hoverColor ?? Colors.white,
      child: glyph,
    );
  }
}

/// 顶部悬浮毛玻璃胶囊（`--floating-chrome-bg` + blur(20px) + 1px 白 16% 描边）。
class PlayerGlassPill extends StatelessWidget {
  const PlayerGlassPill({
    super.key,
    required this.child,
    this.height = 36,
    this.padding = const EdgeInsets.all(2),
  });

  final Widget child;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          height: height,
          padding: padding,
          decoration: BoxDecoration(
            color: const Color(0xFF242424).withValues(alpha: 0.68),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// 顶栏右侧 3 个入口（歌词匹配 / 播放设置 / 更多），尺寸 32。
class PlayerGlassIconButton extends StatelessWidget {
  const PlayerGlassIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PlayerPressableCircle(
      size: 32,
      onTap: onTap,
      semanticLabel: semanticLabel,
      hoverColor: Colors.white.withValues(alpha: 0.09),
      pressedScale: 0.9,
      pressDuration: const Duration(milliseconds: 260),
      pressCurve: _thumbSpringCurve,
      // 原版 `.ly-ctrl-btn:hover { color: #fff }`，基色 `.72`。
      foreground: Colors.white.withValues(alpha: 0.72),
      hoverForeground: Colors.white,
      child: Icon(icon, size: 20),
    );
  }
}

/// 顶栏左上角收起按钮 + 「正在播放」小标。
class PlayerTopLeftLabel extends StatelessWidget {
  const PlayerTopLeftLabel({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayerPressableCircle(
          size: 32,
          onTap: onClose,
          semanticLabel: '收起播放页',
          hoverColor: Colors.white.withValues(alpha: 0.09),
          pressedScale: 0.9,
          child: Icon(Icons.expand_more, size: 24, color: Colors.white.withValues(alpha: 0.78)),
        ),
        const SizedBox(width: 4),
        Text(
          '正在播放',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            letterSpacing: 1.2,
            color: Colors.white.withValues(alpha: 0.56),
          ),
        ),
      ],
    );
  }
}

/// 顶部居中收起把手（对照原版 `PlayerMorph.svelte` 的 `.pm-close`）：
/// 64x6 圆角条（浮现时 `rgba(255,255,255,.68)`）；唤醒区取原版 `inHandleZone` 的
/// 上限（顶部居中约 ±120px、y≤56），最后一次唤醒 1.8s 后淡出；
/// 点击或向下拖动收起，aria-label「收起歌词页」。
class PlayerCloseHandle extends StatefulWidget {
  const PlayerCloseHandle({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  State<PlayerCloseHandle> createState() => _PlayerCloseHandleState();
}

class _PlayerCloseHandleState extends State<PlayerCloseHandle> {
  bool _visible = false;
  Timer? _hideTimer;
  double _dragDy = 0;

  void _wake() {
    if (!_visible) setState(() => _visible = true);
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 1800), () {
      _hideTimer = null;
      if (mounted && _visible) setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = ZtMotion.reduced(context);
    final duration = ZtMotion.effective(context, const Duration(milliseconds: 200));
    return Tooltip(
      message: '点击或向下拖动收起',
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        onEnter: (_) => _wake(),
        onHover: (_) => _wake(),
        child: SizedBox(
          width: 240,
          height: 56,
          child: Semantics(
            button: true,
            label: '收起歌词页',
            child: IgnorePointer(
              ignoring: !_visible,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onClose,
                onVerticalDragStart: (_) => _dragDy = 0,
                onVerticalDragUpdate: (details) => _dragDy += details.delta.dy,
                onVerticalDragEnd: (details) {
                  final dy = _dragDy;
                  _dragDy = 0;
                  final velocity = details.primaryVelocity ?? 0.0;
                  if (dy > 56 || velocity > 320) widget.onClose();
                },
                child: Center(
                  child: AnimatedOpacity(
                    opacity: _visible ? 1 : 0,
                    duration: duration,
                    child: AnimatedScale(
                      scale: reduced ? 1 : (_visible ? 1 : 0.72),
                      duration: reduced ? Duration.zero : const Duration(milliseconds: 240),
                      curve: ZtMotion.standard,
                      child: Container(
                        width: 64,
                        height: 6,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.68),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 桌面端音量胶囊（`LyricsVolumeControl.svelte` + `.ly-volume-wrap`）：
/// 收起时 32px 圆形图标，展开后 216px 胶囊横向拖拽调节，填充色为主色 38%。
class PlayerVolumePill extends StatefulWidget {
  const PlayerVolumePill({
    super.key,
    required this.volume,
    required this.onChanged,
    required this.onToggleMute,
  });

  final double volume;
  final ValueChanged<double> onChanged;
  final VoidCallback onToggleMute;

  @override
  State<PlayerVolumePill> createState() => _PlayerVolumePillState();
}

class _PlayerVolumePillState extends State<PlayerVolumePill> {
  bool _open = false;

  void _toggleOpen() {
    if (!_open) {
      setState(() => _open = true);
    } else {
      widget.onToggleMute();
    }
  }

  void _setFromDx(double dx, double width) {
    if (width <= 0) return;
    widget.onChanged((dx / width).clamp(0.0, 1.0).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final volume = widget.volume.clamp(0.0, 1.0).toDouble();
    final iconColor = _open && volume >= 0.19
        ? Colors.white.withValues(alpha: 0.96)
        : Colors.white.withValues(alpha: 0.72);
    final expandDuration = ZtMotion.effective(context, const Duration(milliseconds: 320));
    return PlayerGlassPill(
      height: 36,
      padding: const EdgeInsets.all(2),
      child: AnimatedContainer(
        duration: expandDuration,
        curve: const Cubic(0.16, 1, 0.3, 1),
        width: _open ? 216 : 32,
        height: 32,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: _open ? Colors.white.withValues(alpha: 0.05) : Colors.transparent,
        ),
        child: Stack(
          children: [
            if (_open)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: 216 * volume,
                child: IgnorePointer(
                  child: ColoredBox(color: c.accent.withValues(alpha: 0.38)),
                ),
              ),
            Row(
              children: [
                if (_open)
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final width = constraints.maxWidth;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (details) => _setFromDx(details.localPosition.dx, width),
                          onHorizontalDragStart: (details) => _setFromDx(details.localPosition.dx, width),
                          onHorizontalDragUpdate: (details) => _setFromDx(details.localPosition.dx, width),
                          child: Semantics(
                            slider: true,
                            label: '音量',
                            value: '${(volume * 100).round()}%',
                            child: const SizedBox.expand(),
                          ),
                        );
                      },
                    ),
                  ),
                PlayerPressableCircle(
                  size: 32,
                  onTap: _toggleOpen,
                  semanticLabel: _open ? (volume > 0 ? '静音' : '取消静音') : '展开音量调节',
                  pressedScale: 0.9,
                  // 原版：收起态 hover 给 9% 底 + 图标提亮到 var(--text)。
                  hoverColor: _open ? null : Colors.white.withValues(alpha: 0.09),
                  pressDuration: const Duration(milliseconds: 260),
                  pressCurve: _thumbSpringCurve,
                  foreground: iconColor,
                  hoverForeground: _open ? null : Colors.white,
                  // 原版 `volume-full` / `volume-off` 按音量切换图标。
                  child: Icon(
                    volume > 0 ? Icons.volume_up : Icons.volume_off,
                    size: 22,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 进度条（对照 `ProgressBar.svelte` 的 desktop / mobile 两种形态）。
/// 桌面：6px 细轨 hover/拖动时 8px，白色 94% 填充 + 14px 拇指；时间行三段
/// （当前 / 居中音质微标 `.pb-quality` / 右侧剩余-总时长切换按钮）。
/// 移动：8px 轨道、18px 拇指、13px 白色 72% 时间行。
class PlayerProgressBar extends StatefulWidget {
  const PlayerProgressBar({
    super.key,
    required this.position,
    required this.duration,
    required this.scale,
    required this.mobile,
    required this.onSeek,
    this.enabled = true,
    this.qualityLabel = '',
  });

  final ValueListenable<double> position;
  final double duration;
  final double scale;
  final bool mobile;
  final ValueChanged<double> onSeek;
  final bool enabled;

  /// 音质微标文案（原版 `playbackQualityLabel`，桌面端才有；空则占位不显示）。
  final String qualityLabel;

  @override
  State<PlayerProgressBar> createState() => _PlayerProgressBarState();
}

class _PlayerProgressBarState extends State<PlayerProgressBar> {
  bool _dragging = false;
  double _dragRatio = 0;
  bool _hovering = false;
  bool _showRemaining = true;

  void _setRatio(double dx, double width) {
    if (width <= 0) return;
    setState(() => _dragRatio = (dx / width).clamp(0.0, 1.0).toDouble());
  }

  void _commit(double width) {
    if (!widget.enabled) return;
    widget.onSeek(_dragRatio * widget.duration);
  }

  @override
  Widget build(BuildContext context) {
    final mobile = widget.mobile;
    final scale = widget.scale;
    final duration = widget.duration > 0 ? widget.duration : 1.0;
    final reduced = ZtMotion.reduced(context);
    final timeSize = mobile ? 13.0 : (12 * scale).clamp(10.0, 13.0).toDouble();
    final timeColor = Colors.white.withValues(alpha: mobile ? 0.72 : 0.55);

    return ValueListenableBuilder<double>(
      valueListenable: widget.position,
      builder: (context, raw, _) {
        final position = raw.clamp(0.0, duration).toDouble();
        final ratio = _dragging ? _dragRatio : (position / duration).clamp(0.0, 1.0).toDouble();
        final display = _dragging ? _dragRatio * duration : position;
        final remaining = duration - display;
        final trackHeight = mobile ? 8.0 : ((_hovering || _dragging) ? 8.0 : 6.0);
        final trackColor = Colors.white.withValues(alpha: mobile ? 0.24 : ((_hovering || _dragging) ? 0.30 : 0.22));
        final fillColor = Colors.white.withValues(alpha: mobile ? 1.0 : 0.94);
        final thumbSize = mobile ? 18.0 : 14.0;
        // 原版 `.pb-thumb[hidden]`：桌面端未开始播放（time ≤ 0）时不显示拇指，拖拽除外。
        final showThumb = (_hovering || _dragging) && (mobile || _dragging || position > 0);
        final trackDuration = ZtMotion.effective(context, const Duration(milliseconds: 180));
        final railDuration = ZtMotion.effective(context, const Duration(milliseconds: 240));

        Widget track = LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final bool active = widget.enabled;
            return MouseRegion(
              cursor: active ? SystemMouseCursors.click : MouseCursor.defer,
              onEnter: (_) {
                if (!_hovering) setState(() => _hovering = true);
              },
              onExit: (_) {
                if (_hovering && mounted) setState(() => _hovering = false);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: active
                    ? (details) {
                        setState(() {
                          _dragging = true;
                          _dragRatio = (details.localPosition.dx / width).clamp(0.0, 1.0).toDouble();
                        });
                      }
                    : null,
                onTapUp: active
                    ? (_) {
                        _commit(width);
                        if (_dragging) setState(() => _dragging = false);
                      }
                    : null,
                onTapCancel: active ? () => setState(() => _dragging = false) : null,
                onHorizontalDragStart: active
                    ? (details) {
                        setState(() {
                          _dragging = true;
                          _dragRatio = (details.localPosition.dx / width).clamp(0.0, 1.0).toDouble();
                        });
                      }
                    : null,
                onHorizontalDragUpdate: active
                    ? (details) => _setRatio(details.localPosition.dx, width)
                    : null,
                onHorizontalDragEnd: active
                    ? (_) {
                        _commit(width);
                        if (_dragging) setState(() => _dragging = false);
                      }
                    : null,
                onHorizontalDragCancel: active ? () => setState(() => _dragging = false) : null,
                child: SizedBox(
                  height: 18,
                  width: width,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedContainer(
                        duration: railDuration,
                        curve: const Cubic(0.2, 0, 0, 1),
                        height: trackHeight,
                        width: width,
                        decoration: BoxDecoration(
                          color: trackColor,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: AnimatedContainer(
                          duration: railDuration,
                          height: trackHeight,
                          width: width,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Transform.scale(
                              scaleX: ratio,
                              alignment: Alignment.centerLeft,
                              child: Container(height: double.infinity, color: fillColor),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: ratio * width - thumbSize / 2,
                        top: (18 - thumbSize) / 2,
                        child: IgnorePointer(
                          child: AnimatedOpacity(
                            opacity: showThumb ? 1 : 0,
                            duration: trackDuration,
                            child: AnimatedScale(
                              scale: showThumb ? 1 : (mobile ? 0.62 : 0.7),
                              duration: reduced ? Duration.zero : const Duration(milliseconds: 260),
                              curve: _thumbSpringCurve,
                              child: Container(
                                width: thumbSize,
                                height: thumbSize,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Colors.white,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.3),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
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
          },
        );

        final timeStyle = TextStyle(
          fontSize: timeSize,
          fontWeight: mobile ? FontWeight.w500 : FontWeight.w400,
          height: mobile ? 1.0 : 1.1,
          color: timeColor,
          fontFeatures: const [FontFeature('tnum')],
        );
        final currentTime = Text(formatPlayerClock(display), style: timeStyle);
        final toggleTime = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _showRemaining = !_showRemaining),
          child: Text(
            _showRemaining ? '-${formatPlayerClock(remaining)}' : formatPlayerClock(duration),
            style: timeStyle,
          ),
        );
        // 原版 `.pb-quality`：小音频条图标 + 音质文案，`rgba(255,255,255,.42)`。
        final qualityLabel = widget.qualityLabel;
        final quality = (!mobile && qualityLabel.isNotEmpty)
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.graphic_eq,
                    size: 12,
                    color: Colors.white.withValues(alpha: 0.42),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    qualityLabel,
                    style: TextStyle(
                      fontSize: (11 * scale).clamp(9.0, 12.0).toDouble(),
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.42),
                    ),
                  ),
                ],
              )
            : const SizedBox.shrink();

        final times = mobile
            ? Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [currentTime, toggleTime],
              )
            : Row(
                children: [
                  currentTime,
                  Expanded(child: Center(child: quality)),
                  toggleTime,
                ],
              );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            track,
            SizedBox(height: mobile ? 6 : 6.4),
            times,
          ],
        );
      },
    );
  }
}

/// 桌面播放控制行（`.ly-play-row`，`PlaybackControls variant="lyrics"`）：
/// 模式（循环 list → repeat → shuffle）、上一首、播放/暂停、下一首、队列，5 格等宽铺满。
class PlayerDesktopPlayRow extends StatelessWidget {
  const PlayerDesktopPlayRow({
    super.key,
    required this.scale,
    required this.mode,
    required this.playing,
    required this.queueActive,
    required this.onCycleMode,
    required this.onPrevious,
    required this.onTogglePlay,
    required this.onNext,
    required this.onQueue,
  });

  final double scale;
  final PlayerControlMode mode;
  final bool playing;
  final bool queueActive;
  final VoidCallback onCycleMode;
  final VoidCallback onPrevious;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;
  final VoidCallback onQueue;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final ctrl = (54 * scale).clamp(46.0, 62.0).toDouble();
    final playSize = (74 * scale).clamp(62.0, 82.0).toDouble();
    final iconSize = (30 * scale).clamp(24.0, 34.0).toDouble();
    final skipSize = (40 * scale).clamp(32.0, 44.0).toDouble();
    final playIcon = (48 * scale).clamp(40.0, 54.0).toDouble();
    final ctrlColor = Colors.white.withValues(alpha: 0.78);
    final modeActive = mode != PlayerControlMode.list;
    final modeIcon = mode == PlayerControlMode.shuffle ? Icons.shuffle : Icons.repeat;

    final double slotWidth = ctrl * 4 + playSize;
    final EdgeInsets padding = EdgeInsets.symmetric(vertical: (6 * scale).clamp(2.0, 8.0).toDouble());

    Widget buildRow(double width) {
      // 原版 `.ly-ctrl-btn`：基色 `.78` → hover `#fff` + 底色 `.08`；
      // `.active`（循环/队列选中）走主色且不升起底色；`:active { scale: .88 }` 260ms 弹簧。
      Widget controlButton({
        required IconData glyph,
        required double glyphSize,
        required String label,
        required VoidCallback onTap,
        Color? foreground,
        Color? hoverForeground,
        bool active = false,
      }) {
        return PlayerPressableCircle(
          size: ctrl,
          onTap: onTap,
          semanticLabel: label,
          hoverColor: active ? null : Colors.white.withValues(alpha: 0.08),
          pressedScale: 0.88,
          pressDuration: const Duration(milliseconds: 260),
          pressCurve: _thumbSpringCurve,
          foreground: foreground ?? ctrlColor,
          hoverForeground: hoverForeground ?? (active ? c.accent : Colors.white),
          child: Icon(glyph, size: glyphSize),
        );
      }

      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          controlButton(
            glyph: modeIcon,
            glyphSize: iconSize,
            label: mode == PlayerControlMode.list
                ? '顺序播放'
                : mode == PlayerControlMode.repeat
                    ? '单曲循环'
                    : '随机播放',
            onTap: onCycleMode,
            active: modeActive,
            foreground: modeActive ? c.accent : null,
          ),
          controlButton(
            glyph: Icons.skip_previous_rounded,
            glyphSize: skipSize,
            label: '上一首',
            onTap: onPrevious,
          ),
          PlayerPressableCircle(
            size: playSize,
            onTap: onTogglePlay,
            semanticLabel: playing ? '暂停' : '播放',
            pressedScale: 0.88,
            pressDuration: const Duration(milliseconds: 260),
            pressCurve: _thumbSpringCurve,
            // 原版 `.ly-play-btn:hover { background: transparent }`：只有按压缩放。
            foreground: Colors.white,
            child: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: playing ? playIcon : playIcon * 1.06,
            ),
          ),
          controlButton(
            glyph: Icons.skip_next_rounded,
            glyphSize: skipSize,
            label: '下一首',
            onTap: onNext,
          ),
          controlButton(
            // 原版队列键用 `Icon name="list"`（左对齐横线组），非 queue_music。
            glyph: Icons.notes,
            glyphSize: iconSize,
            label: '播放列表',
            onTap: onQueue,
            active: queueActive,
            foreground: queueActive ? c.accent : null,
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final double available = constraints.hasBoundedWidth ? constraints.maxWidth : slotWidth;
        if (available < slotWidth) {
          // 极窄窗口：整行等比缩小，避免 Flex 溢出。
          return FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(padding: padding, child: SizedBox(width: slotWidth, child: buildRow(slotWidth))),
          );
        }
        return Padding(padding: padding, child: buildRow(available));
      },
    );
  }
}

/// 移动端三角控制（上一首 / 播放暂停 / 下一首），对应 `.ly-play-row .am-play-row`（首尾按钮隐藏，
/// 循环与队列挪到页脚）。
class PlayerMobilePlayRow extends StatelessWidget {
  const PlayerMobilePlayRow({
    super.key,
    required this.playing,
    required this.onPrevious,
    required this.onTogglePlay,
    required this.onNext,
  });

  final bool playing;
  final VoidCallback onPrevious;
  final VoidCallback onTogglePlay;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final playSize = (width * 0.16).clamp(60.0, 68.0).toDouble();
    final playIcon = (width * 0.12).clamp(44.0, 52.0).toDouble();
    final ctrlIcon = (width * 0.09).clamp(32.0, 38.0).toDouble();
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        // 移动端 `.am-ctrl-btn:active`：`scale(.94)` + `rgba(255,255,255,.12)` 底色，
        // 时长走 `--motion-press`（100ms）。
        PlayerPressableCircle(
          size: 48,
          onTap: onPrevious,
          semanticLabel: '上一首',
          pressedScale: 0.94,
          pressedColor: Colors.white.withValues(alpha: 0.12),
          pressDuration: const Duration(milliseconds: 100),
          foreground: Colors.white.withValues(alpha: 0.95),
          child: Icon(Icons.skip_previous_rounded, size: ctrlIcon),
        ),
        PlayerPressableCircle(
          size: playSize,
          onTap: onTogglePlay,
          semanticLabel: playing ? '暂停' : '播放',
          pressedScale: 0.94,
          pressDuration: const Duration(milliseconds: 100),
          foreground: Colors.white,
          child: Icon(
            playing ? Icons.pause : Icons.play_arrow_rounded,
            size: playIcon,
          ),
        ),
        PlayerPressableCircle(
          size: 48,
          onTap: onNext,
          semanticLabel: '下一首',
          pressedScale: 0.94,
          pressedColor: Colors.white.withValues(alpha: 0.12),
          pressDuration: const Duration(milliseconds: 100),
          foreground: Colors.white.withValues(alpha: 0.95),
          child: Icon(Icons.skip_next_rounded, size: ctrlIcon),
        ),
      ],
    );
  }
}

/// 移动端页脚（`.am-mobile-footer`）：词（点击切歌词页、长按开歌词设置）、播放模式、播放队列。
class PlayerMobileFooter extends StatelessWidget {
  const PlayerMobileFooter({
    super.key,
    required this.mode,
    required this.onLyrics,
    required this.onLyricsLongPress,
    required this.onCycleMode,
    required this.onQueue,
  });

  final PlayerControlMode mode;
  final VoidCallback onLyrics;
  final VoidCallback onLyricsLongPress;
  final VoidCallback onCycleMode;
  final VoidCallback onQueue;

  @override
  Widget build(BuildContext context) {
    final modeIcon = mode == PlayerControlMode.shuffle
        ? Icons.shuffle
        : mode == PlayerControlMode.repeat
            ? Icons.repeat_one
            : Icons.repeat;
    final color = Colors.white.withValues(alpha: 0.75);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        ZtPressable(
          onTap: onLyrics,
          onLongPress: onLyricsLongPress,
          semanticLabel: '显示歌词，长按打开歌词设置',
          pressedScale: 0.92,
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Text(
                '词',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: color, height: 1),
              ),
            ),
          ),
        ),
        PlayerPressableCircle(
          size: 48,
          onTap: onCycleMode,
          semanticLabel: '切换播放模式',
          pressedScale: 0.94,
          child: Icon(modeIcon, size: 25, color: color),
        ),
        PlayerPressableCircle(
          size: 48,
          onTap: onQueue,
          semanticLabel: '播放队列',
          pressedScale: 0.94,
          child: Icon(Icons.queue_music, size: 25, color: color),
        ),
      ],
    );
  }
}

/// 桌面右下角歌词工具胶囊（`.ly-dock`）：双语翻译切换 + 词源（歌词匹配）。
class PlayerLyricDock extends StatelessWidget {
  const PlayerLyricDock({
    super.key,
    required this.showTranslation,
    required this.onToggleTranslation,
    required this.onLyricSettings,
    this.menuOpen = false,
  });

  final bool showTranslation;
  final VoidCallback onToggleTranslation;
  final VoidCallback onLyricSettings;

  /// 歌词设置面板是否打开：原版 `LyricsDock` 的 `menuOpen`，打开时「源」按钮高亮。
  final bool menuOpen;

  @override
  Widget build(BuildContext context) {
    Widget dockButton({required Widget child, required bool active, required String label, required VoidCallback onTap}) {
      return PlayerPressableCircle(
        size: 34,
        onTap: onTap,
        semanticLabel: label,
        color: active ? Colors.white.withValues(alpha: 0.08) : Colors.transparent,
        hoverColor: Colors.white.withValues(alpha: 0.08),
        pressedScale: 0.92,
        child: DefaultTextStyle(
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            height: 1,
            color: active ? Colors.white : Colors.white.withValues(alpha: 0.72),
          ),
          child: IconTheme(
            data: IconThemeData(color: active ? Colors.white : Colors.white.withValues(alpha: 0.72)),
            child: child,
          ),
        ),
      );
    }

    return PlayerGlassPill(
      height: 40,
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          dockButton(
            active: showTranslation,
            label: '双语翻译',
            onTap: onToggleTranslation,
            child: const Icon(Icons.translate, size: 19),
          ),
          dockButton(
            active: menuOpen,
            label: '词源选择',
            onTap: onLyricSettings,
            child: const Text('源'),
          ),
        ],
      ),
    );
  }
}
