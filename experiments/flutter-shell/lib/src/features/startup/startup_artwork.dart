import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/glass_panel.dart';

/// 封面色兜底：`CoverArt` 内部直接用双色渐变，真实数据接入后单色 track 会断言失败。
List<Color> _coverColors(ZtTrack track) {
  if (track.coverColors.length >= 2) return track.coverColors;
  return const [Color(0xFF3A3F5C), Color(0xFF15172A)];
}

/// 启动封面：毛玻璃卡片显示当前（待恢复）曲目，用于冷启动恢复与播放页空闲占位。
///
/// 曲目由调用方传入，通常是 `ref.watch(playerProvider).track`；本组件不持有状态。
class StartupArtwork extends StatelessWidget {
  const StartupArtwork({super.key, required this.track});

  final ZtTrack track;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return GlassPanel(
      blur: 22,
      radius: ZtRadii.xl,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          CoverArt(
            colors: _coverColors(track),
            label: track.coverLabel,
            size: 56,
            radius: ZtRadii.md,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Icon(Icons.history, size: 12, color: c.textTertiary),
                    const SizedBox(width: 4),
                    Text(
                      '正在恢复上次播放',
                      style: TextStyle(
                        fontSize: 11.5,
                        letterSpacing: 0.4,
                        color: c.textTertiary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            track.duration,
            style: TextStyle(fontSize: 11.5, color: c.textTertiary),
          ),
        ],
      ),
    );
  }
}
