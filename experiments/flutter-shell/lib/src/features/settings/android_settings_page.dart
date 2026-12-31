import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import 'settings_kit.dart';

/// Android 功能：对照原仓库 `AndroidPlayerSettings.svelte`
/// （桌面歌词 + 悬浮窗权限状态机、交互方式、透明度/字号/字体、蓝牙与灵动岛歌词）
/// 与 `MobileDockSettings.svelte`（底栏样式、图标文字、导航图标最多 4 个）。
/// 只切换本地状态，不调用任何原生通道；关闭「Android 原生播放器」可观察服务不可用分支。
class AndroidSettingsPage extends StatefulWidget {
  const AndroidSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  State<AndroidSettingsPage> createState() => _AndroidSettingsPageState();
}

class _AndroidSettingsPageState extends State<AndroidSettingsPage> {
  static const _fontStyles = ['默认', '衬线', '等宽'];
  static const _dockLayouts = ['经典', '悬浮'];
  static const _dockLabelModes = ['显示', '仅图标'];
  static const _allDockTabs = ['发现', '搜索', '资料库', '最近播放', '本地音乐', '设置'];
  static const _maxDockTabs = 4;

  bool _serviceReady = true;
  bool _granted = false;
  bool _overlayEnabled = false;
  bool _awaitingPermission = false;
  bool _overlayBusy = false;
  String _overlayStatus = '';
  Timer? _overlayTimer;

  bool _locked = false;
  bool _through = false;
  bool _bilingual = true;
  double _opacity = 0.9;
  double _fontSize = 18;
  int _fontStyle = 0;

  bool _btEnabled = false;
  bool _btBusy = false;
  String _btStatus = '';
  Timer? _btTimer;

  bool _nativePlayer = true;
  bool _mediaNotification = true;
  bool _backgroundPlay = true;
  bool _headsetPause = true;
  bool _loudness = false;

  int _dockLayout = 0;
  int _dockLabelMode = 0;
  final List<String> _dockTabs = ['发现', '搜索', '资料库', '设置'];

  @override
  void dispose() {
    _overlayTimer?.cancel();
    _btTimer?.cancel();
    super.dispose();
  }

  void _snack(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(milliseconds: 1600)),
    );
  }

  String get _overlayStateLabel {
    if (!_serviceReady) return '服务不可用';
    if (_awaitingPermission) return '等待授权';
    if (!_granted) return '需要授权';
    if (_overlayBusy) return '正在启动';
    return _overlayEnabled ? '正在显示' : '可以开启';
  }

  String get _overlayDescription {
    if (!_serviceReady) return '暂时无法连接 Android 原生播放器服务';
    if (_awaitingPermission) return '在系统页面打开「显示在其他应用上层」，然后直接返回哲听。';
    if (!_granted) return '首次开启时需要授予「显示在其他应用上层」权限';
    if (_overlayBusy) return '权限与服务已就绪，正在建立悬浮歌词窗口';
    return _overlayEnabled ? '桌面歌词正在其他应用上方显示' : '权限与服务已就绪，开启后可继续调整显示样式';
  }

  String get _overlayActionLabel {
    if (_overlayBusy) return '处理中';
    if (!_granted) return '授权并开启';
    return _overlayEnabled ? '关闭' : '开启';
  }

  void _toggleOverlay() {
    if (_overlayBusy) return;
    if (!_serviceReady) {
      setState(() => _overlayStatus = 'Android 原生播放器服务暂不可用，请稍后重试。');
      return;
    }
    if (!_granted) {
      setState(() {
        _awaitingPermission = true;
        _overlayStatus = '请在系统页面允许哲听「显示在其他应用上层」，返回后会自动检查。';
      });
      return;
    }
    _overlayTimer?.cancel();
    final next = !_overlayEnabled;
    setState(() {
      _overlayBusy = true;
      _overlayStatus = '';
    });
    _overlayTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() {
        _overlayBusy = false;
        _overlayEnabled = next;
        _overlayStatus = next ? '桌面歌词已开启。' : '桌面歌词已关闭。';
      });
    });
  }

  void _openPermissionPage() {
    setState(() {
      _granted = true;
      _awaitingPermission = false;
      _overlayEnabled = true;
      _overlayStatus = '悬浮窗权限已恢复，桌面歌词已重新连接。';
    });
  }

  void _cancelPermissionRequest() {
    setState(() {
      _awaitingPermission = false;
      _overlayStatus = '取消开启，未保存权限请求。';
    });
  }

  void _toggleBluetooth() {
    if (_btBusy) return;
    _btTimer?.cancel();
    final next = !_btEnabled;
    setState(() {
      _btBusy = true;
      _btStatus = '';
    });
    _btTimer = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() {
        _btBusy = false;
        _btEnabled = next;
        _btStatus = next
            ? '已开启。播放有时间轴歌词的歌曲时，会把当前歌词行发送到 MediaSession 标题。'
            : '已关闭，并恢复正常歌名元数据。';
      });
    });
  }

  void _toggleDockTab(String id) {
    if (id == '设置') return;
    final selected = _dockTabs.contains(id);
    final remainingOthers = _dockTabs.where((t) => t != '设置' && t != id).length;
    if (selected && remainingOthers == 0) {
      _snack('至少需要保留一个导航页面');
      return;
    }
    if (!selected && _dockTabs.length >= _maxDockTabs) {
      _snack('最多显示 $_maxDockTabs 个页面，请先取消一个已选页面');
      return;
    }
    setState(() {
      if (selected) {
        _dockTabs.remove(id);
      } else {
        _dockTabs.add(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;

    return SettingsSubpage(
      title: 'Android 功能',
      isMobile: widget.isMobile,
      onBack: widget.onBack,
      children: <Widget>[
        _platformNote(c, isAndroid),
        const SizedBox(height: 24),
        const SettingsSectionTitle('系统集成'),
        _lyricsCard(c),
        const SizedBox(height: 24),
        _bluetoothCard(c),
        const SizedBox(height: 24),
        _playbackCard(c),
        const SizedBox(height: 24),
        _dockCard(c),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '以上开关只改变本页状态：实验壳未接入 Media3 原生播放链与悬浮窗服务，'
            '不会创建真实窗口、发送系统权限请求或写入 MediaSession。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
        ),
      ],
    );
  }

  Widget _platformNote(ZtColors c, bool isAndroid) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: isAndroid ? c.accentSoft : c.layer,
        borderRadius: BorderRadius.circular(ZtRadii.md),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            isAndroid ? Icons.android : Icons.info_outline,
            size: 21,
            color: isAndroid ? c.accent : c.textTertiary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isAndroid
                  ? '本页项目仅在 Android 生效，用于系统集成与悬浮歌词。'
                  : '仅在 Android 生效：当前运行平台不是 Android，'
                      '以下开关保留界面与状态演示。',
              style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _lyricsCard(ZtColors c) {
    final overlayOn = _granted && _overlayEnabled;
    return SettingsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                ),
                child: Icon(Icons.lyrics_outlined, size: 21, color: c.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'ANDROID · DESKTOP LYRICS',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: c.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '桌面歌词',
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '把当前歌词悬浮在其他应用上方，音乐播放本身不依赖此权限。',
                      style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _statePill(
                c,
                _overlayStateLabel,
                active: overlayOn,
                warning: !_serviceReady || _awaitingPermission,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: c.layer,
              borderRadius: BorderRadius.circular(ZtRadii.md),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        overlayOn ? '桌面歌词正在显示' : '显示桌面歌词',
                        style: TextStyle(
                          fontSize: 17,
                          height: 1.4,
                          fontWeight: FontWeight.w400,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _overlayDescription,
                        style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _PillSwitch(
                  on: overlayOn,
                  label: _overlayActionLabel,
                  onTap: _overlayBusy || _awaitingPermission ? null : _toggleOverlay,
                ),
              ],
            ),
          ),
          if (!_serviceReady) ...<Widget>[
            const SizedBox(height: 12),
            _unavailablePanel(c),
          ] else if (_awaitingPermission || !_granted) ...<Widget>[
            const SizedBox(height: 12),
            _permissionPanel(c),
          ],
          if (overlayOn && _serviceReady) ...<Widget>[
            const SizedBox(height: 12),
            _overlayStyleSection(
              c,
              '交互方式',
              '控制悬浮歌词是否可移动、可点击，以及是否显示翻译',
              <Widget>[
                SettingsChoiceChip(
                  label: '锁定位置',
                  selected: _locked,
                  onTap: () => setState(() => _locked = !_locked),
                ),
                SettingsChoiceChip(
                  label: '点击穿透',
                  selected: _through,
                  onTap: () => setState(() => _through = !_through),
                ),
                SettingsChoiceChip(
                  label: '双语歌词',
                  selected: _bilingual,
                  onTap: () => setState(() => _bilingual = !_bilingual),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _sliderRow(
              c,
              '透明度',
              '${(_opacity * 100).round()}%',
              _opacity,
              0.2,
              1.0,
              16,
              (v) => setState(() => _opacity = v),
            ),
            _sliderRow(
              c,
              '字号',
              '${_fontSize.round()}px',
              _fontSize,
              14,
              36,
              22,
              (v) => setState(() => _fontSize = v),
            ),
            const SizedBox(height: 2),
            _overlayStyleSection(
              c,
              '字体风格',
              '仅影响 Android 桌面悬浮歌词',
              <Widget>[
                for (var i = 0; i < _fontStyles.length; i++)
                  SettingsChoiceChip(
                    label: _fontStyles[i],
                    selected: _fontStyle == i,
                    onTap: () => setState(() => _fontStyle = i),
                  ),
              ],
            ),
          ],
          if (_overlayStatus.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              _overlayStatus,
              style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _permissionPanel(ZtColors c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(ZtRadii.md),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.elevated,
              shape: BoxShape.circle,
            ),
            child: Text(
              '1',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.accent),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _awaitingPermission ? '等待系统设置' : '授予悬浮窗权限',
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _awaitingPermission
                      ? '在系统页面打开「显示在其他应用上层」，然后直接返回哲听。'
                      : '只有你主动开启桌面歌词时才会进入系统授权页，不会在进入设置页时打扰你。',
                  style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _textAction(
            c,
            _awaitingPermission ? '模拟返回' : '打开系统设置',
            _openPermissionPage,
          ),
          if (_awaitingPermission) _textAction(c, '取消开启', _cancelPermissionRequest),
        ],
      ),
    );
  }

  Widget _unavailablePanel(ZtColors c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0x14FF7675),
        borderRadius: BorderRadius.circular(ZtRadii.md),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.error_outline, size: 22, color: Color(0xFFFF7675)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '原生服务暂不可用',
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w500,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '这不会影响普通音乐播放。可以重试同步桌面歌词权限和服务状态。',
                  style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _textAction(c, '重新检查', () {
            setState(() {
              _serviceReady = _nativePlayer;
              _overlayStatus = _nativePlayer
                  ? '正在同步系统权限与桌面歌词状态'
                  : 'Android 原生播放器服务暂不可用，请稍后重试。';
            });
          }),
        ],
      ),
    );
  }

  Widget _bluetoothCard(ZtColors c) {
    return SettingsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                ),
                child: Icon(Icons.bluetooth_audio, size: 21, color: c.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'ANDROID · BLUETOOTH / ISLAND',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                        color: c.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '蓝牙 / 灵动岛歌词',
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '把当前歌词行写入 MediaSession 标题，供车机、蓝牙 AVRCP、锁屏歌词'
                      '与状态栏/灵动岛模块读取。',
                      style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _statePill(
                c,
                _btBusy ? '正在检查' : _btEnabled ? '已开启' : '已关闭',
                active: _btEnabled,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: c.layer,
              borderRadius: BorderRadius.circular(ZtRadii.md),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _btEnabled ? '正在发送当前歌词行' : '启用 MediaSession / 蓝牙歌词',
                        style: TextStyle(
                          fontSize: 17,
                          height: 1.4,
                          fontWeight: FontWeight.w400,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '只在歌词换行时更新；关闭后会恢复原歌名。开启后系统媒体通知也可能显示'
                        '当前歌词，这是兼容 AVRCP 的预期行为。',
                        style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                _PillSwitch(
                  on: _btEnabled,
                  label: _btBusy ? '处理中' : _btEnabled ? '关闭' : '开启',
                  onTap: _btBusy ? null : _toggleBluetooth,
                ),
              ],
            ),
          ),
          if (_btStatus.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              _btStatus,
              style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _playbackCard(ZtColors c) {
    return SettingsCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          _switchRow(
            'Android 原生播放器',
            '使用 Media3 原生播放链，不依赖 WebView；关闭后桌面歌词服务不可用',
            _nativePlayer,
            (v) => setState(() {
              _nativePlayer = v;
              _serviceReady = v;
              if (!v) {
                _overlayEnabled = false;
                _awaitingPermission = false;
                _overlayStatus = 'Android 原生播放器服务暂不可用，请稍后重试。';
              } else {
                _overlayStatus = '';
              }
            }),
            Icons.play_circle_outline,
          ),
          const SettingsDivider(),
          _switchRow(
            '通知栏与锁屏控制',
            '在系统通知与锁屏显示上一首、暂停与下一首',
            _mediaNotification,
            (v) => setState(() => _mediaNotification = v),
            Icons.notifications_active_outlined,
          ),
          const SettingsDivider(),
          _switchRow(
            '后台继续播放',
            '应用进入后台或锁屏后不中断播放',
            _backgroundPlay,
            (v) => setState(() => _backgroundPlay = v),
            Icons.backpack_outlined,
          ),
          const SettingsDivider(),
          _switchRow(
            '拔出耳机自动暂停',
            '有线耳机拔出或蓝牙音频断开时暂停，避免误播',
            _headsetPause,
            (v) => setState(() => _headsetPause = v),
            Icons.headphones_outlined,
          ),
          const SettingsDivider(),
          _switchRow(
            '音量均衡（实验）',
            '根据歌曲响度信息降低音量，不支持的音源保持原音量',
            _loudness,
            (v) => setState(() => _loudness = v),
            Icons.equalizer_outlined,
          ),
        ],
      ),
    );
  }

  Widget _dockCard(ZtColors c) {
    return SettingsCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '移动底栏',
            style: TextStyle(
              fontSize: 17,
              height: 1.4,
              fontWeight: FontWeight.w400,
              color: c.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '悬浮底栏将播放器和导航放在一起；导航图标可拖动排序。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 14),
          _optionGroup(c, '底栏样式', _dockLayouts, _dockLayout, (i) {
            setState(() => _dockLayout = i);
          }),
          const SizedBox(height: 12),
          _optionGroup(c, '图标文字', _dockLabelModes, _dockLabelMode, (i) {
            setState(() => _dockLabelMode = i);
          }),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '导航图标',
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.4,
                    fontWeight: FontWeight.w400,
                    color: c.text,
                  ),
                ),
              ),
              Text(
                '已选 ${_dockTabs.length} / $_maxDockTabs',
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final tab in _allDockTabs)
                SettingsChoiceChip(
                  label: tab == '设置' ? '设置 · 始终显示' : tab,
                  selected: _dockTabs.contains(tab),
                  onTap: () => _toggleDockTab(tab),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '开启页面后可拖动右侧按钮调整顺序；设置始终显示。'
            '未显示的页面可从设置页右上角的导航菜单进入。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: _textAction(c, '恢复默认', () {
              setState(() {
                _dockLayout = 0;
                _dockLabelMode = 0;
                _dockTabs
                  ..clear()
                  ..addAll(const <String>['发现', '搜索', '资料库', '设置']);
              });
              _snack('底栏设置已恢复默认（演示）');
            }),
          ),
        ],
      ),
    );
  }

  Widget _optionGroup(
    ZtColors c,
    String label,
    List<String> options,
    int index,
    ValueChanged<int> onSelect,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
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
            Text(options[index], style: TextStyle(fontSize: 13, color: c.textSecondary)),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (var i = 0; i < options.length; i++)
              SettingsChoiceChip(
                label: options[i],
                selected: index == i,
                onTap: () => onSelect(i),
              ),
          ],
        ),
      ],
    );
  }

  Widget _overlayStyleSection(
    ZtColors c,
    String title,
    String desc,
    List<Widget> chips,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(ZtRadii.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 17,
              height: 1.4,
              fontWeight: FontWeight.w400,
              color: c.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            desc,
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: chips),
        ],
      ),
    );
  }

  Widget _sliderRow(
    ZtColors c,
    String title,
    String valueLabel,
    double value,
    double min,
    double max,
    int divisions,
    ValueChanged<double> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.4,
                  fontWeight: FontWeight.w400,
                  color: c.text,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: c.accent,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: c.accent,
            inactiveTrackColor: c.active,
            thumbColor: c.accent,
            overlayColor: c.accentSoft,
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
          ),
          child: Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _statePill(ZtColors c, String label, {bool active = false, bool warning = false}) {
    final color = warning
        ? const Color(0xFFFF7675)
        : active
            ? c.accent
            : c.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: warning
            ? const Color(0x14FF7675)
            : active
                ? c.accentSoft
                : c.hover,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _textAction(ZtColors c, String label, VoidCallback onTap) {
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

  Widget _switchRow(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
    IconData icon,
  ) {
    return SettingsSwitchRow(
      title: title,
      subtitle: subtitle,
      value: value,
      onChanged: onChanged,
      icon: icon,
    );
  }
}

class _PillSwitch extends StatelessWidget {
  const _PillSwitch({required this.on, required this.label, this.onTap});

  final bool on;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final disabled = onTap == null;
    return Opacity(
      opacity: disabled ? 0.5 : 1,
      child: ZtPressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        semanticLabel: label,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
          decoration: BoxDecoration(
            color: c.hover,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: ZtMotion.effective(context, ZtMotion.fast),
                curve: ZtMotion.standard,
                width: 36,
                height: 22,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: on ? c.accent : c.active,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: AnimatedAlign(
                  duration: ZtMotion.effective(context, ZtMotion.fast),
                  curve: ZtMotion.standard,
                  alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
