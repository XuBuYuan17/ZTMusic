import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import 'settings_kit.dart';

/// 关于：对应设置分类 `about`（原仓库直接渲染 `AboutPage.svelte`）。
/// 这里保留版本信息、检查更新、项目主页与开源许可，其余文案按原文迁移。
/// 版本号取自 `pubspec.yaml`（0.1.0+1），更新检查与外链跳转均为演示占位。
class AboutSettingsPage extends StatefulWidget {
  const AboutSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  State<AboutSettingsPage> createState() => _AboutSettingsPageState();
}

class _AboutSettingsPageState extends State<AboutSettingsPage> {
  static const _version = '0.1.0';
  static const _repository = 'https://github.com/XuBuYuan17/ZTMusic';

  static const _stack = <_StackItem>[
    _StackItem('Svelte 5', '界面与状态'),
    _StackItem('Vite 8', '构建'),
    _StackItem('Tauri 2', '桌面外壳'),
    _StackItem('Rust', '原生桥接'),
    _StackItem('TypeScript', '类型'),
    _StackItem('Motion', '动画'),
    _StackItem('SQLocal', '本地存储'),
  ];

  static const _shellStack = <_StackItem>[
    _StackItem('Flutter 3.50', '实验壳界面'),
    _StackItem('Riverpod', '状态'),
    _StackItem('Rust ABI v1', 'FFI 内核'),
  ];

  static const _contributors = [
    'XuBuYuan17（本人）',
    'Claude Code',
    'ChatGPT',
    'DeepSeek',
    'LongChat',
  ];

  bool _checking = false;
  bool _updateChecked = false;
  String _updateMessage = '';
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _snack(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(milliseconds: 1800)),
    );
  }

  void _checkUpdates() {
    if (_checking) return;
    _timer?.cancel();
    setState(() {
      _checking = true;
      _updateChecked = false;
      _updateMessage = '';
    });
    _timer = Timer(const Duration(milliseconds: 1200), () {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _updateChecked = true;
        _updateMessage = '当前版本号与正式版 $_version 一致';
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);

    return SettingsSubpage(
      title: '关于',
      isMobile: widget.isMobile,
      onBack: widget.onBack,
      children: <Widget>[
        _header(c),
        const SizedBox(height: 24),
        const SettingsSectionTitle('版本信息'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _row(
                c,
                title: '检查更新',
                subtitle: '对比最新正式版本',
                action: _checking ? '检查中…' : '检查',
                actionIsAccent: true,
                busy: _checking,
                trailingText: _updateMessage,
                onTap: _checkUpdates,
              ),
              if (_updateChecked) ...<Widget>[
                const SettingsDivider(),
                _row(
                  c,
                  title: '版本发布页',
                  subtitle: '查看更新和可用安装包',
                  onTap: () => _snack('打开版本发布页（演示，未跳转外部浏览器）'),
                ),
              ],
              const SettingsDivider(),
              _row(
                c,
                title: '当前版本',
                subtitle: 'pubspec 0.1.0+1 · 演示界面',
                value: 'v$_version',
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const SettingsSectionTitle('社区与项目'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: <Widget>[
              _row(c, title: '群组', subtitle: '交流与反馈', value: '暂无群组'),
              const SettingsDivider(),
              _row(
                c,
                title: '项目主页',
                subtitle: 'GitHub · ZTMusic',
                onTap: () => _snack('$_repository（演示，未跳转外部浏览器）'),
              ),
              const SettingsDivider(),
              _row(
                c,
                title: '开源许可',
                subtitle: '查看 Flutter 依赖的许可证文本',
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: '哲听',
                  applicationVersion: _version,
                  applicationIcon: const Icon(Icons.graphic_eq, size: 32),
                  applicationLegalese: '本项目仅供个人学习与技术交流，请勿用于商业用途。',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        const SettingsSectionTitle('技术栈与开源'),
        SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Tauri 版',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final item in _stack) _tag(c, '${item.name} · ${item.note}'),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Flutter 实验壳',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: c.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final item in _shellStack) _tag(c, '${item.name} · ${item.note}'),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '实验壳复用同一套 Rust 内核与主题变量，界面逐页从 Svelte 迁移到 Flutter，'
                '未接入的功能以演示状态占位。',
                style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.7),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '贡献者',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final name in _contributors)
                    _tag(c, name, onTap: () => _snack('打开 $name 的主页（演示）')),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _textCard(c, '作者的话', [
          '最初只是想给自己做一个安静的听歌工具，后来慢慢有了更多功能。'
              '希望你能在这里找到喜欢的音乐，也欢迎一起参与改进。',
        ]),
        const SizedBox(height: 16),
        _textCard(c, '免责声明', [
          '哲听不提供音乐内容本身，播放、登录、歌单和歌词等能力来自第三方接口与网易云账号状态。'
              '音乐版权归网易云音乐及各版权方所有。',
          '本项目仅供个人学习与技术交流，请勿用于商业用途。'
              '使用时请遵守相关服务条款和版权规则。',
        ]),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '关于页内容取自 Tauri 版 AboutPage；实验壳未接入更新检查接口与外部链接跳转。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
        ),
      ],
    );
  }

  Widget _header(ZtColors c) {
    return SettingsCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      child: Row(
        children: <Widget>[
          Container(
            width: 60,
            height: 60,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(ZtRadii.lg),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [c.accent, c.accent.withValues(alpha: 0.65)],
              ),
            ),
            child: const Icon(Icons.graphic_eq, size: 28, color: Colors.white),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      '哲听',
                      style: TextStyle(
                        fontSize: 26,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: c.elevated,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'v$_version',
                        style: TextStyle(fontSize: 11, color: c.textSecondary),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '一个安静的网易云音乐客户端',
                  style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(
    ZtColors c, {
    required String title,
    required String subtitle,
    String value = '',
    String action = '',
    String trailingText = '',
    bool actionIsAccent = false,
    bool busy = false,
    VoidCallback? onTap,
  }) {
    final Color actionColor = actionIsAccent ? c.accent : c.textSecondary;
    final Widget? trailing;
    if (busy) {
      trailing = Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 15,
            height: 15,
            child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
          ),
          if (action.isNotEmpty) ...<Widget>[
            const SizedBox(width: 8),
            Text(
              action,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                fontWeight: FontWeight.w400,
                color: actionColor,
              ),
            ),
          ],
        ],
      );
    } else if (value.isNotEmpty) {
      trailing = Text(
        value,
        style: TextStyle(
          fontSize: 15,
          height: 1.4,
          fontWeight: FontWeight.w400,
          color: c.textSecondary,
        ),
      );
    } else if (action.isNotEmpty) {
      trailing = Text(
        action,
        style: TextStyle(
          fontSize: 15,
          height: 1.4,
          fontWeight: FontWeight.w400,
          color: actionColor,
        ),
      );
    } else {
      trailing = null;
    }
    return SettingsRow(
      title: title,
      subtitle: subtitle,
      note: trailingText.isEmpty ? null : trailingText,
      semanticLabel: title,
      onTap: onTap,
      trailing: trailing,
    );
  }

  Widget _tag(ZtColors c, String label, {VoidCallback? onTap}) {
    final Widget child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.divider),
      ),
      child: Text(label, style: TextStyle(fontSize: 13, color: c.textSecondary)),
    );
    if (onTap == null) return child;
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      hoverColor: c.hover,
      pressedScale: 0.97,
      semanticLabel: label,
      child: child,
    );
  }

  Widget _textCard(ZtColors c, String title, List<String> paragraphs) {
    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: c.text,
            ),
          ),
          for (final text in paragraphs) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              text,
              style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.7),
            ),
          ],
        ],
      ),
    );
  }
}

class _StackItem {
  const _StackItem(this.name, this.note);

  final String name;
  final String note;
}
