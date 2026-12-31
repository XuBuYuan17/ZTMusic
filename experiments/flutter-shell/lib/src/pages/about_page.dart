import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/page_title.dart';
import '../widgets/pressable.dart';

/// 贡献者：对照原版 `AboutPage.svelte` 的 `contributors`（原版为可点外链，实验壳走提示）。
const _contributors = [
  'XuBuYuan17（本人）',
  'Claude Code',
  'ChatGPT',
  'DeepSeek',
  'LongChat',
];

/// 技术栈：实验壳自身的栈（原版列的是 Tauri 版 Svelte/Vite/Tauri 等）。
const _stack = [
  ('Flutter 3.50', '界面'),
  ('Dart 3', '语言'),
  ('Riverpod 2', '状态'),
  ('Rust', '核心 FFI'),
  ('rusqlite', '本地存储'),
  ('ZtPlayer', 'Android 原生插件'),
  ('Material 3', '组件与主题'),
];

/// 关于页，对照原版 `src/lib/pages/AboutPage.svelte` 的成分与 CSS：
/// 头部标识（图标 + 哲听 + 版本胶囊 + 副标题）、检查更新、群组/项目主页、
/// 贡献者 chips、作者的话、免责声明、技术栈与开源（含字体/图标许可说明）。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  bool _checking = false;
  bool _checked = false;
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
      _checked = true;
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
        // 原版 `.about-page { max-width: 820px; margin: 0 auto; gap: 14px }`。
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _head(c),
                _card([
                  _row(
                    c,
                    title: '检查更新',
                    subtitle: '对比最新正式版本',
                    trailing: _checking ? '检查中…' : '检查',
                    accent: true,
                    dimmed: _checking,
                    onTap: _checking ? null : _checkUpdates,
                  ),
                  if (_updateMessage.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 13),
                      child: Text(
                        _updateMessage,
                        style: TextStyle(fontSize: 12, height: 1.5, color: c.textSecondary),
                      ),
                    ),
                  // 原版检查到版本信息后才出现「版本发布页」行。
                  if (_checked && !_checking)
                    _row(
                      c,
                      title: '版本发布页',
                      subtitle: '查看更新和可用安装包',
                      onTap: () => _tip('打开版本发布页（演示）'),
                    ),
                ]),
                const SizedBox(height: 14),
                _card([
                  _row(
                    c,
                    title: '群组',
                    trailing: '暂无群组',
                  ),
                  _row(
                    c,
                    title: '项目主页',
                    subtitle: 'GitHub · ZTMusic',
                    onTap: () => _tip('打开项目主页（演示）'),
                  ),
                ]),
                const SizedBox(height: 14),
                _card(
                  [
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
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: c.divider),
                              ),
                              child: Text(
                                name,
                                style: TextStyle(fontSize: 12, height: 1.4, color: c.text),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  padded: true,
                ),
                const SizedBox(height: 14),
                _card(
                  [
                    _heading(c, '作者的话'),
                    Text(
                      '最初只是想给自己做一个安静的听歌工具，后来慢慢有了更多功能。'
                      '希望你能在这里找到喜欢的音乐，也欢迎一起参与改进。',
                      style: TextStyle(fontSize: 13, height: 1.75, color: c.textSecondary),
                    ),
                  ],
                  padded: true,
                ),
                const SizedBox(height: 14),
                _card(
                  [
                    _heading(c, '免责声明'),
                    Text(
                      '哲听不提供音乐内容本身，播放、登录、歌单和歌词等能力来自第三方接口与网易云账号状态。'
                      '音乐版权归网易云音乐及各版权方所有。',
                      style: TextStyle(fontSize: 13, height: 1.75, color: c.textSecondary),
                    ),
                    Text(
                      '本项目仅供个人学习与技术交流，请勿用于商业用途。'
                      '使用时请遵守相关服务条款和版权规则。',
                      style: TextStyle(fontSize: 13, height: 1.75, color: c.textSecondary),
                    ),
                  ],
                  padded: true,
                ),
                const SizedBox(height: 14),
                _card(
                  [
                    _heading(c, '技术栈与开源'),
                    _stackGrid(c),
                    SizedBox(width: double.infinity, height: 1, child: ColoredBox(color: c.divider)),
                    Text(
                      '本应用使用 HarmonyOS Sans 字体，Copyright 2021 Huawei Device Co., Ltd.，'
                      '依 HarmonyOS Sans Fonts License Agreement 授权随包分发，字体文件未经修改。'
                      '完整条款见 fonts/HarmonyOS-Sans-LICENSE.txt。',
                      style: TextStyle(fontSize: 12, height: 1.7, color: c.textTertiary),
                    ),
                    Text(
                      '部分图标使用 Material Symbols，遵循 Apache License 2.0；'
                      '许可文件见 licenses/Material-Symbols-LICENSE.txt。',
                      style: TextStyle(fontSize: 12, height: 1.7, color: c.textTertiary),
                    ),
                    ZtPressable(
                      pressedScale: 0.97,
                      onTap: () => _tip('打开 NeteaseCloudMusicApi Enhanced（演示）'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          'NeteaseCloudMusicApi Enhanced',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.accent),
                        ),
                      ),
                    ),
                  ],
                  padded: true,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// 原版 `.about-head`：图标 76（≤720px 时 64）+ 标题行（26px / 移动 23px）+ 版本胶囊 + 副标题。
  Widget _head(ZtColors c) {
    final mobile = widget.isMobile;
    final iconSize = mobile ? 64.0 : 76.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(2, 6, 2, mobile ? 14 : 20),
      child: Row(
        children: [
          Container(
            width: iconSize,
            height: iconSize,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(iconSize * 0.24),
              // 原版 `--accent-gradient`：135deg #ff3b30 → #e60012。
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFF3B30), Color(0xFFE60012)],
              ),
            ),
            child: Icon(Icons.graphic_eq, color: Colors.white, size: iconSize * 0.45),
          ),
          SizedBox(width: mobile ? 14 : 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '哲听',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: mobile ? 23 : 26,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          color: c.text,
                        ),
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
                        'v0.1.0',
                        style: TextStyle(
                          fontSize: 11,
                          color: c.textSecondary,
                          fontFeatures: const [FontFeature('tnum')],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '一个安静的网易云音乐客户端',
                  style: TextStyle(fontSize: 13, height: 1.5, color: c.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 原版 `.about-section, .about-card`：1px 边框、`--radius-md`(12)、`--bg-surface`。
  /// 行卡（默认）无内边距、相邻 `_row` 之间补 1px 分隔线；
  /// 文字卡 `padded: true` 对应 `.about-card { padding: 18px 16px; gap: 12px }`。
  Widget _card(List<Widget> children, {bool padded = false}) {
    final c = ZtColors.of(context);
    Widget body;
    if (padded) {
      body = Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              children[i],
            ],
          ],
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            // `.about-row + .about-row { border-top }`：仅相邻两行之间画分隔线。
            if (i > 0 && children[i] is _RowMarker && children[i - 1] is _RowMarker)
              Container(height: 1, color: c.divider),
            children[i],
          ],
        ],
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: c.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: body,
    );
  }

  /// 卡片内标题（原版 `.about-card h2`：12px w500 secondary，字距 .02em）。
  Widget _heading(ZtColors c, String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.24,
        color: c.textSecondary,
      ),
    );
  }

  /// 列表行（原版 `.about-row`：min-height 56、padding 13/16、hover 背景）。
  /// 返回用 [_RowMarker] 包裹以便 [_card] 在相邻行之间补分隔线。
  Widget _row(
    ZtColors c, {
    required String title,
    String? subtitle,
    String? trailing,
    bool accent = false,
    bool dimmed = false,
    VoidCallback? onTap,
  }) {
    Widget content = Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.text),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, height: 1.5, color: c.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null)
            Text(
              trailing,
              style: TextStyle(
                fontSize: accent ? 13 : 12,
                fontWeight: accent ? FontWeight.w500 : FontWeight.w400,
                color: accent ? c.accent : c.textSecondary,
              ),
            ),
        ],
      ),
    );
    if (dimmed) {
      content = Opacity(opacity: 0.65, child: content);
    }
    final boxed = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: content,
    );
    final Widget row = onTap == null
        ? boxed
        : ZtPressable(
            pressedScale: 1.0,
            hoverColor: c.hover,
            semanticLabel: title,
            onTap: onTap,
            child: boxed,
          );
    return _RowMarker(row);
  }

  /// 原版 `.about-stack`：auto-fill minmax(148px,1fr)、1px 缝隙、外框圆角 `--radius-sm`。
  Widget _stackGrid(ZtColors c) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 298.0;
        int cols = ((width + 1) / 149).floor();
        if (cols < 1) cols = 1;
        if (widget.isMobile) cols = math.min(cols, 2);
        final rows = <Widget>[];
        for (var i = 0; i < _stack.length; i += cols) {
          if (rows.isNotEmpty) {
            rows.add(
              SizedBox(width: double.infinity, height: 1, child: ColoredBox(color: c.divider)),
            );
          }
          final end = math.min(i + cols, _stack.length);
          final cells = <Widget>[];
          for (var j = i; j < end; j++) {
            if (cells.isNotEmpty) {
              cells.add(SizedBox(width: 1, child: ColoredBox(color: c.divider)));
            }
            final item = _stack[j];
            cells.add(
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.$1,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.text),
                      ),
                      const SizedBox(height: 3),
                      Text(item.$2, style: TextStyle(fontSize: 11, height: 1.2, color: c.textTertiary)),
                    ],
                  ),
                ),
              ),
            );
          }
          // auto-fill 的空轨道也要占位，保持列宽一致。
          for (var j = end; j < i + cols; j++) {
            cells.add(SizedBox(width: 1, child: ColoredBox(color: c.divider)));
            cells.add(const Expanded(child: SizedBox.expand()));
          }
          rows.add(
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: cells),
            ),
          );
        }
        return Container(
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(ZtRadii.sm),
            border: Border.all(color: c.divider),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        );
      },
    );
  }
}

/// 标记 `_row` 产物，供 [_card] 判断相邻行之间是否需要 1px 分隔线。
class _RowMarker extends StatelessWidget {
  const _RowMarker(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
