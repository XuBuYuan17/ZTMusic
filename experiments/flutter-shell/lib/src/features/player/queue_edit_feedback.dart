import 'package:flutter/material.dart';

import '../../theme/tokens.dart';

/// 队列编辑的浮动提示，样式对齐 `playlist_action_sheet.dart` 里的 `_tip`：
/// floating SnackBar + `elevated` 底色 + `md` 圆角，2 秒自动消失。
/// 祖先没有 `ScaffoldMessenger` 时静默忽略。
void showQueueEditFeedback(BuildContext context, {required String message}) {
  final c = ZtColors.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message, style: TextStyle(fontSize: 13, color: c.text)),
        backgroundColor: c.elevated,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
}

/// 队列编辑的常驻浮动条（对照 Tauri 版 `QueueEditFeedback.svelte` 的 `role="status"` 行）：
/// 一行图标 + 文案，宽度由父级决定，适合叠在队列表顶部或 `Stack` 里。
/// 撤销 / 确认清空等动作按钮由父级另行拼接，本组件只负责呈现。
class QueueEditFeedbackBar extends StatelessWidget {
  const QueueEditFeedbackBar({
    super.key,
    required this.message,
    this.icon,
  });

  final String message;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final leading = icon ?? Icons.check_circle_outline;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.accentSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(leading, size: 15, color: c.accent),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: c.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
