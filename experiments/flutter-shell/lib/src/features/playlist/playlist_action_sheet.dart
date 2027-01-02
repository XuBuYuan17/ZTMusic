import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../state/sidebar_pins_provider.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import 'playlist_dialogs.dart';
import 'playlist_edit_modal.dart';

/// 歌单操作面板，对照 `origin/DEV:src/lib/components/PlaylistActionSheet.svelte`：
/// 顶部封面 + 标题 + 副标题 + 关闭键，下面是分组排列的动作行（普通动作一组、
/// 删除单独一组，组间有分割线）。动作行是 DEV 的样式——纯图标 + 文案、无图标底盒、
/// 无箭头，悬停用 `c.hover`，危险动作（删除）用 `c.danger`。
///
/// [isBiliFolder] 为 true 时隐藏网易云专属的收藏与分享，关闭键语义读作「关闭B站收藏夹」。
/// [onPlay] 给定后封面变成播放按钮（DEV 的 `onPlay`），不给则只展示封面。
///
/// [onRename] / [onDeletePlaylist] 给了就表示「这一项由页面真做」：面板先收起，
/// 再把确认弹窗、请求与提示都交给页面（真实网易云歌单走这条路）。不传时保持原样
/// ——重命名只弹编辑弹窗并提示（演示），删除在面板内确认后提示「已删除（演示）」。
Future<void> showPlaylistActionSheet(
  BuildContext context, {
  required ZtPlaylist playlist,
  bool isBiliFolder = false,
  VoidCallback? onPlay,
  Future<void> Function()? onRename,
  Future<void> Function()? onDeletePlaylist,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final reduced = ZtMotion.reduced(context);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    sheetAnimationStyle: AnimationStyle(
      duration: reduced ? Duration.zero : ZtMotion.medium,
    ),
    builder: (sheetContext) {
      final c = ZtColors.of(sheetContext);
      final label = isBiliFolder ? 'B站收藏夹' : '歌单操作';

      void showTip(String tip) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(tip, style: TextStyle(fontSize: 13, color: c.text)),
              backgroundColor: c.elevated,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(ZtRadii.md),
              ),
              duration: const Duration(seconds: 2),
            ),
          );
      }

      void closeThenTip(String tip) {
        Navigator.of(sheetContext).pop();
        showTip(tip);
      }

      Future<void> handleRename() async {
        // 页面接管（真实歌单）：面板收起后由页面走编辑弹窗 + 真实接口。
        final rename = onRename;
        if (rename != null) {
          Navigator.of(sheetContext).pop();
          await rename();
          return;
        }
        // 对照 PlaylistEditModal.svelte：重命名走编辑弹窗（带出当前名称与简介）。
        final edit = await showPlaylistEditDialog(sheetContext, playlist: playlist);
        if (!sheetContext.mounted || edit == null || edit.name.isEmpty) return;
        closeThenTip('已重命名为「${edit.name}」（演示）');
      }

      Future<void> handleDelete() async {
        // 页面接管（真实歌单）：确认弹窗与删除请求都在页面，避免面板销毁后失效。
        final deletePlaylist = onDeletePlaylist;
        if (deletePlaylist != null) {
          Navigator.of(sheetContext).pop();
          await deletePlaylist();
          return;
        }
        // 对照 DEV ConfirmDialog：confirmText="删除"、danger。
        final confirmed = await showDeleteConfirmDialog(
          sheetContext,
          title: '删除歌单',
          message: '确定删除「${playlist.name}」吗？删除后无法恢复。',
          confirmLabel: '删除',
          danger: true,
        );
        if (!sheetContext.mounted || !confirmed) return;
        closeThenTip('已删除（演示）');
      }

      return _SheetPanel(
        label: label,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 12, 14),
              child: Row(
                children: [
                  _CoverButton(
                    playlist: playlist,
                    onPlay: onPlay,
                    sheetLabel: label,
                  ),
                  const SizedBox(width: 14),
                  Expanded(child: _HeaderMeta(playlist: playlist)),
                  const SizedBox(width: 8),
                  _CloseButton(label: label),
                ],
              ),
            ),
            Divider(height: 1, thickness: 1, color: c.divider),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!isBiliFolder) ...[
                    _ActionRow(
                      icon: Icons.favorite_border,
                      label: '收藏',
                      onTap: () => closeThenTip('已收藏歌单（演示）'),
                    ),
                    _ActionRow(
                      icon: Icons.ios_share,
                      label: '分享歌单',
                      onTap: () => closeThenTip('已复制分享链接（演示）'),
                    ),
                  ],
                  if (!isBiliFolder && playlist.id.trim().isNotEmpty)
                    Consumer(builder: (context, ref, _) {
                      final size = MediaQuery.sizeOf(context);
                      if (shouldUseMobileLayout(
                        width: size.width,
                        height: size.height,
                        isAndroid: ref.watch(platformProvider) == TargetPlatform.android,
                      )) {
                        return const SizedBox.shrink();
                      }
                      final pinned = ref.watch(sidebarPinsProvider).contains(playlist.id);
                      return _ActionRow(
                        icon: pinned ? Icons.push_pin : Icons.push_pin_outlined,
                        label: pinned ? '取消置顶' : '置顶到侧栏',
                        onTap: () {
                          ref.read(sidebarPinsProvider.notifier).toggle(playlist);
                          closeThenTip(pinned ? '已取消置顶' : '已置顶到侧栏');
                        },
                      );
                    }),
                  _ActionRow(
                    icon: Icons.playlist_play,
                    label: '下一首插播',
                    onTap: () => closeThenTip('已加入下一首播放（演示）'),
                  ),
                  _ActionRow(
                    icon: Icons.edit_outlined,
                    label: '重命名',
                    onTap: handleRename,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Divider(height: 1, thickness: 1, color: c.divider),
                  ),
                  _ActionRow(
                    icon: Icons.delete_outline,
                    label: '删除',
                    destructive: true,
                    onTap: handleDelete,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// 顶部封面：DEV 里是 64px 圆角封面，给了 [onPlay] 时叠一个播放按钮（点封面播放）。
class _CoverButton extends StatelessWidget {
  const _CoverButton({
    required this.playlist,
    required this.onPlay,
    required this.sheetLabel,
  });

  final ZtPlaylist playlist;
  final VoidCallback? onPlay;
  final String sheetLabel;

  @override
  Widget build(BuildContext context) {
    final cover = CoverArt(
      colors: playlist.coverColors,
      label: playlist.coverLabel,
      size: 64,
      radius: ZtRadii.sm,
    );
    final play = onPlay;
    if (play == null) return cover;
    return ZtPressable(
      onTap: play,
      semanticLabel: '播放歌单 ${playlist.name}',
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      pressedScale: 0.96,
      child: Stack(
        alignment: Alignment.center,
        children: [
          cover,
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.45),
            ),
            child: const Icon(Icons.play_arrow_rounded, size: 28, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

/// 标题 + 副标题：DEV 标题 18/24 w700，副标题 12 三级文字色。
/// 副标题优先用 `playlist.subtitle`，没有时退回「N 首歌曲」。
class _HeaderMeta extends StatelessWidget {
  const _HeaderMeta({required this.playlist});

  final ZtPlaylist playlist;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final sub = playlist.subtitle.trim();
    final subtitle = sub.isEmpty ? '${playlist.trackCount} 首歌曲' : sub;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          playlist.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 18,
            height: 1.33,
            fontWeight: FontWeight.w700,
            color: c.text,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: c.textTertiary),
        ),
      ],
    );
  }
}

/// 右上角关闭键（对照 DEV `.mobile-choice-done`，语义 `关闭<label>`）。
class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: () => Navigator.of(context).pop(),
      semanticLabel: '关闭$label',
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.94,
      child: SizedBox(
        width: 40,
        height: 40,
        child: Icon(Icons.close_rounded, size: 20, color: c.textSecondary),
      ),
    );
  }
}

class _SheetPanel extends StatelessWidget {
  const _SheetPanel({required this.child, required this.label});

  final Widget child;

  /// 无障碍标签（DEV `aria-label={title}`、`aria-label="关闭<label>"`）。
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Semantics(
      container: true,
      label: label,
      child: Container(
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
              Flexible(
                child: SingleChildScrollView(child: child),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 动作行（对照 DEV `.library-option`）：纯图标 + 文案，无图标底盒、无右箭头；
/// 悬停 `c.hover`；危险动作用 `c.danger`。
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final fg = destructive ? c.danger : c.text;
    final iconColor = destructive ? c.danger : c.textSecondary;
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.985,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 22, color: iconColor),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
