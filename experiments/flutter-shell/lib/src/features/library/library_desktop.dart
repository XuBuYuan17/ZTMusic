import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../pages/liked_page.dart';
import '../../state/providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../playlist/playlist_dialogs.dart';
import 'library_account_card.dart';
import 'library_bento.dart';
import 'library_track_row.dart';
import 'playlist_cabinet.dart';

/// PC 资料库主内容区，对照原版 `src/lib/pages/pc/Library.svelte` 的
/// `.library-unified`：页头 → 账号资料卡 → bento → 歌单唱片柜 → 最近播放，段间距 28px。
class LibraryDesktop extends ConsumerStatefulWidget {
  const LibraryDesktop({super.key, this.onOpenPlaylist});

  final ValueChanged<ZtPlaylist>? onOpenPlaylist;

  @override
  ConsumerState<LibraryDesktop> createState() => _LibraryDesktopState();
}

class _LibraryDesktopState extends ConsumerState<LibraryDesktop> {
  /// 0 = 网易云，1 = B站。原版由账号卡内部维护，这里提到页面级，和唱片柜分组联动。
  int _slide = 0;
  String _group = 'all';

  void _setSlide(int next) {
    setState(() {
      _slide = next;
      _group = next == 1 ? 'bili' : 'netease';
    });
  }

  void _setGroup(String next) {
    setState(() {
      _group = next;
      _slide = next == 'bili' ? 1 : 0;
    });
  }

  void _go(ZtView view) {
    ref.read(openedPlaylistProvider.notifier).state = null;
    ref.read(activeViewProvider.notifier).state = view;
  }

  void _openPlaylist(ZtPlaylist playlist) {
    if (playlist.id == 'liked') {
      openLiked(ref);
      return;
    }
    final handler = widget.onOpenPlaylist;
    if (handler != null) {
      handler(playlist);
    } else {
      ref.read(openedPlaylistProvider.notifier).state = playlist;
    }
  }

  Future<void> _createPlaylist() async {
    final name = await showCreatePlaylistDialog(context);
    if (!mounted || name == null || name.isEmpty) return;
    _openPlaylist(ZtPlaylist(
      id: 'new-${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      subtitle: '新建歌单 · 演示',
      trackCount: 0,
      coverColors: const [Color(0xFF7C6CF0), Color(0xFF2E3A8C)],
      coverLabel: name.characters.first,
      tracks: const <ZtTrack>[],
    ));
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      key: const PageStorageKey('library-desktop'),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 28),
      children: [
        const ZtPageTitle(title: '资料库'),
        const SizedBox(height: 28),
        LibraryAccountCard(slide: _slide, onSlide: _setSlide),
        const SizedBox(height: 28),
        LibraryBento(
          onOpenLiked: () => openLiked(ref),
          onPlayLiked: () => ref
              .read(playerProvider.notifier)
              .playQueue(ztLikedPlaylist.tracks),
          onNavigate: _go,
        ),
        const SizedBox(height: 28),
        LibraryPlaylistCabinet(
          cards: [
            for (final p in ztPlaylists)
              if (p.id != 'liked') p
          ],
          initialCover: ztFanCovers[ztFanCovers.length ~/ 2],
          onPlay: (playlist) =>
              ref.read(playerProvider.notifier).playQueue(playlist.tracks),
          groupFilter: _group,
          onGroupFilter: _setGroup,
          onOpen: _openPlaylist,
          onCreate: _createPlaylist,
          onConnectBili: () => _go(ZtView.settings),
        ),
        const SizedBox(height: 28),
        _LibraryRecents(onViewAll: () => _go(ZtView.recent)),
      ],
    );
  }
}

/// `.library-recents`：标题 + 「查看全部」文字键，下面是圆角卡片里的行式曲目。
class _LibraryRecents extends StatelessWidget {
  const _LibraryRecents({required this.onViewAll});

  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
                child: Semantics(
                    header: true,
                    child: Text('最近播放',
                        style: TextStyle(
                            fontSize: 20,
                            height: 1.3,
                            fontWeight: FontWeight.w700,
                            color: c.text)))),
            TextButton(
              key: const ValueKey('library-recents-all'),
              onPressed: onViewAll,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 30),
                padding: const EdgeInsets.symmetric(horizontal: 2),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 12),
              ).copyWith(
                  foregroundColor: WidgetStateProperty.resolveWith((states) =>
                      states.contains(WidgetState.hovered)
                          ? c.text
                          : c.textTertiary)),
              child: const Text('查看全部', semanticsLabel: '查看全部最近播放'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: c.elevated,
            borderRadius: BorderRadius.circular(ZtRadii.lg),
            border: Border.all(color: c.divider),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (ztRecentTracks.isEmpty)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 22),
                    child: Text('还没有播放记录',
                        style: TextStyle(color: c.textSecondary))),
              for (final track in ztRecentTracks)
                LibraryTrackRow(
                    key: ValueKey('library-recent-${track.id}'), track: track),
            ],
          ),
        ),
      ],
    );
  }
}
