import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../native/zt_core.dart';
import '../player/lrc_parser.dart';
import '../services/music_service.dart';
import '../widgets/lyric_view.dart' show ZtLyricLine, ztDemoLyricLines;
import 'account_providers.dart';

/// 真实歌词接口是否可用：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [musicServiceProvider] 的判定保持一致；测试里可用 `overrideWithValue` 切换。
final lyricServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

/// 当前播放页歌词的来源。
enum LyricSource {
  /// 没有可渲染的歌词（还没开始加载，或接口明确返回空歌词）。
  none,

  /// 演示歌词：真核不可用、曲目是演示数据、或真实请求失败时的回退。
  demo,

  /// 网易云 `/lyric` 解析出的真实歌词。
  netease,
}

/// 网易云的歌曲 id 是纯数字；演示数据用的是 `t1` / `liked` 之类的假 id。
final RegExp _neteaseTrackIdPattern = RegExp(r'^\d{1,20}$');

/// 是否值得为这个 id 发一次真实歌词请求。
bool looksLikeNeteaseTrackId(String id) => _neteaseTrackIdPattern.hasMatch(id.trim());

/// 播放页歌词状态（不可变）。
///
/// * [trackId]：本状态对应的曲目 id（已去空白）；未加载过为 null。
/// * [lines]：渲染用歌词行；[source] 为 [LyricSource.demo] 时是演示歌词。
/// * [source]：来源，决定页面底部「歌词来源：…」文案（见 `pages/player_page.dart`
///   的 `_lyricSourceLabel`）。对照原版 `PlayerLyrics.svelte` 的
///   `sourceLabel && (source !== 'netease' || manual)`：[LyricSource.netease]
///   不显示来源行，[LyricSource.demo] 显示「歌词来源：演示数据」，
///   [LyricSource.none]（无歌词）同样隐藏。
/// * [loading]：是否有一次真实请求在途。
/// * [loaded]：至少一轮加载已完成（成功、空歌词或失败回退都算）。
/// * [error]：失败摘要；成功或未尝试为 null。
class LyricState {
  const LyricState({
    this.trackId,
    this.lines = const <ZtLyricLine>[],
    this.source = LyricSource.none,
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final String? trackId;
  final List<ZtLyricLine> lines;
  final LyricSource source;
  final bool loading;
  final bool loaded;
  final String? error;

  LyricState copyWith({
    String? trackId,
    List<ZtLyricLine>? lines,
    LyricSource? source,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return LyricState(
      trackId: trackId ?? this.trackId,
      lines: lines ?? this.lines,
      source: source ?? this.source,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  String toString() => 'LyricState(trackId: $trackId, lines: ${lines.length}, '
      'source: $source, loading: $loading, loaded: $loaded, error: $error)';
}

class _CachedLyric {
  const _CachedLyric(this.lines, this.source);

  final List<ZtLyricLine> lines;
  final LyricSource source;
}

/// 播放页歌词控制器：按需拉取网易云歌词并解析，任何不满足条件的情况都回退演示歌词。
///
/// 判定顺序（见 [loadById]）：真核可用 **且** id 像真实网易云数字 id → 发请求；
/// 否则直接落到 [ztDemoLyricLines]，一次请求都不发。请求失败同样回退演示歌词并
/// 记录 [LyricState.error]，播放页因此永远有可渲染的行。
class LyricController extends Notifier<LyricState> {
  /// 结果缓存上限（按插入顺序淘汰最旧的曲目）。
  static const int cacheLimit = 16;

  bool _disposed = false;
  int _generation = 0;
  String? _inFlightId;
  final Map<String, _CachedLyric> _cache = <String, _CachedLyric>{};

  @override
  LyricState build() {
    ref.onDispose(() => _disposed = true);
    return const LyricState();
  }

  /// 加载 [track] 的歌词；演示曲目会直接回退演示歌词。
  Future<void> loadFor(ZtTrack track, {bool force = false}) =>
      loadById(track.id, force: force);

  /// 按曲目 id 加载歌词。
  ///
  /// 同一 id 已 [LyricState.loaded] 且非 [force] 时跳过；同 id 有请求在途时也跳过
  /// （防重入）；切换曲目会让上一请求的结果按 `_generation` 丢弃。
  Future<void> loadById(String rawId, {bool force = false}) async {
    if (_disposed) return;
    final String id = rawId.trim();
    if (id.isEmpty) {
      _publish(const LyricState());
      return;
    }
    if (!force && state.loaded && state.trackId == id) return;
    if (!force && _inFlightId == id) return;

    final bool useNetease =
        ref.read(lyricServiceAvailableProvider) && looksLikeNeteaseTrackId(id);
    if (!useNetease) {
      _discardInFlight();
      _publish(LyricState(
        trackId: id,
        lines: ztDemoLyricLines,
        source: LyricSource.demo,
        loaded: true,
      ));
      return;
    }

    final _CachedLyric? cached = _cache[id];
    if (cached != null && !force) {
      _discardInFlight();
      _publish(LyricState(
        trackId: id,
        lines: cached.lines,
        source: cached.source,
        loaded: true,
      ));
      return;
    }

    final int generation = ++_generation;
    _inFlightId = id;
    // 同一首曲目 force/retry 时保留已显示的行，只翻 loading，别闪成空白。
    _publish(state.trackId == id
        ? state.copyWith(loading: true, loaded: false, clearError: true)
        : LyricState(trackId: id, loading: true));

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<ZtLyric> result;
    try {
      result = await service.lyricWithTranslation(id);
    } catch (error) {
      result = ServiceResult<ZtLyric>.fail('歌词请求失败: $error');
    }
    if (_inFlightId == id) _inFlightId = null;
    if (_disposed || generation != _generation) return;

    final ZtLyric? payload = result.value;
    if (result.ok && payload != null && payload.hasLyric) {
      final List<ZtLyricLine> lines =
          parseLrc(payload.lrc!, translationRaw: payload.tlyric);
      final LyricSource source = lines.isEmpty ? LyricSource.none : LyricSource.netease;
      _remember(id, lines, source);
      _publish(LyricState(trackId: id, lines: lines, source: source, loaded: true));
      return;
    }
    if (result.ok) {
      // 接口正常但没有主歌词（纯音乐 / 只有译文 / 无时间轴的自由文本）。
      _remember(id, const <ZtLyricLine>[], LyricSource.none);
      _publish(LyricState(trackId: id, loaded: true));
      return;
    }

    _publish(LyricState(
      trackId: id,
      lines: ztDemoLyricLines,
      source: LyricSource.demo,
      loaded: true,
      error: result.error ?? '歌词加载失败',
    ));
  }

  /// 强制重新加载当前曲目（忽略 loaded 与缓存）。
  Future<void> retry() => loadById(state.trackId ?? '', force: true);

  /// 清空状态与缓存，并作废在途请求的结果（退出登录等场景）。
  void clear() {
    _generation++;
    _inFlightId = null;
    _cache.clear();
    if (_disposed) return;
    state = const LyricState();
  }

  void _discardInFlight() {
    _generation++;
    _inFlightId = null;
  }

  void _publish(LyricState next) {
    if (_disposed) return;
    state = next;
  }

  void _remember(String id, List<ZtLyricLine> lines, LyricSource source) {
    _cache.remove(id);
    _cache[id] = _CachedLyric(lines, source);
    while (_cache.length > cacheLimit) {
      _cache.remove(_cache.keys.first);
    }
  }
}

final lyricProvider = NotifierProvider<LyricController, LyricState>(LyricController.new);
