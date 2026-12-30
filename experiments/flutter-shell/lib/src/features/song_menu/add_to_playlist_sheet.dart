import 'package:flutter/material.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../playlist/playlist_dialogs.dart';

/// 底部「添加到歌单」面板，对照 Tauri 版 `SongPlaylistPanel.svelte` 的 add 模式。
/// 演示数据：点击只在本面板内勾选「已添加」，不改动 `ztPlaylists`。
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

class _AddToPlaylistSheet extends StatefulWidget {
  const _AddToPlaylistSheet({required this.track});

  final ZtTrack track;

  @override
  State<_AddToPlaylistSheet> createState() => _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends State<_AddToPlaylistSheet> {
  static const _newCoverColors = [Color(0xFF7A6CF0), Color(0xFF241C4E)];

  late final List<_Entry> _entries;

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

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final track = widget.track;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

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
            child: ListView.builder(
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
            ),
          ),
        ],
      ),
    );
  }
}

class _NewPlaylistRow extends StatelessWidget {
  const _NewPlaylistRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: ZtPressable(
        onTap: onTap,
        semanticLabel: '新建歌单',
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
                child: Icon(Icons.add, size: 18, color: c.textSecondary),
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
  });

  final ZtPlaylist playlist;
  final bool added;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: ZtPressable(
        onTap: onTap,
        semanticLabel: added ? '已添加到 ${playlist.name}' : '添加到 ${playlist.name}',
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
                      '${playlist.trackCount} 首 · ${playlist.subtitle}',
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
                child: added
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
