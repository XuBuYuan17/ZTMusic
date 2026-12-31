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
import '../state/sync_account_providers.dart';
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

  static const double _groupGap = 24;

  /// 与 `pubspec.yaml` 的 0.1.0+1 对齐，和关于设置页取同一个版本号。
  static const String _appVersion = '0.1.0';

  @override
  Widget build(BuildContext context) {
    final sub = _subPage();
    if (sub != null) return sub;
    return _home();
  }

  /// 设置首页，对照 `pages/Settings.svelte` 的 `category === null` 分支 +
  /// `settings-navigation.ts` 的 `settingsCategoryGroups`：
  /// 带强调色竖条的大标题 + 按 group 分组的实心卡片，组内行是
  /// 「30px 强调色图标 / 17px 常规字重标题 / 右侧摘要」，行间 58px 起描边。
  Widget _home() {
    final c = ZtColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bool android = Theme.of(context).platform == TargetPlatform.android;
    final bool mobile = widget.isMobile;
    final double pad = mobile ? 16.0 : 8.0;
    // 原版 `--settings-group`：浅色 #fff，深色 #1c1c1e。
    final Color group = isDark ? const Color(0xFF1C1C1E) : Colors.white;
    final bool realAuth = ref.watch(syncAccountAvailableProvider);
    final bool loggedIn =
        realAuth ? ref.watch(syncAccountProvider).loggedIn : true;
    final ThemeMode mode = ref.watch(themeModeProvider);

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, mobile ? 10 : 8, pad, 28),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            // 原版 `.m-settings { max-width: 840px; margin-inline: auto }`。
            constraints: const BoxConstraints(maxWidth: 840),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (mobile)
                  ZtPageTitle(
                    title: '设置',
                    showBrand: true,
                    onBack: widget.onBack,
                  )
                else
                  _title(c),
                const SizedBox(height: _groupGap),
                _groupCard(group, <Widget>[
                  _entry(
                    c,
                    icon: Icons.light_mode_outlined,
                    label: '外观',
                    value: mode == ThemeMode.light ? '浅色' : '深色',
                    onTap: () => _openSub(_SettingsSub.appearance),
                  ),
                  _rowDivider(c),
                  _entry(
                    c,
                    icon: Icons.lyrics_outlined,
                    label: '播放与歌词',
                    value: '极高',
                    onTap: () => _openSub(_SettingsSub.playback),
                  ),
                ]),
                const SizedBox(height: _groupGap),
                _groupCard(group, <Widget>[
                  _entry(
                    c,
                    icon: Icons.library_music_outlined,
                    label: '音源管理',
                    value: '2 个已启用',
                    onTap: () => _openSub(_SettingsSub.audioSource),
                  ),
                  if (android) ...<Widget>[
                    _rowDivider(c),
                    _entry(
                      c,
                      icon: Icons.grid_view,
                      label: 'Android 功能',
                      value: '歌词与权限',
                      onTap: () => _openSub(_SettingsSub.android),
                    ),
                  ],
                ]),
                const SizedBox(height: _groupGap),
                _groupCard(group, <Widget>[
                  _entry(
                    c,
                    icon: Icons.settings_outlined,
                    label: '通用',
                    value: '中文',
                    onTap: () => _openSub(_SettingsSub.general),
                  ),
                  _rowDivider(c),
                  _entry(
                    c,
                    icon: Icons.person_outline,
                    label: '数据与账号',
                    value: loggedIn ? '已登录' : '未登录',
                    onTap: () => _openSub(_SettingsSub.data),
                  ),
                  _rowDivider(c),
                  _entry(
                    c,
                    icon: Icons.sync,
                    label: '同步设置',
                    value: '设备配对与迁移',
                    onTap: () => _openSub(_SettingsSub.sync),
                  ),
                  _rowDivider(c),
                  _entry(
                    c,
                    icon: Icons.folder_outlined,
                    label: '高级',
                    value: 'API 与缓存',
                    onTap: () => _openSub(_SettingsSub.advanced),
                  ),
                  _rowDivider(c),
                  _entry(
                    c,
                    icon: Icons.info_outline,
                    label: '关于',
                    value: 'v$_appVersion',
                    onTap: () => _openSub(_SettingsSub.about),
                  ),
                ]),
                const SizedBox(height: _groupGap),
                _groupCard(group, <Widget>[
                  _entry(
                    c,
                    icon: Icons.account_circle_outlined,
                    label: '个人主页',
                    value: '演示资料',
                    onTap: () => _openSub(_SettingsSub.profile),
                  ),
                  _rowDivider(c),
                  _entry(
                    c,
                    icon: Icons.login,
                    label: '登录页',
                    value: '演示界面',
                    onTap: () => _openSub(_SettingsSub.login),
                  ),
                ]),
                const SizedBox(height: _groupGap),
                _groupPanel(group, _corePanel(c)),
                const SizedBox(height: _groupGap),
                _groupPanel(group, _notePanel(c)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// `.m-settings-title`：左侧 4px 强调色竖条 + 34px 标题。
  Widget _title(ZtColors c) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Row(
        children: <Widget>[
          Container(
            width: 4,
            height: 29,
            decoration: BoxDecoration(
              color: c.accent,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '设置',
            style: TextStyle(
              fontSize: 34,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: c.text,
            ),
          ),
        ],
      ),
    );
  }

  /// `.m-settings-list`：分组卡片，圆角 12、无描边、内容裁切。
  Widget _groupCard(Color group, List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: group,
        borderRadius: BorderRadius.circular(ZtRadii.md),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  /// 同一卡片外观下的带内边距面板（内核检测、实验说明）。
  Widget _groupPanel(Color group, Widget child) {
    return _groupCard(group, <Widget>[
      Padding(padding: const EdgeInsets.all(16), child: child),
    ]);
  }

  /// `.m-settings-entry + .m-settings-entry::before`：左侧从 58px 起描边。
  Widget _rowDivider(ZtColors c) =>
      Divider(height: 1, thickness: 1, indent: 58, color: c.divider);

  Widget _entry(
    ZtColors c, {
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onTap,
  }) {
    return ZtPressable(
      onTap: onTap,
      hoverColor: c.hover,
      pressedScale: 0.995,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 30,
              height: 30,
              child: Center(child: Icon(icon, size: 21, color: c.accent)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.4,
                  fontWeight: FontWeight.w400,
                  color: c.text,
                ),
              ),
            ),
            const SizedBox(width: 12),
            // 原版 `.m-settings-entry .m-row-value { max-width: 30% }`。
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 240),
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _corePanel(ZtColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('Rust 内核（FFI）',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text)),
        const SizedBox(height: 10),
        _kv(c, '动态库', _available == true ? '已加载 zt_core' : '未加载（仅界面预览）'),
        if (_available == true) _kv(c, 'ABI', 'v$_abiVersion'),
        if (_version != null && _version!.isNotEmpty) _kv(c, '版本', _version!),
        if (_available == true) _kv(c, '能力', _caps),
        if (_error != null) _kv(c, '错误', _error!),
        if (_hostChecks.isNotEmpty) ...<Widget>[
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
        _textAction(c, label: '重新检测', onTap: _probe),
      ],
    );
  }

  Widget _notePanel(ZtColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text('实验分支说明',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
        const SizedBox(height: 6),
        Text(
          'experiment/flutter-ui：Flutter UI + Rust 核心 FFI 可行性验证。'
          '当前界面用演示数据，播放、网络、数据库均未接入。',
          style: TextStyle(fontSize: 12, color: c.textSecondary, height: 1.5),
        ),
      ],
    );
  }

  /// `.m-text-action`：36 高强调色文字按钮（primary-container 底）。
  Widget _textAction(ZtColors c, {required String label, required VoidCallback onTap}) {
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      hoverColor: c.hover,
      pressedScale: 0.97,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.accentSoft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.accent),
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
