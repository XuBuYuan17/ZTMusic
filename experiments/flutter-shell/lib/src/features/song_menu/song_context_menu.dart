import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/account_providers.dart';
import '../../state/like_providers.dart';
import '../../state/playlist_actions_providers.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import 'add_to_playlist_sheet.dart';
import 'song_menu_popup.dart';
import 'song_playlist_panel.dart';

/// 歌曲菜单：PC 为点击位置浮层（右键 / 「更多」），手持端仍为底部面板。
/// 桌面层对照 `SongContextMenu.svelte` + `SongPlaylistPanel.svelte`，并保留
/// Flutter 已有的立即播放 / 复制歌曲名 / 分享占位 / 歌曲信息。
Future<void> showSongContextMenu(
  BuildContext context, {
  required ZtTrack track,
  Offset? position,
}) async {
  if (!useSongSheet(context)) {
    await showSongPopup(
      context,
      position: position,
      child: _DesktopSongContextMenu(track: track),
    );
    return;
  }
  final reduced = ZtMotion.reduced(context);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    sheetAnimationStyle:
        AnimationStyle(duration: reduced ? Duration.zero : ZtMotion.medium),
    builder: (sheetContext) {
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.85;
      // heightFactor: 1 让面板高度贴合内容，宽屏下限制最大宽度并居中。
      return Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
          child: _SongContextMenu(track: track),
        ),
      );
    },
  );
}

void _tip(ScaffoldMessengerState messenger, ZtColors c, String text) =>
    showSongMenuTip(messenger, c, text);

class _SongContextMenu extends ConsumerStatefulWidget {
  const _SongContextMenu({required this.track});

  final ZtTrack track;

  @override
  ConsumerState<_SongContextMenu> createState() => _SongContextMenuState();
}

class _SongContextMenuState extends ConsumerState<_SongContextMenu> {
  bool _showInfo = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final track = widget.track;
    ref.watch(likeProvider);
    final liked = ref.read(likeProvider.notifier).isLiked(track);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final messenger = ScaffoldMessenger.of(context);

    void closeAndTip(String text) {
      Navigator.of(context).pop();
      _tip(messenger, c, text);
    }

    Future<void> setLiked(bool value) async {
      final LikeToggleResult result =
          await ref.read(likeProvider.notifier).toggle(track, desired: value);
      if (!mounted) return;
      if (!result.ok) {
        _tip(messenger, c, result.error ?? '操作失败');
        return;
      }
      // 核不可用时只在本地生效，沿用「（演示）」文案。
      final demo = result.offline ? '（演示）' : '';
      _tip(
        messenger,
        c,
        result.liked ? '已喜欢「${track.title}」$demo' : '已取消喜欢$demo',
      );
    }

    return _SheetPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MenuHeader(track: track),
          Divider(height: 1, thickness: 1, color: c.divider),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(8, 6, 8, 10 + bottomInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ActionRow(
                    icon: Icons.play_arrow_rounded,
                    label: '立即播放',
                    onTap: () {
                      ref.read(playerProvider.notifier).playTrack(track);
                      closeAndTip('已开始播放「${track.title}」');
                    },
                  ),
                  _ActionRow(
                    icon: Icons.skip_next_rounded,
                    label: '下一首播放',
                    onTap: () => closeAndTip('已设为下一首播放（演示）'),
                  ),
                  _ActionRow(
                    icon: Icons.queue_music_rounded,
                    label: '加入播放队列',
                    onTap: () => closeAndTip('已加入播放队列（演示）'),
                  ),
                  _GroupDivider(colors: c),
                  _ActionRow(
                    icon: liked ? Icons.favorite : Icons.favorite_border,
                    label: liked ? '取消喜欢' : '喜欢',
                    highlighted: liked,
                    onTap: () => setLiked(!liked),
                  ),
                  _ActionRow(
                    icon: Icons.playlist_add_rounded,
                    label: '添加到歌单',
                    trailing: '歌单列表',
                    trailingIcon: Icons.chevron_right_rounded,
                    onTap: () => showAddToPlaylistSheet(context, track: track),
                  ),
                  _GroupDivider(colors: c),
                  _ActionRow(
                    icon: Icons.person_outline,
                    label: '查看歌手',
                    trailing: track.artist,
                    trailingIcon: Icons.chevron_right_rounded,
                    onTap: () {
                      final nav = ref.read(activeViewProvider.notifier);
                      Navigator.of(context).pop();
                      nav.state = ZtView.artist;
                    },
                  ),
                  _ActionRow(
                    icon: Icons.library_music,
                    label: '查看专辑',
                    trailing: track.album,
                    trailingIcon: Icons.chevron_right_rounded,
                    onTap: () {
                      final nav = ref.read(activeViewProvider.notifier);
                      Navigator.of(context).pop();
                      nav.state = ZtView.album;
                    },
                  ),
                  _GroupDivider(colors: c),
                  _ActionRow(
                    icon: Icons.content_copy,
                    label: '复制歌曲名',
                    onTap: () => closeAndTip('已复制歌曲名（演示）'),
                  ),
                  _ActionRow(
                    icon: Icons.link,
                    label: '复制链接',
                    onTap: () => closeAndTip('已复制歌曲链接（演示）'),
                  ),
                  _ActionRow(
                    icon: Icons.ios_share,
                    label: '分享',
                    onTap: () => closeAndTip('已生成分享链接（演示）'),
                  ),
                  _GroupDivider(colors: c),
                  _ActionRow(
                    icon: Icons.info_outline_rounded,
                    label: '歌曲信息',
                    trailing: _showInfo ? '收起' : '展开',
                    trailingIcon: _showInfo
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    onTap: () => setState(() => _showInfo = !_showInfo),
                  ),
                  AnimatedSize(
                    duration: ZtMotion.effective(context, ZtMotion.medium),
                    curve: ZtMotion.standard,
                    alignment: Alignment.topCenter,
                    child: _showInfo
                        ? _TrackInfoCard(track: track)
                        : const SizedBox(width: double.infinity, height: 0),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuHeader extends StatelessWidget {
  const _MenuHeader({required this.track});

  final ZtTrack track;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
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
                  '歌曲操作',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: c.textTertiary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${track.artist} · ${track.duration}',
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
            semanticLabel: '关闭歌曲菜单',
            borderRadius: BorderRadius.circular(ZtRadii.md),
            hoverColor: c.hover,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child:
                  Icon(Icons.close_rounded, size: 20, color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
    this.trailingIcon,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? trailing;
  final IconData? trailingIcon;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final tip = trailing;
    final tail = trailingIcon;
    final fg = highlighted ? c.accent : c.text;
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.98,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Row(
          children: [
            AnimatedContainer(
              duration: ZtMotion.effective(context, ZtMotion.fast),
              curve: ZtMotion.standard,
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: highlighted ? c.accentSoft : c.elevated,
                borderRadius: BorderRadius.circular(ZtRadii.sm),
              ),
              child: Icon(icon,
                  size: 18, color: highlighted ? c.accent : c.textSecondary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ),
            if (tip != null) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  tip,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: c.textTertiary),
                ),
              ),
            ],
            if (tail != null) ...[
              const SizedBox(width: 4),
              Icon(tail, size: 18, color: c.textTertiary),
            ],
          ],
        ),
      ),
    );
  }
}

class _GroupDivider extends StatelessWidget {
  const _GroupDivider({required this.colors});

  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Divider(height: 1, thickness: 1, color: colors.divider),
    );
  }
}

class _TrackInfoCard extends StatelessWidget {
  const _TrackInfoCard({required this.track});

  final ZtTrack track;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        children: [
          _InfoLine(label: '歌名', value: track.title, colors: c),
          _InfoLine(label: '歌手', value: track.artist, colors: c),
          _InfoLine(label: '专辑', value: track.album, colors: c),
          _InfoLine(label: '时长', value: track.duration, colors: c),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.label,
    required this.value,
    required this.colors,
  });

  final String label;
  final String value;
  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: c.textTertiary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: c.text),
            ),
          ),
        ],
      ),
    );
  }
}

/// 把歌曲行挂到桌面右键菜单。左键、长按等既有手势不变；由行内控件"更多"
/// 主动调用 [showSongContextMenu] 时仍按触发位置弹出。
class SongMenuRegion extends StatelessWidget {
  const SongMenuRegion({super.key, required this.track, required this.child});

  final ZtTrack track;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onSecondaryTapDown: (TapDownDetails details) => showSongContextMenu(
        context,
        track: track,
        position: details.globalPosition,
      ),
      child: child,
    );
  }
}

enum _MenuPage { menu, add, remove }

class _DesktopSongContextMenu extends ConsumerStatefulWidget {
  const _DesktopSongContextMenu({required this.track});

  final ZtTrack track;

  @override
  ConsumerState<_DesktopSongContextMenu> createState() =>
      _DesktopSongContextMenuState();
}

class _DesktopSongContextMenuState
    extends ConsumerState<_DesktopSongContextMenu> {
  // ponytail: 菜单侧先守住 DEV LIMITS.MAX_QUEUE(500)，避免插队把队列撑破；
  // 等 state 切片可改时移到 PlayerController 的入队方法里统一管。
  static const int _maxQueue = 500;

  _MenuPage _page = _MenuPage.menu;
  bool _showInfo = false;
  bool _likeBusy = false;

  void _showTip(String text) {
    _tip(ScaffoldMessenger.of(context), ZtColors.of(context), text);
  }

  void _closeAndTip(String text) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final ZtColors c = ZtColors.of(context);
    Navigator.of(context).pop();
    _tip(messenger, c, text);
  }

  void _queueTrack(ZtTrack track, {required bool next}) {
    final PlayerController player = ref.read(playerProvider.notifier);
    final PlayerState state = ref.read(playerProvider);
    if (state.queue.isEmpty) {
      if (next) {
        player.playQueue(<ZtTrack>[track]);
        _closeAndTip('开始播放');
      } else {
        player.insertQueueItem(0, track);
        _closeAndTip('已加入播放队列');
      }
      return;
    }

    final int current = state.index.clamp(0, state.queue.length - 1).toInt();
    final int insertAt = next ? current + 1 : state.queue.length;
    if (state.queue.length >= _maxQueue) {
      if (insertAt >= state.queue.length) {
        _closeAndTip('播放队列已满');
        return;
      }
      player.insertQueueItem(insertAt, track);
      player.removeQueueItem(_maxQueue);
    } else {
      player.insertQueueItem(insertAt, track);
    }
    _closeAndTip(next ? '已设为下一首播放' : '已加入播放队列');
  }

  Future<void> _toggleLike(ZtTrack track, bool desired) async {
    if (_likeBusy) return;
    setState(() => _likeBusy = true);
    final LikeToggleResult result =
        await ref.read(likeProvider.notifier).toggle(track, desired: desired);
    if (!mounted) return;
    setState(() => _likeBusy = false);
    if (!result.ok) {
      _showTip(result.error ?? '操作失败');
      return;
    }
    final String demo = result.offline ? '（演示）' : '';
    _showTip(
      result.liked ? '已喜欢「${track.title}」$demo' : '已取消喜欢$demo',
    );
  }

  void _openPlaylist(String mode) {
    // 只有走真实接口时才要求登录，核不可用继续允许本地演示歌单。
    if (ref.read(playlistActionsAvailableProvider)) {
      final AccountState account = ref.read(accountProvider);
      if (!account.loggedIn) {
        _showTip('请先登录');
        return;
      }
      if ((account.uid ?? '').trim().isEmpty) {
        _showTip('登录状态异常');
        return;
      }
    }
    setState(() {
      _page = mode == 'remove' ? _MenuPage.remove : _MenuPage.add;
    });
  }

  Future<void> _copy(ZtTrack track, {required bool link}) async {
    final String text =
        link ? 'https://music.163.com/#/song?id=${track.id}' : track.title;
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      if (mounted) _showTip('复制失败');
      return;
    }
    if (!mounted) return;
    _closeAndTip(link ? '已复制歌曲链接' : '已复制歌曲名');
  }

  void _openView(ZtTrack track, ZtView view) {
    final StateController<ZtView> nav = ref.read(activeViewProvider.notifier);
    Navigator.of(context).pop();
    nav.state = view;
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final ZtTrack track = widget.track;
    ref.watch(likeProvider);
    final bool liked = ref.read(likeProvider.notifier).isLiked(track);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final double wantedWidth = _page == _MenuPage.menu ? 278 : 310;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.constrainWidth(wantedWidth);
        return SizedBox(
          width: width,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _DesktopMenuHeader(track: track),
              Flexible(
                child: _page == _MenuPage.menu
                    ? _mainMenu(c, track, liked)
                    : SongPlaylistPanel(
                        track: track,
                        mode: _page == _MenuPage.add
                            ? SongPlaylistPanelMode.add
                            : SongPlaylistPanelMode.remove,
                        onBack: () => setState(() => _page = _MenuPage.menu),
                        onToast: (String text) => _tip(messenger, c, text),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _mainMenu(ZtColors c, ZtTrack track, bool liked) {
    final bool hasArtist = track.artist.trim().isNotEmpty;
    final bool hasAlbum = track.album.trim().isNotEmpty;
    final bool hasId = track.id.trim().isNotEmpty;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _DesktopGroup(
            children: <Widget>[
              _DesktopActionRow(
                icon: Icons.play_arrow_rounded,
                label: '立即播放',
                autofocus: true,
                onTap: () {
                  ref.read(playerProvider.notifier).playTrack(track);
                  _closeAndTip('已开始播放「${track.title}」');
                },
              ),
              _DesktopActionRow(
                icon: Icons.skip_next_rounded,
                label: '下一首播放',
                onTap: () => _queueTrack(track, next: true),
              ),
              _DesktopActionRow(
                icon: Icons.queue_music_rounded,
                label: '加入播放队列',
                onTap: () => _queueTrack(track, next: false),
              ),
            ],
          ),
          _DesktopGroup(
            children: <Widget>[
              _DesktopActionRow(
                icon: liked ? Icons.favorite : Icons.favorite_border,
                label: liked ? '取消喜欢' : '喜欢',
                highlighted: liked,
                trailing: _likeBusy ? '处理中' : null,
                onTap: _likeBusy ? null : () => _toggleLike(track, !liked),
              ),
              _DesktopActionRow(
                icon: Icons.playlist_add_rounded,
                label: '添加到歌单',
                onTap: () => _openPlaylist('add'),
              ),
            ],
          ),
          _DesktopGroup(
            children: <Widget>[
              _DesktopActionRow(
                icon: Icons.person_outline,
                label: '查看歌手',
                trailing: hasArtist ? track.artist : null,
                onTap: hasArtist ? () => _openView(track, ZtView.artist) : null,
              ),
              _DesktopActionRow(
                icon: Icons.library_music,
                label: '查看专辑',
                trailing: hasAlbum ? track.album : null,
                onTap: hasAlbum ? () => _openView(track, ZtView.album) : null,
              ),
            ],
          ),
          _DesktopGroup(
            compact: true,
            children: <Widget>[
              _DesktopActionRow(
                icon: Icons.content_copy,
                label: '复制歌曲名',
                onTap: track.title.trim().isEmpty
                    ? null
                    : () => _copy(track, link: false),
              ),
              _DesktopActionRow(
                icon: Icons.link,
                label: '复制链接',
                onTap: hasId ? () => _copy(track, link: true) : null,
              ),
              _DesktopActionRow(
                icon: Icons.ios_share,
                label: '分享',
                // Flutter 侧没有系统分享通道，先保留可点击占位。
                trailing: '占位',
                onTap: () => _closeAndTip('已生成分享链接（演示）'),
              ),
            ],
          ),
          _DesktopGroup(
            children: <Widget>[
              _DesktopActionRow(
                icon: Icons.info_outline_rounded,
                label: '歌曲信息',
                trailing: _showInfo ? '收起' : '展开',
                onTap: () => setState(() => _showInfo = !_showInfo),
              ),
              AnimatedSize(
                duration: ZtMotion.effective(context, ZtMotion.medium),
                curve: ZtMotion.standard,
                alignment: Alignment.topCenter,
                child: _showInfo
                    ? _TrackInfoCard(track: track)
                    : const SizedBox(width: double.infinity, height: 0),
              ),
            ],
          ),
          _DesktopGroup(
            compact: true,
            children: <Widget>[
              _DesktopActionRow(
                icon: Icons.delete_outline_rounded,
                label: '从歌单移除',
                danger: true,
                onTap: () => _openPlaylist('remove'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DesktopMenuHeader extends StatelessWidget {
  const _DesktopMenuHeader({required this.track});

  final ZtTrack track;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 6, 10),
      child: Row(
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ZtRadii.xs),
              border: Border.all(color: c.divider),
            ),
            child: CoverArt(
              colors: track.coverColors,
              label: track.coverLabel,
              size: 42,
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
                  track.title,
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
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: c.textTertiary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopGroup extends StatelessWidget {
  const _DesktopGroup({required this.children, this.compact = false});

  final List<Widget> children;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return Container(
      padding: EdgeInsets.only(top: 5, bottom: compact ? 0 : 5),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.divider)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int i = 0; i < children.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: 1),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _DesktopActionRow extends StatelessWidget {
  const _DesktopActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
    this.highlighted = false,
    this.danger = false,
    this.autofocus = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final String? trailing;
  final bool highlighted;
  final bool danger;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool enabled = onTap != null;
    final Color fg = danger
        ? c.danger
        : highlighted
            ? c.accent
            : c.text;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Opacity(
        opacity: enabled ? 1 : 0.42,
        child: InkWell(
          onTap: onTap,
          autofocus: autofocus,
          canRequestFocus: enabled,
          borderRadius: BorderRadius.circular(ZtRadii.xs),
          hoverColor: c.hover,
          focusColor: c.hover,
          highlightColor: c.accentSoft,
          child: SizedBox(
            height: 36,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 24,
                    height: 24,
                    child: Icon(icon, size: 18, color: fg),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ),
                  if (trailing != null) ...<Widget>[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 96),
                      child: Text(
                        trailing!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: c.textTertiary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 歌曲上下文操作条（对照 `SongContextStrip.svelte` 的手持端形态）：
/// 横向一排操作入口，放在曲目信息下方。点击均为演示占位，「更多」打开
/// [showSongContextMenu]。喜欢状态与菜单共用 [likeProvider]，核可用时走 `/like`。
class SongContextStrip extends ConsumerWidget {
  const SongContextStrip({super.key, required this.track});

  final ZtTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    ref.watch(likeProvider);
    final LikeController likes = ref.read(likeProvider.notifier);
    final bool liked = likes.isLiked(track);
    final messenger = ScaffoldMessenger.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        children: [
          Expanded(
            child: _StripButton(
              icon: Icons.ios_share,
              label: '分享',
              colors: c,
              onTap: () => _tip(messenger, c, '已生成分享链接（演示）'),
            ),
          ),
          Expanded(
            child: _StripButton(
              icon: Icons.chat_bubble_outline,
              label: '评论',
              colors: c,
              onTap: () => _tip(messenger, c, '歌曲评论（演示）'),
            ),
          ),
          Expanded(
            child: _StripButton(
              icon: liked ? Icons.favorite : Icons.favorite_border,
              label: liked ? '已喜欢' : '喜欢',
              colors: c,
              highlighted: liked,
              onTap: () async {
                final LikeToggleResult result =
                    await likes.toggle(track, desired: !liked);
                if (!result.ok) {
                  _tip(messenger, c, result.error ?? '操作失败');
                  return;
                }
                final demo = result.offline ? '（演示）' : '';
                _tip(
                  messenger,
                  c,
                  result.liked ? '已喜欢「${track.title}」$demo' : '已取消喜欢$demo',
                );
              },
            ),
          ),
          Expanded(
            child: _StripButton(
              icon: Icons.playlist_add_rounded,
              label: '加入歌单',
              colors: c,
              onTap: () => showAddToPlaylistSheet(context, track: track),
            ),
          ),
          Expanded(
            child: Builder(
              builder: (BuildContext buttonContext) => _StripButton(
                icon: Icons.more_horiz,
                label: '更多',
                colors: c,
                onTap: () => showSongContextMenu(buttonContext, track: track),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StripButton extends StatelessWidget {
  const _StripButton({
    required this.icon,
    required this.label,
    required this.colors,
    required this.onTap,
    this.highlighted = false,
  });

  final IconData icon;
  final String label;
  final ZtColors colors;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final fg = highlighted ? c.accent : c.textSecondary;
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      hoverColor: c.hover,
      pressedScale: 0.94,
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: highlighted ? c.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(ZtRadii.sm),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: fg),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: fg),
            ),
          ],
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
