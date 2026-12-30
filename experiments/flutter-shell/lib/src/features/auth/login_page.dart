import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import '../settings/settings_kit.dart';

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

  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _phoneController.dispose();
    _codeController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    if (_tab == index) return;
    setState(() {
      _tab = index;
      _submitted = false;
    });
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

  void _submit() {
    if (!_agreed) return;
    setState(() => _submitted = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: const Text('登录请求已提交（演示），未接入真实账号服务'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;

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
                _tabBody(c),
                const SizedBox(height: 18),
                _agreement(c),
                const SizedBox(height: 14),
                SettingsPrimaryButton(
                  label: _submitted ? '已提交（演示）' : '登录',
                  onPressed: _agreed ? _submit : null,
                ),
                const SizedBox(height: 10),
                Text(
                  '未勾选协议时无法登录；当前为界面演示，不会发送真实请求。',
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
        Container(
          width: 64,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [c.accent, c.accent.withValues(alpha: 0.7)],
            ),
          ),
          child: const Icon(Icons.graphic_eq, color: Colors.white, size: 34),
        ),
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

  Widget _tabBody(ZtColors c) {
    switch (_tab) {
      case 0:
        return _phoneForm(c);
      case 1:
        return _emailForm(c);
      default:
        return _qrPanel(c);
    }
  }

  Widget _phoneForm(ZtColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _fieldShell(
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
        ),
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

  Widget _emailForm(ZtColors c) {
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
        _fieldShell(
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
        ),
        const SizedBox(height: 8),
        Text(
          '邮箱登录与密码校验为演示占位，不会发送真实请求。',
          style: TextStyle(fontSize: 11, color: c.textTertiary, height: 1.45),
        ),
      ],
    );
  }

  Widget _qrPanel(ZtColors c) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        children: [
          Container(
            width: 188,
            height: 188,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(ZtRadii.lg),
            ),
            child: const Icon(Icons.qr_code_2, size: 156, color: Color(0xFF111111)),
          ),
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
      ),
    );
  }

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
