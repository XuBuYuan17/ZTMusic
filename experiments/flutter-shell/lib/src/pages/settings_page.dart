import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/login_page.dart';
import '../features/auth/profile_page.dart';
import '../features/settings/about_settings_page.dart';
import '../features/settings/advanced_settings_page.dart';
import '../features/settings/android_settings_page.dart';
import '../features/settings/appearance_settings_page.dart';
import '../features/settings/audio_source_settings_page.dart';
import '../features/settings/data_settings_page.dart';
import '../features/settings/general_settings_page.dart';
import '../features/settings/playback_settings_page.dart';
import '../features/settings/sync_settings_page.dart';
import '../native/zt_core.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';
import '../widgets/pressable.dart';

enum _SettingsSub {
  appearance,
  playback,
  audioSource,
  sync,
  general,
  data,
  advanced,
  android,
  about,
  profile,
  login,
}

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  _SettingsSub? _sub;
  bool? _available;
  int? _abiVersion;
  String? _version;
  String? _error;
  String _caps = '';
  Map<String, bool> _hostChecks = const {};

  static const _probeHosts = [
    'music.xubuyuan.top',
    'music.163.com',
    'interface.music.163.com',
    'interface3.music.163.com',
    'attacker-music.163.com',
    'example.com',
  ];

  @override
  void initState() {
    super.initState();
    _probe();
  }

  void _probe() {
    final core = ZtCore.maybe;
    if (core == null) {
      setState(() {
        _available = false;
        _abiVersion = null;
        _version = null;
        _hostChecks = const {};
        _error = null;
      });
      return;
    }
    try {
      setState(() {
        _available = true;
        _abiVersion = core.abiVersion;
        _version = core.version;
        final caps = <String>[
          if (core.supportsApiRequest) '网络代理',
          if (core.supportsDb) '数据库',
          if (core.supportsDbInvoke) '数据分发',
          if (core.supportsWebdav) 'WebDAV',
          if (core.supportsSync) '同步',
          if (core.supportsMedia) '媒体会话',
          if (core.supportsNagi) 'Nagi 桥',
          if (core.supportsBili) 'B站',
          if (core.supportsBiliAudio) 'B站音频代理',
          if (core.supportsSources) '音源注册表',
        ];
        _caps = caps.isEmpty ? '仅基础导出' : caps.join(' · ');
        _hostChecks = {
          for (final host in _probeHosts) host: core.hostAllowed(host),
        };
        _error = null;
      });
    } catch (e) {
      setState(() {
        _available = false;
        _error = '$e';
      });
    }
  }

  void _openSub(_SettingsSub sub) => setState(() => _sub = sub);

  void _closeSub() => setState(() => _sub = null);

  Widget? _subPage() {
    final mobile = widget.isMobile;
    switch (_sub) {
      case null:
        return null;
      case _SettingsSub.appearance:
        return AppearanceSettingsPage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.playback:
        return PlaybackSettingsPage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.audioSource:
        return AudioSourceSettingsPage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.sync:
        return SyncSettingsPage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.profile:
        return ProfilePage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.login:
        return LoginPage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.general:
        return GeneralSettingsPage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.data:
        return DataSettingsPage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.advanced:
        return AdvancedSettingsPage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.android:
        return AndroidSettingsPage(isMobile: mobile, onBack: _closeSub);
      case _SettingsSub.about:
        return AboutSettingsPage(isMobile: mobile, onBack: _closeSub);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sub = _subPage();
    if (sub != null) return sub;
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '设置', showBrand: widget.isMobile, onBack: widget.onBack),
        const SizedBox(height: 16),
        _card(
          c,
          Column(
            children: [
              _navRow(c, Icons.palette_outlined, '外观与主题', () => _openSub(_SettingsSub.appearance)),
              Divider(height: 1, color: c.divider),
              _navRow(c, Icons.play_circle_outline, '播放设置', () => _openSub(_SettingsSub.playback)),
              Divider(height: 1, color: c.divider),
              _navRow(c, Icons.library_music_outlined, '音源设置', () => _openSub(_SettingsSub.audioSource)),
              Divider(height: 1, color: c.divider),
              _navRow(c, Icons.sync, '同步与账号', () => _openSub(_SettingsSub.sync)),
              Divider(height: 1, color: c.divider),
              _navRow(c, Icons.person_outline, '个人主页', () => _openSub(_SettingsSub.profile)),
              Divider(height: 1, color: c.divider),
              _navRow(c, Icons.login, '登录页', () => _openSub(_SettingsSub.login)),
              Divider(height: 1, color: c.divider),
              _navRow(c, Icons.tune, '通用', () => _openSub(_SettingsSub.general)),
              Divider(height: 1, color: c.divider),
              _navRow(c, Icons.folder_shared_outlined, '数据与账号', () => _openSub(_SettingsSub.data)),
              Divider(height: 1, color: c.divider),
              _navRow(c, Icons.build_outlined, '高级', () => _openSub(_SettingsSub.advanced)),
              if (Theme.of(context).platform == TargetPlatform.android) ...[
                Divider(height: 1, color: c.divider),
                _navRow(c, Icons.android, 'Android 专属', () => _openSub(_SettingsSub.android)),
              ],
              Divider(height: 1, color: c.divider),
              _navRow(c, Icons.info_outline, '关于设置', () => _openSub(_SettingsSub.about)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          c,
          Column(
            children: [
              _row(
                c,
                Icon(isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
                    size: 18, color: c.textSecondary),
                '主题模式',
                isDark ? '深色' : '浅色',
                trailing: Switch(
                  value: isDark,
                  onChanged: (v) {
                    ref.read(themeModeProvider.notifier).state =
                        v ? ThemeMode.dark : ThemeMode.light;
                  },
                ),
              ),
              Divider(height: 16, color: c.divider),
              _row(
                c,
                Icon(Icons.aspect_ratio, size: 18, color: c.textSecondary),
                '布局模式',
                '自动（窗口宽 > 高 时用桌面外壳）',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Rust 内核（FFI）',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text)),
              const SizedBox(height: 10),
              _kv(c, '动态库', _available == true ? '已加载 zt_core' : '未加载（仅界面预览）'),
              if (_available == true) _kv(c, 'ABI', 'v$_abiVersion'),
              if (_version != null && _version!.isNotEmpty) _kv(c, '版本', _version!),
              if (_available == true) _kv(c, '能力', _caps),
              if (_error != null) _kv(c, '错误', _error!),
              if (_hostChecks.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text('SSRF 白名单自检', style: TextStyle(fontSize: 12, color: c.textTertiary)),
                const SizedBox(height: 4),
                for (final entry in _hostChecks.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Icon(
                          entry.value ? Icons.check_circle : Icons.cancel,
                          size: 15,
                          color: entry.value ? const Color(0xFF00C2A8) : const Color(0xFFFF7675),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(entry.key, style: TextStyle(fontSize: 12, color: c.text)),
                        ),
                        Text(entry.value ? '允许' : '拒绝',
                            style: TextStyle(fontSize: 11, color: c.textTertiary)),
                      ],
                    ),
                  ),
              ],
              const SizedBox(height: 10),
              OutlinedButton(onPressed: _probe, child: const Text('重新检测')),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('实验分支说明',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
              const SizedBox(height: 6),
              Text(
                'experiment/flutter-ui：Flutter UI + Rust 核心 FFI 可行性验证。'
                '当前界面用演示数据，播放、网络、数据库均未接入。',
                style: TextStyle(fontSize: 12, color: c.textSecondary, height: 1.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(ZtColors c, Widget child) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
      ),
      child: child,
    );
  }

  Widget _row(ZtColors c, Widget leading, String label, String value, {Widget? trailing}) {
    return Row(
      children: [
        leading,
        const SizedBox(width: 10),
        Text(label, style: TextStyle(fontSize: 14, color: c.text)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 12, color: c.textSecondary),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 4), trailing],
      ],
    );
  }

  Widget _navRow(ZtColors c, IconData icon, String label, VoidCallback onTap) {
    return ZtPressable(
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      semanticLabel: label,
      pressedScale: 0.985,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
        child: Row(
          children: [
            Icon(icon, size: 19, color: c.textSecondary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: TextStyle(fontSize: 14, color: c.text)),
            ),
            Icon(Icons.chevron_right, size: 18, color: c.textTertiary),
          ],
        ),
      ),
    );
  }

  Widget _kv(ZtColors c, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(label, style: TextStyle(fontSize: 12, color: c.textTertiary)),
          ),
          Expanded(child: Text(value, style: TextStyle(fontSize: 13, color: c.text))),
        ],
      ),
    );
  }
}
