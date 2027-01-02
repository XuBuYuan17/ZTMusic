import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../state/playlist_actions_providers.dart';
import '../../state/playlist_write_providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';

enum SongPlaylistPanelMode { add, remove }

/// DEV `SongPlaylistPanel.svelte` 的桌面内嵌形态：在歌曲菜单同一浮层内切页，
/// 「返回」回主菜单；成功后同样回主菜单。核不可用时仍保留本地演示路径，
/// 与直接打开的 `showAddToPlaylistSheet`（含新建歌单）分开。
class SongPlaylistPanel extends ConsumerStatefulWidget {
  const SongPlaylistPanel({
    super.key,
    required this.track,
    required this.mode,
    required this.onBack,
    required this.onToast,
  });

  final ZtTrack track;
  final SongPlaylistPanelMode mode;
  final VoidCallback onBack;
  final ValueChanged<String> onToast;

  @override
  ConsumerState<SongPlaylistPanel> createState() => _SongPlaylistPanelState();
}

class _SongPlaylistPanelState extends ConsumerState<SongPlaylistPanel> {
  String? _applyingId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ref.read(playlistActionsAvailableProvider)) return;
      ref.read(myPlaylistsProvider.notifier).load();
    });
  }

  Future<void> _apply(ZtPlaylist playlist) async {
    if (_applyingId != null) return;
    final bool add = widget.mode == SongPlaylistPanelMode.add;
    if (!ref.read(playlistActionsAvailableProvider)) {
      widget.onToast(
        add ? '已添加到「${playlist.name}」（演示）' : '已从「${playlist.name}」移除（演示）',
      );
      widget.onBack();
      return;
    }

    setState(() => _applyingId = playlist.id);
    final ActionResult result = add
        ? await ref
            .read(playlistActionsProvider)
            .addTrack(widget.track, playlist)
        : await ref
            .read(playlistWriteActionsProvider)
            .removeTracks(playlist.id, <String>[widget.track.id]);
    if (!mounted) return;
    setState(() => _applyingId = null);
    if (!result.ok) {
      widget.onToast(add ? '添加失败' : '移除失败');
      return;
    }
    widget.onToast(add ? '已添加到歌单' : '已从歌单移除');
    widget.onBack();
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool live = ref.watch(playlistActionsAvailableProvider);
    final String title =
        widget.mode == SongPlaylistPanelMode.add ? '添加到歌单' : '从歌单移除';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.fromLTRB(6, 5, 6, 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.divider)),
          ),
          child: Row(
            children: <Widget>[
              InkWell(
                onTap: widget.onBack,
                borderRadius: BorderRadius.circular(ZtRadii.xs),
                hoverColor: c.hover,
                focusColor: c.hover,
                highlightColor: c.accentSoft,
                child: ConstrainedBox(
                  constraints:
                      const BoxConstraints(minWidth: 36, minHeight: 30),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        '返回',
                        style: TextStyle(fontSize: 12, color: c.text),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.textTertiary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: math
                  .min(
                    390,
                    math.max(0, MediaQuery.sizeOf(context).height - 148),
                  )
                  .toDouble(),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 6),
              child: _rows(c, live),
            ),
          ),
        ),
      ],
    );
  }

  Widget _rows(ZtColors c, bool live) {
    if (!live) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int i = 0; i < ztPlaylists.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 1),
            _PlaylistButton(
              playlist: ztPlaylists[i],
              enabled: _applyingId == null,
              busy: false,
              onTap: () => _apply(ztPlaylists[i]),
            ),
          ],
        ],
      );
    }

    final MyPlaylistsState state = ref.watch(myPlaylistsProvider);
    final bool initial = !state.loading && !state.loaded;
    if (state.loading || initial) {
      return const _PanelState(text: '正在加载歌单…');
    }
    final List<ZtPlaylist> playlists =
        state.playlists.take(80).toList(growable: false);
    if (playlists.isEmpty) {
      if (state.error != null) {
        return _PanelState(
          text: state.error!,
          onRetry: () => ref.read(myPlaylistsProvider.notifier).retry(),
        );
      }
      return const _PanelState(text: '没有可用歌单');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (int i = 0; i < playlists.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: 1),
          _PlaylistButton(
            playlist: playlists[i],
            enabled: _applyingId == null,
            busy: _applyingId == playlists[i].id,
            onTap: () => _apply(playlists[i]),
          ),
        ],
        if (state.error != null)
          _PanelState(
            text: state.error!,
            onRetry: () => ref.read(myPlaylistsProvider.notifier).retry(),
          ),
      ],
    );
  }
}

class _PlaylistButton extends StatelessWidget {
  const _PlaylistButton({
    required this.playlist,
    required this.enabled,
    required this.busy,
    required this.onTap,
  });

  final ZtPlaylist playlist;
  final bool enabled;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return Semantics(
      button: true,
      enabled: enabled,
      label: playlist.name,
      child: Opacity(
        opacity: enabled ? 1 : 0.42,
        child: InkWell(
          onTap: enabled ? onTap : null,
          canRequestFocus: enabled,
          borderRadius: BorderRadius.circular(ZtRadii.xs),
          hoverColor: c.hover,
          focusColor: c.hover,
          highlightColor: c.accentSoft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 46),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              child: Row(
                children: <Widget>[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(ZtRadii.xs),
                      border: Border.all(color: c.divider),
                    ),
                    child: CoverArt(
                      colors: playlist.coverColors,
                      label: playlist.coverLabel,
                      size: 36,
                      radius: ZtRadii.xs,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          busy ? '处理中' : '${playlist.trackCount} 首',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: c.textTertiary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelState extends StatelessWidget {
  const _PanelState({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: c.textTertiary),
          ),
          if (onRetry != null) ...<Widget>[
            const SizedBox(height: 10),
            InkWell(
              onTap: onRetry,
              borderRadius: BorderRadius.circular(ZtRadii.xs),
              hoverColor: c.hover,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                child: Text(
                  '重试',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: c.accent,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
