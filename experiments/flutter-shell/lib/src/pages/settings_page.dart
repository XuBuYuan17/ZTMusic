import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/zt_core.dart';
import '../state/providers.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  bool? _available;
  int? _abiVersion;
  String? _version;
  String? _error;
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

  @override
  Widget build(BuildContext context) {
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
