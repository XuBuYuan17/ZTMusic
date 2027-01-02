import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/account_providers.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';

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
  });

  final bool collapsed;
  final VoidCallback onToggleCollapsed;

  /// `--sidebar-collapsed-w`
  static const double collapsedWidth = 68;

  /// `--sidebar-w`（窗口 >= 1280）
  static const double expandedWidth = 260;

  /// `design-system.css`：`@media (max-width: 1279px)` 下的 `--sidebar-w`
  static const double narrowExpandedWidth = 236;

  static double widthFor({
    required bool collapsed,
    required double windowWidth,
  }) {
    if (collapsed) return collapsedWidth;
    return windowWidth > 0 && windowWidth < 1280
        ? narrowExpandedWidth
        : expandedWidth;
  }

  @override
  ConsumerState<DesktopSidebar> createState() => _DesktopSidebarState();
}

enum _SidebarAction { nav, toggleTheme, logout }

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
  bool _pillReady = false;

  GlobalKey _itemKey(String id) => _itemKeys.putIfAbsent(id, () => GlobalKey());

  void _go(ZtView view) {
    ref.read(activeViewProvider.notifier).state = view;
    ref.read(openedPlaylistProvider.notifier).state = null;
    ref.read(openedChatProvider.notifier).state = null;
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
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _syncPill(activeId));
  }

  /// 对照原版 `syncPill`：高亮块跟选中项的实际 offsetTop / offsetHeight 走。
  void _syncPill(String? activeId) {
    if (!mounted) return;
    final stackBox =
        _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final itemBox = activeId == null
        ? null
        : _itemKeys[activeId]?.currentContext?.findRenderObject()
            as RenderBox?;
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
    final double width = DesktopSidebar.widthFor(
      collapsed: collapsed,
      windowWidth: MediaQuery.sizeOf(context).width,
    );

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

    return Container(
      width: width,
      decoration: BoxDecoration(
        // `.sidebar` 的竖向渐变；贴窗口左缘，只有右侧圆角。
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[c.surface, c.layer],
        ),
        borderRadius: const BorderRadius.horizontal(
          right: Radius.circular(ZtRadii.lg),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.4 : 0.08),
            blurRadius: dark ? 32 : 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _brand(c, account, collapsed),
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
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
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
                    AnimatedPositioned(
                      // 首次落位直接出现在目标位置，不从中途滑入；后续切页才走 280ms 过渡。
                      key: ValueKey<bool>(_pillReady),
                      left: 2,
                      right: 2,
                      top: _pillTop,
                      height: _pillHeight,
                      duration: ZtMotion.effective(
                        context,
                        const Duration(milliseconds: 280),
                      ),
                      curve: ZtMotion.emphasized,
                      child: AnimatedOpacity(
                        opacity: _pillReady ? 1.0 : 0.0,
                        duration:
                            ZtMotion.effective(context, ZtMotion.fast),
                        child: _pill(c),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _groupLabel(c, '资料库',
                            collapsed: collapsed, isFirst: true),
                        for (final item in libraryItems)
                          _item(c, item, item.view == active, collapsed, unread),
                        _groupLabel(c, '设置',
                            collapsed: collapsed, isFirst: false),
                        for (final item in settingsItems)
                          _item(c, item, item.view == active, collapsed, unread),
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
  }

  /// `.nav-group-label`：展开态是 11px 分组小标题；折叠态退化为 1px 分隔线（第一组隐藏）。
  Widget _groupLabel(
    ZtColors c,
    String label, {
    required bool collapsed,
    required bool isFirst,
  }) {
    if (!collapsed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.88,
            height: 1.2,
            color: c.textTertiary,
          ),
        ),
      );
    }
    if (isFirst) return const SizedBox.shrink();
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: c.divider,
    );
  }

  /// `.nav-pill`：柔红渐变胶囊 + 1px 同色内描边 + 左侧 3px 红色指示条。
  Widget _pill(ZtColors c) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.md),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            c.accent.withValues(alpha: 0.14),
            c.accent.withValues(alpha: 0.08),
          ],
        ),
        border: Border.all(color: c.accent.withValues(alpha: 0.14)),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned(
            left: 0,
            top: 11,
            bottom: 11,
            child: Container(
              width: 3,
              decoration: BoxDecoration(
                color: c.accent,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconStack(ZtColors c, _SidebarItem item, Color color, int unread) {
    final String? badgeText = item.badge && unread > 0
        ? (unread > 99 ? '99+' : '$unread')
        : null;
    return SizedBox(
      width: 24,
      height: 24,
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
    );
  }

  Widget _item(
    ZtColors c,
    _SidebarItem item,
    bool selected,
    bool collapsed,
    int unread,
  ) {
    final Color color = selected || item.accent ? c.accent : c.textSecondary;
    final Widget content;
    if (collapsed) {
      content = Center(child: _iconStack(c, item, color, unread));
    } else {
      final String? subtitle = item.subtitle;
      content = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: <Widget>[
            _iconStack(c, item, color, unread),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          selected ? FontWeight.w700 : FontWeight.w500,
                      height: 1.3,
                      color: color,
                    ),
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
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
          ],
        ),
      );
    }

    final String? badgeText = item.badge && unread > 0
        ? '$unread 条未读通知'
        : null;
    return KeyedSubtree(
      key: _itemKey(item.id),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _itemHeight),
        child: Tooltip(
          message: item.title,
          child: ZtPressable(
            semanticLabel: badgeText == null
                ? item.title
                : '${item.title}，$badgeText',
            hoverColor: selected ? null : c.hover,
            borderRadius: BorderRadius.circular(ZtRadii.md),
            // 原版只把 22px 图标缩到 .9（`.nav-item:active .nav-icon svg`），
            // 这里缩放的是整块按钮，取更小的幅度还原同等视觉量。
            pressedScale: 0.94,
            onTap: () => _onItemTap(item),
            child: content,
          ),
        ),
      ),
    );
  }

  /// `.sidebar-avatar-btn--brand`：顶部品牌块（登录后显示头像，否则应用图标），点击伸缩侧栏。
  Widget _brand(ZtColors c, AccountState account, bool collapsed) {
    final String toggleLabel = collapsed ? '展开侧栏' : '收起侧栏';
    final String? avatarUrl =
        account.loggedIn ? account.avatarUrl?.trim() : null;
    final double markSize = collapsed ? 30 : 32;

    Widget fallbackMark = Container(
      width: markSize,
      height: markSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[c.accent, c.accent.withValues(alpha: 0.6)],
        ),
      ),
      child: const Text(
        '哲',
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );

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
          pressedScale: 0.94,
          onTap: widget.onToggleCollapsed,
          child: SizedBox(
            height: collapsed ? 46 : 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: collapsed
                  ? Center(child: mark)
                  : Row(
                      children: <Widget>[
                        mark,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '哲听',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.32,
                              color: c.text,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
