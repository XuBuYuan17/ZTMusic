import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/login_page.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';

class DesktopSidebar extends ConsumerStatefulWidget {
  const DesktopSidebar({super.key});

  @override
  ConsumerState<DesktopSidebar> createState() => _DesktopSidebarState();
}

class _DesktopSidebarState extends ConsumerState<DesktopSidebar> {
  bool _collapsed = false;

  void _go(ZtView view) {
    ref.read(activeViewProvider.notifier).state = view;
    ref.read(openedPlaylistProvider.notifier).state = null;
    ref.read(openedChatProvider.notifier).state = null;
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
    final active = ref.watch(activeViewProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final width = _collapsed ? 72.0 : 232.0;
    final anim = ZtMotion.effective(context, ZtMotion.medium);

    return AnimatedContainer(
      duration: anim,
      curve: ZtMotion.standard,
      width: width,
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(right: BorderSide(color: c.divider)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ZtPressable(
              borderRadius: BorderRadius.circular(12),
              hoverColor: c.hover,
              semanticLabel: _collapsed ? '展开侧栏' : '收起侧栏',
              onTap: () => setState(() => _collapsed = !_collapsed),
              pressedScale: 0.97,
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      gradient: LinearGradient(
                        colors: [c.accent, c.accent.withValues(alpha: 0.7)],
                      ),
                    ),
                    child: const Icon(Icons.graphic_eq, color: Colors.white, size: 22),
                  ),
                  if (!_collapsed) ...[
                    const SizedBox(width: 10),
                    Text(
                      '哲听',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: c.text,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _groupLabel(c, '资料库'),
                _item(c, Icons.home_outlined, '资料库', ZtView.library, active),
                _item(c, Icons.explore_outlined, '发现', ZtView.explore, active),
                _item(c, Icons.search, '搜索', ZtView.search, active),
                _item(c, Icons.history, '最近播放', ZtView.recent, active),
                _item(c, Icons.library_music_outlined, '本地音乐', ZtView.localMusic, active),
                _item(c, Icons.notifications_none, '通知', ZtView.messages, active, badge: true),
                const SizedBox(height: 12),
                _groupLabel(c, '设置'),
                _plainItem(
                  c,
                  dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                  '切换主题',
                  () {
                    final notifier = ref.read(themeModeProvider.notifier);
                    notifier.state = dark ? ThemeMode.light : ThemeMode.dark;
                  },
                ),
                _item(c, Icons.settings_outlined, '设置', ZtView.settings, active),
                _item(c, Icons.info_outline, '关于', ZtView.about, active),
                _plainItem(c, Icons.logout, '退出登录', _openLogin, accent: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupLabel(ZtColors c, String text) {
    return Padding(
      padding: EdgeInsets.fromLTRB(_collapsed ? 4 : 12, 10, 0, 6),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: c.textTertiary, letterSpacing: 0.5),
      ),
    );
  }

  Widget _item(
    ZtColors c,
    IconData icon,
    String label,
    ZtView view,
    ZtView active, {
    bool badge = false,
  }) {
    return _plainItem(
      c,
      icon,
      label,
      () => _go(view),
      selected: active == view,
      badge: badge,
    );
  }

  Widget _plainItem(
    ZtColors c,
    IconData icon,
    String label,
    VoidCallback onTap, {
    bool selected = false,
    bool badge = false,
    bool accent = false,
  }) {
    final color = accent ? c.accent : (selected ? c.accent : c.textSecondary);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: ZtPressable(
        borderRadius: BorderRadius.circular(10),
        hoverColor: selected ? null : c.hover,
        semanticLabel: label,
        pressedScale: 0.98,
        onTap: onTap,
        child: AnimatedContainer(
          duration: ZtMotion.fast,
          curve: ZtMotion.standard,
          height: 44,
          padding: EdgeInsets.symmetric(horizontal: _collapsed ? 0 : 12),
          decoration: BoxDecoration(
            color: selected ? c.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisAlignment:
                _collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 21, color: color),
                  if (badge)
                    Positioned(
                      right: -2,
                      top: -1,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: c.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
              if (!_collapsed) ...[
                const SizedBox(width: 12),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? c.accent : c.text,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
