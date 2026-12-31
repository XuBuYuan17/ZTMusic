import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/sync_scheduler.dart';
import '../../state/account_providers.dart';
import '../../state/sync_providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../sync/device_pairing.dart';
import 'settings_kit.dart';

class SyncSettingsPage extends ConsumerStatefulWidget {
  const SyncSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<SyncSettingsPage> createState() => _SyncSettingsPageState();
}

class _SyncSettingsPageState extends ConsumerState<SyncSettingsPage> {
  bool _syncing = false;
  bool _completed = false;
  Timer? _syncTimer;

  bool _syncPlaylists = true;
  bool _syncFavorites = true;
  bool _syncLyricPrefs = true;
  bool _syncLocalLibrary = false;

  @override
  void initState() {
    super.initState();
    if (ref.read(syncEnabledProvider)) {
      final SyncScheduler scheduler = ref.read(syncSchedulerProvider);
      final int userId = _resolveLocalUserId(ref.read(accountProvider));
      unawaited(scheduler.refreshStatus(userId));
    }
  }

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

  Future<void> _startRealSync() async {
    final int userId = _resolveLocalUserId(ref.read(accountProvider));
    final SyncScheduler scheduler = ref.read(syncSchedulerProvider);
    await scheduler.flushNow(userId);
  }

  static int _resolveLocalUserId(AccountState account) {
    final String? uid = account.uid?.trim();
    if (uid != null && uid.isNotEmpty) {
      final int? parsed = int.tryParse(uid);
      if (parsed != null) return parsed;
    }
    return demoLocalUserId;
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;
    final bool syncEnabled = ref.watch(syncEnabledProvider);
    final AccountState account = ref.watch(accountProvider);

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '同步设置', showBrand: widget.isMobile, onBack: widget.onBack),
        const SizedBox(height: 18),
        if (syncEnabled)
          _realSyncCard(c, account)
        else
          _demoSyncCard(c, account),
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
          syncEnabled
              ? '同步过程由 Rust 内核调度；同步项开关、冲突策略与设备配对仍为本地设置，未配置同步会话时会如实显示错误。'
              : '同步账号与同步过程均为演示数据，未连接真实同步服务。',
          style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
        ),
      ],
    );
  }

  Widget _demoSyncCard(ZtColors c, AccountState account) {
    final String statusText = _syncing
        ? '正在同步…'
        : _completed
            ? '上次同步 刚刚'
            : '上次同步 2 分钟前';
    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _accountRow(
            c,
            account,
            statusText,
            const Icon(
              Icons.check_circle_outline,
              size: 20,
              color: Color(0xFF34C759),
            ),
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
    );
  }

  Widget _realSyncCard(ZtColors c, AccountState account) {
    final SyncScheduler scheduler = ref.watch(syncSchedulerProvider);
    return ValueListenableBuilder<SyncSchedulerState>(
      valueListenable: scheduler.state,
      builder: (BuildContext context, SyncSchedulerState state, Widget? child) {
        final bool running = state.running;
        final String? error = state.lastError;
        final bool hasError = error != null && error.isNotEmpty;
        return SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _accountRow(
                c,
                account,
                _realStatusText(state),
                hasError && !running
                    ? Icon(Icons.error_outline, size: 20, color: c.accent)
                    : const Icon(
                        Icons.check_circle_outline,
                        size: 20,
                        color: Color(0xFF34C759),
                      ),
              ),
              const SizedBox(height: 16),
              SettingsPrimaryButton(
                label: running
                    ? '同步中…'
                    : hasError
                        ? '重试'
                        : '立即同步',
                icon: hasError ? Icons.restart_alt : Icons.sync,
                loading: running,
                onPressed: running ? null : _startRealSync,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _accountRow(
    ZtColors c,
    AccountState account,
    String statusText,
    Widget trailing,
  ) {
    final bool loggedIn = account.loggedIn;
    final String trimmedNickname = account.nickname.trim();
    final String handle = loggedIn
        ? (trimmedNickname.isEmpty ? '网易云用户' : trimmedNickname)
        : 'sync@demo';
    final String uid = loggedIn ? (account.uid ?? '').trim() : '';
    return Row(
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
                handle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
              if (uid.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  'UID $uid',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, color: c.textTertiary),
                ),
              ],
              const SizedBox(height: 2),
              Text(
                statusText,
                style: TextStyle(fontSize: 11, color: c.textTertiary),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        trailing,
      ],
    );
  }

  static String _realStatusText(SyncSchedulerState state) {
    if (state.running) return '正在同步…';
    final String? error = state.lastError;
    if (error != null && error.isNotEmpty) return '同步失败：$error';
    final Map<String, dynamic>? result = state.lastResult;
    final List<String> parts = <String>[];
    if (result != null) {
      parts.add('推送 ${_intValue(result['pushed'])}');
      parts.add('拉取 ${_intValue(result['pulled'])}');
      parts.add('待同步 ${state.pending} 条');
    } else if (state.pending > 0) {
      parts.add('待同步 ${state.pending} 条');
    }
    if (state.lastSyncAt > 0) {
      parts.add('上次同步 ${_relativeTime(state.lastSyncAt)}');
    }
    if (parts.isEmpty) return '尚未同步';
    return parts.join(' · ');
  }

  static int _intValue(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }

  static String _relativeTime(int timestampMs) {
    final int diffMs = DateTime.now().millisecondsSinceEpoch - timestampMs;
    if (diffMs < 0) return '刚刚';
    final int seconds = diffMs ~/ 1000;
    if (seconds < 60) return '刚刚';
    final int minutes = seconds ~/ 60;
    if (minutes < 60) return '$minutes 分钟前';
    final int hours = minutes ~/ 60;
    if (hours < 24) return '$hours 小时前';
    final int days = hours ~/ 24;
    return '$days 天前';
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
