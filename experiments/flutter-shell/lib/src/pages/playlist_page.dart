import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/diagnostics/cover_preview.dart';
import '../features/playlist/playlist_action_sheet.dart';
import '../features/playlist/playlist_edit_modal.dart';
import '../features/playlist/playlist_hero.dart';
import '../features/playlist/playlist_sort_sheet.dart';
import '../features/playlist/playlist_status.dart';
import '../features/playlist/playlist_toolbar.dart';
import '../features/playlist/playlist_track_table.dart';
import '../models/models.dart';
import '../state/playlist_detail_providers.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';

class PlaylistPage extends ConsumerStatefulWidget {
  const PlaylistPage({
    super.key,
    required this.playlist,
    this.isMobile = false,
    this.onBack,
    this.recommendation = false,
  });

  final ZtPlaylist playlist;
  final bool isMobile;
  final VoidCallback? onBack;

  /// 推荐歌单详情（原仓库 detailType=recommendation）：隐藏网易云专属的收藏/操作面板。
  final bool recommendation;

  @override
  ConsumerState<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends ConsumerState<PlaylistPage> {
  String _sort = '默认排序';
  bool _selecting = false;
  String _query = '';

  /// 编辑弹窗（`applyTo`）的结果，作用于当前展示的歌单（真实详情或传入的演示数据）。
  /// 歌单切换 / 真实详情到达时清空。
  ZtPlaylist? _edited;

  @override
  void initState() {
    super.initState();
    _scheduleLoad();
  }

  @override
  void didUpdateWidget(covariant PlaylistPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlist != widget.playlist) _edited = null;
    if (oldWidget.playlist.id != widget.playlist.id) _scheduleLoad();
  }

  /// 真实核可用时按当前 `playlist.id` 拉取完整详情；不可用时不触碰 provider。
  void _scheduleLoad() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(playlistServiceAvailableProvider)) return;
      ref.read(playlistDetailProvider.notifier).load(widget.playlist.id);
    });
  }

  /// 当前 id 对应的基础歌单：真实详情优先，否则回退传入的 [PlaylistPage.playlist]。
  ZtPlaylist _basePlaylist() {
    final bool available = ref.read(playlistServiceAvailableProvider);
    final PlaylistDetailState detailState = ref.read(playlistDetailProvider);
    if (available &&
        detailState.id == widget.playlist.id &&
        detailState.detail != null) {
      return detailState.detail!;
    }
    return widget.playlist;
  }

  int _durationSeconds(String value) {
    final parts = value.split(':');
    if (parts.length != 2) return 0;
    final m = int.tryParse(parts[0]) ?? 0;
    final s = int.tryParse(parts[1]) ?? 0;
    return m * 60 + s;
  }

  /// 对应 `playlist-hero-content.ts` 的 `heroDurationText`：满一小时说「N 小时 M 分钟」。
  String _durationText(List<ZtTrack> tracks) {
    final seconds =
        tracks.fold<int>(0, (sum, track) => sum + _durationSeconds(track.duration));
    final minutes = (seconds / 60).round();
    if (minutes <= 0) return '';
    return minutes >= 60
        ? '${minutes ~/ 60} 小时 ${minutes % 60} 分钟'
        : '$minutes 分钟';
  }

  List<ZtTrack> _sortedTracks(ZtPlaylist playlist) {
    final tracks = List<ZtTrack>.of(playlist.tracks);
    switch (_sort) {
      case '按歌名':
        tracks.sort((a, b) => a.title.compareTo(b.title));
      case '按歌手':
        tracks.sort((a, b) => a.artist.compareTo(b.artist));
      case '按专辑':
        tracks.sort((a, b) => a.album.compareTo(b.album));
      case '按时长':
        tracks.sort((a, b) => _durationSeconds(a.duration).compareTo(_durationSeconds(b.duration)));
      case '按添加时间':
        // 演示数据没有真实时间戳，倒序近似「最近添加」。
        return tracks.reversed.toList();
      default:
        break;
    }
    return tracks;
  }

  /// 对应 `playlist-sort.ts` 的 `filterPlaylistTracks`：只搜已加载的曲目。
  List<ZtTrack> _filterTracks(List<ZtTrack> tracks) {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return tracks;
    return tracks
        .where((track) =>
            track.title.toLowerCase().contains(query) ||
            track.artist.toLowerCase().contains(query) ||
            track.album.toLowerCase().contains(query))
        .toList();
  }

  Future<void> _pickSort() async {
    final picked = await showPlaylistSortSheet(context, current: _sort);
    if (picked != null && mounted) setState(() => _sort = picked);
  }

  Future<void> _edit() async {
    final ZtPlaylist current = _edited ?? _basePlaylist();
    final result = await showPlaylistEditDialog(context, playlist: current);
    if (result != null && mounted) {
      final ZtPlaylist base = _basePlaylist();
      setState(() => _edited = result.applyTo(base));
    }
  }

  void _tip(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final mobile = widget.isMobile;

    final bool available = ref.watch(playlistServiceAvailableProvider);
    final PlaylistDetailState detailState = ref.watch(playlistDetailProvider);
    ref.listen<PlaylistDetailState>(playlistDetailProvider, (prev, next) {
      if (next.id == widget.playlist.id &&
          next.detail != null &&
          !identical(next.detail, prev?.detail)) {
        _edited = null;
      }
    });
    ref.listen<bool>(playlistServiceAvailableProvider, (prev, next) {
      if (next && prev != true) _scheduleLoad();
    });

    final String playlistId = widget.playlist.id;
    final bool matches = available && detailState.id == playlistId;
    final bool loadingDetail =
        matches && detailState.loading && detailState.detail == null;
    final bool detailFailed = matches &&
        detailState.loaded &&
        !detailState.loading &&
        detailState.error != null &&
        detailState.detail == null;
    final ZtPlaylist base = matches && detailState.detail != null
        ? detailState.detail!
        : widget.playlist;
    final playlist = _edited ?? base;
    final sorted = _sortedTracks(playlist);
    final visible = _filterTracks(sorted);

    final currentId = ref.watch(playerProvider.select((s) => s.track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    // 原版 heroPlayback：当前曲目属于本歌单时主按钮变成「暂停 / 继续」，否则是「播放全部」。
    final containsCurrent =
        playlist.tracks.any((track) => track.id == currentId);
    final pressed = containsCurrent && playing;

    final int total = playlist.trackCount > 0 ? playlist.trackCount : sorted.length;
    final String durationText = _durationText(sorted);
    final List<String> meta = <String>[
      if (playlist.subtitle.isNotEmpty) playlist.subtitle,
      '$total 首',
      if (durationText.isNotEmpty) durationText,
    ];

    // 报头铺满内容盒（左右内缩由报头自己做），正文按 44 gutter 内缩与报头文字对齐。
    final double inset = ztEditorialInset(mobile: mobile);

    final List<Widget> body = <Widget>[
      if (loadingDetail)
        const PlaylistStatus(
          kind: PlaylistStatusKind.loading,
          message: '正在加载歌单详情',
          detail: '正在从网易云获取歌曲列表',
        )
      else ...[
        if (detailFailed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '歌单详情加载失败，显示演示数据（${detailState.error}）',
              style: TextStyle(fontSize: 11, color: c.textTertiary),
            ),
          ),
        if (sorted.isEmpty)
          const PlaylistStatus(
            kind: PlaylistStatusKind.empty,
            message: '歌单里还没有歌曲',
            detail: '可以在资料库新建歌单或把喜欢的歌添加进来',
          )
        else ...[
          PlaylistToolbar(
            trackCount: sorted.length,
            visibleCount: visible.length,
            sortLabel: _sort,
            selecting: _selecting,
            onSort: _pickSort,
            onEdit: _edit,
            onAddSongs: () => _tip('添加歌曲（演示）'),
            onSelectMode: (selecting) => setState(() => _selecting = selecting),
            onDelete: () => _tip('已删除所选歌曲（演示）'),
            onSearchChanged: (query) => setState(() => _query = query),
          ),
          const SizedBox(height: 14),
          if (visible.isEmpty)
            const _NoMatchRow()
          else
            PlaylistTrackTable(tracks: visible, mobile: mobile),
        ],
      ],
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(ztPagePaddingX(mobile: mobile), 0,
          ztPagePaddingX(mobile: mobile), 28),
      children: [
        PlaylistHero(
          title: playlist.name,
          coverColors: playlist.coverColors,
          coverLabel: playlist.coverLabel,
          meta: meta,
          compact: mobile,
          playLabel: pressed ? '暂停' : '播放全部',
          playEnabled: visible.isNotEmpty || containsCurrent,
          shuffleEnabled: visible.isNotEmpty,
          onPlay: () {
            if (pressed) {
              ref.read(playerProvider.notifier).togglePlay();
              return;
            }
            if (visible.isNotEmpty) {
              ref.read(playerProvider.notifier).playTrack(visible.first);
            }
          },
          onShuffle: () {
            if (visible.isEmpty) return;
            final shuffled = List<ZtTrack>.of(visible)..shuffle();
            ref.read(playerProvider.notifier).playTrack(shuffled.first);
          },
          onMore: widget.recommendation
              ? null
              : () => showPlaylistActionSheet(context, playlist: playlist),
          onBack: widget.onBack,
          onCover: playlist.tracks.isEmpty
              ? null
              : () => showCoverPreview(context, track: playlist.tracks.first),
        ),
        const SizedBox(height: 18),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: body,
          ),
        ),
      ],
    );
  }
}

/// 搜索无结果时对应原版 `.track-empty-row`：居中的一行说明，不另起卡片。
class _NoMatchRow extends StatelessWidget {
  const _NoMatchRow();

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 56),
      alignment: Alignment.center,
      child: Text(
        '没有匹配的歌曲',
        style: TextStyle(fontSize: 13, color: c.textSecondary),
      ),
    );
  }
}
