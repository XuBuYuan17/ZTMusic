import 'package:flutter/material.dart';

import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';
import '../widgets/pressable.dart';

const _contributors = [
  'XuBuYuan17（本人）',
  'Claude Code',
  'ChatGPT',
  'DeepSeek',
  'LongChat',
];

const _stack = [
  ('Flutter 3.50', '界面'),
  ('Dart 3', '语言'),
  ('Riverpod 2', '状态'),
  ('Rust', '核心 FFI'),
  ('rusqlite', '本地存储'),
  ('ZtPlayer', 'Android 原生插件'),
  ('Material 3', '组件与主题'),
];

/// 关于页，对照原仓库 `src/lib/pages/AboutPage.svelte`：
/// 头部标识、版本与更新、社区与项目、贡献者、作者的话、免责声明、技术栈与开源。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  bool _checking = false;
  String _updateMessage = '';

  Future<void> _checkUpdates() async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _updateMessage = '';
    });
    final delay = ZtMotion.reduced(context) ? Duration.zero : const Duration(milliseconds: 600);
    await Future<void>.delayed(delay);
    if (!mounted) return;
    setState(() {
      _checking = false;
      _updateMessage = '当前已是最新版本（v0.1.0）';
    });
  }

  void _tip(String text) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final mobile = widget.isMobile;
    final pad = mobile ? 16.0 : 8.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, mobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '关于', showBrand: mobile, onBack: widget.onBack),
        const SizedBox(height: 12),
        Row(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(colors: [c.accent, c.accent.withValues(alpha: 0.7)]),
              ),
              child: const Icon(Icons.graphic_eq, color: Colors.white, size: 34),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('哲听',
                          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: c.text)),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: c.elevated,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text('v0.1.0',
                            style: TextStyle(fontSize: 11, color: c.textSecondary)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('一个安静的网易云音乐客户端',
                      style: TextStyle(fontSize: 13, color: c.textSecondary)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _card(
          c,
          Column(
            children: [
              _row(
                c,
                title: '检查更新',
                subtitle: '对比最新正式版本',
                trailing: _checking ? '检查中…' : '检查',
                accent: true,
                onTap: _checking ? null : _checkUpdates,
              ),
              if (_updateMessage.isNotEmpty) ...[
                Divider(height: 1, color: c.divider),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(_updateMessage,
                            style: TextStyle(fontSize: 12, color: c.textSecondary)),
                      ),
                    ],
                  ),
                ),
              ],
              Divider(height: 1, color: c.divider),
              _row(
                c,
                title: '版本发布页',
                subtitle: '查看更新和可用安装包',
                onTap: () => _tip('打开版本发布页（演示）'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          c,
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('群组',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                    ),
                    Text('暂无群组', style: TextStyle(fontSize: 12, color: c.textTertiary)),
                  ],
                ),
              ),
              Divider(height: 1, color: c.divider),
              _row(
                c,
                title: '项目主页',
                subtitle: 'GitHub · ZTMusic',
                onTap: () => _tip('打开项目主页（演示）'),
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
              _heading(c, '贡献者'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in _contributors)
                    ZtPressable(
                      borderRadius: BorderRadius.circular(999),
                      pressedScale: 0.96,
                      onTap: () => _tip('打开 $name 的主页（演示）'),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: c.layer,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: c.divider),
                        ),
                        child: Text(name, style: TextStyle(fontSize: 12, color: c.text)),
                      ),
                    ),
                ],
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
              _heading(c, '作者的话'),
              Text(
                '最初只是想给自己做一个安静的听歌工具，后来慢慢有了更多功能。'
                '希望你能在这里找到喜欢的音乐，也欢迎一起参与改进。',
                style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.6),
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
              _heading(c, '免责声明'),
              Text(
                '哲听不提供音乐内容本身，播放、登录、歌单和歌词等能力来自第三方接口与网易云账号状态。'
                '音乐版权归网易云音乐及各版权方所有。\n'
                '本项目仅供个人学习与技术交流，请勿用于商业用途。使用时请遵守相关服务条款和版权规则。',
                style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.6),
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
              _heading(c, '技术栈与开源'),
              Wrap(
                spacing: 18,
                runSpacing: 10,
                children: [
                  for (final item in _stack)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.$1,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.text)),
                        Text(item.$2, style: TextStyle(fontSize: 11, color: c.textTertiary)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '本应用使用 HarmonyOS Sans 字体，Copyright 2021 Huawei Device Co., Ltd.，'
                '依 HarmonyOS Sans Fonts License Agreement 授权随包分发，字体文件未经修改。'
                '完整条款见 fonts/HarmonyOS-Sans-LICENSE.txt。',
                style: TextStyle(fontSize: 11.5, color: c.textTertiary, height: 1.55),
              ),
              const SizedBox(height: 6),
              Text(
                '部分图标使用 Material Symbols，遵循 Apache License 2.0；'
                '许可文件见 licenses/Material-Symbols-LICENSE.txt。',
                style: TextStyle(fontSize: 11.5, color: c.textTertiary, height: 1.55),
              ),
              const SizedBox(height: 6),
              ZtPressable(
                pressedScale: 0.97,
                onTap: () => _tip('打开 NeteaseCloudMusicApi Enhanced（演示）'),
                child: Text(
                  'NeteaseCloudMusicApi Enhanced',
                  style: TextStyle(fontSize: 12, color: c.accent, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card(ZtColors c, Widget child) {
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }

  Widget _heading(ZtColors c, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Text(text,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.text)),
    );
  }

  Widget _row(
    ZtColors c, {
    required String title,
    required String subtitle,
    String? trailing,
    bool accent = false,
    VoidCallback? onTap,
  }) {
    return ZtPressable(
      pressedScale: 0.99,
      hoverColor: c.hover,
      semanticLabel: title,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.text)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(fontSize: 12, color: c.textTertiary)),
                ],
              ),
            ),
            if (trailing != null)
              Text(trailing,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: accent ? c.accent : c.textSecondary)),
          ],
        ),
      ),
    );
  }
}
