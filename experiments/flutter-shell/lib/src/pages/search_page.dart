import 'dart:async' show Timer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_status.dart';
import '../features/search/search_extras.dart';
import '../models/models.dart';
import '../services/music_service.dart';
import '../state/account_providers.dart';
import '../state/music_service_availability.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.isMobile = false});

  final bool isMobile;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  static const Duration _debounceDuration = Duration(milliseconds: 350);

  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  int _requestSeq = 0;
  String _query = '';
  String _remoteQuery = '';
  List<ZtTrack> _remoteResults = const <ZtTrack>[];
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _search(String value) {
    _controller.text = value;
    _controller.selection = TextSelection.collapsed(offset: value.length);
    _onQueryChanged(value);
  }

  void _onQueryChanged(String value) {
    final bool available = ref.read(searchServiceAvailableProvider);
    final String trimmed = value.trim();
    _debounce?.cancel();
    _debounce = null;
    // 输入一变就作废在途请求，只接受最新一次请求的结果。
    _requestSeq++;
    setState(() {
      _query = value;
      if (available) {
        _remoteQuery = trimmed;
        _remoteResults = const <ZtTrack>[];
        _loading = trimmed.isNotEmpty;
        _error = null;
      }
    });
    if (!available || trimmed.isEmpty) return;
    _debounce = Timer(_debounceDuration, () {
      _debounce = null;
      _runSearch(trimmed);
    });
  }

  void _retrySearch() {
    final String trimmed = _query.trim();
    if (trimmed.isEmpty) return;
    _debounce?.cancel();
    _debounce = null;
    _runSearch(trimmed);
  }

  Future<void> _runSearch(String keywords) async {
    final int seq = ++_requestSeq;
    final MusicService service = ref.read(musicServiceProvider);
    setState(() {
      _remoteQuery = keywords;
      _remoteResults = const <ZtTrack>[];
      _loading = true;
      _error = null;
    });
    final ServiceResult<List<ZtTrack>> result = await service.searchSongs(keywords);
    if (!mounted || seq != _requestSeq) return;
    setState(() {
      _loading = false;
      if (result.ok) {
        _remoteResults = result.value ?? const <ZtTrack>[];
      } else {
        _error = result.error ?? '搜索失败';
      }
    });
  }

  List<Widget> _buildRemoteBody(ZtColors c) {
    if (_loading) {
      return const <Widget>[
        PlaylistStatus(
          kind: PlaylistStatusKind.loading,
          message: '正在搜索…',
          detail: '正在从网易云获取结果',
        ),
      ];
    }
    final String? error = _error;
    if (error != null) {
      return <Widget>[
        PlaylistStatus(
          kind: PlaylistStatusKind.error,
          message: '搜索失败',
          detail: error,
          onRetry: _retrySearch,
        ),
      ];
    }
    final List<ZtTrack> results = _remoteResults;
    if (results.isEmpty) {
      return <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 36),
          child: Center(
            child: Text(
              '没有找到与「$_remoteQuery」相关的内容',
              style: TextStyle(fontSize: 13, color: c.textSecondary),
            ),
          ),
        ),
      ];
    }
    return <Widget>[
      SearchBestMatchCard(track: results.first),
      const SizedBox(height: 14),
      const SearchCategoryChips(),
      const SizedBox(height: 12),
      SectionHeader(title: '搜索「$_remoteQuery」'),
      const SizedBox(height: 6),
      for (final ZtTrack t in results) TrackTile(track: t),
      const SizedBox(height: 16),
      SearchCollectionsSection(
        onOpen: (p) => ref.read(openedPlaylistProvider.notifier).state = p,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;
    final trimmed = _query.trim();
    final bool available = ref.watch(searchServiceAvailableProvider);
    final results = trimmed.isEmpty
        ? <ZtTrack>[]
        : ztTracks
            .where((t) => t.title.contains(trimmed) || t.artist.contains(trimmed))
            .toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '搜索', showBrand: widget.isMobile),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          onChanged: _onQueryChanged,
          style: TextStyle(fontSize: 14, color: c.text),
          cursorColor: c.accent,
          decoration: InputDecoration(
            hintText: '搜索歌曲、歌手、专辑或粘贴 BV 链接',
            hintStyle: TextStyle(fontSize: 13, color: c.textTertiary),
            prefixIcon: Icon(Icons.search, size: 20, color: c.textTertiary),
            filled: true,
            fillColor: c.surface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 18),
        if (trimmed.isEmpty) ...[
          SearchSuggestionPanel(onSelect: _search),
          const SizedBox(height: 18),
          const _ExploreCategories(),
        ] else if (available) ...[
          ..._buildRemoteBody(c),
        ] else if (results.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 36),
            child: Center(
              child: Text(
                '没有找到与「$trimmed」相关的歌曲',
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
            ),
          )
        else ...[
          SearchBestMatchCard(track: results.first),
          const SizedBox(height: 14),
          const SearchCategoryChips(),
          const SizedBox(height: 12),
          SectionHeader(title: '搜索「$trimmed」'),
          const SizedBox(height: 6),
          for (final t in results) TrackTile(track: t),
          const SizedBox(height: 16),
          SearchCollectionsSection(
            onOpen: (p) => ref.read(openedPlaylistProvider.notifier).state = p,
          ),
        ],
      ],
    );
  }
}

class _ExploreCategories extends StatelessWidget {
  const _ExploreCategories();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: '探索音乐'),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth > 560 ? 3 : 2;
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: ztSearchCategories.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 2.45,
              ),
              itemBuilder: (context, i) {
                final cat = ztSearchCategories[i];
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: cat.colors,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(cat.icon, size: 18, color: Colors.white),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(cat.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                            Text(cat.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 10, color: Colors.white.withValues(alpha: 0.78))),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }
}
