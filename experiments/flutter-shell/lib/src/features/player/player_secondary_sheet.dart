import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 播放页的次级面板（对照 Tauri 版 `PlayerSecondarySheet.svelte` 的第二层弹层）。
/// 面板内是「歌词 / 音效 / 播放」三段本地切换，全部只改本地状态，不接内核、不写 provider。
Future<void> showPlayerSecondarySheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: AnimationStyle(
      duration: ZtMotion.effective(context, ZtMotion.medium),
      reverseDuration: ZtMotion.effective(context, ZtMotion.fast),
      curve: ZtMotion.standard,
    ),
    builder: (sheetContext) {
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.82;
      // heightFactor: 1 让面板高度贴合内容（面板外仍可点遮罩关闭），宽屏下限制最大宽度并居中。
      return Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
          child: const PlayerSecondarySheet(),
        ),
      );
    },
  );
}

/// 次级面板正文：自带圆角毛玻璃底，需要放在有界宽度的容器里（bottom sheet / 侧栏弹层均可）。
class PlayerSecondarySheet extends StatefulWidget {
  const PlayerSecondarySheet({super.key});

  @override
  State<PlayerSecondarySheet> createState() => _PlayerSecondarySheetState();
}

class _PlayerSecondarySheetState extends State<PlayerSecondarySheet> {
  static const List<String> _tabLabels = <String>['歌词', '音效', '播放'];
  static const List<String> _aligns = <String>['居左', '居中', '居右'];
  static const List<String> _deltaLabels = <String>[
    '-0.5s',
    '-0.1s',
    '重置',
    '+0.1s',
    '+0.5s',
  ];
  static const List<double> _deltaValues = <double>[-0.5, -0.1, 0, 0.1, 0.5];
  static const List<String> _eqPresets = <String>[
    '平坦',
    '人声',
    '低音',
    '古典',
    '摇滚',
  ];
  static const List<String> _bandLabels = <String>['低频', '中频', '高频'];
  static const List<String> _modes = <String>['顺序播放', '单曲循环', '随机播放'];
  static const List<IconData?> _modeIcons = <IconData?>[
    Icons.repeat,
    Icons.repeat_one,
    Icons.shuffle,
  ];

  int _tab = 0;

  // 歌词段
  int _align = 1;
  double _fontSize = 20;
  bool _bilingual = false;
  double _offset = 0;
  bool _desktopLyrics = false;
  bool _lyricsLocked = true;
  bool _lyricsThrough = false;
  double _desktopOpacity = 0.85;

  // 音效段
  bool _eqEnabled = true;
  int _eqPreset = 1;
  bool _normalize = false;
  bool _spatial = false;
  List<double> _bands = <double>[0.42, 0.68, 0.6];

  // 播放段
  int _mode = 0;
  bool _fadeIn = false;
  double _fadeSeconds = 0.5;
  bool _gapless = true;
  bool _backgroundPlay = true;

  String get _offsetText {
    final String sign = _offset > 0 ? '+' : '';
    return '$sign${_offset.toStringAsFixed(1)}s';
  }

  String _dbLabel(double value) {
    final int db = ((value - 0.5) * 12).round();
    if (db == 0) return '0 dB';
    return db > 0 ? '+$db dB' : '$db dB';
  }

  String _bandSummary() {
    final List<String> parts = <String>[];
    for (var i = 0; i < _bandLabels.length; i++) {
      parts.add('${_bandLabels[i]} ${_dbLabel(_bands[i])}');
    }
    return parts.join(' · ');
  }

  void _nudge(int i) {
    if (i == 2) {
      setState(() => _offset = 0.0);
      return;
    }
    final double next = (_offset + _deltaValues[i]).clamp(-2.0, 2.0).toDouble();
    setState(() => _offset = next);
  }

  List<double> _bandsFor(int preset) {
    switch (preset) {
      case 0:
        return <double>[0.5, 0.5, 0.5];
      case 1:
        return <double>[0.42, 0.68, 0.6];
      case 2:
        return <double>[0.8, 0.46, 0.3];
      case 3:
        return <double>[0.56, 0.5, 0.74];
      default:
        return <double>[0.72, 0.52, 0.66];
    }
  }

  void _applyPreset(int i) {
    setState(() {
      _eqPreset = i;
      _bands = List<double>.from(_bandsFor(i));
      _eqEnabled = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return _SheetGlass(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DragHandle(color: c.textTertiary),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '播放设置',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '歌词 · 音效 · 播放（演示状态）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ZtPressable(
                  onTap: () => Navigator.of(context).pop(),
                  semanticLabel: '关闭播放设置',
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  hoverColor: c.hover,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _SegmentedTabs(
              labels: _tabLabels,
              index: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
          ),
          const SizedBox(height: 6),
          Divider(height: 1, thickness: 1, color: c.divider),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 6, 20, 20 + bottomInset),
              child: AnimatedSwitcher(
                duration: ZtMotion.effective(context, ZtMotion.fast),
                switchInCurve: ZtMotion.standard,
                switchOutCurve: Curves.easeOut,
                layoutBuilder: (currentChild, previousChildren) {
                  final Widget? child = currentChild;
                  return Stack(
                    alignment: Alignment.topCenter,
                    children: <Widget>[
                      ...previousChildren,
                      if (child != null) child,
                    ],
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey<int>(_tab),
                  child: _buildTab(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTab(BuildContext context) {
    switch (_tab) {
      case 0:
        return _lyricTab(context);
      case 1:
        return _effectTab(context);
      default:
        return _playbackTab(context);
    }
  }

  Widget _lyricTab(BuildContext context) {
    final c = ZtColors.of(context);
    final anim = ZtMotion.effective(context, ZtMotion.medium);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHead(
          icon: Icons.format_align_center,
          title: '歌词显示',
        ),
        _ChoiceRow(
          options: _aligns,
          selected: _align,
          onSelected: (i) => setState(() => _align = i),
        ),
        _SliderRow(
          label: '字号',
          valueLabel: '${_fontSize.round()} px',
          value: _fontSize,
          min: 14,
          max: 28,
          divisions: 14,
          onChanged: (v) => setState(() => _fontSize = v),
        ),
        _SwitchRow(
          icon: Icons.translate,
          title: '双语对照',
          subtitle: '有译文时同时显示原文与译文',
          value: _bilingual,
          onChanged: (v) => setState(() => _bilingual = v),
        ),
        const _SectionHead(icon: Icons.schedule, title: '时间轴校准'),
        _SliderRow(
          label: '歌词偏移',
          valueLabel: _offsetText,
          value: _offset,
          min: -2,
          max: 2,
          divisions: 40,
          onChanged: (v) => setState(() => _offset = v),
        ),
        _ChoiceRow(
          options: _deltaLabels,
          selected: -1,
          onSelected: _nudge,
        ),
        const _SectionHead(icon: Icons.desktop_windows, title: '桌面歌词'),
        _SwitchRow(
          icon: Icons.pin_drop,
          title: '显示桌面歌词',
          subtitle: '悬浮在其他应用上方（实验壳仅做样式占位）',
          value: _desktopLyrics,
          onChanged: (v) => setState(() => _desktopLyrics = v),
        ),
        AnimatedSize(
          duration: anim,
          curve: ZtMotion.standard,
          alignment: Alignment.topCenter,
          child: _desktopLyrics
              ? Column(
                  key: const ValueKey<String>('desktop-lyrics'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 6),
                    _LyricPreview(
                      align: _align,
                      fontSize: _fontSize,
                      opacity: _desktopOpacity,
                      bilingual: _bilingual,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _Pill(
                          label: '锁定位置',
                          selected: _lyricsLocked,
                          showCheck: _lyricsLocked,
                          onTap: () => setState(
                            () => _lyricsLocked = !_lyricsLocked,
                          ),
                        ),
                        _Pill(
                          label: '点击穿透',
                          selected: _lyricsThrough,
                          showCheck: _lyricsThrough,
                          onTap: () => setState(
                            () => _lyricsThrough = !_lyricsThrough,
                          ),
                        ),
                      ],
                    ),
                    _SliderRow(
                      label: '透明度',
                      valueLabel: '${(_desktopOpacity * 100).round()}%',
                      value: _desktopOpacity,
                      min: 0.2,
                      max: 1,
                      divisions: 16,
                      onChanged: (v) => setState(() => _desktopOpacity = v),
                    ),
                  ],
                )
              : const SizedBox(width: double.infinity, height: 0),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            '歌词位置与悬浮窗权限由原生侧接管，这里只预览样式。',
            style: TextStyle(fontSize: 11.5, color: c.textTertiary),
          ),
        ),
      ],
    );
  }

  Widget _effectTab(BuildContext context) {
    final c = ZtColors.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHead(icon: Icons.equalizer, title: '音效'),
        _SwitchRow(
          icon: Icons.graphic_eq_rounded,
          title: '启用均衡器',
          subtitle: '实验壳不改动真实音频输出',
          value: _eqEnabled,
          onChanged: (v) => setState(() => _eqEnabled = v),
        ),
        if (!_eqEnabled)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              '均衡器已关闭，下面的调整会保留，重新开启即恢复。',
              style: TextStyle(fontSize: 11.5, color: c.textTertiary),
            ),
          ),
        const _SectionHead(icon: Icons.tune, title: '均衡器预设'),
        _ChoiceRow(
          options: _eqPresets,
          selected: _eqEnabled ? _eqPreset : -1,
          onSelected: _applyPreset,
        ),
        const _SectionHead(icon: Icons.graphic_eq, title: '频段增益'),
        for (var i = 0; i < _bandLabels.length; i++)
          _SliderRow(
            label: _bandLabels[i],
            valueLabel: _dbLabel(_bands[i]),
            value: _bands[i],
            min: 0,
            max: 1,
            divisions: 24,
            onChanged: (v) => setState(() => _bands[i] = v),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: _Pill(
            label: '恢复预设默认',
            icon: Icons.restart_alt,
            selected: false,
            onTap: () =>
                setState(() => _bands = List<double>.from(_bandsFor(_eqPreset))),
          ),
        ),
        const _SectionHead(icon: Icons.volume_up, title: '响度与空间'),
        _SwitchRow(
          icon: Icons.audiotrack,
          title: '音量均衡',
          subtitle: '按歌曲响度信息拉平音量，实验特性',
          value: _normalize,
          onChanged: (v) => setState(() => _normalize = v),
        ),
        _SwitchRow(
          icon: Icons.surround_sound,
          title: '空间音频',
          subtitle: '仅支持的设备生效（演示开关）',
          value: _spatial,
          onChanged: (v) => setState(() => _spatial = v),
        ),
        if (_eqEnabled)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '当前：${_eqPresets[_eqPreset]} · ${_bandSummary()}',
              style: TextStyle(fontSize: 11.5, color: c.textTertiary),
            ),
          ),
      ],
    );
  }

  Widget _playbackTab(BuildContext context) {
    final c = ZtColors.of(context);
    final anim = ZtMotion.effective(context, ZtMotion.medium);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHead(icon: Icons.playlist_play, title: '播放模式'),
        _ChoiceRow(
          options: _modes,
          icons: _modeIcons,
          selected: _mode,
          onSelected: (i) => setState(() => _mode = i),
        ),
        const _SectionHead(icon: Icons.graphic_eq, title: '淡入淡出与衔接'),
        _SwitchRow(
          icon: Icons.graphic_eq,
          title: '淡入淡出',
          subtitle: '切歌时音量渐变，不硬切',
          value: _fadeIn,
          onChanged: (v) => setState(() => _fadeIn = v),
        ),
        AnimatedSize(
          duration: anim,
          curve: ZtMotion.standard,
          alignment: Alignment.topCenter,
          child: _fadeIn
              ? _SliderRow(
                  key: const ValueKey<String>('fade-seconds'),
                  label: '渐变时长',
                  valueLabel: '${_fadeSeconds.toStringAsFixed(1)}s',
                  value: _fadeSeconds,
                  min: 0,
                  max: 3,
                  divisions: 30,
                  onChanged: (v) => setState(() => _fadeSeconds = v),
                )
              : const SizedBox(width: double.infinity, height: 0),
        ),
        _SwitchRow(
          icon: Icons.link,
          title: '无缝播放',
          subtitle: '专辑曲目之间去掉间隙',
          value: _gapless,
          onChanged: (v) => setState(() => _gapless = v),
        ),
        _SwitchRow(
          icon: Icons.phone_android,
          title: '后台继续播放',
          subtitle: '切到其他应用或锁屏后不中断',
          value: _backgroundPlay,
          onChanged: (v) => setState(() => _backgroundPlay = v),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            '面板关闭后以上设置回到初始值（实验壳未接播放内核）。',
            style: TextStyle(fontSize: 11.5, color: c.textTertiary),
          ),
        ),
      ],
    );
  }
}

/// 三段切换：滑块跟着当前段走，尊重「减少动态效果」。
class _SegmentedTabs extends StatelessWidget {
  const _SegmentedTabs({
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.medium);
    final double step = labels.length > 1 ? 2.0 / (labels.length - 1) : 0.0;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.divider),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: duration,
            curve: ZtMotion.standard,
            alignment: Alignment(-1.0 + index * step, 0.0),
            child: FractionallySizedBox(
              widthFactor: 1.0 / labels.length,
              heightFactor: 1.0,
              child: Container(
                decoration: BoxDecoration(
                  color: c.elevated,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.divider),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  child: ZtPressable(
                    onTap: () => onChanged(i),
                    semanticLabel: labels[i],
                    borderRadius: BorderRadius.circular(999),
                    pressedScale: 0.96,
                    child: SizedBox(
                      height: 32,
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: duration,
                          curve: ZtMotion.standard,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: i == index
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: i == index ? c.text : c.textTertiary,
                          ),
                          child: Text(labels[i]),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionHead extends StatelessWidget {
  const _SectionHead({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 15, color: c.textTertiary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 单选组：`selected` 传 -1 表示不高亮（用于纯动作条）。
class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.options,
    required this.selected,
    required this.onSelected,
    this.icons = const <IconData?>[],
  });

  final List<String> options;
  final int selected;
  final ValueChanged<int> onSelected;
  final List<IconData?> icons;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < options.length; i++)
            _Pill(
              label: options[i],
              icon: i < icons.length ? icons[i] : null,
              selected: i == selected,
              showCheck: i == selected,
              onTap: () => onSelected(i),
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.showCheck = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final bool showCheck;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final IconData? glyph =
        (selected && showCheck) ? Icons.check_rounded : icon;

    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(999),
      hoverColor: c.hover,
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.layer,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? c.accent : c.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (glyph != null) ...[
              Icon(
                glyph,
                size: 15,
                color: selected ? c.accent : c.textSecondary,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? c.accent : c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: value ? c.accentSoft : c.layer,
              borderRadius: BorderRadius.circular(ZtRadii.sm),
              border: Border.all(color: value ? c.accent : c.divider),
            ),
            child: Icon(
              icon,
              size: 17,
              color: value ? c.accent : c.textSecondary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: c.text,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 11.5, color: c.textTertiary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// 单行滑条：标题 + 数值 + 跟随手指的滑轨（复用主题的 Slider 配色约定）。
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final int? divisions;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 13, color: c.textSecondary),
                ),
              ),
              Text(
                valueLabel,
                style: TextStyle(
                  fontSize: 12,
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
              label: valueLabel,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// 桌面歌词样式预览：把对齐 / 字号 / 透明度 / 双语真正画出来，避免只剩一行开关。
class _LyricPreview extends StatelessWidget {
  const _LyricPreview({
    required this.align,
    required this.fontSize,
    required this.opacity,
    required this.bilingual,
  });

  final int align;
  final double fontSize;
  final double opacity;
  final bool bilingual;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final CrossAxisAlignment cross = align == 0
        ? CrossAxisAlignment.start
        : align == 1
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.end;
    final TextAlign textAlign =
        align == 0 ? TextAlign.left : align == 1 ? TextAlign.center : TextAlign.right;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: cross,
        children: [
          Text(
            '路口的灯还亮着',
            textAlign: textAlign,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
              height: 1.25,
              color: Colors.white.withValues(alpha: opacity),
            ),
          ),
          if (bilingual)
            Text(
              'The light at the corner is still on',
              textAlign: textAlign,
              style: TextStyle(
                fontSize: (fontSize * 0.7).clamp(10.0, 20.0).toDouble(),
                fontWeight: FontWeight.w400,
                height: 1.3,
                color: Colors.white70.withValues(alpha: opacity),
              ),
            ),
        ],
      ),
    );
  }
}

/// 底部面板的毛玻璃底：只用于内容上方的功能层，圆角顶部。
class _SheetGlass extends StatelessWidget {
  const _SheetGlass({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    const radius = BorderRadius.vertical(top: Radius.circular(ZtRadii.xl));
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surface.withValues(alpha: 0.88),
            borderRadius: radius,
            border: Border.all(color: c.divider),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Center(
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}
