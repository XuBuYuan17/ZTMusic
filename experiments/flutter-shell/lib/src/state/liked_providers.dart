import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'account_providers.dart';

/// 喜欢列表是否走真实接口：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [musicServiceProvider] 的判定保持一致；测试里可用 `overrideWithValue` 切换。
final likedServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

/// 「我喜欢的音乐」数据状态（不可变）。
///
/// * [tracks]：`likelist` + `songDetail` 映射后的真实曲目；为空时页面回退演示数据。
/// * [loading]：是否有一次加载在途。
/// * [loaded]：至少一轮加载尝试已完成（无论成功失败）。
/// * [error]：失败摘要；成功或未开始为 null。
class LikedState {
  const LikedState({
    this.tracks = const <ZtTrack>[],
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final List<ZtTrack> tracks;
  final bool loading;
  final bool loaded;
  final String? error;

  LikedState copyWith({
    List<ZtTrack>? tracks,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return LikedState(
      tracks: tracks ?? this.tracks,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  String toString() => 'LikedState(tracks: ${tracks.length}, loading: $loading, '
      'loaded: $loaded, error: $error)';
}

class LikedController extends Notifier<LikedState> {
  bool _inFlight = false;
  bool _disposed = false;
  int _generation = 0;

  @override
  LikedState build() {
    ref.onDispose(() => _disposed = true);
    return const LikedState();
  }

  /// 加载喜欢列表：先 `likelist(uid)` 取 id，再 `songDetail(ids)` 取曲目。
  ///
  /// 已有 [LikedState.loaded] 且非 [force] 时直接返回；在途时重复调用也忽略。
  /// 未登录/无 uid 时置 loaded 并记录提示，不发请求。失败只记录
  /// [LikedState.error] 不抛异常，保留上一次的曲目（首次失败为空，由页面回退演示）。
  Future<void> load({bool force = false}) async {
    if (_inFlight) return;
    if (!force && state.loaded) return;
    _inFlight = true;
    final int generation = _generation;
    state = state.copyWith(loading: true, clearError: true);

    final AccountState account = ref.read(accountProvider);
    final String uid = (account.uid ?? '').trim();
    if (!account.loggedIn || uid.isEmpty) {
      _inFlight = false;
      if (_disposed || generation != _generation) return;
      state = const LikedState(
        loading: false,
        loaded: true,
        error: '登录后查看我喜欢的音乐',
      );
      return;
    }

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<List<String>> idsResult;
    try {
      idsResult = await service.likelist(uid);
    } catch (e) {
      idsResult = ServiceResult<List<String>>.fail('请求失败: $e');
    }

    List<ZtTrack> tracks;
    String? error;
    if (!idsResult.ok) {
      tracks = state.tracks;
      error = idsResult.error ?? '喜欢列表加载失败';
    } else {
      final List<String> ids = idsResult.value ?? const <String>[];
      if (ids.isEmpty) {
        tracks = const <ZtTrack>[];
      } else {
        ServiceResult<List<ZtTrack>> detailResult;
        try {
          detailResult = await service.songDetail(ids);
        } catch (e) {
          detailResult = ServiceResult<List<ZtTrack>>.fail('请求失败: $e');
        }
        if (!detailResult.ok) {
          tracks = state.tracks;
          error = detailResult.error ?? '歌曲详情加载失败';
        } else {
          tracks = detailResult.value ?? const <ZtTrack>[];
        }
      }
    }
    _inFlight = false;
    if (_disposed || generation != _generation) return;
    state = LikedState(
      tracks: tracks,
      loading: false,
      loaded: true,
      error: error,
    );
  }

  /// 强制重新加载（忽略 loaded 标记；仍有在途请求时会被忽略）。
  Future<void> retry() => load(force: true);

  /// 清空数据并作废在途请求的结果。
  void clear() {
    _generation++;
    if (_disposed) return;
    state = const LikedState();
  }
}

final likedProvider =
    NotifierProvider<LikedController, LikedState>(LikedController.new);
