import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/library/library_track_row.dart';
import '../features/song_menu/song_context_menu.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'cover_art.dart';
import 'editorial_hero.dart';
import 'pressable.dart';

/// 编辑式头图下方的曲目行，对照 `EditorialTrackSurface.svelte` 里
/// `.editorial-track-surface .track-table tbody tr` 那套网格：
/// `44px | 1.45fr | 1fr | .85fr | auto | 36px`，序号列与加入时间列隐藏，
/// 专辑列在窄窗口下也隐藏，所以实际是封面 / 曲名 / 歌手 / 时长 / 更多五列。
///
/// 行高 58、左右内缩 10、圆角 `--radius-md`，hover 换 `--bg-hover`，
/// 当前曲目整行铺 `--accent-bg` 且曲名转 accent（`desktop-system.css`）。
class ZtEditorialTrackRow extends ConsumerWidget {
  const ZtEditorialTrackRow({super.key, required this.track, this.onTap});

  final ZtTrack track;

  /// 行点击；不传则直接点播这一首。
  final ValueChanged<ZtTrack>? onTap;

  /// 原版 `.editorial-track-surface .track-table` 的 `border-spacing: 0 2px`。
  static const double gap = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ZtColors c = ZtColors.of(context);
    final bool isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final bool playing = ref.watch(playerProvider.select((s) => s.playing));
    final String? quality = ztTrackQuality(track);

    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.99,
      semanticLabel: '${track.title}，${track.artist}',
      onTap: () {
        final ValueChanged<ZtTrack>? callback = onTap;
        if (callback != null) {
          callback(track);
          return;
        }
        ref.read(playerProvider.notifier).playTrack(track);
      },
      onLongPress: () => showSongContextMenu(context, track: track),
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        height: 58,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: isCurrent ? c.accentSoft : null,
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 44,
              child: Center(
                child: CoverArt(
                  colors: track.coverColors,
                  label: track.coverLabel,
                  size: 40,
                  radius: ZtRadii.sm,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 145,
              child: Row(
                children: <Widget>[
                  if (isCurrent) ...<Widget>[
                    // 原版 `.playing-bars`：当前曲目占一个 13px 的状态位。
                    Icon(
                      playing ? Icons.graphic_eq : Icons.pause,
                      size: 13,
                      color: c.accent,
                    ),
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
            const SizedBox(width: 16),
            Expanded(
              flex: 100,
              child: Row(
                children: <Widget>[
                  if (quality != null) ...<Widget>[
                    ZtQualityTag(quality: quality),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 85,
              child: Text(
                track.duration,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 12,
                  color: c.textTertiary,
                ),
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: 32,
              child: Center(
                child: ZtPressable(
                  borderRadius: BorderRadius.circular(ZtRadii.sm),
                  hoverColor: c.hover,
                  pressedScale: 0.85,
                  semanticLabel: '歌曲操作',
                  onTap: () => showSongContextMenu(context, track: track),
                  // 原版的 more 图标是横向三点再 rotate(90deg)，这里照搬。
                  child: Transform.rotate(
                    angle: math.pi / 2,
                    child: Icon(Icons.more_horiz, size: 20, color: c.textSecondary),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 编辑式曲目列表：行间距 2px，横向按 `ZtEditorialHero.pageGutter` 内缩，
/// 与头图文字左缘对齐（合起来即原版 `.editorial-page .editorial-tracks { padding: 4px 44px 0 }`）。
class ZtEditorialTrackList extends StatelessWidget {
  const ZtEditorialTrackList({
    super.key,
    required this.tracks,
    this.onTapTrack,
  });

  final List<ZtTrack> tracks;
  final ValueChanged<ZtTrack>? onTapTrack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ZtEditorialHero.pageGutter,
        4,
        ZtEditorialHero.pageGutter,
        0,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var i = 0; i < tracks.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: ZtEditorialTrackRow.gap),
              child: ZtEditorialTrackRow(
                // 同一首歌可能在列表里出现两次，用 id + 下标做 key。
                key: ValueKey<String>('${tracks[i].id}-$i'),
                track: tracks[i],
                onTap: onTapTrack,
              ),
            ),
        ],
      ),
    );
  }
}
