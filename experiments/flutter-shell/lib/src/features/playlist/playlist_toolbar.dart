import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import 'playlist_sort.dart';

/// 歌单页工具栏，对照 `components/PlaylistToolbar.svelte`：
/// 一行 = 搜索框（弹性）+ 排序控件 + 计数。
/// 原版桌面栅格是 `minmax(260px,1fr) auto auto`，这里用 `Expanded` 等效。
///
/// 排序控件分两种形态（对照原版 `.playlist-sort-controls`）：
/// - 桌面：左「排序键下拉」（四点：加入时间 / 歌曲 / 歌手 / 时长，选中打勾）+
///   右「方向胶囊」（↑/↓ + 方向语义文案，点击翻转方向）；
/// - 手持端：一枚「排序键 + 方向」按钮，点开底部排序面板（`PlaylistSortSheet`）。
///
/// 右侧计数在曲目还在补时显示「正在加载歌曲…」（原版 `waiting`）。
/// 搜索词、排序键与方向、多选状态都由页面持有，本组件只负责呈现与输入。
/// 编辑 / 添加歌曲 / 多选 / 删除是实验壳额外的动作，原版没有，排在主行下方单独一行。
class PlaylistToolbar extends StatefulWidget {
  const PlaylistToolbar({
    super.key,
    required this.trackCount,
    this.visibleCount,
    this.sort = PlaylistSortKey.added,
    this.direction = PlaylistSortDir.desc,
    this.waiting = false,
    this.countLabel,
    this.mobile = false,
    this.onPickSort,
    this.onFlipDirection,
    this.onOpenSortSheet,
    this.onEdit,
    this.onDelete,
    this.onSelectMode,
    this.onAddSongs,
    this.onSearchChanged,
    this.selecting = false,
  });

  /// 已加载（参与排序与过滤）的歌曲数，用于右侧计数的分母。
  final int trackCount;

  /// 过滤后可见的歌曲数，默认与 [trackCount] 相同。
  final int? visibleCount;

  /// 当前排序键（对照原版 `sort: PlaylistSortKey`）。
  final PlaylistSortKey sort;

  /// 当前排序方向（对照原版 `direction: PlaylistSortDir`）。
  final PlaylistSortDir direction;

  /// 曲目还在补（详情到了、首批曲目未到）：计数换成「正在加载歌曲…」。
  final bool waiting;

  /// 计数的完整语义（匹配 N 首 / 已加载 M 首），只作为无障碍标签。
  final String? countLabel;

  /// 手持端形态：排序控件换成打开底部面板的按钮。
  final bool mobile;

  /// 桌面下拉里点了某个排序键（原版 `onSort`，同键不会回调）。
  final ValueChanged<PlaylistSortKey>? onPickSort;

  /// 点方向胶囊翻转方向（原版 `onFlipDirection`）。
  final VoidCallback? onFlipDirection;

  /// 手持端打开排序面板（原版 `onOpenSortSheet`）。
  final VoidCallback? onOpenSortSheet;

  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// 切换多选：参数为「是否进入多选」。
  final ValueChanged<bool>? onSelectMode;
  final VoidCallback? onAddSongs;

  /// 搜索词变化，页面用它过滤曲目（原版 `bind:search`）。
  final ValueChanged<String>? onSearchChanged;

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
        final wide = !widget.mobile && available >= 640;
        final search = _SearchField(
          controller: _searchCtrl,
          hasQuery: _hasQuery,
          onChanged: (value) {
            setState(() => _hasQuery = value.isNotEmpty);
            widget.onSearchChanged?.call(value);
          },
          onClear: _clearQuery,
        );
        final sortControls = widget.mobile
            ? _MobileSortButton(
                sort: widget.sort,
                direction: widget.direction,
                onTap: widget.onOpenSortSheet,
              )
            : _SortControls(
                sort: widget.sort,
                direction: widget.direction,
                onPickSort: widget.onPickSort,
                onFlipDirection: widget.onFlipDirection,
              );
        final countText = widget.waiting
            ? '正在加载歌曲…'
            : '$visible / ${widget.trackCount}';
        final count = Semantics(
          label: widget.waiting ? '正在加载歌曲' : widget.countLabel ?? countText,
          child: Text(
            countText,
            style: TextStyle(
              fontSize: 12,
              color: c.textSecondary,
              letterSpacing: 0.24,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
            ),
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
                  sortControls,
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 58,
                      maxWidth: 160,
                    ),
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
                  if (widget.mobile)
                    SizedBox(width: available, child: sortControls)
                  else
                    sortControls,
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

/// 桌面排序控件，对照 `.playlist-sort-controls`：高 40、内边距 3、`--bg-elevated` 底，
/// 里面是「排序键下拉（32 高）」+「方向胶囊（32 高，左侧一条分隔线）」。
class _SortControls extends StatelessWidget {
  const _SortControls({
    required this.sort,
    required this.direction,
    this.onPickSort,
    this.onFlipDirection,
  });

  final PlaylistSortKey sort;
  final PlaylistSortDir direction;
  final ValueChanged<PlaylistSortKey>? onPickSort;
  final VoidCallback? onFlipDirection;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final sortName = playlistSortLabel(sort);
    final directionName = playlistSortDirectionLabel(sort, direction);
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: '歌曲排序方式：$sortName',
            child: PopupMenuButton<PlaylistSortKey>(
              tooltip: '',
              padding: EdgeInsets.zero,
              position: PopupMenuPosition.under,
              color: c.elevated,
              elevation: 8,
              onSelected: onPickSort,
              itemBuilder: (BuildContext context) => <PopupMenuEntry<PlaylistSortKey>>[
                for (final option in PlaylistSortKey.values)
                  PopupMenuItem<PlaylistSortKey>(
                    value: option,
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18,
                          child: option == sort
                              ? Icon(Icons.check_rounded, size: 14, color: c.accent)
                              : null,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          playlistSortLabel(option),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: c.text,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      sortName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.expand_more, size: 16, color: c.textTertiary),
                  ],
                ),
              ),
            ),
          ),
          Container(
            width: 1,
            height: 14,
            color: c.divider,
          ),
          ZtPressable(
            onTap: onFlipDirection,
            pressedScale: 0.97,
            semanticLabel: '$sortName：$directionName，点击切换',
            borderRadius: BorderRadius.circular(ZtRadii.sm),
            child: Container(
              height: 32,
              constraints: const BoxConstraints(minWidth: 86),
              padding: const EdgeInsets.symmetric(horizontal: 11),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    playlistSortArrow(direction),
                    style: TextStyle(fontSize: 13, color: c.accent),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    directionName,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 手持端排序入口，对照 `.playlist-sort-mobile`：整行胶囊，左排序键、右方向语义，
/// 点开底部排序面板（原版 `onOpenSortSheet`）。
class _MobileSortButton extends StatelessWidget {
  const _MobileSortButton({
    required this.sort,
    required this.direction,
    this.onTap,
  });

  final PlaylistSortKey sort;
  final PlaylistSortDir direction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final sortName = playlistSortLabel(sort);
    final directionName = playlistSortDirectionLabel(sort, direction);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: '选择歌曲排序',
      pressedScale: 0.98,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          children: [
            Text(
              sortName,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: c.text,
              ),
            ),
            const Spacer(),
            Text(
              directionName,
              style: TextStyle(fontSize: 11, color: c.accent),
            ),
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
