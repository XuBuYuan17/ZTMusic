import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../playlist/playlist_action_sheet.dart';
import 'library_bento.dart';

/// DEV `PlaylistCabinet`：网格和手牌共用同一组筛选结果。
class LibraryPlaylistCabinet extends StatefulWidget {
  const LibraryPlaylistCabinet({
    super.key,
    required this.cards,
    required this.initialCover,
    required this.groupFilter,
    required this.onGroupFilter,
    required this.onOpen,
    required this.onPlay,
    required this.onCreate,
    required this.onConnectBili,
  });

  final List<ZtPlaylist> cards;
  final ZtPlaylist initialCover;
  final String groupFilter;
  final ValueChanged<String> onGroupFilter;
  final ValueChanged<ZtPlaylist> onOpen;
  final ValueChanged<ZtPlaylist> onPlay;
  final VoidCallback onCreate;
  final VoidCallback onConnectBili;

  @override
  State<LibraryPlaylistCabinet> createState() => _LibraryPlaylistCabinetState();
}

class _LibraryPlaylistCabinetState extends State<LibraryPlaylistCabinet>
    with AutomaticKeepAliveClientMixin {
  bool _grid = true;
  late String _focusId = widget.initialCover.id;

  // 滚出 ListView 缓存后仍保留视图与手牌位置。
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = ZtColors.of(context);
    final bili = widget.groupFilter == 'bili';
    final cards = widget.cards;
    final focus = cards.indexWhere((card) => card.id == _focusId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CabinetHead(
          count: bili ? 0 : cards.length,
          group: widget.groupFilter,
          onGroup: widget.onGroupFilter,
          grid: _grid,
          onGrid: (value) => setState(() => _grid = value),
          onCreate: widget.onCreate,
        ),
        const SizedBox(height: 14),
        // 演示账户没有 B 站数据，不能用网易云新建弹窗代替新建收藏夹。
        if (bili)
          _BiliConnect(empty: true, onTap: widget.onConnectBili)
        else ...[
          if (cards.isEmpty)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 22),
                child: Text('还没有歌单',
                    style: TextStyle(fontSize: 13, color: c.textSecondary)))
          else if (_grid || cards.length == 1)
            _CabinetGrid(cards: cards, onOpen: widget.onOpen)
          else
            _DesktopHand(
              cards: cards,
              index: focus < 0 ? 0 : focus,
              onSelect: (index) => setState(() => _focusId = cards[index].id),
              onPlay: widget.onPlay,
              onOpen: widget.onOpen,
            ),
          const SizedBox(height: 12),
          _BiliConnect(empty: false, onTap: widget.onConnectBili),
        ],
      ],
    );
  }
}

class _CabinetHead extends StatelessWidget {
  const _CabinetHead(
      {required this.count,
      required this.group,
      required this.onGroup,
      required this.grid,
      required this.onGrid,
      required this.onCreate});

  final int count;
  final String group;
  final ValueChanged<String> onGroup;
  final bool grid;
  final ValueChanged<bool> onGrid;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bili = group == 'bili';
    final groups = _Segments(children: [
      for (final (id, label) in const [
        ('all', '全部'),
        ('netease', '网易云歌单'),
        ('bili', 'B站歌单')
      ])
        _Segment(
            key: ValueKey('library-group-$id'),
            label: label,
            active: group == id,
            onTap: () => onGroup(id)),
    ]);
    return LayoutBuilder(builder: (context, constraints) {
      final wrap = constraints.maxWidth <=
          640 * MediaQuery.textScalerOf(context).scale(13) / 13;
      return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Row(spacing: 14, children: [
              Flexible(
                  flex: wrap ? 1 : 0,
                  child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 8,
                      children: [
                        Flexible(
                            child: Semantics(
                                header: true,
                                child: Text(bili ? 'B 站收藏夹' : '私人歌单',
                                    style: TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w700,
                                        height: 1.2,
                                        color: c.text)))),
                        if (count > 0)
                          Text(count.toString().padLeft(2, '0'),
                              style: TextStyle(
                                  fontSize: 15,
                                  height: 1,
                                  fontWeight: FontWeight.w500,
                                  color: c.textTertiary,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures()
                                  ])),
                      ])),
              if (!wrap) groups,
              if (!wrap) const Spacer(),
              if (!bili)
                Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
                  if (count > 1)
                    _Segments(children: [
                      _Segment(
                          key: const ValueKey('library-mode-browse'),
                          label: '唱片架手牌',
                          icon: Icons.view_stream_outlined,
                          active: !grid,
                          onTap: () => onGrid(false)),
                      _Segment(
                          key: const ValueKey('library-mode-grid'),
                          label: '网格',
                          icon: Icons.grid_view,
                          active: grid,
                          onTap: () => onGrid(true)),
                    ]),
                  IconButton.filled(
                    key: const ValueKey('library-create-playlist'),
                    tooltip: '新建歌单',
                    style: IconButton.styleFrom(
                        backgroundColor: c.accent,
                        foregroundColor: Colors.white,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    onPressed: onCreate,
                  ),
                ]),
            ]),
            if (wrap) groups,
          ]);
    });
  }
}

class _Segments extends StatelessWidget {
  const _Segments({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
          color: c.surface,
          border: Border.all(color: c.divider),
          borderRadius: BorderRadius.circular(999)),
      child: Wrap(spacing: 2, runSpacing: 2, children: children),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment(
      {super.key,
      required this.label,
      this.icon,
      required this.active,
      required this.onTap});
  final String label;
  final IconData? icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final button = TextButton(
      style: TextButton.styleFrom(
        padding: icon == null
            ? const EdgeInsets.symmetric(horizontal: 14)
            : EdgeInsets.zero,
        minimumSize: const Size(38, 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        elevation: active ? 1 : 0,
        shadowColor: const Color(0x40000000),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        animationDuration: ZtMotion.effective(context, ZtMotion.fast),
      ).copyWith(
        overlayColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.focused) ||
                    states.contains(WidgetState.pressed)
                ? c.text.withValues(alpha: 0.08)
                : Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith(
            (states) => active || states.contains(WidgetState.hovered)
                ? c.text
                : icon == null
                    ? c.textSecondary
                    : c.textTertiary),
        backgroundColor: WidgetStateProperty.resolveWith((states) => active
            ? c.elevated
            : states.contains(WidgetState.hovered)
                ? c.hover
                : Colors.transparent),
      ),
      onPressed: onTap,
      child: icon == null ? Text(label) : Icon(icon, size: 16),
    );
    return Semantics(
        selected: active,
        child: icon == null ? button : Tooltip(message: label, child: button));
  }
}

class _CabinetGrid extends StatelessWidget {
  const _CabinetGrid({required this.cards, required this.onOpen});
  final List<ZtPlaylist> cards;
  final ValueChanged<ZtPlaylist> onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        // DEV measureGrid 的断点仍按 176 + 14 计算，实际列间距为 18。
        final cols = ((width + 14) / 190).floor().clamp(2, 4);
        final cell = (width - 18 * (cols - 1)) / cols;
        return Wrap(spacing: 18, runSpacing: 22, children: [
          for (final card in cards)
            SizedBox(
                width: cell,
                child: _CabinetCard(playlist: card, onTap: () => onOpen(card))),
        ]);
      }),
    );
  }
}

class _CabinetCard extends StatefulWidget {
  const _CabinetCard({required this.playlist, required this.onTap});
  final ZtPlaylist playlist;
  final VoidCallback onTap;

  @override
  State<_CabinetCard> createState() => _CabinetCardState();
}

class _CabinetCardState extends State<_CabinetCard> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = widget.playlist;
    final active = _hover || _focus;
    final radius = BorderRadius.circular(ZtRadii.lg);
    void manage() => showPlaylistActionSheet(context, playlist: card);
    return Focus(
      canRequestFocus: false,
      onFocusChange: (value) => setState(() => _focus = value),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onSecondaryTap: manage,
          child: Stack(children: [
            TextButton(
              key: ValueKey('cabinet-card-${card.id}'),
              onPressed: widget.onTap,
              onLongPress: manage,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(borderRadius: radius),
                foregroundColor: c.text,
                textStyle: const TextStyle(fontWeight: FontWeight.w400),
              ).copyWith(
                overlayColor: WidgetStateProperty.resolveWith((states) =>
                    states.contains(WidgetState.focused) ||
                            states.contains(WidgetState.pressed)
                        ? c.text.withValues(alpha: 0.06)
                        : Colors.transparent),
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(
                      aspectRatio: 1,
                      child: AnimatedContainer(
                        duration: ZtMotion.effective(context, ZtMotion.menu),
                        curve: ZtMotion.outExpo,
                        transform: Matrix4.translationValues(0,
                            active && !ZtMotion.reduced(context) ? -2 : 0, 0),
                        decoration: BoxDecoration(
                          borderRadius: radius,
                          border: Border.all(color: c.divider),
                          color: c.layer,
                          boxShadow: active
                              ? ZtShadows.md(dark: dark)
                              : ZtShadows.sm(dark: dark),
                        ),
                        child: ExcludeSemantics(
                            child: CoverArt(
                                colors: card.coverColors,
                                label: card.coverLabel,
                                size: 112,
                                radius: ZtRadii.lg)),
                      ),
                    ),
                    Padding(
                        padding: const EdgeInsets.fromLTRB(2, 10, 2, 0),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 3,
                            children: [
                              Text(card.name,
                                  semanticsLabel: '打开歌单 ${card.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      height: 1.35,
                                      color: c.text)),
                              Text('${card.trackCount} 首 · 网易云',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12,
                                      height: 1.4,
                                      color: c.textTertiary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures()
                                      ])),
                            ])),
                  ]),
            ),
            if (active)
              Positioned(top: 8, right: 8, child: _MoreButton(card: card)),
          ]),
        ),
      ),
    );
  }
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({required this.card});
  final ZtPlaylist card;

  @override
  Widget build(BuildContext context) => IconButton(
        key: ValueKey('library-more-${card.id}'),
        tooltip: '更多操作 ${card.name}',
        style: IconButton.styleFrom(
            backgroundColor: const Color(0x9E121216),
            foregroundColor: Colors.white,
            fixedSize: const Size.square(30),
            minimumSize: Size.zero,
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        onPressed: () => showPlaylistActionSheet(context, playlist: card),
        icon: const Icon(Icons.more_horiz, size: 16),
      );
}

class _BiliConnect extends StatelessWidget {
  const _BiliConnect({required this.empty, required this.onTap});
  final bool empty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    const blue = Color(0xFF38A9F0);
    final button = TextButton(
      key: ValueKey(empty ? 'library-bili-connect' : 'library-bili-guide'),
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: Size(0, empty ? 34 : 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.symmetric(horizontal: empty ? 16 : 12),
        backgroundColor: empty ? c.accent : c.accentSoft,
        foregroundColor: empty ? Colors.white : c.accent,
        textStyle:
            TextStyle(fontSize: empty ? 12 : 11, fontWeight: FontWeight.w500),
      ).copyWith(
        overlayColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.focused) ||
                    states.contains(WidgetState.pressed)
                ? (empty ? Colors.white : c.accent).withValues(alpha: 0.12)
                : Colors.transparent),
      ),
      child: const Text('去连接', semanticsLabel: '去连接 B 站'),
    );
    return Container(
      padding: empty
          ? const EdgeInsets.symmetric(horizontal: 20, vertical: 32)
          : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(empty ? ZtRadii.lg : ZtRadii.md),
        border:
            Border.all(color: empty ? blue.withValues(alpha: 0.32) : c.divider),
        gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.alphaBlend(c.text.withValues(alpha: 0.02), c.surface),
              c.surface
            ]),
      ),
      child: empty
          ? Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: blue.withValues(alpha: 0.12),
                  border: Border.all(color: blue.withValues(alpha: 0.3)),
                ),
                child: const Text('B',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF7DD3FC))),
              ),
              Text('尚未连接 B 站账号',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: c.text)),
              Text('连接后可直接导入 B 站收藏夹与多 P 音频，与网易云曲库混排播放',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12, height: 1.55, color: c.textSecondary)),
              button,
            ])
          : Row(spacing: 10, children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: blue,
                  boxShadow: [
                    BoxShadow(
                        color: blue.withValues(alpha: 0.18), spreadRadius: 3)
                  ],
                ),
              ),
              Expanded(
                  child: Text('连接 B 站账号，即可同步收藏夹与多 P 音频歌单',
                      style: TextStyle(fontSize: 12, color: c.textSecondary))),
              button,
            ]),
    );
  }
}

/// 桌面手牌：两侧选中、中央打开，方向键与横拖只改变焦点，不接管页面纵滚。
class _DesktopHand extends StatefulWidget {
  const _DesktopHand(
      {required this.cards,
      required this.index,
      required this.onSelect,
      required this.onPlay,
      required this.onOpen});
  final List<ZtPlaylist> cards;
  final int index;
  final ValueChanged<int> onSelect;
  final ValueChanged<ZtPlaylist> onPlay;
  final ValueChanged<ZtPlaylist> onOpen;

  @override
  State<_DesktopHand> createState() => _DesktopHandState();
}

class _DesktopHandState extends State<_DesktopHand> {
  double _drag = 0;

  void _step(int delta) =>
      widget.onSelect((widget.index + delta).clamp(0, widget.cards.length - 1));

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final cards = widget.cards;
    final index = widget.index;
    final current = cards[index];
    final duration = ZtMotion.effective(context, ZtMotion.release);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
      },
      child: Column(spacing: 10, children: [
        GestureDetector(
          onHorizontalDragStart: (_) => _drag = 0,
          onHorizontalDragUpdate: (e) => _drag += e.delta.dx,
          onHorizontalDragEnd: (e) {
            if (_drag.abs() >= 24) _step(_drag < 0 ? 1 : -1);
          },
          child: AnimatedContainer(
            key: const ValueKey('library-hand-stage'),
            duration: duration,
            height: 340,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ZtRadii.xl),
              border: Border.all(color: c.divider),
              gradient: RadialGradient(radius: 1.4, colors: [
                Color.alphaBlend(
                    current.coverColors.first.withValues(alpha: 0.35),
                    c.elevated),
                c.layer
              ]),
            ),
            child: LayoutBuilder(builder: (context, constraints) {
              final size = (constraints.maxWidth * 0.42).clamp(128.0, 224.0);
              final step =
                  ((constraints.maxWidth - size) / 5).clamp(30.0, 110.0);
              return Stack(alignment: Alignment.center, children: [
                for (final d in const [-3, 3, -2, 2, -1, 1, 0])
                  if (index + d >= 0 && index + d < cards.length)
                    AnimatedPositioned(
                      key: ValueKey(cards[index + d].id),
                      duration: duration,
                      curve: ZtMotion.outExpo,
                      left: (constraints.maxWidth - size) / 2 + d * step,
                      top: (constraints.maxHeight - size) / 2 + d.abs() * 10,
                      width: size,
                      height: size,
                      child: AnimatedRotation(
                        turns: d * 0.022,
                        duration: duration,
                        curve: ZtMotion.outExpo,
                        child: _HandCard(
                            card: cards[index + d],
                            selected: d == 0,
                            onTap: () => d == 0
                                ? widget.onOpen(current)
                                : widget.onSelect(index + d)),
                      ),
                    ),
              ]);
            }),
          ),
        ),
        Text(current.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 20,
                height: 1.3,
                fontWeight: FontWeight.w700,
                color: c.text)),
        Text('网易云 · ${current.trackCount} 首',
            style: TextStyle(fontSize: 13, color: c.textSecondary)),
        LibraryPlaylistActions(
          playKey: const ValueKey('library-hand-play'),
          openKey: const ValueKey('library-hand-open'),
          onPlay: current.tracks.isEmpty ? null : () => widget.onPlay(current),
          onOpen: () => widget.onOpen(current),
        ),
        Wrap(children: [
          for (var i = 0; i < cards.length; i++)
            Semantics(
                selected: i == index,
                child: ZtPressable(
                  key: ValueKey('library-hand-dot-$i'),
                  semanticLabel: '选择${cards[i].name}',
                  onTap: () => widget.onSelect(i),
                  child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: AnimatedContainer(
                          duration: duration,
                          width: i == index ? 22 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                              color: i == index ? c.text : c.textDisabled,
                              borderRadius: BorderRadius.circular(999)))),
                )),
        ]),
      ]),
    );
  }
}

class _HandCard extends StatefulWidget {
  const _HandCard(
      {required this.card, required this.selected, required this.onTap});
  final ZtPlaylist card;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_HandCard> createState() => _HandCardState();
}

class _HandCardState extends State<_HandCard> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final radius = BorderRadius.circular(ZtRadii.lg);
    final showMore = widget.selected && (_hover || _focus);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (value) => setState(() => _focus = value),
        child: Container(
          decoration: BoxDecoration(borderRadius: radius, boxShadow: const [
            BoxShadow(
                color: Color(0x61000000), blurRadius: 22, offset: Offset(0, 10))
          ]),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(fit: StackFit.expand, children: [
              ExcludeSemantics(
                  child: CoverArt(
                      colors: card.coverColors,
                      label: card.coverLabel,
                      size: 160,
                      radius: ZtRadii.lg)),
              TextButton(
                key: ValueKey('fan-cover-${card.id}'),
                onPressed: widget.onTap,
                style: TextButton.styleFrom(
                  shape: RoundedRectangleBorder(borderRadius: radius),
                  backgroundColor:
                      widget.selected ? Colors.transparent : Colors.black26,
                  foregroundColor: Colors.white,
                ).copyWith(
                  overlayColor: WidgetStateProperty.resolveWith((states) =>
                      widget.selected &&
                              (states.contains(WidgetState.focused) ||
                                  states.contains(WidgetState.pressed))
                          ? Colors.white.withValues(alpha: 0.1)
                          : Colors.transparent),
                ),
                child: Semantics(
                    label: '${widget.selected ? '打开' : '选择'}歌单 ${card.name}',
                    child: const SizedBox.expand()),
              ),
              if (showMore)
                Positioned(top: 8, right: 8, child: _MoreButton(card: card)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 手持端沿用原有的静态扇形封面与点击行为。
class LibraryFanDeck extends StatelessWidget {
  const LibraryFanDeck(
      {super.key, required this.playlists, required this.onOpen});

  final List<ZtPlaylist> playlists;
  final ValueChanged<ZtPlaylist> onOpen;

  @override
  Widget build(BuildContext context) {
    // 左右依次散开，中间那张画在最上层。
    const order = [0, 1, 3, 4, 2];
    return SizedBox(
      height: 156,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (final i in order)
            if (i < playlists.length)
              Transform.translate(
                offset: Offset((i - 2) * 46.0, (i - 2).abs() * 3.0),
                child: Transform.rotate(
                  angle: (i - 2) * 0.10,
                  child: ZtPressable(
                    key: ValueKey('fan-cover-${playlists[i].id}'),
                    borderRadius: BorderRadius.circular(ZtRadii.lg),
                    semanticLabel: playlists[i].name,
                    onTap: () => onOpen(playlists[i]),
                    pressedScale: 0.96,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(ZtRadii.lg),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.28),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: CoverArt(
                        colors: playlists[i].coverColors,
                        label: playlists[i].coverLabel,
                        size: 112,
                        radius: ZtRadii.lg,
                      ),
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
