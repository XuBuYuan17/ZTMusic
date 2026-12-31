import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/settings/data_settings_page.dart';
import 'package:zt_flutter_exp/src/state/sync_account_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

typedef _Handler = Map<String, dynamic> Function(Map<String, dynamic> request);

class _FakeAuthClient implements SyncAuthClient {
  final List<Map<String, dynamic>> loginRequests = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> registerRequests = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> setSessionRequests = <Map<String, dynamic>>[];
  int clearSessionCalls = 0;

  _Handler? onLogin;
  _Handler? onRegister;
  _Handler? onSetSession;
  Completer<Map<String, dynamic>>? loginGate;

  @override
  Future<Map<String, dynamic>> login(Map<String, dynamic> request) async {
    loginRequests.add(Map<String, dynamic>.of(request));
    final Completer<Map<String, dynamic>>? gate = loginGate;
    if (gate != null) return gate.future;
    final _Handler? handler = onLogin;
    if (handler != null) return handler(request);
    return <String, dynamic>{'ok': false, 'error': 'login not configured', 'code': 'remote'};
  }

  @override
  Future<Map<String, dynamic>> register(Map<String, dynamic> request) async {
    registerRequests.add(Map<String, dynamic>.of(request));
    final _Handler? handler = onRegister;
    if (handler != null) return handler(request);
    return <String, dynamic>{'ok': false, 'error': 'register not configured', 'code': 'remote'};
  }

  @override
  Future<Map<String, dynamic>> setSession(Map<String, dynamic> session) async {
    setSessionRequests.add(Map<String, dynamic>.of(session));
    final _Handler? handler = onSetSession;
    if (handler != null) return handler(session);
    return <String, dynamic>{'ok': true, 'active': true};
  }

  @override
  Future<Map<String, dynamic>> clearSession() async {
    clearSessionCalls += 1;
    return <String, dynamic>{'ok': true};
  }
}

ProviderContainer _container({required bool available, required _FakeAuthClient client}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      syncAccountAvailableProvider.overrideWithValue(available),
      syncAuthClientProvider.overrideWithValue(client),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Widget _wrapPage({required bool available, required _FakeAuthClient client}) {
  return ProviderScope(
    overrides: <Override>[
      syncAccountAvailableProvider.overrideWithValue(available),
      syncAuthClientProvider.overrideWithValue(client),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: DataSettingsPage()),
    ),
  );
}

void main() {
  group('SyncAccountController', () {
    test('不可用时 login/register 返回 false 且不调用客户端，logout 不抛', () async {
      final _FakeAuthClient client = _FakeAuthClient();
      final ProviderContainer container = _container(available: false, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);

      expect(await controller.login(email: 'a@b.com', password: 'secret123'), isFalse);
      expect(container.read(syncAccountProvider).error, syncAccountUnavailableError);
      expect(
        await controller.register(email: 'a@b.com', password: 'secret123', inviteCode: 'INV-123456'),
        isFalse,
      );
      expect(container.read(syncAccountProvider).error, syncAccountUnavailableError);
      await controller.logout();

      expect(client.loginRequests, isEmpty);
      expect(client.registerRequests, isEmpty);
      expect(client.setSessionRequests, isEmpty);
      expect(client.clearSessionCalls, 0);
      final SyncAccountState state = container.read(syncAccountProvider);
      expect(state.loggedIn, isFalse);
      expect(state.busy, isFalse);
      expect(state.loading, isFalse);
    });

    test('login 成功：传参正确、写入同步会话并更新状态', () async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onLogin = ((_) => <String, dynamic>{
              'ok': true,
              'token': 'tok-1',
              'record': <String, dynamic>{'id': 'rec-1', 'email': 'a@b.com', 'name': '小明'},
            })
        ..onSetSession = ((_) => <String, dynamic>{'ok': true, 'active': true});
      final ProviderContainer container = _container(available: true, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);

      final bool ok = await controller.login(email: ' a@b.com ', password: 'secret123');

      expect(ok, isTrue);
      expect(client.loginRequests, <Map<String, dynamic>>[
        <String, dynamic>{'base': defaultSyncBase, 'email': 'a@b.com', 'password': 'secret123'},
      ]);
      expect(client.setSessionRequests, <Map<String, dynamic>>[
        <String, dynamic>{'base': defaultSyncBase, 'token': 'tok-1', 'userId': 'rec-1'},
      ]);
      final SyncAccountState state = container.read(syncAccountProvider);
      expect(state.loggedIn, isTrue);
      expect(state.email, 'a@b.com');
      expect(state.recordId, 'rec-1');
      expect(state.error, '');
      expect(state.busy, isFalse);
      expect(state.loading, isFalse);
    });

    test('login 支持自定义 base，空白 base 回退默认地址；登录中置 busy/loading 并拒绝重入', () async {
      final _FakeAuthClient client = _FakeAuthClient();
      final Completer<Map<String, dynamic>> gate = Completer<Map<String, dynamic>>();
      client.loginGate = gate;
      final ProviderContainer container = _container(available: true, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);

      final Future<bool> pending =
          controller.login(email: 'a@b.com', password: 'secret123', base: 'https://sync.test/');
      await Future<void>.delayed(Duration.zero);
      final SyncAccountState inFlight = container.read(syncAccountProvider);
      expect(inFlight.busy, isTrue);
      expect(inFlight.loading, isTrue);
      expect(
        await controller.login(email: 'a@b.com', password: 'secret123'),
        isFalse,
        reason: 'busy 时重入直接拒绝',
      );
      expect(client.loginRequests.length, 1);
      expect(client.loginRequests.single['base'], 'https://sync.test/');

      gate.complete(<String, dynamic>{
        'ok': true,
        'token': 'tok-2',
        'record': <String, dynamic>{'id': 'rec-2', 'email': 'a@b.com'},
      });
      expect(await pending, isTrue);
      expect(
        client.setSessionRequests.single,
        <String, dynamic>{'base': 'https://sync.test/', 'token': 'tok-2', 'userId': 'rec-2'},
      );
      expect(container.read(syncAccountProvider).busy, isFalse);

      // 空白 base 走默认地址
      client.loginGate = null;
      client.onLogin = ((_) => <String, dynamic>{
            'ok': true,
            'token': 'tok-3',
            'record': <String, dynamic>{'id': 'rec-3', 'email': 'c@d.com'},
          });
      expect(await controller.login(email: 'c@d.com', password: 'secret123', base: '  '), isTrue);
      expect(client.loginRequests.last['base'], defaultSyncBase);
    });

    test('login 失败：记录 error、不写会话、状态保持未登录', () async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onLogin = ((_) => <String, dynamic>{
              'ok': false,
              'error': '邮箱或密码不正确',
              'code': 'auth',
            });
      final ProviderContainer container = _container(available: true, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);

      expect(await controller.login(email: 'a@b.com', password: 'wrong'), isFalse);
      expect(client.setSessionRequests, isEmpty);
      expect(client.clearSessionCalls, 0);
      final SyncAccountState state = container.read(syncAccountProvider);
      expect(state.error, '邮箱或密码不正确');
      expect(state.loggedIn, isFalse);
      expect(state.busy, isFalse);
      expect(state.loading, isFalse);

      controller.clearError();
      expect(container.read(syncAccountProvider).error, '');
    });

    test('login 返回缺少 token/record 或抛异常都不抛给调用方', () async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onLogin = ((_) => <String, dynamic>{
              'ok': true,
              'record': <String, dynamic>{'id': 'rec-1', 'email': 'a@b.com'},
            });
      final ProviderContainer container = _container(available: true, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);

      expect(await controller.login(email: 'a@b.com', password: 'secret123'), isFalse);
      expect(container.read(syncAccountProvider).error, contains('缺少会话信息'));
      expect(client.setSessionRequests, isEmpty);

      client.onLogin = ((_) => throw StateError('network boom'));
      expect(await controller.login(email: 'a@b.com', password: 'secret123'), isFalse);
      expect(container.read(syncAccountProvider).error, contains('network boom'));
      expect(container.read(syncAccountProvider).busy, isFalse);
    });

    test('login 成功但 setSession 失败：返回 false、不进入已登录', () async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onLogin = ((_) => <String, dynamic>{
              'ok': true,
              'token': 'tok-1',
              'record': <String, dynamic>{'id': 'rec-1', 'email': 'a@b.com'},
            })
        ..onSetSession = ((_) => <String, dynamic>{'ok': false, 'error': 'session failed'});
      final ProviderContainer container = _container(available: true, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);

      expect(await controller.login(email: 'a@b.com', password: 'secret123'), isFalse);
      final SyncAccountState state = container.read(syncAccountProvider);
      expect(state.loggedIn, isFalse);
      expect(state.error, 'session failed');
      expect(state.busy, isFalse);
    });

    test('register 成功但未返回 token：不写会话、保持未登录并记下账号', () async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onRegister = ((_) => <String, dynamic>{
              'ok': true,
              'record': <String, dynamic>{'id': 'rec-2', 'email': 'new@b.com'},
            });
      final ProviderContainer container = _container(available: true, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);

      final bool ok = await controller.register(
        email: ' new@b.com ',
        password: 'secret123',
        inviteCode: ' ABCD-1234 ',
        base: 'https://sync.test',
      );

      expect(ok, isTrue);
      expect(client.registerRequests, <Map<String, dynamic>>[
        <String, dynamic>{
          'base': 'https://sync.test',
          'email': 'new@b.com',
          'password': 'secret123',
          'inviteCode': 'ABCD-1234',
        },
      ]);
      expect(client.setSessionRequests, isEmpty);
      final SyncAccountState state = container.read(syncAccountProvider);
      expect(state.loggedIn, isFalse);
      expect(state.email, 'new@b.com');
      expect(state.recordId, 'rec-2');
      expect(state.error, '');
      expect(state.busy, isFalse);
    });

    test('register 返回 token 时顺手写入会话并登录', () async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onRegister = ((_) => <String, dynamic>{
              'ok': true,
              'token': 'tok-reg',
              'record': <String, dynamic>{'id': 'rec-3', 'email': 'reg@b.com'},
            });
      final ProviderContainer container = _container(available: true, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);

      expect(
        await controller.register(email: 'reg@b.com', password: 'secret123', inviteCode: 'INV-1'),
        isTrue,
      );
      expect(client.setSessionRequests, <Map<String, dynamic>>[
        <String, dynamic>{'base': defaultSyncBase, 'token': 'tok-reg', 'userId': 'rec-3'},
      ]);
      final SyncAccountState state = container.read(syncAccountProvider);
      expect(state.loggedIn, isTrue);
      expect(state.email, 'reg@b.com');
      expect(state.recordId, 'rec-3');
    });

    test('register 失败：记录服务端 error、不写会话', () async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onRegister = ((_) => <String, dynamic>{
              'ok': false,
              'error': '邀请码已被使用',
              'code': 'bad_request',
            });
      final ProviderContainer container = _container(available: true, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);

      expect(
        await controller.register(email: 'a@b.com', password: 'secret123', inviteCode: 'INV-1'),
        isFalse,
      );
      expect(client.setSessionRequests, isEmpty);
      final SyncAccountState state = container.read(syncAccountProvider);
      expect(state.loggedIn, isFalse);
      expect(state.error, '邀请码已被使用');
      expect(state.busy, isFalse);
      expect(state.loading, isFalse);
    });

    test('logout 清同步会话并重置状态', () async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onLogin = ((_) => <String, dynamic>{
              'ok': true,
              'token': 'tok-1',
              'record': <String, dynamic>{'id': 'rec-1', 'email': 'a@b.com'},
            });
      final ProviderContainer container = _container(available: true, client: client);
      final SyncAccountController controller = container.read(syncAccountProvider.notifier);
      expect(await controller.login(email: 'a@b.com', password: 'secret123'), isTrue);
      expect(container.read(syncAccountProvider).loggedIn, isTrue);

      await controller.logout();

      expect(client.clearSessionCalls, 1);
      final SyncAccountState state = container.read(syncAccountProvider);
      expect(state.loggedIn, isFalse);
      expect(state.email, '');
      expect(state.recordId, '');
      expect(state.error, '');
      expect(state.busy, isFalse);
      expect(state.loading, isFalse);
    });
  });

  group('ZtCoreSyncAuthClient', () {
    test('核不可用时各方法返回 ok:false 且不抛', () async {
      final ZtCoreSyncAuthClient client = ZtCoreSyncAuthClient(coreProvider: () => null);
      for (final Map<String, dynamic> reply in <Map<String, dynamic>>[
        await client.login(<String, dynamic>{'email': 'a@b.com', 'password': 'x'}),
        await client.register(<String, dynamic>{
          'email': 'a@b.com',
          'password': 'x',
          'inviteCode': 'INV-1',
        }),
        await client.setSession(<String, dynamic>{'base': defaultSyncBase, 'token': 't', 'userId': 'u'}),
        await client.clearSession(),
      ]) {
        expect(reply['ok'], isFalse);
        expect(reply['code'], 'unavailable');
      }
    });
  });

  group('DataSettingsPage', () {
    testWidgets('账号能力不可用时保持演示行为：演示账号与演示退出', (tester) async {
      final Size originalSize = tester.view.physicalSize;
      final double originalRatio = tester.view.devicePixelRatio;
      addTearDown(() {
        tester.view.physicalSize = originalSize;
        tester.view.devicePixelRatio = originalRatio;
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(1000, 2400);
      final _FakeAuthClient client = _FakeAuthClient();
      await tester.pumpWidget(_wrapPage(available: false, client: client));
      await tester.pump();

      expect(find.text('zt@demo.local'), findsOneWidget);
      expect(find.text('演示账号 · 已登录'), findsOneWidget);
      expect(
        find.text('账号、同步与数据操作均为演示占位：表单只在本机校验，不会连接同步服务或网易云账号。'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('退出登录'));
      await tester.tap(find.text('退出登录'));
      await tester.pumpAndSettle();
      expect(find.text('确认'), findsOneWidget);
      await tester.tap(find.text('确认'));
      await tester.pump();
      await tester.pump();
      expect(find.text('登录 ZT 账户'), findsOneWidget);
      expect(find.text('已退出 ZT 账户（演示）'), findsOneWidget);
      expect(client.loginRequests, isEmpty);
      expect(client.clearSessionCalls, 0);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    });

    testWidgets('同步账号可用时登录成功：显示已登录邮箱并写入会话', (tester) async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onLogin = ((_) => <String, dynamic>{
              'ok': true,
              'token': 'tok-1',
              'record': <String, dynamic>{'id': 'u1', 'email': 'user@example.com'},
            });
      await tester.pumpWidget(_wrapPage(available: true, client: client));
      await tester.pump();

      expect(find.text('zt@demo.local'), findsNothing);
      expect(find.text('登录 ZT 账户'), findsOneWidget);

      final Finder fields = find.byType(TextField);
      expect(fields, findsNWidgets(3), reason: '同步服务器、邮箱、密码');
      await tester.enterText(fields.at(0), defaultSyncBase);
      await tester.enterText(fields.at(1), 'user@example.com');
      await tester.enterText(fields.at(2), 'secret123');
      await tester.ensureVisible(find.text('登录 ZT 账户'));
      await tester.tap(find.text('登录 ZT 账户'));
      await tester.pump();
      await tester.pump();

      expect(client.loginRequests.single['base'], defaultSyncBase);
      expect(client.loginRequests.single['email'], 'user@example.com');
      expect(client.loginRequests.single['password'], 'secret123');
      expect(client.setSessionRequests.single, <String, dynamic>{
        'base': defaultSyncBase,
        'token': 'tok-1',
        'userId': 'u1',
      });
      expect(find.text('user@example.com'), findsOneWidget);
      expect(find.text('ZT 账户 · 已登录'), findsOneWidget);
      expect(find.text('已登录 user@example.com'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    });

    testWidgets('同步账号可用时登录失败：显示行内错误且不写会话', (tester) async {
      final _FakeAuthClient client = _FakeAuthClient()
        ..onLogin = ((_) => <String, dynamic>{
              'ok': false,
              'error': '邮箱或密码不正确',
              'code': 'auth',
            });
      await tester.pumpWidget(_wrapPage(available: true, client: client));
      await tester.pump();

      final Finder fields = find.byType(TextField);
      await tester.enterText(fields.at(1), 'user@example.com');
      await tester.enterText(fields.at(2), 'wrong-password');
      await tester.ensureVisible(find.text('登录 ZT 账户'));
      await tester.tap(find.text('登录 ZT 账户'));
      await tester.pump();
      await tester.pump();

      expect(find.text('邮箱或密码不正确'), findsOneWidget);
      expect(find.text('ZT 账户 · 已登录'), findsNothing);
      expect(find.text('登录 ZT 账户'), findsOneWidget);
      expect(client.setSessionRequests, isEmpty);
      expect(find.text('zt@demo.local'), findsNothing);
    });
  });
}
