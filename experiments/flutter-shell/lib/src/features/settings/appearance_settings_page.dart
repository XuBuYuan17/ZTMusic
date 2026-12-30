import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
import '../startup/wallpaper_layer.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import 'settings_kit.dart';

class AppearanceSettingsPage extends ConsumerWidget {
  const AppearanceSettingsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pad = isMobile ? 16.0 : 8.0;
    final mode = ref.watch(themeModeProvider);
    final isDark = mode == ThemeMode.dark;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(title: '外观', showBrand: isMobile, onBack: onBack),
        const SizedBox(height: 18),
        const SettingsSectionTitle('主题模式'),
        Row(
          children: [
            Expanded(
              child: _ThemeOptionCard(
                label: '浅色',
                dark: false,
                selected: !isDark,
                onTap: () =>
                    ref.read(themeModeProvider.notifier).state = ThemeMode.light,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _ThemeOptionCard(
                label: '深色',
                dark: true,
                selected: isDark,
                onTap: () =>
                    ref.read(themeModeProvider.notifier).state = ThemeMode.dark,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          '主题切换立即生效，并应用到整个应用。',
          style: TextStyle(
            fontSize: 12,
            color: ZtColors.of(context).textTertiary,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 20),
        const SettingsSectionTitle('布局模式'),
        const _LayoutModePicker(),
        const SizedBox(height: 20),
        const SettingsSectionTitle('歌词'),
        const _LyricFontSizeCard(),
        const SizedBox(height: 20),
        const SettingsSectionTitle('动态效果'),
        const _MotionCard(),
        const SizedBox(height: 20),
        const SettingsSectionTitle('壁纸'),
        const _WallpaperCard(),
      ],
    );
  }
}

class _ThemeOptionCard extends StatelessWidget {
  const _ThemeOptionCard({
    required this.label,
    required this.dark,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool dark;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(ZtRadii.lg),
      semanticLabel: '$label主题',
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(ZtRadii.lg),
          border: Border.all(
            color: selected ? c.accent : c.divider,
            width: 1.5,
          ),
        ),
        child: Column(
          children: [
            _MiniPreview(dark: dark),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? c.accent : c.text,
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.check_circle, size: 16, color: c.accent),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniPreview extends StatelessWidget {
  const _MiniPreview({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final bg = dark ? const Color(0xFF141414) : const Color(0xFFF4F6FA);
    final card = dark ? const Color(0xFF242424) : const Color(0xFFFFFFFF);
    final line = dark ? const Color(0xFF3A3A3C) : const Color(0xFFD5D9E2);
    final accent = dark ? const Color(0xFFFF3B30) : const Color(0xFFE60012);
    return Container(
      height: 84,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: line.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Container(
                width: 34,
                height: 5,
                decoration: BoxDecoration(
                  color: line,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                      decoration: BoxDecoration(
                        color: card,
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LayoutModePicker extends StatefulWidget {
  const _LayoutModePicker();

  @override
  State<_LayoutModePicker> createState() => _LayoutModePickerState();
}

class _LayoutModePickerState extends State<_LayoutModePicker> {
  int _index = 0;

  static const _labels = ['自动', '手持端', '桌面端'];
  static const _descs = [
    '窗口宽 > 高 时使用桌面外壳，否则使用手持端外壳',
    '始终使用底部导航与手持端布局',
    '始终使用侧边栏与桌面端布局',
  ];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < _labels.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: ZtPressable(
                    onTap: () => setState(() => _index = i),
                    borderRadius: BorderRadius.circular(ZtRadii.md),
                    child: AnimatedContainer(
                      duration: ZtMotion.effective(context, ZtMotion.fast),
                      curve: ZtMotion.standard,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _index == i ? c.accentSoft : c.layer,
                        borderRadius: BorderRadius.circular(ZtRadii.md),
                        border: Border.all(
                          color: _index == i ? c.accent : c.divider,
                          width: 1.5,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_index == i) ...[
                            Icon(Icons.check, size: 14, color: c.accent),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            _labels[i],
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight:
                                  _index == i ? FontWeight.w700 : FontWeight.w500,
                              color: _index == i ? c.accent : c.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _descs[_index],
            style: TextStyle(fontSize: 12, color: c.textSecondary, height: 1.45),
          ),
          const SizedBox(height: 4),
          Text(
            '仅展示：暂未接入实际布局切换，当前布局由窗口比例自动决定。',
            style: TextStyle(fontSize: 11, color: c.textTertiary, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _LyricFontSizeCard extends StatefulWidget {
  const _LyricFontSizeCard();

  @override
  State<_LyricFontSizeCard> createState() => _LyricFontSizeCardState();
}

class _LyricFontSizeCardState extends State<_LyricFontSizeCard> {
  double _size = 18;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('歌词字体大小', style: TextStyle(fontSize: 14, color: c.text)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_size.round()}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 56,
            child: Center(
              child: Text(
                '让风吹过耳边',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: _size,
                  fontWeight: FontWeight.w500,
                  color: c.textSecondary,
                  height: 1.3,
                ),
              ),
            ),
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
              value: _size,
              min: 14,
              max: 28,
              divisions: 14,
              label: '${_size.round()}',
              onChanged: (v) => setState(() => _size = v),
            ),
          ),
          Row(
            children: [
              Text('14', style: TextStyle(fontSize: 11, color: c.textTertiary)),
              const Spacer(),
              Text('28', style: TextStyle(fontSize: 11, color: c.textTertiary)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '歌词字号为演示占位，仅在此页预览，不会写入播放页。',
            style: TextStyle(fontSize: 11, color: c.textTertiary, height: 1.45),
          ),
        ],
      ),
    );
  }
}

class _MotionCard extends StatefulWidget {
  const _MotionCard();

  @override
  State<_MotionCard> createState() => _MotionCardState();
}

class _MotionCardState extends State<_MotionCard> {
  bool _followSystem = true;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final reduced = ZtMotion.reduced(context);
    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SettingsSwitchRow(
            title: '遵循系统减少动态效果',
            subtitle: '系统开启「减少动态效果」时，关闭页面切换与按压缩放动画',
            value: _followSystem,
            onChanged: (v) => setState(() => _followSystem = v),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: c.divider),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(Icons.info_outline, size: 15, color: c.textTertiary),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '当前系统：${reduced ? '已开启减少动态效果' : '未开启'}。'
                  '此项为演示占位，界面动效目前始终遵循系统设置。',
                  style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.45),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}


/// 壁纸遮罩浓度与背景模糊（对应 WallpaperLayer.svelte 的 appearance 片段）。
class _WallpaperCard extends StatefulWidget {
  const _WallpaperCard();

  @override
  State<_WallpaperCard> createState() => _WallpaperCardState();
}

class _WallpaperCardState extends State<_WallpaperCard> {
  double _opacity = 0.55;
  double _blur = 12;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '背景遮罩与模糊只作用于启用了壁纸层的播放/发现视图；当前为本地演示状态。',
            style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.4),
          ),
          const SizedBox(height: 8),
          WallpaperControls(
            opacity: _opacity,
            blur: _blur,
            onOpacity: (v) => setState(() => _opacity = v),
            onBlur: (v) => setState(() => _blur = v),
          ),
        ],
      ),
    );
  }
}
