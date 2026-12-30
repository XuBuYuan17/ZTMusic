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
            lib.lookupFunction<_StringFreeNative, _StringFreeDart>('zt_core_string_free');

  final _AbiVersionDart _abiVersion;
  final _VersionDart _version;
  final _HostAllowedDart _hostAllowed;
  final _StringFreeDart _stringFree;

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

  bool hostAllowed(String host) {
    final ptr = host.toNativeUtf8();
    try {
      return _hostAllowed(ptr) != 0;
    } finally {
      calloc.free(ptr);
    }
  }
}
