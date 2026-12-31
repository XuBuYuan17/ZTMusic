import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/sync_account_providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import 'settings_kit.dart';

/// 数据与账号：对照原仓库 `ZtAccountSettings` / `ZtAccountForm`
/// （登录与邀请码注册、跨设备同步开关与状态）加上 `Settings.svelte` 中 `data` 分类的
/// 清除播放历史、会员状态、登录状态等操作行。表单校验按原文语义保留；
/// Rust 核支持同步时，ZT 账号表单真实调用 PocketBase 登录/邀请码注册并写入同步会话，
/// 不可用时保持原来的本地演示行为。
class DataSettingsPage extends ConsumerStatefulWidget {
  const DataSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<DataSettingsPage> createState() => _DataSettingsPageState();
}

class _DataSettingsPageState extends ConsumerState<DataSettingsPage> {
  static final RegExp _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  bool _loggedIn = true;
  String _account = 'zt@demo.local';
  int _tab = 0;
  String _error = '';
  bool _obscure = true;

  bool _syncEnabled = true;
  bool _syncing = false;
  bool _syncDone = false;
  Timer? _syncTimer;
  Timer? _cookieTimer;

  bool _pairingOpen = false;
  String _historyMsg = '';
  String _cacheMsg = '';
  String _cookieMsg = '';

  final TextEditingController _serverCtrl =
      TextEditingController(text: 'https://sync.demo.local');
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _inviteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (ref.read(syncAccountAvailableProvider)) {
      _serverCtrl.text = defaultSyncBase;
    }
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _cookieTimer?.cancel();
    _serverCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _inviteCtrl.dispose();
    super.dispose();
  }

  void _snack(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(milliseconds: 1600)),
    );
  }

  String get _syncStatusText {
    if (!_syncEnabled) return '已关闭';
    if (_syncing) return '同步中…';
    if (_syncDone) return '已同步';
    return '待同步';
  }

  Future<void> _submit() async {
    final bool realAuth = ref.read(syncAccountAvailableProvider);
    if (realAuth && ref.read(syncAccountProvider).busy) return;
    final mail = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;
    final code = _inviteCtrl.text.trim();
    String error = '';
    if (!_emailPattern.hasMatch(mail)) {
      error = '请输入有效的邮箱';
    } else if (password.isEmpty) {
      error = '请输入密码';
    } else if (_tab == 1 && password.length < 8) {
      error = '密码至少 8 位';
    } else if (_tab == 1 && code.isEmpty) {
      error = '请输入邀请码';
    }
    if (error.isNotEmpty) {
      if (realAuth) ref.read(syncAccountProvider.notifier).clearError();
      setState(() => _error = error);
      return;
    }
    if (!realAuth) {
      setState(() {
        _error = '';
        _account = mail;
        _loggedIn = true;
        _syncDone = false;
        _passwordCtrl.clear();
        _inviteCtrl.clear();
      });
      _snack(_tab == 1 ? '已注册并登录 ZT 账户（演示）' : '已登录 ZT 账户（演示）');
      return;
    }
    final SyncAccountController controller = ref.read(syncAccountProvider.notifier);
    final String rawBase = _serverCtrl.text.trim();
    final String base = rawBase.isEmpty ? defaultSyncBase : rawBase;
    setState(() => _error = '');
    final bool ok;
    if (_tab == 1) {
      ok = await controller.register(
        email: mail,
        password: password,
        inviteCode: code,
        base: base,
      );
    } else {
      ok = await controller.login(
        email: mail,
        password: password,
        base: base,
      );
    }
    if (!mounted) return;
    final SyncAccountState account = ref.read(syncAccountProvider);
    if (!ok) {
      final String message = account.error.isEmpty ? '操作失败，请稍后再试' : account.error;
      setState(() => _error = message);
      return;
    }
    setState(() {
      _error = '';
      _passwordCtrl.clear();
      _inviteCtrl.clear();
      _syncDone = false;
    });
    if (_tab == 1 && !account.loggedIn) {
      setState(() => _tab = 0);
      _snack('注册成功，请登录');
      return;
    }
    _snack('已登录 ${account.email}');
  }

  void _startSync() {
    if (_syncing) return;
    _syncTimer?.cancel();
    setState(() {
      _syncing = true;
      _syncDone = false;
    });
    _syncTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _syncDone = true;
      });
    });
  }

  void _checkCookie() {
    _cookieTimer?.cancel();
    setState(() => _cookieMsg = '检测中…');
    _cookieTimer = Timer(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() => _cookieMsg = 'Cookie 有效（演示）');
    });
  }

  Future<void> _signOut() async {
    final ok = await _confirm(
      '退出登录',
      '退出后本机仍保留歌单与收藏，只是不再与 ZT 账户的其他设备同步。',
    );
    if (!ok) return;
    if (!mounted) return;
    _syncTimer?.cancel();
    _cookieTimer?.cancel();
    if (ref.read(syncAccountAvailableProvider)) {
      await ref.read(syncAccountProvider.notifier).logout();
      if (!mounted) return;
      setState(() {
        _error = '';
        _syncing = false;
        _syncDone = false;
        _pairingOpen = false;
        _tab = 0;
      });
      _snack('已退出 ZT 账户');
      return;
    }
    setState(() {
      _loggedIn = false;
      _error = '';
      _syncing = false;
      _syncDone = false;
      _pairingOpen = false;
    });
    _snack('已退出 ZT 账户（演示）');
  }

  Future<bool> _confirm(String title, String message) async {
    final c = ZtColors.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.elevated,
        title: Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.text)),
        content: Text(message, style: TextStyle(fontSize: 13, height: 1.5, color: c.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('取消', style: TextStyle(fontSize: 14, color: c.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text('确认', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.accent)),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool realAuth = ref.watch(syncAccountAvailableProvider);
    final SyncAccountState account = ref.watch(syncAccountProvider);
    final bool loggedIn = realAuth ? account.loggedIn : _loggedIn;
    final String accountEmail = realAuth ? account.email : _account;
    final bool busy = realAuth && account.busy;
    final String formError = realAuth && account.error.isNotEmpty ? account.error : _error;

    return SettingsSubpage(
      title: '数据与账号',
      isMobile: widget.isMobile,
      onBack: widget.onBack,
      children: <Widget>[
        const SettingsSectionTitle('ZT 账户'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: loggedIn
              ? _accountBlock(c, realAuth: realAuth, email: accountEmail)
              : _formBlock(c, realAuth: realAuth, busy: busy, errorText: formError),
        ),
        const SizedBox(height: 24),
        const SettingsSectionTitle('数据操作'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _actionRow(
                c,
                title: '清除播放历史',
                subtitle: '删除所有本地播放记录',
                action: _historyMsg.isEmpty ? '清除' : _historyMsg,
                danger: _historyMsg.isEmpty,
                onTap: () async {
                  final ok = await _confirm(
                    '清除播放历史',
                    '将删除本机所有播放记录，歌单与收藏不受影响。',
                  );
                  if (!ok) return;
                  if (!mounted) return;
                  setState(() => _historyMsg = '已清除');
                },
              ),
              const SettingsDivider(),
              _actionRow(
                c,
                title: '清除接口缓存',
                subtitle: '接口响应与播放地址 · 当前 12.4 MB',
                action: _cacheMsg.isEmpty ? '清除' : _cacheMsg,
                danger: _cacheMsg.isEmpty,
                onTap: () => setState(() => _cacheMsg = '已清除'),
              ),
              const SettingsDivider(),
              _actionRow(
                c,
                title: '导出歌单与收藏',
                subtitle: '导出为 JSON，含歌单、收藏与歌词绑定',
                action: '导出',
                onTap: () => _snack('导出需要选择保存位置，实验壳暂未接入（演示）'),
              ),
              const SettingsDivider(),
              _actionRow(
                c,
                title: '授权另一台哲听',
                subtitle: '扫码登录并迁移所选数据',
                action: _pairingOpen ? '收起' : '展开',
                expandable: true,
                onTap: () => setState(() => _pairingOpen = !_pairingOpen),
              ),
              if (_pairingOpen) _pairingPlaceholder(c),
              if (loggedIn) ...<Widget>[
                const SettingsDivider(),
                _actionRow(
                  c,
                  title: '会员状态',
                  subtitle: '用于判断高音质等账号权限',
                  action: 'VIP · 演示',
                  onTap: () => _snack('会员状态来自账号接口，实验壳未接入'),
                ),
                const SettingsDivider(),
                _actionRow(
                  c,
                  title: '登录状态',
                  subtitle: '检查当前 Cookie 是否仍然有效',
                  action: _cookieMsg.isEmpty ? '检测' : _cookieMsg,
                  actionIsAccent: true,
                  onTap: _checkCookie,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            realAuth
                ? 'ZT 账户登录与注册已接入同步服务；同步开关与数据操作仍为演示占位。'
                : '账号、同步与数据操作均为演示占位：表单只在本机校验，不会连接同步服务或网易云账号。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
        ),
        if (loggedIn) ...<Widget>[
          const SizedBox(height: 24),
          SettingsCard(
            padding: EdgeInsets.zero,
            child: ZtPressable(
              onTap: _signOut,
              hoverColor: c.hover,
              pressedScale: 0.995,
              semanticLabel: '退出登录',
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                alignment: Alignment.center,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.logout, size: 18, color: Color(0xFFFF7675)),
                    SizedBox(width: 8),
                    Text(
                      '退出登录',
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: Color(0xFFFF7675),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _accountBlock(ZtColors c, {required bool realAuth, required String email}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Text(
            '登录后可在多台哲听设备间同步偏好；新账号需使用邀请码注册。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [c.accent, c.accent.withValues(alpha: 0.65)],
                  ),
                ),
                child: Text(
                  email.isEmpty ? 'Z' : String.fromCharCode(email.runes.first).toUpperCase(),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      realAuth ? 'ZT 账户 · 已登录' : '演示账号 · 已登录',
                      style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.check_circle_outline, size: 20, color: Color(0xFF34C759)),
            ],
          ),
        ),
        const SettingsDivider(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 54),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        '跨设备同步',
                        style: TextStyle(
                          fontSize: 17,
                          height: 1.4,
                          fontWeight: FontWeight.w400,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _syncStatusText,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.5,
                          color: _syncing ? c.accent : c.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Switch(
                  value: _syncEnabled,
                  onChanged: (v) => setState(() {
                    _syncEnabled = v;
                    if (!v) _syncDone = false;
                  }),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: Text(
            '同步主题、强调色与移动底栏布局，以及本地曲库的收藏、歌单、歌单曲目和歌词'
            '绑定到同一 ZT 账户的其他设备。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
        ),
        if (_syncEnabled) ...<Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: <Widget>[
                _metaRow(c, '同步服务器', _serverCtrl.text),
                _metaRow(c, '最近同步', _syncDone ? '今天 刚刚' : '今天 21:04'),
                _metaRow(c, '本地曲库待同步', '3 条'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SettingsPrimaryButton(
              label: _syncing ? '正在同步…' : '立即同步',
              icon: _syncing ? null : Icons.sync,
              loading: _syncing,
              onPressed: _syncing ? null : _startSync,
            ),
          ),
          const SizedBox(height: 16),
        ] else ...<Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: <Widget>[
                _metaRow(c, '同步服务器', _serverCtrl.text),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }

  Widget _formBlock(
    ZtColors c, {
    required bool realAuth,
    required bool busy,
    required String errorText,
  }) {
    final bool locked = realAuth && busy;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '登录后可在多台哲听设备间同步偏好；新账号需使用邀请码注册。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              _formTab(c, 0, '登录', locked: locked),
              const SizedBox(width: 8),
              _formTab(c, 1, '邀请码注册', locked: locked),
            ],
          ),
          const SizedBox(height: 16),
          _field(
            label: '同步服务器',
            controller: _serverCtrl,
            hint: 'https://sync.example.com',
            keyboardType: TextInputType.url,
            enabled: !locked,
          ),
          _field(
            label: '邮箱',
            controller: _emailCtrl,
            hint: 'name@example.com',
            keyboardType: TextInputType.emailAddress,
            enabled: !locked,
          ),
          _field(
            label: '密码',
            controller: _passwordCtrl,
            hint: _tab == 1 ? '至少 8 位' : '请输入密码',
            obscure: _obscure,
            enabled: !locked,
            suffix: IconButton(
              onPressed: locked ? null : () => setState(() => _obscure = !_obscure),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
              icon: Icon(
                _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                size: 18,
                color: c.textTertiary,
              ),
              tooltip: _obscure ? '显示密码' : '隐藏密码',
            ),
          ),
          if (_tab == 1) ...<Widget>[
            _field(
              label: '邀请码',
              controller: _inviteCtrl,
              hint: '请输入邀请码',
              enabled: !locked,
            ),
            Text(
              '邀请码由管理员发放，每个邀请码只能注册一个账号。',
              style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 12),
          ],
          if (errorText.isNotEmpty) ...<Widget>[
            Text(
              errorText,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                height: 1.5,
                color: Color(0xFFFF7675),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SettingsPrimaryButton(
            label: locked ? '请稍候…' : (_tab == 1 ? '注册并登录' : '登录 ZT 账户'),
            icon: locked ? null : Icons.login,
            loading: locked,
            onPressed: locked ? null : _submit,
          ),
        ],
      ),
    );
  }

  Widget _formTab(ZtColors c, int index, String label, {required bool locked}) {
    final selected = _tab == index;
    return Expanded(
      child: ZtPressable(
        onTap: locked
            ? null
            : () {
                if (ref.read(syncAccountAvailableProvider)) {
                  ref.read(syncAccountProvider.notifier).clearError();
                }
                setState(() {
                  _tab = index;
                  _error = '';
                });
              },
        borderRadius: BorderRadius.circular(999),
        hoverColor: locked ? null : c.hover,
        pressedScale: 0.97,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? c.accentSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? c.accent : c.divider),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c.accent : c.textSecondary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required String label,
    required TextEditingController controller,
    required String hint,
    TextInputType? keyboardType,
    bool obscure = false,
    bool enabled = true,
    Widget? suffix,
  }) {
    final c = ZtColors.of(context);
    OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(ZtRadii.md),
          borderSide: BorderSide(color: color, width: width),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.textSecondary),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            obscureText: obscure,
            keyboardType: keyboardType,
            enabled: enabled,
            style: TextStyle(fontSize: 14, color: c.text),
            cursorColor: c.accent,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
              filled: true,
              fillColor: c.layer,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
              suffixIcon: suffix,
              enabledBorder: border(c.divider),
              disabledBorder: border(c.divider),
              focusedBorder: border(c.accent, 1.5),
              border: border(c.divider),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metaRow(ZtColors c, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 13, color: c.textSecondary)),
          ),
          Text(value, style: TextStyle(fontSize: 13, color: c.textTertiary)),
        ],
      ),
    );
  }

  Widget _pairingPlaceholder(ZtColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: c.layer,
          borderRadius: BorderRadius.circular(ZtRadii.md),
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.qr_code_2, size: 28, color: c.textTertiary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '二维码与已授权设备列表需要接入真实同步服务后显示；'
                '实验壳保留该入口，不生成配对码。',
                style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _actionRow(
    ZtColors c, {
    required String title,
    required String subtitle,
    required String action,
    bool danger = false,
    bool actionIsAccent = false,
    bool expandable = false,
    required VoidCallback onTap,
  }) {
    Color actionColor = c.textSecondary;
    if (danger) actionColor = const Color(0xFFFF7675);
    if (actionIsAccent) actionColor = c.accent;
    return SettingsRow(
      title: title,
      subtitle: subtitle,
      semanticLabel: title,
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            action,
            style: TextStyle(
              fontSize: 15,
              height: 1.4,
              fontWeight: FontWeight.w400,
              color: actionColor,
            ),
          ),
          if (expandable) ...<Widget>[
            const SizedBox(width: 2),
            Icon(
              _pairingOpen ? Icons.expand_less : Icons.expand_more,
              size: 18,
              color: c.textTertiary,
            ),
          ],
        ],
      ),
    );
  }
}
