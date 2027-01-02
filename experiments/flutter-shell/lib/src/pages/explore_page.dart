import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/explore/discover_modules.dart';
import '../features/explore/editorial_cards.dart';
import '../features/explore/explore_hero.dart';
import '../features/explore/song_radio.dart';
import '../features/playlist/playlist_status.dart';
import '../features/social/social_preview.dart';
import '../models/models.dart';
import '../state/feed_providers.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';

/// PC 版发现页，对照原仓库 `src/lib/pages/pc/Explore.svelte` 的分区顺序：
/// 报头 → 全宽 banner 轮播 → 专属歌单 → 多元旋律之旅 → 雷达/推荐歌单 → 新碟 → 榜单。
/// 真实数据仍走 `feedProvider`：`personalized` 填「专属歌单」的每日推荐卡位与推荐歌单区，
/// `recommendSongs` 填「多元旋律之旅」；失败回退演示数据并给出小字提示。
class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key, this.isMobile = false, this.onOpenPlaylist});

  final bool isMobile;
  final ValueChanged<ZtPlaylist>? onOpenPlaylist;

  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage> {
  /// 对应原 `.music-discovery` 的 `max-width: 1056px`。
  static const double _maxContentWidth = 1056;
  static const double _sectionGap = 26;

  int _playlistTab = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(feedServiceAvailableProvider)) return;
      ref.read(feedProvider.notifier).load();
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

  Widget _playlistTabs(ZtColors c, List<String> titles) {
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          for (var i = 0; i < titles.length; i++) ...[
            if (i > 0) const SizedBox(width: 22),
            ZtPressable(
              onTap: () => setState(() => _playlistTab = i),
              semanticLabel: titles[i],
              pressedScale: 0.96,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titles[i],
                    style: TextStyle(
                      fontSize: i == _playlistTab ? 18.0 : 16.0,
                      fontWeight: FontWeight.w700,
                      color: i == _playlistTab ? c.text : c.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  AnimatedContainer(
                    duration: duration,
                    curve: ZtMotion.standard,
                    width: i == _playlistTab ? 26.0 : 0.0,
                    height: 2,
                    decoration: BoxDecoration(
                      color: c.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;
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
    final List<String> tabTitles = <String>[
      available && feed.personalized.length > 1 ? '我的雷达歌单' : '雷达歌单',
      '推荐歌单',
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxContentWidth),
        child: ListView(
          key: const PageStorageKey('explore-desktop'),
          padding:
              EdgeInsets.fromLTRB(pad, widget.isMobile ? 10.0 : 8.0, pad, 34),
          children: [
            _masthead(context, c),
            const SizedBox(height: 22),
            ZtBannerCarousel(
              banners: ztExploreBanners,
              height: widget.isMobile ? 220.0 : null,
              onPlay: () =>
                  ref.read(playerProvider.notifier).playQueue(ztTracks),
            ),
            const SizedBox(height: _sectionGap),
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
            const SizedBox(height: _sectionGap),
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
            const SizedBox(height: _sectionGap),
            _playlistTabs(c, tabTitles),
            RecommendedPlaylistsModule(playlists: extraPlaylists),
            const SizedBox(height: _sectionGap),
            const WeeklyListenModule(),
            const SizedBox(height: _sectionGap),
            const SocialPreviewSection(),
            const SizedBox(height: _sectionGap),
            const NewAlbumsModule(),
            const SizedBox(height: _sectionGap),
            const ToplistsModule(),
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
