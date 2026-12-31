import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/login_page.dart';
import '../state/account_providers.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';

/// PC 外壳左侧图标导航栏。
///
/// 对照原版 `src/lib/components/Sidebar.svelte` 的折叠态（`collapsed`）与
/// `src/styles/shell.css` 的 `.sidebar.collapsed` / `.nav-item` / `.nav-pill` 规则：
/// 宽 68px（`--sidebar-collapsed-w`）、仅右侧 16px 圆角（`--radius-lg`）、
/// 每项 44px 高、图标 22px；分组标题在折叠态渲染成 1px 分隔线（上下各 10px 外边距），
/// 第一组「资料库」按 `.nav-group-label:first-of-type { display: none }` 不显示。
class DesktopSidebar extends ConsumerStatefulWidget {
  const DesktopSidebar({super.key});

  /// `--sidebar-collapsed-w`
  static const double width = 68;

  @override
  ConsumerState<DesktopSidebar> createState() => _DesktopSidebarState();
}

enum _RailAction { nav, toggleTheme, logout }

class _RailItem {
  const _RailItem({
    required this.icon,
    required this.label,
    required this.action,
    this.view,
    this.badge = false,
    this.accent = false,
    this.dividerBefore = false,
  });

  final IconData icon;
  final String label;
  final _RailAction action;
  final ZtView? view;
  final bool badge;
  final bool accent;
  final bool dividerBefore;
}

class _DesktopSidebarState extends ConsumerState<DesktopSidebar> {
  /// `.nav-item` min-height
  static const double _itemHeight = 44;

  /// `.sidebar.collapsed .nav-group-label`：1px 线 + 上下各 10px margin
  static const double _dividerBlock = 21;

  /// 高亮块当前位置。切到没有对应栏目的二级页时留在原处淡出，
  /// 对应原版 `pill.ready` 只切 opacity、不切 top。
  double _pillTop = 0;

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

  void _openLogin() {
    final c = ZtColors.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => Scaffold(
          backgroundColor: c.bg,
          body: SafeArea(
            child: LoginPage(onBack: () => Navigator.of(routeContext).pop()),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final active = ref.watch(activeViewProvider);
    final account = ref.watch(accountProvider);

    final items = <_RailItem>[
      _RailItem(
        icon: Icons.home_outlined,
        label: '资料库',
        action: _RailAction.nav,
        view: ZtView.library,
      ),
      _RailItem(
        icon: Icons.explore_outlined,
        label: '发现',
        action: _RailAction.nav,
        view: ZtView.explore,
      ),
      _RailItem(
        icon: Icons.search,
        label: '搜索',
        action: _RailAction.nav,
        view: ZtView.search,
      ),
      _RailItem(
        icon: Icons.history,
        label: '最近播放',
        action: _RailAction.nav,
        view: ZtView.recent,
      ),
      _RailItem(
        icon: Icons.music_note_outlined,
        label: '本地音乐',
        action: _RailAction.nav,
        view: ZtView.localMusic,
      ),
      _RailItem(
        icon: Icons.chat_bubble_outline,
        label: '通知',
        action: _RailAction.nav,
        view: ZtView.messages,
        badge: true,
      ),
      _RailItem(
        icon: dark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
        label: '切换主题',
        action: _RailAction.toggleTheme,
        dividerBefore: true,
      ),
      _RailItem(
        icon: Icons.tune,
        label: '设置',
        action: _RailAction.nav,
        view: ZtView.settings,
      ),
      _RailItem(
        icon: Icons.info_outline,
        label: '关于',
        action: _RailAction.nav,
        view: ZtView.about,
      ),
      _RailItem(
        icon: Icons.logout,
        label: '退出登录',
        action: _RailAction.logout,
        accent: true,
      ),
    ];

    final tops = <double>[];
    double offset = 0;
    for (final item in items) {
      if (item.dividerBefore) offset += _dividerBlock;
      tops.add(offset);
      offset += _itemHeight;
    }
    final activeIndex = items.indexWhere((item) => item.view == active);
    if (activeIndex >= 0) _pillTop = tops[activeIndex];

    return Container(
      width: DesktopSidebar.width,
      decoration: BoxDecoration(
        // `.sidebar` 的竖向渐变；折叠栏贴窗口左缘，只有右侧圆角。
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
          _avatar(c, account),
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
                  children: <Widget>[
                    Positioned(
                      left: 2,
                      right: 2,
                      top: 0,
                      height: _itemHeight,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: _pillTop),
                        duration: ZtMotion.effective(
                          context,
                          const Duration(milliseconds: 280),
                        ),
                        curve: ZtMotion.emphasized,
                        builder: (context, top, child) => Transform.translate(
                          offset: Offset(0, top),
                          child: AnimatedOpacity(
                            opacity: activeIndex >= 0 ? 1.0 : 0.0,
                            duration:
                                ZtMotion.effective(context, ZtMotion.fast),
                            child: child,
                          ),
                        ),
                        child: _pill(c),
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (int i = 0; i < items.length; i++) ...<Widget>[
                          if (items[i].dividerBefore)
                            Container(
                              height: 1,
                              margin: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              color: c.divider,
                            ),
                          _item(c, items[i], i == activeIndex),
                        ],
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

  Widget _item(ZtColors c, _RailItem item, bool selected) {
    final color =
        selected || item.accent ? c.accent : c.textSecondary;
    return SizedBox(
      height: _itemHeight,
      child: Tooltip(
        message: item.label,
        child: ZtPressable(
          semanticLabel: item.label,
          hoverColor: selected ? null : c.hover,
          borderRadius: BorderRadius.circular(ZtRadii.md),
          // 原版只把 22px 图标缩到 .9（`.nav-item:active .nav-icon svg`），
          // 这里缩放的是整块按钮，取更小的幅度还原同等视觉量。
          pressedScale: 0.94,
          onTap: () {
            switch (item.action) {
              case _RailAction.nav:
                final view = item.view;
                if (view != null) _go(view);
              case _RailAction.toggleTheme:
                _toggleTheme();
              case _RailAction.logout:
                _openLogin();
            }
          },
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                // `.nav-item .nav-icon` 24x24，图标本体 22
                SizedBox(
                  width: 24,
                  height: 24,
                  child: Icon(item.icon, size: 22, color: color),
                ),
                if (item.badge)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surface, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 顶部圆形头像（`.sidebar-avatar-btn` 折叠态：margin 8/8/4、padding 8、brand mark 30x30）。
  Widget _avatar(ZtColors c, AccountState account) {
    final nickname = account.nickname.trim();
    final initial = nickname.isEmpty
        ? '哲'
        : String.fromCharCodes(nickname.runes.take(1));
    final avatarUrl = account.loggedIn ? account.avatarUrl?.trim() : null;

    // 外圈 30（`.sidebar.collapsed .sidebar-brand-mark`），1.5px accent 环占满，
    // 头像本体收到 27 让环落在它外面（Flutter 的 border 不像 CSS 那样内缩）。
    final fallback = Container(
      width: 27,
      height: 27,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[c.accent, c.accent.withValues(alpha: 0.6)],
        ),
      ),
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );

    final mark = (avatarUrl == null || avatarUrl.isEmpty)
        ? fallback
        : ClipOval(
            child: Image.network(
              avatarUrl,
              width: 27,
              height: 27,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => fallback,
            ),
          );

    final label = account.loggedIn && nickname.isNotEmpty ? nickname : '登录';
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Tooltip(
        message: label,
        child: ZtPressable(
          semanticLabel: label,
          hoverColor: c.hover,
          borderRadius: BorderRadius.circular(ZtRadii.md),
          pressedScale: 0.94,
          onTap: _openLogin,
          child: SizedBox(
            height: 46,
            child: Center(
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: c.accent, width: 1.5),
                ),
                child: mark,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
