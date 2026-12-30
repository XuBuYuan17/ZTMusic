import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../song_menu/song_context_menu.dart';

/// 列宽对应 Tauri 版 `PlaylistTrackTable.svelte` 的 `col-*`：序号、时长、更多是固定列，
/// 标题 / 歌手 / 专辑按 5:3:3 分剩余宽度。表头与数据行共用同一份几何，不会错位。
const double _kNumWidth = 44;
const double _kDurationWidth = 64;
const double _kMoreWidth = 40;
const double _kCellGap = 12;
const int _kTitleFlex = 5;
const int _kArtistFlex = 3;
const int _kAlbumFlex = 3;

/// 歌单曲目表（桌面端形态），对照 `components/PlaylistTrackTable.svelte` +
/// `components/SongRow.svelte`：表头 + 一行一曲，行可点播放、可长按或点「更多」开菜单，
/// 当前曲目整行铺 accentSoft 底色、标题转 accent、序号位换成播放状态图标。
///
/// [mobile] 为 true 时去掉表头，退化成封面 + 标题/歌手 + 时长 + 更多的紧凑行，
/// 与手持端列表一致；窄屏判断由页面负责（`shouldUseMobileLayout`）。
class PlaylistTrackTable extends ConsumerWidget {
  const PlaylistTrackTable({
    super.key,
    required this.tracks,
    this.mobile = false,
    this.onTapTrack,
  });

  /// 曲目；列表顺序即展示顺序，序号取下标。
  final List<ZtTrack> tracks;

  /// 紧凑行模式（窄屏）。
  final bool mobile;

  /// 行点击回调。传了就用回调（页面可接管成「播放整张歌单」），否则直接点播这一首。
  final ValueChanged<ZtTrack>? onTapTrack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (tracks.isEmpty) return const _EmptyState();

    if (mobile) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tracks.length; i++)
            _CompactRow(
              // 同一首歌可能被加进歌单两次，光用 id 做 key 会冲突。
              key: ValueKey<String>('compact-${tracks[i].id}-$i'),
              track: tracks[i],
              onTapTrack: onTapTrack,
            ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _TableHeader(),
        for (var i = 0; i < tracks.length; i++)
          _DesktopRow(
            key: ValueKey<String>('row-${tracks[i].id}-$i'),
            track: tracks[i],
            index: i,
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

/// 六个槽位的共享列几何。
class _TrackColumns extends StatelessWidget {
  const _TrackColumns({
    required this.leading,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.trailing,
  });

  final Widget leading;
  final Widget title;
  final Widget artist;
  final Widget album;
  final Widget duration;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: _kNumWidth,
          child: Align(alignment: Alignment.center, child: leading),
        ),
        Expanded(flex: _kTitleFlex, child: title),
        Expanded(
          flex: _kArtistFlex,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _kCellGap),
            child: artist,
          ),
        ),
        Expanded(
          flex: _kAlbumFlex,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _kCellGap),
            child: album,
          ),
        ),
        SizedBox(
          width: _kDurationWidth,
          child: Align(alignment: Alignment.centerRight, child: duration),
        ),
        SizedBox(
          width: _kMoreWidth,
          child: Align(alignment: Alignment.center, child: trailing),
        ),
      ],
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader();

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final label = TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.4,
      color: c.textTertiary,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TrackColumns(
            leading: Text('#', style: label),
            title: Text('标题', style: label),
            artist: Text('歌手', style: label),
            album: Text('专辑', style: label),
            duration: Text('时长', style: label),
            trailing: const SizedBox.shrink(),
          ),
          const SizedBox(height: 6),
          Divider(height: 1, thickness: 1, color: c.divider),
        ],
      ),
    );
  }
}

class _DesktopRow extends ConsumerWidget {
  const _DesktopRow({
    super.key,
    required this.track,
    required this.index,
    this.onTapTrack,
  });

  final ZtTrack track;
  final int index;
  final ValueChanged<ZtTrack>? onTapTrack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final active = isCurrent && playing;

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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: isCurrent ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        child: _TrackColumns(
          leading: isCurrent
              ? Icon(
                  active ? Icons.graphic_eq : Icons.pause,
                  size: 15,
                  color: c.accent,
                )
              : Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: c.textTertiary,
                  ),
                ),
          title: Row(
            children: [
              CoverArt(
                colors: track.coverColors,
                label: track.coverLabel,
                size: 34,
                radius: ZtRadii.sm,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isCurrent ? c.accent : c.text,
                  ),
                ),
              ),
            ],
          ),
          artist: Text(
            track.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
          album: Text(
            track.album,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
          duration: Text(
            track.duration,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: c.textTertiary),
          ),
          trailing: _MoreButton(track: track, colors: c),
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
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final active = isCurrent && playing;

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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: isCurrent ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        child: Row(
          children: [
            CoverArt(
              colors: track.coverColors,
              label: track.coverLabel,
              size: 38,
              radius: ZtRadii.sm,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: isCurrent ? c.accent : c.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            if (isCurrent)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(
                  active ? Icons.graphic_eq : Icons.pause,
                  size: 15,
                  color: c.accent,
                ),
              ),
            Text(
              track.duration,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.textTertiary),
            ),
            const SizedBox(width: 2),
            _MoreButton(track: track, colors: c),
          ],
        ),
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
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      hoverColor: c.hover,
      pressedScale: 0.85,
      semanticLabel: '歌曲操作',
      onTap: () => showSongContextMenu(context, track: track),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(Icons.more_horiz, size: 18, color: c.textTertiary),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 28),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
      ),
      child: Text(
        '还没有歌曲',
        style: TextStyle(fontSize: 13, color: c.textSecondary),
      ),
    );
  }
}
