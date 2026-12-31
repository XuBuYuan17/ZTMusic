import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_status.dart';
import '../models/models.dart';
import '../state/liked_providers.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/editorial_hero.dart';
import '../widgets/editorial_track_row.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

/// 我喜欢的音乐整页，对照原仓库 `src/lib/pages/pc/Liked.svelte` +
/// `EditorialCollectionHero.svelte` + `EditorialTrackSurface.svelte`：
/// 编辑式头图（资料库 · 歌单 / 我喜欢的音乐 / 你收藏的歌曲都会保存在这里 · 哲听 · N 首歌曲 / 播放）
/// + 单行曲目列表。与最近播放、云盘共用同一套头图与行组件。
///
/// [likedServiceAvailableProvider] 为 true 时走真实 `likelist` + `songDetail`；
/// 不可用、加载失败或结果为空时回退 [ztLikedPlaylist] 演示数据。
/// 手持端（[LikedPage.isMobile]）保持原有的紧凑版式不动。
class LikedPage extends ConsumerStatefulWidget {
  const LikedPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<LikedPage> createState() => _LikedPageState();
}

/// 一次 watch 出来的展示态，PC 与手持端两条版式共用。
class _LikedView {
  const _LikedView({
    required this.tracks,
    required this.fallback,
    required this.loading,
    this.error,
  });

  final List<ZtTrack> tracks;

  /// 服务可用、已加载完但真实列表为空：页面回退演示数据并提示。
  final bool fallback;
  final bool loading;
  final String? error;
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

  _LikedView _resolve() {
    final bool available = ref.watch(likedServiceAvailableProvider);
    final LikedState liked = ref.watch(likedProvider);
    final bool hasReal = available && liked.tracks.isNotEmpty;
    return _LikedView(
      tracks: hasReal ? liked.tracks : ztLikedPlaylist.tracks,
      fallback:
          available && !liked.loading && liked.loaded && liked.tracks.isEmpty,
      loading: available && liked.loading && liked.tracks.isEmpty,
      error: liked.error,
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
    final _LikedView view = _resolve();
    final List<ZtTrack> tracks = view.tracks;
    // 原版 heroMeta 的三个 span 合成一行，语义不变。
    final String meta =
        '你收藏的歌曲都会保存在这里 · 哲听 · ${tracks.length} 首歌曲';

    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 28),
      children: <Widget>[
        if (view.loading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载我喜欢的音乐',
            detail: '正在从网易云获取喜欢列表',
          )
        else ...<Widget>[
          ZtEditorialHero(
            title: '我喜欢的音乐',
            tag: '资料库 · 歌单',
            tone: ZtEditorialTone.liked,
            fallbackIcon: Icons.favorite,
            meta: meta,
            coverColors: tracks.isEmpty ? null : tracks.first.coverColors,
            coverLabel: tracks.isEmpty ? null : tracks.first.coverLabel,
            onBack: _desktopBack,
            actions: tracks.isEmpty
                ? null
                : ZtEditorialPlayButton(
                    label: '播放',
                    semanticLabel: '播放我喜欢的音乐',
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
                    ? '喜欢列表为空，已回退演示数据'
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
                message: '还没有喜欢的歌曲',
                detail: '在播放时点击喜欢按钮添加',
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
    final _LikedView view = _resolve();
    final List<ZtTrack> tracks = view.tracks;
    final ZtPlaylist playlist = ztLikedPlaylist;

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
              Text('资料库 · 歌单', style: TextStyle(fontSize: 12, color: c.textTertiary)),
            ],
          ),
        const SizedBox(height: 10),
        if (view.loading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在加载我喜欢的音乐',
            detail: '正在从网易云获取喜欢列表',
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
                  Color(0xFF3A1418),
                  Color(0xFF1A0D12),
                  Color(0xFF141414),
                ],
              ),
              border: Border.all(color: c.divider),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                CoverArt(
                  colors: playlist.coverColors,
                  label: playlist.coverLabel,
                  size: 88,
                  radius: ZtRadii.poster,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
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
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '你收藏的歌曲都会保存在这里 · 哲听 · ${tracks.length} 首歌曲',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.white.withValues(alpha: 0.68),
                        ),
                      ),
                      if (tracks.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 12),
                        ZtPressable(
                          borderRadius: BorderRadius.circular(20),
                          semanticLabel: '播放我喜欢的音乐',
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
                                  '播放',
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
                    ? '喜欢列表为空，已回退演示数据'
                    : '${view.error} · 已回退演示数据',
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ),
          const SizedBox(height: 16),
          if (tracks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  '还没有喜欢的歌曲',
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              ),
            )
          else ...<Widget>[
            SectionHeader(title: '歌曲 ${tracks.length} 首'),
            const SizedBox(height: 6),
            for (var i = 0; i < tracks.length; i++)
              TrackTile(track: tracks[i], index: i),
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
