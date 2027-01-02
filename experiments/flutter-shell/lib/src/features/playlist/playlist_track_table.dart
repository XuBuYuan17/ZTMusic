import 'package:flutter/gestures.dart' show kSecondaryButton;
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
/// + `gap: 16px`、`height: 58px`、`padding: 0 10px`。序号列（`.col-num`）与加入时间列
/// 在编辑式列表里是 `display: none` 的。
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

/// 骨架行条数，对照 `SongList.svelte` 的 `Array(10)`。
const int _kSkeletonRows = 10;

/// 行内缺失值的占位符，对照 `song-row.ts` 的 `MISSING`。
const String _kMissing = '—';

String _artistLabel(ZtTrack track) {
  final String artist = track.artist.trim();
  return artist.isEmpty ? '未知歌手' : track.artist;
}

String _albumLabel(ZtTrack track) {
  final String album = track.album.trim();
  return album.isEmpty ? _kMissing : track.album;
}

String _durationLabel(ZtTrack track) {
  final String duration = track.duration.trim();
  return duration.isEmpty ? _kMissing : track.duration;
}

/// 歌单曲目表，对照 `components/PlaylistTrackTable.svelte` + `components/SongRow.svelte`
/// 在 `.editorial-track-surface` 下的实际呈现：无表头、无序号，一行一曲
/// （封面 40 + 标题 + 歌手 + 专辑 + 时长 + 竖向三点），当前曲目整行铺 `--accent-bg`
/// 并把标题转成 accent、标题前挂三根均衡器条。
///
/// 与 DEV `SongList.svelte` 对齐的边界：
/// - [skeleton] / [waiting]：详情未到或曲目还在补时渲染 10 行骨架（封面块 + 占位线）；
/// - [emptyText]：空态那一行的文案由页面给（歌单为空 / 只在已加载范围内没有匹配）；
/// - 歌手为空显示「未知歌手」，专辑 / 时长缺失显示「—」；
/// - 右键（桌面）与长按（触摸）都打开歌曲菜单，三点按钮同一入口。
///
/// [mobile] 为 true 时退化成手持端紧凑行（封面 48 + 标题 / 歌手 – 专辑 + 三点），
/// 窄屏判断由页面负责（`shouldUseMobileLayout`）。
class PlaylistTrackTable extends ConsumerWidget {
  const PlaylistTrackTable({
    super.key,
    required this.tracks,
    this.mobile = false,
    this.onTapTrack,
    this.skeleton = false,
    this.waiting = false,
    this.emptyText = '没有匹配的歌曲',
    this.selectedIds = const <String>{},
  });

  /// 曲目；列表顺序即展示顺序。
  final List<ZtTrack> tracks;

  /// 紧凑行模式（窄屏）。
  final bool mobile;

  /// 行点击回调。传了就用回调（页面可接管成多选），否则直接点播这一首。
  final ValueChanged<ZtTrack>? onTapTrack;

  /// 详情还没到：纯骨架表，不可交互。
  final bool skeleton;

  /// 详情到了、曲目还在补：同样渲染骨架行（DEV `SongList` 的 `skeleton || waiting`）。
  final bool waiting;

  /// 空态那一行的文案，对照 DEV `emptyText`（默认 `没有匹配的歌曲`）。
  final String emptyText;

  /// 多选模式下勾中的曲目 id（实验壳的多选工具用，原版没有）。
  final Set<String> selectedIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (skeleton || waiting) {
      return Semantics(
        label: '加载详情歌曲',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _kSkeletonRows; i++)
              mobile
                  ? _SkeletonCompactRow(
                      key: ValueKey<String>('skeleton-compact-$i'),
                    )
                  : _SkeletonDesktopRow(
                      key: ValueKey<String>('skeleton-row-$i'),
                    ),
          ],
        ),
      );
    }

    if (tracks.isEmpty) return _EmptyRow(text: emptyText);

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
                  selected: selectedIds.contains(tracks[i].id),
                )
              : _DesktopRow(
                  key: ValueKey<String>('row-${tracks[i].id}-$i'),
                  track: tracks[i],
                  onTapTrack: onTapTrack,
                  selected: selectedIds.contains(tracks[i].id),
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

/// 桌面的右键菜单入口（对应 DEV 行上的 `oncontextmenu`）。放在 [Listener] 上，
/// 不参与手势竞技场，不会抢走 [ZtPressable] 的左键点击。
Widget _withRowMenu(BuildContext context, ZtTrack track, Widget child) {
  return Listener(
    onPointerDown: (PointerDownEvent event) {
      if ((event.buttons & kSecondaryButton) != 0) {
        showSongContextMenu(context, track: track);
      }
    },
    child: child,
  );
}

class _DesktopRow extends ConsumerWidget {
  const _DesktopRow({
    super.key,
    required this.track,
    this.onTapTrack,
    this.selected = false,
  });

  final ZtTrack track;
  final ValueChanged<ZtTrack>? onTapTrack;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final String artist = _artistLabel(track);
    final String album = _albumLabel(track);

    return _withRowMenu(
      context,
      track,
      ZtPressable(
        borderRadius: BorderRadius.circular(ZtRadii.md),
        hoverColor: c.hover,
        pressedScale: 0.99,
        semanticLabel: '播放 ${track.title}，$artist',
        onTap: () => _playTrack(ref, track, onTapTrack),
        onLongPress: () => showSongContextMenu(context, track: track),
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          height: _kRowHeight,
          padding: const EdgeInsets.symmetric(horizontal: _kRowPaddingX),
          decoration: BoxDecoration(
            color: (isCurrent || selected) ? c.accentSoft : Colors.transparent,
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
                child: _CellText(
                  artist,
                  color: track.artist.trim().isEmpty
                      ? c.textTertiary
                      : c.textSecondary,
                ),
              ),
              const SizedBox(width: _kCellGap),
              Expanded(
                flex: _kAlbumFlex,
                child: _CellText(
                  album,
                  color: track.album.trim().isEmpty
                      ? c.textTertiary
                      : c.textSecondary,
                ),
              ),
              const SizedBox(width: _kCellGap),
              Text(
                _durationLabel(track),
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
      ),
    );
  }
}

class _CompactRow extends ConsumerWidget {
  const _CompactRow({
    super.key,
    required this.track,
    this.onTapTrack,
    this.selected = false,
  });

  final ZtTrack track;
  final ValueChanged<ZtTrack>? onTapTrack;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final String artist = _artistLabel(track);
    final String subtitle =
        track.album.trim().isEmpty ? artist : '$artist – ${track.album}';

    return _withRowMenu(
      context,
      track,
      ZtPressable(
        borderRadius: BorderRadius.circular(ZtRadii.md),
        hoverColor: c.hover,
        pressedScale: 0.985,
        semanticLabel: '播放 ${track.title}，$artist',
        onTap: () => _playTrack(ref, track, onTapTrack),
        onLongPress: () => showSongContextMenu(context, track: track),
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: (isCurrent || selected) ? c.accentSoft : Colors.transparent,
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
                      subtitle,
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

/// 骨架占位线：左对齐、按父宽度的 [widthFactor] 伸缩。
class _SkeletonLine extends StatelessWidget {
  const _SkeletonLine({
    required this.color,
    required this.height,
    this.widthFactor = 0.8,
  });

  final Color color;
  final double height;
  final double widthFactor;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ),
    );
  }
}

/// 桌面骨架行，对照 `SongList.svelte`：封面块 + 标题 / 歌手 / 专辑 / 加入时间 / 时长占位线
/// （加入时间列在编辑式列表里隐藏，这里同样不画）。
class _SkeletonDesktopRow extends StatelessWidget {
  const _SkeletonDesktopRow({super.key});

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      height: _kRowHeight,
      padding: const EdgeInsets.symmetric(horizontal: _kRowPaddingX),
      child: Row(
        children: [
          Container(
            width: _kCoverSize,
            height: _kCoverSize,
            decoration: BoxDecoration(
              color: c.hover,
              borderRadius: BorderRadius.circular(ZtRadii.sm),
            ),
          ),
          const SizedBox(width: _kCellGap),
          Expanded(
            flex: _kTitleFlex,
            child: _SkeletonLine(color: c.hover, height: 13, widthFactor: 0.78),
          ),
          const SizedBox(width: _kCellGap),
          Expanded(
            flex: _kArtistFlex,
            child: _SkeletonLine(color: c.hover, height: 12, widthFactor: 0.66),
          ),
          const SizedBox(width: _kCellGap),
          Expanded(
            flex: _kAlbumFlex,
            child: _SkeletonLine(color: c.hover, height: 12, widthFactor: 0.7),
          ),
          const SizedBox(width: _kCellGap),
          SizedBox(
            width: 30,
            child: _SkeletonLine(color: c.hover, height: 11, widthFactor: 1),
          ),
          const SizedBox(width: _kCellGap),
          const SizedBox(width: _kMoreColumn),
        ],
      ),
    );
  }
}

/// 手持端骨架行：封面块 + 两行占位线（对应 48 / 22 / 18 的紧凑行几何）。
class _SkeletonCompactRow extends StatelessWidget {
  const _SkeletonCompactRow({super.key});

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Container(
            width: _kMobileCoverSize,
            height: _kMobileCoverSize,
            decoration: BoxDecoration(
              color: c.hover,
              borderRadius: BorderRadius.circular(ZtRadii.sm),
            ),
          ),
          const SizedBox(width: _kMobileGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SkeletonLine(color: c.hover, height: 16, widthFactor: 0.72),
                const SizedBox(height: 6),
                _SkeletonLine(color: c.hover, height: 11, widthFactor: 0.46),
              ],
            ),
          ),
          const SizedBox(width: _kMobileGap),
          const SizedBox(width: _kMoreColumn),
        ],
      ),
    );
  }
}

/// 空态对照 `.track-empty-row`：无边框无底色的一行居中文案，文案由页面决定。
class _EmptyRow extends StatelessWidget {
  const _EmptyRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 22),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: c.textSecondary),
      ),
    );
  }
}
