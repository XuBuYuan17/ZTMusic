import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/like_providers.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../song_menu/song_context_menu.dart';
import 'eq_wave.dart';

/// 发现页桌面曲目行，对照 `origin/DEV:src/lib/components/DiscoverSongRow.svelte`：
/// 48px 封面（悬停/播放中盖一层遮罩）、曲名与歌手、右侧时长；悬停或键盘聚焦时
/// 时长让位给红心与更多，已喜欢的曲目平时也显示红心。
class ZtDiscoverSongRow extends ConsumerStatefulWidget {
  const ZtDiscoverSongRow({
    super.key,
    required this.track,
    required this.onPlay,
    this.index = 0,
  });

  final ZtTrack track;
  final ValueChanged<ZtTrack> onPlay;

  /// 批次内序号，决定入场错峰（每行 24ms，最多 5 档）。
  final int index;

  @override
  ConsumerState<ZtDiscoverSongRow> createState() => _ZtDiscoverSongRowState();
}

class _ZtDiscoverSongRowState extends ConsumerState<ZtDiscoverSongRow> {
  static const Duration _maskDuration = Duration(milliseconds: 160);
  static const Duration _actionDuration = Duration(milliseconds: 150);

  bool _hovered = false;
  bool _focusWithin = false;
  bool _focusRing = false;

  Future<void> _toggleLike() async {
    final result = await ref.read(likeProvider.notifier).toggle(widget.track);
    if (!mounted || result.ok || result.error == null) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(result.error!),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Widget _entrance(Widget child) {
    if (ZtMotion.reduced(context)) return child;
    final int delay = widget.index.clamp(0, 5) * 24;
    final int total = 340 + delay;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay / total, 1, curve: ZtMotion.outExpo),
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child:
            Transform.translate(offset: Offset(0, 6 * (1 - t)), child: child),
      ),
      child: child,
    );
  }

  Widget _thumb(bool showMask, bool playing) {
    final track = widget.track;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x2E000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            CoverArt(
              colors: track.coverColors,
              label: track.coverLabel,
              size: 48,
              radius: ZtRadii.sm,
            ),
            Positioned.fill(
              child: AnimatedOpacity(
                key: const ValueKey<String>('discover-row-mask'),
                opacity: showMask ? 1 : 0,
                duration: ZtMotion.effective(context, _maskDuration),
                curve: Curves.ease,
                child: ColoredBox(
                  color: const Color(0x850C0C10),
                  child: Center(
                    child: playing
                        ? const ZtEqWave()
                        : const Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                            color: Colors.white,
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 右侧操作区。按钮会盖到曲名末尾（与原版一致），所以单独叠一层，
  /// 不放进 30px 的占位里——Flutter 不响应超出父级边界的点击。
  Widget _trailing(ZtColors c, bool showActions, bool liked) {
    final duration = ZtMotion.effective(context, _actionDuration);
    return SizedBox(
      width: 58,
      height: 28,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: showActions || liked ? 0 : 1,
                duration: duration,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    widget.track.duration,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 12,
                      color: c.textTertiary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: duration,
            curve: Curves.ease,
            top: 0,
            right: showActions ? 30 : 0,
            child: _RowAction(
              visible: showActions || liked,
              label: '${liked ? '取消收藏' : '收藏'} ${widget.track.title}',
              icon: liked ? Icons.favorite : Icons.favorite_border,
              iconSize: 15,
              color: liked ? c.accent : c.textSecondary,
              onTap: _toggleLike,
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: _RowAction(
              visible: showActions,
              label: '更多操作 ${widget.track.title}',
              icon: Icons.more_horiz,
              iconSize: 18,
              color: c.textSecondary,
              onTap: () => showSongContextMenu(context, track: widget.track),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final track = widget.track;
    final bool playing = ref.watch(
      playerProvider.select(
        (s) => s.playing && s.hasTrack && s.track.id == track.id,
      ),
    );
    final bool liked = ref.watch(
      likeProvider.select((m) => m[track.id] ?? track.liked),
    );
    final bool showActions = _hovered || _focusWithin;

    final Widget row = FocusableActionDetector(
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPlay(track);
            return null;
          },
        ),
      },
      onFocusChange: (value) => setState(() => _focusWithin = value),
      onShowFocusHighlight: (value) => setState(() => _focusRing = value),
      child: Stack(
        alignment: Alignment.centerRight,
        children: <Widget>[
          ZtPressable(
            semanticLabel: '播放：${track.title}',
            pressedScale: 1,
            onTap: () => widget.onPlay(track),
            child: AnimatedContainer(
              duration: ZtMotion.effective(context, _maskDuration),
              curve: Curves.ease,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(
                color: playing
                    ? c.accentSoft
                    : (_hovered ? c.hover : Colors.transparent),
                borderRadius: BorderRadius.circular(ZtRadii.md),
              ),
              foregroundDecoration: _focusRing
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(ZtRadii.md),
                      border: Border.all(color: c.accent, width: 2),
                    )
                  : null,
              child: Row(
                children: <Widget>[
                  _thumb(_hovered || playing, playing),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.35,
                            fontWeight: FontWeight.w500,
                            color: playing ? c.accent : c.text,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          track.artist.isEmpty ? '未知歌手' : track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 40),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _trailing(c, showActions, liked),
          ),
        ],
      ),
    );
    // 悬停单独监听：FocusableActionDetector 在触屏高亮模式下不上报悬停。
    return _entrance(
      MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: row,
      ),
    );
  }
}

/// `.djr-like` / `.djr-more`：28px 圆形图标键，隐藏时缩到 0.9 且不接收点击。
class _RowAction extends StatelessWidget {
  const _RowAction({
    required this.visible,
    required this.label,
    required this.icon,
    required this.iconSize,
    required this.color,
    required this.onTap,
  });

  final bool visible;
  final String label;
  final IconData icon;
  final double iconSize;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration =
        ZtMotion.effective(context, const Duration(milliseconds: 150));
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: duration,
        child: AnimatedScale(
          scale: visible ? 1 : 0.9,
          duration: duration,
          child: FocusableActionDetector(
            actions: <Type, Action<Intent>>{
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  onTap();
                  return null;
                },
              ),
            },
            child: ZtPressable(
              semanticLabel: label,
              hoverColor: c.hover,
              borderRadius: BorderRadius.circular(999),
              onTap: onTap,
              child: SizedBox(
                width: 28,
                height: 28,
                child: Center(child: Icon(icon, size: iconSize, color: color)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
