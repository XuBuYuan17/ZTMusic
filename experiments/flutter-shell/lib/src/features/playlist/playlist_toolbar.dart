import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 歌单页工具栏，对照 `components/PlaylistToolbar.svelte`：
/// 一行 = 搜索框（弹性）+ 排序分段控件 + `可见 / 已加载` 计数。
/// 原版桌面栅格是 `auto minmax(260px,1fr) auto auto`，这里用 `Expanded` 等效。
///
/// 搜索词、排序方式、多选状态都由页面持有，本组件只负责呈现与输入；
/// 传 null 的动作按钮不渲染，避免出现点了没反应的死控件。删除按钮只在 [selecting] 为 true 时出现。
/// 编辑 / 添加歌曲 / 多选 / 删除是实验壳额外的动作，原版没有，排在主行下方单独一行。
class PlaylistToolbar extends StatefulWidget {
  const PlaylistToolbar({
    super.key,
    required this.trackCount,
    this.onSort,
    this.onEdit,
    this.onDelete,
    this.onSelectMode,
    this.onAddSongs,
    this.onSearchChanged,
    this.sortLabel = '默认排序',
    this.visibleCount,
    this.selecting = false,
  });

  /// 已加载的歌曲数，用于右侧计数的分母。
  final int trackCount;

  /// 过滤后可见的歌曲数，默认与 [trackCount] 相同。
  final int? visibleCount;

  final VoidCallback? onSort;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// 切换多选：参数为「是否进入多选」。
  final ValueChanged<bool>? onSelectMode;
  final VoidCallback? onAddSongs;

  /// 搜索词变化，页面用它过滤曲目（原版 `bind:search`）。
  final ValueChanged<String>? onSearchChanged;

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
    widget.onSearchChanged?.call('');
  }

  List<Widget> _toolButtons() {
    return <Widget>[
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
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final tools = _toolButtons();
    final visible = widget.visibleCount ?? widget.trackCount;

    return LayoutBuilder(
      builder: (context, constraints) {
        final available =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 720.0;
        final wide = available >= 640;
        final search = _SearchField(
          controller: _searchCtrl,
          hasQuery: _hasQuery,
          onChanged: (value) {
            setState(() => _hasQuery = value.isNotEmpty);
            widget.onSearchChanged?.call(value);
          },
          onClear: _clearQuery,
        );
        final sort = _SortPill(
          label: widget.sortLabel,
          onTap: widget.onSort,
        );
        final count = Text(
          '$visible / ${widget.trackCount}',
          style: TextStyle(
            fontSize: 12,
            color: c.textSecondary,
            letterSpacing: 0.24,
          ),
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: search),
                  const SizedBox(width: 12),
                  sort,
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 58,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: count,
                    ),
                  ),
                ],
              )
            else
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(width: available, child: search),
                  sort,
                  count,
                ],
              ),
            if (tools.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: tools),
            ],
          ],
        );
      },
    );
  }
}

/// 搜索框，对照 `.playlist-search`：高 40、圆角 12、`--bg-elevated` 底、
/// 透明描边（hover / focus 才显色）、左放大镜右清空。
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
      style: TextStyle(fontSize: 13, color: c.text),
      cursorColor: c.accent,
      decoration: InputDecoration(
        hintText: '搜索歌单内歌曲、歌手、专辑',
        hintStyle: TextStyle(fontSize: 13, color: c.textTertiary),
        filled: true,
        fillColor: c.elevated,
        isDense: true,
        counterText: '',
        contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        prefixIcon: Icon(Icons.search_rounded, size: 16, color: c.textTertiary),
        prefixIconConstraints: const BoxConstraints(minWidth: 39, minHeight: 0),
        suffixIcon: hasQuery
            ? ZtPressable(
                onTap: onClear,
                pressedScale: 0.9,
                semanticLabel: '清空搜索',
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.close_rounded, size: 14, color: c.textSecondary),
                ),
              )
            : null,
        suffixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 0),
        border: _outline(Colors.transparent),
        enabledBorder: _outline(Colors.transparent),
        focusedBorder: _outline(c.accent, 1),
      ),
    );
  }
}

/// 排序分段控件，对照 `.playlist-sort-controls`：高 40、内边距 3、`--bg-elevated` 底，
/// 里面是「排序名 + 尖角」的 32 高触发器。
class _SortPill extends StatelessWidget {
  const _SortPill({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      pressedScale: 0.98,
      semanticLabel: '歌曲排序方式：$label',
      borderRadius: BorderRadius.circular(ZtRadii.md),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(ZtRadii.md),
          border: Border.all(color: c.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: c.text,
                ),
              ),
            ),
            Icon(Icons.expand_more, size: 18, color: c.textTertiary),
            const SizedBox(width: 4),
          ],
        ),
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
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool active;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final enabled = onTap != null;
    final fg = destructive || active ? c.accent : c.text;
    final bg = destructive || active ? c.accentSoft : c.elevated;

    return AnimatedOpacity(
      opacity: enabled ? 1.0 : 0.45,
      duration: ZtMotion.effective(context, ZtMotion.fast),
      child: ZtPressable(
        onTap: onTap,
        pressedScale: 0.96,
        semanticLabel: label,
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(ZtRadii.sm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
