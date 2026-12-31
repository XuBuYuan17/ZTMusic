import 'dart:io' show Platform;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../data/mock_data.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 资料库顶部账号资料卡，对照原版 `src/lib/components/LibraryAccountCard.svelte`。
///
/// 原版把「网易云 / B站」两套资料卡叠在同一张卡里，底部一条整宽分段 pill 切换
/// （`.account-card__pill` + `.account-card__status-dot` + `.account-card__plat-btn`）。
class LibraryAccountCard extends StatelessWidget {
  const LibraryAccountCard({
    super.key,
    required this.slide,
    required this.onSlide,
  });

  /// 0 = 网易云，1 = B站。状态由资料库页持有，和歌单柜分组筛选联动。
  final int slide;
  final ValueChanged<int> onSlide;

  static const Color biliTint = Color(0xFFFB7299);

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final onBili = slide == 1;
    final accent = onBili ? biliTint : c.accent;

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        border: Border.all(color: c.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // 原版 `.account-card__aura`：两团缓慢漂移的色雾，右团相位错开半个周期。
          Positioned(
            top: -92,
            left: -60,
            child: _Aura(color: accent.withValues(alpha: 0.20), width: 320, height: 230),
          ),
          Positioned(
            right: 40,
            bottom: -98,
            child: _Aura(
              color: accent.withValues(alpha: 0.13),
              width: 280,
              height: 210,
              phase: 0.5,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _Avatar(onBili: onBili, accent: accent),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  onBili ? '尚未连接 B 站' : ztProfileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: c.text,
                                  ),
                                ),
                              ),
                              if (!onBili) ...[
                                const SizedBox(width: 6),
                                _Badge(text: ztProfileLevel, tone: accent, solid: true),
                              ] else ...[
                                const SizedBox(width: 6),
                                _Badge(text: 'B站', tone: accent),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            onBili
                                ? '连接后可查看 B 站资料、粉丝数据与收藏夹'
                                : ztProfileTagline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _StatRow(onBili: onBili),
                const SizedBox(height: 14),
                _SourcePill(slide: slide, onSlide: onSlide),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 原版 `.account-card__aura`（`components/LibraryAccountCard.svelte:304-310`）：
/// `animation: account-aura 9s ease-in-out infinite alternate`，
/// `from { transform: translate3d(0,0,0) scale(1); opacity: .82 }` →
/// `to { transform: translate3d(14px,-10px,0) scale(1.08); opacity: 1 }`，
/// 右团 `animation-delay: -4.5s`（[phase] 0.5）。
/// reduced-motion 下原版 `animation: none`（391 行）；常驻循环动画在测试里会让
/// `pumpAndSettle` 卡死，所以 FLUTTER_TEST 同样停在静态帧。
class _Aura extends StatefulWidget {
  const _Aura({
    required this.color,
    required this.width,
    required this.height,
    this.phase = 0,
  });

  final Color color;
  final double width;
  final double height;
  final double phase;

  @override
  State<_Aura> createState() => _AuraState();
}

class _AuraState extends State<_Aura> with SingleTickerProviderStateMixin {
  static final bool _animationsEnabled =
      !Platform.environment.containsKey('FLUTTER_TEST');

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 9),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!_animationsEnabled || ZtMotion.reduced(context)) return;
    _controller
      ..value = widget.phase
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget blob = Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: <BoxShadow>[BoxShadow(color: widget.color, blurRadius: 52)],
      ),
    );
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        child: blob,
        builder: (context, child) {
          final double t = Curves.easeInOut.transform(_controller.value);
          return Opacity(
            opacity: 0.82 + 0.18 * t,
            child: Transform.translate(
              offset: Offset(14 * t, -10 * t),
              child: Transform.scale(scale: 1 + 0.08 * t, child: child),
            ),
          );
        },
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.onBili, required this.accent});

  final bool onBili;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      width: 72,
      height: 72,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: onBili
              ? const [Color(0xFFFF8FB4), Color(0xFFC2356C)]
              : [accent, accent.withValues(alpha: 0.65)],
        ),
      ),
      child: Text(
        onBili ? 'B' : ztProfileName.substring(0, 1),
        style: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.tone, this.solid = false});

  final String text;
  final Color tone;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: solid ? tone.withValues(alpha: 0.16) : c.divider,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: solid ? tone.withValues(alpha: 0.36) : c.divider),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: solid ? FontWeight.w700 : FontWeight.w500,
          color: solid ? tone : c.textSecondary,
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.onBili});

  final bool onBili;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final stats = onBili
        ? const <_StatCell>[
            _StatCell('—', '关注'),
            _StatCell('—', '粉丝'),
            _StatCell('—', '收藏夹'),
          ]
        : [
            for (final s in ztProfileStats) _StatCell(s.value, s.label),
          ];

    return Column(
      children: [
        Container(height: 1, color: c.divider),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                if (i > 0) Container(width: 1, height: 34, color: c.divider),
                Expanded(child: stats[i]),
              ],
            ],
          ),
        ),
        Container(height: 1, color: c.divider),
      ],
    );
  }
}

class _StatCell extends StatefulWidget {
  const _StatCell(this.value, this.label);

  final String value;
  final String label;

  @override
  State<_StatCell> createState() => _StatCellState();
}

class _StatCellState extends State<_StatCell> with SingleTickerProviderStateMixin {
  /// 数字滚动对照 `components/LibraryAccountCard.svelte:82-104`：只在统计值变化
  /// （切换平台）时跑，时长 560ms、缓动 `1-(1-p)^3`（即 `Curves.easeOutCubic`），
  /// 首帧直接给终值；数字按 `statParts`（同文件 74 行）拆成「前导数字 + 后缀」，
  /// 有小数按 `toFixed(decimals)`，否则 `Math.round`。
  /// hover 是宽版布局的 `.account-card__stats > div:hover`（同文件 374-375）：
  /// 底色 `--account-stat-hover` + `translateY(-2px)`，
  /// `transition: background-color .18s ease, transform .18s var(--spring)`。
  static const Duration _rollDuration = Duration(milliseconds: 560);
  static const Duration _hoverDuration = Duration(milliseconds: 180);
  static const double _liftY = 2.0;
  static final RegExp _parts = RegExp(r'^(\d+(?:\.\d+)?)(.*)$');

  late final AnimationController _roller = AnimationController(
    vsync: this,
    duration: _rollDuration,
  );

  bool _parsable = false;
  double _target = 0;
  String _suffix = '';
  int _decimals = 0;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    // 原版首帧不滚动（`statsKey !== ''` 才动画），所以初值直接置 1 = 终值。
    _roller.value = 1;
    _parse(widget.value);
  }

  @override
  void didUpdateWidget(_StatCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    _parse(widget.value);
    if (ZtMotion.reduced(context)) return;
    _roller.forward(from: 0);
  }

  @override
  void dispose() {
    _roller.dispose();
    super.dispose();
  }

  void _parse(String value) {
    final RegExpMatch? found = _parts.firstMatch(value);
    if (found == null) {
      _parsable = false;
      _target = 0;
      _suffix = value;
      _decimals = 0;
      return;
    }
    final String number = found.group(1) ?? '';
    final int dot = number.indexOf('.');
    _parsable = true;
    _target = double.tryParse(number) ?? 0;
    _suffix = found.group(2) ?? '';
    _decimals = dot < 0 ? 0 : number.length - dot - 1;
  }

  String _text(double eased) {
    if (!_parsable) return widget.value;
    final double value = _target * eased;
    final String number =
        _decimals > 0 ? value.toStringAsFixed(_decimals) : value.round().toString();
    return '$number$_suffix';
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool reduced = ZtMotion.reduced(context);
    final bool hovered = _hovered && !reduced;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: hovered ? 1.0 : 0.0),
        duration: reduced ? Duration.zero : _hoverDuration,
        curve: ZtMotion.standard,
        builder: (context, t, child) => Transform.translate(
          offset: Offset(0, -_liftY * t),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c.text.withValues(alpha: 0.04 * t),
              borderRadius: BorderRadius.circular(ZtRadii.sm),
            ),
            child: child,
          ),
        ),
        child: Column(
          children: [
            AnimatedBuilder(
              animation: _roller,
              builder: (context, child) => Text(
                _text(Curves.easeOutCubic.transform(_roller.value)),
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: c.text,
                  fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(widget.label, style: TextStyle(fontSize: 12, color: c.textSecondary)),
          ],
        ),
      ),
    );
  }
}

class _SourcePill extends StatelessWidget {
  const _SourcePill({required this.slide, required this.onSlide});

  final int slide;
  final ValueChanged<int> onSlide;

  static const List<String> _labels = ['网易云', 'B站'];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final reduced = ZtMotion.reduced(context);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.hover,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.divider),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final half = constraints.maxWidth / 2;
          return Stack(
            alignment: Alignment.center,
            children: [
              AnimatedPositioned(
                duration: reduced ? Duration.zero : ZtMotion.medium,
                curve: ZtMotion.standard,
                left: slide == 0 ? 0 : half,
                top: 0,
                bottom: 0,
                width: half,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.elevated,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 6,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < 2; i++)
                    Expanded(
                      child: ZtPressable(
                        key: ValueKey('library-source-$i'),
                        borderRadius: BorderRadius.circular(999),
                        pressedScale: 0.97,
                        semanticLabel: _labels[i],
                        onTap: () => onSlide(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _StatusDot(
                                color: i == 0 ? c.accent : LibraryAccountCard.biliTint,
                                // 演示数据里 B 站未连接，原版离线的点不出呼吸环
                                // （`.account-card__status-dot.offline::after { display: none }`）。
                                ping: i == 0,
                              ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  _labels[i],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: slide == i ? FontWeight.w700 : FontWeight.w500,
                                    color: slide == i
                                        ? (i == 0 ? c.accent : c.text)
                                        : c.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// `.account-card__status-dot`（`components/LibraryAccountCard.svelte:342-351`）：
/// 7px 实心点带 `0 0 8px` 同色光晕，`::after` 是
/// `animation: account-dot 2.4s ease-out infinite` 的呼吸环，
/// `0% scale(1)/opacity .45 → 70%,100% scale(2.6)/opacity 0`。
/// 原版离线态 `::after { display: none }`（347 行）→ [ping] 为 false；
/// reduced-motion 下 `animation: none`（391 行），常驻循环动画在测试里也必须停帧。
class _StatusDot extends StatefulWidget {
  const _StatusDot({required this.color, required this.ping});

  final Color color;
  final bool ping;

  @override
  State<_StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<_StatusDot> with SingleTickerProviderStateMixin {
  static final bool _animationsEnabled =
      !Platform.environment.containsKey('FLUTTER_TEST');

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.ping || !_animationsEnabled || ZtMotion.reduced(context)) return;
    _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final BoxDecoration dot = BoxDecoration(
      shape: BoxShape.circle,
      color: widget.color,
      boxShadow: <BoxShadow>[
        BoxShadow(color: widget.color.withValues(alpha: 0.55), blurRadius: 8),
      ],
    );
    return SizedBox(
      width: 7,
      height: 7,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              if (!_controller.isAnimating) return const SizedBox.shrink();
              // 关键帧 0% → 70% 走完整个扩张淡出，之后保持淡空。
              final double raw = _controller.value / 0.7;
              final double t = Curves.easeOut.transform(raw > 1 ? 1 : raw);
              return Transform.scale(
                scale: 1 + 1.6 * t,
                child: Opacity(
                  opacity: 0.45 * (1 - t),
                  child: SizedBox(
                    width: 7,
                    height: 7,
                    child: DecoratedBox(decoration: dot),
                  ),
                ),
              );
            },
          ),
          SizedBox(
            width: 7,
            height: 7,
            child: DecoratedBox(decoration: dot),
          ),
        ],
      ),
    );
  }
}
