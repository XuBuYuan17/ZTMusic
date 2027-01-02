import 'dart:ui' show FontFeature, ImageFilter, TileMode;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/player/queue_panel.dart';
import '../models/models.dart';
import '../pages/player_page.dart';
import '../state/like_providers.dart';
import '../state/lyric_providers.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/lyric_view.dart' show ZtLyricLine;
import '../widgets/pressable.dart';

/// PC 外壳底部悬浮播放条。
///
/// 对照 `origin/DEV:src/lib/components/PlayerBar.svelte`（把 `desktop` 透传给
/// `MobileMiniPlayer.svelte` 渲染）与 `src/styles/player-bar.css` 的
/// `.player-bar.desktop-mini-player` 规则：
/// 高 62px、`border-radius: var(--radius-editorial)`=18、`padding: 0 12px 0 16px`、
/// 1px `--border` 描边、`--dock-glass-bg` 半透明底 + `blur(24px)` 毛玻璃、
/// `--dock-glass-shadow` 投影与 1px 顶部内高光；
/// 顶边 `.mini-player-seek` 默认 2.5px，悬停/聚焦/拖拽展开到 6px 并显露 8px 圆点，
/// 拖拽仅预览、松手提交，支持方向键 ±5s 与 Home/End；
/// 音量滑杆改为按钮上方 156×40 悬浮胶囊（不挤压曲目区，点外部与 Esc 关闭）。
///
/// 定位（`.player-bar-wrap`）由 `app_shell.dart` 负责：
/// `bottom: 24px`、`left: 12px + 侧栏 + 10px`、`right: 12px`、`max-width: 760px` 居中。
class PlayerBar extends ConsumerStatefulWidget {
  const PlayerBar({super.key});

  /// `.player-bar-wrap .player-bar { max-width: 760px }`
  static const double maxWidth = 760;

  /// `.player-bar.desktop-mini-player { height: 62px }`
  static const double height = 62;

  /// `.player-bar.desktop-mini-player { border-radius: var(--radius-editorial) }`
  static const double borderRadius = ZtRadii.editorial;

  @override
  ConsumerState<PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends ConsumerState<PlayerBar>
    with SingleTickerProviderStateMixin {
  /// `--desktop-mini-control-size`
  static const double _control = 40;

  /// `.mini-player-artwork` 44x44 / `--radius-sm`
  static const double _artwork = 44;

  /// `.desktop-mini-volume__track` 156x40，浮于音量键上方（避开 62px 条顶边进度条）。
  static const double _volumePopoverWidth = 156;
  static const double _volumePopoverHeight = 40;
  static const double _volumePopoverGap = 18;

  static const Duration _seekExpandDuration = Duration(milliseconds: 160);
  static const Duration _seekThumbFadeDuration = Duration(milliseconds: 140);
  static const Duration _volumeMotionDuration = Duration(milliseconds: 220);

  final LayerLink _volumeLink = LayerLink();
  final OverlayPortalController _volumeOverlay = OverlayPortalController();
  final Object _volumeTapRegionGroup = Object();
  final FocusNode _volumeButtonFocusNode = FocusNode(debugLabel: 'mini-volume');
  final FocusNode _seekFocusNode = FocusNode(debugLabel: 'mini-seek');

  late final AnimationController _volumeAnim = AnimationController(
    vsync: this,
    duration: _volumeMotionDuration,
    reverseDuration: const Duration(milliseconds: 140),
  )..addStatusListener((status) {
      if (status == AnimationStatus.dismissed && _volumeOverlay.isShowing) {
        _volumeOverlay.hide();
      }
    });
  late final CurvedAnimation _volumeCurve = CurvedAnimation(
    parent: _volumeAnim,
    curve: ZtMotion.outExpo,
    reverseCurve: ZtMotion.standard,
  );

  bool _volumeOpen = false;
  bool _queueOpen = false;
  bool _seekHovered = false;
  bool _seekFocused = false;
  double? _dragSeekRatio;
  String? _lastTrackId;

  @override
  void dispose() {
    if (_volumeOverlay.isShowing) {
      _volumeOverlay.hide();
    }
    _volumeCurve.dispose();
    _volumeAnim.dispose();
    _volumeButtonFocusNode.dispose();
    _seekFocusNode.dispose();
    super.dispose();
  }

  void _setVolumeOpen(bool open, {bool refocusButton = false}) {
    if (_volumeOpen == open) {
      if (!open && refocusButton) _volumeButtonFocusNode.requestFocus();
      return;
    }
    final reduced = ZtMotion.reduced(context);
    setState(() => _volumeOpen = open);
    if (open) {
      if (!_volumeOverlay.isShowing) _volumeOverlay.show();
      if (reduced) {
        _volumeAnim.value = 1;
      } else {
        _volumeAnim.forward();
      }
    } else {
      if (reduced) {
        _volumeAnim.value = 0;
        if (_volumeOverlay.isShowing) _volumeOverlay.hide();
      } else {
        _volumeAnim.reverse();
      }
      if (refocusButton) _volumeButtonFocusNode.requestFocus();
    }
  }

  /// 红心状态与全屏播放页、歌曲菜单共用 [likeProvider]：核可用时走 `/like`
  /// （失败由 [LikeController] 回滚并提示），核不可用时只在本地切换、不提示。
  Future<void> _toggleLike(ZtTrack track) async {
    final result = await ref.read(likeProvider.notifier).toggle(track);
    if (!mounted || result.ok || result.error == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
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

  Future<void> _openQueue() async {
    if (_queueOpen) return;
    setState(() => _queueOpen = true);
    try {
      await showQueuePanel(context);
    } finally {
      if (mounted) setState(() => _queueOpen = false);
    }
  }

  /// `clock(seconds)`：分:秒，不显示负剩余。
  static String _clock(int ms) {
    final total = ms > 0 ? ms ~/ 1000 : 0;
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  /// 原生时长未上报时退回曲目元数据的 `m:ss` 字符串。
  static int _parseDuration(String text) {
    final parts = text.split(':');
    if (parts.length == 2) {
      final m = int.tryParse(parts[0].trim()) ?? 0;
      final s = int.tryParse(parts[1].trim()) ?? 0;
      return (m * 60 + s) * 1000;
    }
    final s = int.tryParse(text.trim());
    return s == null ? 0 : s * 1000;
  }

  /// 查找当前时间对应的有效歌词行（与 `useLyrics` highlightIndex 一致）。
  static ZtLyricLine? _activeLyric(
    LyricState lyricState,
    String trackId,
    int positionMs,
  ) {
    if (lyricState.trackId != trackId || lyricState.lines.isEmpty) return null;
    final sec = positionMs / 1000.0;
    ZtLyricLine? matched;
    for (final line in lyricState.lines) {
      if (line.time <= sec + 0.05) {
        matched = line;
      } else {
        break;
      }
    }
    if (matched == null || matched.text.trim().isEmpty) return null;
    return matched;
  }

  double? _ratioForDx(double dx, double width, int totalMs) {
    if (width <= 0 || totalMs <= 0) return null;
    return (dx / width).clamp(0.0, 1.0).toDouble();
  }

  void _commitSeekRatio(double ratio, int totalMs) {
    if (totalMs <= 0) return;
    final targetMs = (ratio.clamp(0.0, 1.0) * totalMs).round();
    ref.read(playerProvider.notifier).seek(targetMs);
  }

  void _stepSeek(int currentMs, int deltaMs, int totalMs) {
    if (totalMs <= 0) return;
    final next = (currentMs + deltaMs).clamp(0, totalMs);
    ref.read(playerProvider.notifier).seek(next);
  }

  KeyEventResult _handleSeekKey(
    KeyEvent event,
    int currentMs,
    int totalMs,
  ) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (totalMs <= 0) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown) {
      _stepSeek(currentMs, -5000, totalMs);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp) {
      _stepSeek(currentMs, 5000, totalMs);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      ref.read(playerProvider.notifier).seek(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      ref.read(playerProvider.notifier).seek(totalMs);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _handleVolumeEscape(KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        _volumeOpen) {
      _setVolumeOpen(false, refocusButton: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final state = ref.watch(playerProvider);
    final track = state.track;
    final player = ref.read(playerProvider.notifier);

    if (_lastTrackId != track.id) {
      _lastTrackId = track.id;
      _dragSeekRatio = null;
    }

    final totalMs = state.durationMs > 0
        ? state.durationMs
        : _parseDuration(track.duration);
    final committedProgress = totalMs > 0
        ? (state.positionMs / totalMs).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final progress = _dragSeekRatio ?? committedProgress;
    final displayMs = _dragSeekRatio != null && totalMs > 0
        ? (_dragSeekRatio! * totalMs).round()
        : state.positionMs;
    final playbackLoading = state.buffering && !state.playing;
    // 覆盖表优先，没记过就回退曲目自带的 liked。
    final liked = ref.watch(likeProvider)[track.id] ?? track.liked;
    final lyricState = ref.watch(lyricProvider);
    final activeLyric = state.playing && !playbackLoading
        ? _activeLyric(lyricState, track.id, displayMs)
        : null;

    // `--dock-glass-*`（origin/DEV:src/app.css）
    final glassFill = dark
        ? const Color(0xF71C1C1E) // rgba(28,28,30,.97)
        : const Color(0xF7FAF9F7); // rgba(250,249,247,.97)
    final glassShadow = dark
        ? const Color(0x5C000000) // rgba(0,0,0,.36)
        : const Color(0x1A141416); // rgba(20,20,22,.10)
    final topHighlight = dark
        ? const Color(0x14FFFFFF) // inset 0 1px 0 rgba(255,255,255,.08)
        : const Color(0xCCFFFFFF); // inset 0 1px 0 rgba(255,255,255,.8)

    final radius = BorderRadius.circular(PlayerBar.borderRadius);

    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: glassShadow,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          // CSS blur(24px) 的模糊半径约等于 Flutter 的 2 倍 sigma。
          filter: ImageFilter.blur(
            sigmaX: 12,
            sigmaY: 12,
            tileMode: TileMode.decal,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: glassFill,
              borderRadius: radius,
              border: Border.all(color: c.divider),
            ),
            child: SizedBox(
              width: double.infinity,
              height: PlayerBar.height,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  // 原版在窗口 ≤899px 时隐藏 `.desktop-mini-extra`，
                  // 这里按播放条实际可用宽度分级退让，避免窄窗口溢出。
                  final showTime = width >= 640;
                  final showSkip = width >= 520;
                  final showLike = width >= 560;
                  final showVolume = width >= 640;

                  if (!showVolume && _volumeOpen) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && _volumeOpen) _setVolumeOpen(false);
                    });
                  }

                  return Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      // `--dock-glass-shadow` 的 1px 顶部内高光。
                      Positioned(
                        top: 1,
                        left: 1,
                        right: 1,
                        child: IgnorePointer(
                          child: ColoredBox(
                            color: topHighlight,
                            child: const SizedBox(height: 1),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
                        child: Row(
                          children: <Widget>[
                            // `.mini-player-open`：flex 1，点击进全屏播放页
                            Expanded(
                              child: ZtPressable(
                                semanticLabel: '打开播放页：${track.title}',
                                pressedScale: 0.99,
                                onTap: () => openPlayerPage(context),
                                child: SizedBox(
                                  height: 48,
                                  child: Row(
                                    children: <Widget>[
                                      CoverArt(
                                        colors: track.coverColors,
                                        label: track.coverLabel,
                                        size: _artwork,
                                        radius: ZtRadii.sm,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: _trackMeta(
                                          c: c,
                                          dark: dark,
                                          track: track,
                                          loading: playbackLoading,
                                          lyric: activeLyric,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (showTime) ...<Widget>[
                              _time(c, displayMs, totalMs),
                              const SizedBox(width: 4),
                            ],
                            if (showSkip) ...<Widget>[
                              _button(
                                c,
                                Icons.skip_previous_rounded,
                                21,
                                '上一首',
                                player.previous,
                              ),
                              const SizedBox(width: 4),
                            ],
                            _playButton(
                              c,
                              playing: state.playing,
                              loading: playbackLoading,
                              onTap: player.togglePlay,
                            ),
                            const SizedBox(width: 4),
                            if (showSkip) ...<Widget>[
                              _button(
                                c,
                                Icons.skip_next_rounded,
                                21,
                                '下一首',
                                player.next,
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (showLike) ...<Widget>[
                              _button(
                                c,
                                liked
                                    ? Icons.favorite
                                    : Icons.favorite_border,
                                19,
                                liked ? '取消喜欢' : '喜欢',
                                () => _toggleLike(track),
                                foreground:
                                    liked ? c.accent : c.textSecondary,
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (showVolume) ...<Widget>[
                              _volume(c, dark, state, player),
                              const SizedBox(width: 4),
                            ],
                            _button(
                              c,
                              Icons.queue_music,
                              22,
                              '播放队列',
                              _openQueue,
                              foreground:
                                  _queueOpen ? c.accent : c.textSecondary,
                              circular: true,
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: _seek(
                          c: c,
                          progress: progress,
                          width: width,
                          displayMs: displayMs,
                          totalMs: totalMs,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// `.mini-player-info`：播放且命中歌词行时显示当前行（含译文），否则曲名/歌手或载入态。
  Widget _trackMeta({
    required ZtColors c,
    required bool dark,
    required ZtTrack track,
    required bool loading,
    required ZtLyricLine? lyric,
  }) {
    if (lyric != null && !loading) {
      final hasTranslation = lyric.translation != null &&
          lyric.translation!.trim().isNotEmpty &&
          lyric.translation!.trim() != lyric.text.trim();
      final lyricColor = dark
          ? Colors.white.withValues(alpha: 0.94)
          : Colors.black.withValues(alpha: 0.90);
      final transColor = dark
          ? Colors.white.withValues(alpha: 0.56)
          : Colors.black.withValues(alpha: 0.54);
      final duration =
          ZtMotion.effective(context, const Duration(milliseconds: 280));
      return AnimatedSwitcher(
        duration: duration,
        switchInCurve: ZtMotion.standard,
        switchOutCurve: ZtMotion.standard,
        layoutBuilder: (currentChild, previousChildren) => Align(
          alignment: Alignment.centerLeft,
          child: currentChild ?? const SizedBox.shrink(),
        ),
        transitionBuilder: (child, animation) {
          if (ZtMotion.reduced(context)) return child;
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.25),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          );
        },
        child: Column(
          key: ValueKey<String>('${lyric.time}-${lyric.text}'),
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              lyric.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                height: 16 / 13,
                fontWeight: FontWeight.w700,
                color: lyricColor,
              ),
            ),
            if (hasTranslation) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                lyric.translation!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  height: 13 / 11,
                  fontWeight: FontWeight.w500,
                  color: transColor,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          loading ? '正在载入…' : track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            height: 20 / 15,
            fontWeight: FontWeight.w500,
            color: c.text,
          ),
        ),
        if (!loading && track.artist.isNotEmpty)
          Text(
            track.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 16 / 12,
              color: c.textSecondary,
            ),
          ),
      ],
    );
  }

  /// `.mini-player-seek`：贴顶 2.5px，悬停/聚焦/拖拽展开到 6px 并显露 8px 圆点；
  /// 拖拽只预览，松手提交；支持键盘 ←/→/↑/↓ ±5s 与 Home/End。
  Widget _seek({
    required ZtColors c,
    required double progress,
    required double width,
    required int displayMs,
    required int totalMs,
  }) {
    final enabled = totalMs > 0;
    final dragging = _dragSeekRatio != null;
    final active = enabled && (_seekHovered || _seekFocused || dragging);
    final trackHeight = active ? 6.0 : 2.5;
    final expandDuration = ZtMotion.effective(context, _seekExpandDuration);
    final thumbDuration = ZtMotion.effective(context, _seekThumbFadeDuration);
    final thumbLeft = (width * progress - 4).clamp(0.0, (width - 8).clamp(0.0, width));

    return Semantics(
      slider: true,
      enabled: enabled,
      label: '播放进度',
      value: _clock(displayMs),
      increasedValue: enabled
          ? _clock((displayMs + 5000).clamp(0, totalMs))
          : null,
      decreasedValue: enabled
          ? _clock((displayMs - 5000).clamp(0, totalMs))
          : null,
      onIncrease: enabled ? () => _stepSeek(displayMs, 5000, totalMs) : null,
      onDecrease: enabled ? () => _stepSeek(displayMs, -5000, totalMs) : null,
      child: Focus(
        focusNode: _seekFocusNode,
        canRequestFocus: enabled,
        onFocusChange: (focused) {
          if (_seekFocused != focused) setState(() => _seekFocused = focused);
        },
        onKeyEvent: (node, event) => _handleSeekKey(event, displayMs, totalMs),
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) {
            if (!_seekHovered) setState(() => _seekHovered = true);
          },
          onExit: (_) {
            if (_seekHovered) setState(() => _seekHovered = false);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapUp: enabled
                ? (details) {
                    _seekFocusNode.requestFocus();
                    final ratio =
                        _ratioForDx(details.localPosition.dx, width, totalMs);
                    if (ratio != null) _commitSeekRatio(ratio, totalMs);
                  }
                : null,
            onHorizontalDragStart: enabled
                ? (details) {
                    _seekFocusNode.requestFocus();
                    final ratio =
                        _ratioForDx(details.localPosition.dx, width, totalMs);
                    if (ratio != null) setState(() => _dragSeekRatio = ratio);
                  }
                : null,
            onHorizontalDragUpdate: enabled
                ? (details) {
                    final ratio =
                        _ratioForDx(details.localPosition.dx, width, totalMs);
                    if (ratio != null && ratio != _dragSeekRatio) {
                      setState(() => _dragSeekRatio = ratio);
                    }
                  }
                : null,
            onHorizontalDragEnd: enabled
                ? (_) {
                    final ratio = _dragSeekRatio;
                    if (ratio != null) {
                      setState(() => _dragSeekRatio = null);
                      _commitSeekRatio(ratio, totalMs);
                    }
                  }
                : null,
            onHorizontalDragCancel: () {
              if (_dragSeekRatio != null) {
                setState(() => _dragSeekRatio = null);
              }
            },
            child: SizedBox(
              key: const ValueKey<String>('mini-player-seek'),
              height: 10,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Align(
                    alignment: Alignment.topCenter,
                    child: AnimatedContainer(
                      key: const ValueKey<String>('mini-player-seek-track'),
                      duration: expandDuration,
                      curve: ZtMotion.standard,
                      height: trackHeight,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: const Color(0x2E808080),
                        border: _seekFocused
                            ? Border(
                                bottom: BorderSide(color: c.accent, width: 1),
                              )
                            : null,
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: progress,
                          heightFactor: 1,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: c.accent,
                              borderRadius: const BorderRadius.horizontal(
                                right: Radius.circular(999),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (enabled)
                    Positioned(
                      left: thumbLeft,
                      top: (trackHeight / 2 - 4).clamp(0.0, 2.0),
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          key: const ValueKey<String>('mini-player-seek-thumb'),
                          opacity: active ? 1 : 0,
                          duration: thumbDuration,
                          curve: Curves.ease,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: c.accent,
                              shape: BoxShape.circle,
                            ),
                            child: const SizedBox(width: 8, height: 8),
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
    );
  }

  Widget _time(ZtColors c, int positionMs, int totalMs) {
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Semantics(
        label: '播放时间',
        child: Text(
          '${_clock(positionMs)} / ${_clock(totalMs)}',
          style: TextStyle(
            fontSize: 11,
            color: c.textSecondary,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }

  /// `.mini-player-play`：圆形 40×40 键，缓冲时显示载入指示器，播放/暂停切换按原版缩放旋转淡入。
  Widget _playButton(
    ZtColors c, {
    required bool playing,
    required bool loading,
    required VoidCallback onTap,
  }) {
    final label = loading ? '等待播放' : (playing ? '暂停' : '播放');
    final switchDuration =
        ZtMotion.effective(context, const Duration(milliseconds: 240));
    return ZtPressable(
      semanticLabel: label,
      hoverColor: c.hover,
      borderRadius: BorderRadius.circular(999),
      pressedScale: 0.82,
      onTap: onTap,
      child: SizedBox(
        width: _control,
        height: _control,
        child: Center(
          child: loading
              ? SizedBox(
                  key: const ValueKey<String>('mini-player-loading'),
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: c.text,
                  ),
                )
              : AnimatedSwitcher(
                  duration: switchDuration,
                  switchInCurve: ZtMotion.standard,
                  switchOutCurve: ZtMotion.standard,
                  transitionBuilder: (child, animation) {
                    if (ZtMotion.reduced(context)) return child;
                    return FadeTransition(
                      opacity: animation,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.5, end: 1.0)
                            .animate(animation),
                        child: RotationTransition(
                          turns: Tween<double>(begin: -1 / 6, end: 0)
                              .animate(animation),
                          child: child,
                        ),
                      ),
                    );
                  },
                  child: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    key: ValueKey<bool>(playing),
                    size: 22,
                    color: c.text,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _button(
    ZtColors c,
    IconData icon,
    double iconSize,
    String label,
    VoidCallback onTap, {
    Color? foreground,
    bool circular = false,
  }) {
    return ZtPressable(
      semanticLabel: label,
      hoverColor: c.hover,
      borderRadius: BorderRadius.circular(circular ? 999 : ZtRadii.sm),
      // `.ctrl-btn:active { transform: scale(.82) }`
      pressedScale: 0.82,
      onTap: onTap,
      child: SizedBox(
        width: _control,
        height: _control,
        child: Center(
          child: Icon(icon, size: iconSize, color: foreground ?? c.textSecondary),
        ),
      ),
    );
  }

  /// `.desktop-mini-volume`：点击按钮在上方浮出 156×40 胶囊音量滑杆（不挤压播放条）；
  /// 点外部或按 Esc 关闭并把焦点交回按钮。
  Widget _volume(
    ZtColors c,
    bool dark,
    PlayerState state,
    PlayerController player,
  ) {
    final muted = state.volume <= 0;
    return OverlayPortal(
      controller: _volumeOverlay,
      overlayChildBuilder: (overlayContext) {
        return CompositedTransformFollower(
          link: _volumeLink,
          showWhenUnlinked: false,
          targetAnchor: Alignment.topRight,
          followerAnchor: Alignment.bottomRight,
          offset: const Offset(0, -_volumePopoverGap),
          child: Align(
            alignment: Alignment.bottomRight,
            widthFactor: 1,
            heightFactor: 1,
            child: TapRegion(
              groupId: _volumeTapRegionGroup,
              onTapOutside: (_) {
                if (_volumeOpen) _setVolumeOpen(false);
              },
              child: AnimatedBuilder(
                animation: _volumeCurve,
                builder: (context, child) {
                  final t = _volumeCurve.value;
                  return IgnorePointer(
                    ignoring: !_volumeOpen,
                    child: Opacity(
                      opacity: t.clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: Offset(0, 6 * (1 - t)),
                        child: Transform.scale(
                          scale: 0.96 + 0.04 * t,
                          alignment: Alignment.bottomRight,
                          child: child,
                        ),
                      ),
                    ),
                  );
                },
                child: Material(
                  type: MaterialType.transparency,
                  child: Container(
                    key: const ValueKey<String>('mini-volume-popover'),
                    width: _volumePopoverWidth,
                    height: _volumePopoverHeight,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: c.elevated,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.divider),
                      boxShadow: ZtShadows.md(dark: dark),
                    ),
                    child: _MiniVolumeRail(
                      value: state.volume,
                      trackColor: c.divider,
                      fillColor: c.accent,
                      onChanged: player.setVolume,
                      onEscape: () =>
                          _setVolumeOpen(false, refocusButton: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: CompositedTransformTarget(
        link: _volumeLink,
        child: TapRegion(
          groupId: _volumeTapRegionGroup,
          child: Focus(
            focusNode: _volumeButtonFocusNode,
            onKeyEvent: (node, event) => _handleVolumeEscape(event),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _volumeOpen ? c.hover : Colors.transparent,
                borderRadius: BorderRadius.circular(ZtRadii.sm),
              ),
              child: ZtPressable(
                semanticLabel: _volumeOpen ? '收起音量调节' : '展开音量调节',
                hoverColor: c.hover,
                borderRadius: BorderRadius.circular(ZtRadii.sm),
                pressedScale: 0.88,
                onTap: () => _setVolumeOpen(!_volumeOpen),
                child: SizedBox(
                  width: _control,
                  height: _control,
                  child: Center(
                    child: Icon(
                      muted ? Icons.volume_off : Icons.volume_up,
                      size: 21,
                      color: _volumeOpen ? c.text : c.textSecondary,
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
}

/// `.desktop-mini-volume__rail`：6px 胶囊轨 + 24px 命中区，实时同步外部音量并支持键盘微调与 Esc。
class _MiniVolumeRail extends StatefulWidget {
  const _MiniVolumeRail({
    required this.value,
    required this.trackColor,
    required this.fillColor,
    required this.onChanged,
    required this.onEscape,
  });

  final double value;
  final Color trackColor;
  final Color fillColor;
  final ValueChanged<double> onChanged;
  final VoidCallback onEscape;

  @override
  State<_MiniVolumeRail> createState() => _MiniVolumeRailState();
}

class _MiniVolumeRailState extends State<_MiniVolumeRail> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'mini-volume-slider');

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _updateFromDx(double dx, double width) {
    if (width <= 0) return;
    final next = (dx / width).clamp(0.0, 1.0).toDouble();
    widget.onChanged(next);
  }

  KeyEventResult _onKey(KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      widget.onEscape();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown) {
      widget.onChanged((widget.value - 0.05).clamp(0.0, 1.0));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp) {
      widget.onChanged((widget.value + 0.05).clamp(0.0, 1.0));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      widget.onChanged(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      widget.onChanged(1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final clamped = widget.value.clamp(0.0, 1.0).toDouble();
    return Semantics(
      slider: true,
      label: '调整音量',
      value: '${(clamped * 100).round()}%',
      increasedValue: '${((clamped + 0.05).clamp(0.0, 1.0) * 100).round()}%',
      decreasedValue: '${((clamped - 0.05).clamp(0.0, 1.0) * 100).round()}%',
      onIncrease: () => widget.onChanged((clamped + 0.05).clamp(0.0, 1.0)),
      onDecrease: () => widget.onChanged((clamped - 0.05).clamp(0.0, 1.0)),
      child: Focus(
        focusNode: _focusNode,
        onKeyEvent: (node, event) => _onKey(event),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (details) {
                  _focusNode.requestFocus();
                  _updateFromDx(details.localPosition.dx, width);
                },
                onHorizontalDragStart: (details) {
                  _focusNode.requestFocus();
                  _updateFromDx(details.localPosition.dx, width);
                },
                onHorizontalDragUpdate: (details) =>
                    _updateFromDx(details.localPosition.dx, width),
                child: SizedBox(
                  height: 24,
                  child: Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        width: double.infinity,
                        height: 6,
                        child: Stack(
                          fit: StackFit.expand,
                          children: <Widget>[
                            ColoredBox(color: widget.trackColor),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: clamped,
                                heightFactor: 1,
                                child: ColoredBox(color: widget.fillColor),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
