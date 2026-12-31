import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/netease_mapper.dart';
import '../../models/models.dart';
import '../../state/detail_providers.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../../widgets/section_header.dart';
import '../../widgets/track_tile.dart';
import '../playlist/playlist_status.dart';

// ---------------------------------------------------------------------------
// 演示数据（UI 先行；对应原仓库 `services/details.ts` 的 loadArtistDetail：
// artist + songs + albums，接入真实数据时由调用方替换）
// 核可用时由详情 controller 拉取真实歌手替换，失败回退本演示数据。
// ---------------------------------------------------------------------------

/// 未传 `artistId` 时用于尝试加载的演示 id（不是真实网易云 id，接口会失败并回退演示）。
const String kDemoArtistId = 'demo-artist';

const _artistName = '林间信';
const _artistAlias = 'Lin Jianxin / 信哥';
const _identityLabel = '歌手 · 词曲作者';
const _demoSubtitle = '$_artistAlias · $_identityLabel';

const _stats = <ZtProfileStat>[
  ZtProfileStat('12.6万', '粉丝'),
  ZtProfileStat('28', '单曲'),
  ZtProfileStat('4', '专辑'),
];

const _songs = <ZtTrack>[
  ZtTrack(
    id: 'demo-artist-1',
    title: '夜航',
    artist: '林间信',
    album: '夜航',
    duration: '4:00',
    coverColors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    coverLabel: '夜',
  ),
  ZtTrack(
    id: 'demo-artist-2',
    title: '灯下白',
    artist: '林间信',
    album: '夜航',
    duration: '3:48',
    coverColors: [Color(0xFFF0B77A), Color(0xFF6B3B1E)],
    coverLabel: '灯',
  ),
  ZtTrack(
    id: 'demo-artist-3',
    title: '雾中来信',
    artist: '林间信',
    album: '雾中来信',
    duration: '4:52',
    coverColors: [Color(0xFF6E8FBF), Color(0xFF1F2C44)],
    coverLabel: '雾',
  ),
  ZtTrack(
    id: 'demo-artist-4',
    title: '光的角落',
    artist: '林间信',
    album: '灯的练习',
    duration: '3:36',
    coverColors: [Color(0xFF5FC7B4), Color(0xFF14494A)],
    coverLabel: '光',
  ),
  ZtTrack(
    id: 'demo-artist-5',
    title: '迟来的雪',
    artist: '林间信',
    album: '灯的练习',
    duration: '4:21',
    coverColors: [Color(0xFFA9C4E8), Color(0xFF2C4468)],
    coverLabel: '雪',
  ),
  ZtTrack(
    id: 'demo-artist-6',
    title: '山海之间',
    artist: '林间信',
    album: '山海之间',
    duration: '5:12',
    coverColors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
    coverLabel: '山',
  ),
];

class _DemoAlbum {
  const _DemoAlbum({
    required this.name,
    required this.year,
    required this.trackCount,
    required this.colors,
    required this.label,
  });

  final String name;
  final String year;
  final int trackCount;
  final List<Color> colors;
  final String label;
}

const _albums = <_DemoAlbum>[
  _DemoAlbum(
    name: '夜航',
    year: '2025-11-28',
    trackCount: 8,
    colors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    label: '夜',
  ),
  _DemoAlbum(
    name: '雾中来信',
    year: '2024-06-14',
    trackCount: 6,
    colors: [Color(0xFF6E8FBF), Color(0xFF1F2C44)],
    label: '雾',
  ),
  _DemoAlbum(
    name: '灯的练习',
    year: '2023-03-02',
    trackCount: 5,
    colors: [Color(0xFFF0B77A), Color(0xFF6B3B1E)],
    label: '灯',
  ),
  _DemoAlbum(
    name: '山海之间',
    year: '2022-09-19',
    trackCount: 10,
    colors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
    label: '山',
  ),
];

const _bio =
    '林间信，独立音乐人，词曲与制作多由一人完成。最早的一批录音是在城中村一间朝北的屋子里'
    '用一台旧声卡录的，窗外有工地，就等夜里再录。2019 年起陆续发行单曲，2022 年的首张专辑'
    '《山海之间》把「走路时想到的旋律」做成了一条主线；此后的《灯的练习》《雾中来信》写的'
    '都是同一种东西——深夜还在路上的人，以及他们手里那点没送出去的话。\n'
    '现场演出偏好小规模场地，一把吉他加一台合成器。他说他想做的下一步，是让「把一张专辑按'
    '顺序听完」像走完一段夜路，所以《夜航》的曲目顺序花了比录音更长的时间去排。';

/// 页面渲染用的统一视图数据：演示数据与真实歌手详情归一成同一形状。
class _ArtistViewData {
  const _ArtistViewData({
    required this.name,
    required this.subtitle,
    required this.colors,
    required this.label,
    required this.stats,
    required this.songs,
    required this.albums,
    required this.bio,
    required this.isReal,
  });

  final String name;
  final String subtitle;
  final List<Color> colors;
  final String label;
  final List<ZtProfileStat> stats;
  final List<ZtTrack> songs;
  final List<_DemoAlbum> albums;
  final String bio;
  final bool isReal;
}

const _demoCoverColors = <Color>[Color(0xFF8E7CFF), Color(0xFF2E3A8C)];

const _demoArtistView = _ArtistViewData(
  name: _artistName,
  subtitle: _demoSubtitle,
  colors: _demoCoverColors,
  label: '林',
  stats: _stats,
  songs: _songs,
  albums: _albums,
  bio: _bio,
  isReal: false,
);

String _formatFans(int? fans) {
  if (fans == null) return '—';
  if (fans >= 100000000) {
    return '${(fans / 100000000).toStringAsFixed(1)}亿';
  }
  if (fans >= 10000) {
    return '${(fans / 10000).toStringAsFixed(1)}万';
  }
  return '$fans';
}

_ArtistViewData _viewFromReal(ZtArtistDetail artist) {
  return _ArtistViewData(
    name: artist.name,
    subtitle: artist.alias.isEmpty ? '歌手' : '${artist.alias} · 歌手',
    colors: artist.coverColors,
    label: artist.coverLabel,
    stats: <ZtProfileStat>[
      ZtProfileStat(_formatFans(artist.fans), '粉丝'),
      ZtProfileStat('${artist.songCount}', '单曲'),
      ZtProfileStat('${artist.albumCount}', '专辑'),
    ],
    songs: artist.hotSongs,
    albums: <_DemoAlbum>[
      for (final ZtAlbum album in artist.albums)
        _DemoAlbum(
          name: album.name,
          year: album.releaseDate ?? '未知',
          trackCount: album.trackCount,
          colors: album.coverColors,
          label: album.coverLabel,
        ),
    ],
    bio: artist.description.isEmpty ? '暂无简介' : artist.description,
    isReal: true,
  );
}

/// 歌手详情页，对照原仓库 `src/lib/pages/ArtistPage.svelte`：
/// 编辑式头图（圆形封面 + 身份标签 + 歌手名 + 别名 + 粉丝/单曲/专辑统计）、
/// 播放热门歌曲 / 关注、以及「单曲 / 专辑 / 简介」分段标签。
///
/// 真实核可用（[detailsServiceAvailableProvider]）时按 [artistId]（缺省
/// [kDemoArtistId]）调用 [ArtistDetailController.load]；成功替换头图/热门歌曲/
/// 专辑网格/简介，失败回退演示数据并在正文顶部提示。
class ArtistDetailPage extends ConsumerStatefulWidget {
  const ArtistDetailPage({
    super.key,
    this.isMobile = false,
    this.onBack,
    this.artistId,
  });

  final bool isMobile;
  final VoidCallback? onBack;

  /// 真实网易云歌手 id；null 时用固定演示 id [kDemoArtistId] 尝试加载。
  final String? artistId;

  @override
  ConsumerState<ArtistDetailPage> createState() => _ArtistDetailPageState();
}

class _ArtistDetailPageState extends ConsumerState<ArtistDetailPage> {
  static const _tabs = <String>['单曲', '专辑', '简介'];
  /// 热门歌曲默认只露出前 5 首，与原页面 `songs.slice(0, 5)` 一致。
  static const _hotCount = 5;

  int _tab = 0;
  bool _followed = false;
  bool _showAllSongs = false;
  bool _bioExpanded = false;

  String get _targetId {
    final String? explicit = widget.artistId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return kDemoArtistId;
  }

  @override
  void initState() {
    super.initState();
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant ArtistDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artistId != widget.artistId) _scheduleLoad();
  }

  /// 真实核可用时按当前 id 拉取歌手详情；不可用时不触碰 provider。
  void _scheduleLoad() {
    final String id = _targetId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(detailsServiceAvailableProvider)) return;
      ref.read(artistDetailProvider.notifier).load(id);
    });
  }

  void _selectTab(int index) {
    if (_tab == index) return;
    setState(() => _tab = index);
  }

  void _toggleFollow(String name) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    setState(() => _followed = !_followed);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(_followed ? '已关注 $name（演示）' : '已取消关注（演示）'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _openAlbumHint(_DemoAlbum album) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('专辑详情（演示）：${album.name} · ${album.year}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final mobile = widget.isMobile;
    final pad = mobile ? 16.0 : 8.0;
    final String id = _targetId;

    final bool available = ref.watch(detailsServiceAvailableProvider);
    final ArtistDetailState detailState = ref.watch(artistDetailProvider);
    ref.listen<bool>(detailsServiceAvailableProvider, (prev, next) {
      if (next && prev != true) _scheduleLoad();
    });

    final bool matches = available && detailState.id == id;
    final bool loadingDetail =
        matches && detailState.loading && detailState.artist == null;
    final bool detailFailed = matches &&
        detailState.loaded &&
        !detailState.loading &&
        detailState.error != null &&
        detailState.artist == null;
    final ZtArtistDetail? real = matches ? detailState.artist : null;
    final _ArtistViewData view =
        real != null ? _viewFromReal(real) : _demoArtistView;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, mobile ? 10 : 8, pad, 28),
      children: [
        _hero(c, mobile, view),
        const SizedBox(height: 16),
        if (loadingDetail)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载歌手详情',
            detail: '正在从网易云获取热门歌曲与专辑',
          )
        else ...[
          if (detailFailed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                '歌手详情加载失败，显示演示数据（${detailState.error}）',
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          _tabSwitcher(c),
          const SizedBox(height: 14),
          AnimatedSwitcher(
            duration: ZtMotion.effective(context, ZtMotion.medium),
            child: KeyedSubtree(
                key: ValueKey<int>(_tab), child: _tabBody(c, mobile, view)),
          ),
        ],
      ],
    );
  }

  Widget _tabBody(ZtColors c, bool mobile, _ArtistViewData view) {
    switch (_tab) {
      case 0:
        return _songsTab(c, view);
      case 1:
        return _albumsTab(view);
      default:
        return _bioTab(c, mobile, view);
    }
  }

  /// 编辑式头图：整块走深色渐变，文字压在渐变上（同 `liked_page.dart` 的处理）。
  Widget _hero(ZtColors c, bool mobile, _ArtistViewData view) {
    final avatarSize = mobile ? 92.0 : 128.0;
    return Container(
      padding: EdgeInsets.all(mobile ? 16 : 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF2C2440), Color(0xFF171426), Color(0xFF141414)],
        ),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.onBack != null) ...[
            ZtPressable(
              pressedScale: 0.88,
              semanticLabel: '返回',
              onTap: widget.onBack,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.arrow_back,
                    size: 22, color: Colors.white.withValues(alpha: 0.86)),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              CoverArt(
                colors: view.colors,
                label: view.label,
                size: avatarSize,
                radius: avatarSize / 2,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'ARTIST · 艺人档案',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                        color: Colors.white.withValues(alpha: 0.7),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      view.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: mobile ? 26 : 34,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      view.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.72)),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [for (final s in view.stats) _statChip(s)],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _pill(
                icon: Icons.play_arrow_rounded,
                label: mobile ? '播放' : '播放热门歌曲',
                background: c.accent,
                foreground: Colors.white,
                onTap: view.songs.isEmpty
                    ? null
                    : () => ref
                        .read(playerProvider.notifier)
                        .playTrack(view.songs.first),
              ),
              const SizedBox(width: 10),
              _pill(
                icon: _followed ? Icons.check_rounded : Icons.add_rounded,
                label: _followed ? '已关注' : '关注',
                background:
                    _followed ? Colors.white : Colors.white.withValues(alpha: 0.14),
                foreground: _followed ? const Color(0xFF141414) : Colors.white,
                onTap: () => _toggleFollow(view.name),
              ),
              if (!mobile) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${view.albums.length} 张作品已收录',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.66)),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _statChip(ZtProfileStat stat) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            stat.value,
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
          ),
          const SizedBox(width: 5),
          Text(
            stat.label,
            style: TextStyle(
                fontSize: 12, color: Colors.white.withValues(alpha: 0.72)),
          ),
        ],
      ),
    );
  }

  Widget _pill({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    required Color background,
    required Color foreground,
  }) {
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      pressedScale: 0.95,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: foreground),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: foreground),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabSwitcher(ZtColors c) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(
              child: ZtPressable(
                onTap: () => _selectTab(i),
                semanticLabel: _tabs[i],
                borderRadius: BorderRadius.circular(10),
                pressedScale: 0.98,
                child: AnimatedContainer(
                  duration: ZtMotion.effective(context, ZtMotion.fast),
                  curve: ZtMotion.standard,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _tab == i ? c.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _tabs[i],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: _tab == i ? FontWeight.w700 : FontWeight.w500,
                      color: _tab == i ? c.text : c.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _songsTab(ZtColors c, _ArtistViewData view) {
    final List<ZtTrack> all = view.songs;
    final List<ZtTrack> visible =
        _showAllSongs ? all : all.take(_hotCount).toList();
    final bool canToggle = all.length > _hotCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          title: '热门歌曲 ${visible.length} 首',
          action: canToggle
              ? (_showAllSongs ? '收起' : '查看全部 ${all.length} 首')
              : null,
          onAction: canToggle
              ? () => setState(() => _showAllSongs = !_showAllSongs)
              : null,
        ),
        const SizedBox(height: 6),
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '暂无热门歌曲',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          )
        else
          for (var i = 0; i < visible.length; i++)
            TrackTile(track: visible[i], index: i),
        const SizedBox(height: 10),
        Text(
          view.isReal
              ? '数据来自网易云，点击曲目即播放（演示音源）'
              : '点击曲目即播放（演示数据，未接入真实音源）',
          style: TextStyle(fontSize: 11, color: c.textTertiary),
        ),
      ],
    );
  }

  Widget _albumsTab(_ArtistViewData view) {
    final List<_DemoAlbum> albums = view.albums;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: '专辑作品 ${albums.length} 张'),
        const SizedBox(height: 12),
        if (albums.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '暂无专辑',
              style: TextStyle(
                  fontSize: 13, color: ZtColors.of(context).textSecondary),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 14.0;
              final cols = constraints.maxWidth > 720
                  ? 4
                  : (constraints.maxWidth > 460 ? 3 : 2);
              final tile = (constraints.maxWidth - spacing * (cols - 1)) / cols;
              // 按字号缩放预留标题行高度，避免放大字体时卡片内容溢出。
              final scaler = MediaQuery.textScalerOf(context);
              final labelHeight =
                  scaler.scale(13) * 1.5 + scaler.scale(11) * 1.5 + 14;
              return GridView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: albums.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: spacing,
                  crossAxisSpacing: spacing,
                  mainAxisExtent: tile + labelHeight,
                ),
                itemBuilder: (context, index) => _albumCard(albums[index]),
              );
            },
          ),
      ],
    );
  }

  Widget _albumCard(_DemoAlbum album) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: () => _openAlbumHint(album),
      semanticLabel: '专辑 ${album.name}',
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      hoverColor: c.hover,
      pressedScale: 0.97,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ZtRadii.lg),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: album.colors,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                album.label,
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            album.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.text),
          ),
          const SizedBox(height: 2),
          Text(
            '${album.year} · ${album.trackCount} 首',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: c.textTertiary),
          ),
        ],
      ),
    );
  }

  Widget _bioTab(ZtColors c, bool mobile, _ArtistViewData view) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: '歌手简介'),
        const SizedBox(height: 10),
        Text(
          view.bio,
          maxLines: _bioExpanded ? null : (mobile ? 6 : 4),
          overflow: _bioExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            height: 1.75,
            color: c.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        ZtPressable(
          onTap: () => setState(() => _bioExpanded = !_bioExpanded),
          semanticLabel: _bioExpanded ? '收起简介' : '展开简介',
          borderRadius: BorderRadius.circular(8),
          pressedScale: 0.96,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _bioExpanded ? '收起' : '展开',
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: c.accent),
                ),
                Icon(
                  _bioExpanded ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: c.accent,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
