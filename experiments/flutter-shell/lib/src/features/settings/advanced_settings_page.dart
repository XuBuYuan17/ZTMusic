import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import '../diagnostics/frame_diagnostics_page.dart';
import '../diagnostics/playback_diagnostics_page.dart';
import 'settings_kit.dart';

/// 高级设置：对应原仓库 `Settings.svelte` 中 `advanced` 分类
/// （API 后端地址、接口缓存、持久缓存、`cache_limit_mb`、`PlaybackDiagnostics`、
/// `FrameDiagnostics`），并保留 `MobileDockSettings` 与 `PlaylistGroupsSettings`
/// 的入口说明。歌单分组可在本机临时增删改名，不写入存储。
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
  final TextEditingController _groupCtrl = TextEditingController();
  final TextEditingController _editCtrl = TextEditingController();

  final List<_GroupSpec> _groups = [
    _GroupSpec('热门', 3),
    _GroupSpec('通勤', 12),
    _GroupSpec('健身', 6),
  ];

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

  String _editing = '';
  String _pendingDelete = '';

  @override
  void dispose() {
    _apiCtrl.dispose();
    _groupCtrl.dispose();
    _editCtrl.dispose();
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

  void _addGroup() {
    final name = _groupCtrl.text.trim();
    if (name.isEmpty) {
      _snack('请输入分组名称');
      return;
    }
    if (_groups.any((g) => g.name == name)) {
      _snack('已存在同名分组');
      return;
    }
    setState(() {
      _groups.add(_GroupSpec(name.length > 30 ? name.substring(0, 30) : name, 0));
      _groupCtrl.clear();
    });
  }

  void _saveRename(_GroupSpec group) {
    final name = _editCtrl.text.trim();
    if (name.isEmpty) {
      _snack('分组名称不能为空');
      return;
    }
    setState(() {
      group.name = name.length > 30 ? name.substring(0, 30) : name;
      _editing = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(
          title: '高级',
          showBrand: widget.isMobile,
          onBack: widget.onBack,
        ),
        const SizedBox(height: 18),
        const SettingsSectionTitle('连接与存储'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'API 后端地址',
                style: TextStyle(fontSize: 14, color: c.text),
              ),
              const SizedBox(height: 2),
              Text(
                '修改后自动保存并生效',
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _apiCtrl,
                keyboardType: TextInputType.url,
                style: TextStyle(fontSize: 14, color: c.text),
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
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: c.divider),
              const SizedBox(height: 14),
              Text(
                '持久数据缓存容量',
                style: TextStyle(fontSize: 14, color: c.text),
              ),
              const SizedBox(height: 4),
              Text(
                '接口响应与播放地址的目标容量；分批淘汰较旧数据，'
                '不包含下载歌曲或图片缓存。',
                style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.45),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _cacheLimits.length; i++)
                    _chip(
                      _cacheLimits[i],
                      _cacheLimit == i,
                      () => setState(() => _cacheLimit = i),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: c.divider),
              _actionRow(
                c,
                title: '接口缓存',
                subtitle: '当前 12.4 MB',
                action: _cacheMsg.isEmpty ? '清除' : _cacheMsg,
                danger: true,
                onTap: () => setState(() => _cacheMsg = '已清除'),
              ),
              Divider(height: 1, color: c.divider),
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
        const SizedBox(height: 20),
        const SettingsSectionTitle('诊断与日志'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SettingsSwitchRow(
                  title: '调试日志',
                  subtitle: '在控制台输出播放链与解析过程的调试信息',
                  value: _debugLog,
                  onChanged: (v) => setState(() => _debugLog = v),
                  icon: Icons.bug_report_outlined,
                ),
              ),
              Divider(height: 1, color: c.divider),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SettingsSwitchRow(
                  title: '网络请求日志',
                  subtitle: '记录接口耗时与回退次数，不含 Cookie 与账号信息',
                  value: _networkLog,
                  onChanged: (v) => setState(() => _networkLog = v),
                  icon: Icons.network_check,
                ),
              ),
              Divider(height: 1, color: c.divider),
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
              Divider(height: 1, color: c.divider),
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
              Divider(height: 1, color: c.divider),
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
              Divider(height: 1, color: c.divider),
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
        const SizedBox(height: 20),
        const SettingsSectionTitle('移动端与分组'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.smartphone, size: 18, color: c.textSecondary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '移动端底栏',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: c.text,
                      ),
                    ),
                  ),
                  Text(
                    '已选 ${_dockTabs.length} / 4',
                    style: TextStyle(fontSize: 12, color: c.textTertiary),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '底栏样式（经典 / 悬浮）、图标文字与导航图标顺序由手持端的 '
                '`MobileDockSettings` 接管，本页只保留入口说明。',
                style: TextStyle(fontSize: 12, color: c.textSecondary, height: 1.55),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final tab in _dockTabs) _chip(tab, false, null),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                '未显示的页面可从设置页右上角的导航菜单进入。',
                style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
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
        const SizedBox(height: 12),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '歌单分组',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '分组仅保存在本设备，删除分组不会删除歌单。',
                style: TextStyle(fontSize: 12, color: c.textSecondary, height: 1.5),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: TextField(
                        controller: _groupCtrl,
                        maxLength: 30,
                        style: TextStyle(fontSize: 14, color: c.text),
                        decoration: InputDecoration(
                          hintText: '新分组名称',
                          counterText: '',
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
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _outlineButton(c, '新建分组', _addGroup),
                ],
              ),
              const SizedBox(height: 6),
              for (final group in _groups) ...[
                Divider(height: 1, color: c.divider),
                _groupRow(c, group),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'API 地址、缓存与诊断在本实验壳内只做界面演示：不会修改真实配置，'
          '也不生成可复制的报告内容。',
          style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
        ),
      ],
    );
  }

  Widget _groupRow(ZtColors c, _GroupSpec group) {
    if (_editing == group.name) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 40,
                child: TextField(
                  controller: _editCtrl,
                  autofocus: true,
                  maxLength: 30,
                  style: TextStyle(fontSize: 14, color: c.text),
                  decoration: InputDecoration(
                    counterText: '',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    filled: true,
                    fillColor: c.layer,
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
                ),
              ),
            ),
            const SizedBox(width: 8),
            _textButton(c, '保存', () => _saveRename(group), accent: true),
            _textButton(c, '取消', () => setState(() => _editing = '')),
          ],
        ),
      );
    }
    if (_pendingDelete == group.name) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '删除「${group.name}」？歌单会保留。',
                style: TextStyle(fontSize: 13, color: c.text, height: 1.4),
              ),
            ),
            _textButton(c, '确认删除', () {
              setState(() {
                _groups.removeWhere((g) => g.name == group.name);
                _pendingDelete = '';
              });
            }, danger: true),
            _textButton(c, '取消', () => setState(() => _pendingDelete = '')),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(group.name, style: TextStyle(fontSize: 14, color: c.text)),
                const SizedBox(height: 2),
                Text(
                  '${group.count} 个歌单',
                  style: TextStyle(fontSize: 12, color: c.textTertiary),
                ),
              ],
            ),
          ),
          _textButton(c, '重命名', () {
            _editCtrl.text = group.name;
            setState(() {
              _editing = group.name;
              _pendingDelete = '';
            });
          }, accent: true),
          _textButton(c, '删除', () => setState(() {
            _pendingDelete = group.name;
            _editing = '';
          }), danger: true),
        ],
      ),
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
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      semanticLabel: title,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: TextStyle(fontSize: 14, color: c.text)),
                ),
                const SizedBox(width: 8),
                Text(
                  action,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: actionColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.45),
            ),
            if (trailingText.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                trailingText,
                style: TextStyle(fontSize: 12, color: c.textSecondary),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback? onTap) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      semanticLabel: label,
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.layer,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? c.accent : c.divider),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? c.accent : c.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _outlineButton(ZtColors c, String label, VoidCallback onTap) {
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      semanticLabel: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: c.accentSoft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: c.accent,
          ),
        ),
      ),
    );
  }

  Widget _textButton(
    ZtColors c,
    String label,
    VoidCallback onTap, {
    bool accent = false,
    bool danger = false,
  }) {
    final color =
        danger ? const Color(0xFFFF7675) : accent ? c.accent : c.textSecondary;
    return Padding(
      padding: const EdgeInsets.only(left: 10),
      child: ZtPressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        semanticLabel: label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
          child: Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ),
    );
  }
}

class _GroupSpec {
  _GroupSpec(this.name, this.count);

  String name;
  int count;
}
