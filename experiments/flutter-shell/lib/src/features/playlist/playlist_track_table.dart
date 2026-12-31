import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../song_menu/song_context_menu.dart';

/// 桌面行的列几何，对照 `EditorialTrackSurface.svelte`：
/// `grid-template-columns: 44px minmax(0,1.45fr) minmax(0,1fr) minmax(0,.85fr) auto 36px`
/// + `gap: 16px`、`height: 58px`、`padding: 0 10px`。序号列（`.col-num`）在编辑式列表里是隐藏的。
const double _kCoverColumn = 44;
const double _kCoverSize = 40;
const double _kMoreColumn = 36;
const double _kCellGap = 16;
const double _kRowHeight = 58;
const double _kRowPaddingX = 10;
const int _kTitleFlex = 145;
const int _kArtistFlex = 100;
const int _kAlbumFlex = 85;

/// 手持端紧凑行列几何，对照 `EditorialTrackSurface.svelte` 的 mobile-runtime 段：
/// `48px minmax(0,1fr) 36px` + 两行 `22px / 18px`，专辑与时长列隐藏。
const double _kMobileCoverSize = 48;
const double _kMobileGap = 12;

/// 歌单曲目表，对照 `components/PlaylistTrackTable.svelte` + `components/SongRow.svelte`
/// 在 `.editorial-track-surface` 下的实际呈现：无表头、无序号，一行一曲
/// （封面 40 + 标题 + 歌手 + 专辑 + 时长 + 竖向三点），当前曲目整行铺 `--accent-bg`
/// 并把标题转成 accent、标题前挂三根均衡器条。
///
/// [mobile] 为 true 时退化成手持端紧凑行（封面 48 + 标题 / 歌手 – 专辑 + 三点），
/// 窄屏判断由页面负责（`shouldUseMobileLayout`）。
class PlaylistTrackTable extends ConsumerWidget {
  const PlaylistTrackTable({
    super.key,
    required this.tracks,
    this.mobile = false,
    this.onTapTrack,
  });

  /// 曲目；列表顺序即展示顺序。
  final List<ZtTrack> tracks;

  /// 紧凑行模式（窄屏）。
  final bool mobile;

  /// 行点击回调。传了就用回调（页面可接管成「播放整张歌单」），否则直接点播这一首。
  final ValueChanged<ZtTrack>? onTapTrack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (tracks.isEmpty) return const _EmptyState();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < tracks.length; i++)
          mobile
              ? _CompactRow(
                  // 同一首歌可能被加进歌单两次，光用 id 做 key 会冲突。
                  key: ValueKey<String>('compact-${tracks[i].id}-$i'),
                  track: tracks[i],
                  onTapTrack: onTapTrack,
                )
              : _DesktopRow(
                  key: ValueKey<String>('row-${tracks[i].id}-$i'),
                  track: tracks[i],
                  onTapTrack: onTapTrack,
                ),
      ],
    );
  }
}

/// 行点击：优先交给页面，没接就按 mock 播放器直接切曲。
void _playTrack(
  WidgetRef ref,
  ZtTrack track,
  ValueChanged<ZtTrack>? onTapTrack,
) {
  final callback = onTapTrack;
  if (callback != null) {
    callback(track);
    return;
  }
  ref.read(playerProvider.notifier).playTrack(track);
}

class _DesktopRow extends ConsumerWidget {
  const _DesktopRow({
    super.key,
    required this.track,
    this.onTapTrack,
  });

  final ZtTrack track;
  final ValueChanged<ZtTrack>? onTapTrack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));

    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.99,
      semanticLabel: '播放 ${track.title}，${track.artist}',
      onTap: () => _playTrack(ref, track, onTapTrack),
      onLongPress: () => showSongContextMenu(context, track: track),
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        height: _kRowHeight,
        padding: const EdgeInsets.symmetric(horizontal: _kRowPaddingX),
        decoration: BoxDecoration(
          color: isCurrent ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        child: Row(
          children: [
            SizedBox(
              width: _kCoverColumn,
              child: CoverArt(
                colors: track.coverColors,
                label: track.coverLabel,
                size: _kCoverSize,
                radius: ZtRadii.sm,
              ),
            ),
            const SizedBox(width: _kCellGap),
            Expanded(
              flex: _kTitleFlex,
              child: Row(
                children: [
                  if (isCurrent) ...[
                    _PlayingBars(color: c.accent),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: isCurrent ? c.accent : c.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: _kCellGap),
            Expanded(
              flex: _kArtistFlex,
              child: _CellText(track.artist, color: c.textSecondary),
            ),
            const SizedBox(width: _kCellGap),
            Expanded(
              flex: _kAlbumFlex,
              child: _CellText(track.album, color: c.textSecondary),
            ),
            const SizedBox(width: _kCellGap),
            Text(
              track.duration,
              maxLines: 1,
              style: TextStyle(fontSize: 12, color: c.textTertiary),
            ),
            const SizedBox(width: _kCellGap),
            SizedBox(
              width: _kMoreColumn,
              child: Align(
                alignment: Alignment.center,
                child: _MoreButton(track: track, colors: c),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactRow extends ConsumerWidget {
  const _CompactRow({super.key, required this.track, this.onTapTrack});

  final ZtTrack track;
  final ValueChanged<ZtTrack>? onTapTrack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));

    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.985,
      semanticLabel: '播放 ${track.title}，${track.artist}',
      onTap: () => _playTrack(ref, track, onTapTrack),
      onLongPress: () => showSongContextMenu(context, track: track),
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isCurrent ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            CoverArt(
              colors: track.coverColors,
              label: track.coverLabel,
              size: _kMobileCoverSize,
              radius: ZtRadii.sm,
            ),
            const SizedBox(width: _kMobileGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isCurrent) ...[
                        _PlayingBars(color: c.accent),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            height: 22 / 16,
                            color: isCurrent ? c.accent : c.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    track.album.isEmpty
                        ? track.artist
                        : '${track.artist} – ${track.album}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 18 / 12,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: _kMobileGap),
            SizedBox(
              width: _kMoreColumn,
              child: Align(
                alignment: Alignment.centerRight,
                child: _MoreButton(track: track, colors: c),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CellText extends StatelessWidget {
  const _CellText(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 13, color: color),
    );
  }
}

/// 当前曲目标题前的均衡器条，对照 `SongRow.svelte` 的 `.playing-bars`：
/// 13×13、三根 3px 宽（9 / 13 / 6 高）、间距 2、accent 色。
class _PlayingBars extends StatelessWidget {
  const _PlayingBars({required this.color});

  final Color color;

  static const List<double> _heights = <double>[9, 13, 6];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 13,
      height: 13,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < _heights.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            Container(
              width: 3,
              height: _heights[i],
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.track, required this.colors});

  final ZtTrack track;
  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.85,
      semanticLabel: '更多操作：${track.title}',
      onTap: () => showSongContextMenu(context, track: track),
      child: SizedBox(
        width: 32,
        height: 32,
        child: Icon(Icons.more_vert, size: 20, color: c.textSecondary),
      ),
    );
  }
}

/// 空态对照 `.track-empty-row`：无边框无底色的一行居中文案。
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      alignment: Alignment.center,
      child: Text(
        '还没有歌曲',
        style: TextStyle(fontSize: 13, color: c.textSecondary),
      ),
    );
  }
}
