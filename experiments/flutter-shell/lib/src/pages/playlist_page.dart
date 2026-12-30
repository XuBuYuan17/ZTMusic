import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/track_tile.dart';

class PlaylistPage extends ConsumerWidget {
  const PlaylistPage({
    super.key,
    required this.playlist,
    this.isMobile = false,
    this.onBack,
  });

  final ZtPlaylist playlist;
  final bool isMobile;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final pad = isMobile ? 16.0 : 8.0;
    final coverSize = isMobile ? 96.0 : 132.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (onBack != null)
              Padding(
                padding: const EdgeInsets.only(right: 4, top: 2),
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: onBack,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.arrow_back, size: 22, color: c.text),
                  ),
                ),
              ),
            CoverArt(
              colors: playlist.coverColors,
              label: playlist.coverLabel,
              size: coverSize,
              radius: ZtRadii.poster,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    playlist.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: isMobile ? 20 : 24, fontWeight: FontWeight.w800, color: c.text),
                  ),
                  const SizedBox(height: 4),
                  Text(playlist.subtitle, style: TextStyle(fontSize: 12, color: c.textSecondary)),
                  const SizedBox(height: 2),
                  Text('${playlist.trackCount} 首歌曲',
                      style: TextStyle(fontSize: 12, color: c.textTertiary)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: c.accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          minimumSize: const Size(0, 36),
                        ),
                        onPressed: playlist.tracks.isEmpty
                            ? null
                            : () => ref.read(playerProvider.notifier).playTrack(playlist.tracks.first),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('播放全部', style: TextStyle(fontSize: 13)),
                      ),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          minimumSize: const Size(0, 36),
                        ),
                        onPressed: () {},
                        child: const Text('收藏', style: TextStyle(fontSize: 13)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < playlist.tracks.length; i++)
          TrackTile(track: playlist.tracks[i], index: i),
      ],
    );
  }
}
