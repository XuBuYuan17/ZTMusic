import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import '../settings/settings_kit.dart';

/// WebDAV 连接面板（对照 `components/local-music/WebDavPanel.svelte`）。
///
/// 当前只做界面层：本地校验 + 1.2 秒假等待 + 结果提示，凭据仅存在 State 里，
/// 不落盘、不发请求。真实实现需在原生侧补 PROPFIND 后替换 [_connect] / [_browse]。
class WebDavPanel extends StatefulWidget {
  const WebDavPanel({super.key});

  @override
  State<WebDavPanel> createState() => _WebDavPanelState();
}

enum _Phase { idle, connecting, connected, failed }

class _WebDavPanelState extends State<WebDavPanel> {
  static const Color _success = Color(0xFF34C759);

  final TextEditingController _url = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _remotePath = TextEditingController();

  bool _obscure = true;
  bool _touchedUrl = false;
  bool _touchedUsername = false;
  bool _touchedPassword = false;

  _Phase _phase = _Phase.idle;
  String _message = '';

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _password.dispose();
    _remotePath.dispose();
    super.dispose();
  }

  bool get _connecting => _phase == _Phase.connecting;
  bool get _connected => _phase == _Phase.connected;

  bool get _formReady =>
      _url.text.trim().isNotEmpty &&
      _username.text.trim().isNotEmpty &&
      _password.text.isNotEmpty;

  String get _hostLabel {
    final url = _url.text.trim();
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isEmpty ? url : host;
  }

  void _connect() {
    if (!_formReady || _connecting) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _phase = _Phase.connecting;
      _message = '';
    });
    unawaited(_simulate());
  }

  Future<void> _simulate() async {
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (!mounted) return;
    final url = _url.text.trim().toLowerCase();
    final bool reachable =
        url.startsWith('http://') || url.startsWith('https://');
    setState(() {
      if (reachable) {
        _phase = _Phase.connected;
        _message = '连接成功（演示）· 未发起真实网络请求';
      } else {
        _phase = _Phase.failed;
        _message = '连接失败：地址需以 http:// 或 https:// 开头';
      }
    });
  }

  void _browse() {
    setState(() => _message = '目录浏览需在原生侧实现 WebDAV PROPFIND');
  }

  void _disconnect() {
    setState(() {
      _phase = _Phase.idle;
      _message = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final urlError =
        _touchedUrl && _url.text.trim().isEmpty ? '请输入服务器地址' : null;
    final usernameError =
        _touchedUsername && _username.text.trim().isEmpty ? '请输入用户名' : null;
    final passwordError =
        _touchedPassword && _password.text.isEmpty ? '请输入密码' : null;

    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.cloud_outlined, size: 18, color: c.textSecondary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '连接 WebDAV 曲库',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: c.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _statusPill(c),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '凭据仅保存在本次界面状态中，不会写入磁盘，也不会发送请求。',
            style: TextStyle(
              fontSize: 11.5,
              height: 1.45,
              color: c.textTertiary,
            ),
          ),
          const SizedBox(height: 14),
          _field(
            c: c,
            label: '服务器地址',
            controller: _url,
            hint: 'https://example.com/dav/music/',
            icon: Icons.dns_outlined,
            keyboardType: TextInputType.url,
            error: urlError,
            onTouch: () => setState(() => _touchedUrl = true),
          ),
          const SizedBox(height: 12),
          _field(
            c: c,
            label: '用户名',
            controller: _username,
            hint: 'WebDAV 账号',
            icon: Icons.person_outline,
            error: usernameError,
            onTouch: () => setState(() => _touchedUsername = true),
          ),
          const SizedBox(height: 12),
          _field(
            c: c,
            label: '密码',
            controller: _password,
            hint: '仅保存到本次会话',
            icon: Icons.lock_outline,
            error: passwordError,
            obscure: _obscure,
            onTouch: () => setState(() => _touchedPassword = true),
            suffix: IconButton(
              onPressed: () => setState(() => _obscure = !_obscure),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              icon: Icon(
                _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                size: 18,
                color: c.textTertiary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _field(
            c: c,
            label: '远端路径',
            controller: _remotePath,
            hint: '/music，留空则使用根目录',
            icon: Icons.folder_open_outlined,
          ),
          const SizedBox(height: 14),
          if (_message.isNotEmpty) _messageLine(c),
          SettingsPrimaryButton(
            label: _connecting
                ? '连接中…'
                : _connected
                    ? '重新连接'
                    : '连接',
            icon: Icons.link,
            loading: _connecting,
            onPressed: _formReady && !_connecting ? _connect : null,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              _textAction(
                c,
                label: '浏览目录',
                onTap: _connected ? _browse : null,
              ),
              if (_connected)
                _textAction(c, label: '断开连接', onTap: _disconnect),
              if (!_formReady)
                _textAction(c, label: '填写地址与账号后可连接', onTap: null),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusPill(ZtColors c) {
    final String label;
    final Color color;
    if (_phase == _Phase.connected) {
      label = '已连接';
      color = _success;
    } else if (_phase == _Phase.connecting) {
      label = '连接中';
      color = c.textSecondary;
    } else if (_phase == _Phase.failed) {
      label = '失败';
      color = c.accent;
    } else {
      label = '未连接';
      color = c.textTertiary;
    }
    return AnimatedContainer(
      duration: ZtMotion.effective(context, ZtMotion.fast),
      curve: ZtMotion.standard,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _messageLine(ZtColors c) {
    final bool isError = _phase == _Phase.failed;
    final Color color = isError ? c.accent : _success;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AnimatedSwitcher(
        duration: ZtMotion.effective(context, ZtMotion.medium),
        switchInCurve: ZtMotion.standard,
        child: Container(
          key: ValueKey<String>(_message),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(ZtRadii.sm),
            border: Border.all(color: color.withValues(alpha: 0.32)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isError ? Icons.error_outline : Icons.check_circle_outline,
                size: 16,
                color: color,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _message,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: color,
                  ),
                ),
              ),
              if (_connected)
                Text(
                  _hostLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: c.textTertiary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _textAction(
    ZtColors c, {
    required String label,
    required VoidCallback? onTap,
  }) {
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      hoverColor: onTap == null ? null : c.hover,
      semanticLabel: label,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: onTap == null ? c.textTertiary : c.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _field({
    required ZtColors c,
    required String label,
    required TextEditingController controller,
    required String hint,
    String? error,
    IconData? icon,
    TextInputType? keyboardType,
    bool obscure = false,
    VoidCallback? onTouch,
    Widget? suffix,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: c.textSecondary,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          decoration: BoxDecoration(
            color: c.elevated,
            borderRadius: BorderRadius.circular(ZtRadii.sm),
            border: Border.all(color: error != null ? c.accent : c.divider),
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: c.textTertiary),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: TextField(
                  controller: controller,
                  obscureText: obscure,
                  keyboardType: keyboardType,
                  cursorColor: c.accent,
                  style: TextStyle(fontSize: 14, color: c.text),
                  onChanged: (_) => onTouch?.call(),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: hint,
                    hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              if (suffix != null) suffix,
            ],
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(left: 2, top: 6),
            child: Text(
              error,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.3,
                color: c.accent,
              ),
            ),
          ),
      ],
    );
  }
}
