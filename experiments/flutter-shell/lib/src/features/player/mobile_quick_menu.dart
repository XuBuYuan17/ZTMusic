import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock_data.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 手持端「快捷菜单」：底部弹出，最高占屏幕高度的 80%。
/// 对照 Tauri 版 `MobileQuickMenu.svelte` 的入口列表与 4 列网格。
Future<void> showMobileQuickMenu(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: AnimationStyle(
      duration: ZtMotion.effective(context, ZtMotion.fast),
      reverseDuration: ZtMotion.effective(context, ZtMotion.fast),
      curve: ZtMotion.standard,
    ),
    builder: (sheetContext) {
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.8;
      // heightFactor: 1 让面板高度贴合内容，宽屏下限制最大宽度并居中。
      return Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
          child: MobileQuickMenu(
            onClose: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      );
    },
  );
}

/// 快捷菜单正文：账号块 + 明暗/设置两个动作 + 「更多页面」4 列网格。
/// 需要放在有界宽度的容器里；可直接嵌进 shell 的浮层，此时传 [onNavigate] / [onClose]。
class MobileQuickMenu extends ConsumerWidget {
  const MobileQuickMenu({super.key, this.onNavigate, this.onClose});

  /// 传入时由宿主处理跳转（参数为条目 id，如 `cloud` / `liked`）；不传则直接切 [activeViewProvider]。
  final ValueChanged<String>? onNavigate;

  /// 跳转后调用，用于收起宿主（bottom sheet / 浮层）。
  final VoidCallback? onClose;

  static const _QuickEntry _settingsEntry = _QuickEntry(
    id: 'settings',
    label: '设置',
    icon: Icons.settings,
    view: ZtView.settings,
  );

  // 顺序对照 MobileQuickMenu.svelte 的 entries（云盘 / 喜欢 / 日推 / 统计 …），
  // Flutter 壳没有可配置的 dock 固定项，直接给出全部快捷入口。
  static const List<_QuickEntry> _entries = <_QuickEntry>[
    _QuickEntry(
      id: 'cloud',
      label: '云盘',
      icon: Icons.cloud_outlined,
      view: ZtView.cloudDisk,
    ),
    _QuickEntry(
      id: 'liked',
      label: '喜欢',
      icon: Icons.favorite_border,
      view: ZtView.liked,
    ),
    _QuickEntry(
      id: 'dailyHistory',
      label: '日推',
      icon: Icons.schedule,
      view: ZtView.dailyHistory,
    ),
    _QuickEntry(
      id: 'listeningStats',
      label: '统计',
      icon: Icons.bar_chart,
      view: ZtView.listeningStats,
    ),
    _QuickEntry(
      id: 'localMusic',
      label: '本地音乐',
      icon: Icons.folder_open,
      view: ZtView.localMusic,
    ),
    _QuickEntry(
      id: 'recent',
      label: '最近播放',
      icon: Icons.history,
      view: ZtView.recent,
    ),
    _QuickEntry(
      id: 'messages',
      label: '通知',
      icon: Icons.forum_outlined,
      view: ZtView.messages,
    ),
    _QuickEntry(
      id: 'about',
      label: '关于',
      icon: Icons.info_outline,
      view: ZtView.about,
    ),
  ];

  void _go(BuildContext context, WidgetRef ref, _QuickEntry entry) {
    final ValueChanged<String>? navigate = onNavigate;
    if (navigate != null) {
      navigate(entry.id);
    } else {
      ref.read(activeViewProvider.notifier).state = entry.view;
      ref.read(openedPlaylistProvider.notifier).state = null;
      ref.read(openedChatProvider.notifier).state = null;
    }
    _dismiss(context);
  }

  /// 优先用宿主的 [onClose]；单独嵌在 bottom sheet 里时收起当前弹层。
  void _dismiss(BuildContext context) {
    final VoidCallback? close = onClose;
    if (close != null) {
      close();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  List<Widget> _gridRows(
    BuildContext context,
    WidgetRef ref,
    ZtView active,
    int unread,
  ) {
    final List<Widget> rows = <Widget>[];
    for (var start = 0; start < _entries.length; start += 4) {
      final List<Widget> cells = <Widget>[];
      for (var col = 0; col < 4; col++) {
        final int i = start + col;
        cells.add(
          Expanded(
            child: i < _entries.length
                ? _EntryTile(
                    entry: _entries[i],
                    active: _entries[i].view == active,
                    badge: _entries[i].id == 'messages' ? unread : 0,
                    onTap: () => _go(context, ref, _entries[i]),
                  )
                : const SizedBox(height: 74),
          ),
        );
      }
      rows.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: cells),
        ),
      );
    }
    return rows;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final active = ref.watch(activeViewProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final unread = ztNotifications.length;

    return _SheetGlass(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DragHandle(color: c.textTertiary),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '快捷菜单',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '跳去其他页面，不打断当前播放',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ZtPressable(
                  onTap: () => _dismiss(context),
                  semanticLabel: '关闭快捷菜单',
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  hoverColor: c.hover,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: c.divider),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 20 + bottomInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _AccountTile(
                    onTap: () => _go(context, ref, _settingsEntry),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _ActionTile(
                          icon: dark
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                          title: '明暗切换',
                          subtitle: dark ? '当前：深色' : '当前：浅色',
                          onTap: () {
                            ref.read(themeModeProvider.notifier).state =
                                dark ? ThemeMode.light : ThemeMode.dark;
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ActionTile(
                          icon: Icons.settings,
                          title: '设置',
                          subtitle: '播放与界面',
                          onTap: () => _go(context, ref, _settingsEntry),
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 16, bottom: 8),
                    child: Text(
                      '更多页面',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: c.textSecondary,
                      ),
                    ),
                  ),
                  ..._gridRows(context, ref, active, unread),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickEntry {
  const _QuickEntry({
    required this.id,
    required this.label,
    required this.icon,
    required this.view,
  });

  final String id;
  final String label;
  final IconData icon;
  final ZtView view;
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: '账号与设置',
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      hoverColor: c.hover,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(ZtRadii.lg),
          border: Border.all(color: c.divider),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[c.accent, c.accent.withValues(alpha: 0.65)],
                ),
              ),
              child: const Text(
                '哲',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          ztProfileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: c.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          ztProfileLevel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: c.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    ztProfileTagline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 20, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: title,
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(ZtRadii.md),
          border: Border.all(color: c.divider),
        ),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(ZtRadii.sm),
              ),
              child: Icon(icon, size: 18, color: c.accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: c.textSecondary),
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

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.active,
    required this.badge,
    required this.onTap,
  });

  final _QuickEntry entry;
  final bool active;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: entry.label,
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: ZtMotion.effective(context, ZtMotion.fast),
                  curve: ZtMotion.standard,
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? c.accentSoft : c.elevated,
                    borderRadius: BorderRadius.circular(ZtRadii.md),
                    border: Border.all(color: active ? c.accent : c.divider),
                  ),
                  child: Icon(
                    entry.icon,
                    size: 20,
                    color: active ? c.accent : c.textSecondary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  entry.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? c.accent : c.text,
                  ),
                ),
              ],
            ),
            if (badge > 0)
              Positioned(top: 0, right: 10, child: _Badge(count: badge)),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 17),
      height: 17,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.accent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          height: 1.1,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// 底部面板的毛玻璃底：只用于内容上方的功能层，圆角顶部。
class _SheetGlass extends StatelessWidget {
  const _SheetGlass({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    const radius = BorderRadius.vertical(top: Radius.circular(ZtRadii.xl));
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surface.withValues(alpha: 0.88),
            borderRadius: radius,
            border: Border.all(color: c.divider),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Center(
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}
