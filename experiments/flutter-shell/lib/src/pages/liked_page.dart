import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_status.dart';
import '../models/models.dart';
import '../state/liked_providers.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

/// 我喜欢的音乐整页，对照原仓库 `src/lib/pages/pc/Liked.svelte`：
/// 编辑式头图（FAVORITES kicker / 资料库 · 歌单 / 曲目数 / 播放）+ 曲目列表。
///
/// [likedServiceAvailableProvider] 为 true 时走真实 `likelist` + `songDetail`；
/// 不可用、加载失败或结果为空时回退 [ztLikedPlaylist] 演示数据。
class LikedPage extends ConsumerStatefulWidget {
  const LikedPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<LikedPage> createState() => _LikedPageState();
}

class _LikedPageState extends ConsumerState<LikedPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(likedServiceAvailableProvider)) return;
      ref.read(likedProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final isMobile = widget.isMobile;
    final pad = isMobile ? 16.0 : 8.0;
    final playlist = ztLikedPlaylist;

    final bool available = ref.watch(likedServiceAvailableProvider);
    final LikedState liked = ref.watch(likedProvider);
    final bool showLoading = available && liked.loading && liked.tracks.isEmpty;
    final List<ZtTrack> tracks = available && liked.tracks.isNotEmpty
        ? liked.tracks
        : playlist.tracks;
    final bool fallback = available && !liked.loading && liked.loaded && liked.tracks.isEmpty;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: [
        if (widget.onBack != null)
          Row(
            children: [
              ZtPressable(
                pressedScale: 0.88,
                semanticLabel: '返回',
                onTap: widget.onBack,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.arrow_back, size: 22, color: c.text),
                ),
              ),
              const SizedBox(width: 4),
              Text('资料库 · 歌单', style: TextStyle(fontSize: 12, color: c.textTertiary)),
            ],
          ),
        const SizedBox(height: 10),
        if (showLoading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载我喜欢的音乐',
            detail: '正在从网易云获取喜欢列表',
          )
        else ...[
          Container(
            padding: EdgeInsets.all(isMobile ? 16 : 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ZtRadii.xl),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF3A1418), Color(0xFF1A0D12), Color(0xFF141414)],
              ),
              border: Border.all(color: c.divider),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                CoverArt(
                  colors: playlist.coverColors,
                  label: playlist.coverLabel,
                  size: isMobile ? 88 : 128,
                  radius: ZtRadii.poster,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'FAVORITES',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.6,
                          color: c.accent,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '我喜欢的音乐',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: isMobile ? 22 : 28,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '你收藏的歌曲都会保存在这里 · 哲听 · ${tracks.length} 首歌曲',
                        style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.68)),
                      ),
                      if (tracks.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        ZtPressable(
                          borderRadius: BorderRadius.circular(20),
                          semanticLabel: '播放我喜欢的音乐',
                          pressedScale: 0.95,
                          onTap: () => ref.read(playerProvider.notifier).playTrack(tracks.first),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: c.accent,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.play_arrow_rounded, size: 18, color: Colors.white),
                                SizedBox(width: 4),
                                Text('播放',
                                    style: TextStyle(
                                        fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (fallback)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                liked.error == null ? '喜欢列表为空，已回退演示数据' : '${liked.error} · 已回退演示数据',
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          const SizedBox(height: 16),
          if (tracks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text('还没有喜欢的歌曲', style: TextStyle(fontSize: 13, color: c.textSecondary)),
              ),
            )
          else ...[
            SectionHeader(title: '歌曲 ${tracks.length} 首'),
            const SizedBox(height: 6),
            for (var i = 0; i < tracks.length; i++) TrackTile(track: tracks[i], index: i),
          ],
        ],
      ],
    );
  }
}

/// 资料库里「我喜欢的音乐」的跳转辅助：打开 liked 视图。
void openLiked(WidgetRef ref) {
  ref.read(openedPlaylistProvider.notifier).state = null;
  ref.read(activeViewProvider.notifier).state = ZtView.liked;
}
