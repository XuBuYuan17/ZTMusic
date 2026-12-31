import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_status.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../state/recent_providers.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

/// 最近播放整页，对照原仓库 `src/lib/pages/pc/Recent.svelte`：
/// 编辑式头图（RECENTLY PLAYED / 聆听足迹 / 曲目数 / 播放全部）+ 曲目列表。
///
/// [recentServiceAvailableProvider] 为 true 时走真实 `recentPlayedSongs`；
/// 不可用、加载失败或结果为空时回退 [ztRecentTracks] 演示数据。
class RecentPage extends ConsumerStatefulWidget {
  const RecentPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<RecentPage> createState() => _RecentPageState();
}

class _RecentPageState extends ConsumerState<RecentPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(recentServiceAvailableProvider)) return;
      ref.read(recentPlayedProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final isMobile = widget.isMobile;
    final pad = isMobile ? 16.0 : 8.0;

    final bool available = ref.watch(recentServiceAvailableProvider);
    final RecentPlayedState recent = ref.watch(recentPlayedProvider);
    final bool showLoading = available && recent.loading && recent.tracks.isEmpty;
    final bool hasReal = available && recent.tracks.isNotEmpty;
    final List<ZtTrack> tracks = hasReal ? recent.tracks : ztRecentTracks;
    final bool fallback =
        available && !recent.loading && recent.loaded && recent.tracks.isEmpty;
    final String countLabel = hasReal
        ? '共 ${tracks.length} 首歌曲 · 网易云记录'
        : '共 ${tracks.length} 首歌曲 · 本地记录';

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
              Text('聆听足迹', style: TextStyle(fontSize: 12, color: c.textTertiary)),
            ],
          ),
        const SizedBox(height: 10),
        if (showLoading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载最近播放',
            detail: '正在从网易云获取最近播放记录',
          )
        else ...[
          Container(
            padding: EdgeInsets.all(isMobile ? 16 : 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ZtRadii.xl),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1F2A44), Color(0xFF161C2C), Color(0xFF141414)],
              ),
              border: Border.all(color: c.divider),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                CoverArt(
                  colors: tracks.first.coverColors,
                  label: tracks.first.coverLabel,
                  size: isMobile ? 88 : 128,
                  radius: ZtRadii.poster,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'RECENTLY PLAYED',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.6,
                          color: Color(0xFF8FA8FF),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '最近播放',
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
                        countLabel,
                        style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.68)),
                      ),
                      if (tracks.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        ZtPressable(
                          borderRadius: BorderRadius.circular(20),
                          semanticLabel: '播放全部',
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
                                Text('播放全部',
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
                recent.error == null ? '暂无播放记录，已回退演示数据' : '${recent.error} · 已回退演示数据',
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          const SizedBox(height: 16),
          SectionHeader(title: '曲目 ${tracks.length} 首'),
          const SizedBox(height: 6),
          for (var i = 0; i < tracks.length; i++) TrackTile(track: tracks[i], index: i),
        ],
      ],
    );
  }
}
