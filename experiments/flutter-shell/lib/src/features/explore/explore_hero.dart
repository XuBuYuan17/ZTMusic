import 'dart:async' show Timer;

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

class _ZtBannerCarouselState extends State<ZtBannerCarousel> {
  int _index = 0;
  bool _paused = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(ZtBannerCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.banners.length != oldWidget.banners.length) {
      if (_index >= widget.banners.length) _index = 0;
      _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// 用一次性计时器逐条推进，避免 `Timer.periodic` 在测试里留下常驻帧调度。
  void _schedule() {
    _timer?.cancel();
    _timer = null;
    if (_paused || widget.banners.length < 2) return;
    _timer = Timer(widget.interval, () {
      if (!mounted) return;
      setState(() => _index = (_index + 1) % widget.banners.length);
      _schedule();
    });
  }

  void _select(int index) {
    if (index == _index) return;
    setState(() => _index = index);
    _schedule();
  }

  void _togglePause() {
    setState(() => _paused = !_paused);
    _schedule();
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

  Widget _controls(List<ZtBanner> banners, int index, Duration duration) {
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
                duration: duration,
                curve: ZtMotion.standard,
                width: i == index ? 28.0 : 6.0,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: i == index
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.3),
                ),
              ),
            ),
          const SizedBox(width: 6),
          ZtPressable(
            onTap: _togglePause,
            semanticLabel: _paused ? '继续轮播' : '暂停轮播',
            pressedScale: 0.9,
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
                    child: _controls(banners, index, duration),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
