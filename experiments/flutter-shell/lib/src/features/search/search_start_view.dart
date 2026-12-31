import 'package:flutter/material.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 探索音乐分类，文案与低饱和配色照抄原仓库
/// `components/search/SearchStartView.svelte` 的 `DISCOVER` 常量。
class ZtExploreTile {
  const ZtExploreTile({
    required this.label,
    required this.hint,
    required this.query,
    required this.tone,
  });

  final String label;
  final String hint;
  final String query;
  final Color tone;
}

const ztSearchExploreTiles = <ZtExploreTile>[
  ZtExploreTile(
      label: 'ACG', hint: '游戏与动漫', query: 'ACG', tone: Color(0xFF7A6DA8)),
  ZtExploreTile(
      label: '纯音乐', hint: '专注与放松', query: '纯音乐', tone: Color(0xFF4F7D86)),
  ZtExploreTile(
      label: 'Live', hint: '现场演出', query: 'Live', tone: Color(0xFF9A7350)),
  ZtExploreTile(
      label: '同人音乐',
      hint: '创作者作品',
      query: '同人音乐',
      tone: Color(0xFF6F6AA0)),
  ZtExploreTile(
      label: '翻唱', hint: '不同的声音', query: '翻唱', tone: Color(0xFF5B7D5F)),
  ZtExploreTile(
      label: '游戏 OST',
      hint: '游戏原声',
      query: '游戏原声',
      tone: Color(0xFF56688F)),
];

const _trackTide = ZtTrack(
  id: 'demo-hot-tide',
  title: '潮汐信号',
  artist: '白屿',
  album: '潮汐',
  duration: '3:12',
  coverColors: <Color>[Color(0xFF6E8FBF), Color(0xFF1F2C44)],
  coverLabel: '潮',
);

const _trackStarfall = ZtTrack(
  id: 'demo-hot-starfall',
  title: '星落',
  artist: '小满',
  album: '星落',
  duration: '2:58',
  coverColors: <Color>[Color(0xFFC58A4A), Color(0xFF3B2611)],
  coverLabel: '星',
);

/// 演示热榜：原版取网易云热歌榜（`HOT_CHART_ID = 3778678`），
/// 本次不接网络，先用演示曲池凑满 10 首，保持测试可控。
final List<ZtTrack> ztSearchHotDemo = <ZtTrack>[
  ...ztTracks,
  _trackTide,
  _trackStarfall,
];

const _defaultHistory = <String>['夜航', '风的形状', '霓虹海', 'Kira', '雨停以后'];

bool _sameWords(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// 空查询时的搜索起始页，对照 `SearchStartView.svelte` 的四段结构：
/// 最近搜索（chip 可单条删除、可清空）→ 歌曲热榜（两列 1~10）→
/// 探索音乐（低饱和双列卡）→ 从链接导入音乐。
class SearchStartView extends StatefulWidget {
  const SearchStartView({
    super.key,
    required this.onQuery,
    this.onPlayHot,
    this.onImportTap,
    this.history = _defaultHistory,
    this.hotSongs = const <ZtTrack>[],
  });

  /// 点历史词 / 分类卡时回填搜索词并发起搜索。
  final ValueChanged<String> onQuery;

  /// 点热榜行：原版是整榜进队列，这里交给页面决定（未提供则退化为按歌名搜索）。
  final ValueChanged<ZtTrack>? onPlayHot;

  /// 「从链接导入音乐」：原版是把焦点交回输入框。
  final VoidCallback? onImportTap;
  final List<String> history;
  final List<ZtTrack> hotSongs;

  @override
  State<SearchStartView> createState() => _SearchStartViewState();
}

class _SearchStartViewState extends State<SearchStartView> {
  static const int _maxHistory = 10;
  late List<String> _history;

  @override
  void initState() {
    super.initState();
    _history = List<String>.of(widget.history);
  }

  @override
  void didUpdateWidget(SearchStartView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameWords(oldWidget.history, widget.history)) {
      _history = List<String>.of(widget.history);
    }
  }

  void _select(String term) {
    setState(() {
      _history.remove(term);
      _history.insert(0, term);
      if (_history.length > _maxHistory) {
        _history.removeRange(_maxHistory, _history.length);
      }
    });
    widget.onQuery(term);
  }

  void _playHot(ZtTrack track) {
    final handler = widget.onPlayHot;
    if (handler != null) {
      handler(track);
    } else {
      widget.onQuery(track.title);
    }
  }

  Widget _blockHead(
    ZtColors c,
    String title, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
          ),
          if (onAction != null)
            ZtPressable(
              onTap: onAction,
              semanticLabel: actionLabel,
              pressedScale: 0.94,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                child: Text(
                  actionLabel ?? '',
                  style: TextStyle(fontSize: 12, color: c.textTertiary),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _historyChip(ZtColors c, String term) {
    return Container(
      decoration: BoxDecoration(
        color: c.hover,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ZtPressable(
            onTap: () => _select(term),
            semanticLabel: term,
            pressedScale: 0.96,
            child: SizedBox(
              height: 34,
              child: Padding(
                padding: const EdgeInsets.only(left: 12, right: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.schedule, size: 14, color: c.textTertiary),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        term,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: c.text),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          ZtPressable(
            onTap: () => setState(() => _history.remove(term)),
            semanticLabel: '删除搜索记录 $term',
            pressedScale: 0.86,
            child: SizedBox(
              width: 28,
              height: 34,
              child: Center(
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.hover,
                  ),
                  child: Icon(
                    Icons.close_rounded,
                    size: 13,
                    color: c.textTertiary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _heatRow(ZtColors c, ZtTrack track, int rank) {
    return ZtPressable(
      onTap: () => _playHot(track),
      semanticLabel: '${track.title}，${track.artist}',
      pressedScale: 0.99,
      hoverColor: c.hover,
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            SizedBox(
              width: 15,
              child: Text(
                '$rank',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 11,
                  color: c.textTertiary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: c.text,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 原版 `grid-auto-flow: column` 排两列：1~5 在左列、6~10 在右列。
  Widget _heatGrid(ZtColors c, List<ZtTrack> items, double width) {
    final cols = width >= 520 ? 2 : 1;
    final rows = (items.length / cols).ceil();
    final children = <Widget>[];
    for (var r = 0; r < rows; r++) {
      final cells = <Widget>[];
      for (var col = 0; col < cols; col++) {
        if (col > 0) cells.add(const SizedBox(width: 16));
        final index = col * rows + r;
        cells.add(
          Expanded(
            child: index < items.length
                ? _heatRow(c, items[index], index + 1)
                : const SizedBox(height: 24),
          ),
        );
      }
      children.add(
        Padding(
          padding: EdgeInsets.only(bottom: r == rows - 1 ? 0.0 : 2.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: cells,
          ),
        ),
      );
    }
    return Column(children: children);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final hot = widget.hotSongs.isEmpty ? ztSearchHotDemo : widget.hotSongs;
    final top = hot.take(10).toList();
    final history = _history;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (history.isNotEmpty) ...[
          _blockHead(
            c,
            '最近搜索',
            actionLabel: '清空',
            onAction: () => setState(() => _history.clear()),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final term in history) _historyChip(c, term),
            ],
          ),
          const SizedBox(height: 20),
        ],
        _blockHead(
          c,
          '歌曲热榜',
          actionLabel: '播放全部',
          onAction: top.isEmpty ? null : () => _playHot(top.first),
        ),
        LayoutBuilder(
          builder: (context, constraints) =>
              _heatGrid(c, top, constraints.maxWidth),
        ),
        const SizedBox(height: 22),
        _blockHead(c, '探索音乐'),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 1120 ? 3 : 2;
            const gap = 10.0;
            final tileWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final item in ztSearchExploreTiles)
                  SizedBox(
                    width: tileWidth,
                    height: 72,
                    child: _ExploreTileButton(
                      item: item,
                      onTap: () => widget.onQuery(item.query),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 4),
        SizedBox(height: 1, child: ColoredBox(color: c.divider)),
        ZtPressable(
          onTap: widget.onImportTap,
          semanticLabel: '从链接导入音乐',
          pressedScale: 0.995,
          hoverColor: c.hover,
          child: SizedBox(
            height: 62,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.surface,
                    ),
                    child: Icon(Icons.link, size: 18, color: c.textSecondary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '从链接导入音乐',
                          style: TextStyle(fontSize: 14, color: c.text),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '支持网易云音乐链接与 Bilibili 视频链接',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.textTertiary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 低饱和分类卡：悬停时底色从 26% 提到 38%，对照 `.sr-discover__tile:hover`。
class _ExploreTileButton extends StatefulWidget {
  const _ExploreTileButton({required this.item, required this.onTap});

  final ZtExploreTile item;
  final VoidCallback onTap;

  @override
  State<_ExploreTileButton> createState() => _ExploreTileButtonState();
}

class _ExploreTileButtonState extends State<_ExploreTileButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    final item = widget.item;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: ZtPressable(
        onTap: widget.onTap,
        semanticLabel: '${item.label} ${item.hint}',
        pressedScale: 0.985,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        child: AnimatedContainer(
          duration: duration,
          curve: ZtMotion.standard,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ZtRadii.md),
            color: Color.lerp(c.surface, item.tone, _hovered ? 0.38 : 0.26)!,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.hint,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: c.text.withValues(alpha: 0.62)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
