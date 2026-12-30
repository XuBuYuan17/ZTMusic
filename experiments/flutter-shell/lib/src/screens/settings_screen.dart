import 'package:flutter/material.dart';

import '../native/zt_core.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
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
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        children: [
          const Text('设置',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          Card(
            color: Colors.white.withValues(alpha: 0.05),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Rust 内核（FFI）',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  _row('动态库', _available == true ? '已加载 zt_core' : '未加载（仅界面预览）'),
                  if (_available == true) _row('ABI', 'v$_abiVersion'),
                  if (_version != null && _version!.isNotEmpty)
                    _row('版本', _version!),
                  if (_error != null) _row('错误', _error!),
                  if (_hostChecks.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const Text('SSRF 白名单自检',
                        style: TextStyle(fontSize: 13, color: Colors.white54)),
                    const SizedBox(height: 4),
                    for (final entry in _hostChecks.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          children: [
                            Icon(
                              entry.value ? Icons.check_circle : Icons.cancel,
                              size: 16,
                              color: entry.value
                                  ? const Color(0xFF00C2A8)
                                  : const Color(0xFFFF7675),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(entry.key,
                                  style: const TextStyle(fontSize: 13)),
                            ),
                            Text(entry.value ? '允许' : '拒绝',
                                style: const TextStyle(
                                    fontSize: 12, color: Colors.white54)),
                          ],
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _probe,
                    child: const Text('重新检测'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Card(
            color: Colors.white24,
            elevation: 0,
            child: ListTile(
              title: Text('实验分支说明', style: TextStyle(fontSize: 14)),
              subtitle: Text(
                'experiment/flutter-ui：Flutter UI + Rust 核心 FFI 可行性验证。'
                '当前只有界面原型与 FFI 链路，播放、网络、数据库均未接入。',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 56,
            child: Text(label,
                style: const TextStyle(fontSize: 13, color: Colors.white54)),
          ),
          Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
        ],
      ),
    );
  }
}
