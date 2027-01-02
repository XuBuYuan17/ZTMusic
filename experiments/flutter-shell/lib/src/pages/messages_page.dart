import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../state/providers.dart';
import '../utils/platform_env.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';
import '../widgets/pressable.dart';

/// 通知页，对照 `pages/pc/Messages.svelte` + `components/messages/MessageList.svelte`：
/// 页头（标题 + 说明 + 全部已读 / 刷新）+ 一张 `.messages-card`，卡内是分类页签
/// （全部 / 私信 / 通知 / 提及，带计数与「N 条」摘要）与通知列表。
///
/// 原版数据来自网易云私信/通知接口，实验壳用 `mock_data.dart` 的演示通知，
/// 时间与未读数按索引固定补齐（原版 `formatMessageTime` 输出 `12/30 21:14` 形态）。
class MessagesPage extends ConsumerStatefulWidget {
  const MessagesPage({
    super.key,
    this.isMobile = false,
    this.onBack,
    this.onOpenChat,
  });

  final bool isMobile;
  final VoidCallback? onBack;
  final ValueChanged<String>? onOpenChat;

  @override
  ConsumerState<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends ConsumerState<MessagesPage> {
  /// 与原版 `filterTabs` 同序：全部 / 私信 / 通知 / 提及。
  static const List<String> _tabLabels = <String>['全部', '私信', '通知', '提及'];

  final List<_DemoRow> _rows = _buildDemoRows();
  int _tab = 0;
  bool _refreshing = false;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncUnread();
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  void _syncUnread() {
    ref.read(notificationUnreadProvider.notifier).state = _unreadTotal;
  }

  bool _matches(_DemoRow row) => switch (_tab) {
        1 => row.kind == '私信',
        2 => row.kind == '通知',
        3 => row.kind == '提及',
        _ => true,
      };

  int get _unreadTotal =>
      _rows.fold(0, (int sum, _DemoRow row) => sum + row.unread);

  void _open(_DemoRow row) {
    setState(() => row.unread = 0);
    _syncUnread();
    if (row.kind == '私信') {
      final handler = widget.onOpenChat;
      if (handler != null) {
        handler(row.name);
      } else {
        ref.read(openedChatProvider.notifier).state = row.name;
      }
    }
  }

  void _markAllRead() {
    setState(() {
      for (final _DemoRow row in _rows) {
        row.unread = 0;
      }
    });
    _syncUnread();
  }

  void _refresh() {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() => _refreshing = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final double pad = widget.isMobile ? 16.0 : 8.0;
    final List<_DemoRow> filtered =
        _rows.where(_matches).toList(growable: false);
    final List<int> counts = <int>[
      _rows.length,
      _rows.where((_DemoRow r) => r.kind == '私信').length,
      _rows.where((_DemoRow r) => r.kind == '通知').length,
      _rows.where((_DemoRow r) => r.kind == '提及').length,
    ];

    return ListView(
      key: const PageStorageKey('messages-desktop'),
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: <Widget>[
        if (widget.isMobile) ...<Widget>[
          ZtPageTitle(
            title: '通知',
            subtitle: '查看新歌提醒、系统通知与音乐分享',
            showBrand: true,
            onBack: widget.onBack,
          ),
          // 原版手持端把这两个动作放进顶部页头栏，这里紧跟标题右对齐。
          const SizedBox(height: 6),
          Align(alignment: Alignment.centerRight, child: _actions()),
        ] else
          _header(c),
        const SizedBox(height: 18),
        _card(c, counts, filtered),
      ],
    );
  }

  /// `.page-header`：28px 标题 + 13px 说明，右侧「全部已读」与刷新圆钮。
  Widget _header(ZtColors c) {
    return Wrap(
      spacing: 16,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '通知',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '查看新歌提醒、系统通知与音乐分享',
              style: TextStyle(fontSize: 13, color: c.textTertiary),
            ),
          ],
        ),
        _actions(),
      ],
    );
  }

  /// `.messages-actions`：未读时给「全部已读 · N」，再加刷新圆钮。
  Widget _actions() {
    final int unread = _unreadTotal;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        if (unread > 0)
          _PlainButton(
            label: '全部已读 · ${unread > 99 ? '99+' : unread}',
            onTap: _markAllRead,
          ),
        _RoundIconButton(
          icon: Icons.refresh,
          semanticLabel: '刷新通知',
          busy: _refreshing,
          onTap: _refresh,
        ),
      ],
    );
  }

  Widget _tabAt(int i, List<int> counts, bool mobile) {
    return _Tab(
      label: _tabLabels[i],
      count: counts[i],
      selected: _tab == i,
      mobile: mobile,
      onTap: () => setState(() => _tab = i),
    );
  }

  /// `.messages-card`：桌面端是带描边与阴影的卡片；手持端原版去掉卡片外壳
  /// （`html.mobile-runtime .messages-card { border: 0; background: transparent }`），
  /// 页签变成等宽胶囊并隐藏「N 条」摘要。
  Widget _card(ZtColors c, List<int> counts, List<_DemoRow> filtered) {
    final bool mobile = widget.isMobile;
    return Container(
      decoration: mobile
          ? null
          : BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(ZtRadii.lg),
              border: Border.all(color: c.divider),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 3,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
      clipBehavior: mobile ? Clip.none : Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            constraints: BoxConstraints(minHeight: mobile ? 49 : 54),
            padding: mobile
                ? const EdgeInsets.only(top: 9, bottom: 8)
                : const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: c.divider)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: mobile
                      // 手持端页签等宽铺满，不需要横向滚动。
                      ? Row(
                          children: <Widget>[
                            for (var i = 0; i < _tabLabels.length; i++)
                              Expanded(child: _tabAt(i, counts, true)),
                          ],
                        )
                      : SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: <Widget>[
                              for (var i = 0; i < _tabLabels.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: _tabAt(i, counts, false),
                                ),
                            ],
                          ),
                        ),
                ),
                if (!mobile) ...<Widget>[
                  const SizedBox(width: 12),
                  Text(
                    '${filtered.length} 条',
                    style: TextStyle(fontSize: 11.5, color: c.textTertiary),
                  ),
                  const SizedBox(width: 4),
                ],
              ],
            ),
          ),
          if (_refreshing)
            const Padding(
                padding: EdgeInsets.only(bottom: 8), child: _Skeleton())
          else if (filtered.isEmpty)
            _empty(c, _rows.isEmpty ? '暂无通知' : '此分类暂无通知')
          else
            Padding(
              padding: EdgeInsets.all(mobile ? 0 : 8),
              child: Column(
                children: <Widget>[
                  for (final _DemoRow row in filtered)
                    Padding(
                      padding: EdgeInsets.only(bottom: mobile ? 0 : 4),
                      child: _MessageRow(
                        row: row,
                        mobile: mobile,
                        onTap: () => _open(row),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// `.empty-state`：登录后无数据 / 该分类无数据。
  Widget _empty(ZtColors c, String text) {
    return Container(
      constraints: const BoxConstraints(minHeight: 260),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: c.textTertiary),
      ),
    );
  }
}

class _DemoRow {
  _DemoRow({
    required this.kind,
    required this.name,
    required this.body,
    required this.time,
    required this.unread,
  });

  final String kind;
  final String name;
  final String body;
  final String time;
  int unread;
}

/// 演示数据：正文与分类取自 `ztNotifications`，时间与未读数固定补齐。
List<_DemoRow> _buildDemoRows() {
  const List<String> times = <String>[
    '12/30 21:14',
    '12/30 09:02',
    '12/28 18:47',
  ];
  const List<int> unread = <int>[2, 0, 1];
  return <_DemoRow>[
    for (var i = 0; i < ztNotifications.length; i++)
      _DemoRow(
        kind: ztNotifications[i].kind,
        name: ztNotifications[i].title,
        body: ztNotifications[i].body,
        time: times[i % times.length],
        unread: unread[i % unread.length],
      ),
  ];
}

/// `.message-item`：头像（含未读点）+ 昵称与分类标签 + 时间 + 摘要 + 未读数。
class _MessageRow extends StatefulWidget {
  const _MessageRow({
    required this.row,
    required this.mobile,
    required this.onTap,
  });

  final _DemoRow row;
  final bool mobile;
  final VoidCallback onTap;

  @override
  State<_MessageRow> createState() => _MessageRowState();
}

class _MessageRowState extends State<_MessageRow> {
  /// `.message-item`（`components/messages/MessageList.svelte:294-320`）：
  /// `transition: background 150ms var(--ease-out), border-color 150ms var(--ease-out)`，
  /// hover 底色 `color-mix(bg-hover 78%, transparent)`、描边
  /// `color-mix(border 48%, transparent)`；手持端原版把 hover 底色/描边清空（484 行）。
  static const Duration _hoverDuration = Duration(milliseconds: 150);

  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final _DemoRow row = widget.row;
    final bool mobile = widget.mobile;
    final bool reduced = ZtMotion.reduced(context);
    final bool hovered = _hovered && !reduced && !mobile;
    final bool unread = row.unread > 0;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: ZtPressable(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(mobile ? 0 : ZtRadii.lg),
        pressedScale: 0.99,
        semanticLabel: '${row.kind}：${row.name}',
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : _hoverDuration,
          curve: Curves.easeOut,
          constraints: BoxConstraints(minHeight: mobile ? 72 : 56),
          padding: mobile
              ? const EdgeInsets.symmetric(vertical: 10)
              : const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          decoration: BoxDecoration(
            // 未读底色 `color-mix(accent 9%, surface)`（= accentSoft）优先，hover 再叠。
            color: hovered
                ? c.hover.withValues(alpha: c.hover.a * 0.78)
                : (unread && !mobile ? c.accentSoft : Colors.transparent),
            borderRadius: BorderRadius.circular(mobile ? 0 : ZtRadii.lg),
            // 原版：手持端只有下边框；桌面端整圈边框，未读时描强调色。
            border: mobile
                ? Border(bottom: BorderSide(color: c.divider))
                : Border.all(
                    color: unread
                        ? c.accent.withValues(alpha: 0.28)
                        : hovered
                            ? c.divider.withValues(alpha: c.divider.a * 0.48)
                            : Colors.transparent,
                  ),
          ),
          child: Row(
            children: <Widget>[
              _Avatar(unread: unread, mobile: mobile, kind: row.kind),
              SizedBox(width: mobile ? 12 : 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            row.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: mobile ? 15 : 14,
                              fontWeight:
                                  mobile ? FontWeight.w500 : FontWeight.w700,
                              // 原版只在手持端把未读昵称染成强调色。
                              color: unread && mobile ? c.accent : c.text,
                            ),
                          ),
                        ),
                        if (!mobile) ...<Widget>[
                          const SizedBox(width: 7),
                          _KindBadge(label: row.kind),
                        ],
                        const SizedBox(width: 12),
                        Text(
                          row.time,
                          style: TextStyle(
                            fontSize: mobile ? 11 : 11.5,
                            color: c.textTertiary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      row.body,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: mobile ? 1.4 : 1.2,
                        color: c.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (unread) ...<Widget>[
                const SizedBox(width: 10),
                _UnreadCount(count: row.unread, mobile: mobile),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// `.msg-avatar`：44（手持 48）圆形中性底 + 未读红点。
class _Avatar extends StatelessWidget {
  const _Avatar({
    required this.unread,
    required this.mobile,
    required this.kind,
  });

  final bool unread;
  final bool mobile;
  final String kind;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final double size = mobile ? 48 : 44;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: mobile ? BoxShape.rectangle : BoxShape.circle,
              borderRadius: mobile ? BorderRadius.circular(ZtRadii.sm) : null,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[c.hover, c.surface],
              ),
              // 原版是 `inset 0 0 0 1px rgba(255,255,255,.16)`，Flutter 用等宽描边近似。
              border:
                  mobile ? null : Border.all(color: const Color(0x29FFFFFF)),
            ),
            child: Icon(
              kind == '私信' ? Icons.person_outline : Icons.notifications_none,
              size: 18,
              color: c.textTertiary,
            ),
          ),
          if (unread)
            Positioned(
              top: 1,
              right: 1,
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: c.accent,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(color: c.surface, spreadRadius: 2),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// `.msg-kind`：10px 分类小标签。
class _KindBadge extends StatelessWidget {
  const _KindBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: c.elevated,
        // 原版 `.msg-kind` 用 var(--radius-xs) = 6。
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          height: 1.25,
          fontWeight: FontWeight.w500,
          color: c.textTertiary,
        ),
      ),
    );
  }
}

/// `.msg-unread-count`：20（手持 18）强调色计数胶囊。
class _UnreadCount extends StatelessWidget {
  const _UnreadCount({required this.count, required this.mobile});

  final int count;
  final bool mobile;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return Container(
      constraints: BoxConstraints(minWidth: mobile ? 18 : 20),
      height: mobile ? 18 : 20,
      padding: EdgeInsets.symmetric(horizontal: mobile ? 5 : 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.accent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: TextStyle(
          fontSize: mobile ? 10 : 11,
          height: 1,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

/// `.filter-tabs button`：文字 + 计数，桌面端选中用 `--bg-active`，手持端用强调色胶囊。
class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.count,
    required this.selected,
    required this.mobile,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final bool mobile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    // 桌面端 `.filter-tabs button` 用 var(--radius-sm)=8；手持端是 999 胶囊。
    final double radius = mobile ? 999 : ZtRadii.sm;
    final Color activeFg = mobile ? c.accent : c.text;
    Widget content = AnimatedContainer(
      duration: ZtMotion.effective(context, ZtMotion.fast),
      curve: ZtMotion.standard,
      constraints: BoxConstraints(minHeight: mobile ? 40 : 30),
      padding: EdgeInsets.symmetric(horizontal: mobile ? 10 : 11, vertical: 7),
      decoration: BoxDecoration(
        color:
            selected ? (mobile ? c.accentSoft : c.active) : Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Row(
        mainAxisSize: mobile ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment:
            mobile ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: mobile ? 13 : 12.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? activeFg : c.textSecondary,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '$count',
            style: TextStyle(
              fontSize: 11,
              color: selected ? activeFg : c.textTertiary,
            ),
          ),
        ],
      ),
    );
    if (mobile) content = SizedBox(width: double.infinity, child: content);
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(radius),
      pressedScale: 0.97,
      hoverColor: mobile ? null : c.hover,
      semanticLabel: '$label $count 条',
      child: content,
    );
  }
}

/// `.plain-btn`：36 高胶囊文字按钮。
class _PlainButton extends StatelessWidget {
  const _PlainButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      hoverColor: c.hover,
      pressedScale: 0.97,
      semanticLabel: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.divider),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 13, color: c.text),
        ),
      ),
    );
  }
}

/// `.icon-btn`：36x36 圆形图标钮。
class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
    this.busy = false,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return ZtPressable(
      onTap: busy ? null : onTap,
      borderRadius: BorderRadius.circular(999),
      hoverColor: c.hover,
      pressedScale: 0.92,
      semanticLabel: semanticLabel,
      child: Container(
        width: 36,
        height: 36,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.elevated,
          shape: BoxShape.circle,
          border: Border.all(color: c.divider),
        ),
        // `.icon-btn[aria-busy="true"] svg`（pages/pc/Messages.svelte:268）
        // `animation: spin 0.8s linear infinite`。
        child: _Spinning(
          spinning: busy,
          child: Icon(
            icon,
            size: 16,
            color: busy ? c.accent : c.text,
          ),
        ),
      ),
    );
  }
}

/// `.messages-skeleton`：刷新时的 6 行占位。
///
/// 扫光对照 `styles/loading.css:17-33,52-54`：`.skeleton-block/.skeleton-line` 的
/// `::after` 是 `linear-gradient(90deg, transparent, white 14%, transparent)`，
/// `animation: skeletonShimmer 1.15s var(--ease-out) infinite`，从 `translate3d(-100%)`
/// 扫到 `translate3d(100%)`，每行按 `--skeleton-delay` 错开相位。
/// 循环动画在 FLUTTER_TEST（会让 `pumpAndSettle` 卡死）与 reduced-motion 下不出。
class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton>
    with SingleTickerProviderStateMixin {
  static final bool _animationsEnabled = !isFlutterTest;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1150),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!_animationsEnabled || ZtMotion.reduced(context)) return;
    _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Column(
          children: <Widget>[
            for (var i = 0; i < 6; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: <Widget>[
                    _block(c, 44, 44, radius: 999, phase: i / 6),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _block(c, 160, 12,
                              radius: ZtRadii.sm / 2, phase: i / 6),
                          const SizedBox(height: 9),
                          _block(c, 240, 10,
                              radius: ZtRadii.sm / 2, phase: i / 6),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _block(
    ZtColors c,
    double width,
    double height, {
    required double radius,
    required double phase,
  }) {
    final BorderRadius borderRadius = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.hover,
                  borderRadius: borderRadius,
                ),
              ),
            ),
            if (_controller.isAnimating)
              Positioned.fill(
                child: Transform.translate(
                  offset: Offset(
                    -width +
                        2 *
                            width *
                            Curves.easeOut
                                .transform((_controller.value + phase) % 1),
                    0,
                  ),
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: <Color>[
                          Color(0x00FFFFFF),
                          Color(0x24FFFFFF),
                          Color(0x00FFFFFF),
                        ],
                      ),
                    ),
                    child: SizedBox(width: width, height: height),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// busy 时图标自转，对照 `pages/pc/Messages.svelte:268`
/// `.icon-btn[aria-busy="true"] svg { animation: spin 0.8s linear infinite }`。
/// 常驻循环动画在 FLUTTER_TEST（`pumpAndSettle` 会卡死）与 reduced-motion 下不启动。
class _Spinning extends StatefulWidget {
  const _Spinning({required this.spinning, required this.child});

  final bool spinning;
  final Widget child;

  @override
  State<_Spinning> createState() => _SpinningState();
}

class _SpinningState extends State<_Spinning>
    with SingleTickerProviderStateMixin {
  static final bool _animationsEnabled = !isFlutterTest;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Spinning oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spinning != widget.spinning) _sync();
  }

  void _sync() {
    final bool shouldSpin =
        widget.spinning && _animationsEnabled && !ZtMotion.reduced(context);
    if (shouldSpin) {
      if (!_controller.isAnimating) _controller.repeat();
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_controller.isAnimating) return widget.child;
    return RotationTransition(turns: _controller, child: widget.child);
  }
}
