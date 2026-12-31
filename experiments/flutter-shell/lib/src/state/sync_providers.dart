import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/zt_core.dart';
import '../services/sync_scheduler.dart';

/// 本地 SQLite `local_users.id` 的演示值；账号 uid 为空或非纯数字时回退用它。
const int demoLocalUserId = 1;

/// 真实同步是否可用：Rust 核已加载且暴露同步符号。
///
/// 不可用时同步设置页保持本地演示行为；测试里可用 `overrideWithValue` 切换。
final syncEnabledProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsSync == true,
);

/// 同步调度器：默认用 [createDefaultSyncScheduler]，随 Provider 销毁释放；
/// 测试可 override 注入假后端的调度器。
final syncSchedulerProvider = Provider<SyncScheduler>((ref) {
  final SyncScheduler scheduler = createDefaultSyncScheduler();
  ref.onDispose(scheduler.dispose);
  return scheduler;
});
