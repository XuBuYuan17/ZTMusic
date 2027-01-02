import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../state/sidebar_pins_provider.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import 'playlist_dialogs.dart';
import 'playlist_edit_modal.dart';

/// 歌单操作面板：收藏 / 分享 / 下一首插播 / 重命名 / 删除。
/// [isBiliFolder] 为 true 时隐藏网易云专属的收藏与分享。
///
/// [onRename] / [onDeletePlaylist] 给了就表示「这一项由页面真做」：面板先收起，
/// 再把确认弹窗、请求与提示都交给页面（真实网易云歌单走这条路）。不传时保持原样
/// ——重命名只弹编辑弹窗并提示（演示），删除在面板内确认后提示「已删除（演示）」。
Future<void> showPlaylistActionSheet(
  BuildContext context, {
  required ZtPlaylist playlist,
  bool isBiliFolder = false,
  Future<void> Function()? onRename,
  Future<void> Function()? onDeletePlaylist,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    builder: (sheetContext) {
      final c = ZtColors.of(sheetContext);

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
        final confirmed = await showDeleteConfirmDialog(
          sheetContext,
          title: '删除歌单',
          message: '确定删除「${playlist.name}」吗？删除后无法恢复。',
        );
        if (!sheetContext.mounted || !confirmed) return;
        closeThenTip('已删除（演示）');
      }

      return _SheetPanel(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
              child: Row(
                children: [
                  CoverArt(
                    colors: playlist.coverColors,
                    label: playlist.coverLabel,
                    size: 52,
                    radius: ZtRadii.md,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isBiliFolder ? 'B站收藏夹' : '歌单操作',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: c.textTertiary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${playlist.trackCount} 首歌曲',
                          style: TextStyle(fontSize: 12, color: c.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.divider),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Column(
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
                      )) return const SizedBox.shrink();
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
                  Divider(height: 1, color: c.divider),
                  _ActionRow(
                    icon: Icons.delete_outline,
                    label: '删除',
                    destructive: true,
                    onTap: handleDelete,
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: c.divider),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: ZtPressable(
                onTap: () => Navigator.of(sheetContext).pop(),
                borderRadius: BorderRadius.circular(ZtRadii.md),
                hoverColor: c.hover,
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    '取消',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _SheetPanel extends StatelessWidget {
  const _SheetPanel({required this.child});

  final Widget child;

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
            Flexible(
              child: SingleChildScrollView(child: child),
            ),
          ],
        ),
      ),
    );
  }
}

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
    final fg = destructive ? c.accent : c.text;
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.98,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: destructive ? c.accentSoft : c.elevated,
                borderRadius: BorderRadius.circular(ZtRadii.md),
              ),
              child: Icon(icon, size: 18, color: fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}
