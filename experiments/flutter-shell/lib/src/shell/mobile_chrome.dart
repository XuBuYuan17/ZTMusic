import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/player/mobile_quick_menu.dart';
import '../features/player/queue_panel.dart';
import '../pages/player_page.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/pressable.dart';

/// 底部导航上方的迷你播放条。
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final state = ref.watch(playerProvider);
    final track = state.track;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Material(
        color: c.elevated,
        borderRadius: BorderRadius.circular(18),
        elevation: 2,
        shadowColor: Colors.black38,
        clipBehavior: Clip.antiAlias,
        child: ZtPressable(
          borderRadius: BorderRadius.circular(18),
          semanticLabel: '打开播放页：${track.title}',
          onTap: () => openPlayerPage(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                CoverArt(
                  colors: track.coverColors,
                  label: track.coverLabel,
                  size: 40,
                  radius: ZtRadii.sm,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.text,
                        ),
                      ),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                ZtPressable(
                  semanticLabel: state.playing ? '暂停' : '播放',
                  pressedScale: 0.88,
                  onTap: () => ref.read(playerProvider.notifier).togglePlay(),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      state.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: c.text,
                    ),
                  ),
                ),
                ZtPressable(
                  semanticLabel: '播放队列',
                  pressedScale: 0.88,
                  onTap: () => showQueuePanel(context),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.queue_music, size: 22, color: c.textSecondary),
                  ),
                ),
                ZtPressable(
                  semanticLabel: '快捷菜单',
                  pressedScale: 0.88,
                  onTap: () => showMobileQuickMenu(context),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.more_horiz, size: 22, color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 移动端底部四标签：发现 / 搜索 / 资料库 / 设置（顺序与 Tauri 版一致）。
class MobileBottomNav extends ConsumerWidget {
  const MobileBottomNav({super.key});

  static const _tabs = [
    (ZtView.explore, Icons.explore_outlined, Icons.explore, '发现'),
    (ZtView.search, Icons.search_outlined, Icons.search, '搜索'),
    (ZtView.library, Icons.library_music_outlined, Icons.library_music, '资料库'),
    (ZtView.settings, Icons.settings_outlined, Icons.settings, '设置'),
  ];

  int _indexFor(ZtView view) {
    switch (view) {
      case ZtView.explore:
      case ZtView.messages:
        return 0;
      case ZtView.search:
        return 1;
      case ZtView.library:
      case ZtView.recent:
      case ZtView.liked:
      case ZtView.cloudDisk:
      case ZtView.dailyHistory:
      case ZtView.listeningStats:
      case ZtView.artist:
      case ZtView.album:
      case ZtView.localMusic:
        return 2;
      case ZtView.settings:
      case ZtView.about:
        return 3;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final active = ref.watch(activeViewProvider);
    return NavigationBar(
      height: 64,
      selectedIndex: _indexFor(active),
      backgroundColor: c.surface,
      indicatorColor: c.accentSoft,
      onDestinationSelected: (i) {
        ref.read(activeViewProvider.notifier).state = _tabs[i].$1;
        ref.read(openedPlaylistProvider.notifier).state = null;
        ref.read(openedChatProvider.notifier).state = null;
      },
      destinations: [
        for (final tab in _tabs)
          NavigationDestination(
            icon: Icon(tab.$2),
            selectedIcon: Icon(tab.$3, color: c.accent),
            label: tab.$4,
          ),
      ],
    );
  }
}
