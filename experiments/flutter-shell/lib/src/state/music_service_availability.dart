import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/zt_core.dart';

/// 真实 MusicService 是否可用：Rust 核已加载且暴露 `zt_core_api_request`。
///
/// 与 musicServiceProvider 的判定保持一致；搜索页据此决定走真实接口
/// 还是保持本地演示过滤。测试里可用 `overrideWithValue` 切换。
final searchServiceAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);
