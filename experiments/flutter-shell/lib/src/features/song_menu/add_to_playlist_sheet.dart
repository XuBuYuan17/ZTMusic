import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../state/playlist_actions_providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../playlist/playlist_dialogs.dart';

/// 底部「添加到歌单」面板，对照 Tauri 版 `SongPlaylistPanel.svelte` 的 add 模式。
///
/// 两条路径按 [playlistActionsAvailableProvider] 分流：
/// * 核可用（Rust 核暴露 `zt_core_api_request`）：打开面板后拉真实 `/user/playlist`，
///   点行调 `/playlist/tracks` 加歌，「新建歌单」调 `/playlist/create` 再补一次加歌；
///   过滤掉别人创建的歌单与「我喜欢的音乐」（`specialType == 5`，加歌得走 `/like`），
///   与原实现的 `isEditablePlaylist` 一致。
/// * 核不可用：完全保持演示行为——列 `ztPlaylists`、点击只在本面板内勾选
///   「已添加」、新建歌单本地追加，不改动 `ztPlaylists`、不发任何请求。
Future<void> showAddToPlaylistSheet(
  BuildContext context, {
  required ZtTrack track,
}) async {
  final reduced = ZtMotion.reduced(context);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    sheetAnimationStyle: AnimationStyle(duration: reduced ? Duration.zero : ZtMotion.medium),
    builder: (sheetContext) {
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.8;
      // heightFactor: 1 让面板高度贴合内容，宽屏下限制最大宽度并居中。
      return Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
          child: _AddToPlaylistSheet(track: track),
        ),
      );
    },
  );
}

/// 面板内的一行歌单（`added` 只在本次打开期间有效）。
class _Entry {
  _Entry(this.playlist, {this.added = false});

  final ZtPlaylist playlist;
  bool added;
}

class _AddToPlaylistSheet extends ConsumerStatefulWidget {
  const _AddToPlaylistSheet({required this.track});

  final ZtTrack track;

  @override
  ConsumerState<_AddToPlaylistSheet> createState() =>
      _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends ConsumerState<_AddToPlaylistSheet> {
  static const _newCoverColors = [Color(0xFF7A6CF0), Color(0xFF241C4E)];

  /// 演示路径的行（`added` 只在本次打开期间有效）。
  late final List<_Entry> _entries;

  /// 真实路径：本次打开期间已经加成功的歌单 id。
  final Set<String> _added = <String>{};

  /// 真实路径：本轮新建的歌单。服务端列表刷新前先在顶部占位，刷新回来后让位给
  /// 服务端那份（带真实曲目数）。
  final List<ZtPlaylist> _created = <ZtPlaylist>[];

  /// 正在加歌的歌单 id；非空期间其余行都不接受点击（对照原面板的 disabled）。
  String? _busyId;

  /// 正在走「新建歌单 → 加歌」两步。
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _entries = [
      for (final playlist in ztPlaylists)
        _Entry(
          playlist,
          added: playlist.id == 'liked' && widget.track.liked,
        ),
    ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(playlistActionsAvailableProvider)) return;
      ref.read(myPlaylistsProvider.notifier).load();
    });
  }

  void _tip(String text) {
    final c = ZtColors.of(context);
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text, style: TextStyle(fontSize: 13, color: c.text)),
          backgroundColor: c.elevated,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ZtRadii.md),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _toggle(_Entry entry) {
    final added = !entry.added;
    setState(() => entry.added = added);
    _tip(added
        ? '已添加到「${entry.playlist.name}」（演示）'
        : '已从「${entry.playlist.name}」移除（演示）');
  }

  Future<void> _createPlaylist() async {
    final name = await showCreatePlaylistDialog(context);
    if (!mounted || name == null) return;
    final label = name.isEmpty ? '歌' : String.fromCharCode(name.runes.first);
    final playlist = ZtPlaylist(
      id: 'demo-new-${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      subtitle: '刚刚创建',
      trackCount: 1,
      coverColors: _newCoverColors,
      coverLabel: label,
      tracks: [widget.track],
    );
    setState(() => _entries.insert(0, _Entry(playlist, added: true)));
    _tip('已创建「$name」并添加（演示）');
  }

  // ── 真实路径（核可用）────────────────────────────────────────────

  void _retryLoad() {
    ref.read(myPlaylistsProvider.notifier).retry();
  }

  /// 把曲目加进 [playlist]：一次只允许一个在途，成功后标「已添加」并提示。
  Future<void> _add(ZtPlaylist playlist) async {
    if (_busyId != null || _added.contains(playlist.id)) return;
    setState(() => _busyId = playlist.id);
    final ActionResult result =
        await ref.read(playlistActionsProvider).addTrack(widget.track, playlist);
    if (!mounted) return;
    setState(() {
      _busyId = null;
      if (result.ok) _added.add(playlist.id);
    });
    _tip(result.ok
        ? '已添加到「${playlist.name}」'
        : result.error ?? '添加到歌单失败');
  }

  /// 新建歌单并把当前曲目加进去。建单成功、加歌失败时也要把新歌单显示出来。
  Future<void> _createAndAdd() async {
    if (_creating) return;
    final name = await showCreatePlaylistDialog(context);
    if (!mounted || name == null) return;
    final title = name.trim();
    if (title.isEmpty) return;
    setState(() => _creating = true);
    final ActionResult result =
        await ref.read(playlistActionsProvider).createAndAdd(title, widget.track);
    if (!mounted) return;
    setState(() {
      _creating = false;
      final id = result.playlistId;
      if (id != null && _created.every((playlist) => playlist.id != id)) {
        _created.add(_draftPlaylist(id, title));
      }
      if (result.ok && id != null) _added.add(id);
    });
    _tip(result.ok
        ? '已创建「$title」并添加'
        : result.error ?? '新建歌单失败');
  }

  /// 新建成功但服务端列表还没带回这首歌单时的占位行。
  ZtPlaylist _draftPlaylist(String id, String name) {
    final label = name.isEmpty ? '歌' : String.fromCharCode(name.runes.first);
    return ZtPlaylist(
      id: id,
      name: name,
      subtitle: '刚刚创建',
      trackCount: 1,
      coverColors: _newCoverColors,
      coverLabel: label,
      tracks: const <ZtTrack>[],
    );
  }

  /// 服务端歌单 + 还没同步回来的新建歌单（后者排在前，被服务端结果取代后自动消失）。
  List<ZtPlaylist> _livePlaylists(List<ZtPlaylist> fromServer) {
    if (_created.isEmpty) return fromServer;
    final served = <String>{for (final playlist in fromServer) playlist.id};
    return <ZtPlaylist>[
      for (final playlist in _created)
        if (!served.contains(playlist.id)) playlist,
      ...fromServer,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final track = widget.track;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final live = ref.watch(playlistActionsAvailableProvider);

    return _SheetPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 8, 10),
            child: Row(
              children: [
                CoverArt(
                  colors: track.coverColors,
                  label: track.coverLabel,
                  size: 42,
                  radius: ZtRadii.sm,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '添加到歌单',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${track.title} · ${track.artist}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ZtPressable(
                  onTap: () => Navigator.of(context).pop(),
                  semanticLabel: '关闭添加到歌单',
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  hoverColor: c.hover,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: c.divider),
          Flexible(
            child: live ? _buildLiveList(bottomInset) : _buildDemoList(bottomInset),
          ),
        ],
      ),
    );
  }

  /// 演示路径：`ztPlaylists` + 面板内本地勾选。
  Widget _buildDemoList(double bottomInset) {
    return ListView.builder(
      primary: false,
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(8, 8, 8, 12 + bottomInset),
      itemCount: _entries.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return _NewPlaylistRow(onTap: _createPlaylist);
        }
        final entry = _entries[index - 1];
        return _PlaylistRow(
          playlist: entry.playlist,
          added: entry.added,
          onTap: () => _toggle(entry),
        );
      },
    );
  }

  /// 真实路径：`/user/playlist` 的可写入歌单 + 加载/失败/空态行。
  Widget _buildLiveList(double bottomInset) {
    final MyPlaylistsState state = ref.watch(myPlaylistsProvider);
    final rows = <Widget>[
      _NewPlaylistRow(onTap: _creating ? null : _createAndAdd, busy: _creating),
    ];
    // 首次加载才占一整行；已有列表时后台重拉不打断阅读。
    final loading = state.loading && state.playlists.isEmpty && _created.isEmpty;
    if (loading) {
      rows.add(const _StatusRow(text: '正在加载歌单…', busy: true));
    }
    final List<ZtPlaylist> playlists = _livePlaylists(state.playlists);
    for (final playlist in playlists) {
      rows.add(_PlaylistRow(
        playlist: playlist,
        added: _added.contains(playlist.id),
        busy: _busyId == playlist.id,
        meta: '${playlist.trackCount} 首',
        onTap: () => _add(playlist),
      ));
    }
    if (!loading && state.error != null) {
      rows.add(_StatusRow(text: state.error!, onRetry: _retryLoad));
    } else if (!loading &&
        state.loaded &&
        playlists.isEmpty &&
        state.error == null) {
      rows.add(const _StatusRow(text: '没有可用歌单'));
    }
    return ListView(
      primary: false,
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(8, 8, 8, 12 + bottomInset),
      children: rows,
    );
  }
}

class _NewPlaylistRow extends StatelessWidget {
  const _NewPlaylistRow({required this.onTap, this.busy = false});

  /// 为 null 表示当前不可点（真实路径正在建单）。
  final VoidCallback? onTap;

  /// 建单 + 加歌在途：占位图标换成转圈。
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: ZtPressable(
        onTap: onTap,
        semanticLabel: busy ? '正在新建歌单' : '新建歌单',
        borderRadius: BorderRadius.circular(ZtRadii.md),
        hoverColor: c.hover,
        pressedScale: 0.98,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.elevated,
                  borderRadius: BorderRadius.circular(ZtRadii.sm),
                  border: Border.all(color: c.divider),
                ),
                child: busy
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.textSecondary,
                        ),
                      )
                    : Icon(Icons.add, size: 18, color: c.textSecondary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '新建歌单',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: c.text,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: c.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({
    required this.playlist,
    required this.added,
    required this.onTap,
    this.busy = false,
    this.meta,
  });

  final ZtPlaylist playlist;
  final bool added;
  final VoidCallback onTap;

  /// 加歌在途：右侧图标换成转圈。
  final bool busy;

  /// 副标题整行文案；给定时替换「N 首 · subtitle」的拼接（真实路径的 subtitle
  /// 已是创建者昵称，和曲目数拼在一起会重复）。
  final String? meta;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    final label = meta ?? '${playlist.trackCount} 首 · ${playlist.subtitle}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: ZtPressable(
        onTap: onTap,
        semanticLabel: busy
            ? '正在添加到 ${playlist.name}'
            : added
                ? '已添加到 ${playlist.name}'
                : '添加到 ${playlist.name}',
        borderRadius: BorderRadius.circular(ZtRadii.md),
        hoverColor: c.hover,
        pressedScale: 0.98,
        child: AnimatedContainer(
          duration: duration,
          curve: ZtMotion.standard,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: added ? c.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(ZtRadii.md),
          ),
          child: Row(
            children: [
              CoverArt(
                colors: playlist.coverColors,
                label: playlist.coverLabel,
                size: 40,
                radius: ZtRadii.sm,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: added ? c.accent : c.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedSwitcher(
                duration: duration,
                switchInCurve: ZtMotion.standard,
                switchOutCurve: Curves.linear,
                child: busy
                    ? SizedBox(
                        key: const ValueKey<String>('busy'),
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: c.accent,
                        ),
                      )
                    : added
                        ? Icon(
                            Icons.check_circle_rounded,
                            key: const ValueKey<String>('added'),
                            size: 20,
                            color: c.accent,
                          )
                        : Icon(
                            Icons.add_circle_outline,
                            key: const ValueKey<String>('idle'),
                            size: 20,
                            color: c.textTertiary,
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 真实路径的状态行（加载中 / 失败 + 重试 / 空态），对照原面板的 `.song-menu__state`。
class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.text, this.busy = false, this.onRetry});

  final String text;

  /// 请求在途：文案前挂一个小转圈。
  final bool busy;

  /// 非空时行尾出现「重试」。
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                if (busy) ...[
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: c.textTertiary),
                  ),
                ),
              ],
            ),
          ),
          if (onRetry != null)
            ZtPressable(
              onTap: onRetry,
              semanticLabel: '重试加载我的歌单',
              borderRadius: BorderRadius.circular(ZtRadii.md),
              hoverColor: c.hover,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  '重试',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SheetPanel extends StatelessWidget {
  const _SheetPanel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(ZtRadii.xl),
        ),
        border: Border.all(color: c.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 24,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 6),
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: c.textTertiary.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Flexible(child: child),
        ],
      ),
    );
  }
}
