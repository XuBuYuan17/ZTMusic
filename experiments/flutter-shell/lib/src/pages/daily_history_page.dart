import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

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
/// `DailyEditorialHero.svelte`：日期报头（月份 · 星期 · 今日推荐/历史日推）、
/// 大标题「每日推荐」、日期与曲目数、播放全部/随机播放、胶片式日期条、曲目列表。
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
    final c = ZtColors.of(context);
    final mobile = widget.isMobile;
    final pad = mobile ? 16.0 : 8.0;
    final today = _days.first;
    final isToday = _dateKey(_selected) == _dateKey(today);
    final statusLabel = isToday ? '今日推荐' : '历史日推';
    final tracks = _tracksFor(_selected);
    final month = _months[_selected.month - 1];
    final weekday = _weekdays[_selected.weekday % 7];

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, mobile ? 10 : 8, pad, 28),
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
              Text('每日推荐', style: TextStyle(fontSize: 12, color: c.textTertiary)),
            ],
          ),
        const SizedBox(height: 10),
        Container(
          padding: EdgeInsets.all(mobile ? 16 : 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(ZtRadii.xl),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1E2A52), Color(0xFF141B33), Color(0xFF141414)],
            ),
            border: Border.all(color: c.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    width: mobile ? 88 : 120,
                    height: mobile ? 88 : 120,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(ZtRadii.poster),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF4E6FE0), Color(0xFF1A2450)],
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          _selected.day.toString(),
                          style: const TextStyle(
                              fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                        Text(
                          month,
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.4,
                              color: Colors.white.withValues(alpha: 0.72)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$month · $weekday · $statusLabel',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                            color: const Color(0xFF8FA8FF),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '每日推荐',
                          style: TextStyle(
                            fontSize: mobile ? 22 : 28,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${_dateKey(_selected)} · ${tracks.length} 首歌曲',
                          style: TextStyle(
                              fontSize: 12, color: Colors.white.withValues(alpha: 0.68)),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ZtPressable(
                              borderRadius: BorderRadius.circular(20),
                              semanticLabel: '播放全部',
                              pressedScale: 0.95,
                              onTap: () => ref
                                  .read(playerProvider.notifier)
                                  .playTrack(tracks.first),
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                decoration: BoxDecoration(
                                  color: c.accent,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.play_arrow_rounded,
                                        size: 16, color: Colors.white),
                                    SizedBox(width: 4),
                                    Text('播放全部',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white)),
                                  ],
                                ),
                              ),
                            ),
                            ZtPressable(
                              borderRadius: BorderRadius.circular(20),
                              semanticLabel: '随机播放',
                              pressedScale: 0.95,
                              onTap: () {
                                final shuffled = List<ZtTrack>.of(tracks)..shuffle();
                                ref.read(playerProvider.notifier).playTrack(shuffled.first);
                              },
                              child: Container(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.shuffle, size: 14, color: Colors.white),
                                    SizedBox(width: 4),
                                    Text('随机播放',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 78,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _days.length,
                  separatorBuilder: (context, index) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final day = _days[i];
                    final key = _dateKey(day);
                    final active = key == _dateKey(_selected);
                    return ZtPressable(
                      borderRadius: BorderRadius.circular(12),
                      semanticLabel: '$key 的每日推荐',
                      pressedScale: 0.95,
                      onTap: () => setState(() => _selected = day),
                      child: AnimatedContainer(
                        duration: ZtMotion.effective(context, ZtMotion.fast),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: active
                              ? Colors.white.withValues(alpha: 0.18)
                              : Colors.white.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: active ? const Color(0xFF8FA8FF) : Colors.transparent,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                gradient: const LinearGradient(
                                  colors: [Color(0xFF4E6FE0), Color(0xFF1A2450)],
                                ),
                              ),
                              child: const Icon(Icons.calendar_today_outlined,
                                  size: 15, color: Colors.white70),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              i == 0 ? '今天' : _formatShort(key),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                color: active
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.68),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionHeader(title: '${_dateKey(_selected)} 的歌曲'),
        const SizedBox(height: 6),
        for (var i = 0; i < tracks.length; i++) TrackTile(track: tracks[i], index: i),
      ],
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
