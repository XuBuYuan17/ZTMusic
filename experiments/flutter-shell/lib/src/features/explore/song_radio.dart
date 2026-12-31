import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/track_tile.dart';
import 'editorial_cards.dart';

/// 「多元旋律之旅」曲目区，对照 `components/NewSongsModule.svelte`：
/// 标题 + 右侧「播放全部 / 换一批」，下面是 3 列小封面行网格（每批 6 首）。
class ZtSongRadioModule extends StatefulWidget {
  const ZtSongRadioModule({
    super.key,
    required this.title,
    required this.songs,
    required this.onPlayTrack,
    this.footer,
    this.batchSize = 6,
  });

  final String title;
  final List<ZtTrack> songs;
  final ValueChanged<ZtTrack> onPlayTrack;
  final Widget? footer;
  final int batchSize;

  @override
  State<ZtSongRadioModule> createState() => _ZtSongRadioModuleState();
}

class _ZtSongRadioModuleState extends State<ZtSongRadioModule> {
  int _batch = 0;
  int _swapToken = 0;

  int get _batchCount {
    if (widget.batchSize <= 0) return 1;
    final count = (widget.songs.length / widget.batchSize).ceil();
    return count < 1 ? 1 : count;
  }

  List<ZtTrack> get _visible {
    if (widget.batchSize <= 0) return widget.songs;
    final safe = _batch < _batchCount ? _batch : 0;
    final start = safe * widget.batchSize;
    if (start >= widget.songs.length) return const <ZtTrack>[];
    final end = start + widget.batchSize;
    return widget.songs.sublist(start, end > widget.songs.length ? widget.songs.length : end);
  }

  void _nextBatch() {
    setState(() {
      if (_batchCount > 1) _batch = (_batch + 1) % _batchCount;
      _swapToken++;
    });
  }

  void _playAll() {
    final first = _visible.isEmpty ? null : _visible.first;
    if (first != null) widget.onPlayTrack(first);
  }

  Widget _row(List<ZtTrack> items, int cols) {
    final children = <Widget>[];
    for (var col = 0; col < cols; col++) {
      if (col > 0) children.add(const SizedBox(width: 18));
      final int index = col;
      children.add(
        Expanded(
          child: index < items.length
              ? TrackTile(track: items[index])
              : const SizedBox(height: 1),
        ),
      );
    }
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }

  Widget _grid(List<ZtTrack> items, double width) {
    final cols = width >= 720 ? 3 : (width >= 480 ? 2 : 1);
    final rows = <Widget>[];
    for (var start = 0; start < items.length; start += cols) {
      final end = start + cols;
      rows.add(
        _row(
          items.sublist(start, end > items.length ? items.length : end),
          cols,
        ),
      );
      if (end < items.length) rows.add(const SizedBox(height: 6));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: rows);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final items = _visible;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: c.text,
                ),
              ),
            ),
            const SizedBox(width: 10),
            ZtPillButton(
              label: '播放全部',
              icon: Icons.play_arrow_rounded,
              primary: true,
              onTap: _playAll,
            ),
            const SizedBox(width: 8),
            ZtPillButton(
              label: '换一批',
              icon: Icons.restart_alt,
              onTap: _nextBatch,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (items.isNotEmpty)
          LayoutBuilder(
            builder: (context, constraints) => AnimatedSwitcher(
              duration: ZtMotion.effective(context, ZtMotion.medium),
              switchInCurve: ZtMotion.standard,
              switchOutCurve: Curves.easeIn,
              child: SizedBox(
                key: ValueKey<String>('${_batch}-$_swapToken-${items.length}'),
                width: constraints.maxWidth,
                child: _grid(items, constraints.maxWidth),
              ),
            ),
          ),
        if (widget.footer != null) widget.footer!,
      ],
    );
  }
}
