import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/player/lyric_match_panel.dart';
import '../features/player/player_more_menu.dart';
import '../features/player/player_secondary_sheet.dart';
import '../features/player/player_surface.dart';
import '../features/player/queue_panel.dart';
import '../models/models.dart';
import '../state/like_providers.dart';
import '../state/lyric_providers.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/lyric_view.dart';
import '../widgets/player_background.dart';

/// 播放页当前该渲染的歌词：行、来源、加载态、纯音乐与是否手动匹配。
typedef _LyricRender = ({
  List<ZtLyricLine> lines,
  LyricSource source,
  bool loading,
  bool manual,
  bool instrumental,
});

void openPlayerPage(BuildContext context) {
  final reduced = ZtMotion.reduced(context);
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 320),
      reverseTransitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 240),
      pageBuilder: (context, animation, secondaryAnimation) => const PlayerPage(),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(parent: animation, curve: ZtMotion.emphasized);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.98, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

/// 全屏播放页：对照原版 `PCPlayer`/`PlayerCore`/`AppleMusicPlayer`/`PlayerLyrics`/`PlayerBackground`。
///
/// - 桌面（宽 > 高 且非 Android）：左栏大封面 + 标题/歌手—专辑 + 喜欢/更多 + 进度条 + 播放控制；
///   右栏独立滚动歌词；收起走顶部居中把手（原版 `.pm-close`，无左上角按钮）或 ESC，
///   右上音量胶囊与三个入口、右下歌词工具。
/// - 窄屏 / 手持端：封面在上、曲目信息与操作、进度与三角控制、页脚（词/模式/队列）；
///   点封面或「词」进入歌词模式（左上 48px 缩略封面 + 标题 + 歌词区）。
/// - 没有真实音频时进度按 4 分钟演示时长循环推进；原生已连接且有时长时跟随 `positionMs/durationMs`。
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key});

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> with TickerProviderStateMixin {
  static const double _demoDurationSeconds = 240;

  // 移动端封面 ↔ 歌词模式过渡：原版 `src/lib/app/motion-tokens.ts` 的 mobilePlayerTiming。
  static const Duration _morphEnterDuration = Duration(milliseconds: 520);
  static const Duration _morphExitDuration = Duration(milliseconds: 540);
  static const Duration _morphChrome = Duration(milliseconds: 300);
  static const Duration _morphContent = Duration(milliseconds: 420);
  static const Duration _morphContentDelay = Duration(milliseconds: 45);
  static const Curve _morphCurve = Cubic(0.22, 0.82, 0.28, 1.04);
  static const Curve _morphContentCurve = Cubic(0.22, 0.82, 0.28, 1);
  /// 歌词模式头部：原版 `grid-template-rows: 56px minmax(0,1fr)`，封面缩到 48px、
  /// 圆角 `--radius-artwork: 8%`。
  static const double _lyricsHeaderHeight = 56;
  static const double _lyricsHeaderCover = 48;

  late final AnimationController _clock;
  late final AnimationController _morph;
  late final ValueNotifier<double> _position;
  bool _showTranslation = true;
  PlayerControlMode _mode = PlayerControlMode.list;
  bool _lyricsMode = false;
  bool _queueOpen = false;
  bool _lyricPanelOpen = false;
  double _coverDragX = 0;
  bool _nativeTimeline = false;
  bool _playing = false;
  String? _lyricRequestedId;

  // 过渡中的封面 FLIP 几何（舞台坐标系）。
  bool _morphing = false;
  bool _morphEntering = true;
  Rect? _coverFrom;
  Rect? _coverTo;
  double _lyricReveal = 96;
  final GlobalKey _stageKey = GlobalKey();
  final GlobalKey _coverSlotKey = GlobalKey();
  final GlobalKey _headerCoverKey = GlobalKey();
  final GlobalKey _lyricAreaKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 240),
    );
    _morph = AnimationController(vsync: this, duration: _morphEnterDuration);
    _position = ValueNotifier<double>(0);
    _clock.addListener(_onClockTick);
    _clock.addStatusListener(_onClockStatus);
    final PlayerState initial = ref.read(playerProvider);
    _nativeTimeline = _usesNativeTimeline(initial);
    _playing = initial.playing;
    ref.listenManual<PlayerState>(playerProvider, _onPlayerChanged);
    if (initial.playing && !_nativeTimeline) {
      _clock.forward();
    }
  }

  @override
  void dispose() {
    _clock.stop();
    _clock.removeListener(_onClockTick);
    _clock.removeStatusListener(_onClockStatus);
    _clock.dispose();
    _morph.dispose();
    _position.dispose();
    super.dispose();
  }

  bool _usesNativeTimeline(PlayerState state) => state.nativeConnected && state.durationMs > 0;

  void _onClockTick() {
    if (_nativeTimeline) return;
    // 取整到毫秒：避免 seek 到整秒后 value * 240 出现 83.9999 被 floor 成 1:23。
    final double raw = _clock.value * _demoDurationSeconds;
    _position.value = (raw * 1000).round() / 1000;
  }

  void _onClockStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (_playing && !_nativeTimeline) {
      _clock.forward(from: 0);
    }
  }

  void _onPlayerChanged(PlayerState? previous, PlayerState next) {
    final bool native = _usesNativeTimeline(next);
    _nativeTimeline = native;
    _playing = next.playing;
    if (previous == null || previous.track.id != next.track.id) {
      _lyricsMode = false;
      _resetMorph();
      _coverDragX = 0;
      _clock.stop();
      _clock.value = 0;
      _position.value = native ? next.positionMs / 1000 : 0;
      if (next.playing && !native) _clock.forward(from: 0);
      return;
    }
    if (native) {
      _clock.stop();
      _position.value = next.positionMs / 1000;
      return;
    }
    if (next.playing && !previous.playing) {
      if (_clock.isCompleted) {
        _clock.forward(from: 0);
      } else {
        _clock.forward();
      }
    } else if (!next.playing && previous.playing) {
      _clock.stop();
    }
  }

  void _togglePlay() {
    ref.read(playerProvider.notifier).togglePlay();
  }

  /// 量一个节点在「移动端舞台」坐标系里的矩形（含 FittedBox 缩放）；量不到返回 null。
  Rect? _rectInStage(GlobalKey key) {
    final RenderObject? target = key.currentContext?.findRenderObject();
    final RenderObject? stageBox = _stageKey.currentContext?.findRenderObject();
    if (target is! RenderBox || stageBox is! RenderBox || !target.hasSize) return null;
    final Offset origin = target.localToGlobal(Offset.zero, ancestor: stageBox);
    final Offset far = target.localToGlobal(
      Offset(target.size.width, target.size.height),
      ancestor: stageBox,
    );
    return Rect.fromPoints(origin, far);
  }

  void _resetMorph() {
    if (_morph.isAnimating) _morph.stop();
    _morph.value = 0;
    _morphing = false;
    _coverFrom = null;
    _coverTo = null;
  }

  /// 移动端封面 ↔ 歌词模式：原版 `createMobilePlayerMotion().change()` 的 FLIP——
  /// 封面从大缩小飞到头部 48px 位（520/540ms，`cubic-bezier(.22,.82,.28,1.04)`），
  /// 离场层 300ms 淡出下移，入场歌词 45ms 后 420ms 淡入上移（距离取封面底到歌词顶）。
  void _setLyricsMode(bool next) {
    if (next == _lyricsMode) return;
    if (_morphing) _resetMorph();
    final bool entering = next;
    if (ZtMotion.reduced(context)) {
      setState(() => _lyricsMode = next);
      return;
    }
    final Rect? from = _rectInStage(entering ? _coverSlotKey : _headerCoverKey);
    if (from == null) {
      // 起点量不到（首帧还没布局）就直接切换，不硬造动画。
      setState(() => _lyricsMode = next);
      return;
    }
    setState(() {
      _lyricsMode = next;
      _morphEntering = entering;
      _morphing = true;
      _coverFrom = from;
      _coverTo = null;
    });
    _morph.duration = entering ? _morphEnterDuration : _morphExitDuration;
    _morph.value = 0;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted || !_morphing) return;
      final Rect? to = _rectInStage(entering ? _headerCoverKey : _coverSlotKey);
      if (to == null) {
        _resetMorph();
        setState(() {});
        return;
      }
      final Rect? area = entering ? _rectInStage(_lyricAreaKey) : null;
      if (area != null) {
        // 原版 `lyricRevealDistance`：封面底边到歌词区顶边的距离，夹在 28~160。
        _lyricReveal = (from.bottom - area.top).clamp(28.0, 160.0).toDouble();
      } else {
        _lyricReveal = 96;
      }
      setState(() => _coverTo = to);
      _morph.forward().whenCompleteOrCancel(() {
        if (!mounted) return;
        _resetMorph();
        setState(() {});
      });
    });
  }

  void _seek(double seconds) {
    final PlayerState state = ref.read(playerProvider);
    final bool native = _usesNativeTimeline(state);
    final double duration = native ? state.durationMs / 1000 : _demoDurationSeconds;
    final double target = seconds.clamp(0.0, duration).toDouble();
    if (native) {
      _position.value = target;
      ref.read(playerProvider.notifier).seek((target * 1000).round());
      return;
    }
    _clock.value = (target / _demoDurationSeconds).clamp(0.0, 1.0).toDouble();
    _position.value = target;
    if (state.playing) {
      if (_clock.value >= 1.0) {
        _clock.forward(from: 0);
      } else {
        _clock.forward();
      }
    }
  }

  /// 曲目变化时（含首帧）在下一帧请求歌词。
  ///
  /// 真核不可用时压根不碰 [lyricProvider]——播放页直接用演示歌词，降级环境与测试
  /// 里都不会多一次状态写入。放在 build 里靠 `_lyricRequestedId` 去重，切歌/首帧
  /// 各触发一次。
  void _scheduleLyricLoad(ZtTrack track) {
    if (!ref.read(lyricServiceAvailableProvider)) return;
    // 没有 id 的曲目无从请求，也别每帧重复排回调。
    if (track.id.trim().isEmpty) return;
    // 只认「provider 已经跟到这首歌」；状态被 clear() 掉后下一帧会再排一次。
    if (_lyricRequestedId == track.id && ref.read(lyricProvider).trackId == track.id) return;
    _lyricRequestedId = track.id;
    WidgetsBinding.instance.addPostFrameCallback((Duration _) {
      if (!mounted) return;
      ref.read(lyricProvider.notifier).loadFor(track);
    });
  }

  /// 播放页该渲染哪一份歌词：真实歌词（`netease` / `none`）、手动匹配结果或演示回退。
  _LyricRender _resolveLyric(ZtTrack track) {
    final LyricState lyric = ref.watch(lyricProvider);
    if (lyric.trackId == track.id) {
      // 已经有行可显示时不再切到「歌词加载中…」，retry 不该让歌词闪空。
      return (
        lines: lyric.lines,
        source: lyric.source,
        loading: lyric.loading && lyric.lines.isEmpty,
        manual: lyric.manual,
        instrumental: lyric.instrumental,
      );
    }
    // 切歌后 provider 还没跟上来：真核可用时走加载态，不把上一首的词错当成这一首的；
    // 真核不可用时（含手动匹配前）直接用演示歌词。
    if (!ref.watch(lyricServiceAvailableProvider)) {
      return (
        lines: ztDemoLyricLines,
        source: LyricSource.demo,
        loading: false,
        manual: false,
        instrumental: false,
      );
    }
    return (
      lines: const <ZtLyricLine>[],
      source: LyricSource.none,
      loading: true,
      manual: false,
      instrumental: false,
    );
  }

  /// 底部「歌词来源：…」小字；对照原版 `PlayerLyrics.svelte` 的
  /// `sourceLabel && (source !== 'netease' || manual)`：网易云真实歌词除非手动匹配，否则
  /// 不显示来源行；无歌词时同样不显示。
  String? _lyricSourceLabel(_LyricRender lyric) {
    switch (lyric.source) {
      case LyricSource.netease:
        return lyric.manual ? '网易云音乐' : null;
      case LyricSource.demo:
        return '演示数据';
      case LyricSource.none:
        return lyric.manual ? '本地歌词' : null;
    }
  }

  /// 红心：状态与歌曲菜单/操作条共用 [likeProvider]，核可用时走 `/like`（失败由
  /// [LikeController] 回滚），核不可用时只在本地切换、不提示。
  Future<void> _toggleLike(ZtTrack track) async {
    final LikeToggleResult result =
        await ref.read(likeProvider.notifier).toggle(track);
    if (!mounted || result.ok || result.error == null) return;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(result.error!),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _cycleMode() {
    setState(() {
      _mode = _mode == PlayerControlMode.list
          ? PlayerControlMode.repeat
          : _mode == PlayerControlMode.repeat
              ? PlayerControlMode.shuffle
              : PlayerControlMode.list;
    });
  }

  void _close() {
    Navigator.of(context).maybePop();
  }

  Future<void> _openQueue(BuildContext context) async {
    if (_queueOpen) return;
    setState(() => _queueOpen = true);
    await showQueuePanel(context);
    if (mounted) setState(() => _queueOpen = false);
  }

  Future<void> _openLyricMatch(BuildContext context) async {
    if (_lyricPanelOpen) return;
    setState(() => _lyricPanelOpen = true);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
        height: MediaQuery.sizeOf(sheetContext).height * 0.75,
        clipBehavior: Clip.antiAlias,
        decoration: const BoxDecoration(
          color: Color(0xFF141826),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        // 播放页始终是深色底，歌词匹配面板固定用深色主题保证对比度。
        child: SafeArea(
          top: false,
          child: Theme(
            data: buildZtTheme(Brightness.dark),
            child: const LyricMatchPanel(),
          ),
        ),
      ),
    );
    if (mounted) setState(() => _lyricPanelOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final PlayerState state = ref.watch(playerProvider);
    final ZtTrack track = state.track;
    // 覆盖表优先，没记过就回退曲目自带的 liked；watch 让红心随共享状态刷新。
    final bool liked = ref.watch(likeProvider)[track.id] ?? track.liked;
    final bool native = _usesNativeTimeline(state);
    final double duration = native ? state.durationMs / 1000 : _demoDurationSeconds;
    final TargetPlatform platform = ref.watch(platformProvider);
    _scheduleLyricLoad(track);
    final _LyricRender lyric = _resolveLyric(track);

    return Theme(
      data: buildZtTheme(Brightness.dark),
      child: Scaffold(
        backgroundColor: const Color(0xFF171719),
        // 原版桌面：ESC 关闭舞台（dialogFocus），顶部居中把手点击/下拉关闭。
        body: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            // 有弹层（队列/更多菜单/设置面板）盖在上面时不抢 ESC，先由弹层处理。
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (ModalRoute.of(context)?.isCurrent ?? false) _close();
            },
          },
          child: Focus(
            autofocus: true,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 原版的 `paused` 跟着「播放面是否打开 / 是否在做模式过渡」，不跟播放暂停；
                // Android（`html.mobile-runtime`）下渐变场 animation:none，所以不漂移。
                PlayerBackground(
                  coverColors: track.coverColors,
                  paused: _morphing,
                  drift: platform != TargetPlatform.android,
                ),
                SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // Android 始终走手持端布局；桌面端宽 > 高或宽 ≥ 900 时用两栏桌面布局。
                      final bool mobile = platform == TargetPlatform.android ||
                          !(constraints.maxWidth > constraints.maxHeight || constraints.maxWidth >= 900);
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: mobile
                                ? _buildMobile(context, state, track, duration, constraints, lyric, liked)
                                : _buildDesktop(context, state, track, duration, constraints, lyric, liked),
                          ),
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: Center(child: PlayerCloseHandle(onClose: _close)),
                          ),
                          // 「正在播放」小标只属于手持端；原版桌面（PCPlayer）没有左上角控件。
                          if (mobile) Positioned(top: 12, left: 16, child: PlayerTopLeftLabel(onClose: _close)),
                          if (!mobile) _buildDesktopTopRight(context, state.volume),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktopTopRight(BuildContext context, double volume) {
    return Positioned(
      top: 12,
      right: 16,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerVolumePill(
            volume: volume,
            onChanged: (v) => ref.read(playerProvider.notifier).setVolume(v),
            onToggleMute: () => ref.read(playerProvider.notifier).toggleMute(),
          ),
          const SizedBox(width: 8),
          PlayerGlassPill(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PlayerGlassIconButton(
                  icon: Icons.subtitles_outlined,
                  semanticLabel: '歌词匹配',
                  onTap: () => _openLyricMatch(context),
                ),
                PlayerGlassIconButton(
                  icon: Icons.tune,
                  semanticLabel: '播放设置',
                  onTap: () => showPlayerSecondarySheet(context),
                ),
                PlayerGlassIconButton(
                  icon: Icons.more_horiz,
                  semanticLabel: '更多',
                  onTap: () => showPlayerMoreMenu(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktop(
    BuildContext context,
    PlayerState state,
    ZtTrack track,
    double duration,
    BoxConstraints constraints,
    _LyricRender lyric,
    bool liked,
  ) {
    final double width = constraints.maxWidth;
    final double height = constraints.maxHeight;
    final double scale = math.min(width / 1180, height / 760).clamp(0.62, 1.35).toDouble();
    final double padH = 56 * scale;
    final double padTop = math.max(56 * scale, 52.0);
    final double padBottom = 40 * scale;
    final double gap = 48 * scale;
    final double leftWidth = math.max(0.0, (width - padH * 2 - gap) / 2.35);
    final double coverMax = 372 * scale;
    final double availableHeight = height - padTop - padBottom;
    final double titleSize = (26 * scale).clamp(19.0, 31.0).toDouble();
    final double subSize = (15 * scale).clamp(12.0, 17.0).toDouble();
    final double playSize = (74 * scale).clamp(62.0, 82.0).toDouble();
    // 封面下方固定高度：封面与信息间距 + 曲目信息 + 间距 + 进度条 + 控制行 + 余量。
    final double belowCover = 36 * scale +
        (titleSize * 1.2 + (6 * scale).clamp(4.0, 8.0) + subSize * 1.4) +
        44 +
        (12 * scale).clamp(8.0, 16.0).toDouble() +
        playSize +
        20 * scale;
    final double coverSize = math.max(48.0, math.min(math.min(coverMax, leftWidth), availableHeight - belowCover));

    final Widget left = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        PlayerCover(
          colors: track.coverColors,
          label: track.coverLabel,
          size: coverSize,
          radius: ZtRadii.xl,
          playing: state.playing,
        ),
        SizedBox(height: 18 * scale),
        SizedBox(width: coverSize, child: _buildDesktopTrackInfo(context, track, scale, liked)),
        SizedBox(height: 18 * scale),
        // 原版 `.ly-left-controls` 宽度 = 封面宽（`.ly-left-cover` 的 100%）。
        SizedBox(width: coverSize, child: _buildDesktopControls(context, state, duration, scale)),
      ],
    );

    final Widget right = Stack(
      children: [
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.only(top: 24 * scale, bottom: 18 * scale),
            child: PlayerLyricsView(
              lines: lyric.lines,
              position: _position,
              layout: LyricLayout.desktop,
              scale: scale,
              showTranslation: _showTranslation,
              onSeek: _seek,
              loading: lyric.loading,
              sourceLabel: _lyricSourceLabel(lyric),
              manual: lyric.manual,
              instrumental: lyric.instrumental,
            ),
          ),
        ),
        Positioned(
          right: (28 * scale).clamp(16.0, 36.0).toDouble(),
          bottom: (24 * scale).clamp(14.0, 30.0).toDouble(),
          child: PlayerLyricDock(
            showTranslation: _showTranslation,
            menuOpen: _lyricPanelOpen,
            onToggleTranslation: () => setState(() => _showTranslation = !_showTranslation),
            onLyricSettings: () => _openLyricMatch(context),
          ),
        ),
      ],
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(padH, padTop, padH, padBottom),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 100, child: left),
          SizedBox(width: gap),
          Expanded(flex: 135, child: right),
        ],
      ),
    );
  }

  Widget _buildDesktopTrackInfo(BuildContext context, ZtTrack track, double scale, bool liked) {
    final ZtColors c = ZtColors.of(context);
    final double titleSize = (26 * scale).clamp(19.0, 31.0).toDouble();
    final double subSize = (15 * scale).clamp(12.0, 17.0).toDouble();
    final double subGap = (6 * scale).clamp(4.0, 8.0).toDouble();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
                  fontSize: titleSize,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: Colors.white,
                ),
              ),
              SizedBox(height: subGap),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: subSize,
                        color: Colors.white.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                  Text(
                    ' — ',
                    style: TextStyle(
                      fontSize: subSize,
                      color: Colors.white.withValues(alpha: 0.28),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      track.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: subSize,
                        color: Colors.white.withValues(alpha: 0.52),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(width: (10 * scale).clamp(6.0, 14.0).toDouble()),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PlayerActionCircle(
              icon: liked ? Icons.favorite : Icons.favorite_border,
              semanticLabel: liked ? '取消喜欢' : '喜欢',
              onTap: () => _toggleLike(track),
              // 原版 `.ly-star-btn`：未喜欢是 `#fff`、hover 仍 `#fff`；喜欢态保持主色。
              color: liked ? c.accent : Colors.white,
              hoverColor: liked ? c.accent : Colors.white,
            ),
            const SizedBox(width: 6),
            PlayerActionCircle(
              icon: Icons.more_horiz,
              semanticLabel: '更多',
              iconSize: 20,
              // 原版 `.zt-more-glyph` 把三点横排旋转 90° 成竖排。
              iconQuarterTurns: 1,
              onTap: () => showPlayerMoreMenu(context),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDesktopControls(BuildContext context, PlayerState state, double duration, double scale) {
    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PlayerProgressBar(
            position: _position,
            duration: duration,
            scale: scale,
            mobile: false,
            // 演示数据按默认音质档位显示（原版 `playbackQualityLabel('standard')` → 标准）。
            qualityLabel: '标准',
            onSeek: _seek,
          ),
          SizedBox(height: (12 * scale).clamp(8.0, 16.0).toDouble()),
          PlayerDesktopPlayRow(
            scale: scale,
            mode: _mode,
            playing: state.playing,
            queueActive: _queueOpen,
            onCycleMode: _cycleMode,
            onPrevious: () => ref.read(playerProvider.notifier).previous(),
            onTogglePlay: _togglePlay,
            onNext: () => ref.read(playerProvider.notifier).next(),
            onQueue: () => _openQueue(context),
          ),
        ],
      ),
    );
  }

  /// 移动端舞台：普通模式（封面 + 信息 + 控制 + 页脚）与歌词模式（头部 + 歌词区）之间的
  /// 过渡在这里合成——两层都挂在同一个 Stack 里，坐标才量得准、飞得对。
  Widget _buildMobile(
    BuildContext context,
    PlayerState state,
    ZtTrack track,
    double duration,
    BoxConstraints constraints,
    _LyricRender lyric,
    bool liked,
  ) {
    final double width = constraints.maxWidth;
    final double height = constraints.maxHeight;
    final double gap = (height * 0.0285).clamp(10.0, 24.0).toDouble();
    final double topPad = (height * 0.0664).clamp(36.0, 56.0).toDouble();
    final double bottomPad = (height * 0.0237).clamp(8.0, 20.0).toDouble();
    final double controlsHeight = (height * 0.21).clamp(160.0, 176.0).toDouble();
    final double horizontalPad = math.max(24.0, (width - 480) / 2);

    if (!_morphing) {
      return Stack(
        key: _stageKey,
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: _lyricsMode
                ? _buildMobileLyricsLayer(track, lyric, liked, gap, horizontalPad, bottomPad)
                : _buildMobileCoverLayer(
                    track, state, duration, liked, gap, horizontalPad, topPad, bottomPad,
                    height, controlsHeight, width,
                  ),
          ),
        ],
      );
    }

    final Widget outgoing = _morphEntering
        ? _buildMobileCoverLayer(track, state, duration, liked, gap, horizontalPad, topPad, bottomPad,
            height, controlsHeight, width)
        : _buildMobileLyricsLayer(track, lyric, liked, gap, horizontalPad, bottomPad);
    final Widget incoming = _morphEntering
        ? _buildMobileLyricsLayer(track, lyric, liked, gap, horizontalPad, bottomPad)
        : _buildMobileCoverLayer(track, state, duration, liked, gap, horizontalPad, topPad, bottomPad,
            height, controlsHeight, width);

    return Stack(
      key: _stageKey,
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: _morph,
          builder: (context, _) {
            final double p = _morph.value;
            final double elapsed =
                (_morph.duration ?? Duration.zero).inMilliseconds.toDouble() * p;
            // 出场层：chromeDuration 300ms 淡出 + 下移；入场层：45ms 后 contentDuration 420ms 淡入上移。
            final double outT = _morphSegment(elapsed, 0.0, _morphChrome.inMilliseconds.toDouble());
            final double inT = _morphSegment(
              elapsed,
              _morphEntering ? _morphContentDelay.inMilliseconds.toDouble() : 0.0,
              _morphContent.inMilliseconds.toDouble(),
            );
            final double outEased = _morphContentCurve.transform(outT);
            final double inEased = _morphContentCurve.transform(inT);
            final double outDy = (_morphEntering ? 24.0 : 42.0) * outEased;
            final double inDy = (_morphEntering ? _lyricReveal : 22.0) * (1 - inEased);
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: Opacity(
                      opacity: (1 - outEased).clamp(0.0, 1.0).toDouble(),
                      child: Transform.translate(offset: Offset(0, outDy), child: outgoing),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Opacity(
                    opacity: inEased.clamp(0.0, 1.0).toDouble(),
                    child: Transform.translate(offset: Offset(0, inDy), child: incoming),
                  ),
                ),
                Positioned.fromRect(
                  rect: _flyingCoverRect(),
                  child: IgnorePointer(child: _buildFlyingCover(track, state.playing)),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  static double _morphSegment(double elapsedMs, double startMs, double durationMs) {
    if (durationMs <= 0) return 1.0;
    return ((elapsedMs - startMs) / durationMs).clamp(0.0, 1.0).toDouble();
  }

  /// 飞行中的封面矩形：原版对 `.am-flying-cover` 做 from→to 的 translate+scale，这里等价插值。
  Rect _flyingCoverRect() {
    final Rect? from = _coverFrom;
    final Rect? to = _coverTo;
    if (from == null) return Rect.zero;
    if (to == null) return from;
    return Rect.lerp(from, to, _morphCurve.transform(_morph.value))!;
  }

  Widget _buildFlyingCover(ZtTrack track, bool playing) {
    final Rect rect = _flyingCoverRect();
    final double size = math.max(1.0, rect.width);
    // 圆角两端都用 8%（原版 `--radius-artwork`），落地与真实头部封面一致。
    return PlayerCover(
      colors: track.coverColors,
      label: track.coverLabel,
      size: size,
      radius: size * 0.08,
      playing: playing,
      shadow: false,
    );
  }

  Widget _buildMobileCoverLayer(
    ZtTrack track,
    PlayerState state,
    double duration,
    bool liked,
    double gap,
    double horizontalPad,
    double topPad,
    double bottomPad,
    double height,
    double controlsHeight,
    double width,
  ) {
    final double innerHeight = height - topPad - bottomPad;
    final double coverHeight = math.max(0.0, innerHeight - 3 * gap - controlsHeight - 132);
    final double availableCover = innerHeight - 3 * gap - controlsHeight - 48 - 64;
    final double coverSize = math.max(
      48.0,
      math.min(math.min(width - horizontalPad * 2, math.min(coverHeight, availableCover)), 340.0),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPad, topPad, horizontalPad, bottomPad),
      child: Column(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _buildMobileCover(track, state.playing, coverSize, visible: !_morphing),
              ),
            ),
          ),
          SizedBox(height: gap),
          _buildMobileTrackInfo(context, track, liked),
          SizedBox(height: gap),
          SizedBox(
            height: controlsHeight,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.start,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 300),
                    child: PlayerProgressBar(
                      position: _position,
                      duration: duration,
                      scale: 1,
                      mobile: true,
                      onSeek: _seek,
                    ),
                  ),
                ),
                SizedBox(height: (height * 0.028).clamp(12.0, 20.0).toDouble()),
                PlayerMobilePlayRow(
                  playing: state.playing,
                  onPrevious: () => ref.read(playerProvider.notifier).previous(),
                  onTogglePlay: _togglePlay,
                  onNext: () => ref.read(playerProvider.notifier).next(),
                ),
              ],
            ),
          ),
          SizedBox(height: gap),
          SizedBox(
            height: 48,
            child: PlayerMobileFooter(
              mode: _mode,
              onLyrics: () => _setLyricsMode(true),
              onLyricsLongPress: () => _openLyricMatch(context),
              onCycleMode: _cycleMode,
              onQueue: () => _openQueue(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLyricsLayer(
    ZtTrack track,
    _LyricRender lyric,
    bool liked,
    double gap,
    double horizontalPad,
    double bottomPad,
  ) {
    return Padding(
      // 顶部让出左上角收起按钮（12 + 32）的位置。
      padding: EdgeInsets.fromLTRB(horizontalPad, 44, horizontalPad, bottomPad),
      child: Column(
        children: [
          SizedBox(
            height: _lyricsHeaderHeight,
            child: _buildMobileLyricsHeader(context, track, liked, coverVisible: !_morphing),
          ),
          SizedBox(height: gap),
          Expanded(
            child: PlayerLyricsView(
              key: _lyricAreaKey,
              lines: lyric.lines,
              position: _position,
              layout: LyricLayout.mobile,
              showTranslation: _showTranslation,
              onSeek: _seek,
              loading: lyric.loading,
              sourceLabel: _lyricSourceLabel(lyric),
              manual: lyric.manual,
              instrumental: lyric.instrumental,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobileCover(ZtTrack track, bool playing, double size, {bool visible = true}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _setLyricsMode(true),
      onHorizontalDragUpdate: (details) {
        setState(() {
          _coverDragX = (_coverDragX + details.delta.dx * 0.4).clamp(-48.0, 48.0).toDouble();
        });
      },
      onHorizontalDragEnd: (details) {
        final double dx = _coverDragX;
        setState(() => _coverDragX = 0);
        if (dx < -24) {
          ref.read(playerProvider.notifier).next();
        } else if (dx > 24) {
          ref.read(playerProvider.notifier).previous();
        }
      },
      onHorizontalDragCancel: () {
        if (_coverDragX != 0) setState(() => _coverDragX = 0);
      },
      child: Transform.translate(
        offset: Offset(_coverDragX, 0),
        // 过渡期间真实封面留位但不画，由飞行层接手（原版 `.am-flying-cover` 的 FLIP）。
        child: Opacity(
          opacity: visible ? 1 : 0,
          child: PlayerCover(
            key: _coverSlotKey,
            colors: track.coverColors,
            label: track.coverLabel,
            size: size,
            radius: size * 0.08,
            playing: playing,
            shadow: false,
          ),
        ),
      ),
    );
  }

  Widget _buildMobileTrackInfo(BuildContext context, ZtTrack track, bool liked) {
    final ZtColors c = ZtColors.of(context);
    final double width = MediaQuery.sizeOf(context).width;
    final double titleSize = (width * 0.048).clamp(18.0, 20.0).toDouble();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                track.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: titleSize,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: titleSize,
                  fontWeight: FontWeight.w700,
                  color: Colors.white.withValues(alpha: 0.75),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        PlayerActionCircle(
          icon: liked ? Icons.favorite : Icons.favorite_border,
          semanticLabel: liked ? '取消喜欢' : '喜欢',
          onTap: () => _toggleLike(track),
          color: liked ? c.accent : Colors.white,
          hoverColor: liked ? c.accent : Colors.white,
        ),
        const SizedBox(width: 8),
        PlayerActionCircle(
          icon: Icons.more_horiz,
          semanticLabel: '更多',
          onTap: () => showPlayerMoreMenu(context),
        ),
      ],
    );
  }

  Widget _buildMobileLyricsHeader(
    BuildContext context,
    ZtTrack track,
    bool liked, {
    bool coverVisible = true,
  }) {
    final ZtColors c = ZtColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _setLyricsMode(false),
      child: Row(
        children: [
          // 过渡期间由飞行层接管绘制，这里保留占位让布局与终点位置始终对得上。
          Opacity(
            opacity: coverVisible ? 1 : 0,
            child: PlayerCover(
              key: _headerCoverKey,
              colors: track.coverColors,
              label: track.coverLabel,
              size: _lyricsHeaderCover,
              radius: _lyricsHeaderCover * 0.08,
              shadow: false,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white),
                ),
                const SizedBox(height: 2),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, color: Colors.white.withValues(alpha: 0.65)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          PlayerPressableCircle(
            size: 40,
            onTap: () => setState(() => _showTranslation = !_showTranslation),
            semanticLabel: '双语翻译',
            color: _showTranslation ? Colors.white.withValues(alpha: 0.14) : Colors.transparent,
            pressedScale: 0.92,
            child: Icon(
              Icons.translate,
              size: 20,
              color: _showTranslation ? Colors.white : Colors.white.withValues(alpha: 0.72),
            ),
          ),
          const SizedBox(width: 4),
          PlayerActionCircle(
            icon: liked ? Icons.favorite : Icons.favorite_border,
            semanticLabel: liked ? '取消喜欢' : '喜欢',
            onTap: () => _toggleLike(track),
            color: liked ? c.accent : Colors.white,
            hoverColor: liked ? c.accent : Colors.white,
          ),
          const SizedBox(width: 6),
          PlayerActionCircle(
            icon: Icons.more_horiz,
            semanticLabel: '更多',
            onTap: () => showPlayerMoreMenu(context),
          ),
        ],
      ),
    );
  }
}
