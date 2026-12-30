import 'package:flutter/material.dart';

import '../theme/motion.dart';

class LyricView extends StatefulWidget {
  const LyricView({
    super.key,
    required this.lines,
    required this.currentIndex,
  });

  final List<String> lines;
  final int currentIndex;

  @override
  State<LyricView> createState() => _LyricViewState();
}

class _LyricViewState extends State<LyricView> {
  static const double _rowHeight = 46;

  final ScrollController _controller = ScrollController();

  @override
  void didUpdateWidget(covariant LyricView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex != oldWidget.currentIndex) {
      _centerOn(widget.currentIndex);
    }
  }

  void _centerOn(int index) {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    final target = (index * _rowHeight -
            position.viewportDimension / 2 +
            _rowHeight / 2)
        .clamp(0.0, position.maxScrollExtent)
        .toDouble();
    _controller.animateTo(
      target,
      duration: ZtMotion.effective(context, ZtMotion.slow),
      curve: ZtMotion.emphasized,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: _controller,
      itemExtent: _rowHeight,
      padding: const EdgeInsets.symmetric(vertical: 96),
      itemCount: widget.lines.length,
      itemBuilder: (context, i) {
        final active = i == widget.currentIndex;
        return AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 220),
          style: TextStyle(
            fontSize: active ? 19 : 15,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: Colors.white.withValues(alpha: active ? 0.95 : 0.38),
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                widget.lines[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        );
      },
    );
  }
}
