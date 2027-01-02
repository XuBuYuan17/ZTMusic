import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/song_menu/song_context_menu.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'cover_art.dart';
import 'pressable.dart';

class TrackTile extends ConsumerWidget {
  const TrackTile({super.key, required this.track, this.index});

  final ZtTrack track;
  final int? index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final active = isCurrent && playing;

    return SongMenuRegion(
      track: track,
      child: ZtPressable(
        borderRadius: BorderRadius.circular(ZtRadii.md),
        hoverColor: c.hover,
        semanticLabel: '${track.title}，${track.artist}',
        onTap: () => ref.read(playerProvider.notifier).playTrack(track),
        onLongPress: () => showSongContextMenu(context, track: track),
        pressedScale: 0.985,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: [
              if (index != null)
                SizedBox(
                  width: 26,
                  child: Text(
                    '${index! + 1}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: active ? c.accent : c.textTertiary,
                    ),
                  ),
                ),
              CoverArt(
                colors: track.coverColors,
                label: track.coverLabel,
                size: 44,
                radius: ZtRadii.sm,
              ),
              const SizedBox(width: 12),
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
              if (active)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(Icons.graphic_eq, size: 16, color: c.accent),
                ),
              Text(track.duration,
                  style: TextStyle(fontSize: 12, color: c.textTertiary)),
              const SizedBox(width: 4),
              Builder(
                builder: (buttonContext) => ZtPressable(
                  semanticLabel: '歌曲操作',
                  pressedScale: 0.85,
                  onTap: () => showSongContextMenu(buttonContext, track: track),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child:
                        Icon(Icons.more_horiz, size: 18, color: c.textTertiary),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
