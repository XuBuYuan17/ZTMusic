import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 小预览卡（对照 Tauri 版 `PreviewCard.svelte`）：渐变封面 + 标题 + 副标题 +
/// 可选角标，用于歌曲 / 歌单 / 用户的横滑或网格预览。宽度即 [size]。
class PreviewCard extends StatelessWidget {
  const PreviewCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.colors = const [Color(0xFF7C6CF0), Color(0xFF2E3A8C)],
    this.label = '',
    this.size = 140,
    this.onTap,
    this.badge,
  });

  final String title;
  final String subtitle;
  final List<Color> colors;
  final String label;
  final double size;
  final VoidCallback? onTap;

  /// 封面左上角标文案（如「新碟」）；null 或空串时不显示。
  final String? badge;

  String get _coverLabel {
    if (label.isNotEmpty) return label;
    // 按 rune 取首个码点，避免把 emoji 代理对截成半个字符
    if (title.isNotEmpty) return String.fromCharCode(title.runes.first);
    return '♪';
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: '打开 $title',
      borderRadius: BorderRadius.circular(ZtRadii.md),
      child: SizedBox(
        width: size,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                CoverArt(
                  colors: colors,
                  label: _coverLabel,
                  size: size,
                  radius: ZtRadii.md,
                ),
                if (badge != null && badge!.isNotEmpty)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        badge!,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
