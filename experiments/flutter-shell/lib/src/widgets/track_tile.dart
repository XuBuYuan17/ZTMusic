import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'cover_art.dart';

class TrackTile extends ConsumerWidget {
  const TrackTile({super.key, required this.track, this.index});

  final ZtTrack track;
  final int? index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final isCurrent = ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final active = isCurrent && playing;

    return InkWell(
      borderRadius: BorderRadius.circular(ZtRadii.md),
      onTap: () => ref.read(playerProvider.notifier).playTrack(track),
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
                      color: active ? c.accent : c.text,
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
                  playing ? Icons.graphic_eq : Icons.pause,
                  size: 16,
                  color: c.accent,
                ),
              ),
            Text(track.duration, style: TextStyle(fontSize: 12, color: c.textTertiary)),
            const SizedBox(width: 8),
            Icon(Icons.more_horiz, size: 18, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}
