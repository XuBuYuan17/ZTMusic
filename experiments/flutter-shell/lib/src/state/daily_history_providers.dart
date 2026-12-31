import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'account_providers.dart';

/// 历史日推是否走真实接口：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [musicServiceProvider] 的判定保持一致；测试里可用 `overrideWithValue` 切换。
final dailyHistoryServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

/// 历史日推数据状态（不可变）。
///
/// * [dates]：`historyRecommendSongs` 返回的日期列表（`yyyy-MM-dd`，最新在前）；
///   为空时页面回退演示日期条。
/// * [selectedDate]：当前选中的日期；未选中为 null。
/// * [tracks]：`historyRecommendSongsDetail` 映射后的真实曲目；为空时页面回退演示曲目。
/// * [loadingDates] / [loadingTracks]：是否分别有一次日期列表 / 某日歌曲的请求在途。
/// * [loaded]：至少一轮日期列表加载已完成（无论成功失败）。
/// * [error]：失败摘要；成功或未开始为 null。
class DailyHistoryState {
  const DailyHistoryState({
    this.dates = const <String>[],
    this.selectedDate,
    this.tracks = const <ZtTrack>[],
    this.loadingDates = false,
    this.loadingTracks = false,
    this.loaded = false,
    this.error,
  });

  final List<String> dates;
  final String? selectedDate;
  final List<ZtTrack> tracks;
  final bool loadingDates;
  final bool loadingTracks;
  final bool loaded;
  final String? error;

  DailyHistoryState copyWith({
    List<String>? dates,
    String? selectedDate,
    List<ZtTrack>? tracks,
    bool? loadingDates,
    bool? loadingTracks,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return DailyHistoryState(
      dates: dates ?? this.dates,
      selectedDate: selectedDate ?? this.selectedDate,
      tracks: tracks ?? this.tracks,
      loadingDates: loadingDates ?? this.loadingDates,
      loadingTracks: loadingTracks ?? this.loadingTracks,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  String toString() => 'DailyHistoryState(dates: ${dates.length}, '
      'selectedDate: $selectedDate, tracks: ${tracks.length}, '
      'loadingDates: $loadingDates, loadingTracks: $loadingTracks, '
      'loaded: $loaded, error: $error)';
}

/// 历史日推控制器：先拉日期列表并默认选中最新一天，再按需切换日期拉当日歌曲。
///
/// 所有失败都只写 [DailyHistoryState.error] 不抛异常，页面据此回退演示数据，
/// 行为对齐原仓库 `src/lib/pages/pc/DailyHistory.svelte` 的 `load` / `loadDetail`。
class DailyHistoryController extends Notifier<DailyHistoryState> {
  bool _datesInFlight = false;
  bool _disposed = false;

  /// 当日歌曲请求的代际号：切换日期或清空时自增，作废在途请求的回写。
  int _generation = 0;

  /// 日期列表请求的代际号：只由 [clear] 自增，避免切日期打断刚回来的日期列表。
  int _datesGeneration = 0;

  @override
  DailyHistoryState build() {
    ref.onDispose(() => _disposed = true);
    return const DailyHistoryState();
  }

  /// 加载日期列表（`/history/recommend/songs`）。
  ///
  /// * 已有 [DailyHistoryState.loaded] 且非 [force] 时直接返回；日期列表请求在途时
  ///   重复调用也忽略（当日歌曲请求在途不影响本方法）；
  /// * 未登录时不发请求，置 loaded 并记录「登录后查看历史日推」；
  /// * 成功且日期非空时自动选中一个日期并加载当日歌曲：原选中日期仍在新列表里就
  ///   保留它（对齐原实现），否则取第一个（即最新一天）；
  /// * 失败或日期为空只记录 [DailyHistoryState.error]。
  Future<void> loadDates({bool force = false}) async {
    if (_datesInFlight) return;
    if (!force && state.loaded) return;
    _datesInFlight = true;
    final int generation = _datesGeneration;
    state = state.copyWith(loadingDates: true, clearError: true);

    final AccountState account = ref.read(accountProvider);
    if (!account.loggedIn) {
      _datesInFlight = false;
      if (_disposed || generation != _datesGeneration) return;
      state = const DailyHistoryState(
        loaded: true,
        error: '登录后查看历史日推',
      );
      return;
    }

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<List<String>> result;
    try {
      result = await service.historyRecommendDates();
    } catch (e) {
      result = ServiceResult<List<String>>.fail('请求失败: $e');
    }
    _datesInFlight = false;
    if (_disposed || generation != _datesGeneration) return;

    if (!result.ok) {
      state = state.copyWith(
        loadingDates: false,
        loaded: true,
        error: result.error ?? '历史日期加载失败',
      );
      return;
    }

    final List<String> dates = result.value ?? const <String>[];
    if (dates.isEmpty) {
      state = const DailyHistoryState(
        loaded: true,
        error: '暂无历史日推',
      );
      return;
    }

    final String? previous = state.selectedDate;
    state = state.copyWith(
      dates: dates,
      loadingDates: false,
      loaded: true,
      clearError: true,
    );
    final String target =
        (previous != null && dates.contains(previous)) ? previous : dates.first;
    await loadDetail(target);
  }

  /// 选中某一天并加载它的歌曲。
  ///
  /// 与当前选中日期相同且已有曲目（或该日请求正在途）时跳过，避免重复点击重复请求。
  Future<void> selectDate(String date) async {
    final String target = date.trim();
    if (target.isEmpty) return;
    if (target == state.selectedDate &&
        (state.loadingTracks || state.tracks.isNotEmpty)) {
      return;
    }
    await loadDetail(target, force: true);
  }

  /// 加载指定日期的歌曲（`/history/recommend/songs/detail`）。
  ///
  /// * 切换日期时立刻清空旧曲目（对齐原实现），同一天重试时保留到结果回来；
  /// * 结果回来后若期间又切过日期 / 调用过 [clear]（[_generation] 变化）则丢弃；
  /// * 失败保留当次已有曲目并记录 [DailyHistoryState.error]，不抛异常。
  Future<void> loadDetail(String date, {bool force = false}) async {
    final String target = date.trim();
    if (target.isEmpty) return;
    if (state.loadingTracks && state.selectedDate == target && !force) return;

    final int generation = ++_generation;
    final bool switching = state.selectedDate != target;
    state = state.copyWith(
      selectedDate: target,
      tracks: switching ? const <ZtTrack>[] : state.tracks,
      loadingTracks: true,
      clearError: true,
    );

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<List<ZtTrack>> result;
    try {
      result = await service.historyRecommendSongsDetail(date: target);
    } catch (e) {
      result = ServiceResult<List<ZtTrack>>.fail('请求失败: $e');
    }
    if (_disposed || generation != _generation) return;

    if (result.ok) {
      state = state.copyWith(
        tracks: result.value ?? const <ZtTrack>[],
        loadingTracks: false,
        clearError: true,
      );
    } else {
      state = state.copyWith(
        loadingTracks: false,
        error: result.error ?? '日推歌曲加载失败',
      );
    }
  }

  /// 重试：有日期列表时重拉当前选中日期，否则重新拉日期列表。
  Future<void> retry() {
    if (state.dates.isEmpty) return loadDates(force: true);
    final String? selected = state.selectedDate;
    if (selected == null || selected.isEmpty) return loadDates(force: true);
    return loadDetail(selected, force: true);
  }

  /// 清空数据并作废在途请求的结果。
  void clear() {
    _generation++;
    _datesGeneration++;
    _datesInFlight = false;
    if (_disposed) return;
    state = const DailyHistoryState();
  }
}

final dailyHistoryProvider =
    NotifierProvider<DailyHistoryController, DailyHistoryState>(
        DailyHistoryController.new);
