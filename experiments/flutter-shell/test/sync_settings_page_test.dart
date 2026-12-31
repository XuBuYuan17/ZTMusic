import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/settings/settings_kit.dart';
import 'package:zt_flutter_exp/src/features/settings/sync_settings_page.dart';
import 'package:zt_flutter_exp/src/services/sync_scheduler.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/sync_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

class _FakeSyncBackend implements SyncBackend {
  final List<Map<String, dynamic>> flushRequests = <Map<String, dynamic>>[];
  final List<int> statusRequests = <int>[];

  Map<String, dynamic> Function(Map<String, dynamic> request)? onFlush;
  Map<String, dynamic> Function(int userId)? onStatus;
  Completer<Map<String, dynamic>>? flushGate;

  @override
  Future<Map<String, dynamic>> flush(Map<String, dynamic> request) async {
    flushRequests.add(request);
    final Completer<Map<String, dynamic>>? gate = flushGate;
    if (gate != null) return gate.future;
    final Map<String, dynamic> Function(Map<String, dynamic> request)? handler = onFlush;
    if (handler != null) return handler(request);
    return _okFlush();
  }

  @override
  Future<Map<String, dynamic>> status(int userId) async {
    statusRequests.add(userId);
    final Map<String, dynamic> Function(int userId)? handler = onStatus;
    if (handler != null) return handler(userId);
    return <String, dynamic>{
      'ok': true,
      'active': false,
      'pending': 0,
      'lastSyncAt': 0,
    };
  }

  @override
  Future<Map<String, dynamic>> setSession(Map<String, dynamic> session) async {
    return <String, dynamic>{'ok': true, 'active': true};
  }

  @override
  Future<Map<String, dynamic>> clearSession() async {
    return <String, dynamic>{'ok': true};
  }
}

Map<String, dynamic> _okFlush({
  int pushed = 0,
  int pulled = 0,
  int pending = 0,
  int lastSyncAt = 0,
}) {
  return <String, dynamic>{
    'ok': true,
    'result': <String, dynamic>{
      'pushed': pushed,
      'pulled': pulled,
      'pending': pending,
      'lastSyncAt': lastSyncAt,
    },
  };
}

class _FixedAccountController extends AccountController {
  _FixedAccountController(this.initial);

  final AccountState initial;

  @override
  AccountState build() => initial;
}

SyncScheduler _newScheduler(_FakeSyncBackend backend) {
  final SyncScheduler scheduler = SyncScheduler(backend: backend);
  addTearDown(scheduler.dispose);
  return scheduler;
}

Widget _wrap({
  required bool enabled,
  SyncScheduler? scheduler,
  AccountState? account,
}) {
  return ProviderScope(
    overrides: <Override>[
      syncEnabledProvider.overrideWithValue(enabled),
      if (scheduler != null) syncSchedulerProvider.overrideWithValue(scheduler),
      if (account != null)
        accountProvider.overrideWith(() => _FixedAccountController(account)),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: SyncSettingsPage()),
    ),
  );
}

void main() {
  testWidgets('同步不可用时保持本地演示：点击立即同步 2 秒后变已完成', (tester) async {
    await tester.pumpWidget(_wrap(enabled: false));
    await tester.pump();

    expect(find.text('sync@demo'), findsOneWidget);
    expect(find.text('立即同步'), findsOneWidget);
    expect(find.text('上次同步 2 分钟前'), findsOneWidget);

    await tester.tap(find.text('立即同步'));
    await tester.pump();
    expect(find.text('同步中…'), findsOneWidget);
    expect(find.text('正在同步…'), findsOneWidget);
    expect(find.text('已完成'), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('已完成'), findsOneWidget);
    expect(find.text('上次同步 刚刚'), findsOneWidget);
    expect(find.text('同步中…'), findsNothing);
  });

  testWidgets('演示同步计时器在页面销毁时取消', (tester) async {
    await tester.pumpWidget(_wrap(enabled: false));
    await tester.pump();

    await tester.tap(find.text('立即同步'));
    await tester.pump();
    expect(find.text('同步中…'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('不可用时账号已登录也显示真实昵称与 UID', (tester) async {
    await tester.pumpWidget(_wrap(
      enabled: false,
      account: const AccountState(loggedIn: true, uid: '7', nickname: '演示用户'),
    ));
    await tester.pump();

    expect(find.text('演示用户'), findsOneWidget);
    expect(find.text('UID 7'), findsOneWidget);
    expect(find.text('sync@demo'), findsNothing);
    expect(find.text('立即同步'), findsOneWidget);
  });

  testWidgets('同步可用时走真实调度器并展示推送/拉取/待同步与相对时间', (tester) async {
    final _FakeSyncBackend backend = _FakeSyncBackend();
    final SyncScheduler scheduler = _newScheduler(backend);
    final int twoMinutesAgo = DateTime.now()
        .subtract(const Duration(minutes: 2))
        .millisecondsSinceEpoch;
    backend.onFlush = (Map<String, dynamic> request) => _okFlush(
          pushed: 2,
          pulled: 3,
          pending: 1,
          lastSyncAt: twoMinutesAgo,
        );

    await tester.pumpWidget(_wrap(enabled: true, scheduler: scheduler));
    await tester.pump();
    expect(backend.statusRequests, <int>[demoLocalUserId]);
    expect(find.text('sync@demo'), findsOneWidget);
    expect(find.text('立即同步'), findsOneWidget);

    await tester.tap(find.text('立即同步'));
    await tester.pump();
    await tester.pump();

    expect(backend.flushRequests, hasLength(1));
    expect(backend.flushRequests.single['userId'], demoLocalUserId);
    expect(backend.flushRequests.single['limit'], 200);
    expect(backend.flushRequests.single['pull'], isTrue);
    expect(find.textContaining('推送 2'), findsOneWidget);
    expect(find.textContaining('拉取 3'), findsOneWidget);
    expect(find.textContaining('待同步 1 条'), findsOneWidget);
    expect(find.textContaining('上次同步 2 分钟前'), findsOneWidget);
    expect(find.text('已完成'), findsNothing);

    // 真实分支不再启动 2 秒演示计时器。
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('已完成'), findsNothing);
    expect(find.text('立即同步'), findsOneWidget);
  });

  testWidgets('同步进行中按钮显示同步中并禁用，完成后恢复', (tester) async {
    final _FakeSyncBackend backend = _FakeSyncBackend();
    final SyncScheduler scheduler = _newScheduler(backend);
    final Completer<Map<String, dynamic>> gate = Completer<Map<String, dynamic>>();
    backend.flushGate = gate;

    await tester.pumpWidget(_wrap(enabled: true, scheduler: scheduler));
    await tester.pump();

    await tester.tap(find.text('立即同步'));
    await tester.pump();

    expect(find.text('同步中…'), findsOneWidget);
    expect(find.text('正在同步…'), findsOneWidget);
    expect(find.text('立即同步'), findsNothing);
    expect(backend.flushRequests, hasLength(1));

    // 页面里还有设备配对卡的主按钮，这里按「同步中…」文案定位同步按钮。
    final Finder syncButton = find.ancestor(
      of: find.text('同步中…'),
      matching: find.byType(SettingsPrimaryButton),
    );
    final SettingsPrimaryButton button =
        tester.widget<SettingsPrimaryButton>(syncButton);
    expect(button.loading, isTrue);
    expect(button.onPressed, isNull);

    await tester.tap(syncButton);
    await tester.pump();
    expect(backend.flushRequests, hasLength(1), reason: '同步中不应重复触发 flush');

    gate.complete(_okFlush(
      pushed: 4,
      pulled: 5,
      pending: 0,
      lastSyncAt: DateTime.now().millisecondsSinceEpoch,
    ));
    await tester.pump();
    await tester.pump();

    expect(find.text('同步中…'), findsNothing);
    expect(find.text('立即同步'), findsOneWidget);
    expect(find.textContaining('推送 4'), findsOneWidget);
    expect(find.textContaining('拉取 5'), findsOneWidget);
  });

  testWidgets('同步失败（no_session）如实显示错误与重试，重试成功后清除错误', (tester) async {
    final _FakeSyncBackend backend = _FakeSyncBackend();
    final SyncScheduler scheduler = _newScheduler(backend);
    backend.onFlush = (Map<String, dynamic> request) => <String, dynamic>{
          'ok': false,
          'result': null,
          'error': 'no_session',
          'code': 'no_session',
        };

    await tester.pumpWidget(_wrap(enabled: true, scheduler: scheduler));
    await tester.pump();

    await tester.tap(find.text('立即同步'));
    await tester.pump();
    await tester.pump();

    expect(find.text('同步失败：no_session'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('已完成'), findsNothing);
    expect(find.text('立即同步'), findsNothing);

    backend.onFlush = (Map<String, dynamic> request) => _okFlush(
          pushed: 1,
          pulled: 0,
          pending: 0,
          lastSyncAt: DateTime.now().millisecondsSinceEpoch,
        );
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump();

    expect(backend.flushRequests, hasLength(2));
    expect(find.text('同步失败：no_session'), findsNothing);
    expect(find.text('重试'), findsNothing);
    expect(find.textContaining('推送 1'), findsOneWidget);
    expect(find.text('立即同步'), findsOneWidget);
  });

  testWidgets('账号已登录时显示昵称与 UID，并以数字 UID 作为本地 userId', (tester) async {
    final _FakeSyncBackend backend = _FakeSyncBackend();
    final SyncScheduler scheduler = _newScheduler(backend);

    await tester.pumpWidget(_wrap(
      enabled: true,
      scheduler: scheduler,
      account: const AccountState(loggedIn: true, uid: '42', nickname: '云村测试'),
    ));
    await tester.pump();

    expect(find.text('云村测试'), findsOneWidget);
    expect(find.text('UID 42'), findsOneWidget);
    expect(find.text('sync@demo'), findsNothing);
    expect(backend.statusRequests, <int>[42]);

    await tester.tap(find.text('立即同步'));
    await tester.pump();
    await tester.pump();
    expect(backend.flushRequests.single['userId'], 42);
  });

  testWidgets('非数字 UID 回退本地演示 userId，状态中的待同步条数可见', (tester) async {
    final _FakeSyncBackend backend = _FakeSyncBackend();
    final SyncScheduler scheduler = _newScheduler(backend);
    backend.onStatus = (int userId) => <String, dynamic>{
          'ok': true,
          'active': false,
          'pending': 3,
          'lastSyncAt': 0,
        };

    await tester.pumpWidget(_wrap(
      enabled: true,
      scheduler: scheduler,
      account: const AccountState(loggedIn: true, uid: 'abc', nickname: '小哲'),
    ));
    await tester.pump();
    await tester.pump();

    expect(backend.statusRequests, <int>[demoLocalUserId]);
    expect(find.text('待同步 3 条'), findsOneWidget);
    expect(find.text('小哲'), findsOneWidget);
    expect(find.text('UID abc'), findsOneWidget);

    await tester.tap(find.text('立即同步'));
    await tester.pump();
    await tester.pump();
    expect(backend.flushRequests.single['userId'], demoLocalUserId);
  });
}
