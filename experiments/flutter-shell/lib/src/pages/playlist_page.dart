import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/diagnostics/cover_preview.dart';
import '../features/playlist/playlist_action_sheet.dart';
import '../features/playlist/playlist_dialogs.dart';
import '../features/playlist/playlist_edit_modal.dart';
import '../features/playlist/playlist_hero.dart';
import '../features/playlist/playlist_sort_sheet.dart';
import '../features/playlist/playlist_status.dart';
import '../features/playlist/playlist_toolbar.dart';
import '../features/playlist/playlist_track_table.dart';
import '../models/models.dart';
import '../state/playlist_actions_providers.dart';
import '../state/playlist_detail_providers.dart';
import '../state/playlist_write_providers.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';

/// 网易云歌单 id 恒为数字；演示歌单（`liked` / `daily` / `radar`…）与测试里的
/// 假 id（`real-pl-1`）都不匹配，据此把写请求挡在真实歌单里。
final RegExp _numericIdPattern = RegExp(r'^\d+$');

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

  /// 多选模式下勾中的曲目 id（只有真实歌单会用到，见 [_isRealPlaylist]）。
  final Set<String> _selected = <String>{};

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
    if (oldWidget.playlist.id != widget.playlist.id) {
      _selected.clear();
      _scheduleLoad();
    }
  }

  /// 当前展示的是不是**真实**网易云歌单：核可用 + 数字 id + 详情已从服务端取回。
  ///
  /// 只有这个条件成立才发写请求；演示歌单、详情加载失败回退、以及测试里用的
  /// 假 id（`real-pl-1`）都保持原来的本地/演示行为，一个请求都不发。
  bool get _isRealPlaylist {
    if (!ref.read(playlistServiceAvailableProvider)) return false;
    if (!ref.read(playlistActionsAvailableProvider)) return false;
    if (!_numericIdPattern.hasMatch(widget.playlist.id)) return false;
    final PlaylistDetailState state = ref.read(playlistDetailProvider);
    return state.detail != null && state.id == widget.playlist.id;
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

  /// 编辑歌单：真实歌单按 diff 发改名 / 改简介两个请求，演示歌单只改本地状态。
  ///
  /// 两个端点是分开的，可能一个成一个败——成了的那个字段照样并回本地展示（服务端
  /// 已经是新值），失败的原样保留并提示，不假装保存成功。全部失败时本地不动。
  ///
  /// 已知偏差：`ZtPlaylist` 没有独立的简介字段，编辑弹窗回填的是 `subtitle`
  /// （真实详情里是「N 首 · 创建者」），所以只有用户**动过**简介那栏才会发
  /// `/playlist/desc/update`，没动就不覆盖服务端原简介。要彻底对齐需要给
  /// 模型补 `description`（映射 `/playlist/detail` 的 `playlist.description`）。
  Future<void> _edit() async {
    final ZtPlaylist current = _edited ?? _basePlaylist();
    final result = await showPlaylistEditDialog(context, playlist: current);
    if (result == null || !mounted) return;

    if (!_isRealPlaylist) {
      setState(() => _edited = result.applyTo(_basePlaylist()));
      return;
    }

    final ZtPlaylist base = _basePlaylist();
    final PlaylistWriteActions actions = ref.read(playlistWriteActionsProvider);
    final List<String> failures = <String>[];
    bool renamed = false;
    bool descSaved = false;

    if (result.nameChanged) {
      final ActionResult r = await actions.rename(base.id, result.name);
      if (r.ok) {
        renamed = true;
      } else {
        failures.add(r.error ?? '重命名歌单失败');
      }
    }
    if (result.descriptionChanged) {
      final ActionResult r = await actions.updateDesc(base.id, result.description);
      if (r.ok) {
        descSaved = true;
      } else {
        failures.add(r.error ?? '更新歌单简介失败');
      }
    }
    if (!mounted) return;

    // 什么都没改：不发请求，也不弹提示，行为与演示路径一致（本地并回同样的值）。
    if (!renamed && !descSaved) {
      if (failures.isEmpty) {
        setState(() => _edited = result.applyTo(_basePlaylist()));
        return;
      }
      _tip(failures.join('；'));
      return;
    }

    // 成功的那一项先并回本地；服务端真值随后由写操作的强制重拉覆盖。
    final ZtPlaylist latest = _basePlaylist();
    setState(() {
      _edited = _withFields(
        latest,
        name: renamed ? result.name : null,
        subtitle: descSaved ? result.description : null,
      );
    });
    _tip(failures.isEmpty ? '已保存' : '部分未保存：${failures.join('；')}');
  }

  /// 删除整个歌单（真实接口，不可逆）：确认 → 删除 → 退回资料库。
  Future<void> _deletePlaylist() async {
    final ZtPlaylist current = _edited ?? _basePlaylist();
    final bool confirmed = await showDeleteConfirmDialog(
      context,
      title: '删除歌单',
      message: '确定删除「${current.name}」吗？删除后无法恢复。',
    );
    if (!confirmed || !mounted) return;

    final ActionResult result =
        await ref.read(playlistWriteActionsProvider).delete(current.id);
    if (!mounted) return;
    if (!result.ok) {
      _tip(result.error ?? '删除歌单失败');
      return;
    }
    _tip('已删除歌单');
    // 宿主页面（资料库 / 外壳）用 onBack 收掉详情页；没有 onBack 时自己清状态。
    final VoidCallback? onBack = widget.onBack;
    if (onBack != null) {
      onBack();
    } else {
      ref.read(openedPlaylistProvider.notifier).state = null;
      ref.read(activeViewProvider.notifier).state = ZtView.library;
    }
  }

  /// 删除多选勾中的歌曲：真实歌单走 `/playlist/tracks` `op=del`，演示歌单只提示。
  Future<void> _removeSelected() async {
    if (!_isRealPlaylist) {
      _tip('已删除所选歌曲（演示）');
      return;
    }
    final List<String> ids = _selected.toList(growable: false);
    if (ids.isEmpty) {
      _tip('先点歌曲行选中，再删除');
      return;
    }
    final ZtPlaylist current = _edited ?? _basePlaylist();
    final ActionResult result = await ref
        .read(playlistWriteActionsProvider)
        .removeTracks(current.id, ids);
    if (!mounted) return;
    if (!result.ok) {
      _tip(result.error ?? '移除歌曲失败');
      return;
    }
    setState(() => _selected.clear());
    _tip('已移除 ${ids.length} 首歌曲');
  }

  void _toggleSelected(String trackId) {
    setState(() {
      if (!_selected.remove(trackId)) _selected.add(trackId);
    });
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
        // 曲目列表换了一批，勾选的 id 未必还在里面，退回未选。
        _selected.clear();
      }
    });
    ref.listen<bool>(playlistServiceAvailableProvider, (prev, next) {
      if (next && prev != true) _scheduleLoad();
    });

    final String playlistId = widget.playlist.id;
    final bool real = _isRealPlaylist;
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
            onSelectMode: (selecting) => setState(() {
              _selecting = selecting;
              if (!selecting) _selected.clear();
            }),
            onDelete: _removeSelected,
            onSearchChanged: (query) => setState(() => _query = query),
          ),
          const SizedBox(height: 14),
          // 曲目行本身不带勾选框（`PlaylistTrackTable` 没这个形态），多选时用一行
          // 小字说明点行即选中，并给出已选数量，避免出现「点了没反应」的死控件。
          if (_selecting && real)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _selected.isEmpty
                    ? '多选模式：点歌曲行选中，再点取消'
                    : '已选 ${_selected.length} 首',
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          if (visible.isEmpty)
            const _NoMatchRow()
          else
            PlaylistTrackTable(
              tracks: visible,
              mobile: mobile,
              onTapTrack: (_selecting && real)
                  ? (ZtTrack track) => _toggleSelected(track.id)
                  : null,
            ),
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
              ref.read(playerProvider.notifier).playQueue(visible);
            }
          },
          onShuffle: () {
            if (visible.isEmpty) return;
            final shuffled = List<ZtTrack>.of(visible)..shuffle();
            ref.read(playerProvider.notifier).playQueue(shuffled);
          },
          onMore: widget.recommendation
              ? null
              : () {
                  // 真实歌单把「重命名 / 删除」交给页面走接口；演示歌单传 null，
                  // 面板保持原来的本地提示。
                  showPlaylistActionSheet(
                    context,
                    playlist: playlist,
                    onRename: real ? _edit : null,
                    onDeletePlaylist: real ? _deletePlaylist : null,
                  );
                },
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

/// 只替换名称 / 副标题（简介）两个字段，其余照 [playlist] 带过去。
///
/// 编辑弹窗的 `ZtPlaylistEdit.applyTo` 会同时并回名称与简介，而真实接口是两条独立
/// 请求、可能只成一条，所以这里按字段单独并回；传 null 表示「这项没改/没成功」。
ZtPlaylist _withFields(
  ZtPlaylist playlist, {
  String? name,
  String? subtitle,
}) {
  return ZtPlaylist(
    id: playlist.id,
    name: name ?? playlist.name,
    subtitle: subtitle ?? playlist.subtitle,
    trackCount: playlist.trackCount,
    coverColors: playlist.coverColors,
    coverLabel: playlist.coverLabel,
    tracks: playlist.tracks,
  );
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
