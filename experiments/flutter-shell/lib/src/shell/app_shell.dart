import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/messages/chat_page.dart';
import '../features/search/search_overlay.dart';
import '../pages/about_page.dart';
import '../pages/explore_page.dart';
import '../pages/library_page.dart';
import '../features/details/album_detail_page.dart';
import '../features/details/artist_detail_page.dart';
import '../pages/cloud_disk_page.dart';
import '../pages/daily_history_page.dart';
import '../pages/liked_page.dart';
import '../pages/listening_report_page.dart';
import '../pages/local_music_page.dart';
import '../pages/messages_page.dart';
import '../pages/playlist_page.dart';
import '../pages/recent_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import 'desktop_sidebar.dart';
import 'mobile_chrome.dart';
import 'player_bar.dart';

class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    final platform = ref.watch(platformProvider);
    final mobile = shouldUseMobileLayout(
      width: size.width,
      height: size.height,
      isAndroid: platform == TargetPlatform.android,
    );
    // 全局键盘快捷键，对照原仓库 `app/keyboard-shortcuts.ts`：
    // Ctrl/Cmd+K 搜索浮层；空格/K 播放暂停；←/→ 上一首/下一首；↑/↓ 音量；M 静音；? 快捷键帮助。
    // 文本输入框聚焦时全部忽略。
    final player = ref.read(playerProvider.notifier);
    void guarded(void Function() action) {
      if (_isEditingText()) return;
      action();
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => guarded(
              () => showSearchOverlay(context, isMobile: mobile),
            ),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => guarded(
              () => showSearchOverlay(context, isMobile: mobile),
            ),
        const SingleActivator(LogicalKeyboardKey.space): () =>
            guarded(player.togglePlay),
        const SingleActivator(LogicalKeyboardKey.keyK): () =>
            guarded(player.togglePlay),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            guarded(player.previous),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            guarded(player.next),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            guarded(() => player.adjustVolume(0.05)),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            guarded(() => player.adjustVolume(-0.05)),
        const SingleActivator(LogicalKeyboardKey.keyM): () =>
            guarded(player.toggleMute),
        const SingleActivator(LogicalKeyboardKey.slash, shift: true): () =>
            guarded(() => _showShortcutHelp(context)),
      },
      child: Focus(
        autofocus: true,
        child: mobile ? const _MobileShell() : const _DesktopShell(),
      ),
    );
  }
}

bool _isEditingText() {
  final ctx = FocusManager.instance.primaryFocus?.context;
  if (ctx == null) return false;
  if (ctx.widget is EditableText) return true;
  return ctx.findAncestorStateOfType<EditableTextState>() != null;
}

void _showShortcutHelp(BuildContext context) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text('快捷键：空格/K 播放暂停 · ←/→ 上一首/下一首 · ↑/↓ 音量 · M 静音 · Ctrl+K 搜索 · ? 帮助'),
      ),
    );
}

class _DesktopShell extends ConsumerWidget {
  const _DesktopShell();

  /// 悬浮播放条占掉的底部区域：条高 60 + 距底 24（`.player-bar-wrap`）+ 20 呼吸位。
  /// 页面自身的滚动区不在这层，所以按「预留」处理，保证最后一行不会被播放条盖住。
  static const double _bottomInset = PlayerBar.height + 24 + 20;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final active = ref.watch(activeViewProvider);
    final opened = ref.watch(openedPlaylistProvider);
    // `.main-area`：深色是平铺 rgba(20,20,20,.86)，浅色是 surface → layer 的竖向渐变。
    const mainRadius = BorderRadius.horizontal(
      left: Radius.circular(ZtRadii.lg),
    );

    return Scaffold(
      backgroundColor: c.bg,
      body: Row(
        children: <Widget>[
          const DesktopSidebar(),
          // `.app-shell { gap: 8px }`
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: dark ? c.layer : null,
                gradient: dark
                    ? null
                    : LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[c.surface, c.layer],
                      ),
                borderRadius: mainRadius,
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: dark ? 0.2 : 0.04,
                    ),
                    blurRadius: 20,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        24,
                        14,
                        24,
                        _bottomInset,
                      ),
                      child: _PageTransition(
                        transitionKey: '${active.name}-${opened?.id ?? ''}',
                        child: _pageFor(context, ref, active, mobile: false),
                      ),
                    ),
                  ),
                  // `.player-bar-wrap`：left 12+侧栏+10 相对窗口，换算到主区内部即 left 14 / right 12。
                  // heightFactor 1.0 让对齐盒只占条高，否则它会吃满剩余高度把条子顶到中间。
                  Positioned(
                    left: 14,
                    right: 12,
                    bottom: 24,
                    child: Align(
                      heightFactor: 1.0,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: PlayerBar.maxWidth,
                        ),
                        child: const PlayerBar(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileShell extends ConsumerWidget {
  const _MobileShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeViewProvider);
    final opened = ref.watch(openedPlaylistProvider);
    final isSecondary = active == ZtView.recent ||
        active == ZtView.liked ||
        active == ZtView.cloudDisk ||
        active == ZtView.dailyHistory ||
        active == ZtView.listeningStats ||
        active == ZtView.artist ||
        active == ZtView.album ||
        active == ZtView.localMusic ||
        active == ZtView.messages ||
        active == ZtView.about;
    final back = isSecondary
        ? () => ref.read(activeViewProvider.notifier).state = ZtView.library
        : null;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: _PageTransition(
          transitionKey: '${active.name}-${opened?.id ?? ''}',
          child: _pageFor(context, ref, active, mobile: true, onBack: back),
        ),
      ),
      bottomNavigationBar: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MiniPlayer(),
          MobileBottomNav(),
        ],
      ),
    );
  }
}

/// 页面切换：淡入 + 极轻的上移（apple-design：克制、无明显过冲），尊重「减少动态效果」。
class _PageTransition extends StatelessWidget {
  const _PageTransition({required this.transitionKey, required this.child});

  final String transitionKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = ZtMotion.effective(context, ZtMotion.medium);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: ZtMotion.standard,
      switchOutCurve: Curves.easeIn,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [...previous, if (current != null) current],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.012),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: KeyedSubtree(key: ValueKey(transitionKey), child: child),
    );
  }
}

Widget _pageFor(
  BuildContext context,
  WidgetRef ref,
  ZtView view, {
  required bool mobile,
  VoidCallback? onBack,
}) {
  final opened = ref.watch(openedPlaylistProvider);
  if (opened != null && (view == ZtView.library || view == ZtView.explore)) {
    return PlaylistPage(
      playlist: opened,
      isMobile: mobile,
      recommendation: view == ZtView.explore,
      onBack: () => ref.read(openedPlaylistProvider.notifier).state = null,
    );
  }
  final chatPeer = ref.watch(openedChatProvider);
  if (chatPeer != null && view == ZtView.messages) {
    return ChatPage(
      isMobile: mobile,
      peerName: chatPeer,
      onBack: () => ref.read(openedChatProvider.notifier).state = null,
    );
  }
  switch (view) {
    case ZtView.library:
      return LibraryPage(isMobile: mobile);
    case ZtView.explore:
      return ExplorePage(isMobile: mobile);
    case ZtView.search:
      return SearchPage(isMobile: mobile);
    case ZtView.recent:
      return RecentPage(isMobile: mobile, onBack: onBack);
    case ZtView.liked:
      return LikedPage(isMobile: mobile, onBack: onBack);
    case ZtView.cloudDisk:
      return CloudDiskPage(isMobile: mobile, onBack: onBack);
    case ZtView.dailyHistory:
      return DailyHistoryPage(isMobile: mobile, onBack: onBack);
    case ZtView.listeningStats:
      return ListeningReportPage(isMobile: mobile, onBack: onBack);
    case ZtView.artist:
      return ArtistDetailPage(isMobile: mobile, onBack: onBack);
    case ZtView.album:
      return AlbumDetailPage(isMobile: mobile, onBack: onBack);
    case ZtView.localMusic:
      return LocalMusicPage(isMobile: mobile, onBack: onBack);
    case ZtView.messages:
      return MessagesPage(isMobile: mobile, onBack: onBack);
    case ZtView.settings:
      return SettingsPage(isMobile: mobile, onBack: onBack);
    case ZtView.about:
      return AboutPage(isMobile: mobile, onBack: onBack);
  }
}
