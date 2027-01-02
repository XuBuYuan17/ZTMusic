import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/diagnostics/cover_preview.dart';
import '../features/playlist/playlist_action_sheet.dart';
import '../features/playlist/playlist_copy.dart';
import '../features/playlist/playlist_dialogs.dart';
import '../features/playlist/playlist_edit_modal.dart';
import '../features/playlist/playlist_hero.dart';
import '../features/playlist/playlist_sort.dart';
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
  /// 排序键 / 方向，对照 DEV `PlaylistPage.svelte` 的 `trackSort` / `trackSortDir`：
  /// 默认「加入时间 / 最新优先」。搜索只过滤已加载的曲目。
  PlaylistSortKey _sort = PlaylistSortKey.added;
  PlaylistSortDir _direction = PlaylistSortDir.desc;
  String _query = '';
  bool _selecting = false;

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
      // 换资源：取默认的搜索 / 排序，绝不继承上一个歌单的筛选
      // （对照 DEV `recallPlaylistView` 缺省值 `added / desc / ''`）。
      _sort = PlaylistSortKey.added;
      _direction = PlaylistSortDir.desc;
      _query = '';
      _selecting = false;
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

  /// 对应 `playlist-hero-content.ts` 的 `heroDurationText`：满一小时说「N 小时 M 分钟」。
  String _durationText(List<ZtTrack> tracks) {
    final seconds = tracks.fold<int>(
        0, (sum, track) => sum + playlistDurationSeconds(track.duration));
    final minutes = (seconds / 60).round();
    if (minutes <= 0) return '';
    return minutes >= 60
        ? '${minutes ~/ 60} 小时 ${minutes % 60} 分钟'
        : '$minutes 分钟';
  }

  /// 换排序键（对照 DEV `setSort`）：不同键按语义重置方向——歌曲 / 歌手升序，
  /// 加入时间 / 时长降序。同键在工具栏下拉里不回调（DEV `pickSort` 同一键不动），
  /// 排序面板里同键也不重置方向（DEV `PlaylistSortSheet` 只在键不同的时候转发 setSort）。
  void _applySortKey(PlaylistSortKey picked) {
    if (picked == _sort) return;
    setState(() {
      _sort = picked;
      _direction =
          picked == PlaylistSortKey.title || picked == PlaylistSortKey.artist
              ? PlaylistSortDir.asc
              : PlaylistSortDir.desc;
    });
  }

  void _flipDirection() {
    setState(() {
      _direction = _direction == PlaylistSortDir.asc
          ? PlaylistSortDir.desc
          : PlaylistSortDir.asc;
    });
  }

  /// 手持端底部排序面板（对照 DEV `onOpenSortSheet` + `PlaylistSortSheet`）：
  /// 面板里的改动即时生效，关闭由面板自己的「完成」/ 遮罩 / 返回键负责。
  Future<void> _openSortSheet() async {
    await showPlaylistSortSheet(
      context,
      sort: _sort,
      direction: _direction,
      onSort: (PlaylistSortKey picked) {
        if (!mounted) return;
        _applySortKey(picked);
      },
      onDirection: (PlaylistSortDir direction) {
        if (!mounted) return;
        setState(() => _direction = direction);
      },
    );
  }

  /// 点击曲目行：整张可见列表入列并从这一首起播（DEV `onPlayTrack(id, visibleTracks)`）。
  void _playFromList(List<ZtTrack> visible, ZtTrack track) {
    final int index =
        visible.indexWhere((ZtTrack item) => item.id == track.id);
    final PlayerController player = ref.read(playerProvider.notifier);
    if (index >= 0) {
      player.playQueue(visible, startIndex: index);
    } else {
      player.playTrack(track);
    }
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

    // 排序 → 过滤，只作用于已加载曲目（对照 DEV `sortedTracks` / `visibleTracks`）。
    final sorted = sortPlaylistTracks(playlist.tracks, _sort, _direction);
    final visible = filterPlaylistTracks(sorted, _query);
    // 详情接口目前一次返回全部曲目：没有分页，hasMore 恒为 false
    // （分页 / 追加加载是待补的能力，见报告）。
    const bool hasMore = false;
    final int loadedCount = sorted.length;
    final String emptyText = playlistEmptyText(
      loadedCount: loadedCount,
      hasMore: hasMore,
    );
    final String countLabel = playlistCountLabel(
      visibleCount: visible.length,
      loadedCount: loadedCount,
      hasMore: hasMore,
    );

    final currentId = ref.watch(playerProvider.select((s) => s.track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    // 原版 heroPlayback：当前曲目属于本歌单时主按钮变成「暂停 / 继续」，否则是「播放全部」。
    final containsCurrent =
        playlist.tracks.any((track) => track.id == currentId);
    final playback = playlistHeroPlayback(
      containsCurrentTrack: containsCurrent,
      playing: playing,
      visibleCount: visible.length,
      compact: mobile,
    );

    final int total = playlist.trackCount > 0 ? playlist.trackCount : sorted.length;
    final String durationText = _durationText(sorted);
    final List<String> meta = <String>[
      if (playlist.subtitle.isNotEmpty) playlist.subtitle,
      '$total 首',
      if (durationText.isNotEmpty) durationText,
    ];

    // 报头铺满内容盒（左右内缩由报头自己做），正文按 44 gutter 内缩与报头文字对齐。
    final double inset = ztEditorialInset(mobile: mobile);

    final List<Widget> body;
    if (loadingDetail) {
      // 对照 DEV initial-loading：状态条 + 曲目骨架表；报头同时显示骨架。
      body = const <Widget>[
        PlaylistStatus(kind: PlaylistStatusKind.loading),
        SizedBox(height: 14),
        PlaylistTrackTable(tracks: <ZtTrack>[], skeleton: true),
      ];
    } else {
      body = <Widget>[
        if (detailFailed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '歌单详情加载失败，显示演示数据（${detailState.error}）',
              style: TextStyle(fontSize: 11, color: c.textTertiary),
            ),
          ),
        PlaylistToolbar(
          // 换歌单时重置搜索框（排序 / 搜索值由页面持有，搜索文本在组件内部）。
          key: ValueKey<String>('playlist-toolbar-$playlistId'),
          trackCount: loadedCount,
          visibleCount: visible.length,
          sort: _sort,
          direction: _direction,
          countLabel: countLabel,
          mobile: mobile,
          selecting: _selecting,
          onPickSort: _applySortKey,
          onFlipDirection: _flipDirection,
          onOpenSortSheet: _openSortSheet,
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
        PlaylistTrackTable(
          tracks: visible,
          mobile: mobile,
          emptyText: emptyText,
          selectedIds: _selected,
          onTapTrack: (_selecting && real)
              ? (ZtTrack track) => _toggleSelected(track.id)
              : (ZtTrack track) => _playFromList(visible, track),
        ),
      ];
    }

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
          loading: loadingDetail,
          playLabel: playback.label,
          playEnabled: !playback.disabled,
          shuffleEnabled: visible.isNotEmpty,
          onPlay: () {
            if (playback.toggle) {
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
