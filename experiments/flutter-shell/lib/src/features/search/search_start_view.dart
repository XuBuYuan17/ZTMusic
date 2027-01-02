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

/// 演示热榜：核可用时由热歌榜歌单（`kHotChartPlaylistId`，见
/// `state/search_providers.dart`）的真实曲目替换；
/// 核不可用或加载失败时回退这份演示曲池（凑满 10 首，保持测试可控）。
final List<ZtTrack> ztSearchHotDemo = <ZtTrack>[
  ...ztTracks,
  _trackTide,
  _trackStarfall,
];

/// 热榜行的统一渲染单元：演示曲目与热歌榜曲目都折算成它。
class _HotEntry {
  const _HotEntry({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
}

/// 空查询时的搜索起始页，对照 `SearchStartView.svelte` 的四段结构：
/// 最近搜索（chip 可单条删除、可清空）→ 歌曲热榜（两列 1~10）→
/// 探索音乐（低饱和双列卡）→ 从链接导入音乐。
///
/// 历史与热榜都是受控数据：[history] 来自 `searchHistoryProvider`
/// （持久层见 `state/search_providers.dart`），增删清空通过回调交回页面；
/// [hotChartTracks] 为热歌榜歌单的真实曲目（核可用且加载成功时），null / 空
/// 则回退 [ztSearchHotDemo] 演示榜单。核不可用时渲染与接核前完全一致。
class SearchStartView extends StatelessWidget {
  const SearchStartView({
    super.key,
    required this.onQuery,
    required this.history,
    this.onRemoveHistory,
    this.onClearHistory,
    this.onPlayHot,
    this.onPlayHotChart,
    this.onImportTap,
    this.hotChartTracks,
    this.hotLoading = false,
    this.hotNotice,
  });

  /// 点历史词 / 分类卡 / 演示热榜行时回填搜索词并发起搜索。
  final ValueChanged<String> onQuery;

  /// 删除单条历史 / 清空历史（页面接 provider；未提供时按钮点击为 no-op）。
  final ValueChanged<String>? onRemoveHistory;
  final VoidCallback? onClearHistory;

  /// 点演示热榜行：核不可用时没有真实队列可放，交给页面决定
  /// （未提供则退化为按歌名搜索）。
  final ValueChanged<ZtTrack>? onPlayHot;

  /// 点热歌榜第 [index] 行：原版 `playHot(index)` 把整榜进队列并从这首开始。
  final ValueChanged<int>? onPlayHotChart;

  /// 「从链接导入音乐」：页面决定行为——核可用时弹链接导入对话框
  /// （见 `link_import.dart`），不可用时保持原版把焦点交回输入框。
  final VoidCallback? onImportTap;
  final List<String> history;

  /// 热歌榜歌单曲目（`playlistDetail(kHotChartPlaylistId)` 的结果，控制器已截断）；
  /// 空则回退演示榜单。
  final List<ZtTrack>? hotChartTracks;

  /// 核可用且热榜请求在途：热榜区显示「正在加载热歌榜…」（对照 SearchStartView.svelte）。
  final bool hotLoading;

  /// 热榜加载失败时的小字提示（此时回退演示榜单）；null 不显示。
  final String? hotNotice;

  void _playHot(ZtTrack track) {
    final handler = onPlayHot;
    if (handler != null) {
      handler(track);
    } else {
      onQuery(track.title);
    }
  }

  /// 热榜区展示上限：原版两列各 5 行（`slice(0, 10)`），控制器侧已截一次，
  /// 这里再兜一层，避免调用方塞进长列表破坏两列版式。
  static const int _hotRowLimit = 10;

  /// 热歌榜行：整榜进队列并从点这首开始（原版 `playHot(index)`）；
  /// 演示行按原逻辑播放演示曲。
  List<_HotEntry> _hotEntries() {
    final List<ZtTrack>? tracks = hotChartTracks;
    if (tracks != null && tracks.isNotEmpty) {
      return <_HotEntry>[
        for (var i = 0; i < tracks.length && i < _hotRowLimit; i++)
          _HotEntry(
            title: tracks[i].title,
            subtitle: tracks[i].artist,
            onTap: () {
              final handler = onPlayHotChart;
              if (handler != null) {
                handler(i);
              } else {
                onQuery(tracks[i].title);
              }
            },
          ),
      ];
    }
    return <_HotEntry>[
      for (final ZtTrack track in ztSearchHotDemo)
        _HotEntry(
          title: track.title,
          subtitle: track.artist,
          onTap: () => _playHot(track),
        ),
    ];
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
            onTap: () => onQuery(term),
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
            onTap: () => onRemoveHistory?.call(term),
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

  Widget _heatRow(ZtColors c, _HotEntry entry, int rank) {
    final String semantic = entry.subtitle.isEmpty
        ? entry.title
        : '${entry.title}，${entry.subtitle}';
    return ZtPressable(
      onTap: entry.onTap,
      semanticLabel: semantic,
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
                entry.title,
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
                entry.subtitle,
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
  Widget _heatGrid(ZtColors c, List<_HotEntry> items, double width) {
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
    final entries = _hotEntries();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (history.isNotEmpty) ...[
          _blockHead(
            c,
            '最近搜索',
            actionLabel: '清空',
            onAction: onClearHistory == null ? null : () => onClearHistory!(),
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
        if (hotLoading) ...[
          _blockHead(c, '歌曲热榜'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Text(
              '正在加载热歌榜…',
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ),
        ] else ...[
          _blockHead(
            c,
            '歌曲热榜',
            actionLabel: '播放全部',
            onAction: entries.isEmpty ? null : () => entries.first.onTap(),
          ),
          LayoutBuilder(
            builder: (context, constraints) =>
                _heatGrid(c, entries, constraints.maxWidth),
          ),
          if (hotNotice != null)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 6),
              child: Text(
                hotNotice!,
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
        ],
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
                      onTap: () => onQuery(item.query),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 4),
        SizedBox(height: 1, child: ColoredBox(color: c.divider)),
        ZtPressable(
          onTap: onImportTap,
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
