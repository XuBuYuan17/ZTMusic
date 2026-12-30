/// URL 获取与 fallback 链，移植自 `src/lib/player/url-resolver.ts`。
///
/// 只做「拿到一串可播 URL + 记清楚每一步的来源」，不发网络请求、不碰播放器：
/// 音源经注入的 [UrlFetcher] 取，持久层（TS 里的 IndexedDB / SQLite）经注入的
/// [UrlCacheStore] 存取，两者缺省即跳过对应阶段。时钟可注入，所以 TTL 与超时都能单测。
///
/// 阶段顺序对齐 `getPlayableUrls`：
///   0. 内存预取缓存 → 1. 持久缓存 → 2. Phase 1 快速出声（standard/higher/偏好）
///   → 3. Phase 2 unblock → 4. Phase 3 match 解灰 → 5. Phase 4 老接口
///   → 6. Phase 5 试听片段 → 7. Phase 6 官方 fallback 模板兜底
/// 后台填充对齐 `fillFallbackUrls` 的骨架，见 [UrlResolver.fillUrls]。

import '../models/models.dart';

/// 音质优先级（下标越小音质越好），对齐 `QUALITY_ORDER`。
const List<String> qualityOrder = <String>['lossless', 'exhigh', 'higher', 'standard'];

/// 预取缓存最大条目，对齐 `LIMITS.MAX_PREFETCH`。
const int maxPrefetchEntries = 10;

/// URL 缓存有效期，对齐 `dbCache.urlSetEntry` 的默认 1 小时。
const Duration defaultUrlTtl = Duration(hours: 1);

/// `PLAYBACK.FAST_TIMEOUT`。
const Duration fastRequestTimeout = Duration(milliseconds: 3500);

/// `PLAYBACK.FALLBACK_TIMEOUT`。
const Duration fallbackRequestTimeout = Duration(milliseconds: 5000);

/// 可注入时钟。
typedef ClockFn = DateTime Function();

/// 官方兜底 URL 模板构造器。
typedef FallbackUrlBuilder = String Function(String trackId);

/// 请求是否已过期（切歌/取消），对齐 TS 的 `AbortSignal` + `isStale`。
typedef StaleCheck = bool Function();

/// 单次音源调用，供 [UrlResolver] 内部复用的闭包形状。
typedef FetchCall = Future<Map<String, dynamic>?> Function();

DateTime _systemClock() => DateTime.now();

String _stringOf(Object? value) => value is String ? value : '';

bool _boolOf(Object? value) => value is bool ? value : false;

double? _doubleOf(Object? value) => value is num ? value.toDouble() : null;

final RegExp _insecureNeteaseUrl =
    RegExp(r'^http://([^/?#]+\.music\.126\.net)([/?#]|$)', caseSensitive: false);
final RegExp _urlUserInfo = RegExp(r'^https?://[^/?#]*@', caseSensitive: false);
final RegExp _httpScheme = RegExp(r'^https?://', caseSensitive: false);

/// 播放地址规范化，对齐 `normalizePlayUrl`：trim + 网易云域名 http 升 https。
String normalizePlayUrl(Object? value) {
  if (value is! String) return '';
  final String trimmed = value.trim();
  if (trimmed.isEmpty) return '';
  if (!_insecureNeteaseUrl.hasMatch(trimmed)) return trimmed;
  return trimmed.replaceFirstMapped(_insecureNeteaseUrl, (RegExpMatch match) {
    final String host = match.group(1) ?? '';
    final String boundary = match.group(2) ?? '';
    return 'https://$host$boundary';
  });
}

/// 只放行无内嵌凭据的 http/https 地址，对齐 `getOriginalPlayableUrls` 的 URL 校验。
bool isPlayableUrl(String url) =>
    url.isNotEmpty &&
    _httpScheme.hasMatch(url) &&
    !_urlUserInfo.hasMatch(url);

/// `FALLBACK_URL_TEMPLATE`：官方外链兜底，不需要 cookie。
String defaultFallbackUrlTemplate(String trackId) =>
    'https://music.163.com/song/media/outer/url?id=$trackId.mp3';

/// URL 来源阶段，用于 UI 文案与诊断（TS 里散落在 `firstUrlLevel` 字符串中）。
enum UrlSourceKind {
  /// 命中内存预取或持久缓存。
  cache,

  /// 标准音质（含 `standard+unblock`）。
  standard,

  /// 较高音质。
  higher,

  /// 极高清 / 无损。
  ex,

  /// 官方模板兜底、match 解灰、老接口、外部音源等非主链路来源。
  fallback,
}

/// 把 `firstUrlLevel` 归类到 [UrlSourceKind]。缓存阶段由调用方直接标 [UrlSourceKind.cache]。
UrlSourceKind sourceKindForLevel(String level) {
  final String clean = level.replaceAll('+unblock', '').trim().toLowerCase();
  if (clean.isEmpty) return UrlSourceKind.fallback;
  if (clean == 'standard') return UrlSourceKind.standard;
  if (clean == 'higher') return UrlSourceKind.higher;
  if (clean == 'exhigh' || clean == 'lossless') return UrlSourceKind.ex;
  // match / old-api / plugin:* / template-fallback 都归入兜底档。
  return UrlSourceKind.fallback;
}

/// 音质是否优于基准档（`isBetterThanLevel`）。基准为空视为「都算更好」。
bool isBetterThanLevel(String level, String baseLevel) {
  if (baseLevel.isEmpty) return true;
  final String cleanBase = baseLevel.replaceAll('+unblock', '');
  final int idx1 = qualityOrder.indexOf(level);
  final int idx2 = qualityOrder.indexOf(cleanBase);
  if (idx1 == -1 || idx2 == -1) return false;
  return idx1 < idx2;
}

/// 按用户偏好排序音质优先级（`orderedPlayLevels`）。
List<String> orderedLevels(String preferredLevel) {
  final List<String> levels = List<String>.from(qualityOrder);
  final int prefIdx = levels.indexOf(preferredLevel);
  if (prefIdx > 0) {
    levels.removeAt(prefIdx);
    levels.insert(0, preferredLevel);
  }
  return levels;
}

List<String> _uniqueLevels(Iterable<String> levels) {
  final List<String> result = <String>[];
  for (final String level in levels) {
    if (level.isEmpty || result.contains(level)) continue;
    result.add(level);
  }
  return result;
}

/// 一条缓存记录：可播 URL 列表 + 元数据 + 过期时刻。
class UrlCacheEntry {
  const UrlCacheEntry({
    required this.urls,
    required this.expiresAt,
    this.level = '',
    this.source = '',
    this.isTrial = false,
    this.loudnessAttenuationDb,
  });

  final List<String> urls;
  final DateTime expiresAt;

  /// 首条 URL 的实际档位（可能带 `+unblock` 后缀）。
  final String level;

  /// 首条 URL 的音源标识，用于日志与 `firstUrlLevel` 缺失时的兜底。
  final String source;
  final bool isTrial;

  /// 响度归一化衰减（dB），随音源返回，播放器据此设增益。
  final double? loudnessAttenuationDb;

  bool isValidAt(DateTime now) => urls.isNotEmpty && expiresAt.isAfter(now);

  /// 交给持久层序列化用；持久层自己决定存哪、怎么淘汰。
  Map<String, dynamic> toMap() => <String, dynamic>{
        'urls': List<String>.from(urls),
        'expiresAt': expiresAt.toIso8601String(),
        'level': level,
        'source': source,
        'isTrial': isTrial,
        'loudnessAttenuationDb': loudnessAttenuationDb,
      };

  static UrlCacheEntry? fromMap(Object? value) {
    if (value is! Map<Object?, Object?>) return null;
    final Object? rawUrls = value['urls'];
    if (rawUrls is! List<Object?>) return null;
    final List<String> urls = <String>[];
    for (final Object? item in rawUrls) {
      if (item is String && item.isNotEmpty && !urls.contains(item)) urls.add(item);
    }
    if (urls.isEmpty) return null;
    final Object? rawExpiry = value['expiresAt'];
    if (rawExpiry is! String) return null;
    DateTime? parsed;
    try {
      parsed = DateTime.parse(rawExpiry);
    } on FormatException {
      parsed = null;
    }
    if (parsed == null) return null;
    return UrlCacheEntry(
      urls: urls,
      expiresAt: parsed,
      level: _stringOf(value['level']),
      source: _stringOf(value['source']),
      isTrial: _boolOf(value['isTrial']),
      loudnessAttenuationDb: _doubleOf(value['loudnessAttenuationDb']),
    );
  }
}

/// 内存预取缓存：LRU + TTL，对齐 TS 的 `prefetchCache: Map<SongId, string[]>`，
/// 补上 TS 交给 IndexedDB 的过期语义（TS 命中后也要 `expiresAt > Date.now()` 才认）。
class UrlMemoryCache {
  UrlMemoryCache({
    this.maxEntries = maxPrefetchEntries,
    this.ttl = defaultUrlTtl,
    ClockFn? clock,
  })  : clock = clock ?? _systemClock,
        _entries = <String, UrlCacheEntry>{};

  final int maxEntries;
  final Duration ttl;
  final ClockFn clock;

  final Map<String, UrlCacheEntry> _entries;

  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;

  /// 当前键顺序（最旧在前），便于验证 LRU 淘汰顺序。
  List<String> get keys => List<String>.from(_entries.keys);

  /// 命中即消费：TS 的 prefetch 命中后会 `delete(id)`，避免复用一份可能已失效的地址。
  UrlCacheEntry? take(String id) {
    final UrlCacheEntry? entry = _entries.remove(id);
    if (entry == null) return null;
    if (!entry.isValidAt(clock())) return null;
    return entry;
  }

  /// 只读命中，顺带清掉过期项并提升最近使用度。
  UrlCacheEntry? peek(String id) {
    final UrlCacheEntry? entry = _entries[id];
    if (entry == null) return null;
    if (!entry.isValidAt(clock())) {
      _entries.remove(id);
      return null;
    }
    _entries.remove(id);
    _entries[id] = entry;
    return entry;
  }

  void put(String id, UrlCacheEntry entry) {
    if (id.isEmpty || entry.urls.isEmpty) return;
    _entries.remove(id);
    _entries[id] = entry;
    _trim();
  }

  /// 便捷写入：过期时刻按本缓存的 [ttl] 与 [clock] 计算。
  void putUrls(
    String id,
    List<String> urls, {
    String level = '',
    String source = '',
    bool isTrial = false,
    double? loudnessAttenuationDb,
  }) {
    put(
      id,
      UrlCacheEntry(
        urls: List<String>.from(urls),
        expiresAt: clock().add(ttl),
        level: level,
        source: source,
        isTrial: isTrial,
        loudnessAttenuationDb: loudnessAttenuationDb,
      ),
    );
  }

  void remove(String id) => _entries.remove(id);

  void clear() => _entries.clear();

  void _trim() {
    if (maxEntries <= 0) {
      _entries.clear();
      return;
    }
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }
}

/// 音源注入接口。返回一帧「类 song/url 响应」，字段对齐 `musicService.getStream`：
/// `url` / `level` / `isTrial`（或 `freeTrialInfo`）/ `source` / `cacheable` /
/// `loudnessAttenuationDb`（或 `gain`）。返回 null 表示该档没有音源；**允许抛异常**，
/// 解析器会记一条 `*:error` 到 `ResolvedUrl.trace` 后当作该档失败继续下一档（等价 TS 的
/// `try/catch → logPlayUrlAttempt('error') → null`），不会把异常冒泡到播放调用方。
///
/// [unblock] 为 true 时对应 Phase 2（请求解灰音源）。
abstract class UrlFetcher {
  Future<Map<String, dynamic>?> fetch(ZtTrack track, String quality,
      {bool unblock});

  /// Phase 3：解灰匹配（TS 的 `songUrlMatch`）。不实现即跳过该阶段。
  Future<Map<String, dynamic>?> fetchMatch(ZtTrack track) async => null;

  /// Phase 4：老版 `/song/url` 兜底（TS 的 `songUrlOld`）。不实现即跳过该阶段。
  Future<Map<String, dynamic>?> fetchLegacy(ZtTrack track) async => null;
}

/// 持久缓存注入接口（TS 的 `dbCache.urlGetEntry` / `urlSetEntry`）。
///
/// 命名空间、容量淘汰、跨登录态失效都由实现方负责——[UrlResolver] 只在写入时
/// 把「可缓存的官方候选」交给它，读取时用 [UrlCacheEntry.isValidAt] 判过期。
abstract class UrlCacheStore {
  Future<UrlCacheEntry?> load(String trackId);
  Future<void> save(String trackId, UrlCacheEntry entry);

  /// 删除整条记录（不给 [url]）或指定的一条地址，对齐 `dbCache.urlRemove`。
  /// 默认不做事，持久层按需覆盖。
  Future<void> remove(String trackId, {String? url}) async {}
}

/// 一次解析的结果，对齐 `PlayableUrlsResult` + 来源记录。
class ResolvedUrl {
  const ResolvedUrl({
    required this.trackId,
    required this.urls,
    required this.level,
    required this.source,
    required this.isTrial,
    this.loudnessAttenuationDb,
    this.trace = const <String>[],
  });

  factory ResolvedUrl.aborted(String trackId, List<String> trace) => ResolvedUrl(
        trackId: trackId,
        urls: const <String>[],
        level: '',
        source: UrlSourceKind.fallback,
        isTrial: false,
        trace: List<String>.from(trace),
      );

  final String trackId;

  /// 按优先级排列的可播候选，直接喂给 `FallbackMachine`。
  final List<String> urls;

  /// 首条 URL 的实际档位；纯兜底时可能为空。
  final String level;
  final UrlSourceKind source;

  /// 所有候选都是试听片段（TS 的 `isTrial` 判据原样保留）。
  final bool isTrial;
  final double? loudnessAttenuationDb;

  /// 每一步的来源，形如 `phase1:standard:ok:official`，排查「为什么是这一档」用。
  final List<String> trace;

  bool get hasUrl => urls.isNotEmpty;
  String? get firstUrl => urls.isEmpty ? null : urls.first;
}

/// [UrlResolver.fillUrls] 的产出。
class UrlFillResult {
  const UrlFillResult({
    required this.urls,
    this.discovered = const <String>[],
    this.upgraded = false,
    this.upgradedUrl,
    this.level = '',
    this.trace = const <String>[],
  });

  /// 补全后的完整候选列表（含原有 URL）。
  final List<String> urls;

  /// 本次新增的 URL，喂给 `FallbackMachine.mergeUrls`。
  final List<String> discovered;

  /// 是否拿到了更优音质并顶到了列表首位。
  final bool upgraded;
  final String? upgradedUrl;
  final String level;
  final List<String> trace;
}

class _Candidate {
  const _Candidate({
    required this.url,
    required this.level,
    required this.source,
    required this.isTrial,
    required this.cacheable,
    this.loudnessAttenuationDb,
  });

  final String url;
  final String level;
  final String source;
  final bool isTrial;
  final bool cacheable;
  final double? loudnessAttenuationDb;
}

/// URL 解析器。网络与磁盘都在注入的接口后面，本机可跑纯逻辑单测。
class UrlResolver {
  UrlResolver({
    required this.fetcher,
    this.cacheStore,
    UrlMemoryCache? cache,
    ClockFn? now,
    this.defaultQuality = 'standard',
    this.fastTimeout = fastRequestTimeout,
    this.fallbackTimeout = fallbackRequestTimeout,
    this.ttl = defaultUrlTtl,
    FallbackUrlBuilder? fallbackTemplate,
  })  : clock = now ?? _systemClock,
        memoryCache = cache ?? UrlMemoryCache(clock: now),
        fallbackTemplate = fallbackTemplate ?? defaultFallbackUrlTemplate;

  final UrlFetcher fetcher;
  final UrlCacheStore? cacheStore;

  /// 预取缓存；上层预取下一首时可以直接 `memoryCache.putUrls(...)`。
  final UrlMemoryCache memoryCache;
  final ClockFn clock;
  final FallbackUrlBuilder fallbackTemplate;

  /// 用户偏好缺失时的档位。
  final String defaultQuality;
  final Duration fastTimeout;
  final Duration fallbackTimeout;

  /// 写入 [cacheStore] 的记录有效期（内存缓存的有效期由 `UrlMemoryCache.ttl` 决定）。
  final Duration ttl;

  /// 解析一首歌的可播 URL 列表。
  Future<ResolvedUrl> resolve(
    ZtTrack track, {
    String? quality,
    bool forceRefresh = false,
    StaleCheck? isStale,
  }) async {
    final List<String> trace = <String>[];
    final String id = track.id;
    final String preferred = _preferred(quality);
    if (_stale(isStale)) {
      trace.add('aborted');
      return ResolvedUrl.aborted(id, trace);
    }

    // 手动换档跳过旧缓存，重新请求用户指定的档位（同 TS 的 forceRefresh）。
    if (!forceRefresh) {
      final UrlCacheEntry? prefetched = memoryCache.take(id);
      if (prefetched != null) {
        trace.add('prefetch-hit:${prefetched.level}');
        return _fromEntry(id, prefetched, trace);
      }
      trace.add('prefetch-miss');
      final UrlCacheStore? store = cacheStore;
      if (store != null) {
        UrlCacheEntry? persisted;
        try {
          persisted = await store.load(id);
        } catch (_) {
          trace.add('cache-load-error');
        }
        if (_stale(isStale)) {
          trace.add('aborted');
          return ResolvedUrl.aborted(id, trace);
        }
        if (persisted != null && persisted.isValidAt(clock())) {
          trace.add('cache-hit:${persisted.level}');
          memoryCache.put(id, persisted);
          return _fromEntry(id, persisted, trace);
        }
        trace.add('cache-miss');
      }
    }

    final List<_Candidate> candidates = <_Candidate>[];
    final List<_Candidate> trials = <_Candidate>[];
    final List<String> tiers = forceRefresh
        ? _tiersFrom(preferred)
        : _uniqueLevels(<String>['standard', 'higher', preferred]);
    String firstLevel = '';

    // Phase 1 —— 快速出声：按档位顺序问官方，拿到非试听 URL 就停。
    for (final String level in tiers) {
      final _Candidate? candidate = await _fetchOfficial(
          track, level, false, fastTimeout, trace, 'phase1');
      if (_stale(isStale)) {
        trace.add('aborted');
        return ResolvedUrl.aborted(id, trace);
      }
      if (candidate == null) continue;
      if (candidate.isTrial) {
        _addCandidate(trials, candidate);
        continue;
      }
      _addCandidate(candidates, candidate);
      firstLevel = candidate.level;
      break;
    }

    // Phase 2 —— 还没音源就换 unblock 链路再问一轮（同样用快速超时）。
    if (candidates.isEmpty) {
      for (final String level in tiers) {
        final _Candidate? candidate = await _fetchOfficial(
            track, level, true, fastTimeout, trace, 'phase2');
        if (_stale(isStale)) {
          trace.add('aborted');
          return ResolvedUrl.aborted(id, trace);
        }
        if (candidate == null) continue;
        if (candidate.isTrial) {
          _addCandidate(trials, candidate);
          continue;
        }
        _addCandidate(candidates, candidate);
        firstLevel = '${candidate.level}+unblock';
        break;
      }
    }

    // Phase 3 —— 解灰匹配。
    if (candidates.isEmpty) {
      final _Candidate? matched = await _fetchAuxiliary(
        () => fetcher.fetchMatch(track),
        requestedLevel: 'match',
        source: 'match',
        cacheable: true,
        timeout: fastTimeout,
        trace: trace,
        stage: 'phase3',
      );
      if (_stale(isStale)) {
        trace.add('aborted');
        return ResolvedUrl.aborted(id, trace);
      }
      if (matched != null) {
        _addCandidate(candidates, matched);
        firstLevel = 'match';
      }
    }

    // Phase 4 —— 老版 /song/url 兜底（结果不可缓存，档位信息已经不可信）。
    if (candidates.isEmpty) {
      final _Candidate? old = await _fetchAuxiliary(
        () => fetcher.fetchLegacy(track),
        requestedLevel: 'old-api',
        source: 'old-api',
        cacheable: false,
        timeout: fastTimeout,
        trace: trace,
        stage: 'phase4',
      );
      if (_stale(isStale)) {
        trace.add('aborted');
        return ResolvedUrl.aborted(id, trace);
      }
      if (old != null) {
        _addCandidate(candidates, old);
        firstLevel = 'old-api';
      }
    }

    // Phase 5 —— 只有试听片段：宁可放 30 秒也不要没声音。
    if (candidates.isEmpty && trials.isNotEmpty) {
      for (final _Candidate trial in trials) {
        _addCandidate(
          candidates,
          _Candidate(
            url: trial.url,
            level: trial.level,
            source: trial.source,
            isTrial: true,
            cacheable: false,
            loudnessAttenuationDb: trial.loudnessAttenuationDb,
          ),
        );
      }
      // TS 在这里会把 firstUrlLevel 留空；本移植保留档位字符串，source 归类才有依据。
      firstLevel = trials.first.level;
      trace.add('phase5:trial:${trials.length}');
    }

    // Phase 6 —— 官方外链模板：一个真 URL 都没拿到时的最后一条，不算试听。
    if (candidates.isEmpty) {
      final String template = normalizePlayUrl(fallbackTemplate(id));
      if (isPlayableUrl(template)) {
        _addCandidate(
          candidates,
          _Candidate(
            url: template,
            level: 'template-fallback',
            source: 'template-fallback',
            isTrial: false,
            cacheable: false,
          ),
        );
        trace.add('phase6:template-fallback');
      } else {
        trace.add('phase6:no-fallback');
      }
    }

    final List<String> urls =
        candidates.map((_Candidate c) => c.url).toList(growable: false);
    final bool isTrial =
        candidates.isNotEmpty && candidates.every((_Candidate c) => c.isTrial);

    // 只把「可缓存且非试听」的候选交给缓存层，模板兜底下次再取也一样，不值得存。
    final List<String> cacheUrls = <String>[];
    String cacheSource = '';
    double? cacheGain;
    for (final _Candidate candidate in candidates) {
      if (!candidate.cacheable || candidate.isTrial) continue;
      if (!cacheUrls.contains(candidate.url)) cacheUrls.add(candidate.url);
      if (cacheSource.isEmpty) {
        cacheSource = candidate.source;
        cacheGain = candidate.loudnessAttenuationDb;
      }
    }
    if (cacheUrls.isNotEmpty) {
      final UrlCacheEntry entry = UrlCacheEntry(
        urls: cacheUrls,
        expiresAt: clock().add(ttl),
        level: firstLevel,
        source: cacheSource,
        loudnessAttenuationDb: cacheGain,
      );
      memoryCache.put(id, entry);
      trace.add('cache-write:${cacheUrls.length}');
      await _save(id, entry, trace);
    }
    if (urls.isEmpty) trace.add('no-url');

    return ResolvedUrl(
      trackId: id,
      urls: urls,
      level: firstLevel,
      source:
          candidates.isEmpty ? UrlSourceKind.fallback : sourceKindForLevel(firstLevel),
      isTrial: isTrial,
      loudnessAttenuationDb:
          candidates.isEmpty ? null : candidates.first.loudnessAttenuationDb,
      trace: trace,
    );
  }

  /// 后台补齐更多候选 URL（`fillFallbackUrls` 的骨架）：偏好音质 → unblock → 官方模板。
  ///
  /// 与 [FallbackMachine] 配合：切歌时 `setFillPending(true)`，本方法跑完后
  /// `mergeUrls(result.discovered)` 再 `setFillPending(false)`，
  /// 期间 `next()` 会返回 waiting 而不是 exhausted。
  /// 音源插件与 match/老接口这几步属于外部音源范畴，M2 暂不移植。
  Future<UrlFillResult> fillUrls(
    ZtTrack track, {
    List<String> currentUrls = const <String>[],
    String firstUrlLevel = '',
    String? quality,
    bool Function(String url)? isUrlFailed,
    StaleCheck? isStale,
    void Function(List<String> discovered)? onUrls,
  }) async {
    final List<String> trace = <String>[];
    final List<String> urls = <String>[];
    final String id = track.id;
    final String preferred = _preferred(quality);
    final List<String> levels = orderedLevels(preferred);
    final List<_Candidate> cacheableCandidates = <_Candidate>[];
    bool failed(String url) => (isUrlFailed?.call(url)) ?? false;
    String levelOfFirst = firstUrlLevel;
    bool upgraded = false;
    String? upgradedUrl;

    for (final String url in currentUrls) {
      if (url.isEmpty || failed(url) || urls.contains(url)) continue;
      urls.add(url);
    }

    void notify() {
      if (_stale(isStale)) return;
      final List<String> fresh =
          urls.where((String url) => !currentUrls.contains(url)).toList();
      if (fresh.isNotEmpty) onUrls?.call(fresh);
    }

    // Step 1 偏好的完整档位表；服务端会把拿不到的档位降档，所以记的是「实际拿到的档位」。
    final Set<String> covered = <String>{};
    for (final String level in levels) {
      if (_stale(isStale)) return _fillResult(urls, currentUrls, trace, upgraded, upgradedUrl, levelOfFirst);
      if (covered.contains(level)) continue;
      final _Candidate? result = await _fetchOfficial(
          track, level, false, fallbackTimeout, trace, 'fill-official');
      if (_stale(isStale)) return _fillResult(urls, currentUrls, trace, upgraded, upgradedUrl, levelOfFirst);
      if (result == null || failed(result.url)) continue;
      if (result.cacheable && !result.isTrial) _addCandidate(cacheableCandidates, result);
      covered.add(result.level);
      if (urls.contains(result.url)) continue;
      if (!upgraded && urls.isNotEmpty && isBetterThanLevel(result.level, firstUrlLevel)) {
        urls.insert(0, result.url);
        upgraded = true;
        upgradedUrl = result.url;
        levelOfFirst = result.level;
        trace.add('fill-official:upgrade:${result.level}');
      } else {
        urls.add(result.url);
        trace.add('fill-official:append:${result.level}');
      }
      notify();
    }

    // Step 2 另一条音源，档位覆盖情况要重新算。
    final Set<String> coveredUnblock = <String>{};
    for (final String level in levels) {
      if (_stale(isStale)) return _fillResult(urls, currentUrls, trace, upgraded, upgradedUrl, levelOfFirst);
      if (coveredUnblock.contains(level)) continue;
      final _Candidate? result = await _fetchOfficial(
          track, level, true, fallbackTimeout, trace, 'fill-unblock');
      if (_stale(isStale)) return _fillResult(urls, currentUrls, trace, upgraded, upgradedUrl, levelOfFirst);
      if (result == null || failed(result.url)) continue;
      if (result.cacheable && !result.isTrial) _addCandidate(cacheableCandidates, result);
      coveredUnblock.add(result.level);
      if (urls.contains(result.url)) continue;
      urls.add(result.url);
      trace.add('fill-unblock:append:${result.level}');
      notify();
    }

    // Step 3 官方外链模板。
    if (!_stale(isStale)) {
      final String template = normalizePlayUrl(fallbackTemplate(id));
      if (isPlayableUrl(template) && !failed(template) && !urls.contains(template)) {
        urls.add(template);
        trace.add('fill:template-fallback');
        notify();
      }
    }

    if (cacheableCandidates.isNotEmpty && !_stale(isStale)) {
      final List<String> cacheUrls = <String>[];
      for (final _Candidate candidate in cacheableCandidates) {
        if (failed(candidate.url) || cacheUrls.contains(candidate.url)) continue;
        if (!urls.contains(candidate.url)) continue;
        cacheUrls.add(candidate.url);
      }
      if (cacheUrls.isNotEmpty) {
        final UrlCacheEntry entry = UrlCacheEntry(
          urls: cacheUrls,
          expiresAt: clock().add(ttl),
          level: levelOfFirst,
          source: cacheableCandidates.first.source,
          loudnessAttenuationDb: cacheableCandidates.first.loudnessAttenuationDb,
        );
        memoryCache.put(id, entry);
        trace.add('fill-cache-write:${cacheUrls.length}');
        await _save(id, entry, trace);
      }
    }

    return _fillResult(urls, currentUrls, trace, upgraded, upgradedUrl, levelOfFirst);
  }

  /// 主动失效一条地址（播放报错时调用）：内存里剔掉、持久层删除，
  /// 对齐 `invalidatePlayableUrl`，配合 `FallbackMachine.markFailed` 使用。
  void invalidateCache(String trackId, String url) {
    final String normalized = normalizePlayUrl(url);
    if (normalized.isEmpty) return;
    final UrlCacheEntry? entry = memoryCache.peek(trackId);
    if (entry == null) return;
    final List<String> rest =
        entry.urls.where((String item) => item != normalized).toList();
    if (rest.length == entry.urls.length) return;
    if (rest.isEmpty) {
      memoryCache.remove(trackId);
      return;
    }
    memoryCache.put(
      trackId,
      UrlCacheEntry(
        urls: rest,
        expiresAt: entry.expiresAt,
        level: entry.level,
        source: entry.source,
        isTrial: entry.isTrial,
        loudnessAttenuationDb: entry.loudnessAttenuationDb,
      ),
    );
  }

  /// [invalidateCache] 的持久层部分：删掉这条缓存里的地址。
  Future<void> invalidate(String trackId, String url) async {
    final String normalized = normalizePlayUrl(url);
    if (normalized.isEmpty) return;
    invalidateCache(trackId, normalized);
    final UrlCacheStore? store = cacheStore;
    if (store == null) return;
    try {
      await store.remove(trackId, url: normalized);
    } catch (_) {
      // 缓存删除失败不影响播放，下一次解析会重新覆盖这条记录。
    }
  }

  ResolvedUrl _fromEntry(String id, UrlCacheEntry entry, List<String> trace) {
    final String level =
        entry.level.isNotEmpty ? entry.level : entry.source;
    return ResolvedUrl(
      trackId: id,
      urls: List<String>.from(entry.urls),
      level: level,
      source: UrlSourceKind.cache,
      isTrial: entry.isTrial,
      loudnessAttenuationDb: entry.loudnessAttenuationDb,
      trace: trace,
    );
  }

  Future<void> _save(String id, UrlCacheEntry entry, List<String> trace) async {
    final UrlCacheStore? store = cacheStore;
    if (store == null) return;
    try {
      await store.save(id, entry);
    } catch (_) {
      trace.add('cache-save-error');
    }
  }

  UrlFillResult _fillResult(
    List<String> urls,
    List<String> currentUrls,
    List<String> trace,
    bool upgraded,
    String? upgradedUrl,
    String level,
  ) {
    return UrlFillResult(
      urls: List<String>.from(urls),
      discovered:
          urls.where((String url) => !currentUrls.contains(url)).toList(),
      upgraded: upgraded,
      upgradedUrl: upgradedUrl,
      level: level,
      trace: trace,
    );
  }

  String _preferred(String? quality) {
    if (quality == null) return defaultQuality;
    final String trimmed = quality.trim();
    return trimmed.isEmpty ? defaultQuality : trimmed;
  }

  bool _stale(StaleCheck? isStale) => isStale != null && isStale();

  List<String> _tiersFrom(String level) {
    final int idx = qualityOrder.indexOf(level);
    return idx < 0
        ? List<String>.from(qualityOrder)
        : List<String>.from(qualityOrder.sublist(idx));
  }

  Future<_Candidate?> _fetchOfficial(
    ZtTrack track,
    String level,
    bool unblock,
    Duration timeout,
    List<String> trace,
    String stage,
  ) async {
    final String suffix = unblock ? '+unblock' : '';
    final String label = '$stage:$level$suffix';
    try {
      final Map<String, dynamic>? payload =
          await fetcher.fetch(track, level, unblock: unblock).timeout(timeout);
      final _Candidate? candidate = _candidateFrom(
        payload,
        requestedLevel: level,
        source: unblock ? 'official-unblock' : 'official',
        cacheable: true,
      );
      if (candidate == null) {
        trace.add('$label:empty');
        return null;
      }
      trace.add(candidate.isTrial ? '$label:trial' : '$label:ok:${candidate.source}');
      return candidate;
    } catch (_) {
      trace.add('$label:error');
      return null;
    }
  }

  Future<_Candidate?> _fetchAuxiliary(
    FetchCall call, {
    required String requestedLevel,
    required String source,
    required bool cacheable,
    required Duration timeout,
    required List<String> trace,
    required String stage,
  }) async {
    try {
      final Map<String, dynamic>? payload = await call().timeout(timeout);
      final _Candidate? candidate = _candidateFrom(
        payload,
        requestedLevel: requestedLevel,
        source: source,
        cacheable: cacheable,
      );
      if (candidate == null) {
        trace.add('$stage:$requestedLevel:empty');
        return null;
      }
      trace.add('$stage:${candidate.source}:ok');
      return candidate;
    } catch (_) {
      trace.add('$stage:$requestedLevel:error');
      return null;
    }
  }

  _Candidate? _candidateFrom(
    Map<String, dynamic>? payload, {
    required String requestedLevel,
    required String source,
    required bool cacheable,
  }) {
    if (payload == null) return null;
    final String url = normalizePlayUrl(payload['url']);
    if (!isPlayableUrl(url)) return null;
    final Object? rawLevel = payload['level'];
    final String level = (rawLevel is String && rawLevel.trim().isNotEmpty)
        ? rawLevel.trim()
        : requestedLevel;
    final Object? rawSource = payload['source'];
    final bool isTrial = _boolOf(payload['isTrial']) || payload['freeTrialInfo'] != null;
    final Object? rawCacheable = payload['cacheable'];
    return _Candidate(
      url: url,
      level: level,
      source: _stringOf(rawSource).isEmpty ? source : _stringOf(rawSource),
      isTrial: isTrial,
      cacheable: rawCacheable is bool ? rawCacheable : cacheable,
      loudnessAttenuationDb:
          _doubleOf(payload['loudnessAttenuationDb']) ?? _doubleOf(payload['gain']),
    );
  }

  void _addCandidate(List<_Candidate> candidates, _Candidate candidate) {
    if (candidates.any((_Candidate item) => item.url == candidate.url)) return;
    candidates.add(candidate);
  }
}
