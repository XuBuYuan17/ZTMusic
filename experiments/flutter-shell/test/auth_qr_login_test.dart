import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/ncm_client.dart';
import 'package:zt_flutter_exp/src/features/auth/login_page.dart';
import 'package:zt_flutter_exp/src/features/settings/settings_kit.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

const String _rawPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

Map<String, dynamic> _unusedCore(Map<String, dynamic> request) =>
    const <String, dynamic>{
      'ok': false,
      'status': 0,
      'body': '',
      'error': 'unused',
    };

NcmResult _ok(Map<String, dynamic> data) =>
    NcmResult(ok: true, status: 200, data: data);

class _QrFakeClient extends NcmClient {
  _QrFakeClient() : super(coreRequest: _unusedCore);

  int keyCalls = 0;
  final List<String> createKeys = <String>[];
  final List<bool> qrimgFlags = <bool>[];
  final List<String> checkKeys = <String>[];

  NcmResult Function()? onKey;
  NcmResult Function(String key)? onCreate;
  Future<NcmResult> Function(String key)? onCheck;

  @override
  Future<NcmResult> loginQrKey() async {
    keyCalls++;
    return onKey?.call() ?? _ok(<String, dynamic>{'code': 200});
  }

  @override
  Future<NcmResult> loginQrCreate(String key, {bool qrimg = true}) async {
    createKeys.add(key);
    qrimgFlags.add(qrimg);
    return onCreate?.call(key) ?? _ok(<String, dynamic>{'code': 200});
  }

  @override
  Future<NcmResult> loginQrCheck(String key, {bool Function()? isActive}) async {
    checkKeys.add(key);
    final NcmResult result =
        await (onCheck?.call(key) ??
            Future<NcmResult>.value(
              const NcmResult(ok: false, status: 0, error: 'unconfigured'),
            ));
    final Map<String, dynamic>? data = result.data;
    final Object? nested = data?['data'];
    final Object? code = data?['code'] ??
        (nested is Map<String, dynamic> ? nested['code'] : null);
    if (code == 803 && (isActive?.call() ?? true)) {
      transport.cookies.set('MUSIC_U=qr-session');
    }
    return result;
  }
}

class _QrFakeService extends MusicService {
  _QrFakeService(this.fake)
      : super(client: fake);

  final _QrFakeClient fake;
  int accountCalls = 0;

  @override
  Future<ServiceResult<ZtAccountInfo>> userAccount() async {
    accountCalls++;
    return const ServiceResult<ZtAccountInfo>.ok(
      ZtAccountInfo(uid: '42', nickname: '扫码用户'),
    );
  }
}

ProviderContainer _container(_QrFakeService service) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      loginAuthAvailableProvider.overrideWithValue(true),
      musicServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pump(WidgetTester tester, ProviderContainer container) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildZtTheme(Brightness.dark),
        home: const Scaffold(body: LoginPage()),
      ),
    ),
  );
  await tester.pump();
}

Finder _primary(String label) => find.descendant(
      of: find.byType(SettingsPrimaryButton),
      matching: find.text(label),
    );

Future<void> _prepareQr(WidgetTester tester) async {
  await tester.tap(find.text('二维码'));
  await tester.pump();
  await tester.tap(find.textContaining('我已阅读并同意', findRichText: true));
  await tester.pump();
}

Future<void> _drainSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('嵌套响应与纯 base64 可渲染真实二维码，请求带 qrimg=true',
      (tester) async {
    final _QrFakeClient client = _QrFakeClient();
    client.onKey = () => _ok(<String, dynamic>{
          'code': 200,
          'data': <String, dynamic>{'unikey': 'k-nested'},
        });
    client.onCreate = (String key) => _ok(<String, dynamic>{
          'code': 200,
          'data': <String, dynamic>{'qrimg': _rawPngBase64},
        });
    client.onCheck = (String key) async => const NcmResult(
          ok: false,
          status: 200,
          data: <String, dynamic>{'code': 801},
        );
    final ProviderContainer container = _container(_QrFakeService(client));
    await _pump(tester, container);
    await _prepareQr(tester);

    await tester.tap(_primary('获取二维码'));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(client.createKeys, <String>['k-nested']);
    expect(client.qrimgFlags, <bool>[true]);
    expect(find.byKey(const ValueKey<String>('qr-image')), findsOneWidget);
    final Image image = tester.widget<Image>(
      find.byKey(const ValueKey<String>('qr-image')),
    );
    expect(image.image, isA<MemoryImage>());
    expect((image.image as MemoryImage).bytes.length, greaterThan(8));
    expect(find.text('等待扫码…'), findsOneWidget);
    expect(find.text(_rawPngBase64), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('无效二维码图片提示错误且不展示占位为可扫码', (tester) async {
    final _QrFakeClient client = _QrFakeClient();
    client.onKey = () => _ok(<String, dynamic>{'unikey': 'k-bad'});
    client.onCreate =
        (String key) => _ok(<String, dynamic>{'qrimg': '%%%not-base64'});
    final ProviderContainer container = _container(_QrFakeService(client));
    await _pump(tester, container);
    await _prepareQr(tester);

    await tester.tap(_primary('获取二维码'));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('二维码图片缺失或无法解析'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('qr-image')), findsNothing);
    expect(find.text('获取二维码'), findsOneWidget);
    expect(client.checkKeys, isEmpty);
  });

  testWidgets('切页取消在途轮询：迟到 803 不写 cookie、不刷新账号', (tester) async {
    final Completer<NcmResult> gate = Completer<NcmResult>();
    final _QrFakeClient client = _QrFakeClient();
    client.onKey = () => _ok(<String, dynamic>{'unikey': 'k-late'});
    client.onCreate = (String key) => _ok(<String, dynamic>{
          'qrimg': 'data:image/png;base64,$_rawPngBase64',
        });
    client.onCheck = (String key) => gate.future;
    final _QrFakeService service = _QrFakeService(client);
    final ProviderContainer container = _container(service);
    await _pump(tester, container);
    await _prepareQr(tester);

    await tester.tap(_primary('获取二维码'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(client.checkKeys, <String>['k-late']);

    await tester.tap(find.text('手机号'));
    await tester.pump();
    gate.complete(const NcmResult(
      ok: false,
      status: 200,
      data: <String, dynamic>{'code': 803},
    ));
    await tester.pump();
    await tester.pump();

    expect(service.cookies.raw(), isEmpty);
    expect(service.accountCalls, 0);
    expect(container.read(accountProvider).loggedIn, isFalse);
    expect(client.checkKeys, <String>['k-late']);
    await tester.pump(const Duration(seconds: 4));
    expect(client.checkKeys, <String>['k-late']);

    await tester.tap(find.text('二维码'));
    await tester.pump();
    expect(find.text('扫码登录网易云账号'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('qr-image')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('页面销毁清理轮询定时器并丢弃迟到 803', (tester) async {
    final Completer<NcmResult> gate = Completer<NcmResult>();
    final _QrFakeClient client = _QrFakeClient();
    client.onKey = () => _ok(<String, dynamic>{'unikey': 'k-dispose'});
    client.onCreate = (String key) => _ok(<String, dynamic>{
          'qrimg': 'data:image/png;base64,$_rawPngBase64',
        });
    client.onCheck = (String key) => gate.future;
    final _QrFakeService service = _QrFakeService(client);
    final ProviderContainer container = _container(service);
    await _pump(tester, container);
    await _prepareQr(tester);

    await tester.tap(_primary('获取二维码'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(client.checkKeys, <String>['k-dispose']);

    await tester.pumpWidget(const SizedBox.shrink());
    gate.complete(const NcmResult(
      ok: false,
      status: 200,
      data: <String, dynamic>{'code': 803},
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));

    expect(service.cookies.raw(), isEmpty);
    expect(service.accountCalls, 0);
    expect(client.checkKeys, <String>['k-dispose']);
  });

  testWidgets('800 过期后点刷新会换新 key，只保留一个轮询定时器', (tester) async {
    int polls = 0;
    final _QrFakeClient client = _QrFakeClient();
    client.onKey = () => _ok(<String, dynamic>{
          'unikey': 'k-${client.keyCalls}',
        });
    client.onCreate = (String key) => _ok(<String, dynamic>{
          'qrimg': 'data:image/png;base64,$_rawPngBase64',
        });
    client.onCheck = (String key) async {
      polls++;
      return NcmResult(
        ok: false,
        status: 200,
        data: <String, dynamic>{'code': polls == 1 ? 800 : 801},
      );
    };
    final ProviderContainer container = _container(_QrFakeService(client));
    await _pump(tester, container);
    await _prepareQr(tester);

    await tester.tap(_primary('获取二维码'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('二维码已过期，请刷新'), findsWidgets);
    expect(client.checkKeys, <String>['k-1']);
    expect(_primary('刷新二维码'), findsOneWidget);
    await _drainSnackBar(tester);

    await tester.tap(_primary('刷新二维码'));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(client.keyCalls, 2);
    expect(client.createKeys, <String>['k-1', 'k-2']);
    expect(find.text('等待扫码…'), findsOneWidget);
    expect(find.text('二维码已过期，请刷新'), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(client.checkKeys, <String>['k-1', 'k-2']);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(client.checkKeys, <String>['k-1', 'k-2', 'k-2']);
    await _drainSnackBar(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
