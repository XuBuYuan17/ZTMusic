import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../pages/about_page.dart';
import '../pages/explore_page.dart';
import '../pages/library_page.dart';
import '../pages/local_music_page.dart';
import '../pages/messages_page.dart';
import '../pages/playlist_page.dart';
import '../pages/recent_page.dart';
import '../pages/search_page.dart';
import '../pages/settings_page.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import 'desktop_sidebar.dart';
import 'mobile_chrome.dart';
import 'player_bar.dart';

class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = MediaQuery.sizeOf(context);
    final mobile = shouldUseMobileLayout(
      width: size.width,
      height: size.height,
      isAndroid: defaultTargetPlatform == TargetPlatform.android,
    );
    return mobile ? const _MobileShell() : const _DesktopShell();
  }
}

class _DesktopShell extends ConsumerWidget {
  const _DesktopShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeViewProvider);
    return Scaffold(
      body: Row(
        children: [
          const DesktopSidebar(),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                    child: _pageFor(context, ref, active, mobile: false),
                  ),
                ),
                const PlayerBar(),
              ],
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
    final isSecondary = active == ZtView.recent ||
        active == ZtView.localMusic ||
        active == ZtView.messages ||
        active == ZtView.about;
    final back = isSecondary
        ? () => ref.read(activeViewProvider.notifier).state = ZtView.library
        : null;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: _pageFor(context, ref, active, mobile: true, onBack: back),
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
      onBack: () => ref.read(openedPlaylistProvider.notifier).state = null,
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
