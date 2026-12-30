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

const _defaultHistory = <String>['夜航', '风的形状', '霓虹海', 'Kira', '雨停以后'];

const _defaultHotSearches = <String>[
  '午夜的站台',
  '霓虹海',
  '星星落进咖啡里',
  '雾中来信',
  '旧日信号',
  '雨停以后',
];

const _defaultChipLabels = <String>['全部', '歌曲', '歌单', '专辑', '歌手', '视频'];

const _trackNight = ZtTrack(
  id: 'demo-search-night',
  title: '夜航',
  artist: '林间信',
  album: '夜航',
  duration: '4:00',
  coverColors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
  coverLabel: '夜',
);

const _trackWind = ZtTrack(
  id: 'demo-search-wind',
  title: '风的形状',
  artist: '岑野',
  album: '风的形状',
  duration: '3:42',
  coverColors: [Color(0xFF3AA6A0), Color(0xFF143D4A)],
  coverLabel: '风',
);

const _trackNeon = ZtTrack(
  id: 'demo-search-neon',
  title: '霓虹海',
  artist: 'Kira',
  album: '霓虹海',
  duration: '4:18',
  coverColors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '霓',
);

const _trackSignal = ZtTrack(
  id: 'demo-search-signal',
  title: '旧日信号',
  artist: '阿沼',
  album: '旧日信号',
  duration: '3:27',
  coverColors: [Color(0xFFD98A3D), Color(0xFF3F2A14)],
  coverLabel: '旧',
);

const _trackLetter = ZtTrack(
  id: 'demo-search-letter',
  title: '雾中来信',
  artist: '白屿',
  album: '雾中来信',
  duration: '4:52',
  coverColors: [Color(0xFF6E8FBF), Color(0xFF1F2C44)],
  coverLabel: '雾',
);

const _trackRain = ZtTrack(
  id: 'demo-search-rain',
  title: '雨停以后',
  artist: '慢行道',
  album: '雨停以后',
  duration: '3:56',
  coverColors: [Color(0xFF5C7D76), Color(0xFF1B2B2A)],
  coverLabel: '雨',
);

const _trackPlatform = ZtTrack(
  id: 'demo-search-platform',
  title: '午夜的站台',
  artist: '晚风电台',
  album: '站台',
  duration: '5:04',
  coverColors: [Color(0xFF8A5CC7), Color(0xFF241436)],
  coverLabel: '午',
);

const _trackStars = ZtTrack(
  id: 'demo-search-stars',
  title: '星星落进咖啡里',
  artist: '小满',
  album: '星星',
  duration: '3:33',
  coverColors: [Color(0xFFC58A4A), Color(0xFF3B2611)],
  coverLabel: '星',
);

const _demoPlaylists = <ZtPlaylist>[
  ZtPlaylist(
    id: 'demo-search-playlist-night',
    name: '深夜电台',
    subtitle: '为你留的一盏灯',
    trackCount: 32,
    coverColors: [Color(0xFF6C5CE7), Color(0xFF1B1B4B)],
    coverLabel: '夜',
    tracks: [_trackNight, _trackPlatform, _trackStars],
  ),
  ZtPlaylist(
    id: 'demo-search-playlist-commute',
    name: '通勤节拍',
    subtitle: '路上的好心情',
    trackCount: 28,
    coverColors: [Color(0xFFFF8A3D), Color(0xFF8C2D19)],
    coverLabel: '通',
    tracks: [_trackNeon, _trackWind, _trackSignal],
  ),
  ZtPlaylist(
    id: 'demo-search-playlist-rainy',
    name: '雨天窗边',
    subtitle: '安静地听完',
    trackCount: 24,
    coverColors: [Color(0xFF3F7CAC), Color(0xFF16273D)],
    coverLabel: '雨',
    tracks: [_trackRain, _trackLetter, _trackNight],
  ),
  ZtPlaylist(
    id: 'demo-search-playlist-indie',
    name: '独立发现',
    subtitle: '小众但好听',
    trackCount: 40,
    coverColors: [Color(0xFFD65A8C), Color(0xFF4A1B3C)],
    coverLabel: '独',
    tracks: [_trackSignal, _trackStars, _trackRain],
  ),
];

class _DemoAlbum {
  const _DemoAlbum({
    required this.name,
    required this.artist,
    required this.colors,
    required this.label,
    required this.track,
  });

  final String name;
  final String artist;
  final List<Color> colors;
  final String label;
  final ZtTrack track;
}

const _demoAlbums = <_DemoAlbum>[
  _DemoAlbum(
    name: '夜航',
    artist: '林间信',
    colors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    label: '夜',
    track: _trackNight,
  ),
  _DemoAlbum(
    name: '风的形状',
    artist: '岑野',
    colors: [Color(0xFF3AA6A0), Color(0xFF143D4A)],
    label: '风',
    track: _trackWind,
  ),
  _DemoAlbum(
    name: '霓虹海',
    artist: 'Kira',
    colors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
    label: '霓',
    track: _trackNeon,
  ),
];

class _DemoArtist {
  const _DemoArtist({
    required this.name,
    required this.meta,
    required this.colors,
    required this.label,
    required this.track,
  });

  final String name;
  final String meta;
  final List<Color> colors;
  final String label;
  final ZtTrack track;
}

const _demoArtists = <_DemoArtist>[
  _DemoArtist(
    name: '林间信',
    meta: '单曲 24 · 专辑 3',
    colors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    label: '林',
    track: _trackNight,
  ),
  _DemoArtist(
    name: '岑野',
    meta: '单曲 18 · 专辑 2',
    colors: [Color(0xFF3AA6A0), Color(0xFF143D4A)],
    label: '岑',
    track: _trackWind,
  ),
  _DemoArtist(
    name: 'Kira',
    meta: '单曲 31 · 专辑 4',
    colors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
    label: 'K',
    track: _trackNeon,
  ),
];

bool _sameWords(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

// ---------------------------------------------------------------------------
// 搜索建议面板：搜索历史 + 热门搜索
// ---------------------------------------------------------------------------

class SearchSuggestionPanel extends StatefulWidget {
  const SearchSuggestionPanel({
    super.key,
    this.onSelect,
    this.history = _defaultHistory,
    this.hotSearches = _defaultHotSearches,
    this.title = '搜索发现',
  });

  final ValueChanged<String>? onSelect;
  final List<String> history;
  final List<String> hotSearches;
  final String title;

  @override
  State<SearchSuggestionPanel> createState() => _SearchSuggestionPanelState();
}

class _SearchSuggestionPanelState extends State<SearchSuggestionPanel> {
  static const int _maxHistory = 10;
  late List<String> _history;

  @override
  void initState() {
    super.initState();
    _history = List<String>.of(widget.history);
  }

  @override
  void didUpdateWidget(SearchSuggestionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameWords(oldWidget.history, widget.history)) {
      _history = List<String>.of(widget.history);
    }
  }

  void _select(String word) {
    setState(() {
      _history.remove(word);
      _history.insert(0, word);
      if (_history.length > _maxHistory) {
        _history.removeRange(_maxHistory, _history.length);
      }
    });
    widget.onSelect?.call(word);
  }

  void _clearHistory() {
    setState(() => _history.clear());
  }

  List<Widget> _hotChips() {
    final chips = <Widget>[];
    for (var i = 0; i < widget.hotSearches.length; i++) {
      final word = widget.hotSearches[i];
      chips.add(
        _SuggestionChip(
          label: word,
          rank: i + 1,
          hot: i < 3,
          onTap: () => _select(word),
        ),
      );
    }
    return chips;
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final history = _history;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.title.isNotEmpty) ...[
          SectionHeader(title: widget.title),
          const SizedBox(height: 12),
        ],
        if (history.isNotEmpty) ...[
          Row(
            children: [
              Text(
                '搜索历史',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: c.textSecondary,
                ),
              ),
              const Spacer(),
              ZtPressable(
                onTap: _clearHistory,
                semanticLabel: '清空搜索历史',
                borderRadius: BorderRadius.circular(6),
                pressedScale: 0.94,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.delete_outline, size: 14, color: c.textTertiary),
                      const SizedBox(width: 3),
                      Text(
                        '清空',
                        style: TextStyle(fontSize: 12, color: c.textTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final word in history)
                _SuggestionChip(
                  label: word,
                  icon: Icons.history,
                  onTap: () => _select(word),
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        Text(
          '热门搜索',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: c.textSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _hotChips(),
        ),
      ],
    );
  }
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({
    required this.label,
    required this.onTap,
    this.icon,
    this.rank,
    this.hot = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final int? rank;
  final bool hot;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final iconData = icon;
    final rankValue = rank;
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(20),
      pressedScale: 0.95,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (iconData != null) ...[
              Icon(iconData, size: 13, color: c.textTertiary),
              const SizedBox(width: 4),
            ],
            if (rankValue != null) ...[
              Text(
                '$rankValue',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: hot ? c.accent : c.textTertiary,
                ),
              ),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: c.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 最佳匹配大卡片
// ---------------------------------------------------------------------------

class SearchBestMatchCard extends ConsumerWidget {
  const SearchBestMatchCard({super.key, required this.track, this.onPlay});

  final ZtTrack track;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final VoidCallback handlePlay = onPlay ??
        () {
          ref.read(playerProvider.notifier).playTrack(track);
        };
    final base = track.coverColors;
    final topColor = Color.lerp(base.first, Colors.black, 0.18)!;
    final bottomColor = Color.lerp(base.last, Colors.black, 0.28)!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 360;
        final coverSize = compact ? 78.0 : 96.0;
        return Container(
          padding: EdgeInsets.all(compact ? 12.0 : 14.0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ZtRadii.xl),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [topColor, bottomColor],
            ),
          ),
          child: Row(
            children: [
              CoverArt(
                colors: base,
                label: track.coverLabel,
                size: coverSize,
                radius: ZtRadii.lg,
              ),
              SizedBox(width: compact ? 12.0 : 14.0),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Text(
                        '最佳匹配',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? 17.0 : 19.0,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${track.artist} · ${track.album}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                    ),
                    SizedBox(height: compact ? 8.0 : 10.0),
                    ZtPressable(
                      onTap: handlePlay,
                      semanticLabel: '立即播放 ${track.title}',
                      borderRadius: BorderRadius.circular(20),
                      pressedScale: 0.95,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.play_arrow_rounded,
                              size: 17,
                              color: bottomColor,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '立即播放',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: bottomColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 分组结果：歌单 / 专辑 / 歌手
// ---------------------------------------------------------------------------

class SearchCollectionsSection extends ConsumerWidget {
  const SearchCollectionsSection({
    super.key,
    this.playlists = const <ZtPlaylist>[],
    this.onOpen,
    this.title = '相关结果',
  });

  final List<ZtPlaylist> playlists;
  final ValueChanged<ZtPlaylist>? onOpen;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final items = playlists.isEmpty ? _demoPlaylists : playlists;

    void openPlaylist(ZtPlaylist playlist) {
      final handler = onOpen;
      if (handler != null) {
        handler(playlist);
      } else {
        ref.read(openedPlaylistProvider.notifier).state = playlist;
      }
    }

    Widget playlistTile(ZtPlaylist playlist) => _CollectionTile(
          colors: playlist.coverColors,
          label: playlist.coverLabel,
          title: playlist.name,
          subtitle: '${playlist.trackCount} 首 · ${playlist.subtitle}',
          trailingIcon: Icons.chevron_right,
          onTap: () => openPlaylist(playlist),
        );

    Widget albumTile(_DemoAlbum album) => _CollectionTile(
          colors: album.colors,
          label: album.label,
          title: album.name,
          subtitle: album.artist,
          trailingIcon: Icons.play_arrow_rounded,
          trailingColor: c.accent,
          onTap: () => ref.read(playerProvider.notifier).playTrack(album.track),
        );

    Widget artistTile(_DemoArtist artist) => _CollectionTile(
          colors: artist.colors,
          label: artist.label,
          title: artist.name,
          subtitle: artist.meta,
          trailingIcon: Icons.play_arrow_rounded,
          trailingColor: c.accent,
          circle: true,
          onTap: () => ref.read(playerProvider.notifier).playTrack(artist.track),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: title),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 720 ? 2 : 1;
            const spacing = 10.0;
            final tileWidth =
                (constraints.maxWidth - spacing * (cols - 1)) / cols;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _GroupLabel(text: '歌单'),
                Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final playlist in items)
                      SizedBox(width: tileWidth, child: playlistTile(playlist)),
                  ],
                ),
                const SizedBox(height: 14),
                const _GroupLabel(text: '专辑'),
                Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final album in _demoAlbums)
                      SizedBox(width: tileWidth, child: albumTile(album)),
                  ],
                ),
                const SizedBox(height: 14),
                const _GroupLabel(text: '歌手'),
                Wrap(
                  spacing: spacing,
                  runSpacing: spacing,
                  children: [
                    for (final artist in _demoArtists)
                      SizedBox(width: tileWidth, child: artistTile(artist)),
                  ],
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: c.textSecondary,
        ),
      ),
    );
  }
}

class _CollectionTile extends StatelessWidget {
  const _CollectionTile({
    required this.colors,
    required this.label,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.circle = false,
    this.trailingIcon = Icons.chevron_right,
    this.trailingColor,
  });

  final List<Color> colors;
  final String label;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool circle;
  final IconData trailingIcon;
  final Color? trailingColor;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: title,
      borderRadius: BorderRadius.circular(ZtRadii.md),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(ZtRadii.md),
          border: Border.all(color: c.divider),
        ),
        child: Row(
          children: [
            CoverArt(
              colors: colors,
              label: label,
              size: 46,
              radius: circle ? 23.0 : ZtRadii.sm,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Icon(
                trailingIcon,
                size: 18,
                color: trailingColor ?? c.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 分类胶囊
// ---------------------------------------------------------------------------

class SearchCategoryChips extends StatefulWidget {
  const SearchCategoryChips({
    super.key,
    this.labels = _defaultChipLabels,
    this.initialIndex = 0,
    this.onSelected,
  });

  final List<String> labels;
  final int initialIndex;
  final ValueChanged<int>? onSelected;

  @override
  State<SearchCategoryChips> createState() => _SearchCategoryChipsState();
}

class _SearchCategoryChipsState extends State<SearchCategoryChips> {
  late int _selected;

  @override
  void initState() {
    super.initState();
    final lastIndex = widget.labels.length - 1;
    _selected = lastIndex < 0
        ? 0
        : widget.initialIndex.clamp(0, lastIndex).toInt();
  }

  void _pick(int index) {
    if (index != _selected) {
      setState(() => _selected = index);
    }
    widget.onSelected?.call(index);
  }

  Widget _chip(int index) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    final selected = index == _selected;
    return ZtPressable(
      onTap: () => _pick(index),
      semanticLabel: widget.labels[index],
      borderRadius: BorderRadius.circular(20),
      pressedScale: 0.95,
      child: AnimatedContainer(
        duration: duration,
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.accent : c.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? c.accent : c.divider),
        ),
        child: Text(
          widget.labels[index],
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.white : c.text,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < widget.labels.length; i++) _chip(i),
      ],
    );
  }
}
