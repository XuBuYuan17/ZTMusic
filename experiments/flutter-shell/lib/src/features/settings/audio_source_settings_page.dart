import 'package:flutter/material.dart';

import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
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
      color: Color(0xFFE60012),
      switchable: true,
    ),
    _SourceSpec(
      id: 'bilibili',
      name: 'B 站音频',
      desc: '补充音源 · 从视频中提取音频',
      icon: Icons.smart_display_outlined,
      color: Color(0xFF00A1D6),
      switchable: true,
    ),
    _SourceSpec(
      id: 'local',
      name: '本地音乐',
      desc: '扫描本机音乐文件并加入曲库',
      icon: Icons.folder_outlined,
      color: Color(0xFF00C2A8),
      switchable: true,
    ),
    _SourceSpec(
      id: 'webdav',
      name: 'WebDAV',
      desc: '连接自己的 WebDAV 音乐目录',
      icon: Icons.cloud_outlined,
      color: Color(0xFF7C6CF0),
      switchable: true,
    ),
    _SourceSpec(
      id: 'lx',
      name: 'LX 自定义音源',
      desc: '导入自定义音源脚本，需要额外配置',
      icon: Icons.tune,
      color: Color(0xFFF59E0B),
      switchable: false,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;
    final enabledCount = _enabled.values.where((v) => v).length;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(
          title: '音源设置',
          subtitle: '已启用 $enabledCount 个音源 · 演示数据',
          showBrand: widget.isMobile,
          onBack: widget.onBack,
        ),
        const SizedBox(height: 18),
        const SettingsSectionTitle('音源列表'),
        for (final spec in _sources)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _sourceCard(context, c, spec),
          ),
        const SizedBox(height: 6),
        Text(
          '音源用于搜索歌曲与解析播放地址，已启用的音源会按顺序依次尝试。'
          '当前为界面演示，开关不会发起真实请求。',
          style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.55),
        ),
      ],
    );
  }

  Widget _sourceCard(BuildContext context, ZtColors c, _SourceSpec spec) {
    final enabled = _enabled[spec.id] ?? false;
    final dotColor = enabled ? const Color(0xFF34C759) : c.textTertiary;

    final content = Row(
      children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: spec.color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(ZtRadii.md),
          ),
          child: Icon(spec.icon, size: 20, color: spec.color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                spec.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: c.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                spec.desc,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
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
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: enabled ? c.textSecondary : c.textTertiary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (spec.switchable)
          Switch(
            value: enabled,
            onChanged: (v) => setState(() => _enabled[spec.id] = v),
          )
        else
          Icon(Icons.chevron_right, size: 20, color: c.textTertiary),
      ],
    );

    if (spec.switchable) {
      return SettingsCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: content,
      );
    }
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
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      semanticLabel: spec.name,
      child: SettingsCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        child: content,
      ),
    );
  }
}

class _SourceSpec {
  const _SourceSpec({
    required this.id,
    required this.name,
    required this.desc,
    required this.icon,
    required this.color,
    required this.switchable,
  });

  final String id;
  final String name;
  final String desc;
  final IconData icon;
  final Color color;
  final bool switchable;
}
