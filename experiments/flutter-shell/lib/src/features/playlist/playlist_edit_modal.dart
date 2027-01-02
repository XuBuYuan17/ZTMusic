import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import 'playlist_group_picker.dart';

const _nameMaxLength = 30;
const _descMaxLength = 1000;
const _demoTags = ['流行', '摇滚', '民谣', '电子', '轻音乐', '二次元', '说唱', '爵士'];

/// 编辑歌单的结果记录。原仓库把改名与改简介拆成两个独立端点，
/// 这里一次性回传，由调用方用 [nameChanged] / [descriptionChanged] 决定是否只发改过的字段。
class ZtPlaylistEdit {
  const ZtPlaylistEdit({
    required this.name,
    required this.description,
    required this.tags,
    required this.isPrivate,
    required this.initialName,
    required this.initialDescription,
    this.groups = const <String>[],
    this.initialGroups = const <String>[],
    this.original,
  });

  final String name;
  final String description;
  final List<String> tags;
  final bool isPrivate;

  /// 打开弹窗时的原值，用于 diff。
  final String initialName;
  final String initialDescription;

  /// 勾选的本地分组与打开时的原值（对照 DEV `PlaylistEditModal` 的 `groups` /
  /// `initialGroups`，保存时只写「变过」的分组成员关系）。
  final List<String> groups;
  final List<String> initialGroups;

  /// 被编辑的歌单；新建时为 null。
  final ZtPlaylist? original;

  bool get isNew => original == null;
  bool get nameChanged => name != initialName;
  bool get descriptionChanged => description != initialDescription;

  /// 本地分组选择是否变过（顺序无关）。
  bool get groupsChanged =>
      groups.length != initialGroups.length ||
      groups.any((group) => !initialGroups.contains(group));

  /// 并回歌单模型：与 [descriptionChanged] 同一套 diff 语义——简介改过（含清空成
  /// 空串）就按编辑结果写回 `subtitle`，未改则保留原副标题，其余字段不变。
  ZtPlaylist applyTo(ZtPlaylist playlist) {
    return ZtPlaylist(
      id: playlist.id,
      name: name,
      subtitle: descriptionChanged ? description : playlist.subtitle,
      trackCount: playlist.trackCount,
      coverColors: playlist.coverColors,
      coverLabel: playlist.coverLabel,
      tracks: playlist.tracks,
    );
  }
}

/// 编辑 / 新建歌单弹窗：名称、简介、标签、私密开关；编辑现有歌单时还带
/// 「本地分组」多选（对照 `origin/DEV:src/lib/components/PlaylistEditModal.svelte`）。
/// 取消或点遮罩返回 null；确定返回 [ZtPlaylistEdit]（名称为空时不提交，只在表单内提示）。
///
/// [playlist] 为 null 表示新建。演示数据阶段 `ZtPlaylist` 没有独立的 description 字段，
/// 编辑现有歌单时用 `subtitle` 回填简介。
/// [assignedGroups] / [groupOptions] 决定「本地分组」的初始勾选与可选项，默认取演示分组
/// 且都不勾选（真实分组按账号存本设备，接入后由调用方传入）。
Future<ZtPlaylistEdit?> showPlaylistEditDialog(
  BuildContext context, {
  ZtPlaylist? playlist,
  List<String> assignedGroups = const <String>[],
  List<String> groupOptions = ztLocalPlaylistGroups,
}) {
  return showDialog<ZtPlaylistEdit>(
    context: context,
    builder: (_) => _PlaylistEditDialog(
      playlist: playlist,
      assignedGroups: assignedGroups,
      groupOptions: groupOptions,
    ),
  );
}

InputDecoration _fieldDecoration(
  BuildContext context, {
  required String hint,
}) {
  final c = ZtColors.of(context);
  OutlineInputBorder outline(Color color, [double width = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZtRadii.md),
        borderSide: BorderSide(color: color, width: width),
      );
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
    filled: true,
    fillColor: c.elevated,
    isDense: true,
    counterText: '',
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: outline(c.divider),
    enabledBorder: outline(c.divider),
    focusedBorder: outline(c.accent, 1.2),
  );
}

class _PlaylistEditDialog extends StatefulWidget {
  const _PlaylistEditDialog({
    this.playlist,
    required this.assignedGroups,
    required this.groupOptions,
  });

  final ZtPlaylist? playlist;
  final List<String> assignedGroups;
  final List<String> groupOptions;

  @override
  State<_PlaylistEditDialog> createState() => _PlaylistEditDialogState();
}

class _PlaylistEditDialogState extends State<_PlaylistEditDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _descCtrl;
  late final Set<String> _tags;
  late final Set<String> _groups;
  late final String _initialName;
  late final String _initialDescription;
  late bool _private;
  bool _nameInvalid = false;

  @override
  void initState() {
    super.initState();
    final source = widget.playlist;
    _initialName = source?.name ?? '';
    _initialDescription = source?.subtitle ?? '';
    _nameCtrl = TextEditingController(text: _initialName);
    _descCtrl = TextEditingController(text: _initialDescription);
    _tags = <String>{};
    _groups = <String>{
      for (final group in widget.groupOptions)
        if (widget.assignedGroups.contains(group)) group,
    };
    // 新建（演示）默认私密；DEV 的 `showCreatePlaylistDialog` 按 CreatePlaylistModal
    // 默认不勾隐私，两者各按自己的对照组件保留。
    _private = source == null;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      if (!_nameInvalid) setState(() => _nameInvalid = true);
      return;
    }
    Navigator.of(context).pop(
      ZtPlaylistEdit(
        name: name,
        description: _descCtrl.text.trim(),
        tags: _tags.toList(),
        isPrivate: _private,
        initialName: _initialName,
        initialDescription: _initialDescription,
        groups: <String>[
          for (final group in widget.groupOptions)
            if (_groups.contains(group)) group,
        ],
        initialGroups: <String>[
          for (final group in widget.groupOptions)
            if (widget.assignedGroups.contains(group)) group,
        ],
        original: widget.playlist,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final isNew = widget.playlist == null;

    return Dialog(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        side: BorderSide(color: c.divider),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isNew ? '新建歌单' : '编辑歌单',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '名称',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                maxLength: _nameMaxLength,
                maxLines: 1,
                textInputAction: TextInputAction.done,
                onChanged: (_) {
                  if (_nameInvalid) setState(() => _nameInvalid = false);
                },
                onSubmitted: (_) => _submit(),
                style: TextStyle(fontSize: 15, color: c.text),
                cursorColor: c.accent,
                decoration: _fieldDecoration(context, hint: '歌单名称'),
              ),
              if (_nameInvalid)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Text(
                    '歌单名称不能为空',
                    style: TextStyle(fontSize: 11, color: c.danger),
                  ),
                ),
              const SizedBox(height: 14),
              Text(
                '简介（可留空）',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _descCtrl,
                maxLength: _descMaxLength,
                minLines: 2,
                maxLines: 5,
                style: TextStyle(fontSize: 14, color: c.text),
                cursorColor: c.accent,
                decoration: _fieldDecoration(context, hint: '这个歌单想放点什么'),
              ),
              if (!isNew) ...[
                const SizedBox(height: 14),
                _LocalGroupsField(
                  options: widget.groupOptions,
                  selected: _groups,
                  onToggle: (group) => setState(() {
                    if (!_groups.remove(group)) _groups.add(group);
                  }),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                '标签（可选）',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final tag in _demoTags)
                    _TagToggle(
                      label: tag,
                      selected: _tags.contains(tag),
                      onTap: () => setState(() {
                        if (!_tags.remove(tag)) _tags.add(tag);
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                decoration: BoxDecoration(
                  color: c.elevated,
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  border: Border.all(color: c.divider),
                ),
                child: Row(
                  children: [
                    Icon(Icons.lock_outline, size: 18, color: c.textSecondary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '私密歌单',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: c.text,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '仅自己可见',
                            style: TextStyle(fontSize: 11, color: c.textTertiary),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: _private,
                      onChanged: (value) => setState(() => _private = value),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _DialogButton(
                    label: '取消',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 10),
                  _DialogButton(
                    label: isNew ? '创建' : '保存',
                    filled: true,
                    onPressed: _submit,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 本地分组多选（对照 DEV `PlaylistEditModal` 的 `fieldset.playlist-edit-groups`）：
/// 图例「本地分组」、多选 checkbox 行，没有分组时给「可在设置中创建分组，仅保存在本设备。」。
class _LocalGroupsField extends StatelessWidget {
  const _LocalGroupsField({
    required this.options,
    required this.selected,
    required this.onToggle,
  });

  final List<String> options;
  final Set<String> selected;
  final ValueChanged<String> onToggle;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '本地分组',
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
          if (options.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '可在设置中创建分组，仅保存在本设备。',
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            )
          else
            for (final group in options)
              _GroupCheckRow(
                label: group,
                selected: selected.contains(group),
                onTap: () => onToggle(group),
              ),
        ],
      ),
    );
  }
}

/// 本地分组勾选行（整行可点；checkbox 只负责展示，避免双触发）。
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
    return ZtPressable(
      onTap: onTap,
      pressedScale: 0.99,
      semanticLabel: '本地分组 $label',
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      hoverColor: c.hover,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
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
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: c.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TagToggle extends StatelessWidget {
  const _TagToggle({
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
      pressedScale: 0.95,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.elevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? c.accent : c.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 14, color: c.accent),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? c.accent : c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DialogButton extends StatelessWidget {
  const _DialogButton({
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
