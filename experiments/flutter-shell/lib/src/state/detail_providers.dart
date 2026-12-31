import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api/netease_mapper.dart';
import '../native/zt_core.dart';
import '../services/music_service.dart';
import 'account_providers.dart';

/// 专辑 / 歌手详情是否走真实接口：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 [musicServiceProvider] 的判定保持一致；测试里可用 `overrideWithValue` 切换。
final detailsServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

// ── 专辑详情 ─────────────────────────────────────────────────────

/// 当前打开专辑的详情状态（不可变）。
///
/// * [id]：本次状态对应的专辑 id（请求发起时写入，页面据此判断是否匹配）。
/// * [album]：`albumDetail` 映射后的真实专辑；未有结果时为 null。
/// * [loading]：是否有一次加载在途。
/// * [loaded]：当前 [id] 至少一轮加载尝试已完成（无论成功失败）。
/// * [error]：失败摘要；成功或未开始为 null。
class AlbumDetailState {
  const AlbumDetailState({
    this.id,
    this.album,
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final String? id;
  final ZtAlbum? album;
  final bool loading;
  final bool loaded;
  final String? error;

  AlbumDetailState copyWith({
    String? id,
    ZtAlbum? album,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return AlbumDetailState(
      id: id ?? this.id,
      album: album ?? this.album,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  String toString() => 'AlbumDetailState(id: $id, '
      'album: ${album?.name}, loading: $loading, loaded: $loaded, '
      'error: $error)';
}

class AlbumDetailController extends Notifier<AlbumDetailState> {
  bool _disposed = false;
  int _generation = 0;

  @override
  AlbumDetailState build() {
    ref.onDispose(() => _disposed = true);
    return const AlbumDetailState();
  }

  /// 加载指定专辑的详情。
  ///
  /// * 同一 id 已 [AlbumDetailState.loaded] 且非 [force] 时直接跳过；
  /// * 同一 id 已有请求在途时忽略重复调用（含 [force]），避免重入；
  /// * 切换 id 时旧请求作废（[_generation] 防旧结果覆盖新状态）；
  /// * 失败只记录 [AlbumDetailState.error] 不抛异常，保留同 id 上一次的 album。
  Future<void> load(String id, {bool force = false}) async {
    final String targetId = id.trim();
    if (targetId.isEmpty) {
      _generation++;
      if (_disposed) return;
      state = const AlbumDetailState(
        loading: false,
        loaded: true,
        error: '专辑 id 为空',
      );
      return;
    }
    if (state.loading && state.id == targetId) return;
    if (!force && state.loaded && state.id == targetId) return;

    _generation++;
    final int generation = _generation;
    final ZtAlbum? previous = state.id == targetId ? state.album : null;
    state = AlbumDetailState(
      id: targetId,
      album: previous,
      loading: true,
      loaded: false,
    );

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<ZtAlbum> result;
    try {
      result = await service.albumDetail(targetId);
    } catch (e) {
      result = ServiceResult<ZtAlbum>.fail('请求失败: $e');
    }
    if (_disposed || generation != _generation) return;

    final ZtAlbum? album = result.ok ? result.value : null;
    if (album != null) {
      state = AlbumDetailState(
        id: targetId,
        album: album,
        loading: false,
        loaded: true,
      );
    } else {
      state = AlbumDetailState(
        id: targetId,
        album: previous,
        loading: false,
        loaded: true,
        error: result.error ?? '专辑详情加载失败',
      );
    }
  }

  /// 强制重新加载当前 id（忽略 loaded 标记；仍有在途请求时会被忽略）。
  Future<void> retry() {
    final String? id = state.id;
    if (id == null || id.isEmpty) return Future<void>.value();
    return load(id, force: true);
  }

  /// 作废在途请求并把当前 id 标记为未加载（保留已展示的 album，下次打开会重新拉取）。
  void invalidate() {
    _generation++;
    if (_disposed) return;
    state = state.copyWith(loading: false, loaded: false, clearError: true);
  }

  /// 清空数据并作废在途请求的结果。
  void clear() {
    _generation++;
    if (_disposed) return;
    state = const AlbumDetailState();
  }
}

final albumDetailProvider =
    NotifierProvider<AlbumDetailController, AlbumDetailState>(
        AlbumDetailController.new);

// ── 歌手详情 ─────────────────────────────────────────────────────

/// 当前打开歌手的详情状态（不可变），字段语义同 [AlbumDetailState]。
class ArtistDetailState {
  const ArtistDetailState({
    this.id,
    this.artist,
    this.loading = false,
    this.loaded = false,
    this.error,
  });

  final String? id;
  final ZtArtistDetail? artist;
  final bool loading;
  final bool loaded;
  final String? error;

  ArtistDetailState copyWith({
    String? id,
    ZtArtistDetail? artist,
    bool? loading,
    bool? loaded,
    String? error,
    bool clearError = false,
  }) {
    return ArtistDetailState(
      id: id ?? this.id,
      artist: artist ?? this.artist,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
    );
  }

  @override
  String toString() => 'ArtistDetailState(id: $id, '
      'artist: ${artist?.name}, loading: $loading, loaded: $loaded, '
      'error: $error)';
}

class ArtistDetailController extends Notifier<ArtistDetailState> {
  bool _disposed = false;
  int _generation = 0;

  @override
  ArtistDetailState build() {
    ref.onDispose(() => _disposed = true);
    return const ArtistDetailState();
  }

  /// 加载指定歌手的详情；去重 / 防重入 / 代际 / 失败记录规则同
  /// [AlbumDetailController.load]。
  Future<void> load(String id, {bool force = false}) async {
    final String targetId = id.trim();
    if (targetId.isEmpty) {
      _generation++;
      if (_disposed) return;
      state = const ArtistDetailState(
        loading: false,
        loaded: true,
        error: '歌手 id 为空',
      );
      return;
    }
    if (state.loading && state.id == targetId) return;
    if (!force && state.loaded && state.id == targetId) return;

    _generation++;
    final int generation = _generation;
    final ZtArtistDetail? previous = state.id == targetId ? state.artist : null;
    state = ArtistDetailState(
      id: targetId,
      artist: previous,
      loading: true,
      loaded: false,
    );

    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<ZtArtistDetail> result;
    try {
      result = await service.artistDetail(targetId);
    } catch (e) {
      result = ServiceResult<ZtArtistDetail>.fail('请求失败: $e');
    }
    if (_disposed || generation != _generation) return;

    final ZtArtistDetail? artist = result.ok ? result.value : null;
    if (artist != null) {
      state = ArtistDetailState(
        id: targetId,
        artist: artist,
        loading: false,
        loaded: true,
      );
    } else {
      state = ArtistDetailState(
        id: targetId,
        artist: previous,
        loading: false,
        loaded: true,
        error: result.error ?? '歌手详情加载失败',
      );
    }
  }

  /// 强制重新加载当前 id（忽略 loaded 标记；仍有在途请求时会被忽略）。
  Future<void> retry() {
    final String? id = state.id;
    if (id == null || id.isEmpty) return Future<void>.value();
    return load(id, force: true);
  }

  /// 作废在途请求并把当前 id 标记为未加载（保留已展示的 artist，下次打开会重新拉取）。
  void invalidate() {
    _generation++;
    if (_disposed) return;
    state = state.copyWith(loading: false, loaded: false, clearError: true);
  }

  /// 清空数据并作废在途请求的结果。
  void clear() {
    _generation++;
    if (_disposed) return;
    state = const ArtistDetailState();
  }
}

final artistDetailProvider =
    NotifierProvider<ArtistDetailController, ArtistDetailState>(
        ArtistDetailController.new);
