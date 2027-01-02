import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 歌单页级状态。对照 DEV `PlaylistStatus.svelte` 的 variant：
/// - `loading`：详情未到（「正在打开歌单 / 同步封面、介绍与歌曲信息」）
/// - `waiting`：详情已到、曲目还在补（紧凑条，「正在准备歌曲列表 / 歌单信息已就绪」）
/// - `empty`：没有详情（「没有找到详情信息」）
/// - `error`：整页失败或追加失败，带重试 / 重新登录 / 返回
enum PlaylistStatusKind { loading, waiting, empty, error }

/// 歌单状态块：只负责呈现，重试 / 返回 / 重新登录都是页面传进来的动作。
class PlaylistStatus extends StatelessWidget {
  const PlaylistStatus({
    super.key,
    required this.kind,
    this.message,
    this.detail,
    this.onRetry,
    this.retrying = false,
    this.onBack,
    this.onOpenLogin,
  });

  final PlaylistStatusKind kind;

  /// loading / waiting 时是主标题，empty / error 时是那一行说明文案。
  final String? message;

  /// 次要说明；empty / error 留空则只显示 [message]。
  final String? detail;

  /// 非空时 error 态才出现重试按钮。
  final VoidCallback? onRetry;

  /// 重试进行中：按钮转圈并禁用。
  final bool retrying;

  /// 非空时空态 / 错误态出现「返回」。
  final VoidCallback? onBack;

  /// 非空时错误态出现「重新登录」（DEV：推荐页登录验证失败时才有）。
  final VoidCallback? onOpenLogin;

  @override
  Widget build(BuildContext context) {
    return switch (kind) {
      PlaylistStatusKind.loading => _buildLoading(context, compact: false),
      PlaylistStatusKind.waiting => _buildLoading(context, compact: true),
      PlaylistStatusKind.empty => _buildEmpty(context),
      PlaylistStatusKind.error => _buildError(context),
    };
  }

  /// loading / waiting 走单行紧凑条（对照 svelte 的 playlist-loading-status）：转圈 + 主副标题。
  Widget _buildLoading(BuildContext context, {required bool compact}) {
    final c = ZtColors.of(context);
    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: _panelDecoration(c),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2, color: c.accent),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  message ?? (compact ? '正在准备歌曲列表' : '正在打开歌单'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  detail ?? (compact ? '歌单信息已就绪' : '同步封面、介绍与歌曲信息'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: c.textTertiary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (ZtMotion.reduced(context)) return row;
    return _fadeSlide(context, row);
  }

  /// empty / error 走居中大块（对照 svelte 的 detail-state）。
  Widget _buildEmpty(BuildContext context) {
    final c = ZtColors.of(context);
    return _centered(
      context,
      icon: Icons.library_music_outlined,
      iconColor: c.textTertiary,
      iconBg: c.hover,
      text: message ?? '没有找到详情信息',
      detail: detail,
      actions: _actions(back: onBack),
    );
  }

  Widget _buildError(BuildContext context) {
    final c = ZtColors.of(context);
    return _centered(
      context,
      icon: Icons.error_outline,
      iconColor: c.accent,
      iconBg: c.accentSoft,
      text: message ?? '歌单打开失败',
      detail: detail,
      actions: _actions(
        login: onOpenLogin,
        retry: onRetry,
        back: onBack,
      ),
    );
  }

  /// 状态块的动作行：`重新登录` / `重试` / `返回`（对照 `.detail-state button` 的顺序）。
  List<Widget> _actions({
    VoidCallback? login,
    VoidCallback? retry,
    VoidCallback? back,
  }) {
    final buttons = <Widget>[
      if (login != null) _RetryButton(label: '重新登录', retrying: false, onPressed: login),
      if (retry != null) _RetryButton(retrying: retrying, onPressed: retry),
      if (back != null) _RetryButton(label: '返回', retrying: false, onPressed: back),
    ];
    if (buttons.isEmpty) return const <Widget>[];
    return <Widget>[
      Wrap(
        spacing: 10,
        runSpacing: 10,
        alignment: WrapAlignment.center,
        children: buttons,
      ),
    ];
  }

  Widget _centered(
    BuildContext context, {
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String text,
    String? detail,
    List<Widget> actions = const <Widget>[],
  }) {
    final c = ZtColors.of(context);
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 260),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      alignment: Alignment.center,
      decoration: _panelDecoration(c),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
            child: Icon(icon, size: 26, color: iconColor),
          ),
          const SizedBox(height: 14),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: c.text,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 6),
            Text(
              detail,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.5, color: c.textSecondary),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 18),
            ...actions,
          ],
        ],
      ),
    );
  }
}

/// 对照 svelte 的 `color-mix(bg-elevated 66%, transparent)` + border 的浮起块。
BoxDecoration _panelDecoration(ZtColors c) => BoxDecoration(
      color: c.elevated.withValues(alpha: 0.66),
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      border: Border.all(color: c.divider),
    );

/// loading 条的入场：淡入 + 8px 上移，时长走 `ZtMotion.medium`。
Widget _fadeSlide(BuildContext context, Widget content) {
  return TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0.0, end: 1.0),
    duration: ZtMotion.effective(context, ZtMotion.medium),
    curve: ZtMotion.emphasized,
    builder: (context, value, child) => Opacity(
      opacity: value,
      child: Transform.translate(
        offset: Offset(0, (1 - value) * 8),
        child: child,
      ),
    ),
    child: content,
  );
}

/// 状态动作按钮：胶囊描边样式，`retrying` 时换小转圈并禁用点击（对齐 svelte 的「正在重试…」）。
class _RetryButton extends StatelessWidget {
  const _RetryButton({
    required this.retrying,
    required this.onPressed,
    this.label = '重试',
  });

  final bool retrying;
  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final String text = retrying ? '正在重试…' : label;
    return AnimatedOpacity(
      opacity: retrying ? 0.6 : 1.0,
      duration: ZtMotion.effective(context, ZtMotion.fast),
      child: ZtPressable(
        onTap: retrying ? null : onPressed,
        semanticLabel: text,
        pressedScale: 0.96,
        hoverColor: c.active,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: c.accentSoft,
            borderRadius: BorderRadius.circular(ZtRadii.lg),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (retrying) ...[
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: c.accent,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Text(
                text,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
