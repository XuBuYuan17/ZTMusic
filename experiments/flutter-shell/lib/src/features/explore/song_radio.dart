import 'dart:async' show Timer;

import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/track_tile.dart';
import 'discover_song_row.dart';
import 'editorial_cards.dart';

/// 「多元旋律之旅」曲目区，对照 `origin/DEV:src/lib/components/NewSongsModule.svelte`：
/// 标题 + 右侧「播放全部 / 换一批」，下面每批 6 首。桌面固定 3 列；手持端沿用原有行样式。
class ZtSongRadioModule extends StatefulWidget {
  const ZtSongRadioModule({
    super.key,
    required this.title,
    required this.songs,
    required this.onPlayTrack,
    required this.onPlayAll,
    this.onRefresh,
    this.loading = false,
    this.isMobile = false,
    this.footer,
    this.batchSize = 6,
  }) : assert(batchSize > 0);

  final String title;
  final List<ZtTrack> songs;
  final ValueChanged<ZtTrack> onPlayTrack;

  /// 「播放全部」：把当前这一批整体入列。
  final ValueChanged<List<ZtTrack>> onPlayAll;

  /// 只有一批时「换一批」改为重新请求；为 null 则只重播切换动效。
  final Future<void> Function()? onRefresh;

  /// 首次加载且还没有曲目时显示骨架行。
  final bool loading;
  final bool isMobile;
  final Widget? footer;
  final int batchSize;

  @override
  State<ZtSongRadioModule> createState() => _ZtSongRadioModuleState();
}

class _ZtSongRadioModuleState extends State<ZtSongRadioModule> {
  static const Duration _spinLock = Duration(milliseconds: 520);
  static const Duration _swapDelay = Duration(milliseconds: 180);

  int _batch = 0;
  int _swapToken = 0;
  bool _spinning = false;
  bool _refreshing = false;
  Timer? _spinTimer;
  Timer? _swapTimer;

  int get _batchCount {
    final count = (widget.songs.length / widget.batchSize).ceil();
    return count < 1 ? 1 : count;
  }

  int get _safeBatch => _batch < _batchCount ? _batch : _batchCount - 1;

  List<ZtTrack> get _visible => widget.songs
      .skip(_safeBatch * widget.batchSize)
      .take(widget.batchSize)
      .toList(growable: false);

  @override
  void dispose() {
    _spinTimer?.cancel();
    _swapTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshBatch() async {
    if (_spinning) return;
    setState(() {
      _spinning = true;
      _refreshing = true;
      _swapToken++;
    });
    _spinTimer = Timer(_spinLock, () => setState(() => _spinning = false));

    final refresh = widget.onRefresh;
    if (_batchCount == 1 && refresh != null) {
      try {
        await refresh();
      } catch (_) {
        // 刷新失败时保留当前这一批。
      }
      if (mounted) setState(() => _refreshing = false);
      return;
    }
    _swapTimer = Timer(_swapDelay, () {
      setState(() {
        _batch = (_safeBatch + 1) % _batchCount;
        _refreshing = false;
      });
    });
  }

  Widget _grid(List<Widget> items, int cols) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var start = 0; start < items.length; start += cols) ...<Widget>[
          if (start > 0) const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (var col = 0; col < cols; col++) ...<Widget>[
                if (col > 0) const SizedBox(width: 18),
                Expanded(
                  child: start + col < items.length
                      ? items[start + col]
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }

  List<Widget> _rows(List<ZtTrack> tracks) => <Widget>[
        for (var i = 0; i < tracks.length; i++)
          if (widget.isMobile)
            TrackTile(track: tracks[i])
          else
            ZtDiscoverSongRow(
              // 带批次与序号，换批时整行重建并重播入场。
              key: ValueKey<String>('$_safeBatch-$i-${tracks[i].id}'),
              track: tracks[i],
              index: i,
              onPlay: widget.onPlayTrack,
            ),
      ];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final tracks = _visible;
    final bool skeleton = widget.loading && widget.songs.isEmpty;
    final bool reduced = ZtMotion.reduced(context);
    Duration d(int ms) => reduced ? Duration.zero : Duration(milliseconds: ms);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: ztDiscoverTitleSize(
                    context,
                    isMobile: widget.isMobile,
                  ),
                  height: 1.3,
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
              onTap: tracks.isEmpty ? null : () => widget.onPlayAll(tracks),
            ),
            const SizedBox(width: 8),
            ZtPillButton(
              label: '换一批',
              icon: Icons.refresh_rounded,
              iconTurns: _swapToken.toDouble(),
              onTap: _spinning || skeleton ? null : _refreshBatch,
            ),
          ],
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final cols = !widget.isMobile
                ? 3
                : (width >= 720 ? 3 : (width >= 480 ? 2 : 1));
            return IgnorePointer(
              ignoring: _refreshing,
              child: AnimatedOpacity(
                opacity: _refreshing ? 0 : 1,
                duration: d(220),
                curve: Curves.ease,
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: _refreshing ? 1 : 0),
                  duration: d(300),
                  curve: ZtMotion.outExpo,
                  builder: (context, t, child) => Transform.translate(
                    offset: Offset(0, 8 * t),
                    child: Transform.scale(scale: 1 - 0.01 * t, child: child),
                  ),
                  child: _grid(
                    skeleton
                        ? <Widget>[
                            for (var i = 0; i < 6; i++)
                              _SongSkeleton(
                                key: ValueKey<String>('discover-skeleton-$i'),
                              ),
                          ]
                        : _rows(tracks),
                    cols,
                  ),
                ),
              ),
            );
          },
        ),
        if (widget.footer != null) widget.footer!,
      ],
    );
  }
}

/// `.djr-skeleton`：48px 封面块 + 72% / 44% 两行。
class _SongSkeleton extends StatelessWidget {
  const _SongSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final color = ZtColors.of(context).hover;
    Widget line(double factor, double height) => FractionallySizedBox(
          widthFactor: factor,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        );
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Row(
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(ZtRadii.md),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  line(0.72, 10),
                  const SizedBox(height: 8),
                  line(0.44, 8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
