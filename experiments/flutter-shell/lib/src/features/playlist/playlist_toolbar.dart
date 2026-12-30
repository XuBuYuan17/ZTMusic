import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 歌单页工具栏：搜索、排序、编辑、添加歌曲、多选、删除。
/// 只负责呈现与输入——搜索词、排序方式、多选状态都由页面持有，本组件不请求歌单详情。
///
/// 传 null 的动作按钮不渲染（例如非本人歌单不给 [onEdit] / [onDelete]），
/// 避免出现点了没反应的死控件。删除按钮只在 [selecting] 为 true 时出现。
class PlaylistToolbar extends StatefulWidget {
  const PlaylistToolbar({
    super.key,
    required this.trackCount,
    this.onSort,
    this.onEdit,
    this.onDelete,
    this.onSelectMode,
    this.onAddSongs,
    this.sortLabel = '默认排序',
    this.selecting = false,
  });

  /// 已加载的歌曲数，用于右侧计数。
  final int trackCount;
  final VoidCallback? onSort;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// 切换多选：参数为「是否进入多选」。
  final ValueChanged<bool>? onSelectMode;
  final VoidCallback? onAddSongs;
  final String sortLabel;
  final bool selecting;

  @override
  State<PlaylistToolbar> createState() => _PlaylistToolbarState();
}

class _PlaylistToolbarState extends State<PlaylistToolbar> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _hasQuery = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _clearQuery() {
    _searchCtrl.clear();
    setState(() => _hasQuery = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        // 搜索框在宽屏占固定宽度、窄屏独占一行；Wrap 保证按钮换行而不溢出。
        final available =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 340.0;
        final searchWidth = available < 560 ? available : 340.0;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: searchWidth,
              child: _SearchField(
                controller: _searchCtrl,
                hasQuery: _hasQuery,
                onChanged: (value) => setState(() => _hasQuery = value.isNotEmpty),
                onClear: _clearQuery,
              ),
            ),
            if (widget.onSort != null)
              _ToolButton(
                icon: Icons.swap_vert_rounded,
                label: widget.sortLabel,
                trailingIcon: Icons.expand_more_rounded,
                onTap: widget.onSort,
              ),
            if (widget.onEdit != null)
              _ToolButton(
                icon: Icons.edit_outlined,
                label: '编辑',
                onTap: widget.onEdit,
              ),
            if (widget.onAddSongs != null)
              _ToolButton(
                icon: Icons.playlist_add_rounded,
                label: '添加歌曲',
                onTap: widget.onAddSongs,
              ),
            if (widget.onSelectMode != null)
              _ToolButton(
                icon: widget.selecting
                    ? Icons.done_all_rounded
                    : Icons.checklist_rounded,
                label: widget.selecting ? '完成' : '多选',
                active: widget.selecting,
                onTap: () => widget.onSelectMode?.call(!widget.selecting),
              ),
            if (widget.selecting && widget.onDelete != null)
              _ToolButton(
                icon: Icons.delete_outline_rounded,
                label: '删除',
                destructive: true,
                onTap: widget.onDelete,
              ),
            if (!widget.selecting)
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Text(
                  '共 ${widget.trackCount} 首',
                  style: TextStyle(fontSize: 12, color: c.textTertiary),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  OutlineInputBorder _outline(Color color, [double width = 1]) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(ZtRadii.md),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return TextField(
      controller: controller,
      maxLength: 40,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      style: TextStyle(fontSize: 14, color: c.text),
      cursorColor: c.accent,
      decoration: InputDecoration(
        hintText: '搜索歌单内歌曲、歌手、专辑',
        hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
        filled: true,
        fillColor: c.elevated,
        isDense: true,
        counterText: '',
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        prefixIcon: Icon(Icons.search_rounded, size: 18, color: c.textSecondary),
        prefixIconConstraints: const BoxConstraints(minWidth: 38, minHeight: 0),
        suffixIcon: hasQuery
            ? ZtPressable(
                onTap: onClear,
                pressedScale: 0.9,
                semanticLabel: '清空搜索',
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(11),
                  child: Icon(Icons.close_rounded, size: 15, color: c.textSecondary),
                ),
              )
            : null,
        suffixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 0),
        border: _outline(c.divider),
        enabledBorder: _outline(c.divider),
        focusedBorder: _outline(c.accent, 1.2),
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.destructive = false,
    this.trailingIcon,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  final bool destructive;
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final enabled = onTap != null;
    final fg = destructive ? c.accent : (active ? c.accent : c.text);
    final bg = destructive
        ? c.accentSoft
        : (active ? c.accent.withValues(alpha: 0.16) : c.elevated);

    return AnimatedOpacity(
      opacity: enabled ? 1.0 : 0.4,
      duration: ZtMotion.effective(context, ZtMotion.fast),
      child: ZtPressable(
        onTap: onTap,
        pressedScale: 0.96,
        semanticLabel: label,
        hoverColor: c.hover,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(ZtRadii.md),
            border: Border.all(color: active || destructive ? c.accent : c.divider),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 2),
                Icon(trailingIcon, size: 18, color: c.textTertiary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
