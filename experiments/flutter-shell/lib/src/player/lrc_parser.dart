import '../widgets/lyric_view.dart' show ZtLyricLine;

/// LRC 纯文本解析（对照原仓库 `src/lib/utils/lyrics.ts` 的 `parseLRC` /
/// `parseLyricResponse`）。不依赖 Flutter、不发请求，输入两段原文、输出
/// [ZtLyricLine] 列表（时间单位：秒）。
///
/// 与 TS 版的差异（其余按 `parseLyricResponse` 的行为）：
/// - 一行内连续的多个时间标签各自生成一行（TS 版会把第二个标签留在正文里）；
/// - 支持 `[mm:ss]`、`[mm:ss.xx]`、`[mm:ss.xxx]`、`[mm:ss:xx]`；
/// - 读 `[offset:毫秒]` 元数据并烘进时间轴（TS 版由 `getLyricOffset` 单独处理）；
/// - 翻译行按时间**就近**配对（TS 版只做时间戳全等匹配），因为网易云 `tlyric`
///   的时间戳常有几十毫秒漂移。

/// 行首时间标签：`[mm:ss]` / `[mm:ss.xx]` / `[mm:ss:xx]`，分钟允许 1~3 位。
final RegExp _timeTagPattern = RegExp(r'^\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');

/// 全文扫描用的时间标签（判定是不是 LRC 时用，不锚定行首）。
final RegExp _anyTimeTagPattern = RegExp(r'\[\d{1,3}:\d{2}(?:[.:]\d{1,3})?\]');

/// `[offset:±毫秒]`，大小写不敏感（有的做词写 `[Offset:+500]`）。
final RegExp _offsetTagPattern = RegExp(r'\[offset:\s*([+-]?\d+)\s*\]', caseSensitive: false);

/// 翻译行与主歌词行的最大可接受时间差（毫秒）。超出就当没有译文。
const int _translationToleranceMs = 300;

class _LrcEntry {
  const _LrcEntry({required this.time, required this.text});

  /// 秒，已烘入 offset。
  final double time;
  final String text;
}

/// 是否含至少一个时间标签。纯散文（有些代理返回无时间轴的歌词文本）时为 false。
bool looksLikeLrc(String raw) => _anyTimeTagPattern.hasMatch(raw);

int _millisKey(double seconds) => (seconds * 1000).round();

double _tagSeconds(Match tag) {
  final int minutes = int.parse(tag.group(1)!);
  final int seconds = int.parse(tag.group(2)!);
  // 毫秒位数不定：`.4` → 400ms、`.45` → 450ms、`.456` → 456ms（与 TS 版一致补零到 3 位）。
  final String? fraction = tag.group(3);
  final int millis = fraction == null ? 0 : int.parse(fraction.padRight(3, '0'));
  return minutes * 60 + seconds + millis / 1000;
}

/// `[offset:500]` 的语义是歌词提前 500ms 显示 → 时间轴整体减 500ms。
double _offsetShiftSeconds(String raw) {
  final Match? match = _offsetTagPattern.firstMatch(raw);
  final int? millis = match == null ? null : int.tryParse(match.group(1)!);
  if (millis == null || millis == 0) return 0;
  return -millis / 1000;
}

/// 按行收集「时间标签 + 正文」。空正文行（间奏占位）与无行首时间标签的行
/// （`[ti:]` 等元数据、散文）都会丢弃；[shift] 烘进时间并夹到 ≥0。
List<_LrcEntry> _collect(String raw, {required double shift}) {
  final List<_LrcEntry> entries = <_LrcEntry>[];
  for (final String rawLine in raw.split('\n')) {
    String rest = rawLine.trim();
    if (rest.isEmpty) continue;
    final List<double> times = <double>[];
    while (true) {
      // 允许标签之间留空格：`[00:05] [00:06]词` 仍然是两个时间点。
      final String pending = rest.trimLeft();
      final Match? tag = _timeTagPattern.firstMatch(pending);
      if (tag == null) break;
      times.add(_tagSeconds(tag));
      rest = pending.substring(tag.end);
    }
    if (times.isEmpty) continue;
    final String text = rest.trim();
    if (text.isEmpty) continue;
    for (final double time in times) {
      final double shifted = time + shift;
      entries.add(_LrcEntry(time: shifted < 0 ? 0.0 : shifted, text: text));
    }
  }
  return entries;
}

/// Dart 的 `List.sort` 不稳定，重复时间点必须靠下标兜底才能保持原文顺序。
List<_LrcEntry> _stableSortByTime(List<_LrcEntry> entries) {
  final List<int> order = List<int>.generate(entries.length, (int i) => i);
  order.sort((int a, int b) {
    final int byTime = entries[a].time.compareTo(entries[b].time);
    return byTime != 0 ? byTime : a.compareTo(b);
  });
  return <_LrcEntry>[for (final int i in order) entries[i]];
}

/// 在已排序的译文时间桶里找与 [key] 最接近且未用尽的键（容差 [_translationToleranceMs]）。
///
/// 按主歌词顺序贪心消费：每条译文最多用一次，先来的主歌词先挑，不做全局最优分配。
int? _nearestKey(List<int> keys, Map<int, List<String>> buckets, int key) {
  if (buckets[key]?.isNotEmpty ?? false) return key;
  int? best;
  int bestDelta = 0;
  for (final int candidate in keys) {
    if (!(buckets[candidate]?.isNotEmpty ?? false)) continue;
    final int delta = (candidate - key).abs();
    if (delta > _translationToleranceMs) {
      // keys 升序：越过目标且已超容差，后面的只会更远。
      if (candidate > key) break;
      continue;
    }
    if (best == null || delta < bestDelta) {
      best = candidate;
      bestDelta = delta;
    }
  }
  return best;
}

/// 解析主歌词 [raw]（LRC 原文），可选地用 [translationRaw]（`tlyric.lyric` 原文）
/// 为命中的行补译文。
///
/// 返回行按时间升序（同时间点保持原文顺序）；没有可用行时返回空列表。
List<ZtLyricLine> parseLrc(String raw, {String? translationRaw}) {
  if (raw.trim().isEmpty) return const <ZtLyricLine>[];
  final double shift = _offsetShiftSeconds(raw);
  final List<_LrcEntry> entries = _stableSortByTime(_collect(raw, shift: shift));
  if (entries.isEmpty) return const <ZtLyricLine>[];

  // 译文共用主歌词的时间轴：翻译文件自己的 `[offset:]` 不再二次生效，
  // 否则同一份歌词会被平移两次。
  final String translationText = translationRaw?.trim() ?? '';
  final List<_LrcEntry> translations =
      translationText.isEmpty ? const <_LrcEntry>[] : _collect(translationText, shift: shift);
  final Map<int, List<String>> buckets = <int, List<String>>{};
  for (final _LrcEntry entry in translations) {
    buckets.putIfAbsent(_millisKey(entry.time), () => <String>[]).add(entry.text);
  }
  final List<int> keys = buckets.keys.toList()..sort();

  final List<ZtLyricLine> lines = <ZtLyricLine>[];
  for (final _LrcEntry entry in entries) {
    String? translation;
    if (keys.isNotEmpty) {
      final int? key = _nearestKey(keys, buckets, _millisKey(entry.time));
      if (key != null) translation = buckets[key]!.removeAt(0);
    }
    lines.add(ZtLyricLine(time: entry.time, text: entry.text, translation: translation));
  }
  return lines;
}
