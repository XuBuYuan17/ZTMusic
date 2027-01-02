import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _AbiVersionNative = Uint32 Function();
typedef _AbiVersionDart = int Function();

typedef _VersionNative = Pointer<Utf8> Function();
typedef _VersionDart = Pointer<Utf8> Function();

typedef _HostAllowedNative = Int32 Function(Pointer<Utf8> host);
typedef _HostAllowedDart = int Function(Pointer<Utf8> host);

typedef _StringFreeNative = Void Function(Pointer<Utf8> ptr);
typedef _StringFreeDart = void Function(Pointer<Utf8> ptr);

typedef _ApiRequestNative = Pointer<Utf8> Function(Pointer<Utf8> requestJson);
typedef _ApiRequestDart = Pointer<Utf8> Function(Pointer<Utf8> requestJson);

typedef _DbNoArgNative = Pointer<Utf8> Function();
typedef _DbNoArgDart = Pointer<Utf8> Function();
typedef _DbOneArgNative = Pointer<Utf8> Function(Pointer<Utf8> a);
typedef _DbOneArgDart = Pointer<Utf8> Function(Pointer<Utf8> a);
typedef _DbTwoArgNative = Pointer<Utf8> Function(Pointer<Utf8> a, Pointer<Utf8> b);
typedef _DbTwoArgDart = Pointer<Utf8> Function(Pointer<Utf8> a, Pointer<Utf8> b);

typedef _NoArgIntNative = Int32 Function();
typedef _NoArgIntDart = int Function();
typedef _I64ArgNative = Pointer<Utf8> Function(Int64 a);
typedef _I64ArgDart = Pointer<Utf8> Function(int a);

/// Rust 核（`rust/zt_core`）的 Dart 侧 FFI 门面。
///
/// 动态库缺失时（例如没编 Rust 核的纯界面预览）[maybe] 返回 null，
/// 界面照常渲染，设置页会显示「未加载」。
class ZtCore {
  ZtCore._(DynamicLibrary lib)
      : _abiVersion =
            lib.lookupFunction<_AbiVersionNative, _AbiVersionDart>('zt_core_abi_version'),
        _version = lib.lookupFunction<_VersionNative, _VersionDart>('zt_core_version'),
        _hostAllowed =
            lib.lookupFunction<_HostAllowedNative, _HostAllowedDart>('zt_core_host_allowed'),
        _stringFree =
            lib.lookupFunction<_StringFreeNative, _StringFreeDart>('zt_core_string_free'),
        _lib = lib;

  final _AbiVersionDart _abiVersion;
  final _VersionDart _version;
  final _HostAllowedDart _hostAllowed;
  final _StringFreeDart _stringFree;
  final DynamicLibrary _lib;

  late final _ApiRequestDart? _apiRequest = _lookupApiRequest();

  late final _DbOneArgDart? _dbOpen = _lookupDbOpen();
  late final _DbNoArgDart? _dbClose = _lookupDbClose();
  late final _DbOneArgDart? _dbPrefsGet = _lookupDbPrefsGet();
  late final _DbTwoArgDart? _dbPrefsSet = _lookupDbPrefsSet();
  late final _DbOneArgDart? _dbPrefsRemove = _lookupDbPrefsRemove();
  late final _DbOneArgDart? _dbInvoke = _lookupDbInvoke();
  late final _DbOneArgDart? _webdavList = _lookupWebdavList();
  late final _DbOneArgDart? _webdavCache = _lookupWebdavCache();
  late final _DbOneArgDart? _mediaMetadataUpdate =
      _lookupJsonOneArg('zt_core_media_metadata_update');
  late final _DbOneArgDart? _mediaPlaybackUpdate =
      _lookupJsonOneArg('zt_core_media_playback_update');
  late final _DbNoArgDart? _mediaSnapshot = _lookupJsonNoArg('zt_core_media_snapshot');
  late final _DbNoArgDart? _mediaReset = _lookupJsonNoArg('zt_core_media_reset');
  late final _DbOneArgDart? _pendingPush = _lookupJsonOneArg('zt_core_pending_action_push');
  late final _DbNoArgDart? _pendingPoll = _lookupJsonNoArg('zt_core_pending_action_poll');
  late final _DbNoArgDart? _pendingClear = _lookupJsonNoArg('zt_core_pending_action_clear');
  late final _NoArgIntDart? _nagiEnabled = _lookupNagiEnabled();
  late final _DbOneArgDart? _nagiPublish = _lookupJsonOneArg('zt_core_nagi_bridge_publish');
  late final _DbOneArgDart? _nagiPayload = _lookupJsonOneArg('zt_core_nagi_bridge_payload');
  late final _DbOneArgDart? _syncSetSession = _lookupJsonOneArg('zt_core_sync_set_session');
  late final _DbNoArgDart? _syncClearSession = _lookupJsonNoArg('zt_core_sync_clear_session');
  late final _I64ArgDart? _syncStatus = _lookupSyncStatus();
  late final _DbOneArgDart? _syncFlush = _lookupJsonOneArg('zt_core_sync_flush');
  late final _DbOneArgDart? _syncLogin = _lookupJsonOneArg('zt_core_sync_login');
  late final _DbOneArgDart? _syncRegister = _lookupJsonOneArg('zt_core_sync_register');
  late final _DbOneArgDart? _biliInvoke = _lookupJsonOneArg('zt_core_bili_invoke');
  late final _DbOneArgDart? _biliWbiSign = _lookupJsonOneArg('zt_core_bili_wbi_sign');
  late final _DbOneArgDart? _biliParseBvid = _lookupJsonOneArg('zt_core_bili_parse_bvid');
  late final _DbOneArgDart? _biliAudioRegister =
      _lookupJsonOneArg('zt_core_bili_audio_register');
  late final _DbOneArgDart? _biliAudioUnregister =
      _lookupJsonOneArg('zt_core_bili_audio_unregister');
  late final _DbOneArgDart? _biliAudioStart = _lookupJsonOneArg('zt_core_bili_audio_start');
  late final _DbOneArgDart? _biliAudioStop = _lookupJsonOneArg('zt_core_bili_audio_stop');
  late final _DbOneArgDart? _biliAudioStatus = _lookupJsonOneArg('zt_core_bili_audio_status');
  late final _DbOneArgDart? _sourcesInvoke = _lookupJsonOneArg('zt_core_sources_invoke');

  _ApiRequestDart? _lookupApiRequest() {
    try {
      return _lib.lookupFunction<_ApiRequestNative, _ApiRequestDart>('zt_core_api_request');
    } catch (_) {
      return null;
    }
  }

  _DbOneArgDart? _lookupDbOpen() {
    try {
      return _lib.lookupFunction<_DbOneArgNative, _DbOneArgDart>('zt_core_db_open');
    } catch (_) {
      return null;
    }
  }

  _DbNoArgDart? _lookupDbClose() {
    try {
      return _lib.lookupFunction<_DbNoArgNative, _DbNoArgDart>('zt_core_db_close');
    } catch (_) {
      return null;
    }
  }

  _DbOneArgDart? _lookupDbPrefsGet() {
    try {
      return _lib.lookupFunction<_DbOneArgNative, _DbOneArgDart>('zt_core_db_prefs_get');
    } catch (_) {
      return null;
    }
  }

  _DbTwoArgDart? _lookupDbPrefsSet() {
    try {
      return _lib.lookupFunction<_DbTwoArgNative, _DbTwoArgDart>('zt_core_db_prefs_set');
    } catch (_) {
      return null;
    }
  }

  _DbOneArgDart? _lookupDbPrefsRemove() {
    try {
      return _lib.lookupFunction<_DbOneArgNative, _DbOneArgDart>('zt_core_db_prefs_remove');
    } catch (_) {
      return null;
    }
  }

  _DbOneArgDart? _lookupDbInvoke() {
    try {
      return _lib.lookupFunction<_DbOneArgNative, _DbOneArgDart>('zt_core_db_invoke');
    } catch (_) {
      return null;
    }
  }

  _DbOneArgDart? _lookupWebdavList() {
    try {
      return _lib.lookupFunction<_DbOneArgNative, _DbOneArgDart>('zt_core_webdav_list_audio');
    } catch (_) {
      return null;
    }
  }

  _DbOneArgDart? _lookupWebdavCache() {
    try {
      return _lib.lookupFunction<_DbOneArgNative, _DbOneArgDart>('zt_core_webdav_cache_audio');
    } catch (_) {
      return null;
    }
  }

  _DbOneArgDart? _lookupJsonOneArg(String symbol) {
    try {
      return _lib.lookupFunction<_DbOneArgNative, _DbOneArgDart>(symbol);
    } catch (_) {
      return null;
    }
  }

  _DbNoArgDart? _lookupJsonNoArg(String symbol) {
    try {
      return _lib.lookupFunction<_DbNoArgNative, _DbNoArgDart>(symbol);
    } catch (_) {
      return null;
    }
  }

  _I64ArgDart? _lookupSyncStatus() {
    try {
      return _lib.lookupFunction<_I64ArgNative, _I64ArgDart>('zt_core_sync_status');
    } catch (_) {
      return null;
    }
  }

  _NoArgIntDart? _lookupNagiEnabled() {
    try {
      return _lib.lookupFunction<_NoArgIntNative, _NoArgIntDart>(
          'zt_core_nagi_bridge_enabled');
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _decodeOrError(Pointer<Utf8> out, String label) {
    if (out == nullptr) {
      return {'ok': false, 'error': '$label returned null'};
    }
    try {
      final decoded = jsonDecode(out.toDartString());
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      return {'ok': false, 'error': 'invalid response json'};
    } finally {
      _stringFree(out);
    }
  }

  static ZtCore? _cached;
  static bool _opened = false;

  static ZtCore? get maybe {
    if (!_opened) {
      _opened = true;
      _cached = _open();
    }
    return _cached;
  }

  static ZtCore? _open() {
    late final String name;
    if (Platform.isWindows) {
      name = 'zt_core.dll';
    } else if (Platform.isAndroid || Platform.isLinux) {
      name = 'libzt_core.so';
    } else if (Platform.isMacOS) {
      name = 'libzt_core.dylib';
    } else {
      return null;
    }
    try {
      return ZtCore._(DynamicLibrary.open(name));
    } catch (_) {
      return null;
    }
  }

  int get abiVersion => _abiVersion();

  String get version {
    final ptr = _version();
    if (ptr == nullptr) return '';
    try {
      return ptr.toDartString();
    } finally {
      _stringFree(ptr);
    }
  }

  /// 网络代理能力探测：旧版动态库没有 `zt_core_api_request` 时返回 false。
  bool get supportsApiRequest => _apiRequest != null;

  /// 调用 Rust 核的 `zt_core_api_request`。
  ///
  /// 入参/出参形状见 `rust/zt_core/src/api.rs`。该调用是同步阻塞的（Rust 侧
  /// block_on reqwest），界面线程请放到 `Isolate.run` 里执行。
  Map<String, dynamic> apiRequest(Map<String, dynamic> request) {
    final call = _apiRequest;
    if (call == null) {
      return const {
        'ok': false,
        'status': 0,
        'body': '',
        'cookie': null,
        'error': 'zt_core_api_request unavailable',
      };
    }
    final input = jsonEncode(request).toNativeUtf8();
    try {
      final out = call(input);
      if (out == nullptr) {
        return const {
          'ok': false,
          'status': 0,
          'body': '',
          'cookie': null,
          'error': 'zt_core_api_request returned null',
        };
      }
      try {
        final decoded = jsonDecode(out.toDartString());
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        return {
          'ok': false,
          'status': 0,
          'body': '',
          'cookie': null,
          'error': 'invalid response json',
        };
      } finally {
        _stringFree(out);
      }
    } finally {
      calloc.free(input);
    }
  }

  /// 数据库 / 偏好能力探测：旧版动态库没有 `zt_core_db_*` 时返回 false。
  bool get supportsDb => _dbOpen != null && _dbPrefsGet != null && _dbPrefsSet != null;

  /// 打开（或切换）数据库。`path` 为空或 `:memory:` 时打开内存库。
  /// 返回值形如 `{"ok": bool, "error"?: string}`。
  Map<String, dynamic> dbOpen(String path) {
    final fn = _dbOpen;
    if (fn == null) return {'ok': false, 'error': 'zt_core_db_open unavailable'};
    final ptr = path.toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), 'zt_core_db_open');
    } finally {
      calloc.free(ptr);
    }
  }

  Map<String, dynamic> dbClose() {
    final fn = _dbClose;
    if (fn == null) return {'ok': false, 'error': 'zt_core_db_close unavailable'};
    return _decodeOrError(fn(), 'zt_core_db_close');
  }

  /// 返回 `{"ok": bool, "value": string|null, "error"?: string}`。
  Map<String, dynamic> dbPrefsGet(String key) {
    final fn = _dbPrefsGet;
    if (fn == null) return {'ok': false, 'value': null, 'error': 'zt_core_db_prefs_get unavailable'};
    final ptr = key.toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), 'zt_core_db_prefs_get');
    } finally {
      calloc.free(ptr);
    }
  }

  Map<String, dynamic> dbPrefsSet(String key, String value) {
    final fn = _dbPrefsSet;
    if (fn == null) return {'ok': false, 'error': 'zt_core_db_prefs_set unavailable'};
    final k = key.toNativeUtf8();
    final v = value.toNativeUtf8();
    try {
      return _decodeOrError(fn(k, v), 'zt_core_db_prefs_set');
    } finally {
      calloc.free(k);
      calloc.free(v);
    }
  }

  Map<String, dynamic> dbPrefsRemove(String key) {
    final fn = _dbPrefsRemove;
    if (fn == null) return {'ok': false, 'error': 'zt_core_db_prefs_remove unavailable'};
    final ptr = key.toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), 'zt_core_db_prefs_remove');
    } finally {
      calloc.free(ptr);
    }
  }

  /// `zt_core_db_invoke` 能力探测（accounts/library/outbox/歌词与账号偏好 28 个方法）。
  bool get supportsDbInvoke => _dbInvoke != null;

  /// 调用 Rust 核的数据库方法分发。
  ///
  /// 入参 `method` 如 `favorite_add`、`playlist_create`，`args` 字段名用 camelCase。
  /// 返回 `{"ok": bool, "result": ..., "error"?: string, "code"?: string}`。
  /// 账号相关方法（argon2 派生几十毫秒）建议在 worker isolate 中调用。
  Map<String, dynamic> dbInvoke(String method, {Map<String, dynamic>? args}) {
    final fn = _dbInvoke;
    if (fn == null) {
      return {'ok': false, 'result': null, 'error': 'zt_core_db_invoke unavailable'};
    }
    final payload = <String, dynamic>{
      'method': method,
      if (args != null) 'args': args,
    };
    final ptr = jsonEncode(payload).toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), 'zt_core_db_invoke');
    } finally {
      calloc.free(ptr);
    }
  }

  /// WebDAV 能力探测（`zt_core_webdav_list_audio` / `zt_core_webdav_cache_audio`）。
  bool get supportsWebdav => _webdavList != null && _webdavCache != null;

  /// 列出 WebDAV 音频文件。入参 `{url, username, password}`；同步阻塞（≤15s），
  /// 请放到 `Isolate.run` 调用。返回 `{ok, tracks, error}`。
  Map<String, dynamic> webdavListAudio(Map<String, dynamic> request) {
    final fn = _webdavList;
    if (fn == null) {
      return {'ok': false, 'tracks': const <Object?>[], 'error': 'zt_core_webdav_list_audio unavailable'};
    }
    final ptr = jsonEncode(request).toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), 'zt_core_webdav_list_audio');
    } finally {
      calloc.free(ptr);
    }
  }

  /// 下载并缓存 WebDAV 音频。入参 `{url, baseUrl, username, password, cacheDir}`；
  /// 同步阻塞（长下载可达数百秒），必须在后台 isolate 调用。返回 `{ok, path, mime, cached, size, error}`。
  Map<String, dynamic> webdavCacheAudio(Map<String, dynamic> request) {
    final fn = _webdavCache;
    if (fn == null) {
      return {
        'ok': false,
        'path': null,
        'mime': null,
        'cached': false,
        'size': 0,
        'error': 'zt_core_webdav_cache_audio unavailable',
      };
    }
    final ptr = jsonEncode(request).toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), 'zt_core_webdav_cache_audio');
    } finally {
      calloc.free(ptr);
    }
  }

  Map<String, dynamic> _callJsonOneArg(
    _DbOneArgDart? fn,
    String symbol,
    Map<String, dynamic>? request,
  ) {
    if (fn == null) return {'ok': false, 'error': '$symbol unavailable'};
    final ptr = (request == null ? jsonEncode(<String, dynamic>{}) : jsonEncode(request))
        .toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), symbol);
    } finally {
      calloc.free(ptr);
    }
  }

  Map<String, dynamic> _callJsonNoArg(_DbNoArgDart? fn, String symbol) {
    if (fn == null) return {'ok': false, 'error': '$symbol unavailable'};
    return _decodeOrError(fn(), symbol);
  }

  /// 媒体会话 / 同步 / Nagi 桥能力探测。
  bool get supportsMedia => _mediaSnapshot != null && _mediaMetadataUpdate != null;
  bool get supportsSync => _syncFlush != null && _syncSetSession != null;
  bool get supportsNagi => _nagiEnabled != null;

  /// 原生媒体会话（对照 media_metadata/media_playback 命令）。
  Map<String, dynamic> mediaMetadataUpdate(Map<String, dynamic> metadata) =>
      _callJsonOneArg(_mediaMetadataUpdate, 'zt_core_media_metadata_update', metadata);

  Map<String, dynamic> mediaPlaybackUpdate(Map<String, dynamic> playback) =>
      _callJsonOneArg(_mediaPlaybackUpdate, 'zt_core_media_playback_update', playback);

  Map<String, dynamic> mediaSnapshot() =>
      _callJsonNoArg(_mediaSnapshot, 'zt_core_media_snapshot');

  Map<String, dynamic> mediaReset() =>
      _callJsonNoArg(_mediaReset, 'zt_core_media_reset');

  /// 待取走的媒体按键动作（对照 pending_action / pollPendingAction）。
  Map<String, dynamic> pendingActionPush(Map<String, dynamic> request) =>
      _callJsonOneArg(_pendingPush, 'zt_core_pending_action_push', request);

  Map<String, dynamic> pendingActionPoll() =>
      _callJsonNoArg(_pendingPoll, 'zt_core_pending_action_poll');

  Map<String, dynamic> pendingActionClear() =>
      _callJsonNoArg(_pendingClear, 'zt_core_pending_action_clear');

  /// Nagi 歌词面板本地文件桥（对照 nagi_bridge 命令）。
  bool nagiBridgeEnabled() {
    final fn = _nagiEnabled;
    if (fn == null) return false;
    return fn() != 0;
  }

  Map<String, dynamic> nagiBridgePublish(Map<String, dynamic> request) =>
      _callJsonOneArg(_nagiPublish, 'zt_core_nagi_bridge_publish', request);

  Map<String, dynamic> nagiBridgePayload(Map<String, dynamic> request) =>
      _callJsonOneArg(_nagiPayload, 'zt_core_nagi_bridge_payload', request);

  /// PocketBase 同步会话（只存 Rust 内存，token 不落盘）。入参 `{base, token, userId}`；
  /// token/userId 任一为空即清空会话。返回 `{ok, active}`。
  Map<String, dynamic> syncSetSession(Map<String, dynamic> session) =>
      _callJsonOneArg(_syncSetSession, 'zt_core_sync_set_session', session);

  Map<String, dynamic> syncClearSession() =>
      _callJsonNoArg(_syncClearSession, 'zt_core_sync_clear_session');

  /// 本地同步状态（不访问网络）：`{ok, active, pending, lastSyncAt}`。
  Map<String, dynamic> syncStatus(int userId) {
    final fn = _syncStatus;
    if (fn == null) {
      return {'ok': false, 'active': false, 'pending': 0, 'lastSyncAt': 0, 'error': 'zt_core_sync_status unavailable'};
    }
    return _decodeOrError(fn(userId), 'zt_core_sync_status');
  }

  /// 推送 outbox 并增量拉取（同步阻塞，单请求上限 15s，请放到 worker isolate）。
  /// 入参 `{userId, limit, pull, nowMs}`；返回 `{ok, result, error?, code?}`。
  Map<String, dynamic> syncFlush(Map<String, dynamic> request) =>
      _callJsonOneArg(_syncFlush, 'zt_core_sync_flush', request);

  /// 登录 ZT 同步账号（PocketBase `auth-with-password`，同步阻塞，单请求上限 15s，
  /// 请放到 worker isolate）。入参 `{base?, email, password}`；
  /// 成功 `{ok: true, token, record: {id, email, name?}}`，失败 `{ok: false, error, code}`。
  /// 不写同步会话，成功后由 Dart 侧调 [syncSetSession]。
  Map<String, dynamic> syncLogin(Map<String, dynamic> request) =>
      _callJsonOneArg(_syncLogin, 'zt_core_sync_login', request);

  /// 用一次性邀请码注册 ZT 同步账号（PocketBase `users/records`，同步阻塞）。
  /// 入参 `{base?, email, password, inviteCode, name?}`；
  /// 成功 `{ok: true, record: {id, email, name?}}`，失败 `{ok: false, error, code}`。
  /// 不写同步会话。
  Map<String, dynamic> syncRegister(Map<String, dynamic> request) =>
      _callJsonOneArg(_syncRegister, 'zt_core_sync_register', request);

  /// B 站模块能力探测。
  bool get supportsBili => _biliInvoke != null && _biliParseBvid != null;

  /// 调用 Rust 核的 B 站分发（35 个方法：WBI 签名、链接解析、URL 闸门、响应映射、表单构造）。
  Map<String, dynamic> biliInvoke(String method, {Map<String, dynamic>? args}) {
    final fn = _biliInvoke;
    if (fn == null) {
      return {'ok': false, 'result': null, 'error': 'zt_core_bili_invoke unavailable'};
    }
    final payload = <String, dynamic>{
      'method': method,
      if (args != null) 'args': args,
    };
    final ptr = jsonEncode(payload).toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), 'zt_core_bili_invoke');
    } finally {
      calloc.free(ptr);
    }
  }

  /// 签名热路径：入参 `{params, mixinKey|image+sub, wts?}`。
  Map<String, dynamic> biliWbiSign(Map<String, dynamic> request) =>
      _callJsonOneArg(_biliWbiSign, 'zt_core_bili_wbi_sign', request);

  /// 解析用户粘贴文本中的 BV 号/短链/分 P。
  Map<String, dynamic> biliParseBvid(String input) {
    final fn = _biliParseBvid;
    if (fn == null) return {'ok': false, 'error': 'zt_core_bili_parse_bvid unavailable'};
    final ptr = input.toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), 'zt_core_bili_parse_bvid');
    } finally {
      calloc.free(ptr);
    }
  }

  /// B 站本地音频代理能力探测。
  bool get supportsBiliAudio => _biliAudioRegister != null && _biliAudioStatus != null;

  /// 注册音轨镜像组并返回本机代理 URL；入参 `{urls, rendition?, bvid?, cid?, group?, token?, index?}`。
  Map<String, dynamic> biliAudioRegister(Map<String, dynamic> request) =>
      _callJsonOneArg(_biliAudioRegister, 'zt_core_bili_audio_register', request);

  /// 注销音轨：`{token}` / `{tokens: [...]}` / `{group}`。
  Map<String, dynamic> biliAudioUnregister(Map<String, dynamic> request) =>
      _callJsonOneArg(_biliAudioUnregister, 'zt_core_bili_audio_unregister', request);

  Map<String, dynamic> biliAudioStart({int port = 0}) =>
      _callJsonOneArg(_biliAudioStart, 'zt_core_bili_audio_start', {'port': port});

  Map<String, dynamic> biliAudioStop() =>
      _callJsonOneArg(_biliAudioStop, 'zt_core_bili_audio_stop', const <String, dynamic>{});

  Map<String, dynamic> biliAudioStatus() =>
      _callJsonOneArg(_biliAudioStatus, 'zt_core_bili_audio_status', const <String, dynamic>{});

  /// 音源 Provider 契约/注册表/归一化能力探测。
  bool get supportsSources => _sourcesInvoke != null;

  /// 调用 Rust 核的 sources 分发（list_providers / provider_caps /
  /// default_provider / normalize_track / same_track / parse_track_key /
  /// netease_encrypt）。
  Map<String, dynamic> sourcesInvoke(String method, {Map<String, dynamic>? args}) {
    final fn = _sourcesInvoke;
    if (fn == null) {
      return {'ok': false, 'result': null, 'error': 'zt_core_sources_invoke unavailable'};
    }
    final payload = <String, dynamic>{
      'method': method,
      if (args != null) 'args': args,
    };
    final ptr = jsonEncode(payload).toNativeUtf8();
    try {
      return _decodeOrError(fn(ptr), 'zt_core_sources_invoke');
    } finally {
      calloc.free(ptr);
    }
  }

  bool hostAllowed(String host) {
    final ptr = host.toNativeUtf8();
    try {
      return _hostAllowed(ptr) != 0;
    } finally {
      calloc.free(ptr);
    }
  }
}
