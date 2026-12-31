import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/local_music_providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import '../settings/settings_kit.dart';

/// WebDAV 连接面板（对照 `components/local-music/WebDavPanel.svelte`）。
///
/// Rust 核支持 WebDAV（[localMusicServiceAvailableProvider]）时走真实
/// `webdavListAudio`（经 [webDavListProvider]，默认在 worker isolate 执行），
/// 成功后把曲目写入 [localMusicProvider]；否则保持演示行为：本地校验 +
/// 1.2 秒假等待 + 结果提示，不发请求。凭据仅存在 State 里，不落盘。
class WebDavPanel extends ConsumerStatefulWidget {
  const WebDavPanel({super.key, this.onConnectedChanged});

  /// 连接状态回抛给页面：页头的 WebDAV 胶囊（原版 `.local-webdav-pill`）
  /// 需要在连接成功后从「连接 WebDAV」变成「WebDAV · 已连接」。
  final ValueChanged<bool>? onConnectedChanged;

  @override
  ConsumerState<WebDavPanel> createState() => _WebDavPanelState();
}

enum _Phase { idle, connecting, connected, failed }

class _WebDavPanelState extends ConsumerState<WebDavPanel> {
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
  Timer? _demoTimer;
  int _attempt = 0;

  @override
  void dispose() {
    _demoTimer?.cancel();
    _url.dispose();
    _username.dispose();
    _password.dispose();
    _remotePath.dispose();
    super.dispose();
  }

  bool get _connecting => _phase == _Phase.connecting;
  bool get _connected => _phase == _Phase.connected;

  void _syncConnected() => widget.onConnectedChanged?.call(_connected);

  bool get _formReady =>
      _url.text.trim().isNotEmpty &&
      _username.text.trim().isNotEmpty &&
      _password.text.isNotEmpty;

  String get _hostLabel {
    final url = _url.text.trim();
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isEmpty ? url : host;
  }

  bool get _reachableAddress {
    final url = _url.text.trim().toLowerCase();
    return url.startsWith('http://') || url.startsWith('https://');
  }

  void _connect() {
    if (!_formReady || _connecting) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final bool real = ref.read(localMusicServiceAvailableProvider);
    if (real) {
      ++_attempt;
      if (!_reachableAddress) {
        setState(() {
          _phase = _Phase.failed;
          _message = '连接失败：地址需以 http:// 或 https:// 开头';
        });
        _syncConnected();
        return;
      }
      setState(() {
        _phase = _Phase.connecting;
        _message = '';
      });
      unawaited(_connectReal());
      return;
    }
    setState(() {
      _phase = _Phase.connecting;
      _message = '';
    });
    _demoTimer?.cancel();
    _demoTimer = Timer(const Duration(milliseconds: 1200), _finishDemo);
  }

  void _finishDemo() {
    _demoTimer = null;
    if (!mounted) return;
    final bool reachable = _reachableAddress;
    setState(() {
      if (reachable) {
        _phase = _Phase.connected;
        _message = '连接成功（演示）· 未发起真实网络请求';
      } else {
        _phase = _Phase.failed;
        _message = '连接失败：地址需以 http:// 或 https:// 开头';
      }
    });
    _syncConnected();
  }

  Future<void> _connectReal() async {
    final int attempt = _attempt;
    final String url = joinWebDavUrl(_url.text, _remotePath.text);
    final String username = _username.text.trim();
    final String password = _password.text;
    final LocalMusicController controller = ref.read(localMusicProvider.notifier);
    final bool ok = await controller.loadWebDav(
      url: url,
      username: username,
      password: password,
    );
    if (!mounted || attempt != _attempt) return;
    final LocalMusicState result = ref.read(localMusicProvider);
    setState(() {
      if (ok) {
        _phase = _Phase.connected;
        _message = '已连接（${result.remoteTracks.length} 首音频）';
      } else {
        _phase = _Phase.failed;
        _message = '连接失败：${result.error ?? 'WebDAV 列表加载失败'}';
      }
    });
    _syncConnected();
  }

  void _browse() {
    setState(() => _message = '目录浏览需在原生侧实现 WebDAV PROPFIND');
  }

  void _disconnect() {
    _demoTimer?.cancel();
    _demoTimer = null;
    ++_attempt;
    ref.read(localMusicProvider.notifier).clear();
    setState(() {
      _phase = _Phase.idle;
      _message = '';
    });
    _syncConnected();
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool real = ref.watch(localMusicServiceAvailableProvider);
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
            real
                ? '凭据仅保存在本次界面状态中，不会写入磁盘；连接时向服务器发起 WebDAV 目录扫描。'
                : '凭据仅保存在本次界面状态中，不会写入磁盘，也不会发送请求。',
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
          // 原版只有「已连接」胶囊带呼吸绿点（WebDavPanel.svelte:33）。
          ZtWebDavDot(color: color, size: 6, breathe: _connected),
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

/// `.local-webdav-dot`（`styles/local-music.css:59-60,63`）：已连接时的 7px 绿点，
/// 带 `animation: local-breathe 2.4s ease-in-out infinite` 的外扩光晕，
/// `0%,100% { box-shadow: 0 0 0 0 rgba(48,199,89,.42) }` →
/// `50% { box-shadow: 0 0 0 4px transparent; opacity: .72 }`。
/// 用 1.2s 往复（`alternate`）等价还原 2.4s 的一个来回；reduced-motion 与
/// FLUTTER_TEST（常驻循环会让 `pumpAndSettle` 卡死）下停在静态帧。
class ZtWebDavDot extends StatefulWidget {
  const ZtWebDavDot({
    super.key,
    required this.color,
    this.breathe = true,
    this.size = 7,
  });

  final Color color;
  final bool breathe;

  /// 原版 `.local-webdav-dot` 是 7px；状态胶囊里的小点沿用调用方的尺寸。
  final double size;

  @override
  State<ZtWebDavDot> createState() => _ZtWebDavDotState();
}

class _ZtWebDavDotState extends State<ZtWebDavDot>
    with SingleTickerProviderStateMixin {
  static final bool _animationsEnabled =
      !Platform.environment.containsKey('FLUTTER_TEST');

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.breathe || !_animationsEnabled || ZtMotion.reduced(context)) return;
    _controller.repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_controller.isAnimating) {
      return Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      );
    }
    final double t = Curves.easeInOut.transform(_controller.value);
    return Opacity(
      opacity: 1 - 0.28 * t,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: widget.color.withValues(alpha: 0.42 * (1 - t)),
              spreadRadius: 4 * t,
            ),
          ],
        ),
      ),
    );
  }
}
