import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../song_menu/song_context_menu.dart';

/// 演示用音质标注：原版从接口字段取，这里按曲目固定，保证渲染稳定。
const _trackQuality = <String, String>{
  't1': 'Hi-Res',
  't2': 'FLAC',
  't3': 'Hi-Res',
  't5': 'FLAC',
  't7': 'FLAC',
  't8': 'Hi-Res',
};

String? ztTrackQuality(ZtTrack track) => _trackQuality[track.id];

/// 音质小标签，对照 DEV `SongRow.svelte` 的 `.song-row-quality`：
/// 两档高宽 16px，Hi-Res 走琥珀色，FLAC 跟随主题强调色。
class ZtQualityTag extends StatelessWidget {
  const ZtQualityTag({super.key, required this.quality});

  final String quality;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final hiRes = quality == 'Hi-Res';
    final tint = hiRes
        ? (Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFFFCD34D)
            : const Color(0xFFB45309))
        : c.accent;
    return Container(
      height: 16,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: hiRes ? 0.14 : 0.12),
        borderRadius: BorderRadius.circular(ZtRadii.xs),
        border: Border.all(color: tint.withValues(alpha: 0.42)),
      ),
      child: Text(
        quality,
        style: TextStyle(
            fontSize: 9, fontWeight: FontWeight.w700, color: tint, height: 1),
      ),
    );
  }
}

/// 资料库「最近播放」行，对照 DEV `SongList variant="rows"` 的桌面两列：
/// 40px 封面，右侧标题 20px + 歌手 16px，内容总高 58px，右内缩 44px 留给操作键。
/// 当前曲目即使暂停也保留 accent 状态位，标题仅在正在播放时转 accent。
class LibraryTrackRow extends ConsumerStatefulWidget {
  const LibraryTrackRow({super.key, required this.track});

  final ZtTrack track;

  @override
  ConsumerState<LibraryTrackRow> createState() => _LibraryTrackRowState();
}

class _LibraryTrackRowState extends ConsumerState<LibraryTrackRow> {
  void _openMenu() => showSongContextMenu(context, track: widget.track);

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final track = widget.track;
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final quality = ztTrackQuality(track);
    final Widget row = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTap: _openMenu,
      child: ZtPressable(
        hoverColor: c.hover,
        semanticLabel:
            '${track.title}，${track.artist}${isCurrent ? (playing ? '，正在播放' : '，当前歌曲已暂停') : ''}',
        pressedScale: 0.99,
        onTap: () => ref.read(playerProvider.notifier).playTrack(track),
        onLongPress: _openMenu,
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.fromLTRB(8, 8, 44, 8),
          decoration: BoxDecoration(color: isCurrent ? c.accentSoft : null),
          child: Row(
            spacing: 10,
            children: [
              CoverArt(
                colors: track.coverColors,
                label: track.coverLabel,
                size: 40,
                radius: ZtRadii.sm,
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 1,
                  children: [
                    Row(spacing: 6, children: [
                      if (isCurrent)
                        Icon(playing ? Icons.graphic_eq : Icons.pause,
                            size: 13, color: c.accent),
                      Flexible(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 20 / 15,
                            fontWeight: FontWeight.w500,
                            color: isCurrent && playing ? c.accent : c.text,
                          ),
                        ),
                      ),
                    ]),
                    Row(children: [
                      if (quality != null) ...[
                        ZtQualityTag(quality: quality),
                        const SizedBox(width: 5),
                      ],
                      Flexible(
                        child: Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 13,
                              height: 18 / 13,
                              color: c.textTertiary),
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Stack(children: [
      row,
      Positioned(
        top: 0,
        bottom: 0,
        right: 4,
        child: Center(
          child: ZtPressable(
            key: ValueKey('library-recent-more-${track.id}'),
            borderRadius: BorderRadius.circular(ZtRadii.sm),
            hoverColor: c.hover,
            semanticLabel: '${track.title} 歌曲操作',
            pressedScale: 0.85,
            onTap: _openMenu,
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Icon(Icons.more_horiz, size: 18, color: c.textTertiary),
            ),
          ),
        ),
      ),
    ]);
  }
}
