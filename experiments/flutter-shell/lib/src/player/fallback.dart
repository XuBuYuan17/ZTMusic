/// URL 遍历与重试控制，移植自 `src/lib/player/fallback.ts`。
///
/// 职责与 TS 版一致：只管「一串候选 URL 怎么一个个试完」，不碰播放引擎、队列和 UI。
/// 纯同步状态机，无事件总线 —— caller 靠 [FallbackMachine.next] 的返回值决定下一步，
/// 播放失败就再调一次 `next()` 即可（TS 注释里的 ponytail 约定原样保留）。
///
/// 与 TS 版的两处刻意收紧，其余语义 1:1：
/// - 候选列表在入口就去重、去空串，[FallbackMachine.next] 再跳过空白/已失败项，
///   避免把空 URL 交给播放器；
/// - 新增失败计数（对齐 `PLAYBACK.MAX_CONSECUTIVE_PLAY_FAILURES`）与耗尽回调，
///   供上层做「整列不可播就停止自动跳歌」的保护。

/// 一次 [FallbackMachine.next] 的结论，对齐 `FallbackNextResult` 的三种 status。
enum FallbackStatus { playing, waiting, exhausted }

/// [FallbackStatus.playing] 时 [FallbackNextResult.url] 有效，其余状态为空串。
class FallbackNextResult {
  const FallbackNextResult(this.status, [this.url = '']);

  final FallbackStatus status;
  final String url;

  bool get isPlaying => status == FallbackStatus.playing;
  bool get isWaiting => status == FallbackStatus.waiting;
  bool get isExhausted => status == FallbackStatus.exhausted;

  @override
  String toString() {
    if (status == FallbackStatus.playing) return 'FallbackNextResult(playing: $url)';
    return 'FallbackNextResult(${status.name})';
  }
}

/// [FallbackMachine.state] 的只读快照，对齐 `FallbackState`。
class FallbackState {
  const FallbackState({
    required this.index,
    required this.total,
    required this.fillPending,
    required this.failures,
    required this.attempts,
    required this.urls,
  });

  /// 当前正在播的候选下标，尚未下发任何 URL 时为 -1。
  final int index;

  /// 候选总数。
  final int total;

  /// 是否正在等后台填充更多 URL。
  final bool fillPending;

  /// 被判定失败的次数（[FallbackMachine.markFailed] 累计）。
  final int failures;

  /// 已经下发过几个候选。
  final int attempts;

  /// 候选列表副本。
  final List<String> urls;
}

/// `PLAYBACK.MAX_CONSECUTIVE_PLAY_FAILURES`。
const int defaultMaxConsecutiveFailures = 3;

/// URL 候选遍历状态机。
class FallbackMachine {
  FallbackMachine(
    Iterable<Object?>? urls, {
    this.maxConsecutiveFailures = defaultMaxConsecutiveFailures,
    this.onExhausted,
  })  : _urls = <String>[],
        _failed = <String>{} {
    _absorb(urls);
  }

  /// 连续失败多少首之后停止自动跳歌（防整列不可播时无限跳）。<=0 表示不设上限。
  final int maxConsecutiveFailures;

  /// 候选耗尽时的回调，只在一次遍历的耗尽瞬间触发一次。
  final void Function(FallbackState state)? onExhausted;

  final List<String> _urls;
  final Set<String> _failed;
  int _index = -1;
  int _attempts = 0;
  int _failures = 0;
  bool _fillPending = false;
  bool _exhaustedReported = false;

  void _absorb(Iterable<Object?>? source) {
    if (source == null) return;
    for (final Object? value in source) {
      if (value is! String) continue;
      if (value.trim().isEmpty) continue;
      if (_failed.contains(value)) continue;
      if (_urls.contains(value)) continue;
      _urls.add(value);
    }
  }

  /// 取下一个可试的候选；列表走完时若还在等填充则返回 waiting，否则 exhausted。
  FallbackNextResult next() {
    while (_index + 1 < _urls.length) {
      _index++;
      final String url = _urls[_index];
      // 无效或已被标记失败的候选直接跳过，不占一次尝试机会。
      if (url.trim().isEmpty || _failed.contains(url)) continue;
      _exhaustedReported = false;
      _attempts++;
      return FallbackNextResult(FallbackStatus.playing, url);
    }
    if (_fillPending) return const FallbackNextResult(FallbackStatus.waiting);
    if (!_exhaustedReported) {
      _exhaustedReported = true;
      onExhausted?.call(state);
    }
    return const FallbackNextResult(FallbackStatus.exhausted);
  }

  /// 替换整个候选列表（切歌或填充完成）：游标复位到第一个、清空失败记录。
  void updateUrls(Iterable<Object?>? urls) {
    _urls.clear();
    _absorb(urls);
    _index = -1;
    _attempts = 0;
    _failures = 0;
    _fillPending = false;
    _exhaustedReported = false;
    _failed.clear();
  }

  /// 增量合并后台填充出来的候选：忽略非字符串、空串、已失败项与重复项，
  /// 并且**不动游标** —— 已试过的候选不会被回退重放。
  void mergeUrls(Iterable<Object?>? urls) {
    final int before = _urls.length;
    _absorb(urls);
    if (_urls.length != before) _exhaustedReported = false;
  }

  /// 标记一个候选失败并从列表里摘掉，同时自动校正当前游标。
  void markFailed(String badUrl) {
    _failed.add(badUrl);
    _failures++;
    final int idx = _urls.indexOf(badUrl);
    if (idx < 0) return;
    _urls.removeAt(idx);
    if (idx <= _index) _index--;
    if (_index < -1) _index = -1;
  }

  /// TS 版同名方法的别名，调用侧写法保持一致。
  void removeUrl(String badUrl) => markFailed(badUrl);

  bool hasFailedUrl(String url) => _failed.contains(url);

  void setFillPending(bool pending) => _fillPending = pending;

  void cancelFill() => _fillPending = false;

  /// 失败次数已达上限：上层应该停止自动跳歌，把错误明确报给用户。
  bool get failureLimitReached =>
      maxConsecutiveFailures > 0 && _failures >= maxConsecutiveFailures;

  int get index => _index;
  int get attempts => _attempts;
  int get failures => _failures;
  bool get fillPending => _fillPending;
  int get length => _urls.length;
  bool get isEmpty => _urls.isEmpty;

  /// 当前正在播的候选；未下发时为 null。
  String? get currentUrl =>
      (_index >= 0 && _index < _urls.length) ? _urls[_index] : null;

  FallbackState get state => FallbackState(
        index: _index,
        total: _urls.length,
        fillPending: _fillPending,
        failures: _failures,
        attempts: _attempts,
        urls: List<String>.from(_urls),
      );

  /// 候选列表副本，改它不会影响状态机。
  List<String> getUrls() => List<String>.from(_urls);
}
