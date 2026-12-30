import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 本地曲目行（对照 `components/local-music/LocalTrackRow.svelte`）。
/// 结构与 `widgets/track_tile.dart` 一致，区别是把「文件来源」显性化：
/// 封面右下角叠一枚本机目录角标，标题后跟「本机」标签，副标题合并歌手与专辑。
class LocalTrackRow extends ConsumerWidget {
  const LocalTrackRow({super.key, required this.track});

  final ZtTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final active = isCurrent && playing;

    return ZtPressable(
      onTap: () => ref.read(playerProvider.notifier).playTrack(track),
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.985,
      semanticLabel: '播放 ${track.title}，${track.artist}',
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
            Stack(
              clipBehavior: Clip.none,
              children: [
                CoverArt(
                  colors: track.coverColors,
                  label: track.coverLabel,
                  size: 46,
                  radius: ZtRadii.sm,
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: c.elevated,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.divider),
                    ),
                    child: Icon(
                      Icons.folder_open,
                      size: 10,
                      color: isCurrent ? c.accent : c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: isCurrent ? c.accent : c.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _sourceBadge(c),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${track.artist} · ${track.album}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (active)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(Icons.graphic_eq, size: 16, color: c.accent),
              ),
            Text(
              track.duration,
              style: TextStyle(fontSize: 12, color: c.textTertiary),
            ),
            const SizedBox(width: 10),
            Icon(Icons.more_horiz, size: 18, color: c.textTertiary),
          ],
        ),
      ),
    );
  }

  Widget _sourceBadge(ZtColors c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: c.active,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '本机',
        style: TextStyle(
          fontSize: 10,
          height: 1.2,
          fontWeight: FontWeight.w700,
          color: c.textSecondary,
        ),
      ),
    );
  }
}
