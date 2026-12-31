import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../native/zt_core.dart';
import '../state/account_providers.dart';

/// 启动引导所需的最小 Rust 核能力抽象。
///
/// 生产环境由 [ZtBootstrapCore] 包装 [ZtCore]；单测可直接实现本接口。
abstract class DbBootstrap {
  bool get supportsDb;
  bool get supportsApiRequest;
  Map<String, dynamic> dbOpen(String path);
}

/// 把 [ZtCore] 适配成 [DbBootstrap]。
class ZtBootstrapCore implements DbBootstrap {
  const ZtBootstrapCore(this.core);

  final ZtCore core;

  @override
  bool get supportsDb => core.supportsDb;

  @override
  bool get supportsApiRequest => core.supportsApiRequest;

  @override
  Map<String, dynamic> dbOpen(String path) => core.dbOpen(path);
}

typedef DbPathResolver = Future<String?> Function();
typedef DirectoryEnsurer = Future<void> Function(String dir);

const String zhetingDbFileName = 'zheting.db';
const String memoryDbPath = ':memory:';

String _cleanDir(String dir) {
  String trimmed = dir.trim();
  while (trimmed.length > 1 &&
      (trimmed.endsWith('/') || trimmed.endsWith('\\'))) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  return trimmed;
}

/// 把应用数据目录解析成 SQLite 文件路径；空目录返回裸文件名。
String resolveDbPath(String dir) {
  final String cleaned = _cleanDir(dir);
  if (cleaned.isEmpty) return zhetingDbFileName;
  return '$cleaned${Platform.pathSeparator}$zhetingDbFileName';
}

Future<String?> _defaultDbPathResolver() async {
  final Directory dir = await getApplicationSupportDirectory();
  return dir.path;
}

Future<void> _defaultEnsureDirectory(String dir) async {
  await Directory(dir).create(recursive: true);
}

/// 应用启动引导：打开 Rust 核 SQLite 数据库并恢复账号会话。
///
/// 无核、核不支持 DB、取目录失败或任何异常都只打日志，不阻塞启动。
Future<void> bootstrapApp(
  ProviderContainer container, {
  ZtCore? core,
  DbBootstrap? db,
  DbPathResolver? dbPathResolver,
  DirectoryEnsurer? ensureDirectory,
}) async {
  try {
    final DbBootstrap? target = db ?? _fromCore(core ?? ZtCore.maybe);
    if (target == null || !target.supportsDb) {
      debugPrint('[bootstrap] Rust core db unavailable, skip bootstrap');
      return;
    }

    final bool ready = await _openDatabase(
      target,
      dbPathResolver ?? _defaultDbPathResolver,
      ensureDirectory ?? _defaultEnsureDirectory,
    );
    if (!ready) {
      debugPrint('[bootstrap] database unavailable, skip session restore');
      return;
    }

    await container.read(accountProvider.notifier).loadSession();
    final AccountState state = container.read(accountProvider);
    debugPrint('[bootstrap] session restored: loggedIn=${state.loggedIn}');
    if (state.loggedIn && target.supportsApiRequest) {
      unawaited(_refreshAccount(container.read(accountProvider.notifier)));
    }
  } catch (e, st) {
    debugPrint('[bootstrap] failed: $e\n$st');
  }
}

DbBootstrap? _fromCore(ZtCore? core) {
  return core == null ? null : ZtBootstrapCore(core);
}

Future<bool> _openDatabase(
  DbBootstrap target,
  DbPathResolver resolve,
  DirectoryEnsurer ensureDir,
) async {
  String? dir;
  try {
    dir = await resolve();
  } catch (e) {
    debugPrint('[bootstrap] resolve db dir failed: $e');
  }

  if (dir != null && dir.trim().isNotEmpty) {
    final String cleanDir = _cleanDir(dir);
    final String path = resolveDbPath(cleanDir);
    try {
      await ensureDir(cleanDir);
      final Map<String, dynamic> result = target.dbOpen(path);
      debugPrint('[bootstrap] dbOpen($path) -> $result');
      if (result['ok'] == true) return true;
    } catch (e) {
      debugPrint('[bootstrap] dbOpen($path) failed: $e');
    }
  } else {
    debugPrint('[bootstrap] db dir unavailable, falling back to memory');
  }

  try {
    final Map<String, dynamic> result = target.dbOpen(memoryDbPath);
    debugPrint('[bootstrap] dbOpen($memoryDbPath) -> $result');
    return result['ok'] == true;
  } catch (e) {
    debugPrint('[bootstrap] dbOpen($memoryDbPath) failed: $e');
    return false;
  }
}

Future<void> _refreshAccount(AccountController controller) async {
  try {
    await controller.refresh();
  } catch (e) {
    debugPrint('[bootstrap] account refresh failed: $e');
  }
}
