import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/app/bootstrap.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';

class _FakeDbCore implements DbBootstrap {
  _FakeDbCore({
    this.supportsDb = true,
    this.supportsApiRequest = false,
    Map<String, dynamic> Function(String path)? onOpen,
  }) : _onOpen = onOpen;

  @override
  final bool supportsDb;

  @override
  final bool supportsApiRequest;

  final Map<String, dynamic> Function(String path)? _onOpen;
  final List<String> openedPaths = <String>[];

  @override
  Map<String, dynamic> dbOpen(String path) {
    openedPaths.add(path);
    final Map<String, dynamic> Function(String path)? fn = _onOpen;
    if (fn == null) return <String, dynamic>{'ok': true};
    return fn(path);
  }
}

class _FakeAccountController extends AccountController {
  _FakeAccountController({
    this.loggedInAfterLoad = false,
    this.throwOnLoad = false,
  });

  final bool loggedInAfterLoad;
  final bool throwOnLoad;
  final List<String> calls = <String>[];

  @override
  Future<void> loadSession() async {
    calls.add('loadSession');
    if (throwOnLoad) throw StateError('load failed');
    state = loggedInAfterLoad
        ? const AccountState(loggedIn: true, cookieLoaded: true)
        : const AccountState(cookieLoaded: true);
  }

  @override
  Future<void> refresh() async {
    calls.add('refresh');
    state = const AccountState(
      loggedIn: true,
      uid: '42',
      nickname: '小哲',
      cookieLoaded: true,
    );
  }
}

ProviderContainer _containerWith(_FakeAccountController account) {
  final ProviderContainer container = ProviderContainer(
    overrides: [accountProvider.overrideWith(() => account)],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('resolveDbPath', () {
    test('拼接应用数据目录与数据库文件名', () {
      final String sep = Platform.pathSeparator;
      expect(resolveDbPath('/fake/support'), '/fake/support${sep}zheting.db');
      expect(resolveDbPath('/fake/support/'), '/fake/support${sep}zheting.db');
      expect(resolveDbPath('  /fake/support  '), '/fake/support${sep}zheting.db');
    });

    test('空目录返回裸文件名', () {
      expect(resolveDbPath(''), 'zheting.db');
      expect(resolveDbPath('   '), 'zheting.db');
    });
  });

  group('bootstrapApp', () {
    test('无核时不解析目录、不触碰账号并安全返回', () async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      var resolved = 0;

      await bootstrapApp(
        container,
        dbPathResolver: () async {
          resolved++;
          return '/fake/support';
        },
      );

      expect(resolved, 0);
      expect(container.read(accountProvider).loggedIn, isFalse);
    });

    test('核不支持 DB 时直接跳过', () async {
      final _FakeDbCore core = _FakeDbCore(supportsDb: false);
      final _FakeAccountController account = _FakeAccountController(
        loggedInAfterLoad: true,
      );
      final ProviderContainer container = _containerWith(account);
      var resolved = 0;

      await bootstrapApp(
        container,
        db: core,
        dbPathResolver: () async {
          resolved++;
          return '/fake/support';
        },
      );

      expect(resolved, 0);
      expect(core.openedPaths, isEmpty);
      expect(account.calls, isEmpty);
      expect(container.read(accountProvider).loggedIn, isFalse);
    });

    test('dbOpen 成功时按序：解析目录 → 建目录 → 打开文件库 → 恢复会话', () async {
      final List<String> order = <String>[];
      final _FakeDbCore core = _FakeDbCore(
        onOpen: (String path) {
          order.add('dbOpen:$path');
          return <String, dynamic>{'ok': true};
        },
      );
      final _FakeAccountController account = _FakeAccountController(
        loggedInAfterLoad: true,
      );
      final ProviderContainer container = _containerWith(account);

      await bootstrapApp(
        container,
        db: core,
        dbPathResolver: () async {
          order.add('resolve');
          return '/fake/support';
        },
        ensureDirectory: (String dir) async {
          order.add('ensure:$dir');
        },
      );

      final String expectedPath = resolveDbPath('/fake/support');
      expect(
        order,
        <String>['resolve', 'ensure:/fake/support', 'dbOpen:$expectedPath'],
      );
      expect(core.openedPaths, <String>[expectedPath]);
      expect(account.calls, <String>['loadSession']);
      expect(container.read(accountProvider).loggedIn, isTrue);
    });

    test('已登录且支持 API 时后台触发 refresh，不阻塞启动', () async {
      final _FakeDbCore core = _FakeDbCore(supportsApiRequest: true);
      final _FakeAccountController account = _FakeAccountController(
        loggedInAfterLoad: true,
      );
      final ProviderContainer container = _containerWith(account);

      await bootstrapApp(
        container,
        db: core,
        dbPathResolver: () async => '/fake/support',
        ensureDirectory: (String dir) async {},
      );

      expect(account.calls, <String>['loadSession', 'refresh']);
      expect(container.read(accountProvider).nickname, '小哲');
    });

    test('未登录时不触发 refresh', () async {
      final _FakeDbCore core = _FakeDbCore(supportsApiRequest: true);
      final _FakeAccountController account = _FakeAccountController();
      final ProviderContainer container = _containerWith(account);

      await bootstrapApp(
        container,
        db: core,
        dbPathResolver: () async => '/fake/support',
        ensureDirectory: (String dir) async {},
      );

      expect(account.calls, <String>['loadSession']);
      expect(container.read(accountProvider).loggedIn, isFalse);
    });

    test('文件库打开失败时降级到内存库', () async {
      final _FakeDbCore core = _FakeDbCore(
        onOpen: (String path) => path == memoryDbPath
            ? <String, dynamic>{'ok': true}
            : <String, dynamic>{'ok': false, 'error': 'disk full'},
      );
      final _FakeAccountController account = _FakeAccountController(
        loggedInAfterLoad: true,
      );
      final ProviderContainer container = _containerWith(account);

      await bootstrapApp(
        container,
        db: core,
        dbPathResolver: () async => '/fake/support',
        ensureDirectory: (String dir) async {},
      );

      expect(core.openedPaths, <String>[resolveDbPath('/fake/support'), memoryDbPath]);
      expect(account.calls, <String>['loadSession']);
      expect(container.read(accountProvider).loggedIn, isTrue);
    });

    test('目录解析抛异常或返回空时降级到内存库', () async {
      final _FakeDbCore throwingCore = _FakeDbCore();
      final _FakeAccountController account1 = _FakeAccountController();
      final ProviderContainer container1 = _containerWith(account1);

      await bootstrapApp(
        container1,
        db: throwingCore,
        dbPathResolver: () async => throw StateError('no plugin'),
        ensureDirectory: (String dir) async {},
      );

      expect(throwingCore.openedPaths, <String>[memoryDbPath]);
      expect(account1.calls, <String>['loadSession']);

      final _FakeDbCore emptyCore = _FakeDbCore();
      final _FakeAccountController account2 = _FakeAccountController();
      final ProviderContainer container2 = _containerWith(account2);

      await bootstrapApp(
        container2,
        db: emptyCore,
        dbPathResolver: () async => '   ',
        ensureDirectory: (String dir) async {},
      );

      expect(emptyCore.openedPaths, <String>[memoryDbPath]);
      expect(account2.calls, <String>['loadSession']);
    });

    test('建目录或 dbOpen 抛异常时被吞掉并继续降级', () async {
      final _FakeDbCore core = _FakeDbCore(
        onOpen: (String path) {
          if (path == memoryDbPath) return <String, dynamic>{'ok': true};
          throw StateError('db open crash');
        },
      );
      final _FakeAccountController account = _FakeAccountController();
      final ProviderContainer container = _containerWith(account);

      await bootstrapApp(
        container,
        db: core,
        dbPathResolver: () async => '/fake/support',
        ensureDirectory: (String dir) async => throw StateError('mkdir crash'),
      );

      expect(core.openedPaths, <String>[memoryDbPath]);
      expect(account.calls, <String>['loadSession']);
    });

    test('数据库全部不可用时跳过恢复会话且不抛', () async {
      final _FakeDbCore core = _FakeDbCore(
        onOpen: (String path) => <String, dynamic>{'ok': false, 'error': 'nope'},
      );
      final _FakeAccountController account = _FakeAccountController(
        loggedInAfterLoad: true,
      );
      final ProviderContainer container = _containerWith(account);

      await bootstrapApp(
        container,
        db: core,
        dbPathResolver: () async => '/fake/support',
        ensureDirectory: (String dir) async {},
      );

      expect(core.openedPaths, <String>[resolveDbPath('/fake/support'), memoryDbPath]);
      expect(account.calls, isEmpty);
      expect(container.read(accountProvider).loggedIn, isFalse);
    });

    test('loadSession 抛异常时被吞掉不阻塞启动', () async {
      final _FakeDbCore core = _FakeDbCore();
      final _FakeAccountController account = _FakeAccountController(
        throwOnLoad: true,
        loggedInAfterLoad: true,
      );
      final ProviderContainer container = _containerWith(account);

      await bootstrapApp(
        container,
        db: core,
        dbPathResolver: () async => '/fake/support',
        ensureDirectory: (String dir) async {},
      );

      expect(account.calls, <String>['loadSession']);
      expect(container.read(accountProvider).loggedIn, isFalse);
    });
  });

  group('persistSessionCookie', () {
    test('无核时 no-op 不抛，cookie 保持不变', () async {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(musicServiceProvider).cookies.set('MUSIC_U=abc123');
      final AccountController controller = container.read(accountProvider.notifier);

      await controller.persistSessionCookie();

      expect(
        container.read(musicServiceProvider).cookies.raw(),
        'MUSIC_U=abc123',
      );
    });
  });
}
