import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../sync/device_pairing.dart';
import 'settings_kit.dart';

class SyncSettingsPage extends StatefulWidget {
  const SyncSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  State<SyncSettingsPage> createState() => _SyncSettingsPageState();
}

class _SyncSettingsPageState extends State<SyncSettingsPage> {
  bool _syncing = false;
  bool _completed = false;
  Timer? _syncTimer;

  bool _syncPlaylists = true;
  bool _syncFavorites = true;
  bool _syncLyricPrefs = true;
  bool _syncLocalLibrary = false;

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

  void _startSync() {
    if (_syncing) return;
    _syncTimer?.cancel();
    setState(() {
      _syncing = true;
      _completed = false;
    });
    _syncTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _syncing = false;
        _completed = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '同步设置', showBrand: widget.isMobile, onBack: widget.onBack),
        const SizedBox(height: 18),
        SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [c.accent, c.accent.withValues(alpha: 0.65)],
                      ),
                    ),
                    child: const Text(
                      'S',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'ZT 同步账号',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: c.text,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: c.accentSoft,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '已登录',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: c.accent,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'sync@demo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.textSecondary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _syncing
                              ? '正在同步…'
                              : _completed
                                  ? '上次同步 刚刚'
                                  : '上次同步 2 分钟前',
                          style: TextStyle(fontSize: 11, color: c.textTertiary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.check_circle_outline,
                    size: 20,
                    color: Color(0xFF34C759),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SettingsPrimaryButton(
                label: _syncing
                    ? '同步中…'
                    : _completed
                        ? '已完成'
                        : '立即同步',
                icon: _completed ? Icons.check : Icons.sync,
                loading: _syncing,
                onPressed: _syncing ? null : _startSync,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SettingsSectionTitle('同步内容'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              _switchRow(
                '歌单',
                '我创建与收藏的歌单',
                _syncPlaylists,
                (v) => setState(() => _syncPlaylists = v),
              ),
              Divider(height: 1, color: c.divider),
              _switchRow(
                '收藏',
                '喜欢的歌曲与专辑',
                _syncFavorites,
                (v) => setState(() => _syncFavorites = v),
              ),
              Divider(height: 1, color: c.divider),
              _switchRow(
                '歌词偏好',
                '歌词字号、对齐方式与显示选项',
                _syncLyricPrefs,
                (v) => setState(() => _syncLyricPrefs = v),
              ),
              Divider(height: 1, color: c.divider),
              _switchRow(
                '本地曲库',
                '仅同步本机音乐文件的元数据，不传输音频文件',
                _syncLocalLibrary,
                (v) => setState(() => _syncLocalLibrary = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SettingsSectionTitle('冲突策略'),
        SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '较新优先',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: c.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '同一项在两台设备都被修改时',
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '以修改时间较新的一方为准；歌单与收藏按条目合并，一端删除不会覆盖另一端的全部内容。'
                '自动合并失败时保留本地副本，并在下次同步时重试。',
                style: TextStyle(fontSize: 12, color: c.textSecondary, height: 1.6),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const DevicePairingCard(),
        const SizedBox(height: 12),
        Text(
          '同步账号与同步过程均为演示数据，未连接真实同步服务。',
          style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
        ),
      ],
    );
  }

  Widget _switchRow(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: SettingsSwitchRow(
        title: title,
        subtitle: subtitle,
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}
