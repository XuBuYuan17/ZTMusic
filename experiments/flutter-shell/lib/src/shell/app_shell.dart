import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/messages/chat_page.dart';
import '../features/search/search_overlay.dart';
import '../models/models.dart';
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
import 'window_chrome.dart';
import 'window_driver.dart';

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
    // 全局快捷键放在桌面/手持双侧外壳之上：侧栏品牌按钮再生的
    // FocusScope/overlay 不得让 Ctrl/Cmd+K、播放键或文本输入守卫旁路。
    return _AppKeyboardShortcuts(
      isMobile: mobile,
      child: mobile ? const _MobileShell() : const _DesktopShell(),
    );
  }
}

class _AppKeyboardShortcuts extends ConsumerStatefulWidget {
  const _AppKeyboardShortcuts({required this.isMobile, required this.child});

  final bool isMobile;
  final Widget child;

  @override
  ConsumerState<_AppKeyboardShortcuts> createState() =>
      _AppKeyboardShortcutsState();
}

class _AppKeyboardShortcutsState extends ConsumerState<_AppKeyboardShortcuts> {
  void _openSearch() {
    if (_isEditingText()) return;
    showSearchOverlay(context, isMobile: widget.isMobile);
  }

  @override
  Widget build(BuildContext context) {
    /// 全局键盘快捷键，对照原仓库 `app/keyboard-shortcuts.ts`：
    /// Ctrl/Cmd+K 搜索浮层；空格/K 播放暂停；←/→ 上一首/下一首；↑/↓ 音量；M 静音；? 快捷键帮助。
    /// 文本输入框聚焦时全部忽略。
    final player = ref.read(playerProvider.notifier);
    void guarded(void Function() action) {
      if (_isEditingText()) return;
      action();
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): _openSearch,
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
        child: widget.child,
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
        content: Text(
            '快捷键：空格/K 播放暂停 · ←/→ 上一首/下一首 · ↑/↓ 音量 · M 静音 · Ctrl+K 搜索 · ? 帮助'),
      ),
    );
}

class _DesktopShell extends ConsumerStatefulWidget {
  const _DesktopShell();

  @override
  ConsumerState<_DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends ConsumerState<_DesktopShell> {
  /// 悬浮播放条占掉的底部区域：条高 62 + 距底 24（`.player-bar-wrap`）+ 20 呼吸位。
  /// 页面自身的滚动区不在这层，所以按「预留」处理，保证最后一行不会被播放条盖住。
  static const double _bottomInset = PlayerBar.height + 24 + 20;

  /// 原版 `NARROW_SHELL_WIDTH`：窗口宽度低于它时侧栏默认收成图标栏。
  static const double _narrowShellWidth = 1120;

  bool _sidebarCollapsed = false;
  double? _lastWidth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final double width = MediaQuery.sizeOf(context).width;
    final bool narrow = width > 0 && width < _narrowShellWidth;
    if (_lastWidth == null) {
      _sidebarCollapsed = narrow;
    } else if ((_lastWidth! < _narrowShellWidth) != narrow) {
      // 跨过窄屏阈值时自动收起 / 展开侧栏（对应原版 applyLayout / responsive 订阅）。
      _sidebarCollapsed = narrow;
    }
    _lastWidth = width;
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // DEV @w1020（使用 1120 外壳边界）：main 24 14 24 24，dock 贴主区底。
    final compact = MediaQuery.sizeOf(context).width < _narrowShellWidth;
    final active = ref.watch(activeViewProvider);
    final opened = ref.watch(openedPlaylistProvider);
    // `.main-area`：深色是平铺 rgba(20,20,20,.86)，浅色是 surface → layer 的竖向渐变。
    const mainRadius = BorderRadius.horizontal(
      left: Radius.circular(ZtRadii.lg),
    );

    final showWindowChrome = ref.watch(windowChromeSupportedProvider);
    final Widget shell = Row(
      children: <Widget>[
        DesktopSidebar(
          collapsed: _sidebarCollapsed,
          onToggleCollapsed: () =>
              setState(() => _sidebarCollapsed = !_sidebarCollapsed),
        ),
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
                    padding: compact
                        ? const EdgeInsets.fromLTRB(14, 14, 14, 24)
                        : const EdgeInsets.fromLTRB(
                            24,
                            14,
                            24,
                            _bottomInset,
                          ),
                    child: _DesktopPageHost(
                      active: active,
                      opened: opened,
                      chatPeer: ref.watch(openedChatProvider),
                    ),
                  ),
                ),
                // `.player-bar-wrap`：left 12+侧栏+10 相对窗口，换算到主区内部即 left 14 / right 12。
                // heightFactor 1.0 让对齐盒只占条高，否则它会吃满剩余高度把条子顶到中间。
                Positioned(
                  left: compact ? 0 : 14,
                  right: compact ? 0 : 12,
                  bottom: compact ? 0 : 24,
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
    );
    return Scaffold(
      backgroundColor: c.bg,
      body: showWindowChrome
          ? Column(
              children: <Widget>[
                const ZtWindowTitleBar(),
                Expanded(child: shell),
              ],
            )
          : shell,
    );
  }
}

/// DEV `DesktopPageHost`：桌面只保留当前详情之前的一份来源页面，隐藏页仍挂载，
/// 但必须用显式空详情隔离全局导航状态，否则来源页会跟着变成详情。
class _DesktopPageHost extends ConsumerStatefulWidget {
  const _DesktopPageHost(
      {required this.active, required this.opened, required this.chatPeer});

  final ZtView active;
  final ZtPlaylist? opened;
  final String? chatPeer;

  bool get isDetail =>
      (opened != null &&
          (active == ZtView.library || active == ZtView.explore)) ||
      (chatPeer != null && active == ZtView.messages);

  String get identity => '${active.name}-${opened?.id ?? ''}-${chatPeer ?? ''}';

  @override
  ConsumerState<_DesktopPageHost> createState() => _DesktopPageHostState();
}

class _DesktopPageHostState extends ConsumerState<_DesktopPageHost> {
  ZtView? _cachedView;
  final PageStorageBucket _pageStorage = PageStorageBucket();

  static bool _canCache(ZtView view) =>
      view == ZtView.library ||
      view == ZtView.explore ||
      view == ZtView.messages;

  @override
  void didUpdateWidget(_DesktopPageHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isDetail ||
        (oldWidget.isDetail && oldWidget.active != widget.active)) {
      _cachedView = null;
    } else if (!oldWidget.isDetail || oldWidget.active != widget.active) {
      _cachedView = _canCache(oldWidget.active) ? oldWidget.active : null;
    }
  }

  Widget _rootPage(ZtView view) {
    // 缓存页只读 null 详情，但打开动作必须写到外壳的全局导航。
    return KeyedSubtree(
      key: PageStorageKey<String>('desktop-root-${view.name}'),
      child: ProviderScope(
        overrides: [
          openedPlaylistProvider.overrideWith((ref) => null),
          openedChatProvider.overrideWith((ref) => null),
        ],
        child: _pageFor(
          context,
          ref,
          view,
          mobile: false,
          opened: null,
          chatPeer: null,
          onOpenPlaylist: (playlist) =>
              ref.read(openedPlaylistProvider.notifier).state = playlist,
          onOpenChat: (peer) =>
              ref.read(openedChatProvider.notifier).state = peer,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.isDetail;
    final source = detail ? _cachedView : widget.active;
    return PageStorage(
      bucket: _pageStorage,
      child: _PageTransition(
        transitionKey: widget.identity,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (source != null)
              Offstage(
                offstage: detail,
                child: TickerMode(
                  enabled: !detail,
                  child: IgnorePointer(
                    ignoring: detail,
                    child: ExcludeFocus(
                      excluding: detail,
                      child: ExcludeSemantics(
                        excluding: detail,
                        child: _rootPage(source),
                      ),
                    ),
                  ),
                ),
              ),
            if (detail)
              KeyedSubtree(
                key:
                    PageStorageKey<String>('desktop-detail-${widget.identity}'),
                child: _pageFor(
                  context,
                  ref,
                  widget.active,
                  mobile: false,
                  opened: widget.opened,
                  chatPeer: widget.chatPeer,
                ),
              ),
          ],
        ),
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
          child: _pageFor(
            context,
            ref,
            active,
            mobile: true,
            onBack: back,
            opened: ref.watch(openedPlaylistProvider),
            chatPeer: ref.watch(openedChatProvider),
          ),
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

/// 页面切换：只做「入场」，旧页直接换掉（原版把离开的页面留在 DOM 里 `display:none`，
/// 没有出场动画），对照原版桌面外壳的 `pageMotion`
/// （`src/lib/app/desktop-motion.ts:75`）：
/// `[{opacity:.3, translate(±16px,0)} → {opacity:1, transform:none}]`，
/// 时长 `motion.page` 300ms（`src/lib/app/motion-tokens.ts:2`），
/// 曲线 `cubic-bezier(.2,.8,.2,1)`；`prefers-reduced-motion` 下位移归零、时长压到 100ms。
///
/// 方向由 `transitionKey`（`视图名-二级页 id`）推断，对应原版 `router.routeTransition`：
/// 前缀不变、id 出现 = 进入二级页（forward，从右侧 +16px 进）；前缀不变、id 清空 =
/// 返回（back，从左侧 -16px 进）；前缀变化 = 侧边栏同级切页，原版 `direction === 'soft'`
/// 时整段动画取消，这里同样瞬切。
class _PageTransition extends StatefulWidget {
  const _PageTransition({required this.transitionKey, required this.child});

  final String transitionKey;
  final Widget child;

  @override
  State<_PageTransition> createState() => _PageTransitionState();
}

class _PageTransitionState extends State<_PageTransition>
    with SingleTickerProviderStateMixin {
  static const Duration _duration = ZtMotion.page;
  static const Duration _reducedDuration = ZtMotion.pageReduced;
  static const Curve _curve = ZtMotion.pageCurve;
  static const double _slideX = ZtMotion.pageOffset;
  static const double _fromOpacity = ZtMotion.pageInitialOpacity;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _duration,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _controller,
    curve: _curve,
  );

  bool _started = false;

  static String _viewOf(String key) {
    final int dash = key.indexOf('-');
    return dash < 0 ? key : key.substring(0, dash);
  }

  static bool _hasSecondary(String key) {
    final int dash = key.indexOf('-');
    return dash >= 0 && dash < key.length - 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _applyDuration();
    if (_started) return;
    _started = true;
    _controller.forward();
  }

  void _applyDuration() {
    final Duration duration =
        ZtMotion.reduced(context) ? _reducedDuration : _duration;
    if (_controller.duration != duration) _controller.duration = duration;
  }

  @override
  void didUpdateWidget(_PageTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transitionKey == widget.transitionKey) return;
    _applyDuration();
    if (_viewOf(oldWidget.transitionKey) != _viewOf(widget.transitionKey)) {
      // 同级切页：原版 soft 方向直接取消动画。
      _controller
        ..stop()
        ..value = 1;
      return;
    }
    // forward 从右进、back 从左进。
    _offset = _hasSecondary(widget.transitionKey) ? _slideX : -_slideX;
    _controller.forward(from: 0);
  }

  double _offset = _slideX;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool reduced = ZtMotion.reduced(context);
    return FadeTransition(
      opacity: Tween<double>(begin: _fromOpacity, end: 1.0).animate(_t),
      child: AnimatedBuilder(
        animation: _t,
        child: widget.child,
        builder: (context, child) => reduced
            ? child!
            : Transform.translate(
                offset: Offset(_offset * (1 - _t.value), 0),
                child: child,
              ),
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
  required ZtPlaylist? opened,
  required String? chatPeer,
  ValueChanged<ZtPlaylist>? onOpenPlaylist,
  ValueChanged<String>? onOpenChat,
}) {
  if (opened != null && (view == ZtView.library || view == ZtView.explore)) {
    return PlaylistPage(
      playlist: opened,
      isMobile: mobile,
      recommendation: view == ZtView.explore,
      onBack: () => ref.read(openedPlaylistProvider.notifier).state = null,
    );
  }
  if (chatPeer != null && view == ZtView.messages) {
    return ChatPage(
      isMobile: mobile,
      peerName: chatPeer,
      onBack: () => ref.read(openedChatProvider.notifier).state = null,
    );
  }
  switch (view) {
    case ZtView.library:
      return LibraryPage(isMobile: mobile, onOpenPlaylist: onOpenPlaylist);
    case ZtView.explore:
      return ExplorePage(isMobile: mobile, onOpenPlaylist: onOpenPlaylist);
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
      return MessagesPage(
        isMobile: mobile,
        onBack: onBack,
        onOpenChat: onOpenChat,
      );
    case ZtView.settings:
      return SettingsPage(isMobile: mobile, onBack: onBack);
    case ZtView.about:
      return AboutPage(isMobile: mobile, onBack: onBack);
  }
}
