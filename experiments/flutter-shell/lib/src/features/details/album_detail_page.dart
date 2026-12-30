import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';
import '../../widgets/section_header.dart';
import '../../widgets/track_tile.dart';

// ---------------------------------------------------------------------------
// 演示数据（UI 先行；对应原仓库 `services/details.ts` 的 loadAlbumDetail：
// detail.name / coverImgUrl / artist / publishTime / trackCount / description / tracks）
// ---------------------------------------------------------------------------

const _albumName = '夜航';
const _albumArtist = '林间信';
const _releaseDate = '2025-11-28';
const _publisher = '屿声音乐 / 独立发行';

const _albumColors = <Color>[Color(0xFF8E7CFF), Color(0xFF2E3A8C)];

const _intro =
    '《夜航》是林间信的第四张录音室专辑，收录 8 首作品，从录制到混音历时十四个月。'
    '专辑的起点是一次从广州到长沙的夜行车：窗外没有路灯，只有服务区的灯一段一段往后退，'
    '他把当时哼的旋律录在手机里，回来变成了同名曲的副歌。\n'
    '整张唱片以「出发—迷路—天亮」排列曲目，吉他与合成器的比重被刻意压低，'
    '留出空间给环境采样：车门提示音、雨点打在铁皮雨棚上、凌晨便利店的冷柜嗡鸣。';

const _tracks = <ZtTrack>[
  ZtTrack(
    id: 'demo-album-1',
    title: '夜航',
    artist: '林间信',
    album: '夜航',
    duration: '4:00',
    coverColors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
    coverLabel: '夜',
  ),
  ZtTrack(
    id: 'demo-album-2',
    title: '灯下白',
    artist: '林间信',
    album: '夜航',
    duration: '3:48',
    coverColors: [Color(0xFFF0B77A), Color(0xFF6B3B1E)],
    coverLabel: '灯',
  ),
  ZtTrack(
    id: 'demo-album-3',
    title: '服务区',
    artist: '林间信',
    album: '夜航',
    duration: '2:56',
    coverColors: [Color(0xFF9AB0C8), Color(0xFF2A3B52)],
    coverLabel: '服',
  ),
  ZtTrack(
    id: 'demo-album-4',
    title: '光的角落',
    artist: '林间信',
    album: '夜航',
    duration: '3:36',
    coverColors: [Color(0xFF5FC7B4), Color(0xFF14494A)],
    coverLabel: '光',
  ),
  ZtTrack(
    id: 'demo-album-5',
    title: '迟来的雪',
    artist: '林间信',
    album: '夜航',
    duration: '4:21',
    coverColors: [Color(0xFFA9C4E8), Color(0xFF2C4468)],
    coverLabel: '雪',
  ),
  ZtTrack(
    id: 'demo-album-6',
    title: '把窗摇下来',
    artist: '林间信',
    album: '夜航',
    duration: '3:12',
    coverColors: [Color(0xFFD98A3D), Color(0xFF3F2A14)],
    coverLabel: '窗',
  ),
  ZtTrack(
    id: 'demo-album-7',
    title: '长夜将尽',
    artist: '林间信',
    album: '夜航',
    duration: '4:44',
    coverColors: [Color(0xFF7B6CD6), Color(0xFF241C48)],
    coverLabel: '长',
  ),
  ZtTrack(
    id: 'demo-album-8',
    title: '晚安，城市',
    artist: '林间信',
    album: '夜航',
    duration: '5:03',
    coverColors: [Color(0xFF5C7D76), Color(0xFF1B2B2A)],
    coverLabel: '晚',
  ),
];

/// 专辑详情页，对照原仓库 `src/lib/pages/PlaylistPage.svelte` 的专辑复用壳
/// （`detailType="专辑"`）：编辑式头图（封面 + 专辑标记 + 标题 + 歌手 / 发行日期 / 曲目数）、
/// 播放全部 / 收藏、曲目列表与简介。
class AlbumDetailPage extends ConsumerWidget {
  const AlbumDetailPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  /// 曲目总时长：演示数据用 mm:ss 字符串，汇总成「N 分钟」。
  String _totalMinutes(List<ZtTrack> tracks) {
    var seconds = 0;
    for (final track in tracks) {
      final parts = track.duration.split(':');
      if (parts.length != 2) continue;
      seconds += (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
    }
    final minutes = (seconds / 60).round();
    return minutes > 0 ? '约 $minutes 分钟' : '不到 1 分钟';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    final mobile = isMobile;
    final pad = mobile ? 16.0 : 8.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, mobile ? 10 : 8, pad, 28),
      children: [
        if (onBack != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ZtPressable(
              pressedScale: 0.88,
              semanticLabel: '返回',
              onTap: onBack,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.arrow_back, size: 22, color: c.text),
              ),
            ),
          ),
        _hero(c, mobile, ref),
        const SizedBox(height: 16),
        _AlbumTabsView(tracks: _tracks, intro: _intro, mobile: mobile),
      ],
    );
  }

  Widget _hero(ZtColors c, bool mobile, WidgetRef ref) {
    final coverSize = mobile ? 108.0 : 148.0;
    return Container(
      padding: EdgeInsets.all(mobile ? 16 : 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF1D1A3A), Color(0xFF241C48), Color(0xFF141414)],
        ),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'ALBUM · 专辑',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.5,
              color: Colors.white.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              CoverArt(
                colors: _albumColors,
                label: '夜',
                size: coverSize,
                radius: ZtRadii.poster,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _albumName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: mobile ? 24 : 30,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _albumArtist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.white.withValues(alpha: 0.82)),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _metaChip('发行 $_releaseDate'),
                        _metaChip('${_tracks.length} 首曲目'),
                        _metaChip(_totalMinutes(_tracks)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _Pill(
                icon: Icons.play_arrow_rounded,
                label: '播放全部',
                background: c.accent,
                foreground: Colors.white,
                onTap: () => ref.read(playerProvider.notifier).playTrack(_tracks.first),
              ),
              const SizedBox(width: 10),
              _FavoritePill(albumName: _albumName),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metaChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
      ),
    );
  }
}

/// 深色头图上的胶囊按钮：实底（主操作）或玻璃底（次操作 / 已生效态）。
class _Pill extends StatelessWidget {
  const _Pill({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.background,
    required this.foreground,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      pressedScale: 0.95,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: foreground),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w700, color: foreground),
            ),
          ],
        ),
      ),
    );
  }
}

/// 收藏按钮：本地切换收藏态（原页面对接 `subscribeAlbum`，此处仅演示交互）。
class _FavoritePill extends StatefulWidget {
  const _FavoritePill({required this.albumName});

  final String albumName;

  @override
  State<_FavoritePill> createState() => _FavoritePillState();
}

class _FavoritePillState extends State<_FavoritePill> {
  bool _saved = false;

  void _toggle() {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    setState(() => _saved = !_saved);
    messenger?.showSnackBar(
      SnackBar(
        content: Text(_saved ? '已收藏《${widget.albumName}》（演示）' : '已取消收藏（演示）'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _Pill(
      icon: _saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      label: _saved ? '已收藏' : '收藏',
      background: _saved ? Colors.white : Colors.white.withValues(alpha: 0.14),
      foreground: _saved ? const Color(0xFF141414) : Colors.white,
      onTap: _toggle,
    );
  }
}

/// 「曲目列表 / 简介」分段标签：原页面把简介放在头图展开区，这里做成标签便于窄屏使用。
class _AlbumTabsView extends StatefulWidget {
  const _AlbumTabsView({
    required this.tracks,
    required this.intro,
    required this.mobile,
  });

  final List<ZtTrack> tracks;
  final String intro;
  final bool mobile;

  @override
  State<_AlbumTabsView> createState() => _AlbumTabsViewState();
}

class _AlbumTabsViewState extends State<_AlbumTabsView> {
  static const _tabs = <String>['曲目列表', '简介'];

  int _tab = 0;
  bool _introExpanded = false;

  void _selectTab(int index) {
    if (_tab == index) return;
    setState(() => _tab = index);
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _tabSwitcher(c),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: ZtMotion.effective(context, ZtMotion.medium),
          child: KeyedSubtree(key: ValueKey<int>(_tab), child: _tabBody(c)),
        ),
      ],
    );
  }

  Widget _tabBody(ZtColors c) {
    switch (_tab) {
      case 0:
        return _tracksTab(c);
      default:
        return _introTab(c);
    }
  }

  Widget _tabSwitcher(ZtColors c) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(
              child: ZtPressable(
                onTap: () => _selectTab(i),
                semanticLabel: _tabs[i],
                borderRadius: BorderRadius.circular(10),
                pressedScale: 0.98,
                child: AnimatedContainer(
                  duration: ZtMotion.effective(context, ZtMotion.fast),
                  curve: ZtMotion.standard,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _tab == i ? c.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    _tab == i ? '${_tabs[i]} ${widget.tracks.length}' : _tabs[i],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: _tab == i ? FontWeight.w700 : FontWeight.w500,
                      color: _tab == i ? c.text : c.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tracksTab(ZtColors c) {
    final tracks = widget.tracks;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: '曲目列表 ${tracks.length} 首'),
        const SizedBox(height: 6),
        for (var i = 0; i < tracks.length; i++) TrackTile(track: tracks[i], index: i),
        const SizedBox(height: 10),
        Text(
          '点击曲目即播放（演示数据，未接入真实音源）',
          style: TextStyle(fontSize: 11, color: c.textTertiary),
        ),
      ],
    );
  }

  Widget _introTab(ZtColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: '专辑简介'),
        const SizedBox(height: 10),
        Text(
          widget.intro,
          maxLines: _introExpanded ? null : (widget.mobile ? 6 : 4),
          overflow: _introExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, height: 1.75, color: c.textSecondary),
        ),
        const SizedBox(height: 8),
        ZtPressable(
          onTap: () => setState(() => _introExpanded = !_introExpanded),
          semanticLabel: _introExpanded ? '收起简介' : '展开简介',
          borderRadius: BorderRadius.circular(8),
          pressedScale: 0.96,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _introExpanded ? '收起' : '展开',
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: c.accent),
                ),
                Icon(
                  _introExpanded ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: c.accent,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        _InfoRow(label: '歌手', value: _albumArtist),
        _InfoRow(label: '发行时间', value: _releaseDate),
        _InfoRow(label: '发行公司', value: _publisher),
        _InfoRow(label: '曲目数', value: '${widget.tracks.length} 首'),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(label, style: TextStyle(fontSize: 12, color: c.textTertiary)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.text),
            ),
          ),
        ],
      ),
    );
  }
}
