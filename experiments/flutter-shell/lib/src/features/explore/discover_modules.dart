import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../../widgets/section_header.dart';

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

const _demoPlaylists = <ZtPlaylist>[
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
];

class _DemoAlbum {
  const _DemoAlbum({
    required this.name,
    required this.artist,
    required this.year,
    required this.colors,
    required this.label,
    required this.track,
  });

  final String name;
  final String artist;
  final String year;
  final List<Color> colors;
  final String label;
  final ZtTrack track;
}

const _demoAlbums = <_DemoAlbum>[
  _DemoAlbum(
    name: '夜航',
    artist: '林间信',
    year: '2026',
    colors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    label: '夜',
    track: _trackNight,
  ),
  _DemoAlbum(
    name: '风的形状',
    artist: '岑野',
    year: '2026',
    colors: [Color(0xFF3AA6A0), Color(0xFF143D4A)],
    label: '风',
    track: _trackWind,
  ),
  _DemoAlbum(
    name: '霓虹海',
    artist: 'Kira',
    year: '2025',
    colors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
    label: '霓',
    track: _trackNeon,
  ),
  _DemoAlbum(
    name: '旧日信号',
    artist: '阿沼',
    year: '2025',
    colors: [Color(0xFFD98A3D), Color(0xFF3F2A14)],
    label: '旧',
    track: _trackSignal,
  ),
  _DemoAlbum(
    name: '雾中来信',
    artist: '白屿',
    year: '2026',
    colors: [Color(0xFF6E8FBF), Color(0xFF1F2C44)],
    label: '雾',
    track: _trackLetter,
  ),
];

class _DemoToplist {
  const _DemoToplist({
    required this.name,
    required this.subtitle,
    required this.colors,
    required this.label,
    required this.tracks,
  });

  final String name;
  final String subtitle;
  final List<Color> colors;
  final String label;
  final List<ZtTrack> tracks;
}

const _demoToplists = <_DemoToplist>[
  _DemoToplist(
    name: '热歌榜',
    subtitle: '每小时更新',
    colors: [Color(0xFFE8483C), Color(0xFF6E1410)],
    label: '热',
    tracks: [_trackNeon, _trackNight, _trackWind],
  ),
  _DemoToplist(
    name: '新歌榜',
    subtitle: '每日 10:00 更新',
    colors: [Color(0xFF3E6BD9), Color(0xFF101B3D)],
    label: '新',
    tracks: [_trackLetter, _trackSignal, _trackStars],
  ),
  _DemoToplist(
    name: '飙升榜',
    subtitle: '实时上升',
    colors: [Color(0xFF9B51E0), Color(0xFF2E1452)],
    label: '升',
    tracks: [_trackPlatform, _trackRain, _trackNeon],
  ),
  _DemoToplist(
    name: '原创榜',
    subtitle: '独立音乐人',
    colors: [Color(0xFF2FA27A), Color(0xFF12372C)],
    label: '原',
    tracks: [_trackRain, _trackStars, _trackPlatform],
  ),
];

const _weekdayLabels = <String>['一', '二', '三', '四', '五', '六', '日'];
const _weekHours = <double>[2.4, 1.8, 3.2, 0.0, 2.6, 4.1, 1.5];

double _barHeight(double hours, double maxHour) {
  if (hours <= 0 || maxHour <= 0) return 4.0;
  return 12.0 + (hours / maxHour) * 50.0;
}

// ---------------------------------------------------------------------------
// 推荐歌单
// ---------------------------------------------------------------------------

class RecommendedPlaylistsModule extends ConsumerWidget {
  const RecommendedPlaylistsModule({
    super.key,
    this.onOpen,
    this.title = '推荐歌单',
    this.playlists = const <ZtPlaylist>[],
  });

  final ValueChanged<ZtPlaylist>? onOpen;
  final String title;
  final List<ZtPlaylist> playlists;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(ZtPlaylist playlist) {
      final handler = onOpen;
      if (handler != null) {
        handler(playlist);
      } else {
        ref.read(openedPlaylistProvider.notifier).state = playlist;
      }
    }

    final items = playlists.isEmpty ? _demoPlaylists : playlists;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title, action: '查看全部'),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cardWidth = constraints.maxWidth >= 960
                ? 176.0
                : constraints.maxWidth >= 600
                    ? 160.0
                    : 140.0;
            final scaler = MediaQuery.textScalerOf(context);
            final labelsHeight =
                scaler.scale(14) * 1.45 + scaler.scale(12) * 1.45 + 16;
            return SizedBox(
              height: cardWidth + labelsHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.zero,
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final playlist = items[index];
                  return _PlaylistCard(
                    playlist: playlist,
                    width: cardWidth,
                    onTap: () => open(playlist),
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({
    required this.playlist,
    required this.width,
    required this.onTap,
  });

  final ZtPlaylist playlist;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: '打开歌单 ${playlist.name}',
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                CoverArt(
                  colors: playlist.coverColors,
                  label: playlist.coverLabel,
                  size: width,
                  radius: ZtRadii.lg,
                ),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.32),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              playlist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${playlist.trackCount} 首 · ${playlist.subtitle}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 新碟上架
// ---------------------------------------------------------------------------

class NewAlbumsModule extends ConsumerWidget {
  const NewAlbumsModule({super.key, this.title = '新碟上架'});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title, action: '查看全部'),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final coverSize = constraints.maxWidth >= 960
                ? 168.0
                : constraints.maxWidth >= 600
                    ? 156.0
                    : 136.0;
            final scaler = MediaQuery.textScalerOf(context);
            final labelsHeight =
                scaler.scale(14) * 1.45 + scaler.scale(12) * 1.45 + 16;
            return SizedBox(
              height: coverSize + labelsHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.zero,
                itemCount: _demoAlbums.length,
                separatorBuilder: (_, __) => const SizedBox(width: 14),
                itemBuilder: (context, index) {
                  final album = _demoAlbums[index];
                  return _AlbumCard(
                    album: album,
                    size: coverSize,
                    onPlay: () {
                      ref.read(playerProvider.notifier).playTrack(album.track);
                    },
                  );
                },
              ),
            );
          },
        ),
      ],
    );
  }
}

class _AlbumCard extends StatelessWidget {
  const _AlbumCard({
    required this.album,
    required this.size,
    required this.onPlay,
  });

  final _DemoAlbum album;
  final double size;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onPlay,
      semanticLabel: '播放专辑 ${album.name}',
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      child: SizedBox(
        width: size,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                CoverArt(
                  colors: album.colors,
                  label: album.label,
                  size: size,
                  radius: ZtRadii.lg,
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      '新碟',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.32),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      size: 19,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${album.artist} · ${album.year}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 排行榜
// ---------------------------------------------------------------------------

class ToplistsModule extends ConsumerWidget {
  const ToplistsModule({super.key, this.title = '排行榜'});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 1020
                ? 4
                : constraints.maxWidth >= 640
                    ? 2
                    : 1;
            const spacing = 12.0;
            final cardWidth =
                (constraints.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (final toplist in _demoToplists)
                  SizedBox(
                    width: cardWidth,
                    child: _ToplistCard(toplist: toplist),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ToplistCard extends ConsumerWidget {
  const _ToplistCard({required this.toplist});

  final _DemoToplist toplist;

  List<Widget> _buildRows(WidgetRef ref, String currentId, bool playing) {
    final rows = <Widget>[];
    for (var i = 0; i < toplist.tracks.length; i++) {
      final track = toplist.tracks[i];
      rows.add(
        _ToplistTrackRow(
          index: i,
          track: track,
          active: currentId == track.id,
          playing: playing,
          onTap: () => ref.read(playerProvider.notifier).playTrack(track),
        ),
      );
    }
    return rows;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final currentId = ref.watch(playerProvider.select((s) => s.track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final first = toplist.tracks.first;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 12, 8, 8),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 2, bottom: 6),
            child: Row(
              children: [
                CoverArt(
                  colors: toplist.colors,
                  label: toplist.label,
                  size: 40,
                  radius: ZtRadii.sm,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        toplist.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        toplist.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                ZtPressable(
                  onTap: () =>
                      ref.read(playerProvider.notifier).playTrack(first),
                  semanticLabel: '播放${toplist.name}第一首',
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.play_arrow_rounded,
                      size: 19,
                      color: c.accent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ..._buildRows(ref, currentId, playing),
        ],
      ),
    );
  }
}

class _ToplistTrackRow extends StatelessWidget {
  const _ToplistTrackRow({
    required this.index,
    required this.track,
    required this.active,
    required this.playing,
    required this.onTap,
  });

  final int index;
  final ZtTrack track;
  final bool active;
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: '播放 ${track.title}',
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      child: AnimatedContainer(
        duration: duration,
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: active ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ZtRadii.sm),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: Text(
                '${index + 1}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: index < 3 ? c.accent : c.textTertiary,
                ),
              ),
            ),
            CoverArt(
              colors: track.coverColors,
              label: track.coverLabel,
              size: 36,
              radius: ZtRadii.sm,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: active ? c.accent : c.text,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            if (active)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(
                  playing ? Icons.graphic_eq : Icons.pause,
                  size: 14,
                  color: c.accent,
                ),
              ),
            const SizedBox(width: 6),
            Text(
              track.duration,
              style: TextStyle(fontSize: 11, color: c.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 本周收听
// ---------------------------------------------------------------------------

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
