import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'account_providers.dart';

/// 发现页推荐数据是否走真实接口：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [musicServiceProvider] 的判定保持一致；测试里可用 `overrideWithValue` 切换。
final feedServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

/// 发现页推荐数据状态（不可变）。
///
/// * [personalized]：`/personalized` 推荐歌单；为空时页面回退演示歌单。
/// * [recommendSongs]：`/recommend/songs` 每日推荐歌曲；为空时页面回退演示歌曲。
/// * [loading]：是否有一次加载在途。
/// * [error]：失败摘要（多项失败用「；」连接），全部成功为 null。
/// * [loaded]：至少一轮加载尝试已完成（无论成功失败）。
class FeedState {
  const FeedState({
    this.personalized = const <ZtPlaylist>[],
    this.recommendSongs = const <ZtTrack>[],
    this.loading = false,
    this.error,
    this.loaded = false,
  });

  final List<ZtPlaylist> personalized;
  final List<ZtTrack> recommendSongs;
  final bool loading;
  final String? error;
  final bool loaded;

  FeedState copyWith({
    List<ZtPlaylist>? personalized,
    List<ZtTrack>? recommendSongs,
    bool? loading,
    String? error,
    bool clearError = false,
    bool? loaded,
  }) {
    return FeedState(
      personalized: personalized ?? this.personalized,
      recommendSongs: recommendSongs ?? this.recommendSongs,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
      loaded: loaded ?? this.loaded,
    );
  }

  @override
  String toString() => 'FeedState(personalized: ${personalized.length}, '
      'recommendSongs: ${recommendSongs.length}, loading: $loading, '
      'error: $error, loaded: $loaded)';
}

class FeedController extends Notifier<FeedState> {
  bool _inFlight = false;
  bool _disposed = false;
  int _generation = 0;

  @override
  FeedState build() {
    ref.onDispose(() => _disposed = true);
    return const FeedState();
  }

  Future<ServiceResult<T>> _safe<T>(
    Future<ServiceResult<T>> Function() call,
  ) async {
    try {
      return await call();
    } catch (error) {
      return ServiceResult<T>.fail('请求失败: $error');
    }
  }

  /// 加载推荐歌单与推荐歌曲（并发发起、各自容错）。
  ///
  /// 已有 [FeedState.loaded] 且非 [force] 时直接返回；在途时重复调用也忽略。
  /// 单项失败只记录到 [FeedState.error]，保留该项上一次的数据（首次失败则为空，
  /// 由页面回退演示数据）。
  Future<void> load({bool force = false}) async {
    if (_inFlight) return;
    if (!force && state.loaded) return;
    _inFlight = true;
    final int generation = _generation;
    state = state.copyWith(loading: true);

    final MusicService service = ref.read(musicServiceProvider);
    late final ({
      ServiceResult<List<ZtPlaylist>> personalized,
      ServiceResult<List<ZtTrack>> songs,
    }) results;
    try {
      final Future<ServiceResult<List<ZtPlaylist>>> personalizedFuture =
          _safe(service.personalized);
      final Future<ServiceResult<List<ZtTrack>>> songsFuture =
          _safe(service.recommendSongs);
      results = (
        personalized: await personalizedFuture,
        songs: await songsFuture,
      );
    } finally {
      _inFlight = false;
    }
    if (_disposed || generation != _generation) return;

    final List<String> errors = <String>[];
    final ServiceResult<List<ZtPlaylist>> personalizedResult = results.personalized;
    final List<ZtPlaylist> personalized = personalizedResult.ok
        ? (personalizedResult.value ?? const <ZtPlaylist>[])
        : state.personalized;
    if (!personalizedResult.ok) {
      errors.add(personalizedResult.error ?? '推荐歌单加载失败');
    }

    final ServiceResult<List<ZtTrack>> songsResult = results.songs;
    final List<ZtTrack> songs = songsResult.ok
        ? (songsResult.value ?? const <ZtTrack>[])
        : state.recommendSongs;
    if (!songsResult.ok) {
      errors.add(songsResult.error ?? '推荐歌曲加载失败');
    }

    state = FeedState(
      personalized: personalized,
      recommendSongs: songs,
      loading: false,
      error: errors.isEmpty ? null : errors.join('；'),
      loaded: true,
    );
  }

  /// 强制重新加载（忽略 loaded 标记；仍有在途请求时会被忽略）。
  Future<void> retry() => load(force: true);

  /// 清空数据并作废在途请求的结果。
  void clear() {
    _generation++;
    if (_disposed) return;
    state = const FeedState();
  }
}

final feedProvider =
    NotifierProvider<FeedController, FeedState>(FeedController.new);
