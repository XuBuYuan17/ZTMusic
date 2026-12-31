import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import 'settings_kit.dart';

/// 通用设置：对应 Tauri 版设置分类 `general`
/// （`locale` / `default_page` / `layout_mode` 三项 + `AutostartSetting` 的开机自启动），
/// 另补托盘与桌面歌词的恢复占位。全部为演示状态，不写入真实配置。
class GeneralSettingsPage extends StatefulWidget {
  const GeneralSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  State<GeneralSettingsPage> createState() => _GeneralSettingsPageState();
}

class _GeneralSettingsPageState extends State<GeneralSettingsPage> {
  static const _locales = ['中文', 'English'];
  static const _defaultPages = ['主页', '发现', '资料库'];
  static const _layouts = ['自动', 'PC 布局', '移动布局'];
  static const _layoutDescs = [
    '自动：窗口宽 > 高 时使用 PC 外壳，否则使用移动布局',
    'PC 布局：始终使用侧边栏与桌面端外壳',
    '移动布局：始终使用底部导航与手持端外壳',
  ];

  int _locale = 0;
  int _defaultPage = 1;
  int _layout = 0;
  bool _autostart = false;
  bool _minimizeToTray = true;
  bool _restoreDesktopLyrics = false;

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
      title: '通用',
      isMobile: widget.isMobile,
      onBack: widget.onBack,
      children: <Widget>[
        const SettingsSectionTitle('应用'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _ChoiceField(
                label: '语言',
                description: '界面语言',
                options: _locales,
                index: _locale,
                onSelect: (i) => setState(() => _locale = i),
              ),
              const SettingsDivider(),
              _ChoiceField(
                label: '启动默认页面',
                description: '启动时自动打开的页面；「主页」仅在桌面布局下可选',
                options: _defaultPages,
                index: _defaultPage,
                disabled: _layout == 2 ? const <int>{0} : const <int>{},
                onSelect: (i) => setState(() => _defaultPage = i),
              ),
              const SettingsDivider(),
              _ChoiceField(
                label: '布局模式',
                description: _layoutDescs[_layout],
                options: _layouts,
                index: _layout,
                onSelect: (i) => setState(() {
                  _layout = i;
                  if (i == 2 && _defaultPage == 0) _defaultPage = 1;
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '以上三项为界面占位，不会写入配置，重启后恢复默认；'
            '布局模式与「外观 · 布局模式」是同一项设置。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
        ),
        const SizedBox(height: 24),
        const SettingsSectionTitle('开机与后台'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _switchRow(
                '开机自启动',
                '登录系统后自动启动哲听（仅桌面应用可用）',
                _autostart,
                (v) => setState(() => _autostart = v),
                Icons.rocket_launch_outlined,
              ),
              const SettingsDivider(),
              _switchRow(
                '关闭窗口后最小化到托盘',
                '保留后台播放与桌面歌词，从系统托盘恢复窗口',
                _minimizeToTray,
                (v) => setState(() => _minimizeToTray = v),
                Icons.minimize,
              ),
              const SettingsDivider(),
              _switchRow(
                '启动时恢复桌面歌词',
                '上次开启过桌面歌词时，启动后自动重新显示',
                _restoreDesktopLyrics,
                (v) => setState(() => _restoreDesktopLyrics = v),
                Icons.lyrics_outlined,
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const SettingsSectionTitle('快捷入口'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _entryRow(
                c,
                '外观与主题',
                '主题模式、强调色与背景壁纸',
                '外观',
                () => _snack('主题、强调色与壁纸请在「外观」分类中调整（演示）'),
              ),
              const SettingsDivider(),
              _entryRow(
                c,
                '音源管理',
                '已启用的音源与解析顺序',
                '音源',
                () => _snack('音源管理在「音源设置」分类中（演示）'),
              ),
              const SettingsDivider(),
              _entryRow(
                c,
                '底栏样式',
                '手持端导航图标与悬浮底栏',
                'Android',
                () => _snack('底栏设置在「Android 功能」分类中（演示）'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '开机自启动依赖桌面外壳的系统登录项；托盘与桌面歌词恢复在实验壳内仅保留开关状态。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
        ),
      ],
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

  Widget _entryRow(
    ZtColors c,
    String title,
    String subtitle,
    String tag,
    VoidCallback onTap,
  ) {
    return SettingsRow(
      title: title,
      subtitle: subtitle,
      semanticLabel: title,
      onTap: onTap,
      trailing: Text(
        tag,
        style: TextStyle(fontSize: 13, color: c.textSecondary),
      ),
    );
  }
}

/// 单选胶囊组：对应原仓库 `SettingSelect` 的「当前值 + 可选项」语义，
/// 这里用平铺胶囊替代弹层，方便演示与窄屏换行。
class _ChoiceField extends StatelessWidget {
  const _ChoiceField({
    required this.label,
    required this.description,
    required this.options,
    required this.index,
    required this.onSelect,
    this.disabled = const <int>{},
  });

  final String label;
  final String description;
  final List<String> options;
  final int index;
  final ValueChanged<int> onSelect;
  final Set<int> disabled;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(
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
              const SizedBox(width: 8),
              Text(
                options[index],
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            description,
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (var i = 0; i < options.length; i++)
                SettingsChoiceChip(
                  label: options[i],
                  selected: index == i,
                  semanticLabel: '$label ${options[i]}',
                  onTap: disabled.contains(i) ? null : () => onSelect(i),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
