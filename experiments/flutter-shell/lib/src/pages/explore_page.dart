import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/netease_mapper.dart' show ZtAlbum, mapNeteaseAlbums;
import '../data/mock_data.dart';
import '../features/details/album_detail_page.dart';
import '../features/explore/discover_modules.dart';
import '../features/explore/editorial_cards.dart';
import '../features/explore/explore_hero.dart';
import '../features/explore/song_radio.dart';
import '../features/playlist/playlist_status.dart';
import '../models/models.dart';
import '../state/account_providers.dart';
import '../state/feed_providers.dart';
import '../state/playlist_detail_providers.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';

/// PC 版发现页，对照原仓库 `src/lib/pages/pc/Explore.svelte` 的分区顺序：
/// 报头 → 全宽 banner 轮播 → 专属歌单 → 多元旋律之旅 → 雷达/推荐歌单 →
/// 本周新发行（新碟）→ 排行榜。DEV 的主页专属模块（本周常听 / 最近播放 /
/// 社交预览）不在发现页，这里也不渲染。
///
/// 真实数据仍走 `feedProvider`：`personalized` 填「专属歌单」的每日推荐卡位与
/// 推荐歌单区，`recommendSongs` 填「多元旋律之旅」；新碟与榜单各自独立请求，
/// 核不可用时回退演示数据。
class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({
    super.key,
    this.isMobile = false,
    this.onOpenPlaylist,
    this.onOpenAlbum,
  });

  final bool isMobile;
  final ValueChanged<ZtPlaylist>? onOpenPlaylist;

  /// 专辑卡打开回调；缺省时在本地 Navigator 打开 [AlbumDetailPage]。
  final ValueChanged<ZtAlbum>? onOpenAlbum;

  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage> {
  /// 对应原 `.music-discovery` 的 `max-width: 1056px`。
  static const double _maxContentWidth = 1056;

  List<ZtAlbum> _albums = const <ZtAlbum>[];
  bool _albumsLoading = false;
  bool _albumsLoaded = false;
  int _albumsGeneration = 0;

  List<ZtToplist> _toplists = const <ZtToplist>[];
  bool _toplistsLoading = false;
  bool _toplistsLoaded = false;
  String? _toplistsError;
  int _toplistsGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(feedServiceAvailableProvider)) return;
      ref.read(feedProvider.notifier).load();
      _loadAlbums();
      _loadToplists();
    });
  }

  Future<void> _loadAlbums() async {
    final int generation = ++_albumsGeneration;
    if (mounted) setState(() => _albumsLoading = true);
    List<ZtAlbum> items = const <ZtAlbum>[];
    try {
      final result = await ref.read(musicServiceProvider).client.albumNewest();
      if (result.ok) {
        final data = result.data;
        final Object? body = data?['data'];
        final Object? raw = data?['albums'] ??
            (body is Map<String, dynamic> ? body['albums'] : null);
        items = mapNeteaseAlbums(raw).take(12).toList(growable: false);
      }
    } catch (_) {
      items = const <ZtAlbum>[];
    }
    if (!mounted || generation != _albumsGeneration) return;
    setState(() {
      _albums = items;
      _albumsLoading = false;
      _albumsLoaded = true;
    });
  }

  Future<void> _loadToplists() async {
    final int generation = ++_toplistsGeneration;
    if (mounted) {
      setState(() {
        _toplistsError = null;
        _toplistsLoading = _toplists.isEmpty;
      });
    }
    String? error;
    List<ZtToplist> items = const <ZtToplist>[];
    try {
      final result = await ref.read(musicServiceProvider).client.toplist();
      if (!result.ok) {
        error = result.error ?? '榜单加载失败';
      } else {
        final data = result.data;
        final Object? body = data?['data'];
        final Object? raw = data?['list'] ??
            (body is Map<String, dynamic> ? body['list'] : null);
        if (raw is List<Object?>) {
          final List<ZtToplist> parsed = <ZtToplist>[];
          for (final Object? entry in raw) {
            if (entry is! Map<String, dynamic>) continue;
            final Object? rawId = entry['id'];
            final String id = rawId is num
                ? '${rawId.toInt()}'
                : (rawId is String ? rawId.trim() : '');
            final String name =
                entry['name'] is String ? (entry['name'] as String).trim() : '';
            if (id.isEmpty || name.isEmpty) continue;
            final String? frequency = entry['updateFrequency'] is String
                ? (entry['updateFrequency'] as String).trim()
                : null;
            parsed.add(ZtToplist(
              id: id,
              name: name,
              updateFrequency:
                  frequency == null || frequency.isEmpty ? null : frequency,
            ));
          }
          items = parsed;
        }
      }
    } catch (e) {
      error = '榜单加载失败: $e';
    }
    if (!mounted || generation != _toplistsGeneration) return;
    setState(() {
      if (items.isNotEmpty) _toplists = items;
      _toplistsError = items.isNotEmpty ? null : error;
      _toplistsLoading = false;
      _toplistsLoaded = true;
    });
  }

  /// 报头：原版是 `clamp(32px, 4.6vw, 48px)` 的大标题 + 基线对齐的「聆听手记」+ 下边框。
  Widget _masthead(BuildContext context, ZtColors c) {
    final vw = MediaQuery.sizeOf(context).width;
    final titleSize =
        widget.isMobile ? 30.0 : (vw * 0.046).clamp(32.0, 48.0).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '发现',
                style: TextStyle(
                  fontSize: titleSize,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: c.text,
                ),
              ),
              if (!widget.isMobile) ...[
                const SizedBox(width: 14),
                Text(
                  '聆听手记',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: c.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: 1, child: ColoredBox(color: c.divider)),
      ],
    );
  }

  /// 分区标题，对照 `.music-discovery .music-section-head h2`（clamp(17px, 2.3vw, 22px)）。
  Widget _sectionHead(ZtColors c, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize:
                    ztDiscoverTitleSize(context, isMobile: widget.isMobile),
                height: 1.3,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openPlaylist(ZtPlaylist playlist) {
    final handler = widget.onOpenPlaylist;
    if (handler != null) {
      handler(playlist);
    } else {
      ref.read(openedPlaylistProvider.notifier).state = playlist;
    }
  }

  void _openAlbum(ZtAlbum album) {
    final handler = widget.onOpenAlbum;
    if (handler != null) {
      handler(album);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => Scaffold(
          body: SafeArea(
            child: AlbumDetailPage(
              isMobile: widget.isMobile,
              albumId: album.id,
              onBack: () => Navigator.of(routeContext).pop(),
            ),
          ),
        ),
      ),
    );
  }

  void _openToplist(ZtToplist chart) {
    final List<ZtToplist> source = availableToplists();
    final int rawIndex = source.indexWhere((item) => item.id == chart.id);
    final int index = rawIndex < 0 ? 0 : rawIndex;
    _openPlaylist(ZtPlaylist(
      id: chart.id,
      name: chart.name,
      subtitle: chart.updateFrequency ?? '榜单',
      trackCount: 0,
      coverColors: ztToplistGradient(index),
      coverLabel: ztToplistGlyph(chart.name, index),
      tracks: const <ZtTrack>[],
    ));
  }

  /// 当前用于构造榜单歌单的列表：核不可用时榜单来自演示数据。
  List<ZtToplist> availableToplists() {
    final bool available = ref.read(feedServiceAvailableProvider);
    if (!available) return ztDemoToplists;
    return _toplists;
  }

  /// 当前播放队列就是这张歌单时视为「播放中」。[queue] 在暂停时为 null。
  bool _isPlayingPlaylist(List<ZtTrack>? queue, ZtPlaylist playlist) {
    final tracks = playlist.tracks;
    if (queue == null || tracks.isEmpty || queue.length != tracks.length) {
      return false;
    }
    for (var i = 0; i < tracks.length; i++) {
      if (queue[i].id != tracks[i].id) return false;
    }
    return true;
  }

  void _togglePlaylist(ZtPlaylist playlist, bool isPlaying) {
    final player = ref.read(playerProvider.notifier);
    if (isPlaying) {
      player.togglePlay();
    } else if (playlist.tracks.isEmpty) {
      // 接口只给了歌单摘要、没有曲目，先打开详情。
      _openPlaylist(playlist);
    } else {
      player.playQueue(playlist.tracks);
    }
  }

  /// 推荐歌单卡片的播放动作：已有曲目直接入列；真实歌单摘要先拉详情再播放，
  /// 详情失败或没有曲目时退回打开详情页。
  Future<void> _playPlaylist(ZtPlaylist playlist) async {
    if (playlist.tracks.isNotEmpty) {
      ref.read(playerProvider.notifier).playQueue(playlist.tracks);
      return;
    }
    if (!ref.read(feedServiceAvailableProvider)) {
      _openPlaylist(playlist);
      return;
    }
    await ref.read(playlistDetailProvider.notifier).load(playlist.id);
    if (!mounted) return;
    final state = ref.read(playlistDetailProvider);
    final detail = state.id == playlist.id ? state.detail : null;
    if (detail != null && detail.tracks.isNotEmpty) {
      ref.read(playerProvider.notifier).playQueue(detail.tracks);
    } else {
      _openPlaylist(playlist);
    }
  }

  Widget _specials(
    ZtColors c,
    List<ZtPlaylist> specials,
    bool fallback,
  ) {
    final List<ZtTrack>? playingQueue =
        ref.watch(playerProvider.select((s) => s.playing ? s.queue : null));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHead(c, '专属歌单'),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 680 ? 4 : 2;
            const gap = 20.0;
            final cardWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var i = 0; i < specials.length; i++)
                  SizedBox(
                    width: cardWidth,
                    height: cardWidth * 5 / 4,
                    child: ZtEditorialCard(
                      kicker: ztDiscoverySlots[i].kicker,
                      glow: ztDiscoverySlots[i].glow,
                      title: specials[i].name,
                      subtitle: _shortSubtitle(specials[i]),
                      colors: specials[i].coverColors,
                      isPlaying: _isPlayingPlaylist(playingQueue, specials[i]),
                      onTap: () => _openPlaylist(specials[i]),
                      onPlay: widget.isMobile
                          ? null
                          : () => _togglePlaylist(
                                specials[i],
                                _isPlayingPlaylist(playingQueue, specials[i]),
                              ),
                    ),
                  ),
              ],
            );
          },
        ),
        if (fallback) const _FeedFallbackNotice(text: '推荐歌单已回退演示数据'),
      ],
    );
  }

  /// 原版卡面副标题很短（`每天更新` / `按口味推荐`），演示数据带了额外后缀时截到第一段。
  String _shortSubtitle(ZtPlaylist playlist) {
    final text = playlist.subtitle;
    final cut = text.indexOf(' · ');
    return cut > 0 ? text.substring(0, cut) : text;
  }

  double _sectionGap(BuildContext context) {
    if (widget.isMobile) return 22;
    final double vw = MediaQuery.sizeOf(context).width;
    return (vw * 0.023).clamp(22.0, 30.0).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;
    final gap = _sectionGap(context);
    final bool available = ref.watch(feedServiceAvailableProvider);
    final FeedState feed = ref.watch(feedProvider);
    final bool feedLoading = feed.loading;
    final bool feedLoaded = feed.loaded;

    final bool showSpecialLoading =
        available && feedLoading && feed.personalized.isEmpty;
    // 真实个性化歌单顶掉「每日推荐」卡位，其余三个卡位保持演示（对照原版四个固定卡位）。
    final ZtPlaylist? realDaily = available && feed.personalized.isNotEmpty
        ? feed.personalized.first
        : null;
    final List<ZtPlaylist> specials = <ZtPlaylist>[
      realDaily ?? ztDailyPlaylist,
      ztHeartPlaylist,
      ztRoamPlaylist,
      ztRadarPlaylist,
    ];
    final bool specialFallback =
        available && !feedLoading && feedLoaded && feed.personalized.isEmpty;

    final bool showSongsLoading =
        available && feedLoading && feed.recommendSongs.isEmpty;
    final List<ZtTrack> songs = available && feed.recommendSongs.isNotEmpty
        ? feed.recommendSongs
        : (showSongsLoading ? const <ZtTrack>[] : ztTracks);
    final bool songsFallback =
        available && !feedLoading && feedLoaded && feed.recommendSongs.isEmpty;

    final List<ZtPlaylist> extraPlaylists =
        available && feed.personalized.length > 1
            ? feed.personalized.sublist(1)
            : const <ZtPlaylist>[];

    final bool albumsLoading = available && (_albumsLoading || !_albumsLoaded);
    final bool showAlbums = !available || albumsLoading || _albums.isNotEmpty;

    final bool toplistsLoading =
        available && (_toplistsLoading || !_toplistsLoaded);
    final bool toplistsFailed =
        available && _toplists.isEmpty && (_toplistsError?.isNotEmpty ?? false);
    final bool showToplists =
        !available || toplistsLoading || _toplists.isNotEmpty || toplistsFailed;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxContentWidth),
        child: ListView(
          key: const PageStorageKey('explore-desktop'),
          padding:
              EdgeInsets.fromLTRB(pad, widget.isMobile ? 10.0 : 8.0, pad, 34),
          children: [
            _masthead(context, c),
            SizedBox(height: gap),
            ZtBannerCarousel(
              banners: ztExploreBanners,
              height: widget.isMobile ? 220.0 : null,
              onPlay: () =>
                  ref.read(playerProvider.notifier).playQueue(ztTracks),
            ),
            SizedBox(height: gap),
            if (showSpecialLoading)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHead(c, '专属歌单'),
                  const PlaylistStatus(
                    kind: PlaylistStatusKind.loading,
                    message: '正在加载专属歌单',
                    detail: '正在从网易云获取推荐歌单',
                  ),
                ],
              )
            else
              _specials(c, specials, specialFallback),
            SizedBox(height: gap),
            ZtSongRadioModule(
              title: '多元旋律之旅',
              songs: songs,
              loading: showSongsLoading,
              isMobile: widget.isMobile,
              onPlayTrack: (track) =>
                  ref.read(playerProvider.notifier).playTrack(track),
              onPlayAll: (tracks) =>
                  ref.read(playerProvider.notifier).playQueue(tracks),
              onRefresh: available
                  ? () => ref.read(feedProvider.notifier).load(force: true)
                  : null,
              footer: songsFallback
                  ? const _FeedFallbackNotice(text: '推荐歌曲已回退演示数据')
                  : null,
            ),
            SizedBox(height: gap),
            RecommendedPlaylistsModule(
              playlists: extraPlaylists,
              loading: available && feedLoading,
              isMobile: widget.isMobile,
              onOpen: _openPlaylist,
              onPlay: _playPlaylist,
            ),
            if (showAlbums) ...[
              SizedBox(height: gap),
              NewAlbumsModule(
                albums: available ? _albums : null,
                loading: albumsLoading,
                isMobile: widget.isMobile,
                onOpen: _openAlbum,
              ),
            ],
            if (showToplists) ...[
              SizedBox(height: gap),
              ToplistsModule(
                toplists: available ? _toplists : null,
                loading: toplistsLoading,
                error: available ? _toplistsError : null,
                isMobile: widget.isMobile,
                onOpen: _openToplist,
                onRetry: available ? _loadToplists : null,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FeedFallbackNotice extends StatelessWidget {
  const _FeedFallbackNotice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(text, style: TextStyle(fontSize: 11, color: c.textTertiary)),
    );
  }
}
