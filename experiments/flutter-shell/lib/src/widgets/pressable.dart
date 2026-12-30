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
    this.pressedScale = 0.97,
    this.semanticLabel,
    this.behavior = HitTestBehavior.opaque,
    this.hoverColor,
    this.borderRadius,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final String? semanticLabel;
  final HitTestBehavior behavior;
  final Color? hoverColor;
  final BorderRadius? borderRadius;

  @override
  State<ZtPressable> createState() => _ZtPressableState();
}

class _ZtPressableState extends State<ZtPressable> {
  bool _pressed = false;
  bool _hovered = false;

  void _setPressed(bool value) {
    if (_pressed == value || widget.onTap == null) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = ZtMotion.reduced(context);
    Widget content = widget.child;
    if (widget.hoverColor != null && _hovered) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          color: widget.hoverColor,
          borderRadius: widget.borderRadius,
        ),
        child: content,
      );
    }
    return Semantics(
      button: widget.onTap != null,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) {
          _setPressed(false);
          setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: widget.behavior,
          onTapDown: (_) => _setPressed(true),
          onTapCancel: () => _setPressed(false),
          onTapUp: (_) => _setPressed(false),
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: AnimatedScale(
            scale: _pressed && !reduced ? widget.pressedScale : 1.0,
            duration: reduced ? Duration.zero : const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            child: content,
          ),
        ),
      ),
    );
  }
}
