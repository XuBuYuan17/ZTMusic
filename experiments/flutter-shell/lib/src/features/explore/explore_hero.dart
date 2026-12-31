import 'dart:io' show Platform;

import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 顶部轮播的一条内容，对照原仓库 `pages/pc/Explore.svelte` 里 `spotlight` 的项：
/// 标题 + 说明 + 「立即聆听」动作。原版的封面图这里用渐变与首字代替。
class ZtBanner {
  const ZtBanner({
    required this.title,
    required this.meta,
    required this.colors,
    required this.artColors,
    required this.artLabel,
    this.kicker = '今日精选',
  });

  final String title;
  final String meta;
  final List<Color> colors;
  final List<Color> artColors;
  final String artLabel;
  final String kicker;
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

/// 发现页顶部全宽 banner 卡，对照 `components/FeaturedDesktop.svelte`：
/// 背景 + 双层压暗 scrim + 右侧方形封面 + 左下角文案与「立即聆听」+ 右下角轮播点与暂停钮。
class ZtBannerCarousel extends StatefulWidget {
  const ZtBannerCarousel({
    super.key,
    required this.banners,
    required this.onPlay,
    this.height = 288,
    this.interval = const Duration(seconds: 10),
  });

  final List<ZtBanner> banners;
  final VoidCallback onPlay;
  final double height;
  final Duration interval;

  @override
  State<ZtBannerCarousel> createState() => _ZtBannerCarouselState();
}

class _ZtBannerCarouselState extends State<ZtBannerCarousel>
    with SingleTickerProviderStateMixin {
  /// `.pc-dot` 的宽度/底色过渡：width 0.3s cubic-bezier(0.22, 1, 0.36, 1)、
  /// background-color 0.22s ease（`components/FeaturedDesktop.svelte:179`）。
  static const Duration _dotDuration = Duration(milliseconds: 300);
  static const Curve _dotCurve = Cubic(0.22, 1, 0.36, 1);

  /// 轮播进度是常驻循环动画（跑满 10s 立刻接下一条），测试环境里会让
  /// `pumpAndSettle` 永不收敛，所以 FLUTTER_TEST 下不启动，只出静态帧。
  static final bool _autoplayEnabled =
      !Platform.environment.containsKey('FLUTTER_TEST');

  /// 进度与换页共用一个 controller：`.pc-dot-fill` 是 `animation: feature-progress
  /// 10s linear forwards`（同文件 181-182 行），跑满即轮到下一条，两条时间线必须同源。
  /// 在 initState 里建好，避免测试环境（不启动）时 dispose 才触发惰性初始化。
  late final AnimationController _progress;

  int _index = 0;
  bool _paused = false;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, duration: widget.interval)
      ..addStatusListener(_onProgress);
    _resume();
  }

  @override
  void didUpdateWidget(ZtBannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_progress.duration != widget.interval) _progress.duration = widget.interval;
    if (widget.banners.length == oldWidget.banners.length) return;
    if (_index >= widget.banners.length) _index = 0;
    if (_autoplayEnabled) _progress.value = 0;
    _resume();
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

  void _resume() {
    if (!_autoplayEnabled || _paused || widget.banners.length < 2) return;
    if (_progress.isAnimating) return;
    if (_progress.value >= 1) _progress.value = 0;
    _progress.forward();
  }

  void _select(int index) {
    if (index == _index) return;
    setState(() => _index = index);
    if (_autoplayEnabled) _progress.value = 0;
    _resume();
  }

  void _togglePause() {
    setState(() => _paused = !_paused);
    if (!_autoplayEnabled) return;
    if (_paused) {
      // `.pc-dot-fill` 用 `animation-play-state: paused` 冻结在当前进度。
      _progress.stop(canceled: false);
    } else {
      _resume();
    }
  }

  Widget _kicker(String text) {
    // 原版 `.feature-kicker` 是随文字收缩的小胶囊，不能撑满整列。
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

  Widget _copy(
    BuildContext context,
    ZtBanner banner,
    Duration duration,
    Curve curve,
  ) {
    final accent = ZtColors.of(context).accent;
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: curve,
      switchOutCurve: Curves.easeIn,
      child: Column(
        key: ValueKey<String>(banner.title),
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            banner.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 30,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              shadows: <Shadow>[Shadow(color: Color(0x47000000), blurRadius: 12)],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            banner.meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.84),
            ),
          ),
          const SizedBox(height: 16),
          ZtPressable(
            onTap: widget.onPlay,
            semanticLabel: '立即聆听 ${banner.title}',
            pressedScale: 0.96,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(999),
                boxShadow: const <BoxShadow>[
                  BoxShadow(
                    color: Color(0x57DB0C1D),
                    blurRadius: 26,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.play_arrow_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '立即聆听',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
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

  Widget _controls(List<ZtBanner> banners, int index, Animation<double>? fill) {
    final bool reduced = ZtMotion.reduced(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
      decoration: BoxDecoration(
        color: const Color(0x85101016),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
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
                // `.pc-dot` 底色 rgba(255,255,255,.3)，`.pc-dot.active` 底色 .24，
                // 进度由 `.pc-dot-fill` 的白色左向填充承担。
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
            onTap: _togglePause,
            semanticLabel: _paused ? '继续轮播' : '暂停轮播',
            pressedScale: 0.9,
            borderRadius: BorderRadius.circular(999),
            // `.pc-autoplay:hover`：底色提到 rgba(255,255,255,.22)。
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
                _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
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
    if (banners.isEmpty) return const SizedBox.shrink();
    final reduced = ZtMotion.reduced(context);
    final duration = reduced ? Duration.zero : ZtMotion.effective(context, ZtMotion.medium);
    final index = _index < banners.length ? _index : 0;
    final banner = banners[index];
    // active 点内的进度填充取 controller 当前值；reduced-motion（原版
    // `.pc-dot-fill { animation: none; transform: scaleX(1) }`，同文件 200 行）
    // 与测试环境给 null，`_DotFill` 直接出满帧静态。
    final Animation<double>? dotFill =
        reduced || !_autoplayEnabled || banners.length < 2
            ? null
            : _progress;

    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.poster),
        boxShadow: const <BoxShadow>[
          BoxShadow(color: Color(0x3D000000), blurRadius: 40, offset: Offset(0, 18)),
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
            final copyWidth = constraints.maxWidth * (wide ? 0.56 : 0.86);
            return Stack(
              fit: StackFit.expand,
              children: [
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
                Positioned.fill(
                  child: const DecoratedBox(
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
                Positioned.fill(
                  child: const DecoratedBox(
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
                Positioned.fill(
                  child: const DecoratedBox(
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
                if (wide)
                  Positioned(
                    right: 42,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: AnimatedContainer(
                        duration: duration,
                        curve: ZtMotion.standard,
                        width: 176,
                        height: 176,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(ZtRadii.lg),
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
                            fontSize: 56,
                            fontWeight: FontWeight.w700,
                            color: Colors.white.withValues(alpha: 0.9),
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 24,
                  bottom: 20,
                  width: copyWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _kicker(banner.kicker),
                      const SizedBox(height: 10),
                      _copy(context, banner, duration, ZtMotion.standard),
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
    );
  }
}

/// active 轮播点内的进度填充，对照 `.pc-dot-fill`
/// （`components/FeaturedDesktop.svelte:181`）：`animation: feature-progress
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
