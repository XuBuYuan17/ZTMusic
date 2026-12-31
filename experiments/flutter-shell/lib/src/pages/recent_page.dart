import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_status.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../state/recent_providers.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/editorial_hero.dart';
import '../widgets/editorial_track_row.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

/// 最近播放整页，对照原仓库 `src/lib/pages/pc/Recent.svelte` +
/// `EditorialCollectionHero.svelte` + `EditorialTrackSurface.svelte`：
/// 编辑式头图（聆听足迹 / 最近播放 / 共 N 首歌曲 · 网易云 N / 播放全部）+ 单行曲目列表。
///
/// [recentServiceAvailableProvider] 为 true 时走真实 `recentPlayedSongs`；
/// 不可用、加载失败或结果为空时回退 [ztRecentTracks] 演示数据，并在头图下留一行小字。
/// 手持端（[RecentPage.isMobile]）保持原有的紧凑版式不动。
class RecentPage extends ConsumerStatefulWidget {
  const RecentPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<RecentPage> createState() => _RecentPageState();
}

/// 一次 watch 出来的展示态，PC 与手持端两条版式共用。
class _RecentView {
  const _RecentView({
    required this.tracks,
    required this.hasReal,
    required this.fallback,
    required this.loading,
    this.error,
  });

  final List<ZtTrack> tracks;
  final bool hasReal;

  /// 服务可用、已加载完但真实列表为空：页面回退演示数据并提示。
  final bool fallback;
  final bool loading;
  final String? error;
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

  _RecentView _resolve() {
    final bool available = ref.watch(recentServiceAvailableProvider);
    final RecentPlayedState recent = ref.watch(recentPlayedProvider);
    final bool hasReal = available && recent.tracks.isNotEmpty;
    return _RecentView(
      tracks: hasReal ? recent.tracks : ztRecentTracks,
      hasReal: hasReal,
      fallback:
          available && !recent.loading && recent.loaded && recent.tracks.isEmpty,
      loading: available && recent.loading && recent.tracks.isEmpty,
      error: recent.error,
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
    final _RecentView view = _resolve();
    final List<ZtTrack> tracks = view.tracks;
    // 原版 heroMeta：`共 N 首歌曲` + 来源汇总（未登录时是「本地记录」）。
    final String meta = view.hasReal
        ? '共 ${tracks.length} 首歌曲 · 网易云 ${tracks.length}'
        : '共 ${tracks.length} 首歌曲 · 本地记录';

    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 28),
      children: <Widget>[
        if (view.loading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载最近播放',
            detail: '正在从网易云获取最近播放记录',
          )
        else ...<Widget>[
          ZtEditorialHero(
            title: '最近播放',
            tag: '聆听足迹',
            tone: ZtEditorialTone.recent,
            fallbackIcon: Icons.history,
            meta: meta,
            coverColors: tracks.isEmpty ? null : tracks.first.coverColors,
            coverLabel: tracks.isEmpty ? null : tracks.first.coverLabel,
            onBack: _desktopBack,
            actions: tracks.isEmpty
                ? null
                : ZtEditorialPlayButton(
                    label: '播放全部',
                    semanticLabel: '播放全部最近播放',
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
                    ? '暂无播放记录，已回退演示数据'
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
                message: '还没有播放记录',
                detail: '去首页听听歌吧',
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
    final _RecentView view = _resolve();
    final List<ZtTrack> tracks = view.tracks;
    final String countLabel = view.hasReal
        ? '共 ${tracks.length} 首歌曲 · 网易云记录'
        : '共 ${tracks.length} 首歌曲 · 本地记录';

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
              Text('聆听足迹', style: TextStyle(fontSize: 12, color: c.textTertiary)),
            ],
          ),
        const SizedBox(height: 10),
        if (view.loading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载最近播放',
            detail: '正在从网易云获取最近播放记录',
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
                  Color(0xFF1F2A44),
                  Color(0xFF161C2C),
                  Color(0xFF141414),
                ],
              ),
              border: Border.all(color: c.divider),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                CoverArt(
                  colors: tracks.first.coverColors,
                  label: tracks.first.coverLabel,
                  size: 88,
                  radius: ZtRadii.poster,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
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
                    ? '暂无播放记录，已回退演示数据'
                    : '${view.error} · 已回退演示数据',
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          const SizedBox(height: 16),
          SectionHeader(title: '曲目 ${tracks.length} 首'),
          const SizedBox(height: 6),
          for (var i = 0; i < tracks.length; i++)
            TrackTile(track: tracks[i], index: i),
        ],
      ],
    );
  }
}
