import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';

enum _Period { all, week, month }

class _PeriodData {
  const _PeriodData({
    required this.label,
    required this.duration,
    required this.plays,
    required this.trackCount,
    required this.activeDays,
    required this.lede,
    required this.streakCurrent,
    required this.streakLongest,
    required this.averagePerDay,
    required this.bestDayLabel,
    required this.bestDayDuration,
    required this.topTrack,
    required this.topPlays,
    required this.newTracks,
    required this.newArtists,
    required this.distinctArtists,
    required this.repeat,
  });

  final String label;
  final String duration;
  final String plays;
  final String trackCount;
  final String activeDays;
  final String lede;
  final int streakCurrent;
  final int streakLongest;
  final String averagePerDay;
  final String bestDayLabel;
  final String bestDayDuration;
  final String topTrack;
  final int topPlays;
  final int newTracks;
  final int newArtists;
  final int distinctArtists;
  final String repeat;
}

const _reportData = <_Period, _PeriodData>{
  _Period.all: _PeriodData(
    label: '累计',
    duration: '19 小时 12 分',
    plays: '285',
    trackCount: '24',
    activeDays: '6',
    lede: '在 6 个日子里，与 24 首歌相遇。',
    streakCurrent: 5,
    streakLongest: 9,
    averagePerDay: '3 小时 12 分',
    bestDayLabel: '2026-12-27',
    bestDayDuration: '6 小时 40 分',
    topTrack: '夜航',
    topPlays: 32,
    newTracks: 6,
    newArtists: 9,
    distinctArtists: 14,
    repeat: '11.9',
  ),
  _Period.week: _PeriodData(
    label: '本周',
    duration: '5 小时 20 分',
    plays: '76',
    trackCount: '18',
    activeDays: '5',
    lede: '在 5 个日子里，与 18 首歌相遇。',
    streakCurrent: 5,
    streakLongest: 9,
    averagePerDay: '1 小时 4 分',
    bestDayLabel: '2026-12-27',
    bestDayDuration: '2 小时 18 分',
    topTrack: '夜航',
    topPlays: 11,
    newTracks: 3,
    newArtists: 4,
    distinctArtists: 11,
    repeat: '4.2',
  ),
  _Period.month: _PeriodData(
    label: '本月',
    duration: '18 小时 40 分',
    plays: '271',
    trackCount: '23',
    activeDays: '6',
    lede: '在 6 个日子里，与 23 首歌相遇。',
    streakCurrent: 5,
    streakLongest: 9,
    averagePerDay: '3 小时 7 分',
    bestDayLabel: '2026-12-27',
    bestDayDuration: '6 小时 40 分',
    topTrack: '夜航',
    topPlays: 31,
    newTracks: 6,
    newArtists: 9,
    distinctArtists: 14,
    repeat: '11.8',
  ),
};

const _hours = <int>[
  0, 0, 0, 0, 0, 1, 2, 4, 6, 3, 2, 5, 8, 6, 4, 7, 9, 12, 14, 16, 11, 7, 4, 2,
];
const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];
const _weekdayValues = <int>[14, 18, 12, 22, 26, 34, 19];

// 12 周 × 7 天的聆听热力演示：0 表示没有记录。
const _heatRows = 7;
const _heatCols = 12;
const _heat = <int>[
  0, 0, 3, 0, 0, 2, 1,
  0, 2, 4, 0, 1, 3, 0,
  2, 1, 0, 3, 4, 2, 1,
  0, 3, 2, 1, 0, 4, 3,
  1, 2, 4, 2, 3, 1, 0,
  0, 1, 3, 4, 2, 3, 2,
  2, 4, 1, 2, 1, 4, 1,
  1, 0, 2, 3, 4, 2, 0,
  3, 2, 1, 0, 2, 3, 1,
  0, 1, 4, 2, 1, 0, 2,
  2, 3, 0, 1, 2, 4, 1,
  1, 2, 3, 2, 0, 1, 0,
];

const _trackRanking = [
  ('夜航', '林间信', '2 小时 04 分', 32),
  ('风的形状', '岑野', '1 小时 42 分', 27),
  ('霓虹海', 'Kira', '1 小时 26 分', 21),
  ('旧日信号', '阿沼', '1 小时 12 分', 19),
  ('雾中来信', '白屿', '1 小时 02 分', 16),
  ('雨停以后', '慢行道', '48 分', 12),
  ('午夜的站台', '晚风电台', '36 分', 9),
  ('星星落进咖啡里', '小满', '28 分', 7),
];

const _artistRanking = [
  ('林间信', '2 小时 04 分 · 32 次', 1.0),
  ('岑野', '1 小时 42 分 · 27 次', 0.82),
  ('Kira', '1 小时 26 分 · 21 次', 0.69),
  ('阿沼', '1 小时 12 分 · 19 次', 0.58),
  ('白屿', '1 小时 02 分 · 16 次', 0.5),
];

int _level(int value, int max) {
  if (value <= 0) return 0;
  return ((value / max) * 5).ceil().clamp(1, 5).toInt();
}

/// 听歌报告整页，对照原仓库 `src/lib/pages/pc/ListeningReport.svelte` +
/// `ListeningCharts.svelte`：累计/本周/本月周期、概览、聆听热力图、
/// 聆听时钟、一周分布、习惯与发现、歌曲/歌手排行、页脚说明。
class ListeningReportPage extends ConsumerStatefulWidget {
  const ListeningReportPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<ListeningReportPage> createState() => _ListeningReportPageState();
}

class _ListeningReportPageState extends ConsumerState<ListeningReportPage> {
  _Period _period = _Period.all;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final mobile = widget.isMobile;
    final pad = mobile ? 16.0 : 8.0;
    final data = _reportData[_period]!;
    final hourMax = _hours.reduce((a, b) => a > b ? a : b);
    final weekMax = _weekdayValues.reduce((a, b) => a > b ? a : b);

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
            ],
          ),
        Text('LOCAL LISTENING REPORT',
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.6,
                color: c.accent)),
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('听歌报告',
                      style: TextStyle(
                          fontSize: 24, fontWeight: FontWeight.w800, color: c.text)),
                  const SizedBox(height: 4),
                  Text('本机播放记录 · 自 2026-12-01 起',
                      style: TextStyle(fontSize: 12, color: c.textTertiary)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            for (final p in _Period.values)
              ZtPressable(
                borderRadius: BorderRadius.circular(20),
                semanticLabel: _reportData[p]!.label,
                pressedScale: 0.95,
                onTap: () => setState(() => _period = p),
                child: AnimatedContainer(
                  duration: ZtMotion.effective(context, ZtMotion.fast),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: _period == p ? c.accentSoft : c.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: _period == p ? c.accent : c.divider),
                  ),
                  child: Text(
                    _reportData[p]!.label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: _period == p ? FontWeight.w700 : FontWeight.w500,
                      color: _period == p ? c.accent : c.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        _surface(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${data.label}聆听时长',
                  style: TextStyle(fontSize: 12, color: c.textTertiary)),
              const SizedBox(height: 4),
              Text(data.duration,
                  style: TextStyle(
                      fontSize: mobile ? 28 : 36,
                      fontWeight: FontWeight.w800,
                      color: c.text)),
              const SizedBox(height: 6),
              Text(data.lede, style: TextStyle(fontSize: 13, color: c.textSecondary)),
              const SizedBox(height: 14),
              Row(
                children: [
                  _stat(c, '有效播放', data.plays, '次'),
                  _stat(c, '听过歌曲', data.trackCount, '首'),
                  _stat(c, '活跃天数', data.activeDays, '天'),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _section(c, '聆听的日常', '近 12 周 · 颜色越深听得越久', _HeatWall(c: c)),
        const SizedBox(height: 12),
        _section(
          c,
          '聆听的时钟',
          '${data.label} · 一格一小时',
          _HourStrip(c: c, max: hourMax),
        ),
        const SizedBox(height: 12),
        _section(
          c,
          '一周的分布',
          '${data.label} · 一格一天',
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      children: [
                        AspectRatio(
                          aspectRatio: 1,
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: c.accent.withValues(
                                  alpha: 0.08 + _level(_weekdayValues[i], weekMax) * 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text('${_weekdayValues[i]}',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: c.text)),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('周${_weekdays[i]}',
                            style: TextStyle(fontSize: 11, color: c.textTertiary)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _facts(c, data),
        const SizedBox(height: 12),
        _surface(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('反复相遇的歌',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700, color: c.text)),
                  const Spacer(),
                  Text('TOP 10', style: TextStyle(fontSize: 11, color: c.textTertiary)),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _trackRanking.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: Text(
                          (i + 1).toString().padLeft(2, '0'),
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: i < 3 ? c.accent : c.textTertiary),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_trackRanking[i].$1,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: c.text)),
                            Text(_trackRanking[i].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: c.textSecondary)),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(_trackRanking[i].$3,
                              style: TextStyle(fontSize: 12, color: c.text)),
                          Text('${_trackRanking[i].$4} 次',
                              style: TextStyle(fontSize: 11, color: c.textTertiary)),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _surface(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('熟悉的声音',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700, color: c.text)),
                  const Spacer(),
                  Text('TOP 5', style: TextStyle(fontSize: 11, color: c.textTertiary)),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _artistRanking.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 28,
                        child: Text(
                          (i + 1).toString().padLeft(2, '0'),
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: i < 3 ? c.accent : c.textTertiary),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_artistRanking[i].$1,
                                style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: c.text)),
                            const SizedBox(height: 2),
                            Text(_artistRanking[i].$2,
                                style: TextStyle(fontSize: 11, color: c.textSecondary)),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(2),
                              child: LinearProgressIndicator(
                                value: _artistRanking[i].$3,
                                minHeight: 3,
                                backgroundColor: c.divider,
                                color: c.accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          '听满 30 秒计一次有效播放；不足 60 秒的歌曲，听满一半计次。短暂聆听仍累计时长。\n'
          '记录仅保存在本机。清空最近播放不会删除本报告；合作歌曲会计入每位歌手的排行。\n'
          '超过 180 天的逐次播放记录会按天合并保存，时长与次数不变；时段分布只统计启用之后的数据。',
          style: TextStyle(fontSize: 11, color: c.textTertiary, height: 1.6),
        ),
      ],
    );
  }

  Widget _surface(ZtColors c, Widget child) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
      ),
      child: child,
    );
  }

  Widget _section(ZtColors c, String title, String caption, Widget child) {
    return _surface(
      c,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700, color: c.text)),
              const Spacer(),
              Text(caption, style: TextStyle(fontSize: 11, color: c.textTertiary)),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _stat(ZtColors c, String label, String value, String unit) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: c.textTertiary)),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(value,
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800, color: c.text)),
              const SizedBox(width: 3),
              Text(unit, style: TextStyle(fontSize: 11, color: c.textSecondary)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _facts(ZtColors c, _PeriodData data) {
    Widget row(String label, String hint, String value) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(fontSize: 13, color: c.text)),
                  if (hint.isNotEmpty)
                    Text(hint, style: TextStyle(fontSize: 10, color: c.textTertiary)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(value,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700, color: c.text)),
          ],
        ),
      );
    }

    final habit = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('习惯',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: c.text)),
            const Spacer(),
            Text(data.label, style: TextStyle(fontSize: 11, color: c.textTertiary)),
          ],
        ),
        const SizedBox(height: 6),
        row('当前连续', '最长 ${data.streakLongest} 天', '${data.streakCurrent} 天'),
        row('日均聆听', '按有聆听的日子算', data.averagePerDay),
        row('最投入的一天', data.bestDayLabel, data.bestDayDuration),
        row('单曲循环最多', '${data.topPlays} 次有效播放', data.topTrack),
      ],
    );

    final found = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('发现',
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: c.text)),
            const Spacer(),
            Text(data.label, style: TextStyle(fontSize: 11, color: c.textTertiary)),
          ],
        ),
        const SizedBox(height: 6),
        row('新遇见的歌', '第一次听', '${data.newTracks} 首'),
        row('新遇见的歌手', '第一次听', '${data.newArtists} 位'),
        row('听过的歌手', '不重复', '${data.distinctArtists} 位'),
        row('重复度', '平均每首歌', '${data.repeat} 次'),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth > 640) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _surface(c, habit)),
              const SizedBox(width: 12),
              Expanded(child: _surface(c, found)),
            ],
          );
        }
        return Column(
          children: [
            _surface(c, habit),
            const SizedBox(height: 12),
            _surface(c, found),
          ],
        );
      },
    );
  }
}

class _HeatWall extends StatelessWidget {
  const _HeatWall({required this.c});

  final ZtColors c;

  @override
  Widget build(BuildContext context) {
    final max = _heat.reduce((a, b) => a > b ? a : b);
    final cols = _heatCols;
    final rows = _heatRows;
    final weeks = List<List<int>>.generate(
      cols,
      (col) => List<int>.generate(rows, (row) => _heat[col * rows + row]),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            for (var r = 0; r < rows; r++)
              SizedBox(
                height: 14,
                width: 12,
                child: Text(
                  switch (r) { 0 => '一', 2 => '三', 4 => '五', 6 => '日', _ => '' },
                  style: TextStyle(fontSize: 9, color: c.textTertiary),
                ),
              ),
          ],
        ),
        const SizedBox(width: 6),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final week in weeks)
                  Column(
                    children: [
                      for (final v in week)
                        Container(
                          width: 14,
                          height: 14,
                          margin: const EdgeInsets.all(1),
                          decoration: BoxDecoration(
                            color: c.accent
                                .withValues(alpha: 0.06 + _level(v, max) * 0.17),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HourStrip extends StatelessWidget {
  const _HourStrip({required this.c, required this.max});

  final ZtColors c;
  final int max;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var h = 0; h < 24; h++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: AspectRatio(
                    aspectRatio: 0.55,
                    child: Container(
                      decoration: BoxDecoration(
                        color: c.accent
                            .withValues(alpha: 0.06 + _level(_hours[h], max) * 0.17),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final h in const ['00:00', '06:00', '12:00', '18:00', '23:00'])
              Text(h, style: TextStyle(fontSize: 10, color: c.textTertiary)),
          ],
        ),
      ],
    );
  }
}

/// 资料库「听歌统计」入口卡。
class ListeningReportEntryCard extends ConsumerWidget {
  const ListeningReportEntryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ZtColors.of(context);
    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      hoverColor: c.hover,
      semanticLabel: '听歌统计',
      pressedScale: 0.98,
      onTap: () {
        ref.read(openedPlaylistProvider.notifier).state = null;
        ref.read(activeViewProvider.notifier).state = ZtView.listeningStats;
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
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [c.accent, c.accent.withValues(alpha: 0.6)],
                ),
              ),
              child: const Icon(Icons.bar_chart_rounded, size: 20, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('听歌统计',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                  const SizedBox(height: 2),
                  Text('19 小时 · 近 7 天',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
