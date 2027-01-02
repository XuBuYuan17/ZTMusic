import 'package:flutter/widgets.dart';

/// 把鼠标悬停状态交给 [builder]。
///
/// `ZtPressable.hoverColor` 画在子节点后面，子节点自带不透明底色时看不到悬停反馈；
/// 这类按钮用它直接改自己的底色。
class ZtHoverBuilder extends StatefulWidget {
  const ZtHoverBuilder({super.key, required this.builder, this.child});

  final Widget Function(BuildContext context, bool hovered, Widget? child)
      builder;
  final Widget? child;

  @override
  State<ZtHoverBuilder> createState() => _ZtHoverBuilderState();
}

class _ZtHoverBuilderState extends State<ZtHoverBuilder> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      opaque: false,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: widget.builder(context, _hovered, widget.child),
    );
  }
}
