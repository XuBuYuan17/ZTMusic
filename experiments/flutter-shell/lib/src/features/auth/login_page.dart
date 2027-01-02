import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/ncm_client.dart';
import '../../native/zt_core.dart';
import '../../state/account_providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/brand_icon.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import '../settings/settings_kit.dart';

/// 登录真实账号是否可用：Rust 核已加载且暴露 `zt_core_api_request`。
/// 测试里可用 `overrideWithValue` 切换；不可用时登录页保持本地演示行为。
final loginAuthAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  static const _tabs = ['手机号', '邮箱', '二维码'];

  int _tab = 0;
  bool _agreed = false;
  bool _submitted = false;
  bool _obscurePassword = true;

  int _countdown = 0;
  Timer? _countdownTimer;

  bool _busy = false;
  String? _error;

  Timer? _qrTimer;
  String? _qrKey;
  Uint8List? _qrImageBytes;
  String? _qrStatus;
  bool _qrLoading = false;
  int? _qrPollingAttempt;
  bool _qrExpired = false;
  int _qrAttempt = 0;

  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _realAuthAvailable() => ref.read(loginAuthAvailableProvider);

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _stopQrPolling();
    _phoneController.dispose();
    _codeController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    if (_tab == index) return;
    _qrAttempt++;
    _stopQrPolling();
    setState(() {
      _tab = index;
      _submitted = false;
      _error = null;
      _qrKey = null;
      _qrImageBytes = null;
      _qrStatus = null;
      _qrLoading = false;
      _qrExpired = false;
    });
  }

  /// 停掉定时器并让在途轮询失效，迟到的 803 不得再改登录态。
  void _stopQrPolling() {
    _qrTimer?.cancel();
    _qrTimer = null;
    _qrKey = null;
    _qrPollingAttempt = null;
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _startCountdown() {
    if (_countdown > 0) return;
    _countdownTimer?.cancel();
    setState(() => _countdown = 60);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _countdown -= 1;
        if (_countdown <= 0) {
          _countdown = 0;
          timer.cancel();
        }
      });
    });
  }

  Future<void> _submit() async {
    if (!_agreed || _busy) return;
    if (!_realAuthAvailable()) {
      setState(() => _submitted = true);
      _showMessage('登录请求已提交（演示），未接入真实账号服务');
      return;
    }
    if (_tab == 2) {
      await _startQrLogin();
      return;
    }
    await _loginWithPassword();
  }

  Future<void> _loginWithPassword() async {
    final bool phoneTab = _tab == 0;
    final String account =
        (phoneTab ? _phoneController.text : _emailController.text).trim();
    final String password = _passwordController.text;
    if (account.isEmpty) {
      setState(() => _error = phoneTab ? '请输入手机号' : '请输入邮箱');
      return;
    }
    if (password.isEmpty) {
      setState(() => _error = '请输入密码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final NcmClient client = ref.read(musicServiceProvider).client;
    final NcmResult result = phoneTab
        ? await client.loginCellphone(account, password)
        : await client.loginEmail(account, password);
    if (!mounted) return;
    if (!result.ok) {
      final String message = result.error ?? '登录失败，请检查账号与密码';
      setState(() {
        _busy = false;
        _error = message;
      });
      _showMessage(message);
      return;
    }
    await _finishLogin();
  }

  Future<void> _finishLogin() async {
    final notifier = ref.read(accountProvider.notifier);
    try {
      await notifier.persistSessionCookie();
    } catch (error) {
      debugPrint('[login] persistSessionCookie failed: $error');
    }
    try {
      await notifier.refresh();
    } catch (error) {
      debugPrint('[login] refresh failed: $error');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _submitted = true;
      _error = null;
    });
    _showMessage('登录成功');
  }

  static Map<String, dynamic>? _nestedData(Map<String, dynamic>? data) {
    final Object? nested = data?['data'];
    return nested is Map<String, dynamic> ? nested : null;
  }

  static Object? _field(Map<String, dynamic>? data, String key) =>
      data?[key] ?? _nestedData(data)?[key];

  static int? _codeOf(Map<String, dynamic>? data) {
    int? parse(Object? raw) => raw is num
        ? raw.toInt()
        : (raw is String ? int.tryParse(raw.trim()) : null);
    final int? outer = parse(data?['code']);
    final int? inner = parse(_nestedData(data)?['code']);
    for (final int? code in <int?>[inner, outer]) {
      if (code != null && code >= 800 && code <= 803) return code;
    }
    return outer ?? inner;
  }

  /// 兼容 `data:image/png;base64,...` 与纯 base64；无法解码返回 null。
  static Uint8List? _decodeQrImage(Object? raw) {
    if (raw is! String) return null;
    String text = raw.trim();
    if (text.isEmpty) return null;
    final int comma = text.indexOf(',');
    if (text.startsWith('data:') && comma >= 0) {
      text = text.substring(comma + 1);
    }
    try {
      final Uint8List bytes = base64Decode(text.replaceAll(RegExp(r'\s+'), ''));
      return bytes.isEmpty ? null : bytes;
    } on FormatException {
      return null;
    }
  }

  Future<void> _startQrLogin() async {
    if (_qrLoading) return;
    final int attempt = ++_qrAttempt;
    _stopQrPolling();
    setState(() {
      _qrLoading = true;
      _error = null;
      _qrImageBytes = null;
      _qrExpired = false;
      _qrStatus = '正在获取二维码…';
    });
    final NcmClient client = ref.read(musicServiceProvider).client;
    final NcmResult keyResult = await client.loginQrKey();
    if (!mounted || _tab != 2 || attempt != _qrAttempt) return;
    final Object? rawKey = _field(keyResult.data, 'unikey');
    final String key = rawKey is String ? rawKey.trim() : '';
    if (!keyResult.ok || key.isEmpty) {
      _failQrStart(keyResult.error ?? '获取二维码失败', attempt);
      return;
    }
    final NcmResult createResult =
        await client.loginQrCreate(key, qrimg: true);
    if (!mounted || _tab != 2 || attempt != _qrAttempt) return;
    final Uint8List? bytes =
        _decodeQrImage(_field(createResult.data, 'qrimg'));
    if (!createResult.ok || bytes == null) {
      _failQrStart(createResult.error ?? '二维码图片缺失或无法解析', attempt);
      return;
    }
    setState(() {
      _qrLoading = false;
      _qrKey = key;
      _qrImageBytes = bytes;
      _qrStatus = '等待扫码…';
    });
    _qrTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pollQr());
  }

  void _failQrStart(String message, int attempt) {
    if (!mounted || _tab != 2 || attempt != _qrAttempt) return;
    setState(() {
      _qrLoading = false;
      _qrStatus = null;
      _error = message;
    });
  }

  Future<void> _pollQr() async {
    final String? key = _qrKey;
    final int attempt = _qrAttempt;
    if (key == null || _qrPollingAttempt == attempt) return;
    _qrPollingAttempt = attempt;
    try {
      final NcmResult result = await ref
          .read(musicServiceProvider)
          .client
          .loginQrCheck(
            key,
            isActive: () =>
                mounted &&
                _tab == 2 &&
                _qrTimer != null &&
                _qrKey == key &&
                _qrAttempt == attempt,
          );
      if (!mounted || _qrKey != key || _qrAttempt != attempt) return;
      final int? code = _codeOf(result.data);
      if (code == null) {
        _stopQrPolling();
        setState(() {
          _qrStatus = result.error ?? '二维码状态查询失败';
        });
        return;
      }
      switch (code) {
        case 800:
          _stopQrPolling();
          setState(() {
            _qrExpired = true;
            _qrStatus = '二维码已过期，请刷新';
          });
          _showMessage('二维码已过期，请刷新');
          break;
        case 801:
          setState(() => _qrStatus = '等待扫码…');
          break;
        case 802:
          setState(() => _qrStatus = '已扫码，请在手机上确认');
          break;
        case 803:
          _stopQrPolling();
          setState(() {
            _busy = true;
            _qrStatus = '登录成功';
          });
          await _finishLogin();
          break;
        default:
          _stopQrPolling();
          setState(() {
            _qrStatus = null;
            _error = result.error ?? '二维码登录失败（$code）';
          });
          break;
      }
    } finally {
      if (_qrPollingAttempt == attempt) _qrPollingAttempt = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;
    final bool real = ref.watch(loginAuthAvailableProvider);

    final String buttonLabel;
    final bool buttonLoading;
    if (!real) {
      buttonLabel = _submitted ? '已提交（演示）' : '登录';
      buttonLoading = false;
    } else if (_tab == 2) {
      buttonLabel = _qrLoading
          ? '获取中…'
          : (_qrImageBytes != null ? '刷新二维码' : '获取二维码');
      buttonLoading = _qrLoading;
    } else {
      buttonLabel = _busy ? '登录中…' : '登录';
      buttonLoading = _busy;
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '登录', showBrand: widget.isMobile, onBack: widget.onBack),
        const SizedBox(height: 22),
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _brand(c),
                const SizedBox(height: 24),
                _tabSwitcher(c),
                const SizedBox(height: 16),
                _tabBody(c, real),
                const SizedBox(height: 18),
                _agreement(c),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFFE5484D),
                      height: 1.4,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                SettingsPrimaryButton(
                  label: buttonLabel,
                  loading: buttonLoading,
                  onPressed: _agreed && !_busy ? _submit : null,
                ),
                const SizedBox(height: 10),
                Text(
                  real
                      ? '未勾选协议时无法登录。'
                      : '未勾选协议时无法登录；当前为界面演示，不会发送真实请求。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: c.textTertiary, height: 1.45),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _brand(ZtColors c) {
    return Column(
      children: [
        const ZtBrandIcon(size: 64, radius: 18),
        const SizedBox(height: 12),
        Text(
          '哲听',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: c.text,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '把喜欢的声音都收藏在这里',
          style: TextStyle(fontSize: 12, color: c.textSecondary),
        ),
      ],
    );
  }

  Widget _tabSwitcher(ZtColors c) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Expanded(
              child: ZtPressable(
                onTap: () => _selectTab(i),
                borderRadius: BorderRadius.circular(10),
                pressedScale: 0.98,
                child: AnimatedContainer(
                  duration: ZtMotion.effective(context, ZtMotion.fast),
                  curve: ZtMotion.standard,
                  height: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _tab == i ? c.surface : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    boxShadow: _tab == i
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    _tabs[i],
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: _tab == i ? FontWeight.w700 : FontWeight.w500,
                      color: _tab == i ? c.text : c.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tabBody(ZtColors c, bool real) {
    switch (_tab) {
      case 0:
        return _phoneForm(c, real);
      case 1:
        return _emailForm(c, real);
      default:
        return _qrPanel(c, real);
    }
  }

  Widget _phoneField(ZtColors c) {
    return _fieldShell(
      c,
      Row(
        children: [
          Text(
            '+86',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: c.text,
            ),
          ),
          Container(
            width: 1,
            height: 20,
            margin: const EdgeInsets.symmetric(horizontal: 12),
            color: c.divider,
          ),
          Expanded(
            child: TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              style: TextStyle(fontSize: 15, color: c.text),
              decoration: _inputDecoration(c, '请输入手机号'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _passwordField(ZtColors c) {
    return _fieldShell(
      c,
      TextField(
        controller: _passwordController,
        obscureText: _obscurePassword,
        style: TextStyle(fontSize: 15, color: c.text),
        decoration: _inputDecoration(c, '请输入密码').copyWith(
          suffixIcon: IconButton(
            onPressed: () =>
                setState(() => _obscurePassword = !_obscurePassword),
            icon: Icon(
              _obscurePassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 18,
              color: c.textTertiary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _phoneForm(ZtColors c, bool real) {
    if (real) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _phoneField(c),
          const SizedBox(height: 10),
          _passwordField(c),
          const SizedBox(height: 8),
          Text(
            '使用网易云音乐手机号与密码登录。',
            style: TextStyle(fontSize: 11, color: c.textTertiary, height: 1.45),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _phoneField(c),
        const SizedBox(height: 10),
        _fieldShell(
          c,
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _codeController,
                  keyboardType: TextInputType.number,
                  style: TextStyle(fontSize: 15, color: c.text),
                  decoration: _inputDecoration(c, '请输入验证码'),
                ),
              ),
              const SizedBox(width: 8),
              ZtPressable(
                onTap: _countdown > 0 ? null : _startCountdown,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Text(
                    _countdown > 0 ? '${_countdown}s 后重发' : '获取验证码',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: _countdown > 0 ? c.textTertiary : c.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '未注册的手机号验证后将自动创建账号（演示）。',
          style: TextStyle(fontSize: 11, color: c.textTertiary, height: 1.45),
        ),
      ],
    );
  }

  Widget _emailForm(ZtColors c, bool real) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _fieldShell(
          c,
          TextField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            style: TextStyle(fontSize: 15, color: c.text),
            decoration: _inputDecoration(c, '请输入邮箱'),
          ),
        ),
        const SizedBox(height: 10),
        _passwordField(c),
        const SizedBox(height: 8),
        Text(
          real ? '使用网易云音乐邮箱与密码登录。' : '邮箱登录与密码校验为演示占位，不会发送真实请求。',
          style: TextStyle(fontSize: 11, color: c.textTertiary, height: 1.45),
        ),
      ],
    );
  }

  Widget _qrPanel(ZtColors c, bool real) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        border: Border.all(color: c.divider),
      ),
      child: real ? _qrRealPanel(c) : _qrDemoPanel(c),
    );
  }

  Widget _qrDemoPanel(ZtColors c) {
    return Column(
      children: [
        _qrPlaceholder(),
        const SizedBox(height: 14),
        Text(
          '请用网易云音乐 App 扫码',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: c.text,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '二维码为界面占位，暂未接入扫码登录',
          style: TextStyle(fontSize: 12, color: c.textTertiary),
        ),
      ],
    );
  }

  Widget _qrRealPanel(ZtColors c) {
    final Uint8List? bytes = _qrImageBytes;
    final bool hasQr = bytes != null;
    return Column(
      children: [
        _qrFrame(
          hasQr
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    Opacity(
                      opacity: _qrExpired ? 0.2 : 1,
                      child: Image.memory(
                        bytes,
                        key: const ValueKey<String>('qr-image'),
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.broken_image_outlined, size: 80),
                      ),
                    ),
                    if (_qrExpired)
                      const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.refresh, size: 38, color: Color(0xFF111111)),
                            SizedBox(height: 4),
                            Text('点击下方刷新', style: TextStyle(fontSize: 12)),
                          ],
                        ),
                      ),
                  ],
                )
              : _qrLoading
                  ? const CircularProgressIndicator(strokeWidth: 2.5)
                  : const Icon(Icons.qr_code_2, size: 156, color: Color(0xFF111111)),
        ),
        const SizedBox(height: 14),
        Text(
          hasQr ? '请用网易云音乐 App 扫码' : '扫码登录网易云账号',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: c.text,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _qrStatus ?? '点击下方按钮获取二维码',
          style: TextStyle(fontSize: 12, color: c.textTertiary),
        ),
      ],
    );
  }

  Widget _qrFrame(Widget child) {
    return Container(
      width: 188,
      height: 188,
      padding: const EdgeInsets.all(10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
      ),
      child: child,
    );
  }

  Widget _qrPlaceholder() => _qrFrame(
        const Icon(Icons.qr_code_2, size: 156, color: Color(0xFF111111)),
      );

  Widget _fieldShell(ZtColors c, Widget child) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.divider),
      ),
      child: child,
    );
  }

  InputDecoration _inputDecoration(ZtColors c, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: 15, color: c.textTertiary),
      isDense: true,
      border: InputBorder.none,
      contentPadding: EdgeInsets.zero,
    );
  }

  Widget _agreement(ZtColors c) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ZtPressable(
          onTap: () => setState(() => _agreed = !_agreed),
          borderRadius: BorderRadius.circular(6),
          semanticLabel: '同意用户协议与隐私政策',
          child: AnimatedContainer(
            duration: ZtMotion.effective(context, ZtMotion.fast),
            curve: ZtMotion.standard,
            width: 20,
            height: 20,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(
              color: _agreed ? c.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: _agreed ? c.accent : c.textTertiary,
                width: 1.5,
              ),
            ),
            child: _agreed
                ? const Icon(Icons.check, size: 14, color: Colors.white)
                : null,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _agreed = !_agreed),
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  fontSize: 12,
                  color: c.textSecondary,
                  height: 1.5,
                ),
                children: [
                  const TextSpan(text: '我已阅读并同意'),
                  TextSpan(
                    text: '《用户协议》',
                    style: TextStyle(color: c.accent, fontWeight: FontWeight.w600),
                  ),
                  const TextSpan(text: '和'),
                  TextSpan(
                    text: '《隐私政策》',
                    style: TextStyle(color: c.accent, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
