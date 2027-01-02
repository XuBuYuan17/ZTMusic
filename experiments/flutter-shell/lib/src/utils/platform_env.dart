/// 平台环境探测：Web 构建没有 `dart:io`，按 `dart.library.io` 条件导出。
export 'platform_env_stub.dart' if (dart.library.io) 'platform_env_io.dart';
