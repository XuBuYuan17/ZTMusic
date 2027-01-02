import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../utils/platform_env.dart';
import '../../widgets/hover_builder.dart';
import '../../widgets/pressable.dart';

/// 顶部轮播的一条内容，对照 `origin/DEV:src/lib/pages/pc/Explore.svelte` 里 `spotlight` 的项：
/// 标题 + 说明 + 「立即聆听」动作。原版的封面图这里用渐变与首字代替。
class ZtBanner {
  const ZtBanner({
    required this.title,
    required this.meta,
    required this.colors,
    required this.artColors,
    required this.artLabel,
    this.kicker = '今日精选',
    this.action = '立即聆听',
  });

  final String title;
  final String meta;
  final List<Color> colors;
  final List<Color> artColors;
  final String artLabel;
  final String kicker;
  final String action;
}

/// 演示 banner：本次不接 `banner()` 接口，先用编辑内容占位。
const ztExploreBanners = <ZtBanner>[
  ZtBanner(
    title: '今晚的单曲循环',
    meta: '哲听编辑部 · 每日更新',
    colors: <Color>[Color(0xFF3B1E52), Color(0xFF8C2A60), Color(0xFF160C24)],
    artColors: <Color>[Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    artLabel: '夜',
  ),
  ZtBanner(
    title: '城市夜行声场',
    meta: '林间信 / 白屿 / 慢行道 · 电子与流行',
    colors: <Color>[Color(0xFF123A4C), Color(0xFF1E6B72), Color(0xFF0B1C26)],
    artColors: <Color>[Color(0xFF3AA6A0), Color(0xFF143D4A)],
    artLabel: '霓',
  ),
  ZtBanner(
    title: '午后不插电',
    meta: '岑野 / 小满 · 原声与民谣',
    colors: <Color>[Color(0xFF4A2E14), Color(0xFF9A5E2C), Color(0xFF23150A)],
    artColors: <Color>[Color(0xFFD98A3D), Color(0xFF3F2A14)],
    artLabel: '旧',
  ),
];

/// 发现页顶部全宽 banner 卡，对照 `origin/DEV:components/FeaturedContent.svelte`
/// + `FeaturedDesktop.svelte`：
/// 背景 + 双层压暗 scrim + 右侧 196×196 方形封面 + 左下角文案与「立即聆听」+
/// 右上角「轮播已暂停」胶囊 + 右下角轮播点与暂停钮；支持横向拖拽、方向键切换与悬停/聚焦暂停。
class ZtBannerCarousel extends StatefulWidget {
  const ZtBannerCarousel({
    super.key,
    required this.banners,
    required this.onPlay,
    this.onSelectBanner,
    this.loading = false,
    this.height,
    this.interval = const Duration(seconds: 10),
  });

  /// `.feature-square-art { width: 196px; height: 196px }`
  static const double squareArtSize = 196;

  final List<ZtBanner> banners;
  final VoidCallback onPlay;
  final ValueChanged<ZtBanner>? onSelectBanner;
  final bool loading;

  /// 省略时按 `clamp(280px, 24vw, 300px)` 自适应视口宽度。
  final double? height;
  final Duration interval;

  @override
  State<ZtBannerCarousel> createState() => _ZtBannerCarouselState();
}

class _ZtBannerCarouselState extends State<ZtBannerCarousel>
    with SingleTickerProviderStateMixin {
  /// `.pc-dot` 的宽度/底色过渡：width 0.3s cubic-bezier(0.22, 1, 0.36, 1)
  static const Duration _dotDuration = Duration(milliseconds: 300);
  static const Curve _dotCurve = Cubic(0.22, 1, 0.36, 1);
  static const Duration _textDuration = Duration(milliseconds: 240);
  static const Duration _badgeDuration = Duration(milliseconds: 220);
  static const double _swipeDistanceThreshold = 48;
  static const double _swipeVelocityThreshold = 280;

  /// 轮播进度是常驻循环动画（跑满 10s 立刻接下一条），测试环境里会让
  /// `pumpAndSettle` 永不收敛，所以 FLUTTER_TEST 下不启动，只出静态帧。
  static final bool _autoplayEnabled = !isFlutterTest;

  late final AnimationController _progress;

  int _index = 0;
  bool _manualPaused = false;
  bool _hoverPaused = false;
  bool _focusPaused = false;
  bool _dragging = false;
  double _dragDeltaX = 0;

  bool get _effectivelyPaused => _manualPaused || _hoverPaused || _focusPaused;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: widget.interval)
      ..addStatusListener(_onProgress);
    _syncAutoplay();
  }

  @override
  void didUpdateWidget(ZtBannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_progress.duration != widget.interval) {
      _progress.duration = widget.interval;
    }
    if (widget.banners.length == oldWidget.banners.length) return;
    if (_index >= widget.banners.length) _index = 0;
    if (_autoplayEnabled) _progress.value = 0;
    _syncAutoplay();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _onProgress(AnimationStatus status) {
    if (status != AnimationStatus.completed || widget.banners.length < 2) return;
    setState(() => _index = (_index + 1) % widget.banners.length);
    _progress.forward(from: 0);
  }

  void _syncAutoplay({bool restart = false}) {
    if (!_autoplayEnabled || widget.banners.length < 2) return;
    if (_effectivelyPaused) {
      if (_progress.isAnimating) _progress.stop(canceled: false);
      return;
    }
    if (restart || _progress.value >= 1) {
      _progress.forward(from: 0);
    } else if (!_progress.isAnimating) {
      _progress.forward();
    }
  }

  void _step(int by, {required bool manual}) {
    if (widget.banners.length < 2) return;
    setState(() {
      if (manual) _manualPaused = true;
      _index = (_index + by + widget.banners.length) % widget.banners.length;
    });
    if (_autoplayEnabled) _progress.value = 0;
    _syncAutoplay(restart: !manual);
  }

  void _select(int index) {
    if (index == _index && _manualPaused) return;
    setState(() {
      _manualPaused = true;
      _index = index;
    });
    if (_autoplayEnabled) _progress.value = 0;
    _syncAutoplay();
  }

  void _toggleManualPause() {
    setState(() {
      _manualPaused = !_manualPaused;
      if (!_manualPaused) {
        _hoverPaused = false;
        _focusPaused = false;
      }
    });
    _syncAutoplay(restart: !_manualPaused);
  }

  void _setHoverPaused(bool value) {
    if (_hoverPaused == value) return;
    setState(() => _hoverPaused = value);
    _syncAutoplay(restart: !value);
  }

  void _setFocusPaused(bool value) {
    if (_focusPaused == value) return;
    setState(() => _focusPaused = value);
    _syncAutoplay(restart: !value);
  }

  void _handleDragEnd(DragEndDetails details) {
    final dx = _dragDeltaX;
    final vx = details.primaryVelocity ?? 0;
    setState(() {
      _dragging = false;
      _dragDeltaX = 0;
    });
    if (widget.banners.length < 2) return;
    if (dx <= -_swipeDistanceThreshold || vx <= -_swipeVelocityThreshold) {
      _step(1, manual: true);
    } else if (dx >= _swipeDistanceThreshold || vx >= _swipeVelocityThreshold) {
      _step(-1, manual: true);
    }
  }

  KeyEventResult _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent || widget.banners.length < 2) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _step(1, manual: true);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _step(-1, manual: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _kicker(String text) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        height: 24,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: const Color(0x80101016),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: Center(
          widthFactor: 1,
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.44,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  Widget _pausedBadge(bool visible, bool reduced) {
    return IgnorePointer(
      child: AnimatedOpacity(
        key: const ValueKey<String>('explore-hero-paused-badge'),
        opacity: visible ? 1 : 0,
        duration: reduced ? Duration.zero : _badgeDuration,
        curve: Curves.ease,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : const Offset(0, -0.16),
          duration: reduced ? Duration.zero : _badgeDuration,
          curve: Curves.ease,
          child: Container(
            height: 24,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0x85101016),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            alignment: Alignment.center,
            child: Text(
              '轮播已暂停',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Colors.white.withValues(alpha: 0.92),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _copy(
    BuildContext context,
    ZtBanner banner,
    bool reduced,
    double titleFontSize,
  ) {
    final c = ZtColors.of(context);
    final duration = reduced ? Duration.zero : _textDuration;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AnimatedSwitcher(
          duration: duration,
          switchInCurve: ZtMotion.standard,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (currentChild, previousChildren) => Align(
            alignment: Alignment.centerLeft,
            child: currentChild ?? const SizedBox.shrink(),
          ),
          transitionBuilder: (child, animation) {
            if (reduced) return child;
            return FadeTransition(
              opacity: Tween<double>(begin: 0.55, end: 1).animate(animation),
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.12),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: Column(
            key: ValueKey<String>(banner.title),
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                banner.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: titleFontSize,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  shadows: const <Shadow>[
                    Shadow(
                      color: Color(0x47000000),
                      offset: Offset(0, 2),
                      blurRadius: 12,
                    ),
                  ],
                ),
              ),
              if (banner.meta.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  banner.meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: Colors.white.withValues(alpha: 0.84),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        ZtPressable(
          onTap: () {
            final onSelect = widget.onSelectBanner;
            if (onSelect != null) {
              onSelect(banner);
            } else {
              widget.onPlay();
            }
          },
          semanticLabel: '${banner.action} ${banner.title}',
          pressedScale: 0.96,
          borderRadius: BorderRadius.circular(999),
          child: ZtHoverBuilder(
            builder: (context, hovered, child) => AnimatedContainer(
              key: const ValueKey<String>('explore-hero-action'),
              duration: ZtMotion.effective(context, ZtMotion.fast),
              decoration: BoxDecoration(
                color: hovered ? c.accentHover : c.accent,
                borderRadius: BorderRadius.circular(999),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: c.accent.withValues(alpha: 0.28),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: child,
            ),
            child: SizedBox(
              height: 40,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.play_arrow_rounded,
                      size: 16,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      banner.action,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _loadingCopy() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          key: const ValueKey<String>('explore-hero-skeleton'),
          width: 260,
          height: 26,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(ZtRadii.sm),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: 160,
          height: 14,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(ZtRadii.xs),
          ),
        ),
      ],
    );
  }

  Widget _controls(List<ZtBanner> banners, int index, Animation<double>? fill) {
    final bool reduced = ZtMotion.reduced(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
      decoration: BoxDecoration(
        color: const Color(0x85101016),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < banners.length; i++)
            ZtPressable(
              onTap: () => _select(i),
              semanticLabel: '第 ${i + 1} 项：${banners[i].title}',
              pressedScale: 0.9,
              child: AnimatedContainer(
                duration: reduced ? Duration.zero : _dotDuration,
                curve: _dotCurve,
                width: i == index ? 28.0 : 6.0,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: Colors.white.withValues(
                    alpha: i == index ? 0.24 : 0.3,
                  ),
                ),
                child: i == index
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: _DotFill(progress: fill),
                      )
                    : null,
              ),
            ),
          const SizedBox(width: 6),
          ZtPressable(
            onTap: _toggleManualPause,
            semanticLabel: _manualPaused ? '继续轮播' : '暂停轮播',
            pressedScale: 0.9,
            borderRadius: BorderRadius.circular(999),
            hoverColor: Colors.white.withValues(alpha: 0.22),
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.1),
                border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
              ),
              child: Icon(
                _manualPaused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                size: 13,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final banners = widget.banners;
    if (banners.isEmpty && !widget.loading) return const SizedBox.shrink();
    final reduced = ZtMotion.reduced(context);
    final duration =
        reduced ? Duration.zero : ZtMotion.effective(context, ZtMotion.medium);
    final index = banners.isNotEmpty && _index < banners.length ? _index : 0;
    final ZtBanner? banner = banners.isNotEmpty ? banners[index] : null;
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final resolvedHeight =
        widget.height ?? (viewportWidth * 0.24).clamp(280.0, 300.0).toDouble();
    final titleFontSize = (viewportWidth * 0.028).clamp(22.0, 34.0).toDouble();

    final Animation<double>? dotFill =
        reduced || !_autoplayEnabled || banners.length < 2 ? null : _progress;

    return Semantics(
      label: '精选推荐',
      container: true,
      child: Focus(
        onFocusChange: _setFocusPaused,
        onKeyEvent: (node, event) => _handleKey(event),
        child: MouseRegion(
          cursor: banners.length > 1
              ? (_dragging ? SystemMouseCursors.grabbing : SystemMouseCursors.grab)
              : MouseCursor.defer,
          onEnter: (_) => _setHoverPaused(true),
          onExit: (_) => _setHoverPaused(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: banners.length > 1
                ? (_) => setState(() {
                      _dragging = true;
                      _dragDeltaX = 0;
                    })
                : null,
            onHorizontalDragUpdate: banners.length > 1
                ? (details) => _dragDeltaX += details.delta.dx
                : null,
            onHorizontalDragEnd: banners.length > 1 ? _handleDragEnd : null,
            onHorizontalDragCancel: () {
              if (_dragging) {
                setState(() {
                  _dragging = false;
                  _dragDeltaX = 0;
                });
              }
            },
            child: Container(
              height: resolvedHeight,
              decoration: BoxDecoration(
                color: const Color(0xFF16161B),
                borderRadius: BorderRadius.circular(ZtRadii.poster),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x2E000000),
                    blurRadius: 30,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ZtRadii.poster),
                border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ZtRadii.poster),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 720;
                    final copyWidth = constraints.maxWidth * (wide ? 0.58 : 0.86);
                    final copyLeft =
                        (constraints.maxWidth * 0.024).clamp(18.0, 28.0);
                    final copyBottom =
                        (constraints.maxWidth * 0.022).clamp(18.0, 24.0);
                    return Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        if (banner != null)
                          AnimatedContainer(
                            duration: duration,
                            curve: ZtMotion.standard,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: banner.colors,
                              ),
                            ),
                          ),
                        const Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: Alignment(0.55, -0.35),
                                radius: 0.95,
                                colors: <Color>[
                                  Color(0x24FFFFFF),
                                  Color(0x00FFFFFF),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // 对照 .banner-scrim：自下而上 + 自左而右两层压暗，保证白字对比度
                        const Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                stops: <double>[0, 0.46, 1],
                                colors: <Color>[
                                  Color(0xE00A0A0E),
                                  Color(0x700A0A0E),
                                  Color(0x240A0A0E),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                stops: <double>[0, 0.48, 0.82],
                                colors: <Color>[
                                  Color(0xB80A0A0E),
                                  Color(0x570A0A0E),
                                  Color(0x000A0A0E),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (wide && banner != null)
                          Positioned(
                            right: 42,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: AnimatedContainer(
                                key: const ValueKey<String>(
                                  'explore-hero-square-art',
                                ),
                                duration: duration,
                                curve: ZtMotion.standard,
                                width: ZtBannerCarousel.squareArtSize,
                                height: ZtBannerCarousel.squareArtSize,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  borderRadius:
                                      BorderRadius.circular(ZtRadii.lg),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.18),
                                  ),
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: banner.artColors,
                                  ),
                                  boxShadow: const <BoxShadow>[
                                    BoxShadow(
                                      color: Color(0x80000000),
                                      blurRadius: 44,
                                      offset: Offset(0, 20),
                                    ),
                                  ],
                                ),
                                child: Text(
                                  banner.artLabel,
                                  style: TextStyle(
                                    fontSize: 60,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (banners.length > 1)
                          Positioned(
                            top: 16,
                            right: 18,
                            child: _pausedBadge(_effectivelyPaused, reduced),
                          ),
                        Positioned(
                          left: copyLeft,
                          bottom: copyBottom,
                          width: copyWidth,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              _kicker(banner?.kicker ?? '今日精选'),
                              const SizedBox(height: 10),
                              if (banner != null)
                                _copy(context, banner, reduced, titleFontSize)
                              else
                                _loadingCopy(),
                            ],
                          ),
                        ),
                        if (banners.length > 1)
                          Positioned(
                            right: 22,
                            bottom: 20,
                            child: _controls(banners, index, dotFill),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// active 轮播点内的进度填充，对照 `.pc-dot-fill`
/// （`components/FeaturedDesktop.svelte`）：`animation: feature-progress
/// 10s linear forwards`，`scaleX(0) → scaleX(1)`，原点在左。
/// [progress] 为 null 时出静态满帧（reduced-motion / 测试环境）。
class _DotFill extends StatelessWidget {
  const _DotFill({this.progress});

  final Animation<double>? progress;

  @override
  Widget build(BuildContext context) {
    final Animation<double>? animation = progress;
    if (animation == null) {
      return const FractionallySizedBox(
        widthFactor: 1.0,
        heightFactor: 1.0,
        child: ColoredBox(color: Colors.white),
      );
    }
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: animation.value,
          // ColoredBox 无子节点会收缩成 0 高，这里显式占满圆点高度。
          heightFactor: 1.0,
          child: const ColoredBox(color: Colors.white),
        ),
      ),
    );
  }
}
