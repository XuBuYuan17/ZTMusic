import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_status.dart';
import '../models/models.dart';
import '../state/cloud_providers.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/editorial_hero.dart';
import '../widgets/editorial_track_row.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

/// 网易云云盘整页，对照原仓库 `src/lib/pages/pc/CloudDisk.svelte` +
/// `EditorialCollectionHero.svelte` + `EditorialTrackSurface.svelte`：
/// 编辑式头图（我的上传 / 网易云云盘 / 共 N 首歌曲 / 播放全部）+ 单行曲目列表。
///
/// [cloudServiceAvailableProvider] 为 true 时走真实 `userCloud`；
/// 不可用、加载失败或结果为空时回退 [ztCloudTracks] 演示数据。
/// 手持端（[CloudDiskPage.isMobile]）保持原有的紧凑版式不动。
class CloudDiskPage extends ConsumerStatefulWidget {
  const CloudDiskPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<CloudDiskPage> createState() => _CloudDiskPageState();
}

/// 一次 watch 出来的展示态，PC 与手持端两条版式共用。
class _CloudView {
  const _CloudView({
    required this.tracks,
    required this.countLabel,
    required this.fallback,
    required this.loading,
    this.error,
  });

  final List<ZtTrack> tracks;

  /// 原版 heroMeta：`共 N 首歌曲`；回退演示时用演示的总条数。
  final String countLabel;

  /// 服务可用、已加载完但真实列表为空：页面回退演示数据并提示。
  final bool fallback;
  final bool loading;
  final String? error;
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

  _CloudView _resolve() {
    final bool available = ref.watch(cloudServiceAvailableProvider);
    final CloudState cloud = ref.watch(cloudProvider);
    final bool hasReal = available && cloud.tracks.isNotEmpty;
    return _CloudView(
      tracks: hasReal ? cloud.tracks : ztCloudTracks,
      countLabel: hasReal
          ? '共 ${cloud.tracks.length} 首歌曲'
          : '共 $ztCloudCount 首歌曲',
      fallback:
          available && !cloud.loading && cloud.loaded && cloud.tracks.isEmpty,
      loading: available && cloud.loading && cloud.tracks.isEmpty,
      error: cloud.error,
    );
  }

  @override
  Widget build(BuildContext context) {
    return widget.isMobile ? _buildMobile(context) : _buildDesktop(context);
  }

  /// PC 外壳不给 onBack（切视图由左侧图标栏负责），头图的返回圆钮退回资料库。
  void _desktopBack() {
    final VoidCallback? onBack = widget.onBack;
    if (onBack != null) {
      onBack();
      return;
    }
    ref.read(openedPlaylistProvider.notifier).state = null;
    ref.read(activeViewProvider.notifier).state = ZtView.library;
  }

  /// PC：头图通栏 + 曲目行列表，对齐原版 `EditorialPage` 的结构。
  Widget _buildDesktop(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final _CloudView view = _resolve();
    final List<ZtTrack> tracks = view.tracks;

    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 28),
      children: <Widget>[
        if (view.loading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载网易云云盘',
            detail: '正在从网易云获取云盘歌曲',
          )
        else ...<Widget>[
          ZtEditorialHero(
            title: '网易云云盘',
            tag: '我的上传',
            tone: ZtEditorialTone.cloud,
            fallbackIcon: Icons.cloud_outlined,
            meta: view.countLabel,
            // 原版头图封面取第一曲；没有真实封面时退到 cloud 色调的兜底渐变。
            coverColors: tracks.isEmpty ? null : tracks.first.coverColors,
            coverLabel: tracks.isEmpty ? null : tracks.first.coverLabel,
            onBack: _desktopBack,
            actions: tracks.isEmpty
                ? null
                : ZtEditorialPlayButton(
                    label: '播放全部',
                    semanticLabel: '播放全部云盘歌曲',
                    onTap: () =>
                        ref.read(playerProvider.notifier).playTrack(tracks.first),
                  ),
          ),
          if (view.fallback)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ZtEditorialHero.pageGutter,
                6,
                ZtEditorialHero.pageGutter,
                0,
              ),
              child: Text(
                view.error == null
                    ? '暂无云盘歌曲，已回退演示数据'
                    : '${view.error} · 已回退演示数据',
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          const SizedBox(height: 18),
          if (tracks.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: ZtEditorialHero.pageGutter),
              child: PlaylistStatus(
                kind: PlaylistStatusKind.empty,
                message: '云盘里还没有歌曲',
                detail: '在网易云客户端上传音乐后会出现在这里',
              ),
            )
          else
            ZtEditorialTrackList(tracks: tracks),
        ],
      ],
    );
  }

  /// 手持端：保持原有紧凑版式（卡片头图 + 小节标题 + 双行曲目卡）。
  Widget _buildMobile(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final _CloudView view = _resolve();
    final List<ZtTrack> tracks = view.tracks;
    final String countLabel = '${view.countLabel} · 我的上传';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      children: <Widget>[
        if (widget.onBack != null)
          Row(
            children: <Widget>[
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
        if (view.loading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载网易云云盘',
            detail: '正在从网易云获取云盘歌曲',
          )
        else ...<Widget>[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ZtRadii.xl),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Color(0xFF12263F),
                  Color(0xFF0F1A2E),
                  Color(0xFF141414),
                ],
              ),
              border: Border.all(color: c.divider),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(ZtRadii.poster),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[Color(0xFF3E8ED0), Color(0xFF16324F)],
                    ),
                  ),
                  child: const Icon(
                    Icons.cloud_outlined,
                    size: 48,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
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
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        countLabel,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.68),
                        ),
                      ),
                      if (tracks.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 12),
                        ZtPressable(
                          borderRadius: BorderRadius.circular(20),
                          semanticLabel: '播放全部',
                          pressedScale: 0.95,
                          onTap: () => ref
                              .read(playerProvider.notifier)
                              .playTrack(tracks.first),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: c.accent,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.play_arrow_rounded,
                                  size: 18,
                                  color: Colors.white,
                                ),
                                SizedBox(width: 4),
                                Text(
                                  '播放全部',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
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
          if (view.fallback)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                view.error == null
                    ? '暂无云盘歌曲，已回退演示数据'
                    : '${view.error} · 已回退演示数据',
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          const SizedBox(height: 16),
          SectionHeader(title: '云盘歌曲 ${tracks.length} 首'),
          const SizedBox(height: 6),
          for (var i = 0; i < tracks.length; i++)
            TrackTile(track: tracks[i], index: i),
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
