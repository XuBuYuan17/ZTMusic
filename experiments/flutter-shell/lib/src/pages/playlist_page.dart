import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/diagnostics/cover_preview.dart';
import '../features/playlist/playlist_action_sheet.dart';
import '../features/playlist/playlist_edit_modal.dart';
import '../features/playlist/playlist_sort_sheet.dart';
import '../features/playlist/playlist_status.dart';
import '../features/playlist/playlist_toolbar.dart';
import '../features/playlist/playlist_track_table.dart';
import '../models/models.dart';
import '../state/playlist_detail_providers.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';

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
    final pad = mobile ? 16.0 : 8.0;
    final coverSize = mobile ? 96.0 : 132.0;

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
    final tracks = _sortedTracks(playlist);

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, mobile ? 10 : 8, pad, 28),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.onBack != null)
              Padding(
                padding: const EdgeInsets.only(right: 4, top: 2),
                child: ZtPressable(
                  pressedScale: 0.88,
                  semanticLabel: '返回',
                  onTap: widget.onBack,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.arrow_back, size: 22, color: c.text),
                  ),
                ),
              ),
            ZtPressable(
              pressedScale: 0.97,
              semanticLabel: '查看封面',
              onTap: playlist.tracks.isEmpty
                  ? null
                  : () => showCoverPreview(context, track: playlist.tracks.first),
              child: CoverArt(
                colors: playlist.coverColors,
                label: playlist.coverLabel,
                size: coverSize,
                radius: ZtRadii.poster,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          playlist.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: mobile ? 20 : 24,
                              fontWeight: FontWeight.w800,
                              color: c.text),
                        ),
                      ),
                      if (!widget.recommendation)
                        ZtPressable(
                          pressedScale: 0.88,
                          semanticLabel: '歌单操作',
                          onTap: () => showPlaylistActionSheet(context, playlist: playlist),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.more_horiz, size: 22, color: c.textSecondary),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(playlist.subtitle, style: TextStyle(fontSize: 12, color: c.textSecondary)),
                  const SizedBox(height: 2),
                  Text('${playlist.trackCount} 首歌曲',
                      style: TextStyle(fontSize: 12, color: c.textTertiary)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: c.accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          minimumSize: const Size(0, 36),
                        ),
                        onPressed: tracks.isEmpty
                            ? null
                            : () => ref.read(playerProvider.notifier).playTrack(tracks.first),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: const Text('播放全部', style: TextStyle(fontSize: 13)),
                      ),
                      if (!widget.recommendation)
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            minimumSize: const Size(0, 36),
                          ),
                          onPressed: () {},
                          child: const Text('收藏', style: TextStyle(fontSize: 13)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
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
          if (tracks.isEmpty)
            const PlaylistStatus(
              kind: PlaylistStatusKind.empty,
              message: '歌单里还没有歌曲',
              detail: '可以在资料库新建歌单或把喜欢的歌添加进来',
            )
          else ...[
            PlaylistToolbar(
              trackCount: tracks.length,
              sortLabel: _sort,
              selecting: _selecting,
              onSort: _pickSort,
              onEdit: _edit,
              onAddSongs: () => _tip('添加歌曲（演示）'),
              onSelectMode: (selecting) => setState(() => _selecting = selecting),
              onDelete: () => _tip('已删除所选歌曲（演示）'),
            ),
            const SizedBox(height: 8),
            SectionHeader(
              title: _selecting ? '多选模式 · 歌曲 ${tracks.length} 首' : '歌曲 ${tracks.length} 首',
            ),
            const SizedBox(height: 6),
            PlaylistTrackTable(tracks: tracks, mobile: mobile),
          ],
        ],
      ],
    );
  }
}
