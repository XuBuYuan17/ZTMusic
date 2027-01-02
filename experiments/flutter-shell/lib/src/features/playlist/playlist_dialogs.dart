import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 新建歌单对话框：对照 `origin/DEV:src/lib/components/CreatePlaylistModal.svelte`。
///
/// 标题「新建歌单」+ 名称输入（占位「请输入歌单名称」，最长 30，回车提交）+
/// 「设为隐私歌单」勾选（DEV 默认不勾）+ 取消 / 创建。名称为空时「创建」禁用；
/// 返回去除首尾空格后的歌单名，取消或点遮罩返回 null。
///
/// 注意：`showCreatePlaylistDialog` 只回传名称（保持既有调用方签名），
/// 隐私勾选与 DEV 一样只是表单值，等真实 `/playlist/create` 接入后再随请求发出。
Future<String?> showCreatePlaylistDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (_) => const _CreatePlaylistDialog(),
  );
}

/// 通用危险操作确认对话框，对照 DEV `ConfirmDialog.svelte`：标题 + 说明 +
/// 右下角「取消 / 确认」，确认返回 true，取消或点遮罩返回 false。
///
/// [confirmLabel] 默认「确认」（歌单页删除确认沿用旧文案）；[danger] 为 true 时
/// 确认按钮与图标走 `c.danger`，删除歌单走这条路。
Future<bool> showDeleteConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = '确认',
  bool danger = false,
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
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message ?? '此操作无法撤销，请确认是否继续。',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: c.textSecondary,
                  ),
                ),
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    _DialogButton(
                      label: '取消',
                      onPressed: () => Navigator.of(dialogContext).pop(false),
                    ),
                    const SizedBox(width: 10),
                    _DialogButton(
                      label: confirmLabel,
                      filled: true,
                      danger: danger,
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

/// 对齐 `CreatePlaylistModal.svelte`：名称 + 隐私勾选（默认不勾）+ 取消 / 创建。
/// DEV 的新建弹窗没有标签与简介——标签/简介只在编辑歌单（`PlaylistEditModal`）里。
class _CreatePlaylistDialog extends StatefulWidget {
  const _CreatePlaylistDialog();

  @override
  State<_CreatePlaylistDialog> createState() => _CreatePlaylistDialogState();
}

class _CreatePlaylistDialogState extends State<_CreatePlaylistDialog> {
  static const int _nameMaxLength = 30;

  String _name = '';
  bool _private = false;

  void _onNameChanged(String value) {
    setState(() => _name = value);
  }

  void _submit() {
    final name = _name.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final canCreate = _name.trim().isNotEmpty;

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
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '新建歌单',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                autofocus: true,
                maxLength: _nameMaxLength,
                textInputAction: TextInputAction.done,
                onChanged: _onNameChanged,
                onSubmitted: (_) => _submit(),
                style: TextStyle(fontSize: 15, color: c.text),
                cursorColor: c.accent,
                decoration: InputDecoration(
                  hintText: '请输入歌单名称',
                  hintStyle: TextStyle(fontSize: 15, color: c.textTertiary),
                  filled: true,
                  fillColor: c.elevated,
                  isDense: true,
                  counterText: '',
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: _inputBorder(c.divider),
                  enabledBorder: _inputBorder(c.divider),
                  focusedBorder: _inputBorder(c.accent, 1.2),
                ),
              ),
              const SizedBox(height: 12),
              _PrivacyCheck(
                value: _private,
                onChanged: (value) => setState(() => _private = value),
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

/// 「设为隐私歌单」勾选行（对照 DEV `.library-modal-check`：checkbox + 文案）。
class _PrivacyCheck extends StatelessWidget {
  const _PrivacyCheck({required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: () => onChanged(!value),
      semanticLabel: '设为隐私歌单',
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      hoverColor: c.hover,
      pressedScale: 0.99,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            // 整行都可点，checkbox 自身只负责展示（忽略指针，避免双触发）。
            IgnorePointer(
              child: Checkbox(
                value: value,
                onChanged: (_) {},
                activeColor: c.accent,
                checkColor: Colors.white,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                side: BorderSide(color: c.borderStrong, width: 1.5),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '设为隐私歌单',
              style: TextStyle(fontSize: 13, color: c.text),
            ),
          ],
        ),
      ),
    );
  }
}

OutlineInputBorder _inputBorder(Color color, [double width = 1]) {
  return OutlineInputBorder(
    borderRadius: BorderRadius.circular(ZtRadii.md),
    borderSide: BorderSide(color: color, width: width),
  );
}

/// 弹窗动作键：对照 DEV `.confirm-btn` / `.library-modal-btn`——等宽内边距、
/// 次要键底用 `c.elevated` + 次要文字色，主键用 `c.accent`（危险动作 `c.danger`）。
class _DialogButton extends StatelessWidget {
  const _DialogButton({
    required this.label,
    required this.onPressed,
    this.filled = false,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final enabled = onPressed != null;
    final Color fg;
    if (filled) {
      fg = Colors.white;
    } else {
      fg = c.textSecondary;
    }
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
            color: filled ? (danger ? c.danger : c.accent) : c.elevated,
            borderRadius: BorderRadius.circular(ZtRadii.sm),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}
