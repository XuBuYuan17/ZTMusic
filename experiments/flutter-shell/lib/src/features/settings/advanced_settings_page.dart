import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import '../diagnostics/frame_diagnostics_page.dart';
import '../diagnostics/playback_diagnostics_page.dart';
import '../playlist/playlist_group_picker.dart';
import 'settings_kit.dart';

/// 高级设置：对应原仓库 `Settings.svelte` 中 `advanced` 分类
/// （API 后端地址、接口缓存、持久缓存、`cache_limit_mb`、`PlaybackDiagnostics`、
/// `FrameDiagnostics`），`MobileDockSettings` 只保留入口说明；歌单分组内嵌
/// [PlaylistGroupsManager]（对照 `PlaylistGroupsSettings.svelte`），
/// 可在本机临时增删改名，不写入存储。
class AdvancedSettingsPage extends StatefulWidget {
  const AdvancedSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  State<AdvancedSettingsPage> createState() => _AdvancedSettingsPageState();
}

class _AdvancedSettingsPageState extends State<AdvancedSettingsPage> {
  static const _defaultApiBase = 'https://music.xubuyuan.top';
  static const _cacheLimits = ['16 MB', '32 MB', '64 MB', '128 MB'];
  static const _dockTabs = ['发现', '搜索', '资料库', '设置'];

  final TextEditingController _apiCtrl =
      TextEditingController(text: _defaultApiBase);

  int _cacheLimit = 2;
  String _apiStatus = '';
  String _cacheMsg = '';
  String _idbMsg = '';
  bool _debugLog = false;
  bool _networkLog = false;

  bool _diagCapturing = false;
  String _diagStatus = '';
  bool _frameSampling = false;
  String _frameStatus = '';

  @override
  void dispose() {
    _apiCtrl.dispose();
    super.dispose();
  }

  void _openDiagnostics(Widget Function(VoidCallback onBack) builder) {
    final c = ZtColors.of(context);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => Scaffold(
          backgroundColor: c.bg,
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: builder(() => Navigator.of(routeContext).pop()),
            ),
          ),
        ),
      ),
    );
  }

  void _snack(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(milliseconds: 1600)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);

    return SettingsSubpage(
      title: '高级',
      isMobile: widget.isMobile,
      onBack: widget.onBack,
      children: <Widget>[
        const SettingsSectionTitle('连接与存储'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'API 后端地址',
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '修改后自动保存并生效',
                      style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _apiCtrl,
                      keyboardType: TextInputType.url,
                      style: TextStyle(fontSize: 14, color: c.text),
                      cursorColor: c.accent,
                      decoration: InputDecoration(
                        hintText: 'https://your-api-server.com',
                        hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
                        filled: true,
                        fillColor: c.layer,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(ZtRadii.sm),
                          borderSide: BorderSide(color: c.divider),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(ZtRadii.sm),
                          borderSide: BorderSide(color: c.accent),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(ZtRadii.sm),
                          borderSide: BorderSide(color: c.divider),
                        ),
                      ),
                      onChanged: (_) => setState(() => _apiStatus = '已保存（演示）'),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _apiStatus.isEmpty ? _defaultApiBase : '$_defaultApiBase · $_apiStatus',
                      style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SettingsDivider(),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '持久数据缓存容量',
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '接口响应与播放地址的目标容量；分批淘汰较旧数据，'
                      '不包含下载歌曲或图片缓存。',
                      style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (var i = 0; i < _cacheLimits.length; i++)
                          SettingsChoiceChip(
                            label: _cacheLimits[i],
                            selected: _cacheLimit == i,
                            onTap: () => setState(() => _cacheLimit = i),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SettingsDivider(),
              _actionRow(
                c,
                title: '接口缓存',
                subtitle: '当前 12.4 MB',
                action: _cacheMsg.isEmpty ? '清除' : _cacheMsg,
                danger: true,
                onTap: () => setState(() => _cacheMsg = '已清除'),
              ),
              const SettingsDivider(),
              _actionRow(
                c,
                title: '持久缓存',
                subtitle: '歌曲 URL 与 API 响应 · 38 条',
                action: _idbMsg.isEmpty ? '清除' : _idbMsg,
                danger: true,
                onTap: () => setState(() => _idbMsg = '已清除'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const SettingsSectionTitle('诊断与日志'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              SettingsSwitchRow(
                title: '调试日志',
                subtitle: '在控制台输出播放链与解析过程的调试信息',
                value: _debugLog,
                onChanged: (v) => setState(() => _debugLog = v),
                icon: Icons.bug_report_outlined,
              ),
              const SettingsDivider(),
              SettingsSwitchRow(
                title: '网络请求日志',
                subtitle: '记录接口耗时与回退次数，不含 Cookie 与账号信息',
                value: _networkLog,
                onChanged: (v) => setState(() => _networkLog = v),
                icon: Icons.network_check,
              ),
              const SettingsDivider(),
              _actionRow(
                c,
                title: '播放诊断',
                subtitle: '手动开始，复现故障后停止并复制。记录前端状态与 Rust B 站解析、'
                    'CDN 诊断；包含公开 BV 号，不含账号、Cookie、完整音源地址或原始响应。',
                action: _diagCapturing ? '停止抓取' : '开始抓取',
                actionIsAccent: true,
                trailingText: _diagStatus,
                onTap: () => setState(() {
                  _diagCapturing = !_diagCapturing;
                  _diagStatus = _diagCapturing
                      ? '正在记录前端状态，点播一首歌曲以生成事件'
                      : '已停止，24 次点播记录可复制';
                }),
              ),
              const SettingsDivider(),
              _actionRow(
                c,
                title: '界面性能采样',
                subtitle: '点击开始后，在 20 秒内离开设置并复现卡顿，再返回查看结果。'
                    '仅采集前台的帧回调间隔，不代表屏幕实际渲染帧率或 GPU 耗时。',
                action: _frameSampling ? '结束采样' : '开始 20 秒采样',
                actionIsAccent: true,
                trailingText: _frameStatus,
                onTap: () => setState(() {
                  _frameSampling = !_frameSampling;
                  _frameStatus = _frameSampling
                      ? '采样中 · 可离开设置'
                      : '采样完成 · 平均回调频率 58.6 Hz';
                }),
              ),
              const SettingsDivider(),
              _actionRow(
                c,
                title: '打开播放诊断',
                subtitle: '查看当前曲目、点播耗时、URL 来源与最近点播记录',
                action: '打开',
                actionIsAccent: true,
                onTap: () => _openDiagnostics(
                  (back) => PlaybackDiagnosticsPage(isMobile: widget.isMobile, onBack: back),
                ),
              ),
              const SettingsDivider(),
              _actionRow(
                c,
                title: '打开界面性能页',
                subtitle: 'FPS、帧耗时、掉帧比例与最近采样日志',
                action: '打开',
                actionIsAccent: true,
                onTap: () => _openDiagnostics(
                  (back) => FrameDiagnosticsPage(isMobile: widget.isMobile, onBack: back),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const SettingsSectionTitle('移动端与分组'),
        SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.smartphone, size: 21, color: c.accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '移动端底栏',
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: c.text,
                      ),
                    ),
                  ),
                  Text(
                    '已选 ${_dockTabs.length} / 4',
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '底栏样式（经典 / 悬浮）、图标文字与导航图标顺序由手持端的 '
                '`MobileDockSettings` 接管，本页只保留入口说明。',
                style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final tab in _dockTabs)
                    SettingsChoiceChip(label: tab, selected: false, onTap: null),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '未显示的页面可从设置页右上角的导航菜单进入。',
                style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: _outlineButton(c, '前往 Android 功能', () {
                  _snack('底栏设置在「Android 功能」分类中调整（演示）');
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const PlaylistGroupsManager(),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'API 地址、缓存与诊断在本实验壳内只做界面演示：不会修改真实配置，'
            '也不生成可复制的报告内容。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
        ),
      ],
    );
  }

  Widget _actionRow(
    ZtColors c, {
    required String title,
    required String subtitle,
    required String action,
    String trailingText = '',
    bool danger = false,
    bool actionIsAccent = false,
    required VoidCallback onTap,
  }) {
    final actionColor = danger
        ? const Color(0xFFFF7675)
        : actionIsAccent
            ? c.accent
            : c.textSecondary;
    return SettingsRow(
      title: title,
      subtitle: subtitle,
      note: trailingText.isEmpty ? null : trailingText,
      semanticLabel: title,
      onTap: onTap,
      trailing: Text(
        action,
        style: TextStyle(
          fontSize: 15,
          height: 1.4,
          fontWeight: FontWeight.w400,
          color: actionColor,
        ),
      ),
    );
  }

  Widget _outlineButton(ZtColors c, String label, VoidCallback onTap) {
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
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: c.accent,
          ),
        ),
      ),
    );
  }
}
