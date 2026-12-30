import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

const _tagOptions = ['流行', '摇滚', '民谣', '电子', '轻音乐', '二次元', '说唱', '爵士'];

/// 新建歌单对话框：返回去除首尾空格后的歌单名，取消返回 null。
Future<String?> showCreatePlaylistDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (_) => const _CreatePlaylistDialog(),
  );
}

/// 通用危险操作确认对话框：确认返回 true，取消或点遮罩返回 false。
Future<bool> showDeleteConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final c = ZtColors.of(dialogContext);
      return Dialog(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ZtRadii.xl),
          side: BorderSide(color: c.divider),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: c.accentSoft,
                      ),
                      child: Icon(Icons.delete_outline, size: 18, color: c.accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: c.text,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  message ?? '此操作无法撤销，请确认是否继续。',
                  style: TextStyle(fontSize: 13, height: 1.5, color: c.textSecondary),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _PressButton(
                      label: '取消',
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                    ),
                    const SizedBox(width: 8),
                    _PressButton(
                      label: '确认',
                      filled: true,
                      onPressed: () => Navigator.of(dialogContext).pop(true),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  return result ?? false;
}

class _CreatePlaylistDialog extends StatefulWidget {
  const _CreatePlaylistDialog();

  @override
  State<_CreatePlaylistDialog> createState() => _CreatePlaylistDialogState();
}

class _CreatePlaylistDialogState extends State<_CreatePlaylistDialog> {
  final Set<String> _selectedTags = <String>{};
  String _name = '';
  bool _private = true;
  bool _dirty = false;

  void _onNameChanged(String value) {
    setState(() {
      _name = value;
      _dirty = true;
    });
  }

  void _submit() {
    final name = _name.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final trimmed = _name.trim();
    final canCreate = trimmed.isNotEmpty;

    return Dialog(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        side: BorderSide(color: c.divider),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '新建歌单',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                autofocus: true,
                maxLength: 30,
                textInputAction: TextInputAction.done,
                onChanged: _onNameChanged,
                onSubmitted: (_) => _submit(),
                style: TextStyle(fontSize: 15, color: c.text),
                cursorColor: c.accent,
                decoration: InputDecoration(
                  hintText: '给歌单起个名字',
                  hintStyle: TextStyle(fontSize: 15, color: c.textTertiary),
                  filled: true,
                  fillColor: c.elevated,
                  isDense: true,
                  counterText: '',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ZtRadii.md),
                    borderSide: BorderSide(color: c.divider),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ZtRadii.md),
                    borderSide: BorderSide(color: c.divider),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(ZtRadii.md),
                    borderSide: BorderSide(color: c.accent, width: 1.2),
                  ),
                ),
              ),
              if (trimmed.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Text(
                    '歌单名不能为空',
                    style: TextStyle(
                      fontSize: 11,
                      color: _dirty ? c.accent : c.textTertiary,
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Text(
                '添加标签（可选）',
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
                  for (final tag in _tagOptions)
                    _TagChip(
                      label: tag,
                      selected: _selectedTags.contains(tag),
                      onTap: () => setState(() {
                        if (!_selectedTags.remove(tag)) _selectedTags.add(tag);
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
                            '新建后设为私密歌单',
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
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _PressButton(
                    label: '取消',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  _PressButton(
                    label: '创建',
                    filled: true,
                    onPressed: canCreate ? _submit : null,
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

class _TagChip extends StatelessWidget {
  const _TagChip({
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
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.elevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? c.accent : c.divider),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? c.accent : c.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _PressButton extends StatelessWidget {
  const _PressButton({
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
        borderRadius: BorderRadius.circular(ZtRadii.md),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: filled ? c.accent : c.elevated,
            borderRadius: BorderRadius.circular(ZtRadii.md),
            border: filled ? null : Border.all(color: c.divider),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: filled ? Colors.white : c.text,
            ),
          ),
        ),
      ),
    );
  }
}
