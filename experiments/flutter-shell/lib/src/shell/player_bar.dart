import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/player/player_extras.dart';
import '../features/player/queue_panel.dart';
import '../pages/player_page.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/pressable.dart';

class PlayerBar extends ConsumerWidget {
  const PlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final state = ref.watch(playerProvider);
    final track = state.track;

    return Container(
      height: 84,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.divider)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 窄窗口（如 800 宽）下中间控制区至少需要约 196px，左右两栏按比例收窄。
          final width = constraints.maxWidth;
          final leftWidth = (width * 0.28).clamp(150.0, 300.0).toDouble();
          final rightWidth = (width * 0.15).clamp(76.0, 160.0).toDouble();
          return Row(
            children: [
              SizedBox(
                width: leftWidth,
                child: ZtPressable(
                  borderRadius: BorderRadius.circular(10),
                  semanticLabel: '打开播放页：${track.title}',
                  onTap: () => openPlayerPage(context),
                  child: Row(
                    children: [
                      CoverArt(
                        colors: track.coverColors,
                        label: track.coverLabel,
                        size: 52,
                        radius: ZtRadii.md,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: c.text,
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
                      const SizedBox(width: 6),
                      Icon(
                        track.liked ? Icons.favorite : Icons.favorite_border,
                        size: 18,
                        color: track.liked ? c.accent : c.textTertiary,
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.shuffle, size: 20, color: c.textTertiary),
                        const SizedBox(width: 14),
                        _iconButton(c, Icons.skip_previous_rounded, 28, () {
                          ref.read(playerProvider.notifier).previous();
                        }),
                        const SizedBox(width: 8),
                        ZtPressable(
                          onTap: () => ref.read(playerProvider.notifier).togglePlay(),
                          semanticLabel: state.playing ? '暂停' : '播放',
                          pressedScale: 0.9,
                          child: Container(
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(color: c.text, shape: BoxShape.circle),
                            child: Icon(
                              state.playing ? Icons.pause : Icons.play_arrow,
                              color: c.bg,
                              size: 24,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _iconButton(c, Icons.skip_next_rounded, 28, () {
                          ref.read(playerProvider.notifier).next();
                        }),
                        const SizedBox(width: 14),
                        Icon(Icons.repeat, size: 20, color: c.textTertiary),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Text('1:12', style: TextStyle(fontSize: 11, color: c.textTertiary)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              value: 0.3,
                              minHeight: 3,
                              backgroundColor: c.divider,
                              color: c.accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(track.duration,
                            style: TextStyle(fontSize: 11, color: c.textTertiary)),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: rightWidth,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    ZtPressable(
                      semanticLabel: '播放队列',
                      pressedScale: 0.88,
                      onTap: () => showQueuePanel(context),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.queue_music, size: 20, color: c.textSecondary),
                      ),
                    ),
                    if (rightWidth >= 120) ...[
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 96,
                        child: ZtVolumeSlider(
                          activeColor: c.accent,
                          initialValue: state.volume,
                          onChanged: (v) => ref.read(playerProvider.notifier).setVolume(v),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _iconButton(ZtColors c, IconData icon, double size, VoidCallback onTap) {
    return ZtPressable(
      pressedScale: 0.88,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(icon, size: size, color: c.text),
      ),
    );
  }
}
