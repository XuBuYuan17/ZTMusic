import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'account_providers.dart';

/// 歌单详情是否走真实接口：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [musicServiceProvider] 的判定保持一致；测试里可用 `overrideWithValue` 切换。
final playlistServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

/// 当前打开歌单的详情状态（不可变）。
///
/// * [id]：本次状态对应的歌单 id（请求发起时写入，页面据此判断是否匹配当前歌单）。
/// * [detail]：`playlistDetail` 映射后的真实歌单；未有结果时为 null。
/// * [loading]：是否有一次加载在途。
/// * [loaded]：当前 [id] 至少一轮加载尝试已完成（无论成功失败）。
/// * [error]：失败摘要；成功或未开始为 null。
class PlaylistDetailState {
  const PlaylistDetailState({
    this.id,
    this.detail,
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final String? id;
  final ZtPlaylist? detail;
  final bool loading;
  final bool loaded;
  final String? error;

  PlaylistDetailState copyWith({
    String? id,
    ZtPlaylist? detail,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return PlaylistDetailState(
      id: id ?? this.id,
      detail: detail ?? this.detail,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  String toString() => 'PlaylistDetailState(id: $id, '
      'detail: ${detail?.name}, loading: $loading, loaded: $loaded, '
      'error: $error)';
}

class PlaylistDetailController extends Notifier<PlaylistDetailState> {
  bool _disposed = false;
  int _generation = 0;

  @override
  PlaylistDetailState build() {
    ref.onDispose(() => _disposed = true);
    return const PlaylistDetailState();
  }

  /// 加载指定歌单的完整详情。
  ///
  /// * 同一 id 已 [PlaylistDetailState.loaded] 且非 [force] 时直接跳过；
  /// * 同一 id 已有请求在途时忽略重复调用（含 [force]），避免重入；
  /// * 切换 id 时旧请求作废（[_generation] 防旧结果覆盖新状态）；
  /// * 失败只记录 [PlaylistDetailState.error] 不抛异常，保留同 id 上一次的 detail。
  Future<void> load(String id, {bool force = false}) async {
    final String targetId = id.trim();
    if (targetId.isEmpty) {
      _generation++;
      if (_disposed) return;
      state = const PlaylistDetailState(
        loading: false,
        loaded: true,
        error: '歌单 id 为空',
      );
      return;
    }
    if (state.loading && state.id == targetId) return;
    if (!force && state.loaded && state.id == targetId) return;

    _generation++;
    final int generation = _generation;
    final ZtPlaylist? previous =
        state.id == targetId ? state.detail : null;
    state = PlaylistDetailState(
      id: targetId,
      detail: previous,
      loading: true,
      loaded: false,
    );

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<ZtPlaylist> result;
    try {
      result = await service.playlistDetail(targetId);
    } catch (e) {
      result = ServiceResult<ZtPlaylist>.fail('请求失败: $e');
    }
    if (_disposed || generation != _generation) return;

    final ZtPlaylist? detail = result.ok ? result.value : null;
    if (detail != null) {
      state = PlaylistDetailState(
        id: targetId,
        detail: detail,
        loading: false,
        loaded: true,
      );
    } else {
      state = PlaylistDetailState(
        id: targetId,
        detail: previous,
        loading: false,
        loaded: true,
        error: result.error ?? '歌单详情加载失败',
      );
    }
  }

  /// 强制重新加载当前 id（忽略 loaded 标记；仍有在途请求时会被忽略）。
  Future<void> retry() {
    final String? id = state.id;
    if (id == null || id.isEmpty) return Future<void>.value();
    return load(id, force: true);
  }

  /// 作废在途请求并把当前 id 标记为未加载（保留已展示的 detail，下次打开会重新拉取）。
  void invalidate() {
    _generation++;
    if (_disposed) return;
    state = state.copyWith(loading: false, loaded: false, clearError: true);
  }

  /// 清空数据并作废在途请求的结果。
  void clear() {
    _generation++;
    if (_disposed) return;
    state = const PlaylistDetailState();
  }
}

final playlistDetailProvider =
    NotifierProvider<PlaylistDetailController, PlaylistDetailState>(
        PlaylistDetailController.new);
