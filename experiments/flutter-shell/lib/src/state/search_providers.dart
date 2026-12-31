import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'account_providers.dart';

/// 真实热榜服务是否可用：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [searchServiceAvailableProvider] 的判定一致，但独立可 override，
/// 便于测试只放开搜索或只放发热榜。
final searchHotServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

/// 搜索热榜状态（不可变）。
///
/// * [items]：已加载的热榜条目（控制器侧已截到 10 条）；未加载/失败为空。
/// * [loading]：是否有一次真实请求在途。
/// * [loaded]：至少一轮加载已完成（成功或失败都算，不再自动重试）。
/// * [error]：失败摘要；成功或未尝试为 null。
class SearchHotState {
  const SearchHotState({
    this.items = const <ZtHotSearch>[],
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final List<ZtHotSearch> items;
  final bool loading;
  final bool loaded;
  final String? error;

  SearchHotState copyWith({
    List<ZtHotSearch>? items,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return SearchHotState(
      items: items ?? this.items,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  String toString() => 'SearchHotState(items: ${items.length}, '
      'loading: $loading, loaded: $loaded, error: $error)';
}

/// 搜索热榜控制器：核可用时拉一次网易云 `/search/hot`，失败只记录不抛。
///
/// [load] 在 `loaded` 或有请求在途时跳过（防重入）；[retry] 强制再来一轮。
/// 核不可用时 [load] 直接返回，状态保持初始空值，页面据此渲染演示热榜。
class SearchHotController extends Notifier<SearchHotState> {
  /// 展示上限，与原版「1~10」两列一致。
  static const int itemLimit = 10;

  bool _disposed = false;
  int _generation = 0;
  bool _inFlight = false;

  @override
  SearchHotState build() {
    _disposed = false;
    _generation = 0;
    _inFlight = false;
    ref.onDispose(() => _disposed = true);
    return const SearchHotState();
  }

  Future<void> load({bool force = false}) async {
    if (_disposed) return;
    if (!force && (_inFlight || state.loaded)) return;
    if (!ref.read(searchHotServiceAvailableProvider)) return;

    final int generation = ++_generation;
    _inFlight = true;
    _publish(state.copyWith(loading: true, loaded: false, clearError: true));

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<List<ZtHotSearch>> result;
    try {
      result = await service.searchHot();
    } catch (error) {
      result = ServiceResult<List<ZtHotSearch>>.fail('热榜请求失败: $error');
    }
    if (generation == _generation) _inFlight = false;
    if (_disposed || generation != _generation) return;

    final List<ZtHotSearch>? value = result.value;
    if (result.ok && value != null && value.isNotEmpty) {
      _publish(SearchHotState(
        items: value.take(itemLimit).toList(growable: false),
        loaded: true,
      ));
      return;
    }
    _publish(SearchHotState(
      loaded: true,
      error: result.error ?? '热榜加载失败',
    ));
  }

  /// 强制重新加载（忽略 loaded / error）。
  Future<void> retry() => load(force: true);

  void _publish(SearchHotState next) {
    if (_disposed) return;
    state = next;
  }
}

final searchHotProvider =
    NotifierProvider<SearchHotController, SearchHotState>(
        SearchHotController.new);

/// 无核 / 核不可用时的演示搜索历史（对照原版 localStorage 首屏内容）。
const List<String> ztSearchHistoryDemo = <String>[
  '夜航',
  '风的形状',
  '霓虹海',
  'Kira',
  '雨停以后',
];

/// 搜索历史持久层抽象。实现方约定 [read] / [write] 不抛异常；
/// 控制器侧仍有一层 try/catch 兜底第三方实现。
abstract class SearchHistoryStore {
  /// 是否真实持久层。false（内存实现）时 [SearchHistoryController]
  /// 用 [ztSearchHistoryDemo] 作初始值，保持无核环境的现有行为。
  bool get persistent;

  Future<List<String>> read();

  Future<void> write(List<String> items);
}

/// 内存实现：测试环境默认走这条链路。
class MemorySearchHistoryStore implements SearchHistoryStore {
  MemorySearchHistoryStore([List<String>? initial])
      : _items = List<String>.of(initial ?? const <String>[]);

  List<String> _items;

  /// 最近一次 [write] 收到的副本，便于测试断言写回内容。
  List<String> get lastWritten => List<String>.of(_items);

  @override
  bool get persistent => false;

  @override
  Future<List<String>> read() async => List<String>.of(_items);

  @override
  Future<void> write(List<String> items) async {
    _items = List<String>.of(items);
  }
}

/// Rust 核偏好库实现：键 `search.history`，值是 JSON 字符串数组。
///
/// `dbPrefsGet` 返回 `{"ok": bool, "value": string|null, "error"?: string}`
/// （与 `netease.cookie` 的用法一致）；任何异常吞掉、按空历史处理，
/// 对照原版「存不下就只在内存里生效」。
class PrefsSearchHistoryStore implements SearchHistoryStore {
  PrefsSearchHistoryStore(this._core);

  static const String prefsKey = 'search.history';

  final ZtCore _core;

  @override
  bool get persistent => true;

  @override
  Future<List<String>> read() async {
    try {
      final Map<String, dynamic> raw = _core.dbPrefsGet(prefsKey);
      if (raw['ok'] != true) return const <String>[];
      final Object? value = raw['value'];
      if (value is! String || value.trim().isEmpty) return const <String>[];
      final Object? decoded = jsonDecode(value);
      if (decoded is! List<Object?>) return const <String>[];
      final List<String> items = <String>[];
      for (final Object? entry in decoded) {
        if (entry is! String) continue;
        final String term = entry.trim();
        if (term.isEmpty || items.contains(term)) continue;
        items.add(term);
      }
      return items;
    } catch (_) {
      return const <String>[];
    }
  }

  @override
  Future<void> write(List<String> items) async {
    try {
      _core.dbPrefsSet(prefsKey, jsonEncode(items));
    } catch (_) {
      // 写库失败只影响下次启动的恢复，本次会话的内存历史仍有效。
    }
  }
}

/// 默认持久层：核带 DB 能力时走偏好库，否则内存（测试环境走后者）。
final searchHistoryStoreProvider = Provider<SearchHistoryStore>((ref) {
  final ZtCore? core = ZtCore.maybe;
  if (core != null && core.supportsDb) return PrefsSearchHistoryStore(core);
  return MemorySearchHistoryStore();
});

/// 搜索历史控制器：内存态为准，每次变更同步写回 [SearchHistoryStore]。
///
/// * 内存 store：初始就是演示历史（首帧可见，无异步间隙）。
/// * 持久 store：初始为空，由页面 post-frame 调 [load] 读库一次；
///   读回来后若用户已改过历史则以用户改动为准（[_mutated] 守卫）。
class SearchHistoryController extends Notifier<List<String>> {
  /// 历史上限，与原版起始页展示量一致（原 localStorage 版为 8，
  /// 组件版此前为 10，这里保持 10 不回退）。
  static const int limit = 10;

  bool _disposed = false;
  bool _loadStarted = false;
  bool _mutated = false;

  @override
  List<String> build() {
    _disposed = false;
    _loadStarted = false;
    _mutated = false;
    ref.onDispose(() => _disposed = true);
    final SearchHistoryStore store = ref.read(searchHistoryStoreProvider);
    return store.persistent ? const <String>[] : ztSearchHistoryDemo;
  }

  /// 从持久层读一次历史（幂等；内存 store 直接跳过）。
  Future<void> load() async {
    if (_loadStarted) return;
    _loadStarted = true;
    final SearchHistoryStore store = ref.read(searchHistoryStoreProvider);
    if (!store.persistent) return;
    List<String> items;
    try {
      items = await store.read();
    } catch (_) {
      return;
    }
    if (_disposed || _mutated) return;
    state = _normalize(items);
  }

  /// 记入一次搜索词：去重前移、截断到 [limit]，并写回 store。
  void add(String term) {
    final String value = term.trim();
    if (value.isEmpty) return;
    if (state.isNotEmpty && state.first == value) return;
    _mutated = true;
    state = _normalize(<String>[value, ...state]);
    _persist();
  }

  /// 删除单条历史并写回 store。
  void remove(String term) {
    if (!state.any((String item) => item == term)) return;
    _mutated = true;
    state =
        state.where((String item) => item != term).toList(growable: false);
    _persist();
  }

  /// 清空历史并写回 store（对应原版「清空」按钮）。
  void clear() {
    if (state.isEmpty) return;
    _mutated = true;
    state = const <String>[];
    _persist();
  }

  List<String> _normalize(List<String> raw) {
    final List<String> items = <String>[];
    for (final String term in raw.map((String item) => item.trim())) {
      if (term.isEmpty || items.contains(term)) continue;
      items.add(term);
      if (items.length >= limit) break;
    }
    return List<String>.unmodifiable(items);
  }

  void _persist() {
    final SearchHistoryStore store = ref.read(searchHistoryStoreProvider);
    store.write(List<String>.of(state));
  }
}

final searchHistoryProvider =
    NotifierProvider<SearchHistoryController, List<String>>(
        SearchHistoryController.new);
