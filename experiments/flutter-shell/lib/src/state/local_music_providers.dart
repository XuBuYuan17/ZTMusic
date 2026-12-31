import 'dart:isolate';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/material.dart' show Color;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/models.dart';
import '../native/zt_core.dart';

/// 本地音乐页是否具备真实 WebDAV 能力：Rust 核已加载且暴露 WebDAV 符号。
///
/// 测试里可用 `overrideWithValue` 切换；默认在无核环境（`flutter test`）为 false，
/// 界面保持原演示行为。
final localMusicServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsWebdav == true,
);

/// WebDAV 列表调用抽象：入参 `{url, username, password}`，返回
/// `{ok, tracks, error}`。测试里 override 成 fake。
typedef WebDavListFn = Future<Map<String, dynamic>> Function(
  Map<String, dynamic> request,
);

Map<String, dynamic> _webDavListUnavailable(String error) =>
    <String, dynamic>{
      'ok': false,
      'tracks': <Object?>[],
      'error': error,
    };

Map<String, dynamic> _webDavListInWorker(Map<String, dynamic> request) {
  final ZtCore? core = ZtCore.maybe;
  if (core == null || !core.supportsWebdav) {
    return _webDavListUnavailable('zt_core unavailable');
  }
  try {
    return core.webdavListAudio(request);
  } catch (error) {
    return _webDavListUnavailable(error.toString());
  }
}

/// 默认实现：在 worker isolate 里调 `ZtCore.maybe?.webdavListAudio`。
///
/// `zt_core_webdav_list_audio` 同步阻塞（≤15s），不能占用 UI isolate；动态库在
/// 进程内共享，worker 里重新取 [ZtCore.maybe] 即可。核缺失、异常都收拢成
/// `{ok:false, error:...}`，不抛。
Future<Map<String, dynamic>> defaultWebDavList(
  Map<String, dynamic> request,
) async {
  if (ZtCore.maybe?.supportsWebdav != true) {
    return _webDavListUnavailable('zt_core unavailable');
  }
  try {
    final Map<String, dynamic> result =
        await Isolate.run(() => _webDavListInWorker(request));
    return result;
  } catch (error) {
    return _webDavListUnavailable(error.toString());
  }
}

final webDavListProvider =
    Provider<WebDavListFn>((ref) => defaultWebDavList);

/// 拼接服务器地址与远端路径，并保证末尾带 `/`（Rust 侧以基准目录 join 相对 href）。
String joinWebDavUrl(String base, String path) {
  final String trimmedBase = base.trim();
  final String trimmedPath = path.trim();
  if (trimmedPath.isEmpty) {
    return trimmedBase.endsWith('/') ? trimmedBase : '$trimmedBase/';
  }
  final String left = trimmedBase.endsWith('/')
      ? trimmedBase.substring(0, trimmedBase.length - 1)
      : trimmedBase;
  final String right = trimmedPath.startsWith('/')
      ? trimmedPath.substring(1)
      : trimmedPath;
  final String joined = right.isEmpty ? '$left/' : '$left/$right';
  return joined.endsWith('/') ? joined : '$joined/';
}

const List<Color> _webDavCoverColors = <Color>[
  Color(0xFF4F7FD9),
  Color(0xFF1B2A55),
];

@immutable
class LocalMusicState {
  const LocalMusicState({
    this.remoteTracks = const <ZtTrack>[],
    this.loading = false,
    this.loaded = false,
    this.error,
    this.baseUrl,
  });

  final List<ZtTrack> remoteTracks;
  final bool loading;
  final bool loaded;
  final String? error;

  /// 最近一次成功扫描用的 WebDAV 目录地址（供将来 `webdavCacheAudio` 作 baseUrl）。
  final String? baseUrl;

  LocalMusicState copyWith({
    List<ZtTrack>? remoteTracks,
    bool? loading,
    bool? loaded,
    String? error,
    String? baseUrl,
    bool clearError = false,
  }) {
    return LocalMusicState(
      remoteTracks: remoteTracks ?? this.remoteTracks,
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
      error: clearError ? null : (error ?? this.error),
      baseUrl: baseUrl ?? this.baseUrl,
    );
  }

  @override
  String toString() =>
      'LocalMusicState(tracks: ${remoteTracks.length}, loading: $loading, '
      'loaded: $loaded, error: $error)';
}

class LocalMusicController extends Notifier<LocalMusicState> {
  bool _disposed = false;
  int _generation = 0;

  @override
  LocalMusicState build() {
    ref.onDispose(() => _disposed = true);
    return const LocalMusicState();
  }

  /// 调 WebDAV 列表并把结果映射为 [ZtTrack]；失败只记录 error 不抛。
  ///
  /// 返回是否成功。失败时保留上一次的曲目，仅更新 `loading / loaded / error`。
  Future<bool> loadWebDav({
    required String url,
    required String username,
    required String password,
  }) async {
    final int generation = ++_generation;
    final WebDavListFn list = ref.read(webDavListProvider);
    state = state.copyWith(loading: true, loaded: false, clearError: true);

    Map<String, dynamic> response;
    try {
      response = await list(<String, dynamic>{
        'url': url,
        'username': username,
        'password': password,
      });
    } catch (error) {
      response = <String, dynamic>{'ok': false, 'error': error.toString()};
    }
    if (_disposed || generation != _generation) return false;

    if (response['ok'] == true) {
      final List<ZtTrack> tracks = parseWebDavTracks(response['tracks'], url);
      state = LocalMusicState(
        remoteTracks: List<ZtTrack>.unmodifiable(tracks),
        loading: false,
        loaded: true,
        baseUrl: url,
      );
      return true;
    }
    state = state.copyWith(
      loading: false,
      loaded: true,
      error: _webDavErrorText(response),
    );
    return false;
  }

  /// 清空远程曲目并作废在途请求的结果。
  void clear() {
    _generation++;
    if (_disposed) return;
    state = const LocalMusicState();
  }
}

final localMusicProvider =
    NotifierProvider<LocalMusicController, LocalMusicState>(
        LocalMusicController.new);

String _webDavErrorText(Map<String, dynamic> response) {
  final Object? error = response['error'];
  if (error is String && error.trim().isNotEmpty) return error.trim();
  return 'WebDAV 列表加载失败';
}

String _asString(Object? value) {
  if (value is String) return value;
  if (value is num) return value.toString();
  return '';
}

String _fileNameOf(String url) {
  if (url.isEmpty) return '';
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return '';
  for (final String segment in uri.pathSegments.reversed) {
    if (segment.isNotEmpty) return segment;
  }
  return '';
}

String _hostOf(String url) {
  if (url.isEmpty) return '';
  return Uri.tryParse(url)?.host ?? '';
}

String _firstRune(String text) {
  if (text.isEmpty) return '音';
  return String.fromCharCode(text.runes.first);
}

/// 把 Rust 回包的 `tracks` 映射成界面用的 [ZtTrack]。
///
/// 字段缺失时容错：id 缺省用 url，标题缺省用文件名，歌手缺省 `WebDAV`，
/// 专辑取曲目 url 的 host（取不到退回扫描地址的 host），时长未知显示 `--:--`。
List<ZtTrack> parseWebDavTracks(Object? raw, String requestUrl) {
  if (raw is! List) return const <ZtTrack>[];
  final String requestHost = _hostOf(requestUrl);
  final List<ZtTrack> tracks = <ZtTrack>[];
  for (final Object? entry in raw) {
    if (entry is! Map) continue;
    final Map<String, dynamic> track =
        entry is Map<String, dynamic> ? entry : Map<String, dynamic>.from(entry);
    final String url = _asString(track['url']).trim();
    final String name = _asString(track['name']).trim();
    final String idRaw = _asString(track['id']).trim();
    final String fileName = _fileNameOf(url);
    final String title = name.isNotEmpty
        ? name
        : (fileName.isNotEmpty ? fileName : (url.isNotEmpty ? url : idRaw));
    if (title.isEmpty) continue;
    final String artistRaw = _asString(track['artist']).trim();
    final String host = _hostOf(url);
    final String album = host.isNotEmpty
        ? host
        : (requestHost.isNotEmpty ? requestHost : 'WebDAV');
    final String labelSource = fileName.isNotEmpty ? fileName : title;
    tracks.add(ZtTrack(
      id: idRaw.isNotEmpty ? idRaw : (url.isNotEmpty ? url : title),
      title: title,
      artist: artistRaw.isNotEmpty ? artistRaw : 'WebDAV',
      album: album,
      duration: '--:--',
      coverColors: _webDavCoverColors,
      coverLabel: _firstRune(labelSource),
    ));
  }
  return tracks;
}
