import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/netease_mapper.dart' show ZtAlbum;
import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/hover_builder.dart';
import '../../widgets/pressable.dart';
import '../../widgets/section_header.dart';
import '../social/preview_card.dart';
import 'editorial_cards.dart' show ztDiscoverTitleSize;

// ---------------------------------------------------------------------------
// 演示数据（UI 先行阶段；接入真实数据时由调用方替换）
// ---------------------------------------------------------------------------

const _trackNight = ZtTrack(
  id: 'demo-explore-night',
  title: '夜航',
  artist: '林间信',
  album: '夜航',
  duration: '4:00',
  coverColors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
  coverLabel: '夜',
);

const _trackWind = ZtTrack(
  id: 'demo-explore-wind',
  title: '风的形状',
  artist: '岑野',
  album: '风的形状',
  duration: '3:42',
  coverColors: [Color(0xFF3AA6A0), Color(0xFF143D4A)],
  coverLabel: '风',
);

const _trackNeon = ZtTrack(
  id: 'demo-explore-neon',
  title: '霓虹海',
  artist: 'Kira',
  album: '霓虹海',
  duration: '4:18',
  coverColors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '霓',
);

const _trackSignal = ZtTrack(
  id: 'demo-explore-signal',
  title: '旧日信号',
  artist: '阿沼',
  album: '旧日信号',
  duration: '3:27',
  coverColors: [Color(0xFFD98A3D), Color(0xFF3F2A14)],
  coverLabel: '旧',
);

const _trackLetter = ZtTrack(
  id: 'demo-explore-letter',
  title: '雾中来信',
  artist: '白屿',
  album: '雾中来信',
  duration: '4:52',
  coverColors: [Color(0xFF6E8FBF), Color(0xFF1F2C44)],
  coverLabel: '雾',
);

const _trackRain = ZtTrack(
  id: 'demo-explore-rain',
  title: '雨停以后',
  artist: '慢行道',
  album: '雨停以后',
  duration: '3:56',
  coverColors: [Color(0xFF5C7D76), Color(0xFF1B2B2A)],
  coverLabel: '雨',
);

const _trackPlatform = ZtTrack(
  id: 'demo-explore-platform',
  title: '午夜的站台',
  artist: '晚风电台',
  album: '站台',
  duration: '5:04',
  coverColors: [Color(0xFF8A5CC7), Color(0xFF241436)],
  coverLabel: '午',
);

const _trackStars = ZtTrack(
  id: 'demo-explore-stars',
  title: '星星落进咖啡里',
  artist: '小满',
  album: '星星',
  duration: '3:33',
  coverColors: [Color(0xFFC58A4A), Color(0xFF3B2611)],
  coverLabel: '星',
);

const ztDemoRecommendedPlaylists = <ZtPlaylist>[
  ZtPlaylist(
    id: 'demo-playlist-night',
    name: '深夜电台',
    subtitle: '为你留的一盏灯',
    trackCount: 32,
    coverColors: [Color(0xFF6C5CE7), Color(0xFF1B1B4B)],
    coverLabel: '夜',
    tracks: [_trackNight, _trackPlatform, _trackStars],
  ),
  ZtPlaylist(
    id: 'demo-playlist-commute',
    name: '通勤节拍',
    subtitle: '路上的好心情',
    trackCount: 28,
    coverColors: [Color(0xFFFF8A3D), Color(0xFF8C2D19)],
    coverLabel: '通',
    tracks: [_trackNeon, _trackWind, _trackSignal],
  ),
  ZtPlaylist(
    id: 'demo-playlist-rainy',
    name: '雨天窗边',
    subtitle: '安静地听完',
    trackCount: 24,
    coverColors: [Color(0xFF3F7CAC), Color(0xFF16273D)],
    coverLabel: '雨',
    tracks: [_trackRain, _trackLetter, _trackNight],
  ),
  ZtPlaylist(
    id: 'demo-playlist-indie',
    name: '独立发现',
    subtitle: '小众但好听',
    trackCount: 40,
    coverColors: [Color(0xFFD65A8C), Color(0xFF4A1B3C)],
    coverLabel: '独',
    tracks: [_trackSignal, _trackStars, _trackRain],
  ),
  ZtPlaylist(
    id: 'demo-playlist-focus',
    name: '专注时刻',
    subtitle: '不打扰的背景音',
    trackCount: 36,
    coverColors: [Color(0xFF2E9E8F), Color(0xFF103B3B)],
    coverLabel: '专',
    tracks: [_trackWind, _trackLetter, _trackPlatform],
  ),
  ZtPlaylist(
    id: 'demo-playlist-drive',
    name: '公路慢歌',
    subtitle: '把车窗摇下来',
    trackCount: 30,
    coverColors: [Color(0xFFB17B3E), Color(0xFF3F2A16)],
    coverLabel: '公',
    tracks: [_trackPlatform, _trackRain, _trackWind],
  ),
];

const ztDemoRadarPlaylists = <ZtPlaylist>[
  ZtPlaylist(
    id: 'demo-radar-morning',
    name: '晨间雷达',
    subtitle: '清醒一点',
    trackCount: 30,
    coverColors: [Color(0xFF4F8BC9), Color(0xFF163252)],
    coverLabel: '晨',
    tracks: [_trackWind, _trackStars, _trackLetter],
  ),
  ZtPlaylist(
    id: 'demo-radar-night',
    name: '夜行雷达',
    subtitle: '夜色专属频率',
    trackCount: 42,
    coverColors: [Color(0xFF5443B8), Color(0xFF141133)],
    coverLabel: '夜',
    tracks: [_trackNight, _trackNeon, _trackRain],
  ),
  ZtPlaylist(
    id: 'demo-radar-commute',
    name: '通勤雷达',
    subtitle: '地铁上的三分钟',
    trackCount: 26,
    coverColors: [Color(0xFFC47A3C), Color(0xFF432612)],
    coverLabel: '通',
    tracks: [_trackSignal, _trackPlatform, _trackWind],
  ),
  ZtPlaylist(
    id: 'demo-radar-weekend',
    name: '周末雷达',
    subtitle: '不赶时间',
    trackCount: 38,
    coverColors: [Color(0xFF3D9B85), Color(0xFF123B33)],
    coverLabel: '周',
    tracks: [_trackStars, _trackRain, _trackLetter],
  ),
  ZtPlaylist(
    id: 'demo-radar-solo',
    name: '独处雷达',
    subtitle: '一个人的房间',
    trackCount: 34,
    coverColors: [Color(0xFF975A9E), Color(0xFF351A3D)],
    coverLabel: '独',
    tracks: [_trackLetter, _trackNight, _trackStars],
  ),
];

const ztDemoAlbums = <ZtAlbum>[
  ZtAlbum(
    id: 'demo-album-night',
    name: '夜航',
    artist: '林间信',
    coverColors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    coverLabel: '夜',
    tracks: [_trackNight],
  ),
  ZtAlbum(
    id: 'demo-album-wind',
    name: '风的形状',
    artist: '岑野',
    coverColors: [Color(0xFF3AA6A0), Color(0xFF143D4A)],
    coverLabel: '风',
    tracks: [_trackWind],
  ),
  ZtAlbum(
    id: 'demo-album-neon',
    name: '霓虹海',
    artist: 'Kira',
    coverColors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
    coverLabel: '霓',
    tracks: [_trackNeon],
  ),
  ZtAlbum(
    id: 'demo-album-signal',
    name: '旧日信号',
    artist: '阿沼',
    coverColors: [Color(0xFFD98A3D), Color(0xFF3F2A14)],
    coverLabel: '旧',
    tracks: [_trackSignal],
  ),
  ZtAlbum(
    id: 'demo-album-letter',
    name: '雾中来信',
    artist: '白屿',
    coverColors: [Color(0xFF6E8FBF), Color(0xFF1F2C44)],
    coverLabel: '雾',
    tracks: [_trackLetter],
  ),
  ZtAlbum(
    id: 'demo-album-rain',
    name: '雨停以后',
    artist: '慢行道',
    coverColors: [Color(0xFF5C7D76), Color(0xFF1B2B2A)],
    coverLabel: '雨',
    tracks: [_trackRain],
  ),
  ZtAlbum(
    id: 'demo-album-platform',
    name: '午夜的站台',
    artist: '晚风电台',
    coverColors: [Color(0xFF8A5CC7), Color(0xFF241436)],
    coverLabel: '午',
    tracks: [_trackPlatform],
  ),
  ZtAlbum(
    id: 'demo-album-stars',
    name: '星星落进咖啡里',
    artist: '小满',
    coverColors: [Color(0xFFC58A4A), Color(0xFF3B2611)],
    coverLabel: '星',
    tracks: [_trackStars],
  ),
];

/// 榜单摘要（`/toplist` 条目）；只保留 pill 与详情打开所需的字段。
class ZtToplist {
  const ZtToplist({
    required this.id,
    required this.name,
    this.updateFrequency,
  });

  final String id;
  final String name;
  final String? updateFrequency;
}

const ztDemoToplists = <ZtToplist>[
  ZtToplist(id: 'demo-chart-hot', name: '热歌榜', updateFrequency: '每小时更新'),
  ZtToplist(id: 'demo-chart-new', name: '新歌榜', updateFrequency: '每日更新'),
  ZtToplist(id: 'demo-chart-soar', name: '飙升榜', updateFrequency: '每日更新'),
  ZtToplist(id: 'demo-chart-origin', name: '原创榜', updateFrequency: '每周更新'),
  ZtToplist(id: 'demo-chart-electronic', name: '电音榜', updateFrequency: '每周更新'),
  ZtToplist(id: 'demo-chart-rap', name: '说唱榜', updateFrequency: '每周更新'),
  ZtToplist(id: 'demo-chart-us', name: '欧美榜'),
  ZtToplist(id: 'demo-chart-kr', name: '韩语榜'),
];

const _toplistGradients = <List<Color>>[
  [Color(0xFF818CF8), Color(0xFF6366F1)],
  [Color(0xFF34D399), Color(0xFF10B981)],
  [Color(0xFFFB7185), Color(0xFFF43F5E)],
  [Color(0xFF38BDF8), Color(0xFF0284C7)],
  [Color(0xFFA3E635), Color(0xFF65A30D)],
  [Color(0xFFFB923C), Color(0xFFEA580C)],
];

const _toplistGlyphs = <String, String>{
  '飙升榜': '飙',
  '新歌榜': '新',
  '热歌榜': '热',
  '原创榜': '原',
  '电音榜': '电',
  '说唱榜': '说',
  '中文说唱榜': '说',
};

/// 榜单 pill 的圆形图标渐变（按列表下标循环，对齐原版 `GRADIENTS`）。
List<Color> ztToplistGradient(int index) {
  if (_toplistGradients.isEmpty)
    return const <Color>[Color(0xFF818CF8), Color(0xFF6366F1)];
  return _toplistGradients[index % _toplistGradients.length];
}

/// 榜单 pill 的图标字：已知榜单用固定字，否则取榜名单字或序号。
String ztToplistGlyph(String name, [int index = 0]) {
  final String trimmed = name.trim();
  if (_toplistGlyphs.containsKey(trimmed)) return _toplistGlyphs[trimmed]!;
  if (trimmed.isNotEmpty) return String.fromCharCode(trimmed.runes.first);
  return '${index + 1}';
}

class _DiscoverHead extends StatelessWidget {
  const _DiscoverHead({
    required this.title,
    this.isMobile = false,
    this.trailing,
  });

  final String title;
  final bool isMobile;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 32),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: ztDiscoverTitleSize(context, isMobile: isMobile),
                height: 1.3,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 10),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// `.music-discovery .clean-grid-6`：桌面 6 列网格 / 移动定宽横滑（176px）。
class _CleanGrid extends StatelessWidget {
  const _CleanGrid({
    required this.itemCount,
    required this.itemBuilder,
    this.isMobile = false,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index, double width)
      itemBuilder;
  final bool isMobile;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (isMobile) {
          const double width = 176;
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < itemCount; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: 12),
                  itemBuilder(context, i, width),
                ],
              ],
            ),
          );
        }
        const double gap = 18;
        const int cols = 6;
        final double width = ((constraints.maxWidth - gap * (cols - 1)) / cols)
            .clamp(0.0, double.infinity)
            .toDouble();
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            for (var i = 0; i < itemCount; i++)
              SizedBox(
                width: width,
                child: itemBuilder(context, i, width),
              ),
          ],
        );
      },
    );
  }
}

/// `.clean-pl-skeleton` / `.clean-album-skeleton`：4:5 占位封面 + 82% 标题线。
class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AspectRatio(
            aspectRatio: 4 / 5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.hover,
                borderRadius: BorderRadius.circular(ZtRadii.md),
              ),
            ),
          ),
          const SizedBox(height: 9),
          FractionallySizedBox(
            widthFactor: 0.82,
            child: Container(
              height: 10,
              decoration: BoxDecoration(
                color: c.hover,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 推荐歌单（雷达歌单 / 推荐歌单分栏 tab）
// ---------------------------------------------------------------------------

/// 推荐歌单模块的一个分栏；`key` 用来保持当前选中的 tab。
class ZtPlaylistTab {
  const ZtPlaylistTab({
    required this.key,
    required this.title,
    this.playlists = const <ZtPlaylist>[],
  });

  final String key;
  final String title;
  final List<ZtPlaylist> playlists;
}

class RecommendedPlaylistsModule extends ConsumerStatefulWidget {
  const RecommendedPlaylistsModule({
    super.key,
    this.onOpen,
    this.onPlay,
    this.title = '推荐歌单',
    this.playlists = const <ZtPlaylist>[],
    this.tabs = const <ZtPlaylistTab>[],
    this.loading = false,
    this.isMobile = false,
    this.limit = 6,
  });

  final ValueChanged<ZtPlaylist>? onOpen;
  final ValueChanged<ZtPlaylist>? onPlay;

  /// 未传 [tabs] 时推荐分栏的标题。
  final String title;

  /// 未传 [tabs] 时推荐分栏的歌单；为空且已加载完时回退演示数据。
  final List<ZtPlaylist> playlists;

  /// 完整分栏（雷达在前、推荐在后，对齐原版 `playlistTabs`）；传入后不再自动补演示分栏。
  final List<ZtPlaylistTab> tabs;
  final bool loading;
  final bool isMobile;
  final int limit;

  @override
  ConsumerState<RecommendedPlaylistsModule> createState() =>
      _RecommendedPlaylistsModuleState();
}

class _RecommendedPlaylistsModuleState
    extends ConsumerState<RecommendedPlaylistsModule> {
  String _activeKey = '';

  List<ZtPlaylistTab> _resolvedTabs() {
    if (widget.tabs.isNotEmpty) return widget.tabs;
    final bool initialLoading = widget.loading && widget.playlists.isEmpty;
    final List<ZtPlaylist> recommended = widget.playlists.isNotEmpty
        ? widget.playlists
        : (widget.loading ? const <ZtPlaylist>[] : ztDemoRecommendedPlaylists);
    return <ZtPlaylistTab>[
      ZtPlaylistTab(
        key: 'secondary',
        title: '雷达歌单',
        playlists: initialLoading ? const <ZtPlaylist>[] : ztDemoRadarPlaylists,
      ),
      ZtPlaylistTab(
        key: 'primary',
        title: widget.title,
        playlists: recommended,
      ),
    ];
  }

  void _open(ZtPlaylist playlist) {
    final handler = widget.onOpen;
    if (handler != null) {
      handler(playlist);
    } else {
      ref.read(openedPlaylistProvider.notifier).state = playlist;
    }
  }

  Widget _tabsRow(List<ZtPlaylistTab> tabs, ZtPlaylistTab? active) {
    final Widget row = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (var i = 0; i < tabs.length; i++) ...<Widget>[
          if (i > 0) SizedBox(width: widget.isMobile ? 14 : 18),
          _PlaylistTabButton(
            key: ValueKey<String>('playlist-tab-${tabs[i].key}'),
            title: tabs[i].title,
            active: tabs[i].key == active?.key,
            isMobile: widget.isMobile,
            onTap: () => setState(() => _activeKey = tabs[i].key),
          ),
        ],
      ],
    );
    if (!widget.isMobile) return row;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: row,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _resolvedTabs();
    final ZtPlaylistTab? activeTab = tabs.isEmpty
        ? null
        : tabs.firstWhere(
            (tab) => tab.key == _activeKey,
            orElse: () => tabs.first,
          );
    final bool hasPlaylists = tabs.any((tab) => tab.playlists.isNotEmpty);
    if (!widget.loading && !hasPlaylists) return const SizedBox.shrink();

    final List<ZtPlaylist> shown =
        (activeTab?.playlists ?? const <ZtPlaylist>[])
            .take(widget.limit)
            .toList();
    final bool skeleton = widget.loading && shown.isEmpty;
    final int skeletonCount = widget.isMobile ? 4 : widget.limit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Align(
            alignment: Alignment.centerLeft,
            child: tabs.isEmpty
                ? Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: ztDiscoverTitleSize(context,
                          isMobile: widget.isMobile),
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      color: ZtColors.of(context).text,
                    ),
                  )
                : _tabsRow(tabs, activeTab),
          ),
        ),
        const SizedBox(height: 10),
        KeyedSubtree(
          key: ValueKey<String>('playlist-panel-${activeTab?.key ?? 'empty'}'),
          child: skeleton
              ? _CleanGrid(
                  isMobile: widget.isMobile,
                  itemCount: skeletonCount,
                  itemBuilder: (context, index, width) => SizedBox(
                    width: width,
                    child: _CardSkeleton(
                      key: ValueKey<String>('recommend-skeleton-$index'),
                    ),
                  ),
                )
              : _CleanGrid(
                  isMobile: widget.isMobile,
                  itemCount: shown.length,
                  itemBuilder: (context, index, width) {
                    final playlist = shown[index];
                    return PreviewCard(
                      size: width,
                      coverAspectRatio: widget.isMobile ? 4 / 5 : 1,
                      title: playlist.name,
                      subtitle: '',
                      colors: playlist.coverColors,
                      label: playlist.coverLabel,
                      onTap: () => _open(playlist),
                      onPlay: widget.onPlay == null || widget.isMobile
                          ? null
                          : () => widget.onPlay!(playlist),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _PlaylistTabButton extends StatelessWidget {
  const _PlaylistTabButton({
    super.key,
    required this.title,
    required this.active,
    required this.isMobile,
    required this.onTap,
  });

  final String title;
  final bool active;
  final bool isMobile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final reduced = ZtMotion.reduced(context);
    final Duration duration = reduced ? Duration.zero : ZtMotion.base;
    return Semantics(
      button: true,
      selected: active,
      label: title,
      child: ZtPressable(
        onTap: onTap,
        pressedScale: 0.97,
        borderRadius: BorderRadius.circular(ZtRadii.xs),
        child: Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                title,
                style: TextStyle(
                  fontSize: isMobile ? 17.5 : 20,
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                  letterSpacing: -0.4,
                  color: active ? c.text : c.textTertiary,
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: active ? 1.0 : 0.0),
                duration: duration,
                curve: ZtMotion.outExpo,
                builder: (context, t, child) => Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scaleX: 0.35 + 0.65 * t,
                    alignment: Alignment.centerLeft,
                    child: child,
                  ),
                ),
                child: SizedBox(
                  height: 2.5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 本周新发行（新碟）
// ---------------------------------------------------------------------------

class NewAlbumsModule extends StatefulWidget {
  const NewAlbumsModule({
    super.key,
    this.title = '本周新发行',
    this.albums,
    this.loading = false,
    this.isMobile = false,
    this.onOpen,
  });

  final String title;

  /// 真实专辑列表；null 表示预览模式，使用内置演示专辑。
  /// 已传入且加载完仍为空时整块隐藏（对齐原版）。
  final List<ZtAlbum>? albums;
  final bool loading;
  final bool isMobile;
  final ValueChanged<ZtAlbum>? onOpen;

  @override
  State<NewAlbumsModule> createState() => _NewAlbumsModuleState();
}

class _NewAlbumsModuleState extends State<NewAlbumsModule> {
  static const int _pageSize = 6;
  int _page = 0;

  @override
  void didUpdateWidget(covariant NewAlbumsModule oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int pageCount = _pageCountFor(_items().length);
    if (_page >= pageCount) _page = pageCount - 1;
  }

  List<ZtAlbum> _items() => widget.albums ?? ztDemoAlbums;

  int _pageCountFor(int length) {
    if (length <= 0) return 1;
    return (length / _pageSize).ceil();
  }

  void _step(int by, int safePage, int pageCount) {
    final int next = (safePage + by).clamp(0, pageCount - 1);
    if (next != _page) setState(() => _page = next);
  }

  @override
  Widget build(BuildContext context) {
    final List<ZtAlbum> items = _items();
    if (!widget.loading && items.isEmpty) return const SizedBox.shrink();

    final int pageCount = _pageCountFor(items.length);
    final int safePage = _page.clamp(0, pageCount - 1);
    final List<ZtAlbum> visible = widget.isMobile
        ? items
        : items
            .skip(safePage * _pageSize)
            .take(_pageSize)
            .toList(growable: false);
    final bool skeleton = widget.loading && items.isEmpty;
    final int skeletonCount = widget.isMobile ? 4 : _pageSize;

    Widget? pager;
    if (!widget.isMobile && pageCount > 1) {
      pager = _AlbumPager(
        page: safePage + 1,
        pageCount: pageCount,
        onPrevious: safePage > 0 ? () => _step(-1, safePage, pageCount) : null,
        onNext: safePage < pageCount - 1
            ? () => _step(1, safePage, pageCount)
            : null,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _DiscoverHead(
          title: widget.title,
          isMobile: widget.isMobile,
          trailing: pager,
        ),
        const SizedBox(height: 10),
        KeyedSubtree(
          key: ValueKey<String>(
            widget.isMobile ? 'albums-mobile' : 'albums-page-$safePage',
          ),
          child: skeleton
              ? _CleanGrid(
                  isMobile: widget.isMobile,
                  itemCount: skeletonCount,
                  itemBuilder: (context, index, width) => SizedBox(
                    width: width,
                    child: _CardSkeleton(
                      key: ValueKey<String>('album-skeleton-$index'),
                    ),
                  ),
                )
              : _CleanGrid(
                  isMobile: widget.isMobile,
                  itemCount: visible.length,
                  itemBuilder: (context, index, width) {
                    final album = visible[index];
                    return PreviewCard(
                      size: width,
                      coverAspectRatio: widget.isMobile ? 4 / 5 : 1,
                      title: album.name,
                      subtitle: album.artist.isEmpty ? '新专辑' : album.artist,
                      colors: album.coverColors,
                      label: album.coverLabel,
                      onTap: widget.onOpen == null
                          ? null
                          : () => widget.onOpen!(album),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _AlbumPager extends StatelessWidget {
  const _AlbumPager({
    required this.page,
    required this.pageCount,
    required this.onPrevious,
    required this.onNext,
  });

  final int page;
  final int pageCount;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Semantics(
      container: true,
      label: '新专辑翻页',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '$page / $pageCount',
            style: TextStyle(fontSize: 12, color: c.textTertiary),
          ),
          const SizedBox(width: 8),
          _PagerButton(
            key: const ValueKey<String>('album-pager-prev'),
            label: '上一页',
            glyph: '‹',
            onTap: onPrevious,
          ),
          const SizedBox(width: 8),
          _PagerButton(
            key: const ValueKey<String>('album-pager-next'),
            label: '下一页',
            glyph: '›',
            onTap: onNext,
          ),
        ],
      ),
    );
  }
}

class _PagerButton extends StatelessWidget {
  const _PagerButton({
    super.key,
    required this.label,
    required this.glyph,
    required this.onTap,
  });

  final String label;
  final String glyph;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: Opacity(
        opacity: onTap == null ? 0.35 : 1,
        child: ZtPressable(
          onTap: onTap,
          semanticLabel: label,
          pressedScale: 0.92,
          borderRadius: BorderRadius.circular(14),
          child: ZtHoverBuilder(
            builder: (context, hovered, child) {
              final bool active = hovered && onTap != null;
              return AnimatedContainer(
                duration: ZtMotion.effective(context, ZtMotion.fast),
                curve: Curves.ease,
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: active ? c.hover : c.elevated,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.divider),
                ),
                child: Text(
                  glyph,
                  style: TextStyle(
                    fontSize: 18,
                    height: 1,
                    color: active ? c.text : c.textSecondary,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 排行榜（底部轻胶囊行）
// ---------------------------------------------------------------------------

class ToplistsModule extends StatefulWidget {
  const ToplistsModule({
    super.key,
    this.title = '排行榜',
    this.toplists,
    this.loading = false,
    this.error,
    this.limit = 6,
    this.isMobile = false,
    this.onOpen,
    this.onRetry,
  });

  final String title;

  /// 真实榜单摘要；null 表示预览模式，使用内置演示榜单。
  final List<ZtToplist>? toplists;
  final bool loading;
  final String? error;
  final int limit;
  final bool isMobile;
  final ValueChanged<ZtToplist>? onOpen;
  final VoidCallback? onRetry;

  @override
  State<ToplistsModule> createState() => _ToplistsModuleState();
}

class _ToplistsModuleState extends State<ToplistsModule> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final List<ZtToplist> items = widget.toplists ?? ztDemoToplists;
    final String? error = widget.error;
    final bool failed = error != null && error.isNotEmpty && items.isEmpty;
    if (!widget.loading && items.isEmpty && !failed) {
      return const SizedBox.shrink();
    }

    final bool truncated = items.length > widget.limit;
    final List<ZtToplist> visible =
        _expanded ? items : items.take(widget.limit).toList(growable: false);

    Widget content;
    if (failed) {
      content = _ToplistError(error: error, onRetry: widget.onRetry);
    } else if (widget.loading && items.isEmpty) {
      content = _ToplistRail(
        isMobile: widget.isMobile,
        children: <Widget>[
          for (var i = 0; i < widget.limit; i++)
            _ToplistSkeleton(
              key: ValueKey<String>('toplist-skeleton-$i'),
            ),
        ],
      );
    } else {
      final List<Widget> pills = <Widget>[
        for (var i = 0; i < visible.length; i++)
          _ToplistPill(
            toplist: visible[i],
            index: i,
            onTap:
                widget.onOpen == null ? null : () => widget.onOpen!(visible[i]),
          ),
        if (truncated)
          _ToplistMorePill(
            expanded: _expanded,
            total: items.length,
            onTap: () => setState(() => _expanded = !_expanded),
          ),
      ];
      content = _ToplistRail(isMobile: widget.isMobile, children: pills);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _DiscoverHead(title: widget.title, isMobile: widget.isMobile),
        const SizedBox(height: 10),
        content,
      ],
    );
  }
}

class _ToplistRail extends StatelessWidget {
  const _ToplistRail({required this.children, this.isMobile = false});

  final List<Widget> children;
  final bool isMobile;

  @override
  Widget build(BuildContext context) {
    if (!isMobile) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: children,
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: <Widget>[
          for (var i = 0; i < children.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 8),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _ToplistPill extends StatefulWidget {
  const _ToplistPill({
    required this.toplist,
    required this.index,
    required this.onTap,
  });

  final ZtToplist toplist;
  final int index;
  final VoidCallback? onTap;

  @override
  State<_ToplistPill> createState() => _ToplistPillState();
}

class _ToplistPillState extends State<_ToplistPill> {
  bool _hovered = false;
  bool _focusRing = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final reduced = ZtMotion.reduced(context);
    final Duration duration = reduced ? Duration.zero : ZtMotion.fast;
    final List<Color> gradient = ztToplistGradient(widget.index);
    final String glyph = ztToplistGlyph(widget.toplist.name, widget.index);

    final Widget pill = AnimatedContainer(
      duration: duration,
      curve: ZtMotion.outExpo,
      transform: Matrix4.translationValues(
        0,
        _hovered && !reduced ? -2 : 0,
        0,
      ),
      height: 40,
      padding: const EdgeInsets.only(left: 6, right: 12),
      decoration: BoxDecoration(
        color: _hovered ? c.hover : c.elevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: _focusRing ? c.accent : c.divider,
          width: _focusRing ? 2 : 1,
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x0F0F121C),
            blurRadius: 10,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradient,
              ),
            ),
            child: Text(
              glyph,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              widget.toplist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: c.text,
              ),
            ),
          ),
        ],
      ),
    );

    return FocusableActionDetector(
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      onShowFocusHighlight: (value) => setState(() => _focusRing = value),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: ZtPressable(
          onTap: widget.onTap,
          semanticLabel: '打开榜单 ${widget.toplist.name}',
          pressedScale: 0.97,
          borderRadius: BorderRadius.circular(999),
          child: pill,
        ),
      ),
    );
  }
}

class _ToplistMorePill extends StatelessWidget {
  const _ToplistMorePill({
    required this.expanded,
    required this.total,
    required this.onTap,
  });

  final bool expanded;
  final int total;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final reduced = ZtMotion.reduced(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: expanded ? '收起全部榜单' : '展开全部 $total 个榜单',
      pressedScale: 0.97,
      borderRadius: BorderRadius.circular(999),
      child: ZtHoverBuilder(
        builder: (context, hovered, child) {
          final Color foreground = hovered ? c.text : c.textSecondary;
          return AnimatedContainer(
            duration: ZtMotion.effective(context, ZtMotion.fast),
            curve: ZtMotion.outExpo,
            transform: Matrix4.translationValues(
              0,
              hovered && !reduced ? -2 : 0,
              0,
            ),
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            decoration: BoxDecoration(
              color: hovered ? c.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: c.divider),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  expanded ? '收起' : '全部 $total 个',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: foreground,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  expanded ? '‹' : '›',
                  style: TextStyle(
                    fontSize: 15,
                    height: 1,
                    color: foreground,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _ToplistSkeleton extends StatelessWidget {
  const _ToplistSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ExcludeSemantics(
      child: Container(
        width: 112,
        height: 40,
        decoration: BoxDecoration(
          color: c.hover,
          borderRadius: BorderRadius.circular(999),
        ),
      ),
    );
  }
}

class _ToplistError extends StatelessWidget {
  const _ToplistError({required this.error, required this.onRetry});

  final String error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Semantics(
      liveRegion: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(
          children: <Widget>[
            Text(
              '榜单加载失败',
              style: TextStyle(fontSize: 12, color: c.textTertiary),
            ),
            if (onRetry != null) ...<Widget>[
              const SizedBox(width: 10),
              ZtPressable(
                key: const ValueKey<String>('toplist-retry'),
                onTap: onRetry,
                semanticLabel: '重试加载榜单',
                pressedScale: 0.96,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(Icons.refresh, size: 12, color: c.accent),
                      const SizedBox(width: 5),
                      Text(
                        '重试',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: c.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 本周收听
//
// 说明：DEV 的本周常听 / 最近播放 / 社交预览属于主页（Home.svelte）而不在发现页
// （Explore.svelte）。本文件暂保留该模块供后续资料库/主页接入；发现页不再渲染它。
// ---------------------------------------------------------------------------

const _weekdayLabels = <String>['一', '二', '三', '四', '五', '六', '日'];
const _weekHours = <double>[2.4, 1.8, 3.2, 0.0, 2.6, 4.1, 1.5];

double _barHeight(double hours, double maxHour) {
  if (hours <= 0 || maxHour <= 0) return 4.0;
  return 12.0 + (hours / maxHour) * 50.0;
}

class WeeklyListenModule extends ConsumerWidget {
  const WeeklyListenModule({super.key, this.title = '本周收听'});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final total = _weekHours.fold<double>(0.0, (sum, h) => sum + h);
    final days = _weekHours.where((h) => h > 0).length;
    final dailyAvg = total / _weekHours.length;
    final maxHour = _weekHours.reduce((a, b) => a > b ? a : b);
    final lastIndex = _weekHours.length - 1;

    final stats = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              total.toStringAsFixed(1),
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w800,
                height: 1.0,
                color: c.text,
              ),
            ),
            const SizedBox(width: 6),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '小时',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '$days 天有收听 · 日均 ${dailyAvg.toStringAsFixed(1)} 小时',
          style: TextStyle(fontSize: 12, color: c.textSecondary),
        ),
        const SizedBox(height: 4),
        Text(
          '比上周多听 2.3 小时',
          style: TextStyle(fontSize: 12, color: c.accent),
        ),
      ],
    );

    final chart = SizedBox(
      height: 120,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: 1.0),
        duration: ZtMotion.effective(context, ZtMotion.slow),
        curve: ZtMotion.emphasized,
        builder: (context, progress, _) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < _weekHours.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          height: _barHeight(_weekHours[i], maxHour) * progress,
                          decoration: BoxDecoration(
                            color: i == lastIndex
                                ? c.accent
                                : c.accent.withValues(alpha: 0.32),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _weekdayLabels[i],
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: i == lastIndex
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: i == lastIndex ? c.text : c.textTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(ZtRadii.xl),
            border: Border.all(color: c.divider),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth >= 460) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(flex: 2, child: stats),
                    const SizedBox(width: 20),
                    Expanded(flex: 3, child: chart),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  stats,
                  const SizedBox(height: 16),
                  chart,
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}
