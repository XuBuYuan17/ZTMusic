import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 头像渐变兜底色（与 `social_preview.dart` 的取色思路一致：无网络图时用双色渐变）。
const _avatarGradients = <List<Color>>[
  <Color>[Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
  <Color>[Color(0xFF3AA6A0), Color(0xFF143D4A)],
  <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  <Color>[Color(0xFFD98A3D), Color(0xFF3F2A14)],
  <Color>[Color(0xFF6E8FBF), Color(0xFF1F2C44)],
];

/// 按用户名取一组稳定渐变，同名用户始终是同一个头像色。
List<Color> _avatarColorsFor(String name) {
  if (name.isEmpty) return _avatarGradients.first;
  var sum = 0;
  for (final unit in name.runes) {
    sum += unit;
  }
  return _avatarGradients[sum % _avatarGradients.length];
}

/// 关注弹窗（对照 Tauri 版 `FollowDialog.svelte` 的圆角 Dialog、社交眉标与头像渐变圆，做演示版）：
/// 本地切换关注态，[showFollowDialog] 确定时返回当前关注态，取消或点遮罩返回 null。
Future<bool?> showFollowDialog(
  BuildContext context, {
  required String userName,
  bool initialFollowed = false,
}) {
  return showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.55),
    builder: (_) => _FollowDialog(
      userName: userName,
      initialFollowed: initialFollowed,
    ),
  );
}

class _FollowDialog extends StatefulWidget {
  const _FollowDialog({
    required this.userName,
    required this.initialFollowed,
  });

  final String userName;
  final bool initialFollowed;

  @override
  State<_FollowDialog> createState() => _FollowDialogState();
}

class _FollowDialogState extends State<_FollowDialog> {
  late bool _following = widget.initialFollowed;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    // 按 rune 取首个码点，避免把 emoji 代理对截成半个字符
    final label = widget.userName.isNotEmpty
        ? String.fromCharCode(widget.userName.runes.first)
        : '友';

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
              Text(
                '社交',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: c.textTertiary,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  CoverArt(
                    colors: _avatarColorsFor(widget.userName),
                    label: label,
                    size: 56,
                    radius: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.userName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _following ? '已关注，会看到 TA 的听歌动态' : '关注后可看到 TA 的听歌动态',
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: c.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _FollowToggle(
                following: _following,
                onTap: () => setState(() => _following = !_following),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _DialogButton(
                    label: '取消',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  _DialogButton(
                    label: '确定',
                    filled: true,
                    onPressed: () => Navigator.of(context).pop(_following),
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

/// 关注 / 已关注切换胶囊：accent 填充表示待关注，accentSoft 描边表示已关注（点一下即本地互切）。
class _FollowToggle extends StatelessWidget {
  const _FollowToggle({required this.following, required this.onTap});

  final bool following;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      pressedScale: 0.97,
      semanticLabel: following ? '取消关注' : '关注',
      borderRadius: BorderRadius.circular(ZtRadii.md),
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: following ? c.accentSoft : c.accent,
          borderRadius: BorderRadius.circular(ZtRadii.md),
          border: Border.all(color: following ? c.accent : Colors.transparent),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              following ? Icons.check : Icons.person_outline,
              size: 17,
              color: following ? c.accent : Colors.white,
            ),
            const SizedBox(width: 6),
            Text(
              following ? '已关注' : '关注',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: following ? c.accent : Colors.white,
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
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onPressed,
      pressedScale: 0.96,
      semanticLabel: label,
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
    );
  }
}
