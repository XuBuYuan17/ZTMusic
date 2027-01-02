import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/mock_data.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../utils/platform_env.dart';
import '../../widgets/pressable.dart';

/// 资料库顶部账号资料卡，对照原版 `src/lib/components/LibraryAccountCard.svelte`
/// （origin/DEV f1d159ff，结构断言见 `library/profile-visual.test.js`）。
///
/// 原版把「网易云 / B站」两套资料卡叠在同一张卡里，用一条分段 pill 换源：
/// - `containerClasses={{ 'is-wide': 560, 'is-wider': 820 }}` 是卡片自身宽度的容器查询：
///   窄版纵向（身份 → 统计 → 整宽 pill），宽版 `minmax(0, 1.35fr) auto minmax(0, .95fr)`
///   排成 [身份列 | 渐变分隔线 | 统计]，pill 收进身份列底部；
/// - 头像 64→72→82、昵称 18→20→22、统计值 20→22→26、统计标签 11→12、pill 文案 12→12.5；
/// - ≥820 才显示 `.account-card__plat-state`（`· 已连接 / · 未连接`）；
/// - 换源时头像 `rotateY(22deg) scale(.88)`、透明度 .35 倾斜 150ms 再换脸，
///   统计数字按 `1-(1-p)^3` 滚动 560ms；
/// - 左右横拖（阈值 `max(44px, 14% 宽)`）与 ←/→ 键同样换源。
///
/// 原版 302-303 行 `.account-card__aura, .account-card__avatar-glow { display: none; }`
/// 关掉了色雾与头像辉光，这里同样不画，不保留一层看不见的常驻动画。
class LibraryAccountCard extends StatefulWidget {
  const LibraryAccountCard({
    super.key,
    required this.slide,
    required this.onSlide,
  });

  /// 0 = 网易云，1 = B站。状态由资料库页持有，和歌单柜分组筛选联动。
  final int slide;
  final ValueChanged<int> onSlide;

  /// `.account-card--bili { --account-accent: #fb7299 }`。
  static const Color biliTint = Color(0xFFFB7299);

  /// `.account-card { --account-accent: #4fb3b3 }`，深浅主题都不改写。
  static const Color neteaseTint = Color(0xFF4FB3B3);

  @override
  State<LibraryAccountCard> createState() => _LibraryAccountCardState();
}

class _LibraryAccountCardState extends State<LibraryAccountCard> {
  // 原版 connections：演示数据里网易云已连接、B 站未连接（`.status-dot.offline`）。
  static const List<bool> _connected = <bool>[true, false];

  /// `avatarPlatform`：倾斜 150ms 后才换成新平台的头像。
  late bool _onBiliAvatar = widget.slide == 1;
  bool _flipping = false;
  Timer? _flipTimer;
  double _dragDx = 0;

  /// 原版把键盘监听挂在 header 上，焦点落在卡内后 ←/→ 即可换源。
  final FocusNode _focusNode = FocusNode(debugLabel: 'LibraryAccountCard');

  @override
  void didUpdateWidget(LibraryAccountCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slide != widget.slide) _flipTo(widget.slide == 1);
  }

  @override
  void dispose() {
    _flipTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _go(int next) {
    final int target = next < 0 ? 0 : (next > 1 ? 1 : next);
    if (target == widget.slide) return;
    widget.onSlide(target);
  }

  /// `flipAvatar`（原版 67-72 行）：reduced-motion 直接换脸，不走倾斜。
  void _flipTo(bool bili) {
    _flipTimer?.cancel();
    if (ZtMotion.reduced(context)) {
      if (_flipping || _onBiliAvatar != bili) {
        setState(() {
          _onBiliAvatar = bili;
          _flipping = false;
        });
      }
      return;
    }
    setState(() => _flipping = true);
    _flipTimer = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      setState(() {
        _onBiliAvatar = bili;
        _flipping = false;
      });
    });
  }

  /// `pointerDown/Move/Up`（原版 134-167 行）：只认横向，松手按阈值翻页。
  void _dragStart(DragStartDetails _) => _dragDx = 0;

  void _dragUpdate(DragUpdateDetails details) => _dragDx += details.delta.dx;

  void _dragEnd(DragEndDetails _) {
    final double dx = _dragDx;
    _dragDx = 0;
    final double width = context.size?.width ?? 0;
    final double limit = math.max(44, width * 0.14);
    if (dx.abs() > limit) _go(dx < 0 ? widget.slide + 1 : widget.slide - 1);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _go(widget.slide - 1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _go(widget.slide + 1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool onBili = widget.slide == 1;
    final Color levelTint =
        onBili ? LibraryAccountCard.biliTint : LibraryAccountCard.neteaseTint;

    // `.account-card` 的组件级变量：深色是白色叠加，浅色是中性墨色叠加。
    final Color pillFill =
        c.resolve(dark: const Color(0x0EFFFFFF), light: const Color(0x0B0F1219));
    final Color accountDivider =
        c.resolve(dark: const Color(0x14FFFFFF), light: const Color(0x130F1219));
    final Color thumbFill =
        c.resolve(dark: const Color(0x21FFFFFF), light: const Color(0xEBFFFFFF));
    final Color topHighlight =
        c.resolve(dark: const Color(0x0AFFFFFF), light: const Color(0xB3FFFFFF));
    final Color wash =
        c.resolve(dark: const Color(0x09FFFFFF), light: const Color(0x00FFFFFF));

    return LayoutBuilder(builder: (context, constraints) {
      final _Metrics m = _Metrics(constraints.maxWidth);
      final Widget identity = _Identity(
        slide: widget.slide,
        metrics: m,
        avatarOnBili: _onBiliAvatar,
        flipping: _flipping,
        onSlide: _go,
        pillFill: pillFill,
        accountDivider: accountDivider,
        thumbFill: thumbFill,
        levelTint: levelTint,
      );
      final Widget stats = _Stats(
        onBili: onBili,
        metrics: m,
        accountDivider: accountDivider,
      );
      final Widget switcher = _SourceSwitcher(
        slide: widget.slide,
        onSlide: _go,
        metrics: m,
        desktop: false,
        pillFill: pillFill,
        accountDivider: accountDivider,
        thumbFill: thumbFill,
      );

      final Widget content = Padding(
        padding: m.contentPadding,
        child: m.wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(flex: 135, child: identity),
                  SizedBox(width: m.contentGap),
                  Container(
                    width: 1,
                    height: m.dividerHeight,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          accountDivider.withValues(alpha: 0),
                          accountDivider,
                          accountDivider,
                          accountDivider.withValues(alpha: 0),
                        ],
                        stops: const <double>[0, 0.18, 0.82, 1],
                      ),
                    ),
                  ),
                  SizedBox(width: m.contentGap),
                  Expanded(flex: 95, child: stats),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: m.contentGap,
                children: [identity, stats, switcher],
              ),
      );

      return Focus(
        focusNode: _focusNode,
        onKeyEvent: _onKey,
        child: Listener(
          onPointerDown: (_) => _focusNode.requestFocus(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: _dragStart,
            onHorizontalDragUpdate: _dragUpdate,
            onHorizontalDragEnd: _dragEnd,
            onHorizontalDragCancel: () => _dragDx = 0,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: c.elevated,
                borderRadius: BorderRadius.circular(ZtRadii.xl),
                border: Border.all(color: c.divider),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[wash, wash.withValues(alpha: 0)],
                  stops: const <double>[0, 0.46],
                ),
                boxShadow: ZtShadows.sm(
                    dark: Theme.of(context).brightness == Brightness.dark),
              ),
              child: Stack(
                children: <Widget>[
                  content,
                  // `inset 0 1px 0`：卡片内沿顶部的一道高光。
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: SizedBox(
                        height: 1, child: ColoredBox(color: topHighlight)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// 原版三档容器查询（`is-wide: 560`, `is-wider: 820`），`is-wider` 继承 `is-wide`。
class _Metrics {
  _Metrics(double width)
      : wide = width >= 560,
        wider = width >= 820;

  final bool wide;
  final bool wider;

  EdgeInsets get contentPadding => wider
      ? const EdgeInsets.symmetric(horizontal: 30, vertical: 26)
      : wide
          ? const EdgeInsets.symmetric(horizontal: 22, vertical: 18)
          : const EdgeInsets.fromLTRB(14, 14, 14, 12);

  double get contentGap => wider ? 26 : (wide ? 18 : 10);

  double get identityColGap => wider ? 18 : 12;

  double get identityTopGap => wider ? 18 : (wide ? 14 : 12);

  double get identityTextGap => wide ? 4 : 3;

  double get avatarSize => wider ? 82 : (wide ? 72 : 64);

  double get nameSize => wider ? 22 : (wide ? 20 : 18);

  double get nameLineGap => wide ? 8 : 6;

  double get nameLineRunGap => wide ? 6 : 4;

  EdgeInsets get badgePadding => wide
      ? const EdgeInsets.symmetric(horizontal: 8, vertical: 2)
      : const EdgeInsets.symmetric(horizontal: 7, vertical: 1);

  double get badgeFontSize => wide ? 11 : 10;

  double get badgeLineHeight => wide ? 1.4 : 1.35;

  double get bioFontSize => wide ? 13 : 12;

  double get bioLineHeight => wide ? 1.5 : 1.45;

  double get dividerHeight => wider ? 84 : 64;

  double get platButtonPaddingH => wider ? 14 : (wide ? 10 : 8);

  double get platButtonPaddingV => wide ? 7 : 6;

  double get platButtonFontSize => wider ? 12.5 : 12;

  double get statsGap => wider ? 6 : (wide ? 4 : 0);

  EdgeInsets get statCellPadding => wider
      ? const EdgeInsets.symmetric(horizontal: 8, vertical: 12)
      : wide
          ? const EdgeInsets.symmetric(horizontal: 4, vertical: 8)
          : const EdgeInsets.symmetric(horizontal: 4, vertical: 2);

  double get statCellGap => wider ? 4 : (wide ? 3 : 2);

  double get statValueSize => wider ? 26 : (wide ? 22 : 20);

  double get statLabelSize => wide ? 12 : 11;
}

/// `.account-card__identity-col`：身份信息，宽版把 pill 收在下面。
class _Identity extends StatelessWidget {
  const _Identity({
    required this.slide,
    required this.metrics,
    required this.avatarOnBili,
    required this.flipping,
    required this.onSlide,
    required this.pillFill,
    required this.accountDivider,
    required this.thumbFill,
    required this.levelTint,
  });

  final int slide;
  final _Metrics metrics;
  final bool avatarOnBili;
  final bool flipping;
  final ValueChanged<int> onSlide;
  final Color pillFill;
  final Color accountDivider;
  final Color thumbFill;
  final Color levelTint;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool onBili = slide == 1;
    final String name = onBili ? '尚未连接 B 站' : ztProfileName;
    final String bio = onBili ? '连接后可查看 B 站资料、粉丝数据与收藏夹' : ztProfileTagline;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            _Avatar(size: metrics.avatarSize, flipping: flipping),
            SizedBox(width: metrics.identityTopGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Wrap(
                    spacing: metrics.nameLineGap,
                    runSpacing: metrics.nameLineRunGap,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Semantics(
                        header: true,
                        child: Text(
                          name,
                          style: TextStyle(
                            fontSize: metrics.nameSize,
                            fontWeight: FontWeight.w700,
                            height: 1.2,
                            color: c.text,
                          ),
                        ),
                      ),
                      if (!onBili && ztProfileLevel.isNotEmpty)
                        _IdentityBadge(
                          text: ztProfileLevel,
                          level: true,
                          tone: levelTint,
                          metrics: metrics,
                          accountDivider: accountDivider,
                        ),
                      if (onBili)
                        _IdentityBadge(
                          text: 'B站',
                          level: false,
                          tone: levelTint,
                          metrics: metrics,
                          accountDivider: accountDivider,
                        ),
                    ],
                  ),
                  SizedBox(height: metrics.identityTextGap),
                  Text(
                    bio,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: metrics.bioFontSize,
                      height: metrics.bioLineHeight,
                      color: c.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (metrics.wide) ...<Widget>[
          SizedBox(height: metrics.identityColGap),
          Align(
            alignment: Alignment.centerLeft,
            child: _SourceSwitcher(
              slide: slide,
              onSlide: onSlide,
              metrics: metrics,
              desktop: true,
              pillFill: pillFill,
              accountDivider: accountDivider,
              thumbFill: thumbFill,
            ),
          ),
        ],
      ],
    );
  }
}

/// `ui/ProfileAvatar`：演示数据没有头像地址，统一画原版的默认用户图标。
/// 换源时 `rotateY(22deg) scale(.88)` 420ms `cubic-bezier(.22,1,.36,1)`，
/// 透明度走 220ms ease（原版 316-317 行）。
class _Avatar extends StatelessWidget {
  const _Avatar({required this.size, required this.flipping});

  final double size;
  final bool flipping;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool reduced = ZtMotion.reduced(context);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: flipping ? 1 : 0),
      duration: reduced ? Duration.zero : const Duration(milliseconds: 420),
      curve: ZtMotion.outExpo,
      child: AnimatedOpacity(
        opacity: flipping ? 0.35 : 1,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.ease,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.elevated,
            borderRadius: BorderRadius.circular(ZtRadii.lg),
            border: Border.all(color: c.divider),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x14141416),
                offset: Offset(0, 2),
                blurRadius: 8,
              ),
            ],
          ),
          child: Icon(Icons.person_rounded, size: 40, color: c.textSecondary),
        ),
      ),
      builder: (context, t, child) => Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 1 / 600)
          ..rotateY(0.384 * t)
          ..scaleByDouble(1 - 0.12 * t, 1 - 0.12 * t, 1, 1),
        child: child,
      ),
    );
  }
}

/// `ui/IdentityBadge`：`level` 用强调色描边，`role` 用卡片自己的 pill 底色。
class _IdentityBadge extends StatelessWidget {
  const _IdentityBadge({
    required this.text,
    required this.level,
    required this.tone,
    required this.metrics,
    required this.accountDivider,
  });

  final String text;
  final bool level;
  final Color tone;
  final _Metrics metrics;
  final Color accountDivider;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final Color fill = level
        ? tone.withValues(alpha: 0.16)
        : c.resolve(dark: const Color(0x0EFFFFFF), light: const Color(0x0B0F1219));
    final Color border = level ? tone.withValues(alpha: 0.36) : accountDivider;
    return Container(
      padding: metrics.badgePadding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: metrics.badgeFontSize,
          height: metrics.badgeLineHeight,
          fontWeight: level ? FontWeight.w700 : FontWeight.w500,
          color: level ? tone : c.textSecondary,
        ),
      ),
    );
  }
}

class _ProfileStat {
  const _ProfileStat(this.value, this.label);

  final String value;
  final String label;
}

/// `ui/StatGrid`：窄版三列均分 + 上下细线 + 分隔线，宽版去掉描边改成卡片化格子。
class _Stats extends StatelessWidget {
  const _Stats({
    required this.onBili,
    required this.metrics,
    required this.accountDivider,
  });

  final bool onBili;
  final _Metrics metrics;
  final Color accountDivider;

  @override
  Widget build(BuildContext context) {
    final List<_ProfileStat> stats = onBili
        ? const <_ProfileStat>[
            _ProfileStat('—', '关注'),
            _ProfileStat('—', '粉丝'),
            _ProfileStat('—', '收藏夹'),
          ]
        : <_ProfileStat>[
            for (final s in ztProfileStats) _ProfileStat(s.value, s.label),
          ];

    Widget cell(int index) => Padding(
          padding: metrics.statCellPadding,
          child: _StatCell(
            stat: stats[index],
            metrics: metrics,
            divider: accountDivider,
            separator: !metrics.wide && index < stats.length - 1,
          ),
        );

    final Widget row = Container(
      decoration: metrics.wide
          ? null
          : BoxDecoration(
              border: Border.symmetric(
                horizontal: BorderSide(color: accountDivider),
              ),
            ),
      padding: metrics.wide
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: <Widget>[
          for (var i = 0; i < stats.length; i++) ...<Widget>[
            if (i > 0 && metrics.wide) SizedBox(width: metrics.statsGap),
            Expanded(child: cell(i)),
          ],
        ],
      ),
    );

    return Semantics(
      container: true,
      label: onBili ? 'B 站账号数据' : '账号数据',
      child: row,
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.stat,
    required this.metrics,
    required this.divider,
    required this.separator,
  });

  final _ProfileStat stat;
  final _Metrics metrics;
  final Color divider;

  /// 窄版格子之间的竖向分隔线（宽版 `.account-card__stats > div::after` 被隐藏）。
  final bool separator;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final Widget body = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _StatValue(
          value: stat.value,
          fontSize: metrics.statValueSize,
        ),
        SizedBox(height: metrics.statCellGap),
        Text(
          stat.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: metrics.statLabelSize,
            height: 1.25,
            color: c.textSecondary,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
    final Widget cell = separator
        ? Stack(
            alignment: Alignment.center,
            children: <Widget>[
              body,
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                child: FractionallySizedBox(
                  heightFactor: 0.64,
                  child: SizedBox(width: 1, child: ColoredBox(color: divider)),
                ),
              ),
            ],
          )
        : body;
    return cell;
  }
}

/// 统计数字滚动对照原版 82-106 行：只在统计值变化（换源）时跑，时长 560ms、
/// 缓动 `1-(1-p)^3`（即 `Curves.easeOutCubic`），首帧直接给终值；数字按
/// `statParts` 拆成「前导数字 + 后缀」，有小数按 `toFixed(decimals)`，否则 `round`。
class _StatValue extends StatefulWidget {
  const _StatValue({required this.value, required this.fontSize});

  final String value;
  final double fontSize;

  @override
  State<_StatValue> createState() => _StatValueState();
}

class _StatValueState extends State<_StatValue>
    with SingleTickerProviderStateMixin {
  static const Duration _rollDuration = Duration(milliseconds: 560);
  static final RegExp _parts = RegExp(r'^(\d+(?:\.\d+)?)(.*)$');

  late final AnimationController _roller = AnimationController(
    vsync: this,
    duration: _rollDuration,
    value: 1,
  );

  bool _parsable = false;
  double _target = 0;
  String _suffix = '';
  int _decimals = 0;

  @override
  void initState() {
    super.initState();
    _parse(widget.value);
  }

  @override
  void didUpdateWidget(_StatValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    _parse(widget.value);
    if (ZtMotion.reduced(context)) {
      _roller.value = 1;
      return;
    }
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
    final String number = _decimals > 0
        ? value.toStringAsFixed(_decimals)
        : value.round().toString();
    return '$number$_suffix';
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return AnimatedBuilder(
      animation: _roller,
      builder: (context, child) => Text(
        _text(Curves.easeOutCubic.transform(_roller.value)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: widget.fontSize,
          fontWeight: FontWeight.w700,
          height: 1.15,
          color: c.text,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// `.account-card__pill`：窄版整宽两等分，宽版收缩在身份列里，滑块 360ms `outExpo`
/// 跟随当前平台（原版 `sliderPill` 量按钮实际宽度，这里用同样的字宽量法）。
class _SourceSwitcher extends StatefulWidget {
  const _SourceSwitcher({
    required this.slide,
    required this.onSlide,
    required this.metrics,
    required this.desktop,
    required this.pillFill,
    required this.accountDivider,
    required this.thumbFill,
  });

  final int slide;
  final ValueChanged<int> onSlide;
  final _Metrics metrics;
  final bool desktop;
  final Color pillFill;
  final Color accountDivider;
  final Color thumbFill;

  @override
  State<_SourceSwitcher> createState() => _SourceSwitcherState();
}

class _SourceSwitcherState extends State<_SourceSwitcher> {
  static const List<String> _labels = <String>['网易云', 'B站'];
  static const List<String> _states = <String>['· 已连接', '· 未连接'];

  int _hover = -1;

  TextStyle _labelStyle(bool active) => TextStyle(
        fontSize: widget.metrics.platButtonFontSize,
        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        height: 1.2,
      );

  double _textWidth(BuildContext context, String text, TextStyle style) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    return painter.width;
  }

  double _buttonWidth(BuildContext context, int index) {
    final TextPainter name = TextPainter(
      text: TextSpan(
        text: _labels[index],
        style: _labelStyle(widget.slide == index),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final double state = widget.metrics.wider
        ? _textWidth(context, _states[index], _labelStyle(false)) + 7
        : 0;
    // dot 7 + gap 7 + 文案 +（wider 时 gap 7 + 状态文案）；向上取整避免 1px 省略号。
    return (widget.metrics.platButtonPaddingH * 2 + 14 + name.width + state)
        .ceilToDouble();
  }

  Widget _button(BuildContext context, int index, {required bool stretch}) {
    final ZtColors c = ZtColors.of(context);
    final bool connected = _LibraryAccountCardState._connected[index];
    final bool active = widget.slide == index;
    final Color color = active
        ? (index == 0 ? c.accent : c.text)
        : (_hover == index ? c.text : c.textSecondary);
    final Widget label = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        _StatusDot(
          color: connected
              ? (index == 0 ? c.accent : LibraryAccountCard.biliTint)
              : c.textTertiary,
          ping: connected,
          glow: connected,
        ),
        const SizedBox(width: 7),
        Flexible(
          child: AnimatedDefaultTextStyle(
            duration: ZtMotion.effective(context, ZtMotion.fast),
            curve: ZtMotion.standard,
            style: _labelStyle(active).copyWith(color: color),
            child: Text(
              _labels[index],
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (widget.metrics.wider) ...<Widget>[
          const SizedBox(width: 7),
          Text(
            _states[index],
            maxLines: 1,
            style: TextStyle(
              fontSize: widget.metrics.platButtonFontSize,
              height: 1.2,
              fontWeight: FontWeight.w500,
              color: c.textTertiary,
            ),
          ),
        ],
      ],
    );
    final Widget button = ZtPressable(
      key: ValueKey<String>('library-source-$index'),
      borderRadius: BorderRadius.circular(999),
      pressedScale: 0.97,
      semanticLabel: _labels[index],
      onTap: () => widget.onSlide(index),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = index),
        onExit: (_) => setState(() => _hover = -1),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.metrics.platButtonPaddingH,
            vertical: widget.metrics.platButtonPaddingV,
          ),
          child: label,
        ),
      ),
    );
    if (stretch) return Expanded(child: button);
    return SizedBox(width: _buttonWidth(context, index), child: button);
  }

  @override
  Widget build(BuildContext context) {
    final bool reduced = ZtMotion.reduced(context);
    final bool stretch = !widget.desktop;
    final Widget buttons = Row(
      mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min,
      children: <Widget>[
        _button(context, 0, stretch: stretch),
        _button(context, 1, stretch: stretch),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: widget.pillFill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: widget.accountDivider),
      ),
      child: LayoutBuilder(builder: (context, constraints) {
        final double inner = constraints.maxWidth;
        double left = 0;
        double width = inner;
        if (!stretch) {
          final double first = _buttonWidth(context, 0);
          width = widget.slide == 0 ? first : _buttonWidth(context, 1);
          left = widget.slide == 0 ? 0 : first;
        } else {
          width = inner / 2;
          left = widget.slide == 0 ? 0 : width;
        }
        return Stack(
          alignment: Alignment.center,
          children: <Widget>[
            AnimatedPositioned(
              duration: reduced ? Duration.zero : ZtMotion.gestureReturn,
              curve: ZtMotion.spring,
              left: left,
              top: 0,
              bottom: 0,
              width: width,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.thumbFill,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: const <BoxShadow>[
                    BoxShadow(
                      color: Color(0x29000000),
                      blurRadius: 12,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
              ),
            ),
            buttons,
          ],
        );
      }),
    );
  }
}

/// `.account-card__status-dot`（原版 342-351 行）：7px 实心点带 `0 0 8px` 同色光晕，
/// `::after` 是 `account-dot 2.4s ease-out infinite` 的呼吸环，
/// `0% scale(1)/opacity .45 → 70%,100% scale(2.6)/opacity 0`。
/// 离线态 `--dot-color: var(--text-tertiary)` 且 `box-shadow: none`、`::after { display: none }`
/// （346-347 行）→ [ping]、[glow] 为 false；reduced-motion 下 `animation: none`，
/// 常驻循环动画在测试里也必须停帧。
class _StatusDot extends StatefulWidget {
  const _StatusDot({
    required this.color,
    required this.ping,
    required this.glow,
  });

  final Color color;
  final bool ping;
  final bool glow;

  @override
  State<_StatusDot> createState() => _StatusDotState();
}

class _StatusDotState extends State<_StatusDot>
    with SingleTickerProviderStateMixin {
  static final bool _animationsEnabled = !isFlutterTest;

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
    if (!widget.ping || !_animationsEnabled || ZtMotion.reduced(context)) {
      return;
    }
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
      boxShadow: widget.glow
          ? <BoxShadow>[
              BoxShadow(color: widget.color.withValues(alpha: 0.55), blurRadius: 8),
            ]
          : null,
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
