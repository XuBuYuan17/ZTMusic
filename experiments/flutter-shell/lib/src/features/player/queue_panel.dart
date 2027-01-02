import 'dart:ui' show FontFeature, ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../utils/platform_env.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 弹出播放队列面板：
/// - 桌面布局对照 `origin/DEV:src/lib/components/QueuePanel.svelte`：右侧 340px 浮层抽屉
///   （`top/right/bottom: 12px`，`--bg-elevated` + `--radius-lg` + `--shadow-md`），
///   带 `translateX(20px)` 入场/退场动效，点空白处或按 `Esc` 关闭；
/// - 移动布局保持底部抽屉（最高 70% 屏高）。
Future<void> showQueuePanel(BuildContext context) async {
  final size = MediaQuery.sizeOf(context);
  final mobile = shouldUseMobileLayout(
    width: size.width,
    height: size.height,
    isAndroid: isAndroidHost,
  );
  if (mobile) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.7;
        return Center(
          heightFactor: 1.0,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
            child: const QueuePanel(isDesktop: false),
          ),
        );
      },
    );
    return;
  }

  final reduced = ZtMotion.reduced(context);
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭面板',
    barrierColor: Colors.transparent,
    transitionDuration: reduced ? Duration.zero : ZtMotion.panel,
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return SafeArea(
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: QueuePanel.desktopWidth,
              ),
              child: const SizedBox(
                width: QueuePanel.desktopWidth,
                height: double.infinity,
                child: Material(
                  type: MaterialType.transparency,
                  child: QueuePanel(isDesktop: true),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
      if (reduced) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: ZtMotion.standard,
        reverseCurve: ZtMotion.panelExitCurve,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(20 / QueuePanel.desktopWidth, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _RemovedEntry {
  const _RemovedEntry({
    required this.index,
    required this.track,
    required this.wasCurrent,
  });

  final int index;
  final ZtTrack track;
  final bool wasCurrent;
}

/// 播放队列面板正文（对照 `origin/DEV:QueuePanel.svelte` + `QueueEditFeedback.svelte`）：
/// 读 [playerProvider]，支持定位当前歌曲、清除二次确认、单曲移除与撤销、拖拽与方向键排序。
class QueuePanel extends ConsumerStatefulWidget {
  const QueuePanel({super.key, this.isDesktop = true});

  /// `.queue-panel { width: 340px }`
  static const double desktopWidth = 340;

  final bool isDesktop;

  @override
  ConsumerState<QueuePanel> createState() => _QueuePanelState();
}

class _QueuePanelState extends ConsumerState<QueuePanel> {
  /// 每行大致高度（9+9 padding + 44 封面），用于定位当前曲目时居中滚动。
  static const double _approxItemExtent = 62;

  final ScrollController _scrollController = ScrollController();

  bool _confirmingClear = false;
  _RemovedEntry? _lastRemoved;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToCurrent(animate: false);
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToCurrent({required bool animate}) {
    if (!_scrollController.hasClients) return;
    final state = ref.read(playerProvider);
    if (!state.hasTrack) return;
    final position = _scrollController.position;
    final viewport = position.viewportDimension;
    final itemTop = state.index * _approxItemExtent;
    final target = itemTop < viewport / 2
        ? 0.0
        : (itemTop - viewport / 2 + _approxItemExtent / 2)
            .clamp(0.0, position.maxScrollExtent);
    if (!animate || ZtMotion.reduced(context)) {
      _scrollController.jumpTo(target);
    } else {
      _scrollController.animateTo(
        target,
        duration: ZtMotion.base,
        curve: ZtMotion.standard,
      );
    }
  }

  void _handleRemove(int index) {
    final state = ref.read(playerProvider);
    if (index < 0 || index >= state.queue.length) return;
    final entry = _RemovedEntry(
      index: index,
      track: state.queue[index],
      wasCurrent: index == state.index,
    );
    if (ref.read(playerProvider.notifier).removeQueueItem(index)) {
      setState(() {
        _confirmingClear = false;
        _lastRemoved = entry;
      });
    }
  }

  void _handleUndo() {
    final entry = _lastRemoved;
    if (entry == null) return;
    ref.read(playerProvider.notifier).insertQueueItem(
          entry.index,
          entry.track,
          select: entry.wasCurrent,
        );
    setState(() => _lastRemoved = null);
  }

  void _handleConfirmClear() {
    ref.read(playerProvider.notifier).clearQueue();
    setState(() {
      _confirmingClear = false;
      _lastRemoved = null;
    });
  }

  void _handleReorder(int oldIndex, int newIndex) {
    final target = newIndex > oldIndex ? newIndex - 1 : newIndex;
    ref.read(playerProvider.notifier).moveQueueItem(oldIndex, target);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final state = ref.watch(playerProvider);
    final queue = state.queue;
    final bottomInset = widget.isDesktop ? 0.0 : MediaQuery.paddingOf(context).bottom;

    final content = Column(
      mainAxisSize: widget.isDesktop ? MainAxisSize.max : MainAxisSize.min,
      children: <Widget>[
        if (!widget.isDesktop) _DragHandle(color: c.textTertiary),
        _header(c, state),
        if (_confirmingClear || _lastRemoved != null) _editFeedback(c),
        if (queue.isEmpty)
          widget.isDesktop
              ? Expanded(child: _EmptyQueue(colors: c, bottomInset: 0))
              : _EmptyQueue(colors: c, bottomInset: bottomInset)
        else
          Expanded(
            flex: widget.isDesktop ? 1 : 0,
            child: _buildList(c, state, bottomInset),
          ),
      ],
    );

    if (widget.isDesktop) {
      return Semantics(
        label: '播放队列',
        container: true,
        child: Container(
          key: const ValueKey<String>('desktop-queue-panel'),
          decoration: BoxDecoration(
            color: c.elevated,
            borderRadius: BorderRadius.circular(ZtRadii.lg),
            border: Border.all(color: c.divider),
            boxShadow: ZtShadows.md(dark: dark),
          ),
          clipBehavior: Clip.antiAlias,
          child: content,
        ),
      );
    }

    return Semantics(
      label: '播放队列',
      container: true,
      child: _SheetGlass(child: content),
    );
  }

  Widget _header(ZtColors c, PlayerState state) {
    final queue = state.queue;
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        widget.isDesktop ? 12 : 4,
        14,
        12,
      ),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '播放列表',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
                if (!widget.isDesktop && queue.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    '${queue.length} 首 · 正在播放第 ${state.index + 1} 首',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: c.textSecondary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          _HeaderIconButton(
            icon: Icons.music_note_rounded,
            label: '定位当前歌曲',
            enabled: state.hasTrack,
            onTap: () => _scrollToCurrent(animate: true),
          ),
          const SizedBox(width: 4),
          Opacity(
            opacity: queue.isEmpty ? 0.4 : 1,
            child: ZtPressable(
              onTap: queue.isEmpty
                  ? null
                  : () => setState(() => _confirmingClear = true),
              semanticLabel: '清除播放队列',
              borderRadius: BorderRadius.circular(ZtRadii.xs),
              hoverColor: c.accentSoft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(
                  '清除',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: c.accent,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          _HeaderIconButton(
            icon: Icons.close_rounded,
            label: '关闭播放队列',
            enabled: true,
            onTap: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  /// 对照 `QueueEditFeedback.svelte`：清除确认条 / 单曲移除撤销条。
  Widget _editFeedback(ZtColors c) {
    return Container(
      key: ValueKey<String>(
        _confirmingClear ? 'queue-confirm-clear' : 'queue-undo-remove',
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              _confirmingClear ? '确定清空播放队列？' : '已移除歌曲',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          ),
          if (_confirmingClear) ...<Widget>[
            _FeedbackAction(
              label: '取消',
              color: c.accent,
              onTap: () => setState(() => _confirmingClear = false),
            ),
            const SizedBox(width: 8),
            _FeedbackAction(
              label: '确认清空',
              color: c.danger,
              onTap: _handleConfirmClear,
            ),
          ] else ...<Widget>[
            _FeedbackAction(
              label: '撤销',
              color: c.accent,
              onTap: _handleUndo,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildList(ZtColors c, PlayerState state, double bottomInset) {
    final queue = state.queue;
    return ReorderableListView.builder(
      scrollController: _scrollController,
      buildDefaultDragHandles: false,
      shrinkWrap: !widget.isDesktop,
      padding: EdgeInsets.fromLTRB(0, 8, 0, 8 + bottomInset),
      itemCount: queue.length,
      onReorder: _handleReorder,
      proxyDecorator: (child, index, animation) {
        return Material(
          color: c.elevated,
          elevation: 8,
          borderRadius: BorderRadius.circular(ZtRadii.md),
          child: child,
        );
      },
      itemBuilder: (context, index) {
        final track = queue[index];
        final isCurrent = index == state.index;
        return _QueueRow(
          key: ValueKey<String>('queue-item-${track.id}-$index'),
          index: index,
          track: track,
          isCurrent: isCurrent,
          isDesktop: widget.isDesktop,
          canReorder: queue.length >= 2,
          onPlay: () => ref.read(playerProvider.notifier).playTrack(track),
          onRemove: () => _handleRemove(index),
          onMoveBy: (delta) {
            final target = index + delta;
            if (target >= 0 && target < queue.length) {
              ref.read(playerProvider.notifier).moveQueueItem(index, target);
            }
          },
        );
      },
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: ZtPressable(
        onTap: enabled ? onTap : null,
        semanticLabel: label,
        borderRadius: BorderRadius.circular(999),
        hoverColor: c.hover,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(
            child: Icon(icon, size: 18, color: c.textTertiary),
          ),
        ),
      ),
    );
  }
}

class _FeedbackAction extends StatelessWidget {
  const _FeedbackAction({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      hoverColor: c.active,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.hover,
          borderRadius: BorderRadius.circular(ZtRadii.sm),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueRow extends StatefulWidget {
  const _QueueRow({
    super.key,
    required this.index,
    required this.track,
    required this.isCurrent,
    required this.isDesktop,
    required this.canReorder,
    required this.onPlay,
    required this.onRemove,
    required this.onMoveBy,
  });

  final int index;
  final ZtTrack track;
  final bool isCurrent;
  final bool isDesktop;
  final bool canReorder;
  final VoidCallback onPlay;
  final VoidCallback onRemove;
  final ValueChanged<int> onMoveBy;

  @override
  State<_QueueRow> createState() => _QueueRowState();
}

class _QueueRowState extends State<_QueueRow> {
  bool _hovered = false;
  bool _focused = false;
  bool _removeHovered = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    final showActions = !widget.isDesktop || _hovered || _focused;
    final bg = widget.isCurrent
        ? c.accentSoft
        : (_hovered ? c.hover : Colors.transparent);

    return Focus(
      onFocusChange: (focused) {
        if (_focused != focused) setState(() => _focused = focused);
      },
      child: MouseRegion(
        onEnter: (_) {
          if (!_hovered) setState(() => _hovered = true);
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: AnimatedContainer(
          duration: duration,
          curve: ZtMotion.standard,
          color: bg,
          padding: const EdgeInsets.fromLTRB(16, 9, 14, 9),
          child: Row(
            children: <Widget>[
              Expanded(
                child: ZtPressable(
                  onTap: widget.onPlay,
                  semanticLabel: '${widget.track.title}，${widget.track.artist}',
                  pressedScale: 0.99,
                  child: Row(
                    children: <Widget>[
                      CoverArt(
                        colors: widget.track.coverColors,
                        label: widget.track.coverLabel,
                        size: 44,
                        radius: ZtRadii.xs,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              widget.track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: widget.isCurrent
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: widget.isCurrent ? c.accent : c.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: c.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        widget.track.duration,
                        style: TextStyle(
                          fontSize: 12,
                          color: c.textTertiary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // 拖拽与方向键排序手柄（.queue-drag-handle）
              Opacity(
                opacity: widget.canReorder
                    ? (showActions ? 1.0 : 0.55)
                    : 0.25,
                child: Focus(
                  canRequestFocus: widget.canReorder,
                  onKeyEvent: (node, event) {
                    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                      return KeyEventResult.ignored;
                    }
                    if (!widget.canReorder) return KeyEventResult.ignored;
                    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                      widget.onMoveBy(-1);
                      return KeyEventResult.handled;
                    }
                    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                      widget.onMoveBy(1);
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Semantics(
                    button: widget.canReorder,
                    label: '拖动调整 ${widget.track.title} 的顺序',
                    child: widget.canReorder
                        ? ReorderableDragStartListener(
                            index: widget.index,
                            child: SizedBox(
                              width: 28,
                              height: 28,
                              child: Center(
                                child: Icon(
                                  Icons.drag_handle_rounded,
                                  size: 16,
                                  color: c.textTertiary,
                                ),
                              ),
                            ),
                          )
                        : SizedBox(
                            width: 28,
                            height: 28,
                            child: Center(
                              child: Icon(
                                Icons.drag_handle_rounded,
                                size: 16,
                                color: c.textTertiary,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
              // 移除单曲按钮（.queue-item-remove）
              AnimatedOpacity(
                opacity: showActions ? 1.0 : 0.0,
                duration: duration,
                child: MouseRegion(
                  onEnter: (_) => setState(() => _removeHovered = true),
                  onExit: (_) => setState(() => _removeHovered = false),
                  child: ZtPressable(
                    onTap: widget.onRemove,
                    semanticLabel: '移除 ${widget.track.title}',
                    borderRadius: BorderRadius.circular(999),
                    hoverColor: c.danger.withValues(alpha: 0.12),
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: Center(
                        child: Icon(
                          Icons.delete_outline_rounded,
                          size: 17,
                          color: _removeHovered ? c.danger : c.textTertiary,
                        ),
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

class _EmptyQueue extends StatelessWidget {
  const _EmptyQueue({required this.colors, required this.bottomInset});

  final ZtColors colors;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 60, 20, 60 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Icons.music_note_rounded,
              size: 48,
              color: c.textTertiary.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              '暂无播放列表',
              style: TextStyle(fontSize: 14, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

/// 移动端底部抽屉毛玻璃底（桌面抽屉走 `--bg-elevated` 实底卡片，见 `QueuePanel.svelte`）。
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
