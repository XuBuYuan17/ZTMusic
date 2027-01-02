import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/library/library_desktop.dart';
import '../features/library/playlist_cabinet.dart';
import '../features/playlist/playlist_dialogs.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';
import 'cloud_disk_page.dart';
import 'daily_history_page.dart';
import 'liked_page.dart';
import 'listening_report_page.dart';
import 'playlist_page.dart';

class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key, this.isMobile = false, this.onOpenPlaylist});

  final bool isMobile;
  final ValueChanged<ZtPlaylist>? onOpenPlaylist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opened = ref.watch(openedPlaylistProvider);
    if (opened != null) {
      return PlaylistPage(
        playlist: opened,
        isMobile: isMobile,
        onBack: () => ref.read(openedPlaylistProvider.notifier).state = null,
      );
    }

    // PC 走原版 bento 版式，手持端保持原有纵向布局。
    if (!isMobile) return LibraryDesktop(onOpenPlaylist: onOpenPlaylist);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      children: [
        const ZtPageTitle(title: '资料库', showBrand: true),
        const SizedBox(height: 14),
        const _ProfileCard(),
        const SizedBox(height: 12),
        const Column(
          children: [
            CloudEntryCard(),
            SizedBox(height: 10),
            DailyEntryCard(),
          ],
        ),
        const SizedBox(height: 10),
        const ListeningReportEntryCard(),
        const SizedBox(height: 22),
        const SectionHeader(title: '私人歌单'),
        const SizedBox(height: 6),
        LibraryFanDeck(
            playlists: ztFanCovers, onOpen: (p) => _openPlaylist(ref, p)),
        const SizedBox(height: 18),
        SectionHeader(
          title: '最近播放',
          action: '查看全部',
          onAction: () =>
              ref.read(activeViewProvider.notifier).state = ZtView.recent,
        ),
        const SizedBox(height: 6),
        for (var i = 0; i < 4; i++) TrackTile(track: ztRecentTracks[i]),
        const SizedBox(height: 16),
        SectionHeader(
          title: '我的歌单',
          action: '新建',
          onAction: () => _createPlaylist(context, ref),
        ),
        const SizedBox(height: 10),
        _PlaylistGrid(onOpen: (p) => _openPlaylist(ref, p)),
      ],
    );
  }
}

void _openPlaylist(WidgetRef ref, ZtPlaylist playlist) {
  if (playlist.id == 'liked') {
    openLiked(ref);
    return;
  }
  ref.read(openedPlaylistProvider.notifier).state = playlist;
}

Future<void> _createPlaylist(BuildContext context, WidgetRef ref) async {
  final name = await showCreatePlaylistDialog(context);
  if (name == null || name.isEmpty) return;
  final trimmed = name.trim();
  ref.read(openedPlaylistProvider.notifier).state = ZtPlaylist(
    id: 'new-${DateTime.now().millisecondsSinceEpoch}',
    name: name,
    subtitle: '新建歌单 · 演示',
    trackCount: 0,
    coverColors: const [Color(0xFF7C6CF0), Color(0xFF2E3A8C)],
    coverLabel:
        trimmed.isEmpty ? '歌' : String.fromCharCode(trimmed.runes.first),
    tracks: const [],
  );
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard();

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [c.accent, c.accent.withValues(alpha: 0.65)],
                  ),
                ),
                child: const Text('哲',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            ztProfileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: c.text),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: c.accentSoft,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            ztProfileLevel,
                            style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: c.accent),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      ztProfileTagline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final stat in ztProfileStats)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(stat.value,
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: c.text)),
                      const SizedBox(height: 1),
                      Text(stat.label,
                          style:
                              TextStyle(fontSize: 11, color: c.textTertiary)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PlaylistGrid extends StatelessWidget {
  const _PlaylistGrid({required this.onOpen});

  final ValueChanged<ZtPlaylist> onOpen;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final cols = width > 860 ? 4 : (width > 540 ? 3 : 2);
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: ztPlaylists.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            childAspectRatio: 0.80,
          ),
          itemBuilder: (context, i) {
            final p = ztPlaylists[i];
            return _PlaylistCard(playlist: p, onTap: () => onOpen(p));
          },
        );
      },
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({required this.playlist, required this.onTap});

  final ZtPlaylist playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.poster),
      hoverColor: c.hover,
      semanticLabel: playlist.name,
      pressedScale: 0.97,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(ZtRadii.poster),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: playlist.coverColors,
                  ),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: Text(
                        playlist.coverLabel,
                        style: const TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w800,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${playlist.trackCount} 首',
                          style: const TextStyle(
                              fontSize: 10, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            playlist.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.w600, color: c.text),
          ),
          const SizedBox(height: 2),
          Text(
            playlist.subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: c.textTertiary),
          ),
        ],
      ),
    );
  }
}
