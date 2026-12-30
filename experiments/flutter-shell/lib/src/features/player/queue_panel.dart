import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 底部弹出播放队列面板，最高占屏幕高度的 70%。
Future<void> showQueuePanel(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.7;
      // heightFactor: 1 让面板高度贴合内容（面板外仍可点遮罩关闭），宽屏下限制最大宽度并居中。
      return Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
          child: const QueuePanel(),
        ),
      );
    },
  );
}

/// 播放队列面板正文：读 [playerProvider]，高亮当前曲目，点行切换播放。
class QueuePanel extends ConsumerWidget {
  const QueuePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final state = ref.watch(playerProvider);
    final queue = state.queue;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return _SheetGlass(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DragHandle(color: c.textTertiary),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '播放队列 (${queue.length})',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: c.text,
                        ),
                      ),
                      if (queue.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          '正在播放 ${state.index + 1}/${queue.length} · ${state.track.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ZtPressable(
                  onTap: () => Navigator.of(context).pop(),
                  semanticLabel: '关闭播放队列',
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  hoverColor: c.hover,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.close_rounded, size: 20, color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: c.divider),
          if (queue.isEmpty)
            _EmptyQueue(colors: c, bottomInset: bottomInset)
          else
            Flexible(
              child: ListView.builder(
                primary: false,
                shrinkWrap: true,
                padding: EdgeInsets.fromLTRB(8, 8, 8, 12 + bottomInset),
                itemCount: queue.length,
                itemBuilder: (context, index) {
                  final track = queue[index];
                  final isCurrent = index == state.index;
                  return _QueueTile(
                    index: index,
                    track: track,
                    isCurrent: isCurrent,
                    playing: state.playing && isCurrent,
                    onTap: () =>
                        ref.read(playerProvider.notifier).playTrack(track),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _QueueTile extends StatelessWidget {
  const _QueueTile({
    required this.index,
    required this.track,
    required this.isCurrent,
    required this.playing,
    required this.onTap,
  });

  final int index;
  final ZtTrack track;
  final bool isCurrent;
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: ZtPressable(
        onTap: onTap,
        semanticLabel: '${track.title}，${track.artist}',
        borderRadius: BorderRadius.circular(ZtRadii.md),
        hoverColor: c.hover,
        child: AnimatedContainer(
          duration: duration,
          curve: ZtMotion.standard,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          decoration: BoxDecoration(
            color: isCurrent ? c.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(ZtRadii.md),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 22,
                child: Text(
                  '${index + 1}',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                    color: isCurrent ? c.accent : c.textTertiary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              CoverArt(
                colors: track.coverColors,
                label: track.coverLabel,
                size: 42,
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
              if (isCurrent) ...[
                Icon(
                  playing ? Icons.graphic_eq_rounded : Icons.pause_rounded,
                  size: 16,
                  color: c.accent,
                ),
                const SizedBox(width: 8),
              ],
              Text(
                track.duration,
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyQueue extends StatelessWidget {
  const _EmptyQueue({required this.colors, required this.bottomInset});

  final ZtColors colors;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 36, 24, 40 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: c.hover, shape: BoxShape.circle),
            child: Icon(Icons.queue_music_rounded, size: 26, color: c.textTertiary),
          ),
          const SizedBox(height: 14),
          Text(
            '队列是空的',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.text),
          ),
          const SizedBox(height: 6),
          Text(
            '从歌曲列表里选一首，开始播放',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// 底部面板的毛玻璃底：只用于内容上方的功能层，圆角顶部。
class _SheetGlass extends StatelessWidget {
  const _SheetGlass({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    const radius = BorderRadius.vertical(top: Radius.circular(ZtRadii.xl));
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surface.withValues(alpha: 0.88),
            borderRadius: radius,
            border: Border.all(color: c.divider),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
