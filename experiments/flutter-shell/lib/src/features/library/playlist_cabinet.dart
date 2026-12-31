import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 唱片柜视图，对照原版 `src/lib/components/library/PlaylistCabinet.svelte`：
/// 头部（标题 + 数量 + 分组筛选 + 视图切换 + 新建）与两种牌面
/// （grid = `.cab-grid` 封面网格，browse = `PlaylistHand` 手牌，这里沿用扇形封面）。
class LibraryPlaylistCabinet extends StatefulWidget {
  const LibraryPlaylistCabinet({
    super.key,
    required this.cards,
    required this.deck,
    required this.groupFilter,
    required this.onGroupFilter,
    required this.onOpen,
    required this.onCreate,
    required this.onConnectBili,
    required this.biliConnected,
  });

  final List<ZtPlaylist> cards;

  /// browse 模式的手牌（原版 PC 默认 grid，手持端默认 browse）。
  final List<ZtPlaylist> deck;
  final String groupFilter;
  final ValueChanged<String> onGroupFilter;
  final ValueChanged<ZtPlaylist> onOpen;
  final VoidCallback onCreate;
  final VoidCallback onConnectBili;
  final bool biliConnected;

  @override
  State<LibraryPlaylistCabinet> createState() => _LibraryPlaylistCabinetState();
}

class _LibraryPlaylistCabinetState extends State<LibraryPlaylistCabinet> {
  bool _grid = true;

  bool get _showBili => widget.groupFilter == 'bili';

  List<ZtPlaylist> get _visible => _showBili ? const <ZtPlaylist>[] : widget.cards;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final cards = _visible;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // .cab-head：flex-wrap，工具键靠右
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Wrap(
                spacing: 14,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    _showBili ? 'B 站收藏夹' : '私人歌单',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: c.text),
                  ),
                  if (cards.isNotEmpty) _CountPill(count: cards.length),
                  _GroupFilters(
                    value: widget.groupFilter,
                    onChanged: widget.onGroupFilter,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            _PillShell(
              child: Row(
                children: [
                  _ModeButton(
                    key: const ValueKey('library-mode-browse'),
                    icon: Icons.view_stream,
                    label: '唱片架手牌',
                    active: !_grid,
                    onTap: () => setState(() => _grid = false),
                  ),
                  _ModeButton(
                    key: const ValueKey('library-mode-grid'),
                    icon: Icons.grid_view,
                    label: '网格',
                    active: _grid,
                    onTap: () => setState(() => _grid = true),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            // .cab-create
            ZtPressable(
              key: const ValueKey('library-create-playlist'),
              pressedScale: 0.94,
              semanticLabel: _showBili ? '新建收藏夹' : '新建歌单',
              onTap: widget.onCreate,
              child: Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.accent,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.16),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(Icons.add_rounded, size: 17, color: Colors.white),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_showBili && !widget.biliConnected)
          _BiliEmpty(onConnect: widget.onConnectBili)
        else if (cards.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text('还没有歌单', style: TextStyle(fontSize: 13, color: c.textSecondary)),
          )
        else if (_grid)
          _CabinetGrid(cards: cards, onOpen: widget.onOpen)
        else
          LibraryFanDeck(playlists: widget.deck, onOpen: widget.onOpen),
      ],
    );
  }
}

/// `.cab-title small`：两位数字的数量胶囊。
class _CountPill extends StatelessWidget {
  const _CountPill({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 26),
      height: 22,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: c.divider),
        borderRadius: BorderRadius.circular(999),
        color: c.surface,
      ),
      child: Text(
        count.toString().padLeft(2, '0'),
        style: TextStyle(fontSize: 12, color: c.textTertiary),
      ),
    );
  }
}

/// 通用胶囊外壳（`.library-groups` / `.cab-modes` 共用同一套描边与底色）。
class _PillShell extends StatelessWidget {
  const _PillShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        border: Border.all(color: c.divider),
        borderRadius: BorderRadius.circular(999),
        color: c.surface,
      ),
      child: child,
    );
  }
}

class _GroupFilters extends StatelessWidget {
  const _GroupFilters({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  static const List<(String, String)> _groups = [
    ('all', '全部'),
    ('netease', '网易云歌单'),
    ('bili', 'B站歌单'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return _PillShell(
      child: Row(
        children: [
          for (final (id, label) in _groups)
            ZtPressable(
              key: ValueKey('library-group-$id'),
              borderRadius: BorderRadius.circular(999),
              pressedScale: 0.97,
              semanticLabel: label,
              onTap: () => onChanged(id),
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  color: value == id ? c.elevated : Colors.transparent,
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: value == id ? FontWeight.w500 : FontWeight.w400,
                    color: value == id ? c.text : c.textSecondary,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      borderRadius: BorderRadius.circular(999),
      pressedScale: 0.94,
      semanticLabel: label,
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: active ? c.elevated : Colors.transparent,
        ),
        child: Icon(icon, size: 16, color: active ? c.text : c.textTertiary),
      ),
    );
  }
}

class _CabinetGrid extends StatelessWidget {
  const _CabinetGrid({required this.cards, required this.onOpen});

  final List<ZtPlaylist> cards;
  final ValueChanged<ZtPlaylist> onOpen;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // 原版 measureGrid：min 176 / gap 14，最少 2 列、最多 4 列。
        var cols = ((width + 14) / 190).floor();
        if (cols < 2) cols = 2;
        if (cols > 4) cols = 4;
        final cell = (width - 14 * (cols - 1)) / cols;

        return Wrap(
          spacing: 14,
          runSpacing: 16,
          children: [
            for (final card in cards)
              SizedBox(width: cell, child: _CabinetCard(playlist: card, onTap: () => onOpen(card))),
          ],
        );
      },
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
  /// 对照 `components/library/PlaylistCabinet.svelte:275-276`：
  /// `.cab-open` 阴影 `0 0 0 1px rgb(0 0 0/.16), 0 4px 12px rgb(0 0 0/.16)`，
  /// `.cab-sleeve:hover .cab-open` 提到 `0 0 0 1px rgb(0 0 0/.18),
  /// 0 14px 28px rgb(0 0 0/.22)`，`transition: box-shadow .32s cubic-bezier(.22,1,.36,1)`。
  static const Duration _hoverDuration = Duration(milliseconds: 320);
  static const Curve _hoverCurve = Cubic(0.22, 1, 0.36, 1);

  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ZtPlaylist playlist = widget.playlist;
    final bool reduced = ZtMotion.reduced(context);
    final bool hovered = _hovered && !reduced;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: ZtPressable(
        key: ValueKey('cabinet-card-${playlist.id}'),
        borderRadius: BorderRadius.circular(ZtRadii.md),
        pressedScale: 0.98,
        semanticLabel: '打开歌单 ${playlist.name}',
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : _hoverDuration,
          curve: _hoverCurve,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ZtRadii.md),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Color(hovered ? 0x2E000000 : 0x29000000),
                spreadRadius: 1,
              ),
              BoxShadow(
                color: Color(hovered ? 0x38000000 : 0x29000000),
                blurRadius: hovered ? 28 : 12,
                offset: Offset(0, hovered ? 14 : 4),
              ),
            ],
          ),
          child: AspectRatio(
            aspectRatio: 1,
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(ZtRadii.md),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: playlist.coverColors,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        playlist.coverLabel,
                        style: const TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.w800,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ),
                ),
                // .cab-meta：封面下沿压暗渐变上叠歌单名与曲目数
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(ZtRadii.md),
                    ),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 30, 46, 11),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0.0, 0.46, 1.0],
                          colors: [
                            Colors.black.withValues(alpha: 0.0),
                            Colors.black.withValues(alpha: 0.52),
                            Colors.black.withValues(alpha: 0.86),
                          ],
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            playlist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              height: 1.35,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            '${playlist.trackCount} 首',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white.withValues(alpha: 0.82),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// `.library-bili-empty`：B 站未连接时的占位牌面。
class _BiliEmpty extends StatelessWidget {
  const _BiliEmpty({required this.onConnect});

  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    const blue = Color(0xFF38A9F0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: Color.alphaBlend(blue.withValues(alpha: 0.32), c.divider)),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.alphaBlend(c.text.withValues(alpha: 0.02), c.surface),
            c.surface,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: blue.withValues(alpha: 0.3)),
              color: blue.withValues(alpha: 0.12),
            ),
            child: const Text(
              'B',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF7DD3FC)),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '尚未连接 B 站账号',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.text),
          ),
          const SizedBox(height: 8),
          Text(
            '连接后可直接导入 B 站收藏夹与多 P 音频，与网易云曲库混排播放',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, height: 1.55, color: c.textSecondary),
          ),
          const SizedBox(height: 12),
          ZtPressable(
            key: const ValueKey('library-bili-connect'),
            borderRadius: BorderRadius.circular(999),
            pressedScale: 0.95,
            semanticLabel: '去连接 B 站',
            onTap: onConnect,
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: c.accent,
              ),
              child: const Text(
                '去连接',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 扇形手牌：原版 `PlaylistHand` 的近似，也是手持端「私人歌单」的现有形态。
class LibraryFanDeck extends StatelessWidget {
  const LibraryFanDeck({super.key, required this.playlists, required this.onOpen});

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
