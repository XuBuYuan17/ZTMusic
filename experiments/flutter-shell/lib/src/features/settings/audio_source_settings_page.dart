import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import 'settings_kit.dart';

class AudioSourceSettingsPage extends StatefulWidget {
  const AudioSourceSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  State<AudioSourceSettingsPage> createState() =>
      _AudioSourceSettingsPageState();
}

class _AudioSourceSettingsPageState extends State<AudioSourceSettingsPage> {
  final Map<String, bool> _enabled = {
    'netease': true,
    'bilibili': true,
    'local': false,
    'webdav': false,
  };

  static const _sources = [
    _SourceSpec(
      id: 'netease',
      name: '网易云音乐',
      desc: '主音源 · 搜索、歌单与播放地址解析',
      icon: Icons.library_music_outlined,
      switchable: true,
    ),
    _SourceSpec(
      id: 'bilibili',
      name: 'B 站音频',
      desc: '补充音源 · 从视频中提取音频',
      icon: Icons.smart_display_outlined,
      switchable: true,
    ),
    _SourceSpec(
      id: 'local',
      name: '本地音乐',
      desc: '扫描本机音乐文件并加入曲库',
      icon: Icons.folder_outlined,
      switchable: true,
    ),
    _SourceSpec(
      id: 'webdav',
      name: 'WebDAV',
      desc: '连接自己的 WebDAV 音乐目录',
      icon: Icons.cloud_outlined,
      switchable: true,
    ),
    _SourceSpec(
      id: 'lx',
      name: 'LX 自定义音源',
      desc: '导入自定义音源脚本，需要额外配置',
      icon: Icons.tune,
      switchable: false,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final enabledCount = _enabled.values.where((v) => v).length;

    return SettingsSubpage(
      title: '音源设置',
      subtitle: '已启用 $enabledCount 个音源 · 演示数据',
      isMobile: widget.isMobile,
      onBack: widget.onBack,
      children: <Widget>[
        const SettingsSectionTitle('音源列表'),
        SettingsCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < _sources.length; i++) ...<Widget>[
                if (i > 0) const SettingsDivider(),
                _sourceRow(context, c, _sources[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            '音源用于搜索歌曲与解析播放地址，已启用的音源会按顺序依次尝试。'
            '当前为界面演示，开关不会发起真实请求。',
            style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
          ),
        ),
      ],
    );
  }

  Widget _sourceRow(BuildContext context, ZtColors c, _SourceSpec spec) {
    final enabled = _enabled[spec.id] ?? false;
    final dotColor = enabled ? const Color(0xFF34C759) : c.textTertiary;

    final content = Container(
      constraints: const BoxConstraints(minHeight: 54),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 30,
            height: 30,
            child: Center(child: Icon(spec.icon, size: 21, color: c.accent)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  spec.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.4,
                    fontWeight: FontWeight.w400,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  spec.desc,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.5),
                ),
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      enabled ? '已启用' : '未启用',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        fontWeight: FontWeight.w400,
                        color: enabled ? c.textSecondary : c.textTertiary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (spec.switchable) ...<Widget>[
            const SizedBox(width: 12),
            Switch(
              value: enabled,
              onChanged: (v) => setState(() => _enabled[spec.id] = v),
            ),
          ],
        ],
      ),
    );

    if (spec.switchable) return content;
    return ZtPressable(
      onTap: () {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          SnackBar(
            content: const Text('打开「LX 自定义音源」配置（演示）'),
            duration: const Duration(milliseconds: 1600),
          ),
        );
      },
      hoverColor: c.hover,
      pressedScale: 0.995,
      semanticLabel: spec.name,
      child: content,
    );
  }
}

class _SourceSpec {
  const _SourceSpec({
    required this.id,
    required this.name,
    required this.desc,
    required this.icon,
    required this.switchable,
  });

  final String id;
  final String name;
  final String desc;
  final IconData icon;
  final bool switchable;
}
