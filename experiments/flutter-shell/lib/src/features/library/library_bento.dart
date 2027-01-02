import 'package:flutter/material.dart';

import '../../data/mock_data.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';

// 演示统计：与历史日推页的最近七天、每天四首保持一致。
const _dailyHas = <bool>[true, true, true, true, false, true, true];
const _weekMinutes = <int>[42, 68, 35, 96, 120, 74, 58];
const _weekPlays = <int>[6, 11, 5, 17, 22, 13, 9];

/// DEV f1d159ff 的收藏横幅和三个等宽快捷入口。手持端使用自己的入口卡。
class LibraryBento extends StatelessWidget {
  const LibraryBento({
    super.key,
    required this.onOpenLiked,
    required this.onPlayLiked,
    required this.onNavigate,
  });

  final VoidCallback onOpenLiked;
  final VoidCallback onPlayLiked;
  final ValueChanged<ZtView> onNavigate;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      final compact = width <= 760;
      final dailyDates = _dailyHas.where((has) => has).length;
      final dailyCount = 4 + _dailyHas.lastIndexWhere((has) => has) % 3;
      final totalMinutes = _weekMinutes.fold<int>(0, (sum, v) => sum + v);
      final totalPlays = _weekPlays.fold<int>(0, (sum, v) => sum + v);
      final inHours = totalMinutes >= 600;
      final entries = [
        _Shortcut(
          key: const ValueKey('library-cloud-open'),
          icon: Icons.cloud_outlined,
          title: '网易云云盘',
          value: '$ztCloudCount',
          unit: '首',
          detail: '我的上传 · 已用 3.6G / 5G',
          compact: compact,
          onTap: () => onNavigate(ZtView.cloudDisk),
        ),
        _Shortcut(
          key: const ValueKey('library-daily-open'),
          icon: Icons.calendar_today_outlined,
          title: '历史日推',
          value: '$dailyDates',
          unit: '天',
          detail: '今天 · $dailyCount 首',
          compact: compact,
          onTap: () => onNavigate(ZtView.dailyHistory),
        ),
        _Shortcut(
          key: const ValueKey('library-stats-open'),
          icon: Icons.graphic_eq,
          title: '听歌统计',
          value: '${inHours ? totalMinutes ~/ 60 : totalMinutes}',
          unit: inHours ? '小时' : '分钟',
          detail: '近 7 天 $totalPlays 次播放',
          compact: compact,
          onTap: () => onNavigate(ZtView.listeningStats),
        ),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          _LikedFeature(width: width, onOpen: onOpenLiked, onPlay: onPlayLiked),
          Row(
              spacing: 14,
              children: [for (final entry in entries) Expanded(child: entry)]),
        ],
      );
    });
  }
}

class _LikedFeature extends StatelessWidget {
  const _LikedFeature(
      {required this.width, required this.onOpen, required this.onPlay});

  final double width;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final compact = width <= 760;
    final artSize = compact ? 112.0 : 172.0;
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('为你收藏',
            style: TextStyle(
                fontSize: 12,
                letterSpacing: 0.96,
                fontWeight: FontWeight.w700,
                color: c.accent)),
        const SizedBox(height: 5),
        Semantics(
          header: true,
          child: Text(ztLikedPlaylist.name,
              style: TextStyle(
                fontSize: (MediaQuery.sizeOf(context).width * 0.032)
                    .clamp(28.0, 38.0),
                fontWeight: FontWeight.w700,
                height: 1.12,
                color: c.text,
              )),
        ),
        const SizedBox(height: 5),
        Text('${ztLikedPlaylist.trackCount} 首歌曲',
            style: TextStyle(
                fontSize: 14,
                color: c.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()])),
        if (!compact) ...[
          const SizedBox(height: 7),
          Text('收藏的每一首歌，都在这里安静地等你。',
              style:
                  TextStyle(fontSize: 13, height: 1.55, color: c.textTertiary)),
        ],
      ],
    );
    final actions = LibraryPlaylistActions(
      playKey: const ValueKey('library-liked-play'),
      openKey: const ValueKey('library-liked-open'),
      onPlay: onPlay,
      onOpen: onOpen,
    );
    final art = Padding(
      padding: EdgeInsets.only(right: compact ? 4 : 12),
      child:
          SizedBox.square(dimension: artSize, child: _LikedArt(onOpen: onOpen)),
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 224),
      padding: compact
          ? const EdgeInsets.all(18)
          : const EdgeInsets.symmetric(vertical: 26, horizontal: 34),
      decoration: BoxDecoration(
        color: c.elevated,
        gradient: RadialGradient(
          center: const Alignment(0.76, -1),
          radius: 1.55,
          colors: [
            Color.alphaBlend(c.accent.withValues(alpha: 0.15), c.elevated),
            c.elevated
          ],
        ),
        border: Border.all(color: c.divider),
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        boxShadow:
            ZtShadows.sm(dark: Theme.of(context).brightness == Brightness.dark),
      ),
      child: width < 420
          ? Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 16,
              children: [art, copy, actions])
          : Row(spacing: compact ? 24 : 28, children: [
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 17,
                      children: [copy, actions])),
              art,
            ]),
    );
  }
}

/// 收藏横幅与唱片架均将播放队列和进入详情分开。
class LibraryPlaylistActions extends StatelessWidget {
  const LibraryPlaylistActions(
      {super.key,
      required this.playKey,
      required this.openKey,
      required this.onPlay,
      required this.onOpen});

  final Key playKey;
  final Key openKey;
  final VoidCallback? onPlay;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    const padding = EdgeInsets.symmetric(horizontal: 18);
    const size = Size(0, 38);
    const text = TextStyle(fontSize: 13, fontWeight: FontWeight.w500);
    return Wrap(spacing: 10, runSpacing: 8, children: [
      FilledButton.icon(
        key: playKey,
        onPressed: onPlay,
        icon: const Icon(Icons.play_arrow_rounded, size: 16),
        label: const Text('播放'),
        style: FilledButton.styleFrom(
          minimumSize: size,
          padding: padding,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: Colors.white,
          textStyle: text.copyWith(fontWeight: FontWeight.w700),
        ).copyWith(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (onPlay == null) return c.accent.withValues(alpha: 0.6);
            return states.contains(WidgetState.hovered)
                ? c.accentHover
                : c.accent;
          }),
          overlayColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.focused) ||
                      states.contains(WidgetState.pressed)
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.transparent),
        ),
      ),
      OutlinedButton(
        key: openKey,
        onPressed: onOpen,
        style: OutlinedButton.styleFrom(
          minimumSize: size,
          padding: padding,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: c.text,
          textStyle: text,
        ).copyWith(
          overlayColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.focused) ||
                      states.contains(WidgetState.pressed)
                  ? c.text.withValues(alpha: 0.08)
                  : Colors.transparent),
          backgroundColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.hovered)
                  ? c.hover
                  : Colors.transparent),
          side: WidgetStateProperty.resolveWith((states) => BorderSide(
              color: states.contains(WidgetState.hovered)
                  ? c.borderStrong
                  : c.divider)),
        ),
        child: const Text('打开歌单'),
      ),
    ]);
  }
}

class _LikedArt extends StatelessWidget {
  const _LikedArt({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final radius = BorderRadius.circular(ZtRadii.xl);
    final tracks = ztLikedPlaylist.tracks;
    return Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
      for (final (angle, alpha, offset) in const [
        (-0.105, 0.72, Offset(-10, 4)),
        (0.087, 0.5, Offset(10, -4))
      ])
        Transform.rotate(
            angle: angle,
            child: Transform.translate(
                offset: offset,
                child: DecoratedBox(
                    decoration: BoxDecoration(
                  color: c.surface.withValues(alpha: alpha),
                  border: Border.all(color: c.divider),
                  borderRadius: radius,
                )))),
      Container(
        decoration: BoxDecoration(
          color: c.layer,
          border: Border.all(color: c.divider),
          borderRadius: radius,
          boxShadow: const [
            BoxShadow(
                color: Color(0x38000000), blurRadius: 26, offset: Offset(0, 12))
          ],
        ),
        clipBehavior: Clip.antiAlias,
        // ponytail: 演示封面只取三列静态相位；接入真实封面后再按可见性滚动。
        child: ExcludeSemantics(
            child: LayoutBuilder(builder: (context, constraints) {
          if (tracks.isEmpty)
            return Icon(Icons.favorite, color: c.accent, size: 48);
          final tile = constraints.maxWidth / 3;
          return Stack(children: [
            for (var i = 0; i < 12; i++)
              Positioned(
                left: (i % 3) * tile,
                top: (i ~/ 3 - (i % 3) / 3) * tile,
                child: CoverArt(
                    colors: tracks[i % tracks.length].coverColors,
                    label: tracks[i % tracks.length].coverLabel,
                    size: tile,
                    radius: 0),
              ),
          ]);
        })),
      ),
      TextButton(
        key: const ValueKey('library-liked-card'),
        onPressed: onOpen,
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: radius),
          foregroundColor: Colors.white,
        ).copyWith(
          overlayColor: WidgetStateProperty.resolveWith((states) =>
              states.contains(WidgetState.focused) ||
                      states.contains(WidgetState.pressed)
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.transparent),
        ),
        child: Semantics(
            label: '打开我喜欢的音乐，${ztLikedPlaylist.trackCount} 首歌曲',
            child: const SizedBox.expand()),
      ),
    ]);
  }
}

class _Shortcut extends StatefulWidget {
  const _Shortcut(
      {super.key,
      required this.icon,
      required this.title,
      required this.value,
      required this.unit,
      required this.detail,
      required this.compact,
      required this.onTap});

  final IconData icon;
  final String title;
  final String value;
  final String unit;
  final String detail;
  final bool compact;
  final VoidCallback onTap;

  @override
  State<_Shortcut> createState() => _ShortcutState();
}

class _ShortcutState extends State<_Shortcut> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(ZtRadii.xl);
    return AnimatedContainer(
      duration: ZtMotion.effective(context, const Duration(milliseconds: 200)),
      curve: ZtMotion.outExpo,
      transform: Matrix4.translationValues(
          0, _hover && !ZtMotion.reduced(context) ? -2 : 0, 0),
      decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow:
              _hover ? ZtShadows.md(dark: dark) : ZtShadows.sm(dark: dark)),
      child: TextButton(
        onHover: (value) => setState(() => _hover = value),
        onPressed: widget.onTap,
        style: TextButton.styleFrom(
          padding: widget.compact
              ? const EdgeInsets.fromLTRB(12, 14, 10, 12)
              : const EdgeInsets.fromLTRB(18, 16, 18, 15),
          shape: RoundedRectangleBorder(
              borderRadius: radius,
              side: BorderSide(color: _hover ? c.borderStrong : c.divider)),
          backgroundColor: c.elevated,
          foregroundColor: c.text,
          overlayColor: Colors.transparent,
          textStyle: const TextStyle(fontWeight: FontWeight.w400),
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                        color: c.accentSoft,
                        borderRadius: BorderRadius.circular(ZtRadii.sm)),
                    child: Icon(widget.icon, size: 16, color: c.accent)),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: c.textSecondary))),
                if (!widget.compact)
                  Icon(Icons.chevron_right_rounded,
                      size: 18, color: c.textTertiary),
              ]),
              const SizedBox(height: 8),
              Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  spacing: 4,
                  children: [
                    Flexible(
                        child: Text(widget.value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 26,
                                height: 1.1,
                                fontWeight: FontWeight.w700,
                                color: c.text,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ]))),
                    Text(widget.unit,
                        style: TextStyle(fontSize: 12, color: c.textTertiary)),
                  ]),
              const SizedBox(height: 4),
              Text(widget.detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12, height: 1.45, color: c.textTertiary)),
            ]),
      ),
    );
  }
}
