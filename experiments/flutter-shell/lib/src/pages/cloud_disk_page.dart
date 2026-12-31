import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_status.dart';
import '../models/models.dart';
import '../state/cloud_providers.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

/// 网易云云盘整页，对照原仓库 `src/lib/pages/pc/CloudDisk.svelte`：
/// 编辑式头图（NETEASE CLOUD / 我的上传 / 曲目数 / 播放全部）+ 曲目列表。
///
/// [cloudServiceAvailableProvider] 为 true 时走真实 `userCloud`；
/// 不可用、加载失败或结果为空时回退 [ztCloudTracks] 演示数据。
class CloudDiskPage extends ConsumerStatefulWidget {
  const CloudDiskPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<CloudDiskPage> createState() => _CloudDiskPageState();
}

class _CloudDiskPageState extends ConsumerState<CloudDiskPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(cloudServiceAvailableProvider)) return;
      ref.read(cloudProvider.notifier).load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final isMobile = widget.isMobile;
    final pad = isMobile ? 16.0 : 8.0;

    final bool available = ref.watch(cloudServiceAvailableProvider);
    final CloudState cloud = ref.watch(cloudProvider);
    final bool showLoading = available && cloud.loading && cloud.tracks.isEmpty;
    final bool hasReal = available && cloud.tracks.isNotEmpty;
    final List<ZtTrack> tracks = hasReal ? cloud.tracks : ztCloudTracks;
    final bool fallback =
        available && !cloud.loading && cloud.loaded && cloud.tracks.isEmpty;
    final String countLabel = hasReal
        ? '共 ${tracks.length} 首歌曲 · 我的上传'
        : '共 $ztCloudCount 首歌曲 · 我的上传';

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
              Text('我的上传', style: TextStyle(fontSize: 12, color: c.textTertiary)),
            ],
          ),
        const SizedBox(height: 10),
        if (showLoading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载网易云云盘',
            detail: '正在从网易云获取云盘歌曲',
          )
        else ...[
          Container(
            padding: EdgeInsets.all(isMobile ? 16 : 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ZtRadii.xl),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF12263F), Color(0xFF0F1A2E), Color(0xFF141414)],
              ),
              border: Border.all(color: c.divider),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  width: isMobile ? 88 : 128,
                  height: isMobile ? 88 : 128,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(ZtRadii.poster),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF3E8ED0), Color(0xFF16324F)],
                    ),
                  ),
                  child: const Icon(Icons.cloud_outlined, size: 48, color: Colors.white70),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'NETEASE CLOUD',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.6,
                          color: Color(0xFF6FB6F0),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '网易云云盘',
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
                cloud.error == null ? '暂无云盘歌曲，已回退演示数据' : '${cloud.error} · 已回退演示数据',
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          const SizedBox(height: 16),
          SectionHeader(title: '云盘歌曲 ${tracks.length} 首'),
          const SizedBox(height: 6),
          for (var i = 0; i < tracks.length; i++) TrackTile(track: tracks[i], index: i),
        ],
      ],
    );
  }
}

/// 资料库云盘入口卡片（对照 LibraryBento 的 library-entry--cloud）。
class CloudEntryCard extends ConsumerWidget {
  const CloudEntryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      hoverColor: c.hover,
      semanticLabel: '网易云云盘，$ztCloudCount 首',
      pressedScale: 0.98,
      onTap: () {
        ref.read(openedPlaylistProvider.notifier).state = null;
        ref.read(activeViewProvider.notifier).state = ZtView.cloudDisk;
      },
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(ZtRadii.lg),
          border: Border.all(color: c.divider),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF3E8ED0), Color(0xFF16324F)],
                ),
              ),
              child: const Icon(Icons.cloud_outlined, size: 20, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('网易云云盘',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                  const SizedBox(height: 2),
                  Text('我的上传 · 最近：${ztCloudTracks.first.title}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: c.textSecondary)),
                ],
              ),
            ),
            Text('$ztCloudCount 首', style: TextStyle(fontSize: 12, color: c.textTertiary)),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 18, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}
