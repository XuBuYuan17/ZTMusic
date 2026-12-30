import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 封面预览，对应原仓库 `src/lib/components/CoverPreview.svelte`。
/// 前端阶段没有网络封面，用 `CoverArt` 的双色渐变放大代替 `<img>`；
/// 原组件的「加载失败」空态在这里保留为等价的占位分支（`track.coverColors` 为空时）。

/// 弹出大号封面预览。点击遮罩或关闭按钮退出；`barrierColor` 与原实现的 `rgb(0 0 0 / .6)` 对齐。
Future<void> showCoverPreview(BuildContext context, {required ZtTrack track}) {
  final Size size = MediaQuery.sizeOf(context);
  // 预留标题行、曲目信息与关闭按钮的高度，避免小屏或横屏时对话框纵向溢出。
  double coverSize = size.longestSide < 480 ? size.width - 88 : 400;
  final double heightBudget = size.height - 250;
  if (coverSize > heightBudget) coverSize = heightBudget;
  coverSize = coverSize.clamp(140.0, 400.0).toDouble();

  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (dialogContext) => _CoverPreviewDialog(track: track, coverSize: coverSize),
  );
}

class _CoverPreviewDialog extends StatelessWidget {
  const _CoverPreviewDialog({required this.track, required this.coverSize});

  final ZtTrack track;
  final double coverSize;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Dialog(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        side: BorderSide(color: c.divider),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${track.title}的封面',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: c.text,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ZtPressable(
                    onTap: () => Navigator.of(context).pop(),
                    pressedScale: 0.94,
                    semanticLabel: '关闭封面预览',
                    borderRadius: BorderRadius.circular(22),
                    child: Padding(
                      padding: const EdgeInsets.all(9),
                      child: Icon(Icons.close_rounded, size: 22, color: c.text),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Center(
                child: track.coverColors.length < 2
                    ? _CoverFallback(size: coverSize, label: track.coverLabel)
                    : CoverArt(
                        colors: track.coverColors,
                        label: track.coverLabel,
                        size: coverSize,
                        radius: ZtRadii.md,
                      ),
              ),
              const SizedBox(height: 14),
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${track.artist} · ${track.album}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.queue_music, size: 15, color: c.textTertiary),
                  const SizedBox(width: 6),
                  Text(
                    '时长 ${track.duration}',
                    style: TextStyle(fontSize: 12, color: c.textTertiary),
                  ),
                  const Spacer(),
                  Text(
                    '本地渐变占位 · 无网络封面',
                    style: TextStyle(fontSize: 12, color: c.textTertiary),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: ZtPressable(
                  onTap: () => Navigator.of(context).pop(),
                  pressedScale: 0.97,
                  semanticLabel: '关闭',
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                    decoration: BoxDecoration(
                      color: c.elevated,
                      borderRadius: BorderRadius.circular(ZtRadii.md),
                      border: Border.all(color: c.divider),
                    ),
                    child: Text(
                      '关闭',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.text,
                      ),
                    ),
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

class _CoverFallback extends StatelessWidget {
  const _CoverFallback({required this.size, required this.label});

  final double size;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.music_note_outlined, size: 44, color: c.textTertiary),
          const SizedBox(height: 12),
          Text(
            label.isEmpty ? '封面暂时无法加载' : '「$label」封面暂时无法加载',
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// 可单独嵌入的大封面卡片：点击同样打开 [showCoverPreview]。
/// 宽度由父级决定，封面取方形（`AspectRatio` 1:1），适合歌曲信息、分享预览等场景。
class CoverPreviewCard extends StatelessWidget {
  const CoverPreviewCard({super.key, required this.track});

  final ZtTrack track;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: () => showCoverPreview(context, track: track),
      pressedScale: 0.985,
      semanticLabel: '预览 ${track.title} 的封面',
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(ZtRadii.lg),
          border: Border.all(color: c.divider),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final double available =
                    constraints.maxWidth.isFinite ? constraints.maxWidth : 240.0;
                final double side = available.clamp(120.0, 420.0).toDouble();
                return SizedBox(
                  width: side,
                  height: side,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(ZtRadii.md),
                    child: track.coverColors.length < 2
                        ? _CoverFallback(size: side, label: track.coverLabel)
                        : CoverArt(
                            colors: track.coverColors,
                            label: track.coverLabel,
                            size: side,
                            radius: ZtRadii.md,
                          ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text),
            ),
            const SizedBox(height: 2),
            Text(
              '${track.artist} · ${track.album}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(Icons.history, size: 14, color: c.textTertiary),
                const SizedBox(width: 5),
                Text(
                  '点击放大查看',
                  style: TextStyle(fontSize: 12, color: c.textTertiary),
                ),
                const Spacer(),
                Text(
                  track.duration,
                  style: TextStyle(fontSize: 12, color: c.textTertiary),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

