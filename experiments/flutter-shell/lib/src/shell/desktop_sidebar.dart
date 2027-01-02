import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../state/account_providers.dart';
import '../state/providers.dart';
import '../state/sidebar_pins_provider.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/brand_icon.dart';
import '../widgets/pressable.dart';
import 'sidebar_controller.dart';

export 'sidebar_controller.dart' show sidebarLabelOpacity;

/// PC 外壳左侧导航栏。
///
/// 对照原版 `src/lib/components/Sidebar.svelte` 与 `src/styles/shell.css`：
/// - 展开态 `--sidebar-w` 260px（窗口 <1280 时 236px），折叠态 `--sidebar-collapsed-w` 68px；
/// - 顶部品牌块（头像/应用图标 + 「哲听」）点击伸缩侧栏；
/// - 两组「资料库」「设置」分组标题，折叠态退化为 1px 分隔线（第一组隐藏）；
/// - 高亮块按选中项的实际布局位置/高度落位（280ms `ease-out-expo`，reduced-motion 瞬切）；
/// - 通知角标按未读数显示（`notificationUnreadProvider`，0 时不显示）；
/// - 「退出登录」仅登录后出现，点击弹出确认框后登出。
class DesktopSidebar extends ConsumerStatefulWidget {
  const DesktopSidebar({
    super.key,
    required this.collapsed,
    required this.onToggleCollapsed,
    this.onOpenDrawer,
  }) : _drawer = false;

  const DesktopSidebar.drawer({super.key, required VoidCallback onClose})
      : _drawer = true,
        collapsed = false,
        onOpenDrawer = null,
        onToggleCollapsed = onClose;

  final bool _drawer;
  final bool collapsed;
  final VoidCallback onToggleCollapsed;
  final VoidCallback? onOpenDrawer;

  static const collapsedWidth = SidebarController.collapsedWidth;
  static const expandedWidth = SidebarController.expandedWidth;
  static const narrowExpandedWidth = SidebarController.narrowExpandedWidth;
  static const widthFor = SidebarController.widthFor;

  @override
  ConsumerState<DesktopSidebar> createState() => _DesktopSidebarState();
}

enum _SidebarAction { nav, drawer, toggleTheme, logout }

class _SidebarItem {
  const _SidebarItem({
    required this.id,
    required this.icon,
    required this.title,
    required this.action,
    this.subtitle,
    this.view,
    this.badge = false,
    this.accent = false,
  });

  final String id;
  final IconData icon;
  final String title;
  final String? subtitle;
  final _SidebarAction action;
  final ZtView? view;
  final bool badge;
  final bool accent;
}

class _DesktopSidebarState extends ConsumerState<DesktopSidebar> {
  /// `.nav-item` min-height
  static const double _itemHeight = 44;

  /// `.nav-pill` 基础高度（用于按选中项高度等比缩放）。
  static const double _pillBaseHeight = 44;

  final GlobalKey _stackKey = GlobalKey();
  final Map<String, GlobalKey> _itemKeys = <String, GlobalKey>{};

  double _pillTop = 0;
  double _pillHeight = _pillBaseHeight;
  String? _pressedItem;
  bool _pillReady = false;

  GlobalKey _itemKey(String id) => _itemKeys.putIfAbsent(id, () => GlobalKey());

  void _go(ZtView view, {ZtPlaylist? playlist}) {
    ref.read(activeViewProvider.notifier).state = view;
    ref.read(openedPlaylistProvider.notifier).state = playlist;
    ref.read(openedChatProvider.notifier).state = null;
    if (widget._drawer) widget.onToggleCollapsed();
  }

  void _toggleTheme() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    ref.read(themeModeProvider.notifier).state =
        dark ? ThemeMode.light : ThemeMode.dark;
  }

  Future<void> _showLogoutConfirm() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final c = ZtColors.of(dialogContext);
        return Dialog(
          backgroundColor: c.surface,
          surfaceTintColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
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
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.accentSoft,
                        ),
                        child: Icon(Icons.logout, size: 18, color: c.accent),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '退出登录',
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
                    '确定要退出当前账号吗？',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      ZtPressable(
                        borderRadius: BorderRadius.circular(ZtRadii.sm),
                        onTap: () => Navigator.of(dialogContext).pop(false),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          child: Text(
                            '取消',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: c.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ZtPressable(
                        borderRadius: BorderRadius.circular(ZtRadii.sm),
                        onTap: () => Navigator.of(dialogContext).pop(true),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: c.accent,
                            borderRadius: BorderRadius.circular(ZtRadii.sm),
                          ),
                          child: const Text(
                            '退出',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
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
    if (confirmed == true && mounted) {
      await ref.read(accountProvider.notifier).logout();
    }
  }

  void _onItemTap(_SidebarItem item) {
    switch (item.action) {
      case _SidebarAction.nav:
        final view = item.view;
        if (view != null) _go(view);
      case _SidebarAction.drawer:
        widget.onOpenDrawer?.call();
      case _SidebarAction.toggleTheme:
        _toggleTheme();
      case _SidebarAction.logout:
        _showLogoutConfirm();
    }
  }

  List<_SidebarItem> _libraryItems() => <_SidebarItem>[
        const _SidebarItem(
          id: 'library',
          icon: Icons.home_outlined,
          title: '资料库',
          action: _SidebarAction.nav,
          view: ZtView.library,
        ),
        const _SidebarItem(
          id: 'explore',
          icon: Icons.explore_outlined,
          title: '发现',
          action: _SidebarAction.nav,
          view: ZtView.explore,
        ),
        const _SidebarItem(
          id: 'search',
          icon: Icons.search,
          title: '搜索',
          action: _SidebarAction.nav,
          view: ZtView.search,
        ),
        const _SidebarItem(
          id: 'recent',
          icon: Icons.history,
          title: '最近播放',
          action: _SidebarAction.nav,
          view: ZtView.recent,
        ),
        const _SidebarItem(
          id: 'localMusic',
          icon: Icons.music_note_outlined,
          title: '本地音乐',
          action: _SidebarAction.nav,
          view: ZtView.localMusic,
        ),
        const _SidebarItem(
          id: 'messages',
          icon: Icons.chat_bubble_outline,
          title: '通知',
          subtitle: '新歌与音乐分享',
          action: _SidebarAction.nav,
          view: ZtView.messages,
          badge: true,
        ),
      ];

  List<_SidebarItem> _settingsItems(bool dark, bool loggedIn) => <_SidebarItem>[
        _SidebarItem(
          id: 'theme',
          icon: dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
          title: '切换主题',
          action: _SidebarAction.toggleTheme,
        ),
        const _SidebarItem(
          id: 'settings',
          icon: Icons.settings_outlined,
          title: '设置',
          action: _SidebarAction.nav,
          view: ZtView.settings,
        ),
        const _SidebarItem(
          id: 'about',
          icon: Icons.info_outline,
          title: '关于',
          action: _SidebarAction.nav,
          view: ZtView.about,
        ),
        if (loggedIn)
          const _SidebarItem(
            id: 'logout',
            icon: Icons.logout,
            title: '退出登录',
            action: _SidebarAction.logout,
            accent: true,
          ),
      ];

  void _scheduleSync(String? activeId) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncPill(activeId));
  }

  /// 对照原版 `syncPill`：高亮块跟选中项的实际 offsetTop / offsetHeight 走。
  void _syncPill(String? activeId) {
    if (!mounted) return;
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox = activeId == null
        ? null
        : _itemKeys[activeId]?.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null ||
        itemBox == null ||
        !stackBox.hasSize ||
        !itemBox.hasSize) {
      if (_pillReady) setState(() => _pillReady = false);
      return;
    }
    final Offset offset =
        itemBox.localToGlobal(Offset.zero, ancestor: stackBox);
    final double top = offset.dy;
    final double height = itemBox.size.height;
    if (_pillReady && _pillTop == top && _pillHeight == height) return;
    setState(() {
      _pillTop = top;
      _pillHeight = height;
      _pillReady = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final active = ref.watch(activeViewProvider);
    final account = ref.watch(accountProvider);
    final int unread = ref.watch(notificationUnreadProvider);
    final bool collapsed = widget.collapsed;
    final double expandedWidth = widget._drawer
        ? 320
        : DesktopSidebar.widthFor(
            collapsed: false,
            windowWidth: MediaQuery.sizeOf(context).width,
          );

    final pins = ref.watch(sidebarPlaylistsProvider);
    final openedId = ref.watch(openedPlaylistProvider.select((p) => p?.id));
    final libraryItems = _libraryItems();
    final settingsItems = _settingsItems(dark, account.loggedIn);
    _SidebarItem? activeItem;
    for (final item in <_SidebarItem>[...libraryItems, ...settingsItems]) {
      if (item.view != null && item.view == active) {
        activeItem = item;
        break;
      }
    }
    final String? activeId = activeItem?.id;
    if (activeId != null) _scheduleSync(activeId);

    return SidebarTransition(
      collapsed: collapsed,
      expandedWidth: expandedWidth,
      builder: (progress, labelOpacity) {
        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                c.resolve(
                  dark: const Color(0xF51E1E20),
                  light: const Color(0xF5F9F8F5),
                ),
                c.resolve(
                  dark: const Color(0xF0141416),
                  light: const Color(0xEBF0EEE9),
                ),
              ],
            ),
            borderRadius: const BorderRadius.horizontal(
              right: Radius.circular(ZtRadii.lg),
            ),
            border: Border.all(color: c.divider),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: c.resolve(
                  dark: const Color(0x3D000000),
                  light: const Color(0x0A141416),
                ),
                blurRadius: 20,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (widget._drawer)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
                  child: Row(
                    children: [
                      const ZtBrandIcon(size: 32),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text('哲听', style: TextStyle(
                          color: c.text, fontSize: 16, fontWeight: FontWeight.w700,
                        )),
                      ),
                      IconButton(
                        tooltip: '关闭侧拉面板',
                        onPressed: widget.onToggleCollapsed,
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                )
              else
                _brand(c, account, collapsed, progress, labelOpacity),
              if (widget.onOpenDrawer != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: _item(
                    c,
                    const _SidebarItem(
                      id: 'drawer',
                      icon: Icons.menu_rounded,
                      title: '打开侧拉面板',
                      action: _SidebarAction.drawer,
                    ),
                    false, progress, labelOpacity, unread, expandedWidth,
                  ),
                ),
              Expanded(
                child: TooltipTheme(
                  data: TooltipThemeData(
                    preferBelow: false,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: c.elevated,
                      borderRadius: BorderRadius.circular(ZtRadii.sm),
                      border: Border.all(color: c.divider),
                      boxShadow: ZtShadows.md(dark: dark),
                    ),
                    textStyle: TextStyle(
                      color: c.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                    child: Stack(
                      key: _stackKey,
                      children: <Widget>[
                        if (_pillReady)
                          _SelectionPill(
                            top: _pillTop,
                            height: _pillHeight,
                            colors: c,
                          ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _groupLabel(c, '资料库',
                                progress: progress,
                                labelOpacity: labelOpacity,
                                isFirst: true),
                            for (final item in libraryItems)
                              _item(c, item, item.view == active, progress,
                                  labelOpacity, unread, expandedWidth),
                            if (progress > 0)
                              _pins(c, pins, openedId, progress, labelOpacity),
                            _groupLabel(c, '设置',
                                progress: progress,
                                labelOpacity: labelOpacity,
                                isFirst: false),
                            for (final item in settingsItems)
                              _item(c, item, item.view == active, progress,
                                  labelOpacity, unread, expandedWidth),
                          ],
                        ),
                      ],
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

  Widget _pins(ZtColors c, List<ZtPlaylist> pins, String? openedId,
      double progress, double labelOpacity) {
    return ClipRect(
      child: Align(
        heightFactor: progress,
        alignment: Alignment.topLeft,
        child: Opacity(
          opacity: labelOpacity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _groupLabel(c, '置顶歌单', progress: 1, labelOpacity: 1, isFirst: false),
              if (pins.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Text('在歌单操作中选择「置顶到侧栏」',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.textTertiary),
                  ),
                ),
              for (final playlist in pins)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    foregroundColor: playlist.id == openedId ? c.accent : c.textSecondary,
                    minimumSize: const Size(0, _itemHeight),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(ZtRadii.md)),
                  ),
                  onPressed: () => _go(ZtView.library, playlist: playlist),
                  icon: const Icon(Icons.queue_music_rounded, size: 20),
                  label: Text(playlist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// `.nav-group-label`：40px ↔ 1px 分隔线都由同一个伸缩进度决定。
  Widget _groupLabel(
    ZtColors c,
    String label, {
    required double progress,
    required double labelOpacity,
    required bool isFirst,
  }) {
    final double height =
        isFirst ? 40 * progress : ui.lerpDouble(1, 40, progress)!;
    final double margin = isFirst ? 0 : 10 * (1 - progress);
    return ClipRect(
      child: Container(
        height: height,
        margin: EdgeInsets.fromLTRB(
          isFirst ? 0 : 12 * (1 - progress),
          margin,
          isFirst ? 0 : 12 * (1 - progress),
          margin,
        ),
        padding:
            EdgeInsets.fromLTRB(12 * progress, 16 * progress, 12 * progress, 0),
        alignment: Alignment.topLeft,
        color: isFirst || progress == 1
            ? Colors.transparent
            : c.divider.withValues(alpha: 1 - progress),
        child: OverflowBox(
          minHeight: 16,
          maxHeight: 16,
          alignment: Alignment.topLeft,
          child: Opacity(
            opacity: labelOpacity,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.88,
                height: 16 / 11,
                color: c.textTertiary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _iconStack(
    ZtColors c,
    _SidebarItem item,
    Color color,
    int unread,
    double scale,
  ) {
    final String? badgeText =
        item.badge && unread > 0 ? (unread > 99 ? '99+' : '$unread') : null;
    return SizedBox(
      width: 24,
      height: 24,
      child: AnimatedScale(
        scale: scale,
        duration: ZtMotion.effective(context, ZtMotion.sidebarIconPress),
        curve: ZtMotion.standard,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Center(child: Icon(item.icon, size: 22, color: color)),
            if (badgeText != null)
              Positioned(
                top: -5,
                right: -8,
                child: Semantics(
                  label: '$unread 条未读通知',
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 16),
                    height: 16,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: c.accent,
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: <BoxShadow>[
                        BoxShadow(color: c.surface, spreadRadius: 2),
                      ],
                    ),
                    child: Text(
                      badgeText,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _item(
    ZtColors c,
    _SidebarItem item,
    bool selected,
    double progress,
    double labelOpacity,
    int unread,
    double expandedWidth,
  ) {
    final Color color = selected || item.accent ? c.accent : c.textSecondary;
    final String? badgeText = item.badge && unread > 0 ? '$unread 条未读通知' : null;
    return KeyedSubtree(
      key: _itemKey(item.id),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _itemHeight),
        child: Tooltip(
          message: item.title,
          child: ZtPressable(
            semanticLabel:
                badgeText == null ? item.title : '${item.title}，$badgeText',
            hoverColor: selected ? null : c.hover,
            borderRadius: BorderRadius.circular(ZtRadii.md),
            pressedScale: 1,
            // DEV 对 .nav-item 排除了整块按压，只将 SVG 缩放到 .9。
            onPressChange: (pressed) =>
                setState(() => _pressedItem = pressed ? item.id : null),
            onTap: () => _onItemTap(item),
            child: ClipRect(
              child: SizedBox(
                height: item.subtitle == null ? _itemHeight : 50.5,
                child: OverflowBox(
                  minWidth: expandedWidth - 16,
                  maxWidth: expandedWidth - 16,
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: ui.lerpDouble(14, 12, progress)!,
                      vertical: 8,
                    ),
                    child: Row(
                      children: <Widget>[
                        _iconStack(
                          c,
                          item,
                          color,
                          unread,
                          _pressedItem == item.id ? 0.9 : 1,
                        ),
                        SizedBox(width: 12 * progress),
                        Expanded(
                          child: Opacity(
                            opacity: labelOpacity,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  item.title,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    height: 1.3,
                                    color: color,
                                  ),
                                ),
                                if (item.subtitle != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      item.subtitle!,
                                      maxLines: 1,
                                      softWrap: false,
                                      style: TextStyle(
                                        fontSize: 11,
                                        height: 1.3,
                                        color: selected
                                            ? c.accent.withValues(alpha: 0.78)
                                            : c.textTertiary,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// `.sidebar-avatar-btn--brand`：顶部品牌块（登录后显示头像，否则应用图标），点击伸缩侧栏。
  Widget _brand(
    ZtColors c,
    AccountState account,
    bool collapsed,
    double progress,
    double labelOpacity,
  ) {
    final String toggleLabel = collapsed ? '展开侧栏' : '收起侧栏';
    final String? avatarUrl =
        account.loggedIn ? account.avatarUrl?.trim() : null;
    final double markSize = ui.lerpDouble(30, 32, progress)!;

    Widget fallbackMark = ZtBrandIcon(size: markSize);

    final Widget mark = (avatarUrl == null || avatarUrl.isEmpty)
        ? fallbackMark
        : Container(
            width: markSize,
            height: markSize,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: c.accent, width: 1.5),
              color: c.elevated,
            ),
            child: ClipOval(
              child: Image.network(
                avatarUrl,
                width: markSize,
                height: markSize,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => fallbackMark,
              ),
            ),
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Tooltip(
        message: toggleLabel,
        child: ZtPressable(
          semanticLabel: toggleLabel,
          hoverColor: c.hover,
          borderRadius: BorderRadius.circular(ZtRadii.md),
          pressedScale: 1,
          onTap: widget.onToggleCollapsed,
          child: SizedBox(
            height: 48,
            child: ClipRect(
              child: OverflowBox(
                minWidth: DesktopSidebar.expandedWidth - 16,
                maxWidth: DesktopSidebar.expandedWidth - 16,
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: ui.lerpDouble(11, 8, progress)!,
                    vertical: 8,
                  ),
                  child: Row(
                    children: <Widget>[
                      mark,
                      SizedBox(width: 12 * progress),
                      Expanded(
                        child: Opacity(
                          opacity: labelOpacity,
                          child: Text(
                            '哲听',
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.32,
                              color: c.text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// FlClash 的领先/追尾插值，节奏与入口仍使用 DEV 的 280ms。
class _SelectionPill extends StatefulWidget {
  const _SelectionPill({
    required this.top,
    required this.height,
    required this.colors,
  });

  final double top;
  final double height;
  final ZtColors colors;

  @override
  State<_SelectionPill> createState() => _SelectionPillState();
}

class _SelectionPillState extends State<_SelectionPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1,
    duration: ZtMotion.sidebarIndicator,
  );
  late double _fromTop = widget.top;
  late double _fromHeight = widget.height;

  @override
  void didUpdateWidget(covariant _SelectionPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.top == oldWidget.top && widget.height == oldWidget.height) {
      return;
    }
    _fromTop = oldWidget.top;
    _fromHeight = oldWidget.height;
    _controller.duration =
        ZtMotion.effective(context, ZtMotion.sidebarIndicator);
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value;
        // 首 60% 让前缘先到、后 65% 让尾缘追上，避免硬切的两个胶囊。
        final lead = Curves.easeOutCubic.transform((t / 0.6).clamp(0, 1));
        final trail =
            Curves.easeInOutCubic.transform(((t - 0.35) / 0.65).clamp(0, 1));
        final down = widget.top >= _fromTop;
        final top = ui.lerpDouble(_fromTop, widget.top, down ? trail : lead)!;
        final bottom = ui.lerpDouble(
          _fromTop + _fromHeight,
          widget.top + widget.height,
          down ? lead : trail,
        )!;
        final double pillHeight = (bottom - top).clamp(0, double.infinity);
        return Positioned(
          top: top,
          left: 2,
          right: 2,
          height: pillHeight,
          child: IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                color: widget.colors.elevated,
                borderRadius: BorderRadius.circular(ZtRadii.md),
                border: Border.all(color: widget.colors.divider),
                boxShadow: ZtShadows.sm(
                  dark: Theme.of(context).brightness == Brightness.dark,
                ),
              ),
              child: Stack(
                children: <Widget>[
                  Positioned(
                    left: 0,
                    top: 12,
                    bottom: 12,
                    child: Container(
                      width: 3,
                      decoration: BoxDecoration(
                        color: widget.colors.accent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
