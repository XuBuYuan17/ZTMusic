import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'account_providers.dart';

/// 最近播放是否走真实接口：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [musicServiceProvider] 的判定保持一致；测试里可用 `overrideWithValue` 切换。
final recentServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

/// 最近播放数据状态（不可变）。
///
/// * [tracks]：`recentPlayedSongs` 映射后的真实曲目；为空时页面回退演示数据。
/// * [loading]：是否有一次加载在途。
/// * [loaded]：至少一轮加载尝试已完成（无论成功失败）。
/// * [error]：失败摘要；成功或未开始为 null。
class RecentPlayedState {
  const RecentPlayedState({
    this.tracks = const <ZtTrack>[],
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final List<ZtTrack> tracks;
  final bool loading;
  final bool loaded;
  final String? error;

  RecentPlayedState copyWith({
    List<ZtTrack>? tracks,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return RecentPlayedState(
      tracks: tracks ?? this.tracks,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  String toString() => 'RecentPlayedState(tracks: ${tracks.length}, loading: $loading, '
      'loaded: $loaded, error: $error)';
}

class RecentPlayedController extends Notifier<RecentPlayedState> {
  bool _inFlight = false;
  bool _disposed = false;
  int _generation = 0;

  @override
  RecentPlayedState build() {
    ref.onDispose(() => _disposed = true);
    return const RecentPlayedState();
  }

  /// 加载最近播放（`/record/recent/song`）。
  ///
  /// 已有 [RecentPlayedState.loaded] 且非 [force] 时直接返回；在途时重复调用也忽略。
  /// 未登录时置 loaded 并记录提示，不发请求。失败只记录
  /// [RecentPlayedState.error] 不抛异常，保留上一次的曲目（首次失败为空，由页面回退演示）。
  Future<void> load({bool force = false}) async {
    if (_inFlight) return;
    if (!force && state.loaded) return;
    _inFlight = true;
    final int generation = _generation;
    state = state.copyWith(loading: true, clearError: true);

    final AccountState account = ref.read(accountProvider);
    if (!account.loggedIn) {
      _inFlight = false;
      if (_disposed || generation != _generation) return;
      state = const RecentPlayedState(
        loading: false,
        loaded: true,
        error: '登录后查看最近播放',
      );
      return;
    }

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<List<ZtTrack>> result;
    try {
      result = await service.recentPlayedSongs();
    } catch (e) {
      result = ServiceResult<List<ZtTrack>>.fail('请求失败: $e');
    }
    _inFlight = false;
    if (_disposed || generation != _generation) return;

    if (result.ok) {
      state = RecentPlayedState(
        tracks: result.value ?? const <ZtTrack>[],
        loading: false,
        loaded: true,
      );
    } else {
      state = RecentPlayedState(
        tracks: state.tracks,
        loading: false,
        loaded: true,
        error: result.error ?? '最近播放加载失败',
      );
    }
  }

  /// 强制重新加载（忽略 loaded 标记；仍有在途请求时会被忽略）。
  Future<void> retry() => load(force: true);

  /// 清空数据并作废在途请求的结果。
  void clear() {
    _generation++;
    if (_disposed) return;
    state = const RecentPlayedState();
  }
}

final recentPlayedProvider =
    NotifierProvider<RecentPlayedController, RecentPlayedState>(
        RecentPlayedController.new);
