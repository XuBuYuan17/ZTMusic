import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 演示用本地分组，对照 DEV `services/playlist-groups.ts`：分组按账号保存在本设备。
/// 接入后换成按 ownerId 读取的真实分组列表；`PlaylistGroupsManager` 的初始行也来自这里。
const List<String> ztLocalPlaylistGroups = <String>[
  '通勤',
  '夜晚',
  '学习',
  '运动',
  '工作',
  '助眠',
];

/// 旧签名 `current` 的默认值：「未分组」不是真实分组，只是没归到任何分组。
const String ztUngroupedName = '未分组';

const int _groupNameMaxLength = 30;

/// 底部「整理歌单分组」面板，对照 DEV `PlaylistGroupPicker.svelte`：
/// 标题 + `<歌单名> · 仅保存在本设备` 说明 + 分组多选（checkbox）+ 取消 / 保存。
/// 保存返回选中的分组名（按选项顺序）；取消或点遮罩返回 null。
///
/// [current] 是旧的单选入参：落在 [groups] 里时作为唯一初始选中项，默认
/// 「未分组」= 初始不选任何分组。没有分组时「保存」禁用并提示先到设置里创建。
Future<List<String>?> showPlaylistGroupPicker(
  BuildContext context, {
  String current = ztUngroupedName,
  String playlistName = '',
  List<String> groups = ztLocalPlaylistGroups,
  String? error,
}) {
  final reduced = ZtMotion.reduced(context);
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    sheetAnimationStyle: AnimationStyle(
      duration: reduced ? Duration.zero : ZtMotion.medium,
    ),
    builder: (_) => _GroupPickerPanel(
      current: current,
      playlistName: playlistName,
      groups: groups,
      error: error,
    ),
  );
}

class _GroupPickerPanel extends StatefulWidget {
  const _GroupPickerPanel({
    required this.current,
    required this.playlistName,
    required this.groups,
    required this.error,
  });

  final String current;
  final String playlistName;
  final List<String> groups;
  final String? error;

  @override
  State<_GroupPickerPanel> createState() => _GroupPickerPanelState();
}

class _GroupPickerPanelState extends State<_GroupPickerPanel> {
  late final Set<String> _selected;

  @override
  void initState() {
    super.initState();
    _selected = <String>{
      if (widget.current != ztUngroupedName &&
          widget.groups.contains(widget.current))
        widget.current,
    };
  }

  void _toggle(String group) {
    setState(() {
      if (!_selected.remove(group)) _selected.add(group);
    });
  }

  void _save() {
    // 按选项顺序回传，方便调用方稳定比较/落库。
    Navigator.of(context).pop(<String>[
      for (final group in widget.groups)
        if (_selected.contains(group)) group,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final error = widget.error;
    final hasGroups = widget.groups.isNotEmpty;
    final caption = widget.playlistName.trim().isEmpty
        ? '仅保存在本设备'
        : '${widget.playlistName.trim()} · 仅保存在本设备';
    final maxListHeight = MediaQuery.sizeOf(context).height * 0.4;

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
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.textTertiary.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '整理歌单分组',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    caption,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            if (hasGroups)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxListHeight),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(8, 10, 8, 4),
                  child: Column(
                    children: [
                      for (final group in widget.groups)
                        _GroupCheckRow(
                          label: group,
                          selected: _selected.contains(group),
                          onTap: () => _toggle(group),
                        ),
                    ],
                  ),
                ),
              )
            else if (error == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Text(
                  '请先在设置中创建分组。',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: c.danger,
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _PickerButton(
                    label: '取消',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 10),
                  _PickerButton(
                    label: '保存',
                    filled: true,
                    onPressed: hasGroups ? _save : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 多选行：checkbox + 分组名，整行可点（checkbox 只展示，避免双触发）。
class _GroupCheckRow extends StatelessWidget {
  const _GroupCheckRow({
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: ZtPressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        hoverColor: c.hover,
        pressedScale: 0.985,
        semanticLabel: '分组 $label',
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              IgnorePointer(
                child: Checkbox(
                  value: selected,
                  onChanged: (_) {},
                  activeColor: c.accent,
                  checkColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  side: BorderSide(color: c.borderStrong, width: 1.5),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: c.text,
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

class _PickerButton extends StatelessWidget {
  const _PickerButton({
    required this.label,
    required this.onPressed,
    this.filled = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final enabled = onPressed != null;
    return AnimatedOpacity(
      opacity: enabled ? 1.0 : 0.4,
      duration: ZtMotion.effective(context, ZtMotion.fast),
      child: ZtPressable(
        onTap: onPressed,
        pressedScale: 0.96,
        semanticLabel: label,
        hoverColor: c.hover,
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        child: Container(
          alignment: Alignment.center,
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
          decoration: BoxDecoration(
            color: filled ? c.accent : c.elevated,
            borderRadius: BorderRadius.circular(ZtRadii.sm),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: filled ? Colors.white : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// 分组管理卡片，对照 `PlaylistGroupsSettings.svelte`：新建 / 重命名 / 两步删除。
/// 状态只在本 Widget 生命周期内，不落存储；接入时由页面负责持久化。
/// 行内错误文案与 DEV `playlist-groups.ts` 的校验一致（「分组名称需为 1–30 个字符」/
/// 「分组名称已存在」）。
class PlaylistGroupsManager extends StatefulWidget {
  const PlaylistGroupsManager({super.key});

  @override
  State<PlaylistGroupsManager> createState() => _PlaylistGroupsManagerState();
}

class _GroupSpec {
  _GroupSpec(this.name, this.playlistCount);

  String name;
  int playlistCount;
}

class _PlaylistGroupsManagerState extends State<PlaylistGroupsManager> {
  final TextEditingController _newCtrl = TextEditingController();
  final TextEditingController _editCtrl = TextEditingController();

  late final List<_GroupSpec> _groups;
  int _editing = -1;
  int _pendingDelete = -1;
  String _error = '';

  @override
  void initState() {
    super.initState();
    const counts = [5, 12, 8, 6, 9, 3];
    _groups = <_GroupSpec>[
      for (var i = 0; i < ztLocalPlaylistGroups.length; i++)
        _GroupSpec(ztLocalPlaylistGroups[i], counts[i]),
    ];
  }

  @override
  void dispose() {
    _newCtrl.dispose();
    _editCtrl.dispose();
    super.dispose();
  }

  static const String _lengthError = '分组名称需为 1–30 个字符';
  static const String _duplicateError = '分组名称已存在';

  bool _tooLong(String value) => value.length > _groupNameMaxLength;

  /// 校验并返回去除首尾空格后的分组名；不合法时写入行内错误并返回 null。
  String? _validate(String raw, {_GroupSpec? except}) {
    final name = raw.trim();
    if (name.isEmpty || _tooLong(name)) {
      setState(() => _error = _lengthError);
      return null;
    }
    final lower = name.toLowerCase();
    if (_groups.any((g) => g != except && g.name.toLowerCase() == lower)) {
      setState(() => _error = _duplicateError);
      return null;
    }
    return name;
  }

  void _addGroup() {
    final name = _validate(_newCtrl.text);
    if (name == null) return;
    setState(() {
      _groups.add(_GroupSpec(name, 0));
      _newCtrl.clear();
      _editing = -1;
      _pendingDelete = -1;
      _error = '';
    });
  }

  void _startRename(int index) {
    setState(() {
      _editing = index;
      _pendingDelete = -1;
      _error = '';
      _editCtrl.text = _groups[index].name;
    });
  }

  void _saveRename(int index) {
    final name = _validate(_editCtrl.text, except: _groups[index]);
    if (name == null) return;
    setState(() {
      _groups[index].name = name;
      _editing = -1;
      _error = '';
    });
  }

  void _cancelEditing() {
    setState(() {
      _editing = -1;
      _pendingDelete = -1;
      _error = '';
    });
  }

  void _confirmDelete(int index) {
    setState(() {
      _groups.removeAt(index);
      _pendingDelete = -1;
      _editing = -1;
      _error = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '歌单分组',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text),
          ),
          const SizedBox(height: 4),
          Text(
            '分组仅保存在本设备，删除分组不会删除歌单。',
            style: TextStyle(fontSize: 12, height: 1.5, color: c.textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _newCtrl,
                  maxLength: _groupNameMaxLength,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addGroup(),
                  style: TextStyle(fontSize: 14, color: c.text),
                  cursorColor: c.accent,
                  decoration: InputDecoration(
                    hintText: '新分组名称',
                    hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
                    filled: true,
                    fillColor: c.elevated,
                    isDense: true,
                    counterText: '',
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                    border: _border(c.divider),
                    enabledBorder: _border(c.divider),
                    focusedBorder: _border(c.accent, 1.2),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _MiniButton(label: '新建分组', filled: true, onPressed: _addGroup),
            ],
          ),
          for (var i = 0; i < _groups.length; i++) _row(context, i),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 2),
              child: Text(
                _error,
                style: TextStyle(fontSize: 12, color: c.danger),
              ),
            ),
        ],
      ),
    );
  }

  OutlineInputBorder _border(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        borderSide: BorderSide(color: color, width: width),
      );

  Widget _row(BuildContext context, int index) {
    final c = ZtColors.of(context);
    final group = _groups[index];

    if (_editing == index) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _editCtrl,
                autofocus: true,
                maxLength: _groupNameMaxLength,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _saveRename(index),
                style: TextStyle(fontSize: 14, color: c.text),
                cursorColor: c.accent,
                decoration: InputDecoration(
                  hintText: '分组名称',
                  hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
                  filled: true,
                  fillColor: c.elevated,
                  isDense: true,
                  counterText: '',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  border: _border(c.accent, 1.2),
                  enabledBorder: _border(c.accent, 1.2),
                  focusedBorder: _border(c.accent, 1.2),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _MiniButton(label: '保存', filled: true, onPressed: () => _saveRename(index)),
            const SizedBox(width: 6),
            _MiniButton(label: '取消', onPressed: _cancelEditing),
          ],
        ),
      );
    }

    if (_pendingDelete == index) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '删除「${group.name}」？歌单会保留。',
                style: TextStyle(fontSize: 13, height: 1.4, color: c.text),
              ),
            ),
            const SizedBox(width: 8),
            _MiniButton(
              label: '确认删除',
              destructive: true,
              onPressed: () => _confirmDelete(index),
            ),
            const SizedBox(width: 6),
            _MiniButton(label: '取消', onPressed: _cancelEditing),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.elevated,
              borderRadius: BorderRadius.circular(ZtRadii.sm),
              border: Border.all(color: c.divider),
            ),
            child: Icon(Icons.folder_outlined, size: 15, color: c.textSecondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text),
                ),
                Text(
                  '${group.playlistCount} 个歌单',
                  style: TextStyle(fontSize: 11, color: c.textTertiary),
                ),
              ],
            ),
          ),
          _MiniButton(label: '重命名', onPressed: () => _startRename(index)),
          const SizedBox(width: 6),
          _MiniButton(
            label: '删除',
            destructive: true,
            onPressed: () => setState(() {
              _pendingDelete = index;
              _editing = -1;
              _error = '';
            }),
          ),
        ],
      ),
    );
  }
}

class _MiniButton extends StatelessWidget {
  const _MiniButton({
    required this.label,
    required this.onPressed,
    this.filled = false,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final enabled = onPressed != null;
    final Color fg = destructive ? c.danger : (filled ? Colors.white : c.text);
    final Color bg = destructive
        ? c.danger.withValues(alpha: 0.14)
        : (filled ? c.accent : c.elevated);
    return AnimatedOpacity(
      opacity: enabled ? 1.0 : 0.4,
      duration: ZtMotion.effective(context, ZtMotion.fast),
      child: ZtPressable(
        onTap: onPressed,
        pressedScale: 0.96,
        semanticLabel: label,
        hoverColor: c.hover,
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(ZtRadii.sm),
            border: filled && !destructive ? null : Border.all(color: c.divider),
          ),
          child: Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
          ),
        ),
      ),
    );
  }
}
