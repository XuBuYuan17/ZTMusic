import 'dart:math' as math;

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

/// 正文横向留白：桌面 0（外壳内容区已留 24），手持端 20。
double _pagePaddingX({required bool mobile}) => mobile ? 20 : 0;

/// 分级：整段区间的最大值五等分（对应 `chart-cells.ts` 的 `levelOf`），0 表示没有记录。
int _level(int value, int max) {
  if (value <= 0) return 0;
  return ((value / max) * 5).ceil().clamp(1, 5).toInt();
}

/// 听歌报告整页，对照原仓库 `src/lib/pages/pc/ListeningReport.svelte` +
/// `ListeningCharts.svelte` 的「学术报告」版式：正文不套卡片、不投影，
/// 分栏靠 1px 细线与留白，只有报头用衬线刊头，正文数字用等宽对齐。
/// 周期切换、概览、热力墙 / 聆听时钟 / 一周分布、习惯与发现、TOP 榜、页脚说明。
class ListeningReportPage extends ConsumerStatefulWidget {
  const ListeningReportPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<ListeningReportPage> createState() =>
      _ListeningReportPageState();
}

class _ListeningReportPageState extends ConsumerState<ListeningReportPage> {
  _Period _period = _Period.all;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final data = _reportData[_period]!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final available =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 1024.0;
        // `.listening-report { max-width: 980px; margin: 0 auto }`
        final base = _pagePaddingX(mobile: widget.isMobile);
        final side = base +
            math.max(0.0, (available - 2 * base - 980) / 2);
        final twoColumn = available - 2 * side >= 900;

        return ListView(
          padding: EdgeInsets.fromLTRB(side, 0, side, 28),
          children: [
            if (widget.onBack != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ZtPressable(
                  pressedScale: 0.88,
                  semanticLabel: '返回',
                  borderRadius: BorderRadius.circular(999),
                  onTap: widget.onBack,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.arrow_back, size: 22, color: c.text),
                  ),
                ),
              ),
            _Header(
              period: _period,
              onSelect: (period) => setState(() => _period = period),
            ),
            _HeroSummary(data: data),
            _Rhythm(data: data, period: _period, colors: c),
            _Clocks(data: data, colors: c, twoColumn: twoColumn),
            _Facts(data: data, colors: c, twoColumn: twoColumn),
            _Rankings(colors: c, twoColumn: twoColumn),
            _Footnote(colors: c),
          ],
        );
      },
    );
  }
}

/// 报头：唯一使用衬线/等宽的地方。左刊头右周期切换，下面一条 1px 细线。
class _Header extends StatelessWidget {
  const _Header({
    required this.period,
    required this.onSelect,
  });

  final _Period period;
  final ValueChanged<_Period> onSelect;

  static const List<String> _serif = <String>[
    'Georgia',
    'Times New Roman',
    'Songti SC',
    'Noto Serif CJK SC',
  ];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'LOCAL LISTENING REPORT',
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.6,
                        color: c.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '听歌报告',
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w400,
                        height: 1.2,
                        fontFamily: _serif.first,
                        fontFamilyFallback: _serif,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '本机播放记录 · 自 2026-12-01 起',
                      style: TextStyle(fontSize: 12, color: c.textTertiary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 28),
              _PeriodNav(period: period, onSelect: onSelect),
            ],
          ),
        ),
        _Rule(colors: c),
      ],
    );
  }
}

/// 周期切换：文字按钮 + 选中态 1px accent 下划线（原版 `nav button`）。
class _PeriodNav extends StatelessWidget {
  const _PeriodNav({required this.period, required this.onSelect});

  final _Period period;
  final ValueChanged<_Period> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final item in _Period.values)
          Padding(
            padding: EdgeInsets.only(left: item == _Period.all ? 0 : 18),
            child: ZtPressable(
              pressedScale: 0.96,
              semanticLabel: _reportData[item]!.label,
              onTap: () => onSelect(item),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      _reportData[item]!.label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                        color: item == period ? c.text : c.textTertiary,
                      ),
                    ),
                  ),
                  AnimatedContainer(
                    duration: ZtMotion.effective(context, ZtMotion.fast),
                    height: 1,
                    color: item == period ? c.accent : Colors.transparent,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 概览：eyebrow + 大号时长 + 引子 + 三栏带顶边线的数字。
class _HeroSummary extends StatelessWidget {
  const _HeroSummary({required this.data});

  final _PeriodData data;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 34, 0, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${data.label}聆听时长',
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 0.88,
                  color: c.accent,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                data.duration,
                style: TextStyle(
                  fontSize: 46,
                  fontWeight: FontWeight.w400,
                  height: 1.15,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Text(
                  data.lede,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.75,
                    color: c.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 30),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Number(colors: c, label: '有效播放', value: data.plays, unit: '次'),
                  const SizedBox(width: 28),
                  _Number(colors: c, label: '听过歌曲', value: data.trackCount, unit: '首'),
                  const SizedBox(width: 28),
                  _Number(colors: c, label: '活跃天数', value: data.activeDays, unit: '天'),
                ],
              ),
            ],
          ),
        ),
        _Rule(colors: c),
      ],
    );
  }
}

class _Number extends StatelessWidget {
  const _Number({
    required this.colors,
    required this.label,
    required this.value,
    required this.unit,
  });

  final ZtColors colors;
  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(height: 1, color: c.divider),
          const SizedBox(height: 8),
          Text(label, style: TextStyle(fontSize: 11, color: c.textTertiary)),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                value,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w400,
                  height: 1.15,
                  color: c.text,
                ),
              ),
              const SizedBox(width: 4),
              Text(unit, style: TextStyle(fontSize: 12, color: c.textTertiary)),
            ],
          ),
        ],
      ),
    );
  }
}

/// 图表区块的标题行：左标题右说明，基线对齐。
class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.caption});

  final String title;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w400,
              color: c.text,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              caption,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11, color: c.textTertiary),
            ),
          ),
        ],
      ),
    );
  }
}

class _FigureCaption extends StatelessWidget {
  const _FigureCaption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, height: 1.7, color: c.textTertiary),
      ),
    );
  }
}

/// 「聆听的日常」：累计用热力墙、本周用七天方格（对应 `ListeningCharts.svelte` 的
/// `heat()` / `week()` 两个 snippet；演示数据没有整月日历，本月沿用热力墙）。
class _Rhythm extends StatelessWidget {
  const _Rhythm({
    required this.data,
    required this.period,
    required this.colors,
  });

  final _PeriodData data;
  final _Period period;
  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 26, 0, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionHeading(
                title: '聆听的日常',
                caption: '${data.label} · 一格一天',
              ),
              if (period == _Period.week) ...[
                _WeekGrid(colors: c),
                const _FigureCaption('图 1 · 本周一到周日，空格是还没有聆听的日子'),
              ] else ...[
                _HeatWall(colors: c),
                _Legend(colors: c),
                _FigureCaption(
                  period == _Period.all
                      ? '图 1 · 近 12 周一格一天；颜色越深听得越久'
                      : '图 1 · 本月的每一天，颜色越深听得越久',
                ),
              ],
            ],
          ),
        ),
        _Rule(colors: c),
      ],
    );
  }
}

/// 热力格子的底色：`--wall-empty: color-mix(text 8%, --bg-layer)`。
Color _wallEmpty(ZtColors c) => Color.lerp(c.text, c.layer, 0.92) ?? c.layer;

/// 格子填色：`color-mix(accent N%, wall-empty)`。
Color _wallMix(ZtColors c, double ratio) =>
    Color.lerp(_wallEmpty(c), c.accent, ratio) ?? c.accent;

/// 分级填色：`--fill: level * 18%`。
Color _wallFill(ZtColors c, int level) => _wallMix(c, level * 0.18);

class _HeatWall extends StatelessWidget {
  const _HeatWall({required this.colors});

  final ZtColors colors;

  static const double _cell = 26; // `.wall-figure-compact` 在 12 列时的 --wall-cell-size
  static const double _gap = 2;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final max = _heat.reduce((a, b) => a > b ? a : b);
    final weeks = List<List<int>>.generate(
      _heatCols,
      (col) => List<int>.generate(_heatRows, (row) => _heat[col * _heatRows + row]),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 20,
          child: Column(
            children: [
              for (var r = 0; r < _heatRows; r++) ...[
                if (r > 0) const SizedBox(height: _gap),
                SizedBox(
                  height: _cell,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      switch (r) { 0 => '一', 2 => '三', 4 => '五', 6 => '日', _ => '' },
                      style: TextStyle(fontSize: 10, height: 1, color: c.textTertiary),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var w = 0; w < weeks.length; w++) ...[
                  if (w > 0) const SizedBox(width: _gap),
                  Column(
                    children: [
                      for (var r = 0; r < _heatRows; r++) ...[
                        if (r > 0) const SizedBox(height: _gap),
                        Container(
                          width: _cell,
                          height: _cell,
                          decoration: BoxDecoration(
                            color: _wallFill(c, _level(weeks[w][r], max)),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.colors});

  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Text('少', style: TextStyle(fontSize: 10, color: c.textTertiary)),
          const SizedBox(width: 4),
          for (final fill in const <int>[0, 18, 36, 54, 72, 90])
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: _wallMix(c, fill / 100),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Text('多', style: TextStyle(fontSize: 10, color: c.textTertiary)),
        ],
      ),
    );
  }
}

/// 本周七天方格，对照 `.wall-week-strip`：7 个等宽方格 + 下方周一~周日标签。
class _WeekGrid extends StatelessWidget {
  const _WeekGrid({required this.colors});

  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final max = _weekdayValues.reduce((a, b) => a > b ? a : b);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < 7; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: Column(
                children: [
                  AspectRatio(
                    aspectRatio: 1,
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _wallFill(c, _level(_weekdayValues[i], max)),
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: Text(
                        '${_weekdayValues[i]}',
                        style: TextStyle(fontSize: 12, color: c.text),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _weekdays[i],
                    style: TextStyle(fontSize: 11, height: 1, color: c.textTertiary),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 单行条形图，对照 `.wall-grid-strip` + `.wall-axis`：一格一个值，刻度按 step 抽稀。
class _Strip extends StatelessWidget {
  const _Strip({
    required this.colors,
    required this.values,
    required this.labels,
    required this.step,
  });

  final ZtColors colors;
  final List<int> values;
  final List<String> labels;
  final int step;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final max = values.reduce((a, b) => a > b ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 26,
          child: Row(
            children: [
              for (var i = 0; i < values.length; i++) ...[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: _wallFill(c, _level(values[i], max)),
                      borderRadius: BorderRadius.circular(2),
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
            for (var i = 0; i < values.length; i++) ...[
              if (i > 0) const SizedBox(width: 3),
              Expanded(
                child: Text(
                  i % step == 0 ? labels[i] : '',
                  style: TextStyle(fontSize: 10, height: 1, color: c.textTertiary),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// 「聆听的时钟」+「一周的分布」，对照 `.report-clocks`（1.4fr / 1fr，整块一条底线）。
class _Clocks extends StatelessWidget {
  const _Clocks({
    required this.data,
    required this.colors,
    required this.twoColumn,
  });

  final _PeriodData data;
  final ZtColors colors;
  final bool twoColumn;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final clock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(title: '聆听的时钟', caption: '${data.label} · 一格一小时'),
        _Strip(
          colors: c,
          values: _hours,
          labels: <String>['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '10',
            '11', '12', '13', '14', '15', '16', '17', '18', '19', '20', '21', '22', '23'],
          step: 3,
        ),
        const _FigureCaption('图 2 · 一天 24 小时的分布'),
      ],
    );
    final week = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(title: '一周的分布', caption: '${data.label} · 一格一天'),
        _Strip(
          colors: c,
          values: _weekdayValues,
          labels: _weekdays,
          step: 1,
        ),
        const _FigureCaption('图 3 · 周一到周日'),
      ],
    );

    final body = twoColumn
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 140, child: clock),
              const SizedBox(width: 40),
              Expanded(flex: 100, child: week),
            ],
          )
        : Column(children: [clock, const SizedBox(height: 26), week]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 26, 0, 26),
          child: body,
        ),
        _Rule(colors: c),
      ],
    );
  }
}

/// 习惯 / 发现：两栏事实清单，每行一条 1px 底线（最后一行不画）。
class _Facts extends StatelessWidget {
  const _Facts({
    required this.data,
    required this.colors,
    required this.twoColumn,
  });

  final _PeriodData data;
  final ZtColors colors;
  final bool twoColumn;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final habit = <_Fact>[
      _Fact('当前连续', '最长 ${data.streakLongest} 天', '${data.streakCurrent} 天'),
      _Fact('日均聆听', '按有聆听的日子算', data.averagePerDay),
      _Fact('最投入的一天', data.bestDayLabel, data.bestDayDuration),
      _Fact('单曲循环最多', '${data.topPlays} 次有效播放', data.topTrack),
    ];
    final found = <_Fact>[
      _Fact('新遇见的歌', '第一次听', '${data.newTracks} 首'),
      _Fact('新遇见的歌手', '第一次听', '${data.newArtists} 位'),
      _Fact('听过的歌手', '不重复', '${data.distinctArtists} 位'),
      _Fact('重复度', '平均每首歌', '${data.repeat} 次'),
    ];

    final left = _FactBlock(title: '习惯', caption: data.label, facts: habit, colors: c);
    final right = _FactBlock(title: '发现', caption: data.label, facts: found, colors: c);
    final body = twoColumn
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: left),
              const SizedBox(width: 40),
              Expanded(child: right),
            ],
          )
        : Column(children: [left, const SizedBox(height: 26), right]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 26, 0, 26),
          child: body,
        ),
        _Rule(colors: c),
      ],
    );
  }
}

class _Fact {
  const _Fact(this.label, this.hint, this.value);
  final String label;
  final String hint;
  final String value;
}

class _FactBlock extends StatelessWidget {
  const _FactBlock({
    required this.title,
    required this.caption,
    required this.facts,
    required this.colors,
  });

  final String title;
  final String caption;
  final List<_Fact> facts;
  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeading(title: title, caption: caption),
        for (var i = 0; i < facts.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: i == facts.length - 1
                ? null
                : BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.divider)),
                  ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(facts[i].label,
                          style: TextStyle(fontSize: 11, color: c.textTertiary)),
                      const SizedBox(height: 2),
                      Text(facts[i].hint,
                          style: TextStyle(fontSize: 10, color: c.textTertiary)),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Flexible(
                  child: Text(
                    facts[i].value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 13, color: c.text),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// TOP 榜：反复相遇的歌（1.4fr）+ 熟悉的声音（1fr）。
class _Rankings extends StatelessWidget {
  const _Rankings({required this.colors, required this.twoColumn});

  final ZtColors colors;
  final bool twoColumn;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final tracks = _TrackRanking(colors: c);
    final artists = _ArtistRanking(colors: c);
    final body = twoColumn
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 140, child: tracks),
              const SizedBox(width: 40),
              Expanded(flex: 100, child: artists),
            ],
          )
        : Column(children: [tracks, const SizedBox(height: 26), artists]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 26, 0, 26),
          child: body,
        ),
        _Rule(colors: c),
      ],
    );
  }
}

class _TrackRanking extends StatelessWidget {
  const _TrackRanking({required this.colors});

  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeading(title: '反复相遇的歌', caption: 'TOP 10'),
        for (var i = 0; i < _trackRanking.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: i == _trackRanking.length - 1
                ? null
                : BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.divider)),
                  ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(
                  width: 22,
                  child: Text(
                    (i + 1).toString().padLeft(2, '0'),
                    style: TextStyle(fontSize: 11, color: c.textTertiary),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _trackRanking[i].$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          height: 1.5,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _trackRanking[i].$2,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: c.textTertiary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 108),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _trackRanking[i].$3,
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_trackRanking[i].$4} 次',
                        style: TextStyle(fontSize: 10, color: c.textTertiary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ArtistRanking extends StatelessWidget {
  const _ArtistRanking({required this.colors});

  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeading(title: '熟悉的声音', caption: 'TOP 5'),
        for (var i = 0; i < _artistRanking.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: i == _artistRanking.length - 1
                ? null
                : BoxDecoration(
                    border: Border(bottom: BorderSide(color: c.divider)),
                  ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 22,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      (i + 1).toString().padLeft(2, '0'),
                      style: TextStyle(fontSize: 11, color: c.textTertiary),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _artistRanking[i].$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _artistRanking[i].$2,
                        style: TextStyle(fontSize: 10, color: c.textTertiary),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: SizedBox(
                          height: 3,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ColoredBox(
                                  color: c.text.withValues(alpha: 0.08)),
                              FractionallySizedBox(
                                widthFactor: _artistRanking[i].$3,
                                child: ColoredBox(
                                    color: c.accent.withValues(alpha: 0.65)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Footnote extends StatelessWidget {
  const _Footnote({required this.colors});

  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final style =
        TextStyle(fontSize: 11, height: 1.8, color: c.textTertiary);
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in const <String>[
            '听满 30 秒计一次有效播放；不足 60 秒的歌曲，听满一半计次。短暂聆听仍累计时长。',
            '记录仅保存在本机。清空最近播放不会删除本报告；合作歌曲会计入每位歌手的排行。',
            '超过 180 天的逐次播放记录会按天合并保存，时长与次数不变；时段分布只统计启用之后的数据。',
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(line, style: style),
            ),
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.colors});

  final ZtColors colors;

  @override
  Widget build(BuildContext context) =>
      Container(height: 1, color: colors.divider);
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
