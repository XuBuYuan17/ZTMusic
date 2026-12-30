import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../../widgets/section_header.dart';

/// 无预览曲目时的头像渐变兜底色。
const _fallbackAvatarColors = <Color>[Color(0xFF7C6CF0), Color(0xFF2E3A8C)];

/// 单行社交动态条目（对照 Tauri 版 `SocialPreview.svelte`）：
/// 头像渐变圆 + 「xxx 正在听」标题 + 副标题 + 附带曲目小封面 + 播放钮。
/// 播放保持回调化（[onPlay]），本组件不直接依赖 provider，便于嵌入任意页面。
class SocialPreview extends StatelessWidget {
  const SocialPreview({
    super.key,
    required this.title,
    required this.subtitle,
    this.tracks = const <ZtTrack>[],
    this.onTap,
    this.onPlay,
  });

  final String title;
  final String subtitle;
  final List<ZtTrack> tracks;
  final VoidCallback? onTap;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final previewTracks = tracks.take(3).toList();
    final firstTrack = previewTracks.isNotEmpty ? previewTracks.first : null;
    final avatarColors =
        firstTrack != null ? firstTrack.coverColors : _fallbackAvatarColors;
    // 按 rune 取首个码点，避免把 emoji 代理对截成半个字符
    final avatarLabel =
        title.isNotEmpty ? String.fromCharCode(title.runes.first) : '友';
    final showBottom = previewTracks.isNotEmpty || onPlay != null;

    return ZtPressable(
      onTap: onTap,
      semanticLabel: title,
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(ZtRadii.lg),
          border: Border.all(color: c.divider),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CoverArt(
                  colors: avatarColors,
                  label: avatarLabel,
                  size: 40,
                  radius: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
              ],
            ),
            if (showBottom) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  for (var i = 0; i < previewTracks.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    CoverArt(
                      colors: previewTracks[i].coverColors,
                      label: previewTracks[i].coverLabel,
                      size: 44,
                      radius: ZtRadii.sm,
                    ),
                  ],
                  const Spacer(),
                  if (onPlay != null)
                    ZtPressable(
                      onTap: onPlay,
                      semanticLabel: firstTrack == null
                          ? '播放'
                          : '播放 ${firstTrack.title}',
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 19,
                          color: c.accent,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SocialDemoItem {
  const _SocialDemoItem({
    required this.name,
    required this.action,
    required this.subtitle,
    required this.tracks,
  });

  final String name;
  final String action;
  final String subtitle;
  final List<ZtTrack> tracks;
}

final _demoItems = <_SocialDemoItem>[
  _SocialDemoItem(
    name: '阿蕙',
    action: '正在听',
    subtitle: '夜航 · 林间信',
    tracks: [ztTracks[0]],
  ),
  _SocialDemoItem(
    name: '岑野',
    action: '的粉丝也在听',
    subtitle: '风的形状 · 今天已播 3 次',
    tracks: [ztTracks[1]],
  ),
  _SocialDemoItem(
    name: 'Kira',
    action: '刚收藏了',
    subtitle: '和你共同喜欢 12 首歌',
    tracks: [ztTracks[2]],
  ),
  _SocialDemoItem(
    name: '白屿',
    action: '正在听',
    subtitle: '歌单「雾中来信」循环中',
    tracks: [ztTracks[4], ztTracks[3]],
  ),
  _SocialDemoItem(
    name: '小满',
    action: '和你共同喜欢',
    subtitle: '星星落进咖啡里 等 3 首',
    tracks: [ztTracks[7], ztTracks[5], ztTracks[6]],
  ),
];

void _showDemoTip(BuildContext context, String text) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(milliseconds: 1600)),
  );
}

/// 社交预览分区（对照 `SocialPreviewSection.svelte` 的分区语义）：
/// 「好友在听」横滑一排 [SocialPreview]，演示数据引用 [ztTracks] 前几条。
/// 播放走 [playerProvider]，其它点击 SnackBar 占位。
class SocialPreviewSection extends ConsumerWidget {
  const SocialPreviewSection({super.key, this.title = '好友在听'});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth = constraints.maxWidth >= 960
                ? 300.0
                : constraints.maxWidth >= 600
                    ? 280.0
                    : 252.0;
            final scaler = MediaQuery.textScalerOf(context);
            final textHeight =
                scaler.scale(14) * 1.45 + 2 + scaler.scale(12) * 1.45;
            final topHeight = textHeight > 40 ? textHeight : 40.0;
            // 预留几像素给字体行高差异（测试字体比系统字体略高）。
            final cardHeight = 14 * 2 + topHeight + 12 + 44 + 6;
            return SizedBox(
              height: cardHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.zero,
                itemCount: _demoItems.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final item = _demoItems[index];
                  return SizedBox(
                    width: cardWidth,
                    child: SocialPreview(
                      title: '${item.name} ${item.action}',
                      subtitle: item.subtitle,
                      tracks: item.tracks,
                      onTap: () => _showDemoTip(
                          context, '打开 ${item.name} 的主页（演示）'),
                      onPlay: () => ref
                          .read(playerProvider.notifier)
                          .playTrack(item.tracks.first),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }
}
