import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_hero.dart';
import '../features/playlist/playlist_track_table.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';

const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
const _weekdays = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];

String _dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _formatShort(String date) {
  final m = RegExp(r'^\d{4}-(\d{2})-(\d{2})$').firstMatch(date);
  return m == null ? date : '${m.group(1)}.${m.group(2)}';
}

/// 最近 7 天（含今天）的日期，新的在前。
List<DateTime> _recentDays() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return List<DateTime>.generate(7, (i) => today.subtract(Duration(days: i)));
}

/// 演示用：按日期序号轮换展示曲目，保证不同日期列表不同。
List<ZtTrack> _tracksFor(DateTime day) {
  final offset = day.day % ztTracks.length;
  return List<ZtTrack>.generate(4, (i) => ztTracks[(offset + i) % ztTracks.length]);
}

/// 历史日推整页，对照原仓库 `src/lib/pages/pc/DailyHistory.svelte` +
/// `DailyEditorialHero.svelte`：编辑式报头（kicker「MAR · TUE · 今日推荐」/ 大标题「每日推荐」/
/// 日期 · 曲目数 / 播放全部 + 随机播放）、报头内的胶片式日期切换条，
/// 下面是与歌单页同款的无边框曲目列表。
class DailyHistoryPage extends ConsumerStatefulWidget {
  const DailyHistoryPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<DailyHistoryPage> createState() => _DailyHistoryPageState();
}

class _DailyHistoryPageState extends ConsumerState<DailyHistoryPage> {
  late final List<DateTime> _days;
  late DateTime _selected;

  @override
  void initState() {
    super.initState();
    _days = _recentDays();
    _selected = _days.first;
  }

  @override
  Widget build(BuildContext context) {
    final mobile = widget.isMobile;
    final today = _days.first;
    final isToday = _dateKey(_selected) == _dateKey(today);
    final statusLabel = isToday ? '今日推荐' : '历史日推';
    final tracks = _tracksFor(_selected);
    final month = _months[_selected.month - 1];
    final weekday = _weekdays[_selected.weekday % 7];

    final double padX = ztPagePaddingX(mobile: mobile);

    return ListView(
      padding: EdgeInsets.fromLTRB(padX, 0, padX, 28),
      children: [
        PlaylistHero(
          title: '每日推荐',
          coverColors: ztDailyPlaylist.coverColors,
          coverLabel: '日',
          detailType: '$month · $weekday · $statusLabel',
          meta: <String>[_dateKey(_selected), '${tracks.length} 首歌曲'],
          compact: mobile,
          onPlay: () => ref.read(playerProvider.notifier).playTrack(tracks.first),
          onShuffle: () {
            final shuffled = List<ZtTrack>.of(tracks)..shuffle();
            ref.read(playerProvider.notifier).playTrack(shuffled.first);
          },
          onBack: widget.onBack,
          trailing: _DateDock(
            days: _days,
            selected: _selected,
            onSelect: (day) => setState(() => _selected = day),
          ),
        ),
        const SizedBox(height: 22),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: ztEditorialInset(mobile: mobile)),
          child: PlaylistTrackTable(tracks: tracks, mobile: mobile),
        ),
      ],
    );
  }
}

/// 日期切换条，对照 `daily-editorial.css` 的 `.filmstrip-dock` / `.daily-date-chip`：
/// 一块玻璃托盘里横向排开「30px 封面 + 日期」的药丸，选中态描边提亮。
class _DateDock extends StatelessWidget {
  const _DateDock({
    required this.days,
    required this.selected,
    required this.onSelect,
  });

  final List<DateTime> days;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final trayBorder =
        dark ? Colors.white.withValues(alpha: .16) : Colors.black.withValues(alpha: .08);
    final trayFill = dark
        ? const Color(0xFF121216).withValues(alpha: .6)
        : Colors.white.withValues(alpha: .68);

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: trayFill,
            borderRadius: BorderRadius.circular(ZtRadii.lg),
            border: Border.all(color: trayBorder),
          ),
          child: SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: days.length,
              separatorBuilder: (context, index) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final day = days[i];
                final key = _dateKey(day);
                final active = key == _dateKey(selected);
                return _DateChip(
                  label: i == 0 ? '今天' : _formatShort(key),
                  day: day,
                  active: active,
                  dark: dark,
                  semanticLabel: '$key 的每日推荐',
                  onTap: () => onSelect(day),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _DateChip extends StatelessWidget {
  const _DateChip({
    required this.label,
    required this.day,
    required this.active,
    required this.dark,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;
  final DateTime day;
  final bool active;
  final bool dark;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final idleBorder =
        dark ? Colors.white.withValues(alpha: .14) : Colors.black.withValues(alpha: .1);
    final activeBorder =
        dark ? Colors.white.withValues(alpha: .82) : const Color(0xFF121216).withValues(alpha: .6);
    final idleFill =
        dark ? Colors.white.withValues(alpha: .07) : Colors.black.withValues(alpha: .045);
    final activeFill =
        dark ? Colors.white.withValues(alpha: .18) : Colors.black.withValues(alpha: .1);
    final idleText =
        dark ? Colors.white.withValues(alpha: .78) : const Color(0xFF121216).withValues(alpha: .72);

    return ZtPressable(
      borderRadius: BorderRadius.circular(999),
      semanticLabel: semanticLabel,
      pressedScale: 0.95,
      onTap: onTap,
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        padding: const EdgeInsets.fromLTRB(4, 4, 13, 4),
        decoration: BoxDecoration(
          color: active ? activeFill : idleFill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? activeBorder : idleBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ZtRadii.sm),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF4E6FE0), Color(0xFF1A2450)],
                ),
              ),
              child: Text(
                '${day.day}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? (dark ? Colors.white : const Color(0xFF121216)) : idleText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 资料库「历史日推」入口卡（对照 LibraryBento 的 library-entry--daily）。
class DailyEntryCard extends ConsumerWidget {
  const DailyEntryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      hoverColor: c.hover,
      semanticLabel: '历史日推',
      pressedScale: 0.98,
      onTap: () {
        ref.read(openedPlaylistProvider.notifier).state = null;
        ref.read(activeViewProvider.notifier).state = ZtView.dailyHistory;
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
                  colors: [Color(0xFF4E6FE0), Color(0xFF1A2450)],
                ),
              ),
              child: const Icon(Icons.calendar_month_outlined, size: 20, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('历史日推',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                  const SizedBox(height: 2),
                  Text('最近 7 天 · 点开切换日期',
                      style: TextStyle(fontSize: 11, color: c.textSecondary)),
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, size: 18, color: c.textTertiary),
          ],
        ),
      ),
    );
  }
}
