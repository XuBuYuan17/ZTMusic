import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import 'settings_kit.dart';

class PlaybackSettingsPage extends ConsumerStatefulWidget {
  const PlaybackSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<PlaybackSettingsPage> createState() =>
      _PlaybackSettingsPageState();
}

class _PlaybackSettingsPageState extends ConsumerState<PlaybackSettingsPage> {
  bool _autoNext = true;
  bool _preload = true;
  bool _crossfade = false;
  bool _gapless = true;
  bool _rememberProgress = true;

  int _quality = 2;

  static const _qualities = ['标准', '较高', '极高', '无损', 'Hi-Res'];
  static const _qualityDescs = [
    '128 kbps · MP3，流量占用最小',
    '192 kbps · MP3，均衡音质与体积',
    '320 kbps · MP3，推荐默认音质',
    'FLAC 无损音质，需要会员权益',
    '最高 192 kHz / 24 bit，需要会员权益',
  ];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '播放设置', showBrand: widget.isMobile, onBack: widget.onBack),
        const SizedBox(height: 18),
        const SettingsSectionTitle('播放行为'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              _switchRow(
                '自动播放下一首',
                '当前歌曲结束后自动播放队列中的下一首',
                _autoNext,
                (v) => setState(() => _autoNext = v),
              ),
              Divider(height: 1, color: c.divider),
              _switchRow(
                '预加载',
                '提前缓冲队列中的下一首歌曲，减少等待',
                _preload,
                (v) => setState(() => _preload = v),
              ),
              Divider(height: 1, color: c.divider),
              _switchRow(
                '淡入淡出',
                '切歌时音量平滑过渡，避免突兀',
                _crossfade,
                (v) => setState(() => _crossfade = v),
              ),
              Divider(height: 1, color: c.divider),
              _switchRow(
                '无缝衔接',
                '自动跳过相邻歌曲间多余的静音间隙',
                _gapless,
                (v) => setState(() => _gapless = v),
              ),
              Divider(height: 1, color: c.divider),
              _switchRow(
                '记住播放进度',
                '重启应用后恢复上次播放的歌曲与位置',
                _rememberProgress,
                (v) => setState(() => _rememberProgress = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SettingsSectionTitle('音质偏好'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (var i = 0; i < _qualities.length; i++) ...[
                if (i > 0) Divider(height: 1, color: c.divider),
                ZtPressable(
                  onTap: () => setState(() => _quality = i),
                  borderRadius: BorderRadius.circular(ZtRadii.sm),
                  semanticLabel: '音质 ${_qualities[i]}',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        SettingsRadioDot(selected: _quality == i),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _qualities[i],
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: _quality == i
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: c.text,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _qualityDescs[i],
                                style: TextStyle(fontSize: 12, color: c.textTertiary),
                              ),
                            ],
                          ),
                        ),
                        if (i == 4)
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
                              '最高',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: c.accent,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          '以上选项均为本地演示状态，重启后恢复默认；音质偏好不会实际影响播放。',
          style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
        ),
      ],
    );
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
