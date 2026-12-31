import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/explore/discover_modules.dart';
import '../features/playlist/playlist_status.dart';
import '../features/social/social_preview.dart';
import '../models/models.dart';
import '../state/feed_providers.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key, this.isMobile = false});

  final bool isMobile;

  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage> {
  static final _special = [ztDailyPlaylist, ztHeartPlaylist, ztRoamPlaylist, ztRadarPlaylist];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(feedServiceAvailableProvider)) return;
      ref.read(feedProvider.notifier).load();
    });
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
    final List<ZtPlaylist> specials =
        available && feed.personalized.isNotEmpty ? feed.personalized : _special;
    final bool specialFallback =
        available && !feedLoading && feedLoaded && feed.personalized.isEmpty;

    final bool showSongsLoading =
        available && feedLoading && feed.recommendSongs.isEmpty;
    final List<ZtTrack> songs = available && feed.recommendSongs.isNotEmpty
        ? feed.recommendSongs.take(5).toList()
        : ztTracks.take(5).toList();
    final bool songsFallback =
        available && !feedLoading && feedLoaded && feed.recommendSongs.isEmpty;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(
          title: '发现',
          showBrand: widget.isMobile,
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: c.divider),
            ),
            child: Text('听歌手记', style: TextStyle(fontSize: 12, color: c.textSecondary)),
          ),
        ),
        const SizedBox(height: 14),
        _HeroBanner(onPlay: () {
          ref.read(playerProvider.notifier).playTrack(ztTracks.first);
        }),
        const SizedBox(height: 20),
        const SectionHeader(title: '专属歌单', action: '查看全部'),
        const SizedBox(height: 10),
        if (showSpecialLoading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载专属歌单',
            detail: '正在从网易云获取推荐歌单',
          )
        else ...[
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth > 680 ? 4 : 2;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: specials.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.45,
                ),
                itemBuilder: (context, i) {
                  final p = specials[i];
                  return _SpecialCard(
                    playlist: p,
                    onTap: () => ref.read(openedPlaylistProvider.notifier).state = p,
                  );
                },
              );
            },
          ),
          if (specialFallback)
            const _FeedFallbackNotice(text: '推荐歌单已回退演示数据'),
        ],
        const SizedBox(height: 20),
        const WeeklyListenModule(),
        const SizedBox(height: 20),
        const RecommendedPlaylistsModule(),
        const SizedBox(height: 20),
        const SocialPreviewSection(),
        const SizedBox(height: 20),
        const SectionHeader(title: '新歌速递'),
        const SizedBox(height: 6),
        if (showSongsLoading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载新歌速递',
            detail: '正在从网易云获取每日推荐',
          )
        else ...[
          for (var i = 0; i < songs.length; i++) TrackTile(track: songs[i], index: i),
          if (songsFallback)
            const _FeedFallbackNotice(text: '推荐歌曲已回退演示数据'),
        ],
        const SizedBox(height: 20),
        const NewAlbumsModule(),
        const SizedBox(height: 20),
        const ToplistsModule(),
      ],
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

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({required this.onPlay});

  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 172,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6B2FB3), Color(0xFFB02A6B), Color(0xFF1B1035)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text('今日私藏',
                style: TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w600)),
          ),
          const Spacer(),
          const Text('今晚的单曲循环',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 3),
          Text('哲听编辑部 · 每日更新',
              style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.72))),
          const SizedBox(height: 10),
          ZtPressable(
            borderRadius: BorderRadius.circular(20),
            semanticLabel: '立即聆听',
            pressedScale: 0.95,
            onTap: onPlay,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text('立即聆听',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFF1B1035))),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpecialCard extends StatelessWidget {
  const _SpecialCard({required this.playlist, required this.onTap});

  final ZtPlaylist playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      semanticLabel: playlist.name,
      pressedScale: 0.97,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(ZtRadii.lg),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: playlist.coverColors,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    playlist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
                const Icon(Icons.play_circle_outline, size: 18, color: Colors.white70),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              playlist.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: Colors.white.withValues(alpha: 0.78)),
            ),
          ],
        ),
      ),
    );
  }
}
