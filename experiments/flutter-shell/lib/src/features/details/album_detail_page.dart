import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/netease_mapper.dart';
import '../../models/models.dart';
import '../../state/detail_providers.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import '../playlist/playlist_hero.dart';
import '../playlist/playlist_status.dart';
import '../playlist/playlist_track_table.dart';

// ---------------------------------------------------------------------------
// 演示数据（UI 先行；对应原仓库 `services/details.ts` 的 loadAlbumDetail：
// detail.name / coverImgUrl / artist / publishTime / trackCount / description / tracks）
// 核可用时由详情 controller 拉取真实专辑替换，失败回退本演示数据。
// ---------------------------------------------------------------------------

/// 未传 `albumId` 时用于尝试加载的演示 id（不是真实网易云 id，接口会失败并回退演示）。
const String kDemoAlbumId = 'demo-album';

const _albumName = '夜航';
const _albumArtist = '林间信';
const _releaseDate = '2025-11-28';
const _publisher = '屿声音乐 / 独立发行';

const _albumColors = <Color>[Color(0xFF8E7CFF), Color(0xFF2E3A8C)];

const _intro =
    '《夜航》是林间信的第四张录音室专辑，收录 8 首作品，从录制到混音历时十四个月。'
    '专辑的起点是一次从广州到长沙的夜行车：窗外没有路灯，只有服务区的灯一段一段往后退，'
    '他把当时哼的旋律录在手机里，回来变成了同名曲的副歌。\n'
    '整张唱片以「出发—迷路—天亮」排列曲目，吉他与合成器的比重被刻意压低，'
    '留出空间给环境采样：车门提示音、雨点打在铁皮雨棚上、凌晨便利店的冷柜嗡鸣。';

const _tracks = <ZtTrack>[
  ZtTrack(
    id: 'demo-album-1',
    title: '夜航',
    artist: '林间信',
    album: '夜航',
    duration: '4:00',
    coverColors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    coverLabel: '夜',
  ),
  ZtTrack(
    id: 'demo-album-2',
    title: '灯下白',
    artist: '林间信',
    album: '夜航',
    duration: '3:48',
    coverColors: [Color(0xFFF0B77A), Color(0xFF6B3B1E)],
    coverLabel: '灯',
  ),
  ZtTrack(
    id: 'demo-album-3',
    title: '服务区',
    artist: '林间信',
    album: '夜航',
    duration: '2:56',
    coverColors: [Color(0xFF9AB0C8), Color(0xFF2A3B52)],
    coverLabel: '服',
  ),
  ZtTrack(
    id: 'demo-album-4',
    title: '光的角落',
    artist: '林间信',
    album: '夜航',
    duration: '3:36',
    coverColors: [Color(0xFF5FC7B4), Color(0xFF14494A)],
    coverLabel: '光',
  ),
  ZtTrack(
    id: 'demo-album-5',
    title: '迟来的雪',
    artist: '林间信',
    album: '夜航',
    duration: '4:21',
    coverColors: [Color(0xFFA9C4E8), Color(0xFF2C4468)],
    coverLabel: '雪',
  ),
  ZtTrack(
    id: 'demo-album-6',
    title: '把窗摇下来',
    artist: '林间信',
    album: '夜航',
    duration: '3:12',
    coverColors: [Color(0xFFD98A3D), Color(0xFF3F2A14)],
    coverLabel: '窗',
  ),
  ZtTrack(
    id: 'demo-album-7',
    title: '长夜将尽',
    artist: '林间信',
    album: '夜航',
    duration: '4:44',
    coverColors: [Color(0xFF7B6CD6), Color(0xFF241C48)],
    coverLabel: '长',
  ),
  ZtTrack(
    id: 'demo-album-8',
    title: '晚安，城市',
    artist: '林间信',
    album: '夜航',
    duration: '5:03',
    coverColors: [Color(0xFF5C7D76), Color(0xFF1B2B2A)],
    coverLabel: '晚',
  ),
];

/// 专辑详情页。原版专辑与歌单共用同一页面（`DesktopPageHost.svelte` 把
/// `view === 'album'` 交给 `PlaylistPage`，`detailType="专辑"`），所以 PC 头部就是
/// 歌单那套 `PlaylistHero` + `.editorial-hero`：封面主色铺底、kicker「专辑」、
/// 大标题、元信息分段、播放全部 / 随机播放 / 收藏胶囊，左上角返回圆钮。
///
/// 简介不进报头（原版 `.playlist-desc` 位放的是歌单描述，专辑正文另有「简介」区），
/// 这里只在「简介」标签里展示，发行信息一并放在那张 `.artist-bio-section` 卡里。
///
/// 真实核可用（[detailsServiceAvailableProvider]）时按 [albumId]（缺省
/// [kDemoAlbumId]）调用 [AlbumDetailController.load]；成功替换头图/曲目/简介，
/// 失败回退演示数据并在正文顶部提示。
class AlbumDetailPage extends ConsumerStatefulWidget {
  const AlbumDetailPage({
    super.key,
    this.isMobile = false,
    this.onBack,
    this.albumId,
  });

  final bool isMobile;
  final VoidCallback? onBack;

  /// 真实网易云专辑 id；null 时用固定演示 id [kDemoAlbumId] 尝试加载。
  final String? albumId;

  @override
  ConsumerState<AlbumDetailPage> createState() => _AlbumDetailPageState();
}

class _AlbumDetailPageState extends ConsumerState<AlbumDetailPage> {
  /// 收藏态（原页面对接 `subscribeAlbum`，此处仅演示交互），从按钮组件上移到页面，
  /// 好让报头的 `ZtHeroAction` 能在 active 时切反色实底。
  bool _saved = false;

  String get _targetId {
    final String? explicit = widget.albumId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    return kDemoAlbumId;
  }

  @override
  void initState() {
    super.initState();
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant AlbumDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.albumId != widget.albumId) _scheduleLoad();
  }

  /// 真实核可用时按当前 id 拉取专辑详情；不可用时不触碰 provider。
  void _scheduleLoad() {
    final String id = _targetId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(detailsServiceAvailableProvider)) return;
      ref.read(albumDetailProvider.notifier).load(id);
    });
  }

  void _toggleFavorite(String name) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    setState(() => _saved = !_saved);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(_saved ? '已收藏《$name》（演示）' : '已取消收藏（演示）'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// 曲目总时长：演示数据用 mm:ss 字符串，汇总成「约 N 分钟」。
  String _totalMinutes(List<ZtTrack> tracks) {
    var seconds = 0;
    for (final track in tracks) {
      final parts = track.duration.split(':');
      if (parts.length != 2) continue;
      seconds += (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
    }
    final minutes = (seconds / 60).round();
    return minutes > 0 ? '约 $minutes 分钟' : '不到 1 分钟';
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final mobile = widget.isMobile;
    final String id = _targetId;

    final bool available = ref.watch(detailsServiceAvailableProvider);
    final AlbumDetailState detailState = ref.watch(albumDetailProvider);
    ref.listen<bool>(detailsServiceAvailableProvider, (prev, next) {
      if (next && prev != true) _scheduleLoad();
    });

    final bool matches = available && detailState.id == id;
    final bool loadingDetail =
        matches && detailState.loading && detailState.album == null;
    final bool detailFailed = matches &&
        detailState.loaded &&
        !detailState.loading &&
        detailState.error != null &&
        detailState.album == null;
    final ZtAlbum? real = matches ? detailState.album : null;

    final List<ZtTrack> tracks = real != null ? real.tracks : _tracks;
    final String albumName = real?.name ?? _albumName;
    final String albumArtist = real?.artist ?? _albumArtist;
    final List<Color> coverColors = real?.coverColors ?? _albumColors;
    final String coverLabel = real?.coverLabel ?? '夜';
    final String? releaseDate = real != null ? real.releaseDate : _releaseDate;
    final String intro = real != null ? (real.description ?? '') : _intro;
    final String publisher = real != null ? (real.company ?? '') : _publisher;
    final int trackCount =
        tracks.isNotEmpty ? tracks.length : (real?.trackCount ?? _tracks.length);

    // 元信息分段走原版 `.editorial-meta` 的「歌手 · 发行日期 · 曲目数 · 时长」。
    final bool hasReleaseDate = releaseDate != null && releaseDate.isNotEmpty;
    final List<String> meta = <String>[
      albumArtist,
      hasReleaseDate ? '发行 $releaseDate' : '发行日期未知',
      '$trackCount 首曲目',
      _totalMinutes(tracks),
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(ztPagePaddingX(mobile: mobile), 0,
          ztPagePaddingX(mobile: mobile), 28),
      children: [
        PlaylistHero(
          title: albumName,
          coverColors: coverColors,
          coverLabel: coverLabel,
          detailType: '专辑',
          meta: meta,
          compact: mobile,
          playLabel: '播放全部',
          playEnabled: tracks.isNotEmpty,
          shuffleEnabled: tracks.isNotEmpty,
          onPlay: tracks.isEmpty
              ? null
              : () => ref.read(playerProvider.notifier).playQueue(tracks),
          onShuffle: () {
            if (tracks.isEmpty) return;
            final shuffled = List<ZtTrack>.of(tracks)..shuffle();
            ref.read(playerProvider.notifier).playQueue(shuffled);
          },
          actions: <ZtHeroAction>[
            ZtHeroAction(
              label: _saved ? '已收藏' : '收藏',
              icon: _saved
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              active: _saved,
              onTap: () => _toggleFavorite(albumName),
            ),
          ],
          onBack: widget.onBack,
        ),
        const SizedBox(height: 18),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: ztEditorialInset(mobile: mobile)),
          child: loadingDetail
              ? const PlaylistStatus(
                  kind: PlaylistStatusKind.loading,
                  message: '正在加载专辑详情',
                  detail: '正在从网易云获取曲目与简介',
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (detailFailed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          '专辑详情加载失败，显示演示数据（${detailState.error}）',
                          style: TextStyle(fontSize: 11, color: c.textTertiary),
                        ),
                      ),
                    _AlbumTabsView(
                      tracks: tracks,
                      intro: intro,
                      mobile: mobile,
                      artist: albumArtist,
                      releaseDate: releaseDate ?? '未知',
                      publisher: publisher.isEmpty ? '未知' : publisher,
                      isReal: real != null,
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// 「曲目列表 / 简介」分段标签：原页面把简介放在头图展开区，这里做成标签便于窄屏使用。
class _AlbumTabsView extends StatefulWidget {
  const _AlbumTabsView({
    required this.tracks,
    required this.intro,
    required this.mobile,
    required this.artist,
    required this.releaseDate,
    required this.publisher,
    required this.isReal,
  });

  final List<ZtTrack> tracks;
  final String intro;
  final bool mobile;
  final String artist;
  final String releaseDate;
  final String publisher;
  final bool isReal;

  @override
  State<_AlbumTabsView> createState() => _AlbumTabsViewState();
}

class _AlbumTabsViewState extends State<_AlbumTabsView> {
  static const _tabs = <String>['曲目列表', '简介'];

  int _tab = 0;
  bool _introExpanded = false;

  void _selectTab(int index) {
    if (_tab == index) return;
    setState(() => _tab = index);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SegmentedTabs(
          labels: _tabs,
          index: _tab,
          onSelect: _selectTab,
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: ZtMotion.effective(context, ZtMotion.medium),
          child: KeyedSubtree(key: ValueKey<int>(_tab), child: _tabBody(c)),
        ),
      ],
    );
  }

  Widget _tabBody(ZtColors c) {
    switch (_tab) {
      case 0:
        return _tracksTab(c);
      default:
        return _introTab(c);
    }
  }

  Widget _tracksTab(ZtColors c) {
    final tracks = widget.tracks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(title: '曲目列表 ${tracks.length} 首', mobile: widget.mobile),
        const SizedBox(height: 10),
        if (tracks.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '暂无曲目',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          )
        else
          PlaylistTrackTable(tracks: tracks, mobile: widget.mobile),
        const SizedBox(height: 10),
        Text(
          widget.isReal
              ? '数据来自网易云，点击曲目即播放（演示音源）'
              : '点击曲目即播放（演示数据，未接入真实音源）',
          style: TextStyle(fontSize: 11, color: c.textTertiary),
        ),
      ],
    );
  }

  Widget _introTab(ZtColors c) {
    final bool expanded = _introExpanded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _BioCard(
          mobile: widget.mobile,
          title: '专辑简介',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.intro.isEmpty ? '暂无简介' : widget.intro,
                maxLines: expanded ? null : (widget.mobile ? 6 : 4),
                overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, height: 1.75, color: c.textSecondary),
              ),
              const SizedBox(height: 8),
              _ExpandToggle(
                expanded: expanded,
                onTap: () => setState(() => _introExpanded = !_introExpanded),
              ),
              const SizedBox(height: 14),
              _InfoRow(label: '歌手', value: widget.artist),
              _InfoRow(label: '发行时间', value: widget.releaseDate),
              _InfoRow(label: '发行公司', value: widget.publisher),
              _InfoRow(label: '曲目数', value: '${widget.tracks.length} 首'),
            ],
          ),
        ),
      ],
    );
  }
}

/// 节标题，对照原版 `.artist-section-header h2`：桌面 21px / w700、手持端 18px，
/// 右侧可挂一个 `.artist-section-action` 胶囊（透明底、hover 铺 `--bg-hover`）。
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.mobile,
    this.action,
    this.onAction,
  });

  final String title;
  final bool mobile;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final String? label = action;
    final VoidCallback? onTap = onAction;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: mobile ? 18 : 21,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: c.text,
            ),
          ),
        ),
        if (label != null && onTap != null)
          ZtPressable(
            onTap: onTap,
            semanticLabel: label,
            pressedScale: 0.96,
            hoverColor: c.hover,
            borderRadius: BorderRadius.circular(999),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: c.textSecondary,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 原版 `.tabs` 分段控件（`desktop-system.css`）：容器 `padding 4 / gap 4 / radius 12`
/// 铺 `--bg-hover`，按钮 `min-height 36 / radius 8`，选中态 `--accent-bg` + accent 文字
/// + `inset 0 0 0 1px --accent-bg-hover` 描边。不是下划线式标签。
class _SegmentedTabs extends StatelessWidget {
  const _SegmentedTabs({
    required this.labels,
    required this.index,
    required this.onSelect,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.hover,
        borderRadius: BorderRadius.circular(ZtRadii.md),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++) ...[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: ZtPressable(
                onTap: () => onSelect(i),
                semanticLabel: labels[i],
                borderRadius: BorderRadius.circular(ZtRadii.sm),
                pressedScale: 0.98,
                hoverColor: i == index ? null : c.active,
                child: AnimatedContainer(
                  duration: ZtMotion.effective(context, ZtMotion.fast),
                  curve: ZtMotion.standard,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: i == index ? c.accentSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(ZtRadii.sm),
                    border: i == index
                        ? Border.all(color: c.accent.withValues(alpha: 0.2))
                        : null,
                  ),
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                      color: i == index ? c.accent : c.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 简介卡片，对照原版 `.artist-bio-section`：`radius lg` + `--bg-surface → --bg-layer`
/// 渐变底 + `--border` 描边 + `padding 22`。
class _BioCard extends StatelessWidget {
  const _BioCard({
    required this.mobile,
    required this.title,
    required this.child,
  });

  final bool mobile;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: EdgeInsets.all(mobile ? 16 : 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[c.surface, c.layer],
        ),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionHeader(title: title, mobile: mobile),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

/// 展开 / 收起，对应原版 `.artist-bio-toggle`（accent 文字 + 无底色）。
class _ExpandToggle extends StatelessWidget {
  const _ExpandToggle({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: expanded ? '收起简介' : '展开简介',
      borderRadius: BorderRadius.circular(8),
      pressedScale: 0.96,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              expanded ? '收起' : '展开',
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: c.accent),
            ),
            Icon(
              expanded ? Icons.expand_less : Icons.expand_more,
              size: 18,
              color: c.accent,
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(label, style: TextStyle(fontSize: 12, color: c.textTertiary)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
            ),
          ),
        ],
      ),
    );
  }
}
