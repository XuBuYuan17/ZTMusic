import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import 'library_track_row.dart';

/// 演示数据：原版这几张卡全部读真实接口，取不到时显示占位。
const _cloudCapacityLabel = '3.6G / 5G';
const _cloudProgress = 0.72;
const _dailyHas = <bool>[true, true, true, true, false, true, true];
const _weekMinutes = <int>[42, 68, 35, 96, 120, 74, 58];
const _weekPlays = <int>[6, 11, 5, 17, 22, 13, 9];
const _weekdayNames = ['一', '二', '三', '四', '五', '六', '日'];

/// 资料库 bento 网格，对照原版 `src/lib/components/library/LibraryBento.svelte`
/// 的 `.library-hero` / `.library-entry` 系列样式：
/// 左侧整方的「我喜欢的音乐」大卡，右侧云盘整宽 + 历史日推 / 听歌统计两张小卡。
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

  static const double _gap = 14;
  static const double _innerGap = 10;

  /// 右侧小卡的自然高度下限：原版靠 `overflow: hidden` 兜住，Flutter 会溢出报警，
  /// 所以整行高度取「大卡方形高度」与「两张小卡所需高度」的较大值。
  static const double _minEntryHeight = 158;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        // 原版 @media (max-width: 700px) 收成单列，窄窗口同样退让。
        if (width < 700) {
          return Column(
            children: [
              AspectRatio(
                aspectRatio: 2,
                child: _LikedCard(onOpen: onOpenLiked, onPlay: onPlayLiked),
              ),
              const SizedBox(height: _innerGap),
              SizedBox(
                height: _minEntryHeight,
                child: _CloudEntry(onTap: () => onNavigate(ZtView.cloudDisk)),
              ),
              const SizedBox(height: _innerGap),
              SizedBox(
                height: _minEntryHeight,
                child: Row(
                  children: [
                    Expanded(child: _DailyEntry(onNavigate: onNavigate)),
                    const SizedBox(width: _innerGap),
                    Expanded(child: _StatsEntry(onNavigate: onNavigate)),
                  ],
                ),
              ),
            ],
          );
        }

        // grid-template-columns: clamp(220px, 38%, 420px) minmax(0, 1fr)
        final left = (width * 0.38).clamp(220.0, 420.0);
        final right = width - left - _gap;
        // 大卡 aspect-ratio: 1，右列 align-self: stretch 平分两行。
        final entriesHeight = _minEntryHeight * 2 + _innerGap;
        final heroHeight = left > entriesHeight ? left : entriesHeight;
        final rowHeight = (heroHeight - _innerGap) / 2;

        return SizedBox(
          height: heroHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: left,
                height: heroHeight,
                child: _LikedCard(onOpen: onOpenLiked, onPlay: onPlayLiked),
              ),
              const SizedBox(width: _gap),
              SizedBox(
                width: right,
                child: Column(
                  children: [
                    SizedBox(
                      height: rowHeight,
                      child: _CloudEntry(onTap: () => onNavigate(ZtView.cloudDisk)),
                    ),
                    const SizedBox(height: _innerGap),
                    SizedBox(
                      height: rowHeight,
                      child: Row(
                        children: [
                          Expanded(child: _DailyEntry(onNavigate: onNavigate)),
                          const SizedBox(width: _innerGap),
                          Expanded(child: _StatsEntry(onNavigate: onNavigate)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// `.library-entry` 外壳：14px 内边距、16px 圆角、顶部略亮的竖向渐变。
///
/// hover 对照 `src/lib/components/library/LibraryBento.svelte:150-151`：
/// `transition: border-color 150ms ease, background 150ms ease`，边框由 `--border`
/// 提到 `color-mix(text 20%, border)`，渐变顶色由 `color-mix(text 3%, surface)`
/// 提到 6%。原版没有位移，只有描边 + 底色高亮。
class _EntryShell extends StatefulWidget {
  const _EntryShell({required this.child, this.onTap, this.semanticLabel});

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  State<_EntryShell> createState() => _EntryShellState();
}

class _EntryShellState extends State<_EntryShell> {
  static const Duration _hoverDuration = Duration(milliseconds: 150);

  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool reduced = ZtMotion.reduced(context);
    final bool hovered = _hovered && !reduced;
    final Color top = Color.alphaBlend(
      c.text.withValues(alpha: hovered ? 0.06 : 0.03),
      c.surface,
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: ZtPressable(
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        pressedScale: 0.99,
        semanticLabel: widget.semanticLabel,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : _hoverDuration,
          curve: ZtMotion.standard,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ZtRadii.lg),
            border: Border.all(
              color: Color.alphaBlend(
                c.text.withValues(alpha: hovered ? 0.20 : 0.0),
                c.divider,
              ),
            ),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[top, c.surface],
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _EntryHead extends StatelessWidget {
  const _EntryHead({
    required this.icon,
    required this.title,
    this.aside,
    this.hint = false,
  });

  final IconData icon;
  final String title;
  final String? aside;
  final bool hint;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final iconTint = Color.alphaBlend(c.accent.withValues(alpha: 0.7), c.textSecondary);
    return Row(
      children: [
        Icon(icon, size: 15, color: iconTint),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.text),
          ),
        ),
        if (aside != null) ...[
          const SizedBox(width: 8),
          Text(
            aside!,
            style: TextStyle(
              fontSize: 10,
              color: hint ? c.accent : c.textTertiary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }
}

class _EntryStat extends StatelessWidget {
  const _EntryStat({required this.value, required this.unit});

  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w700,
            height: 1.05,
            color: c.text,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            unit,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _EntryMeta extends StatelessWidget {
  const _EntryMeta(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: c.textSecondary),
    );
  }
}

/// `.library-favorite`：封面瀑布流 + 底部压暗渐变 + 左下标题 + 右下红色播放键。
class _LikedCard extends StatefulWidget {
  const _LikedCard({required this.onOpen, required this.onPlay});

  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  State<_LikedCard> createState() => _LikedCardState();
}

class _LikedCardState extends State<_LikedCard> {
  /// `.library-favorite`（`LibraryBento.svelte:126-127`）hover 只提描边：
  /// `transition: border-color 150ms ease` → `color-mix(text 26%, border)`；
  /// `.library-favorite__play`（同文件 144-145）`transition: scale 150ms ease,
  /// background-color 150ms ease`，hover `scale 1.06`。
  static const Duration _hoverDuration = Duration(milliseconds: 150);

  bool _hovered = false;
  bool _playHovered = false;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool reduced = ZtMotion.reduced(context);
    final bool hovered = _hovered && !reduced;
    final bool playHovered = _playHovered && !reduced;
    final Duration duration = reduced ? Duration.zero : _hoverDuration;
    final List<ZtTrack> covers = ztLikedPlaylist.tracks;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: ZtPressable(
        key: const ValueKey('library-liked-card'),
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        pressedScale: 0.995,
        semanticLabel: '打开我喜欢的音乐，${ztLikedPlaylist.trackCount} 首歌曲',
        onTap: widget.onOpen,
        child: AnimatedContainer(
          duration: duration,
          curve: ZtMotion.standard,
          decoration: BoxDecoration(
            color: c.layer,
            borderRadius: BorderRadius.circular(ZtRadii.lg),
            border: Border.all(
              color: Color.alphaBlend(
                c.text.withValues(alpha: hovered ? 0.26 : 0.0),
                c.divider,
              ),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Positioned.fill(child: _LikedMosaic(tracks: covers)),
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        stops: const [0.0, 0.11, 0.19, 0.27, 1.0],
                        colors: [
                          Colors.black.withValues(alpha: 0.94),
                          Colors.black.withValues(alpha: 0.52),
                          Colors.black.withValues(alpha: 0.12),
                          Colors.black.withValues(alpha: 0.0),
                          Colors.black.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 16,
                right: 74,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '我喜欢的音乐',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                        color: Colors.white,
                        shadows: [
                          Shadow(color: Color(0x73000000), blurRadius: 3, offset: Offset(0, 1)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${ztLikedPlaylist.trackCount} 首歌曲',
                      style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.86)),
                    ),
                  ],
                ),
              ),
              Positioned(
                right: 14,
                bottom: 14,
                child: MouseRegion(
                  onEnter: (_) => setState(() => _playHovered = true),
                  onExit: (_) => setState(() => _playHovered = false),
                  child: AnimatedScale(
                    scale: playHovered ? 1.06 : 1.0,
                    duration: duration,
                    curve: Curves.easeOut,
                    child: ZtPressable(
                      key: const ValueKey('library-liked-play'),
                      pressedScale: 0.92,
                      semanticLabel: '播放我喜欢的音乐',
                      onTap: widget.onPlay,
                      child: Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.accent,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.25),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: c.accent.withValues(alpha: 0.45),
                              blurRadius: 18,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          size: 18,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `LikedCoverFalls threeColumns`：三列方形封面错位铺满，取静态相位。
/// 无封面时回退成原版 `.library-card-liked-art` 的灰底红色五角星。
class _LikedMosaic extends StatelessWidget {
  const _LikedMosaic({required this.tracks});

  final List<ZtTrack> tracks;

  static const List<double> _phase = [0.0, 0.34, 0.67];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    if (tracks.isEmpty) {
      return Center(
        child: CustomPaint(size: const Size(120, 120), painter: _StarPainter(color: c.accent)),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final tile = constraints.maxWidth / 3;
        if (tile <= 0 || !constraints.hasBoundedHeight) return const SizedBox.shrink();
        final rows = (constraints.maxHeight / tile).ceil() + 1;
        return Stack(
          children: [
            for (var col = 0; col < 3; col++)
              for (var row = 0; row < rows; row++)
                Positioned(
                  left: col * tile,
                  top: (row - _phase[col]) * tile,
                  width: tile,
                  height: tile,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: tracks[(col + row * 3) % tracks.length].coverColors,
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}

class _StarPainter extends CustomPainter {
  const _StarPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    final path = Path()
      ..moveTo(12 * s, 2.6 * s)
      ..lineTo(14.95 * s, 8.61 * s)
      ..lineTo(21.57 * s, 9.55 * s)
      ..lineTo(16.77 * s, 14.2 * s)
      ..lineTo(17.92 * s, 20.77 * s)
      ..lineTo(12 * s, 17.68 * s)
      ..lineTo(6.08 * s, 20.77 * s)
      ..lineTo(7.23 * s, 14.2 * s)
      ..lineTo(2.43 * s, 9.55 * s)
      ..lineTo(9.05 * s, 8.61 * s)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_StarPainter oldDelegate) => oldDelegate.color != color;
}

class _CloudEntry extends StatelessWidget {
  const _CloudEntry({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final latest = ztCloudTracks.isEmpty ? null : ztCloudTracks.first;
    final quality = latest == null ? null : ztTrackQuality(latest);

    return _EntryShell(
      semanticLabel: '网易云云盘，$ztCloudCount 首',
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _EntryHead(icon: Icons.cloud_outlined, title: '网易云云盘', aside: _cloudCapacityLabel),
          const SizedBox(height: 4),
          _EntryStat(value: '$ztCloudCount', unit: '首'),
          const SizedBox(height: 4),
          const _EntryMeta('我的上传'),
          const Spacer(),
          // `.library-entry__cloud-foot`
          LayoutBuilder(
            builder: (context, constraints) {
              return SizedBox(
                height: 6,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.text.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: constraints.maxWidth * _cloudProgress,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          gradient: LinearGradient(
                            colors: [
                              c.accent,
                              Color.alphaBlend(c.text.withValues(alpha: 0.35), c.accent),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  latest == null ? '还没有上传歌曲' : '最近：${latest.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: c.textSecondary),
                ),
              ),
              if (quality != null) ...[
                const SizedBox(width: 8),
                ZtQualityTag(quality: quality),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _DailySlot {
  const _DailySlot(this.date, this.label, this.has);

  final DateTime date;
  final String label;
  final bool has;
}

List<_DailySlot> _dailySlots() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return List<_DailySlot>.generate(7, (offset) {
    final date = today.subtract(Duration(days: 6 - offset));
    final isToday =
        date.year == today.year && date.month == today.month && date.day == today.day;
    return _DailySlot(
      date,
      isToday ? '今天' : '${date.month}/${date.day}',
      _dailyHas[offset],
    );
  });
}

class _DailyEntry extends StatefulWidget {
  const _DailyEntry({required this.onNavigate});

  final ValueChanged<ZtView> onNavigate;

  @override
  State<_DailyEntry> createState() => _DailyEntryState();
}

class _DailyEntryState extends State<_DailyEntry> {
  final List<_DailySlot> _slots = _dailySlots();
  late int _selected = _slots.lastIndexWhere((slot) => slot.has);

  VoidCallback? _pick(int index) =>
      _slots[index].has ? () => setState(() => _selected = index) : null;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool reduced = ZtMotion.reduced(context);
    final dates = _slots.where((slot) => slot.has).length;
    final slot = _selected >= 0 && _selected < _slots.length ? _slots[_selected] : null;
    final count = slot == null || !slot.has ? null : 4 + (_selected % 3);

    return _EntryShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ZtPressable(
            key: const ValueKey('library-daily-open'),
            pressedScale: 1.0,
            semanticLabel: '打开历史日推',
            onTap: () => widget.onNavigate(ZtView.dailyHistory),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _EntryHead(
                  icon: Icons.calendar_today_outlined,
                  title: '历史日推',
                  aside: slot?.label ?? '—',
                ),
                const SizedBox(height: 4),
                _EntryStat(value: dates > 0 ? '$dates' : '—', unit: '天'),
                const SizedBox(height: 4),
                _EntryMeta(
                  slot == null
                      ? '暂无可回看的推荐'
                      : count != null
                          ? '$count 首 · 点下方切换'
                          : '点下方切换日期',
                ),
              ],
            ),
          ),
          const Spacer(),
          // `.library-entry__days`
          SizedBox(
            height: 8,
            child: Row(
              children: [
                for (var i = 0; i < _slots.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: ZtPressable(
                      key: ValueKey('library-daily-day-$i'),
                      pressedScale: 0.9,
                      semanticLabel:
                          '${_slots[i].label}${_slots[i].has ? '，可回看' : '，无记录'}',
                      onTap: _pick(i),
                      // `.library-day`（LibraryBento.svelte:173-175）
                      // `transition: background-color 150ms ease, box-shadow 150ms ease`。
                      child: AnimatedContainer(
                        duration: reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 150),
                        curve: ZtMotion.standard,
                        height: 8,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: i == _selected && _slots[i].has
                              ? c.accent
                              : _slots[i].has
                                  ? c.accent.withValues(alpha: 0.48)
                                  : c.text.withValues(alpha: 0.09),
                          boxShadow: i == _selected && _slots[i].has
                              ? [
                                  BoxShadow(
                                    color: c.accent.withValues(alpha: 0.45),
                                    blurRadius: 12,
                                  ),
                                ]
                              : null,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsEntry extends StatefulWidget {
  const _StatsEntry({required this.onNavigate});

  final ValueChanged<ZtView> onNavigate;

  @override
  State<_StatsEntry> createState() => _StatsEntryState();
}

class _StatsEntryState extends State<_StatsEntry> {
  int _selected = 6;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool reduced = ZtMotion.reduced(context);
    final weekMax = _weekMinutes.reduce((a, b) => a > b ? a : b);
    final denom = weekMax <= 0 ? 1 : weekMax;
    final totalMinutes = _weekMinutes.fold<int>(0, (sum, v) => sum + v);
    final totalPlays = _weekPlays.fold<int>(0, (sum, v) => sum + v);
    final labels = List<String>.generate(7, (i) {
      final date = DateTime.now().subtract(Duration(days: 6 - i));
      return _weekdayNames[date.weekday - 1];
    });
    final selectedMinutes = _weekMinutes[_selected];
    final inHours = totalMinutes >= 600;

    return _EntryShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ZtPressable(
            key: const ValueKey('library-stats-open'),
            pressedScale: 1.0,
            semanticLabel: '打开听歌统计',
            onTap: () => widget.onNavigate(ZtView.listeningStats),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _EntryHead(
                  icon: Icons.graphic_eq,
                  title: '听歌统计',
                  aside: '周${labels[_selected]} ${selectedMinutes}m',
                  hint: true,
                ),
                const SizedBox(height: 4),
                _EntryStat(
                  value: inHours ? '${(totalMinutes / 60).floor()}' : '$totalMinutes',
                  unit: inHours ? '小时' : '分钟',
                ),
                const SizedBox(height: 4),
                _EntryMeta('$totalPlays 次 / 近 7 天'),
              ],
            ),
          ),
          const Spacer(),
          // `.library-stats-chart`
          SizedBox(
            height: 36,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < _weekMinutes.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(
                    child: ZtPressable(
                      key: ValueKey('library-stats-bar-$i'),
                      pressedScale: 0.94,
                      semanticLabel: '周${labels[i]}：${_weekMinutes[i]} 分钟',
                      onTap: () => setState(() => _selected = i),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        // `.library-entry__bar`（LibraryBento.svelte:180）
                        // `transition: background-color 140ms ease, height 200ms var(--ease-out)`。
                        child: AnimatedContainer(
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                          curve: ZtMotion.standard,
                          height: (36.0 * _weekMinutes[i] / denom).clamp(4.0, 36.0),
                          decoration: BoxDecoration(
                            borderRadius:
                                const BorderRadius.vertical(top: Radius.circular(4)),
                            color: i == _selected
                                ? c.accent
                                : _weekMinutes[i] == 0
                                    ? c.text.withValues(alpha: 0.10)
                                    : c.accent.withValues(alpha: 0.28),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 9,
                      height: 1.3,
                      fontWeight: i == _selected ? FontWeight.w700 : FontWeight.w400,
                      color: i == _selected ? c.text : c.textTertiary,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
