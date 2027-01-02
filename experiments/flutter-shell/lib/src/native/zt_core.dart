/// Rust 核 FFI 门面：IO/移动平台走 `dart:ffi`，Web 端换成「核未加载」占位实现。
export 'zt_core_stub.dart' if (dart.library.io) 'zt_core_io.dart';
