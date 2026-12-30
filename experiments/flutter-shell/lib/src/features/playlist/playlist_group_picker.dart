import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 演示分组。原仓库的分组存在本设备（`services/playlist-groups.ts`），
/// 迁移到位后这里换成按 ownerId 读取的真实分组列表。
const _demoGroups = ['未分组', '通勤', '夜晚', '学习', '运动', '工作', '助眠'];
const _groupNameMaxLength = 30;

/// 底部「整理歌单分组」面板：单选一个分组，返回分组名；点遮罩关闭返回 null。
Future<String?> showPlaylistGroupPicker(
  BuildContext context, {
  String current = '未分组',
}) {
  final reduced = ZtMotion.reduced(context);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    sheetAnimationStyle: AnimationStyle(
      duration: reduced ? Duration.zero : ZtMotion.medium,
    ),
    builder: (_) => _GroupPickerPanel(current: current),
  );
}

class _GroupPickerPanel extends StatelessWidget {
  const _GroupPickerPanel({required this.current});

  final String current;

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
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 6),
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: c.textTertiary.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '整理歌单分组',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: c.text,
                      ),
                    ),
                  ),
                  Text(
                    '仅保存在本设备',
                    style: TextStyle(fontSize: 11, color: c.textTertiary),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
                child: Column(
                  children: [
                    for (final group in _demoGroups)
                      _PickerRow(
                        label: group,
                        selected: group == current,
                        onTap: () => Navigator.of(context).pop(group),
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

class _PickerRow extends StatelessWidget {
  const _PickerRow({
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
        pressedScale: 0.98,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          decoration: BoxDecoration(
            color: selected ? c.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(ZtRadii.md),
          ),
          child: Row(
            children: [
              Icon(
                selected ? Icons.folder_open : Icons.folder_outlined,
                size: 18,
                color: selected ? c.accent : c.textSecondary,
              ),
              const SizedBox(width: 10),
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
              if (selected)
                Icon(Icons.check_rounded, size: 18, color: c.accent)
              else
                const SizedBox(width: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// 分组管理卡片，对照 `PlaylistGroupsSettings.svelte`：新建 / 重命名 / 两步删除。
/// 状态只在本 Widget 生命周期内，不落存储；接入时由页面负责持久化。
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
    const counts = [5, 12, 8, 6, 9, 3, 4];
    _groups = <_GroupSpec>[
      for (var i = 0; i < _demoGroups.length; i++)
        _GroupSpec(_demoGroups[i], counts[i]),
    ];
  }

  @override
  void dispose() {
    _newCtrl.dispose();
    _editCtrl.dispose();
    super.dispose();
  }

  String _clamped(String value) =>
      value.length > _groupNameMaxLength ? value.substring(0, _groupNameMaxLength) : value;

  void _addGroup() {
    final name = _newCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入分组名称');
      return;
    }
    if (_groups.any((g) => g.name == name)) {
      setState(() => _error = '已存在同名分组');
      return;
    }
    setState(() {
      _groups.add(_GroupSpec(_clamped(name), 0));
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
    final name = _editCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '分组名称不能为空');
      return;
    }
    if (_groups.any((g) => g.name == name && g != _groups[index])) {
      setState(() => _error = '已存在同名分组');
      return;
    }
    setState(() {
      _groups[index].name = _clamped(name);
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
          if (_groups.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (var i = 0; i < _groups.length; i++) _row(context, i),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '还没有分组，先新建一个。',
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
            ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 2),
              child: Text(_error, style: TextStyle(fontSize: 12, color: c.accent)),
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
    final Color fg = destructive ? c.accent : (filled ? Colors.white : c.text);
    final Color bg = destructive
        ? c.accentSoft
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
