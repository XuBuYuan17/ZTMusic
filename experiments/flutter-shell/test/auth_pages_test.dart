import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/ncm_client.dart';
import 'package:zt_flutter_exp/src/features/auth/login_page.dart';
import 'package:zt_flutter_exp/src/features/auth/profile_page.dart';
import 'package:zt_flutter_exp/src/features/settings/settings_kit.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

NcmResult _ncmOk(Map<String, dynamic> data) =>
    NcmResult(ok: true, status: 200, data: data);

NcmResult _ncmCode(int code, {String? error}) => NcmResult(
      ok: code == 200,
      status: 200,
      data: <String, dynamic>{'code': code},
      error: error,
    );

class _FakeNcmClient extends NcmClient {
  _FakeNcmClient() : super(coreRequest: _unusedCoreRequest);

  final List<String> cellphoneCalls = <String>[];
  final List<String> emailCalls = <String>[];
  final List<String> qrCheckKeys = <String>[];
  int qrKeyCalls = 0;
  int qrCreateCalls = 0;
  final List<bool> qrCreateQrimg = <bool>[];

  NcmResult Function(String phone, String password)? onLoginCellphone;
  NcmResult Function(String email, String password)? onLoginEmail;
  NcmResult Function()? onQrKey;
  NcmResult Function(String key)? onQrCreate;
  NcmResult Function(String key)? onQrCheck;

  @override
  Future<NcmResult> loginCellphone(String phone, String password) async {
    cellphoneCalls.add('$phone:$password');
    return onLoginCellphone?.call(phone, password) ??
        NcmResult(ok: false, status: 0, error: 'unconfigured');
  }

  @override
  Future<NcmResult> loginEmail(String email, String password) async {
    emailCalls.add('$email:$password');
    return onLoginEmail?.call(email, password) ??
        NcmResult(ok: false, status: 0, error: 'unconfigured');
  }

  @override
  Future<NcmResult> loginQrKey() async {
    qrKeyCalls++;
    return onQrKey?.call() ??
        NcmResult(ok: false, status: 0, error: 'unconfigured');
  }

  @override
  Future<NcmResult> loginQrCreate(String key, {bool qrimg = true}) async {
    qrCreateCalls++;
    qrCreateQrimg.add(qrimg);
    return onQrCreate?.call(key) ??
        NcmResult(ok: false, status: 0, error: 'unconfigured');
  }

  @override
  Future<NcmResult> loginQrCheck(String key, {bool Function()? isActive}) async {
    qrCheckKeys.add(key);
    final NcmResult result = onQrCheck?.call(key) ??
        NcmResult(ok: false, status: 0, error: 'unconfigured');
    if (result.data?['code'] == 803) {
      transport.cookies.set('MUSIC_U=qr-cookie');
    }
    return result;
  }
}

class _FakeMusicService extends MusicService {
  _FakeMusicService(_FakeNcmClient client, {this.account})
      : super(client: client);

  final ZtAccountInfo? account;
  int accountCalls = 0;

  @override
  Future<ServiceResult<ZtAccountInfo>> userAccount() async {
    accountCalls++;
    final ZtAccountInfo? info = account;
    if (info == null) {
      return const ServiceResult<ZtAccountInfo>.fail('未登录或账号信息缺失');
    }
    return ServiceResult<ZtAccountInfo>.ok(info);
  }
}

class _FixedAccountController extends AccountController {
  _FixedAccountController(this.initial);

  final AccountState initial;

  @override
  AccountState build() => initial;
}

ProviderContainer _container({bool available = false, MusicService? service}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      loginAuthAvailableProvider.overrideWithValue(available),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _pumpPage(
  WidgetTester tester,
  ProviderContainer container,
  Widget page,
) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildZtTheme(Brightness.dark),
        home: Scaffold(body: page),
      ),
    ),
  );
  await tester.pump();
}

Finder _primaryButton(String label) => find.descendant(
      of: find.byType(SettingsPrimaryButton),
      matching: find.text(label),
    );

Future<void> _agree(WidgetTester tester) async {
  await tester.tap(find.textContaining('我已阅读并同意', findRichText: true));
  await tester.pump();
}

const String _qrPng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';

Future<void> _drainSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  group('LoginPage 无真实核（演示）', () {
    testWidgets('手机号登录走演示提示且按钮变为已提交', (tester) async {
      final ProviderContainer container = _container(available: false);
      await _pumpPage(tester, container, const LoginPage());

      expect(find.text('请输入验证码'), findsOneWidget);
      expect(find.text('获取验证码'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), '13800000000');
      await tester.enterText(find.byType(TextField).at(1), '123456');
      await _agree(tester);

      await tester.tap(_primaryButton('登录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        find.text('登录请求已提交（演示），未接入真实账号服务'),
        findsOneWidget,
      );
      expect(find.text('已提交（演示）'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('邮箱与二维码保持演示文案', (tester) async {
      final ProviderContainer container = _container(available: false);
      await _pumpPage(tester, container, const LoginPage());

      await tester.tap(find.text('邮箱'));
      await tester.pump();
      expect(find.text('请输入邮箱'), findsOneWidget);
      expect(find.text('邮箱登录与密码校验为演示占位，不会发送真实请求。'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), 'a@b.com');
      await tester.enterText(find.byType(TextField).at(1), 'secret');
      await _agree(tester);
      await tester.tap(_primaryButton('登录'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.text('登录请求已提交（演示），未接入真实账号服务'),
        findsOneWidget,
      );
      await _drainSnackBar(tester);

      await tester.tap(find.text('二维码'));
      await tester.pump();
      expect(find.text('请用网易云音乐 App 扫码'), findsOneWidget);
      expect(find.text('二维码为界面占位，暂未接入扫码登录'), findsOneWidget);
      expect(_primaryButton('登录'), findsOneWidget);
    });
  });

  group('LoginPage 真实核可用', () {
    testWidgets('手机号登录成功后刷新账号状态', (tester) async {
      final _FakeNcmClient client = _FakeNcmClient()
        ..onLoginCellphone = (String phone, String password) =>
            _ncmOk(<String, dynamic>{'code': 200});
      final _FakeMusicService service = _FakeMusicService(
        client,
        account: const ZtAccountInfo(uid: '42', nickname: '云村测试'),
      );
      final ProviderContainer container =
          _container(available: true, service: service);
      await _pumpPage(tester, container, const LoginPage());

      expect(find.text('获取验证码'), findsNothing);
      expect(find.text('请输入密码'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), '13800000000');
      await tester.enterText(find.byType(TextField).at(1), 'secret');
      await _agree(tester);
      await tester.tap(_primaryButton('登录'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(client.cellphoneCalls, <String>['13800000000:secret']);
      expect(service.accountCalls, greaterThanOrEqualTo(1));
      expect(container.read(accountProvider).loggedIn, isTrue);
      expect(container.read(accountProvider).nickname, '云村测试');
      expect(find.text('登录成功'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('登录失败显示错误且不进入已登录状态', (tester) async {
      final _FakeNcmClient client = _FakeNcmClient()
        ..onLoginCellphone = (String phone, String password) =>
            _ncmCode(502, error: '密码错误');
      final _FakeMusicService service = _FakeMusicService(
        client,
        account: const ZtAccountInfo(uid: '42', nickname: '云村测试'),
      );
      final ProviderContainer container =
          _container(available: true, service: service);
      await _pumpPage(tester, container, const LoginPage());

      await tester.enterText(find.byType(TextField).at(0), '13800000000');
      await tester.enterText(find.byType(TextField).at(1), 'wrong');
      await _agree(tester);
      await tester.tap(_primaryButton('登录'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('密码错误'), findsWidgets);
      expect(find.text('登录中…'), findsNothing);
      expect(_primaryButton('登录'), findsOneWidget);
      expect(service.accountCalls, 0);
      expect(container.read(accountProvider).loggedIn, isFalse);
      await _drainSnackBar(tester);
    });

    testWidgets('邮箱登录调用 loginEmail 并刷新账号', (tester) async {
      final _FakeNcmClient client = _FakeNcmClient()
        ..onLoginEmail = (String email, String password) =>
            _ncmOk(<String, dynamic>{'code': 200});
      final _FakeMusicService service = _FakeMusicService(
        client,
        account: const ZtAccountInfo(uid: '7', nickname: '邮箱用户'),
      );
      final ProviderContainer container =
          _container(available: true, service: service);
      await _pumpPage(tester, container, const LoginPage());

      await tester.tap(find.text('邮箱'));
      await tester.pump();
      expect(find.text('使用网易云音乐邮箱与密码登录。'), findsOneWidget);

      await tester.enterText(find.byType(TextField).at(0), 'a@b.com');
      await tester.enterText(find.byType(TextField).at(1), 'secret');
      await _agree(tester);
      await tester.tap(_primaryButton('登录'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(client.emailCalls, <String>['a@b.com:secret']);
      expect(client.cellphoneCalls, isEmpty);
      expect(container.read(accountProvider).nickname, '邮箱用户');
      expect(find.text('登录成功'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('二维码 801/802/803 轮询登录成功并停止定时器', (tester) async {
      int polls = 0;
      final _FakeNcmClient client = _FakeNcmClient();
      client.onQrKey = () => _ncmOk(<String, dynamic>{'unikey': 'k-1'});
      client.onQrCreate = (String key) =>
          _ncmOk(<String, dynamic>{'qrurl': 'https://qr.example/xyz', 'qrimg': _qrPng});
      client.onQrCheck = (String key) {
        polls++;
        if (polls == 1) return _ncmCode(801, error: '待扫码');
        if (polls == 2) return _ncmCode(802, error: '待确认');
        return _ncmCode(803, error: null);
      };
      final _FakeMusicService service = _FakeMusicService(
        client,
        account: const ZtAccountInfo(uid: '42', nickname: '扫码用户'),
      );
      final ProviderContainer container =
          _container(available: true, service: service);
      await _pumpPage(tester, container, const LoginPage());

      await tester.tap(find.text('二维码'));
      await tester.pump();
      expect(find.text('扫码登录网易云账号'), findsOneWidget);
      expect(find.text('点击下方按钮获取二维码'), findsOneWidget);

      await _agree(tester);
      await tester.tap(_primaryButton('获取二维码'));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(client.qrKeyCalls, 1);
      expect(client.qrCreateCalls, 1);
      expect(client.qrCreateQrimg, <bool>[true]);
      expect(find.byKey(const ValueKey<String>('qr-image')), findsOneWidget);
      expect(find.text('https://qr.example/xyz'), findsNothing);
      expect(find.text('等待扫码…'), findsOneWidget);
      expect(_primaryButton('刷新二维码'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(client.qrCheckKeys, <String>['k-1']);
      expect(find.text('等待扫码…'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('已扫码，请在手机上确认'), findsOneWidget);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(polls, 3);
      expect(service.accountCalls, 1);
      expect(container.read(accountProvider).loggedIn, isTrue);
      expect(container.read(accountProvider).nickname, '扫码用户');
      expect(find.text('登录成功'), findsWidgets);

      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(client.qrCheckKeys, <String>['k-1', 'k-1', 'k-1']);
      await _drainSnackBar(tester);
    });

    testWidgets('二维码 800 过期后停止轮询并提示刷新', (tester) async {
      final _FakeNcmClient client = _FakeNcmClient();
      client.onQrKey = () => _ncmOk(<String, dynamic>{'unikey': 'k-2'});
      client.onQrCreate = (String key) =>
          _ncmOk(<String, dynamic>{'qrurl': 'https://qr.example/old', 'qrimg': _qrPng});
      client.onQrCheck = (String key) => _ncmCode(800, error: '二维码已失效');
      final _FakeMusicService service = _FakeMusicService(client);
      final ProviderContainer container =
          _container(available: true, service: service);
      await _pumpPage(tester, container, const LoginPage());

      await tester.tap(find.text('二维码'));
      await tester.pump();
      await _agree(tester);
      await tester.tap(_primaryButton('获取二维码'));
      await tester.pump();
      await tester.pump();
      await tester.pump();

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('二维码已过期，请刷新'), findsWidgets);
      expect(client.qrCheckKeys, <String>['k-2']);

      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(client.qrCheckKeys, <String>['k-2']);
      expect(service.accountCalls, 0);
      await _drainSnackBar(tester);
    });
  });

  group('ProfilePage 账号状态', () {
    testWidgets('未登录显示演示档案与未登录提示', (tester) async {
      final ProviderContainer container = _container();
      await _pumpPage(tester, container, const ProfilePage());

      expect(find.text('哲听用户'), findsOneWidget);
      expect(find.text('未登录 · 登录后同步网易云账号'), findsOneWidget);
      expect(find.text('网易云已绑定'), findsNothing);
      expect(find.textContaining('UID'), findsNothing);
    });

    testWidgets('已登录显示账号昵称、UID 与头像首字', (tester) async {
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          accountProvider.overrideWith(
            () => _FixedAccountController(
              const AccountState(loggedIn: true, uid: '42', nickname: '云村测试'),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await _pumpPage(tester, container, const ProfilePage());

      expect(find.text('云村测试'), findsOneWidget);
      expect(find.text('UID 42'), findsOneWidget);
      expect(find.text('网易云已绑定'), findsOneWidget);
      expect(find.text('云'), findsOneWidget);
      expect(find.text('哲听用户'), findsNothing);
    });
  });
}
