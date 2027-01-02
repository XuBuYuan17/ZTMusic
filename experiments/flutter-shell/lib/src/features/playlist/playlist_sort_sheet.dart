import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import 'playlist_sort.dart';

/// 歌单排序面板（手持端底部面板），对照 DEV `PlaylistSortSheet.svelte`：
/// 标题「歌曲排序」+ 右侧「完成」，四个排序键（加入时间 / 歌曲 / 歌手 / 时长，
/// 选中的打勾），下方一排方向按钮「↑ 升序 / ↓ 降序」。
///
/// 与 DEV 一致：改动即时生效——面板通过 [onSort] / [onDirection] 回调页面，
/// 关闭（「完成」/ 遮罩 / 返回键）由页面自己处理。
Future<void> showPlaylistSortSheet(
  BuildContext context, {
  required PlaylistSortKey sort,
  required PlaylistSortDir direction,
  required ValueChanged<PlaylistSortKey> onSort,
  required ValueChanged<PlaylistSortDir> onDirection,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (_) => _SortPanel(
      sort: sort,
      direction: direction,
      onSort: onSort,
      onDirection: onDirection,
    ),
  );
}

class _SortPanel extends StatefulWidget {
  const _SortPanel({
    required this.sort,
    required this.direction,
    required this.onSort,
    required this.onDirection,
  });

  final PlaylistSortKey sort;
  final PlaylistSortDir direction;
  final ValueChanged<PlaylistSortKey> onSort;
  final ValueChanged<PlaylistSortDir> onDirection;

  @override
  State<_SortPanel> createState() => _SortPanelState();
}

class _SortPanelState extends State<_SortPanel> {
  late PlaylistSortKey _sort = widget.sort;
  late PlaylistSortDir _direction = widget.direction;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(ZtRadii.xl)),
        border: Border.all(color: c.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // `.sort-sheet header`：标题 + 「完成」。
            Container(
              constraints: const BoxConstraints(minHeight: 60),
              padding: const EdgeInsets.only(left: 20, right: 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: c.divider)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '歌曲排序',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: c.text,
                      ),
                    ),
                  ),
                  ZtPressable(
                    onTap: () => Navigator.of(context).pop(),
                    semanticLabel: '完成',
                    pressedScale: 0.95,
                    hoverColor: c.hover,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      alignment: Alignment.center,
                      child: Text(
                        '完成',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: c.accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final option in PlaylistSortKey.values) ...[
                      _SortOptionRow(
                        label: playlistSortLabel(option),
                        selected: option == _sort,
                        onTap: () {
                          setState(() => _sort = option);
                          widget.onSort(option);
                        },
                      ),
                      const SizedBox(height: 4),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        for (final entry in <(PlaylistSortDir, String)>[
                          (PlaylistSortDir.asc, '↑ 升序'),
                          (PlaylistSortDir.desc, '↓ 降序'),
                        ]) ...[
                          if (entry.$1 == PlaylistSortDir.desc)
                            const SizedBox(width: 8),
                          Expanded(
                            child: _DirectionButton(
                              label: entry.$2,
                              selected: _direction == entry.$1,
                              onTap: () {
                                setState(() => _direction = entry.$1);
                                widget.onDirection(entry.$1);
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DirectionButton extends StatelessWidget {
  const _DirectionButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      pressedScale: 0.97,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.elevated,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? c.accent : c.text,
          ),
        ),
      ),
    );
  }
}

class _SortOptionRow extends StatelessWidget {
  const _SortOptionRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.98,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? c.accent : c.text,
                ),
              ),
            ),
            if (selected) Icon(Icons.check_rounded, size: 20, color: c.accent),
          ],
        ),
      ),
    );
  }
}
