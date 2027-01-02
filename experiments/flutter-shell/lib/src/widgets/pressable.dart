import 'package:flutter/material.dart';

import '../theme/motion.dart';

/// 按下即缩放反馈的可点击容器（apple-design：按下即给反馈，移开取消，业务动作在点击完成时提交）。
/// 替代 Material InkWell 的水波纹，用于卡片、列表项、按钮。
class ZtPressable extends StatefulWidget {
  const ZtPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = ZtMotion.pressScale,
    this.semanticLabel,
    this.behavior = HitTestBehavior.opaque,
    this.hoverColor,
    this.borderRadius,
    this.onPressChange,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final String? semanticLabel;
  final HitTestBehavior behavior;
  final Color? hoverColor;
  final BorderRadius? borderRadius;

  /// 组件自身另有局部按压动效（如侧栏只缩放图标）时监听状态。
  final ValueChanged<bool>? onPressChange;

  @override
  State<ZtPressable> createState() => _ZtPressableState();
}

class _ZtPressableState extends State<ZtPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _scaleController = AnimationController(
    vsync: this,
    value: 1,
  );
  bool _pressed = false;
  bool _hovered = false;

  @override
  void dispose() {
    _scaleController.dispose();
    super.dispose();
  }

  void _setPressed(bool value) {
    if (widget.onTap == null) return;
    if (_pressed == value) return;
    if (mounted) setState(() => _pressed = value);
    widget.onPressChange?.call(value);
    _animateScale(value ? widget.pressedScale : 1);
  }

  void _animateScale(double target) {
    if (ZtMotion.reduced(context)) {
      _scaleController.stop();
      _scaleController.value = 1;
      return;
    }
    final pressed = target != 1;
    _scaleController.animateTo(
      target,
      duration: pressed ? ZtMotion.press : ZtMotion.release,
      curve: pressed ? ZtMotion.pressCurve : ZtMotion.releaseCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduced = ZtMotion.reduced(context);
    if (reduced && _scaleController.value != 1) _scaleController.value = 1;
    Widget content = widget.child;
    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor:
            widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) {
          _setPressed(false);
          setState(() => _hovered = false);
        },
        child: Listener(
          // Raw pointer feedback is synchronous. onTapDown can wait for the
          // gesture arena (100ms on Flutter), missing DEV's 90ms press timing.
          onPointerDown: (_) => _setPressed(true),
          onPointerUp: (_) => _setPressed(false),
          onPointerCancel: (_) => _setPressed(false),
          child: GestureDetector(
            behavior: widget.behavior,
            onTapCancel: () => _setPressed(false),
            onTapUp: (_) => _setPressed(false),
            onLongPressStart: (_) => _setPressed(true),
            onLongPressEnd: (_) => _setPressed(false),
            onLongPressCancel: () => _setPressed(false),
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: ScaleTransition(
              scale: _scaleController,
              child: AnimatedContainer(
                duration: ZtMotion.effective(context, ZtMotion.fast),
                curve: ZtMotion.outExpo,
                decoration: BoxDecoration(
                  color: widget.hoverColor != null && _hovered
                      ? widget.hoverColor
                      : Colors.transparent,
                  borderRadius: widget.borderRadius,
                ),
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
