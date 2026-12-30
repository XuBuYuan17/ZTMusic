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

  _ApiRequestDart? _lookupApiRequest() {
    try {
      return _lib.lookupFunction<_ApiRequestNative, _ApiRequestDart>('zt_core_api_request');
    } catch (_) {
      return null;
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

  bool hostAllowed(String host) {
    final ptr = host.toNativeUtf8();
    try {
      return _hostAllowed(ptr) != 0;
    } finally {
      calloc.free(ptr);
    }
  }
}
