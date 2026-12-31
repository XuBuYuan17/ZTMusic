import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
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

/// 音质小标签，对照原版 `.library-quality`（LibraryBento.svelte）。
class ZtQualityTag extends StatelessWidget {
  const ZtQualityTag({super.key, required this.quality});

  final String quality;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final Color tint;
    final Color border;
    if (quality == 'Hi-Res') {
      tint = dark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);
      border = const Color(0x4DF59E0B);
    } else if (quality == 'FLAC') {
      tint = dark ? const Color(0xFF6EE7B7) : const Color(0xFF047857);
      border = const Color(0x4034D399);
    } else {
      tint = c.textSecondary;
      border = c.divider;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border),
      ),
      child: Text(
        quality,
        style: TextStyle(fontSize: 9, fontWeight: FontWeight.w700, color: tint, height: 1.5),
      ),
    );
  }
}

/// 资料库「最近播放」行，对照原版 `SongList variant="rows"` 的桌面行式形态：
/// 40px 封面 + 标题（15px）+ 歌手行（音质标签 + 歌手），时长列在 rows 形态下隐藏。
class LibraryTrackRow extends ConsumerWidget {
  const LibraryTrackRow({super.key, required this.track});

  final ZtTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final isCurrent = ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final quality = ztTrackQuality(track);

    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      hoverColor: c.hover,
      semanticLabel: '${track.title}，${track.artist}',
      pressedScale: 0.99,
      onTap: () => ref.read(playerProvider.notifier).playTrack(track),
      onLongPress: () => showSongContextMenu(context, track: track),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
        child: Row(
          children: [
            CoverArt(
              colors: track.coverColors,
              label: track.coverLabel,
              size: 40,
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
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: isCurrent && playing ? c.accent : c.text,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Row(
                    children: [
                      if (quality != null) ...[
                        ZtQualityTag(quality: quality),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: c.textTertiary),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (isCurrent && playing)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(Icons.graphic_eq, size: 15, color: c.accent),
              ),
            ZtPressable(
              semanticLabel: '歌曲操作',
              pressedScale: 0.85,
              onTap: () => showSongContextMenu(context, track: track),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.more_horiz, size: 18, color: c.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
