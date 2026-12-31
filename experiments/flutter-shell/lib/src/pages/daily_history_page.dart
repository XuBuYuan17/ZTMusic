import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_hero.dart';
import '../features/playlist/playlist_status.dart';
import '../features/playlist/playlist_track_table.dart';
import '../models/models.dart';
import '../state/daily_history_providers.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';

const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
const _weekdays = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
final _dateKeyPattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

String _dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// `yyyy-MM-dd` → [DateTime]；格式不符返回 null。
DateTime? _parseDateKey(String date) {
  final RegExpMatch? m = _dateKeyPattern.firstMatch(date);
  if (m == null) return null;
  return DateTime(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
  );
}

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
///
/// [dailyHistoryServiceAvailableProvider] 为 true 时走真实接口：`historyRecommendDates`
/// 填日期条并默认选中最新一天，`historyRecommendSongsDetail` 填当日曲目；
/// 未登录、加载失败或结果为空时回退演示的「最近 7 天」与 [_tracksFor] 派生曲目，
/// 并在报头下方留一行小字。不可用时完全不触碰 provider，渲染与接线前一致。
class DailyHistoryPage extends ConsumerStatefulWidget {
  const DailyHistoryPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<DailyHistoryPage> createState() => _DailyHistoryPageState();
}

class _DailyHistoryPageState extends ConsumerState<DailyHistoryPage> {
  late final List<DateTime> _days;
  late final List<String> _demoKeys;
  late DateTime _selected;

  @override
  void initState() {
    super.initState();
    _days = _recentDays();
    _demoKeys = _days.map(_dateKey).toList(growable: false);
    _selected = _days.first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(dailyHistoryServiceAvailableProvider)) return;
      ref.read(dailyHistoryProvider.notifier).loadDates();
    });
  }

  /// 点日期药丸：真实日期走 [DailyHistoryController.selectDate]，演示日期只切本地态。
  void _selectDate(String key) {
    if (ref.read(dailyHistoryServiceAvailableProvider) &&
        ref.read(dailyHistoryProvider).dates.contains(key)) {
      ref.read(dailyHistoryProvider.notifier).selectDate(key);
      return;
    }
    final DateTime? day = _parseDateKey(key);
    if (day != null) setState(() => _selected = day);
  }

  /// 对应 `playlist-hero-content.ts` 的 `heroDurationText`：满一小时说「N 小时 M 分钟」。
  String _durationText(List<ZtTrack> tracks) {
    final int seconds = tracks.fold<int>(0, (int sum, ZtTrack track) {
      final List<String> parts = track.duration.split(':');
      if (parts.length != 2) return sum;
      return sum +
          (int.tryParse(parts[0]) ?? 0) * 60 +
          (int.tryParse(parts[1]) ?? 0);
    });
    final int minutes = (seconds / 60).round();
    if (minutes <= 0) return '';
    return minutes >= 60
        ? '${minutes ~/ 60} 小时 ${minutes % 60} 分钟'
        : '$minutes 分钟';
  }

  @override
  Widget build(BuildContext context) {
    final mobile = widget.isMobile;
    final bool available = ref.watch(dailyHistoryServiceAvailableProvider);
    final DailyHistoryState daily =
        available ? ref.watch(dailyHistoryProvider) : const DailyHistoryState();

    final String todayKey = _dateKey(_days.first);
    final bool hasRealDates = available && daily.dates.isNotEmpty;
    final List<String> dateKeys = hasRealDates ? daily.dates : _demoKeys;
    final String? selectedReal = daily.selectedDate;
    final String selectedKey =
        available && selectedReal != null && selectedReal.isNotEmpty
            ? selectedReal
            : _dateKey(_selected);
    final DateTime selectedDay = _parseDateKey(selectedKey) ?? _selected;
    final bool loading =
        available && (daily.loadingDates || daily.loadingTracks);
    final bool hasRealTracks = available && daily.tracks.isNotEmpty;
    final List<ZtTrack> tracks =
        hasRealTracks ? daily.tracks : _tracksFor(selectedDay);
    // 首帧请求还没发出（loaded=false）时不提示，避免演示数据闪一行「已回退」。
    final bool showFallbackHint =
        available && daily.loaded && !loading && !hasRealTracks;

    final String month = _months[selectedDay.month - 1];
    final String weekday = _weekdays[selectedDay.weekday % 7];
    final String statusLabel =
        selectedKey == todayKey ? '今日推荐' : '历史日推';
    final String duration = _durationText(tracks);
    final bool canPlay = !loading && tracks.isNotEmpty;

    final ZtColors c = ZtColors.of(context);
    final double padX = ztPagePaddingX(mobile: mobile);
    // ListView 已经有 padX 的横向 padding，这里只补报头内文的对齐内缩。
    final double insetX = ztEditorialInset(mobile: mobile);

    return ListView(
      padding: EdgeInsets.fromLTRB(padX, 0, padX, 28),
      children: [
        PlaylistHero(
          title: '每日推荐',
          coverColors: ztDailyPlaylist.coverColors,
          coverLabel: '日',
          detailType: '$month · $weekday · $statusLabel',
          meta: <String>[
            selectedKey,
            loading ? '正在同步' : '${tracks.length} 首歌曲',
            if (!loading && duration.isNotEmpty) duration,
          ],
          compact: mobile,
          playEnabled: canPlay,
          shuffleEnabled: canPlay,
          onPlay: () => ref.read(playerProvider.notifier).playTrack(tracks.first),
          onShuffle: () {
            final shuffled = List<ZtTrack>.of(tracks)..shuffle();
            ref.read(playerProvider.notifier).playTrack(shuffled.first);
          },
          onBack: widget.onBack,
          trailing: _DateDock(
            dates: dateKeys,
            selected: selectedKey,
            todayKey: todayKey,
            onSelect: _selectDate,
          ),
        ),
        if (showFallbackHint)
          Padding(
            padding: EdgeInsets.fromLTRB(insetX, 10, insetX, 0),
            child: Text(
              daily.error == null
                  ? '暂无历史日推，已回退演示数据'
                  : '${daily.error} · 已回退演示数据',
              style: TextStyle(fontSize: 11, color: c.textTertiary),
            ),
          ),
        const SizedBox(height: 22),
        if (loading)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: insetX),
            child: const PlaylistStatus(
              kind: PlaylistStatusKind.loading,
              message: '正在加载历史日推',
              detail: '正在从网易云获取这一天的推荐歌曲',
            ),
          )
        else
          Padding(
            padding: EdgeInsets.symmetric(horizontal: insetX),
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
    required this.dates,
    required this.selected,
    required this.todayKey,
    required this.onSelect,
  });

  /// 药丸上的日期，`yyyy-MM-dd`，顺序即展示顺序（接口返回最新在前）。
  final List<String> dates;
  final String selected;
  final String todayKey;
  final ValueChanged<String> onSelect;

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
              itemCount: dates.length,
              separatorBuilder: (context, index) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final key = dates[i];
                final int? dayOfMonth = _parseDateKey(key)?.day;
                return _DateChip(
                  label: key == todayKey ? '今天' : _formatShort(key),
                  dayLabel: dayOfMonth == null ? '--' : '$dayOfMonth',
                  active: key == selected,
                  dark: dark,
                  semanticLabel: '$key 的每日推荐',
                  onTap: () => onSelect(key),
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
    required this.dayLabel,
    required this.active,
    required this.dark,
    required this.semanticLabel,
    required this.onTap,
  });

  final String label;

  /// 药丸左侧小方块里的「几号」。
  final String dayLabel;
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
                dayLabel,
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
