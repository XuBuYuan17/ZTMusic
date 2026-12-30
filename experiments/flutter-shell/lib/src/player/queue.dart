/// 播放队列，移植自 `src/lib/player/queue.ts`。
///
/// 覆盖 TS 版的三块纯逻辑：紧凑曲目模型（`compactTrack` / `compactQueue`）、
/// 队列增删改（`replaceQueueState` / `appendQueueState` / `moveQueueItemState` /
/// `removeQueueItemState` / `resolveQueueSelection`）与播放模式下的索引推进
/// （`getNextIndex` / `commitNextIndex` / `getPrevIndex` / `commitPrevIndex`）。
///
/// TS 版为了 Svelte 的不可变更新返回新对象，这里改成 `QueueController` 原地维护
/// 同一份状态（`shuffleState` 始终是同一个实例，peek/commit 靠它记忆游标）。
/// 随机源可注入，测试用固定种子即可复现「不立刻重复同一首」等结论。

import 'dart:math' as math;

/// 队列最大长度，对齐 `LIMITS.MAX_QUEUE`。
const int maxQueueLength = 500;

/// 播放模式，对齐 `PlayMode`：列表循环 / 随机 / 单曲循环。
enum PlayMode { list, shuffle, repeat }

final RegExp _httpPrefix = RegExp(r'^https?://', caseSensitive: false);
final RegExp _neteaseCoverHost =
    RegExp(r'^p\d+\.music\.126\.net$', caseSensitive: false);
final RegExp _bilibiliId = RegExp(r'^BV[0-9A-Za-z]{10}$');

Map<Object?, Object?>? _record(Object? value) =>
    value is Map<Object?, Object?> ? value : null;

/// 宽松取列表：`List` 与任意 `Iterable` 都接，其余（含 Map/字符串）判为无列表。
List<Object?>? _list(Object? value) {
  if (value is List<Object?>) return value;
  if (value is Iterable<Object?>) return value.toList();
  return null;
}

String _stringOf(Object? value) => value is String ? value : '';

int _intOf(Object? value) => value is num ? value.toInt() : 0;

/// 宽松 id：字符串或数字都转成字符串，其余视为无 id。
String? _idOf(Object? value) {
  if (value is String) return value.isEmpty ? null : value;
  if (value is num) return '$value';
  return null;
}

String _firstNonEmpty(Iterable<Object?> values) {
  for (final Object? value in values) {
    if (value is String && value.isNotEmpty) return value;
  }
  return '';
}

int _clampInt(int value, int low, int high) {
  if (value < low) return low;
  return value > high ? high : value;
}

List<Object?> _slice(List<Object?> source, int start, int end) {
  final int from = _clampInt(start, 0, source.length);
  final int to = _clampInt(end, from, source.length);
  return source.sublist(from, to);
}

/// 图片地址规范化，对齐 `utils/image.ts` 的 `normalizeImageUrl` 中影响队列的三条：
/// 只放行 http/https（挡住 data:/javascript: 注入）、网易云图片域升 https、
/// `pN.music.126.net` 归一到 `p1`。裁剪掉图片处理参数属于 UI 层，不在这里做。
String _normalizeImageUrl(Object? value) {
  if (value is! String) return '';
  final String trimmed = value.trim();
  if (trimmed.isEmpty) return '';
  if (!_httpPrefix.hasMatch(trimmed)) return '';
  Uri? uri;
  try {
    uri = Uri.parse(trimmed);
  } on FormatException {
    return '';
  }
  final String host = uri.host.toLowerCase();
  final bool isNeteaseImage =
      host == 'music.126.net' || host.endsWith('.music.126.net');
  if (!isNeteaseImage) return uri.toString();
  final String normalizedHost =
      _neteaseCoverHost.hasMatch(host) ? 'p1.music.126.net' : host;
  if (uri.scheme == 'http') return uri.replace(scheme: 'https', host: normalizedHost).toString();
  if (normalizedHost != host) return uri.replace(host: normalizedHost).toString();
  return uri.toString();
}

/// 紧凑艺人，对齐 `CompactArtist`。
class QueueArtist {
  const QueueArtist({required this.id, required this.name});

  final String id;
  final String name;

  Map<String, dynamic> toMap() =>
      <String, dynamic>{'id': id, 'name': name};

  /// 只有带数字/字符串 id 的艺人才进队列（TS 版同规则丢弃脏数据）。
  static QueueArtist? compact(Object? value) {
    final Map<Object?, Object?>? raw = _record(value);
    if (raw == null) return null;
    final String? id = _idOf(raw['id']);
    if (id == null) return null;
    return QueueArtist(id: id, name: _stringOf(raw['name']));
  }
}

/// 紧凑专辑，对齐 `CompactAlbum`。
class QueueAlbum {
  const QueueAlbum({this.id, required this.name, required this.picUrl});

  final String? id;
  final String name;
  final String picUrl;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'name': name,
        'picUrl': picUrl,
      };
}

/// 写入持久层用的精简曲目，对齐 `CompactTrack`：保留播放器读取所需的
/// id/ar/al/dt/picUrl，本地与 WebDAV 来源额外保留定位字段，否则重启后会误走远程解析。
class QueueTrack {
  const QueueTrack({
    required this.id,
    required this.name,
    required this.artists,
    required this.album,
    required this.durationMs,
    required this.picUrl,
    this.source,
    this.localId,
    this.webdavId,
    this.remoteUrl = '',
    this.webdavBaseUrl = '',
    this.webdavUsername = '',
    this.fileName = '',
    this.relativePath = '',
    this.mime = '',
    this.fileSize = 0,
  });

  final String id;
  final String name;
  final List<QueueArtist> artists;
  final QueueAlbum album;

  /// 时长（毫秒），对齐 `dt`。
  final int durationMs;
  final String picUrl;

  /// `online`（null 视作在线）/ `local` / `webdav` / `bilibili`。
  final String? source;
  final String? localId;
  final String? webdavId;
  final String remoteUrl;
  final String webdavBaseUrl;
  final String webdavUsername;
  final String fileName;
  final String relativePath;
  final String mime;
  final int fileSize;

  /// 歌手名拼接，仅用于展示与日志（TS 版在组件里做同样的事）。
  String get artistText => artists.map((QueueArtist a) => a.name)
      .where((String name) => name.isNotEmpty)
      .join(' / ');

  /// 身份键，对齐 `track-identity.ts`：空 id / '0' 视为无身份，来源不同即不同曲。
  String? get identity {
    if (id.isEmpty || id == '0') return null;
    final String provider = source ?? 'online';
    return '$provider|$id';
  }

  bool sameAs(QueueTrack? other) {
    final String? key = identity;
    return key != null && key == other?.identity;
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'id': id,
        'name': name,
        'ar': artists.map((QueueArtist a) => a.toMap()).toList(),
        'al': album.toMap(),
        'dt': durationMs,
        'picUrl': picUrl,
        'source': source,
        'localId': localId,
        'webdavId': webdavId,
        'remoteUrl': remoteUrl,
        'webdavBaseUrl': webdavBaseUrl,
        'webdavUsername': webdavUsername,
        'fileName': fileName,
        'relativePath': relativePath,
        'mime': mime,
        'fileSize': fileSize,
      };

  /// 宽松入参压缩：字段全部可选、类型不对就退回默认值；已经是 [QueueTrack] 时原样返回。
  static QueueTrack? compact(Object? input) {
    if (input == null) return null;
    if (input is QueueTrack) return input;
    final Map<Object?, Object?>? raw = _record(input);
    if (raw == null) return null;

    final Map<Object?, Object?>? albumMap =
        _record(raw['al']) ?? _record(raw['album']);
    final String picUrl = _normalizeImageUrl(_firstNonEmpty(<Object?>[
      albumMap?['picUrl'],
      albumMap?['blurPicUrl'],
      raw['coverImgUrl'],
      raw['picUrl'],
    ]));
    final List<Object?>? rawArtists = _list(raw['ar']) ?? _list(raw['artists']);
    final List<QueueArtist> artists = <QueueArtist>[];
    if (rawArtists != null) {
      for (final Object? item in rawArtists) {
        final QueueArtist? artist = QueueArtist.compact(item);
        if (artist != null) artists.add(artist);
      }
    }

    final Object? rawDuration = raw['dt'];
    final Object? rawDurationAlias = raw['duration'];
    final int durationMs = rawDuration is num
        ? rawDuration.toInt()
        : (rawDurationAlias is num ? rawDurationAlias.toInt() : 0);
    final String sourceText = _stringOf(raw['source']);
    final String id = _idOf(raw['id']) ?? '';
    final QueueTrack track = QueueTrack(
      id: id,
      name: _stringOf(raw['name']),
      artists: artists,
      album: QueueAlbum(
        id: _idOf(albumMap?['id']),
        name: _stringOf(albumMap?['name']),
        picUrl: picUrl,
      ),
      durationMs: durationMs,
      picUrl: picUrl,
    );

    // 与 TS 一致：bilibili 只在 id 形如 BV 号时才承认来源，避免脏 source 污染队列。
    if (sourceText == 'bilibili' && _bilibiliId.hasMatch(id)) {
      return QueueTrack(
        id: id,
        name: track.name,
        artists: track.artists,
        album: track.album,
        durationMs: track.durationMs,
        picUrl: track.picUrl,
        source: 'bilibili',
      );
    }
    if (sourceText != 'local' && sourceText != 'webdav') return track;

    final String? localId = _idOf(raw['localId']) ?? (id.isEmpty ? null : id);
    final String? webdavId = _idOf(raw['webdavId']) ?? (id.isEmpty ? null : id);
    return QueueTrack(
      id: id,
      name: track.name,
      artists: track.artists,
      album: track.album,
      durationMs: track.durationMs,
      picUrl: track.picUrl,
      source: sourceText,
      localId: localId,
      webdavId: webdavId,
      remoteUrl: _stringOf(raw['remoteUrl']),
      webdavBaseUrl: _stringOf(raw['webdavBaseUrl']),
      webdavUsername: _stringOf(raw['webdavUsername']),
      fileName: _stringOf(raw['fileName']),
      relativePath: _stringOf(raw['relativePath']),
      mime: _stringOf(raw['mime']),
      fileSize: _intOf(raw['fileSize']),
    );
  }
}

/// 压缩任意来源的曲目列表，并按 [maxQueueLength] 截断（先截断再压缩，同 TS）。
List<QueueTrack> compactQueue(Object? tracks, {int limit = maxQueueLength}) {
  final List<Object?>? source = _list(tracks);
  if (source == null) return <QueueTrack>[];
  final int cap = limit < 0 ? 0 : limit;
  final List<QueueTrack> result = <QueueTrack>[];
  for (final Object? item in _slice(source, 0, cap)) {
    final QueueTrack? track = QueueTrack.compact(item);
    if (track != null) result.add(track);
  }
  return result;
}

/// 随机播放的排列与游标，对齐 `ShuffleState`。
///
/// `order` 是本轮洗牌的队列下标序列，`position` 指向**已经播过**的那一首，
/// 因此 peek 读 `order[position + 1]`、未开播时为 -1。
class ShuffleState {
  ShuffleState({List<int>? order, this.position = -1})
      : order = order ?? <int>[];

  final List<int> order;
  int position;

  bool get isEmpty => order.isEmpty;
  int get length => order.length;

  void reset() {
    order.clear();
    position = -1;
  }

  void adopt(ShuffleState other) {
    order
      ..clear()
      ..addAll(other.order);
    position = other.position;
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
        'order': List<int>.from(order),
        'position': position,
      };

  /// 从持久化数据恢复洗牌进度；队列变化或脏数据一律安全退回未洗牌状态。
  static ShuffleState restore(Object? value, int queueLength,
      {int currentIndex = -1}) {
    final ShuffleState empty = ShuffleState();
    final Map<Object?, Object?>? raw = _record(value);
    final List<Object?>? rawOrder = raw == null ? null : _list(raw['order']);
    if (raw == null || rawOrder == null) return empty;
    final Object? rawPosition = raw['position'];
    if (rawPosition is! int) return empty;
    final int position = rawPosition;
    if (rawOrder.length != queueLength) return empty;
    final Set<int> seen = <int>{};
    final List<int> order = <int>[];
    for (final Object? item in rawOrder) {
      if (item is! int) return empty;
      if (item < 0 || item >= queueLength) return empty;
      if (!seen.add(item)) return empty;
      order.add(item);
    }
    if (seen.length != queueLength) return empty;
    if (position < -1 || position >= queueLength) return empty;
    if (position != -1 && order[position] != currentIndex) return empty;
    return ShuffleState(order: order, position: position);
  }
}

/// 计算下一首下标（幂等查询，不推进洗牌游标），对齐 `getNextIndex`。
///
/// shuffle 下重复调用返回同一首，预取只需 peek；真正切歌必须紧接着调
/// [commitNextIndex] 推进游标，否则会一直停在同一首。
int nextQueueIndex({
  required int currentIndex,
  required int queueLength,
  required PlayMode mode,
  ShuffleState? shuffleState,
  math.Random? random,
}) {
  if (queueLength == 0) return -1;
  if (mode == PlayMode.repeat) return currentIndex;
  if (mode == PlayMode.shuffle) {
    return _peekShuffleIndex(
        queueLength, currentIndex, shuffleState, random ?? math.Random());
  }
  return (currentIndex + 1) % queueLength;
}

/// 确认切歌，推进随机游标。只由真正的切歌路径调用（预取不要调）。
void commitNextIndex({required PlayMode mode, ShuffleState? shuffleState}) {
  if (mode != PlayMode.shuffle || shuffleState == null) return;
  if (shuffleState.order.isEmpty) return;
  if (shuffleState.position < shuffleState.order.length - 1) {
    shuffleState.position++;
  }
}

/// 计算上一首下标（随机模式按已播过的顺序回退），对齐 `getPrevIndex`。
int prevQueueIndex({
  required int currentIndex,
  required int queueLength,
  PlayMode mode = PlayMode.list,
  ShuffleState? shuffleState,
}) {
  if (queueLength == 0) return -1;
  if (mode == PlayMode.shuffle) {
    if (shuffleState == null) return currentIndex;
    final int position = shuffleState.position;
    if (position <= 0 || position >= shuffleState.order.length) {
      return currentIndex;
    }
    if (shuffleState.order[position] != currentIndex) return currentIndex;
    return shuffleState.order[position - 1];
  }
  return currentIndex <= 0 ? queueLength - 1 : currentIndex - 1;
}

/// 确认随机模式回到上一首后，同步回退历史游标。
void commitPrevIndex({required PlayMode mode, ShuffleState? shuffleState}) {
  if (mode != PlayMode.shuffle || shuffleState == null) return;
  if (shuffleState.position <= 0) return;
  shuffleState.position--;
}

int _peekShuffleIndex(
    int queueLength, int currentIndex, ShuffleState? state, math.Random random) {
  if (queueLength <= 1) return 0;
  if (state == null) return random.nextInt(queueLength);
  // 排列缺失 / 队列长度变了 / 已走完一轮 → 重新洗牌。
  // 这是唯一会写 order 的分支，且结果被记住，所以 peek 仍然幂等。
  if (state.order.length != queueLength || state.position >= queueLength - 1) {
    _reshuffle(queueLength, currentIndex, state, random);
  }
  final int next = state.position + 1;
  if (next < 0 || next >= state.order.length) return random.nextInt(queueLength);
  return state.order[next];
}

void _reshuffle(
    int queueLength, int currentIndex, ShuffleState state, math.Random random) {
  final List<int> arr = List<int>.generate(queueLength, (int i) => i);
  for (int i = arr.length - 1; i > 0; i--) {
    final int j = random.nextInt(i + 1);
    final int swap = arr[i];
    arr[i] = arr[j];
    arr[j] = swap;
  }
  // 新一轮的第一首不要撞上正在播的这首。
  if (arr[0] == currentIndex && queueLength > 1) {
    final int swapIdx = 1 + random.nextInt(queueLength - 1);
    final int swap = arr[0];
    arr[0] = arr[swapIdx];
    arr[swapIdx] = swap;
  }
  state.order
    ..clear()
    ..addAll(arr);
  state.position = -1;
}

/// 队列状态持有者。索引推进遵守 TS 版的 peek / commit 两段式：
/// [peekNext] 可以反复调（预取用），只有 [advanceNext] 或显式 [commitNext] 才移动游标。
class QueueController {
  QueueController({
    Iterable<Object?>? tracks,
    int startIndex = 0,
    this.mode = PlayMode.list,
    math.Random? random,
  })  : _random = random ?? math.Random(),
        shuffleState = ShuffleState() {
    replace(tracks, startIndex: startIndex);
  }

  /// 当前播放模式。改模式不清空随机历史（与 TS 一致）。
  PlayMode mode;

  /// 随机排列与游标，实例恒定，peek/commit 原地更新。
  final ShuffleState shuffleState;

  final List<QueueTrack> _tracks = <QueueTrack>[];
  final math.Random _random;
  int _index = -1;

  List<QueueTrack> get tracks => List<QueueTrack>.unmodifiable(_tracks);
  int get length => _tracks.length;
  bool get isEmpty => _tracks.isEmpty;
  bool get isNotEmpty => _tracks.isNotEmpty;
  int get index => _index;
  QueueTrack? get current =>
      (_index >= 0 && _index < _tracks.length) ? _tracks[_index] : null;

  QueueTrack? trackAt(int at) =>
      (at >= 0 && at < _tracks.length) ? _tracks[at] : null;

  /// 用 [source] 替换整个队列，保留选中曲目所在窗口，对齐 `replaceQueueState`。
  ///
  /// 超过 [maxQueueLength] 时以选中项为中心开窗（两端再按需收缩），
  /// 保证「点第 501 首就播第 501 首」，而不是把它挤出去。
  void replace(Object? source, {int startIndex = 0}) {
    final List<Object?> list = _list(source) ?? const <Object?>[];
    final int selected =
        _clampInt(startIndex, 0, math.max(0, list.length - 1));
    final int offset = math.max(
      0,
      math.min(selected - maxQueueLength ~/ 2, list.length - maxQueueLength),
    );
    final List<QueueTrack> queue = compactQueue(
        _slice(list, offset, math.min(offset + maxQueueLength, list.length)));
    final int preceding = compactQueue(_slice(list, offset, selected)).length;
    _tracks
      ..clear()
      ..addAll(queue);
    _index = queue.isEmpty ? -1 : math.min(preceding, queue.length - 1);
    shuffleState.reset();
  }

  /// 追加曲目，返回实际入队数量；随机模式下把新歌随机插进未播区段。
  int append(Object? source) {
    final List<QueueTrack> incoming = compactQueue(source);
    if (incoming.isEmpty) return 0;
    final int before = _tracks.length;
    final List<QueueTrack> merged = compactQueue(
        <Object?>[..._tracks, ...incoming]);
    // 先按旧长度校验洗牌状态（同 TS），脏数据会退回未洗牌。
    final ShuffleState restored = ShuffleState.restore(
        shuffleState.toMap(), before,
        currentIndex: _index);
    final List<int> order = restored.order;
    if (order.isNotEmpty) {
      final int begin = restored.position + 1;
      for (int index = before; index < merged.length; index++) {
        final int span = order.length - begin + 1;
        if (span < 1) continue;
        final int at = math.min(begin + _random.nextInt(span), order.length);
        order.insert(at, index);
      }
    }
    _tracks
      ..clear()
      ..addAll(merged);
    if (_tracks.isEmpty) {
      _index = -1;
    } else {
      _index = math.max(0, math.min(_index, _tracks.length - 1));
    }
    shuffleState.adopt(restored);
    final int added = merged.length - before;
    return added > 0 ? added : 0;
  }

  /// 在 [at] 处插入一首歌（越界按首尾裁剪），并保持当前曲目不变。
  /// 位置变化会让既有随机顺序失效（同 `moveQueueItemState`）。
  /// 单条插入必须指向有 id 的真实曲目，空 id 直接拒绝（批量入口沿用 TS 的宽松行为）。
  bool insertAt(int at, Object? source) {
    final QueueTrack? track = QueueTrack.compact(source);
    if (track == null || track.id.isEmpty) return false;
    if (_tracks.isEmpty) {
      _tracks.add(track);
      _index = 0;
      shuffleState.reset();
      return true;
    }
    final int position = _clampInt(at, 0, _tracks.length);
    _tracks.insert(position, track);
    if (position <= _index) _index++;
    shuffleState.reset();
    return true;
  }

  /// 「下一首播放」：插到当前曲目之后。
  bool insertNext(Object? source) => insertAt(_index + 1, source);

  /// 删除 [index] 处的曲目，返回是否真的删了。
  /// 删当前曲会顶上同位置的下一首，删末项则退到前一首（对齐 `removeQueueItemState`）。
  bool removeAt(int index) {
    if (index < 0 || index >= _tracks.length) return false;
    _tracks.removeAt(index);
    final bool wasCurrent = index == _index;
    if (_tracks.isEmpty) {
      _index = -1;
    } else if (wasCurrent) {
      _index = math.min(index, _tracks.length - 1);
    } else if (index < _index) {
      _index--;
    }
    shuffleState.reset();
    return true;
  }

  /// 按下标移动曲目，当前曲目跟着自己走（对齐 `moveQueueItemState`）。
  bool moveItem(int from, int to) {
    if (from == to) return false;
    if (from < 0 || from >= _tracks.length) return false;
    if (to < 0 || to >= _tracks.length) return false;
    final QueueTrack moved = _tracks.removeAt(from);
    _tracks.insert(to, moved);
    if (from == _index) {
      _index = to;
    } else if (from < _index && to >= _index) {
      _index--;
    } else if (from > _index && to <= _index) {
      _index++;
    }
    shuffleState.reset();
    return true;
  }

  /// 直接点播：让「点的歌 / 队列下标 / 随机游标」保持同一份事实，
  /// 对齐 `resolveQueueSelection`。下标对不上就退化成单曲队列，
  /// 随机游标不在该曲上则清掉历史但保留队列。
  void selectTrack(Object? source, int index) {
    final QueueTrack? requested = QueueTrack.compact(source);
    if (requested == null) return;
    final bool aligned =
        index >= 0 && index < _tracks.length && _tracks[index].sameAs(requested);
    if (!aligned) {
      replace(<Object?>[requested], startIndex: 0);
      return;
    }
    if (mode == PlayMode.shuffle && shuffleState.order.isNotEmpty) {
      final int position = shuffleState.position;
      final bool cursorOnTrack = position >= 0 &&
          position < shuffleState.order.length &&
          shuffleState.order[position] == index;
      if (!cursorOnTrack) {
        shuffleState.reset();
        _index = index;
        return;
      }
    }
    _index = index;
  }

  /// 预取用的下一首查询，不移动任何游标。
  int peekNext() => nextQueueIndex(
        currentIndex: _index,
        queueLength: _tracks.length,
        mode: mode,
        shuffleState: shuffleState,
        random: _random,
      );

  /// 预取用的上一首查询，不移动任何游标。
  int peekPrev() => prevQueueIndex(
        currentIndex: _index,
        queueLength: _tracks.length,
        mode: mode,
        shuffleState: shuffleState,
      );

  void commitNext() =>
      commitNextIndex(mode: mode, shuffleState: shuffleState);

  void commitPrev() => commitPrevIndex(mode: mode, shuffleState: shuffleState);

  /// 切到下一首并返回新下标；空队列返回 -1 且不改状态。
  int advanceNext() {
    final int next = peekNext();
    if (next < 0) return -1;
    commitNext();
    _index = next;
    return next;
  }

  /// 切到上一首并返回新下标；空队列返回 -1 且不改状态。
  int advancePrev() {
    final int prev = peekPrev();
    if (prev < 0) return -1;
    commitPrev();
    _index = prev;
    return prev;
  }
}
