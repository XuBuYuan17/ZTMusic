import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 底部弹出「更多」菜单，最高占屏幕高度的 85%。
/// 所有选项只维护本地选择态，不接真实播放功能。
Future<void> showPlayerMoreMenu(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      final maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.85;
      // heightFactor: 1 让面板高度贴合内容（面板外仍可点遮罩关闭），宽屏下限制最大宽度并居中。
      return Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
          child: const PlayerMoreMenu(),
        ),
      );
    },
  );
}

/// 更多菜单正文：音质 / 音效 / 播放速度 / 定时关闭 / 输出设备 / 添加到歌单 / 歌曲信息。
class PlayerMoreMenu extends ConsumerStatefulWidget {
  const PlayerMoreMenu({super.key});

  @override
  ConsumerState<PlayerMoreMenu> createState() => _PlayerMoreMenuState();
}

class _PlayerMoreMenuState extends ConsumerState<PlayerMoreMenu> {
  static const _qualities = ['标准', '较高', '极高', '无损'];
  static const _effects = ['关闭', '现场', '环绕'];
  static const _speeds = ['0.75x', '1.0x', '1.25x', '1.5x', '2.0x'];
  static const _timers = ['关', '15 分钟', '30 分钟', '60 分钟'];
  static const _outputs = ['本机扬声器', '有线耳机', '蓝牙音箱'];

  String _quality = '标准';
  String _effect = '关闭';
  String _speed = '1.0x';
  String _timer = '关';
  String _output = '本机扬声器';
  bool _addedToPlaylist = false;
  bool _showTrackInfo = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final state = ref.watch(playerProvider);
    final track = state.queue.isEmpty ? null : state.track;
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
                        '更多',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: c.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track == null
                            ? '当前没有正在播放的歌曲'
                            : '${track.title} · ${track.artist}',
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
                  semanticLabel: '关闭更多菜单',
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  hoverColor: c.hover,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.close_rounded, size: 20, color: c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: c.divider),
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _OptionGroup(
                    icon: Icons.high_quality_rounded,
                    title: '音质',
                    options: _qualities,
                    selected: _quality,
                    onSelected: (value) => setState(() => _quality = value),
                  ),
                  const SizedBox(height: 16),
                  _OptionGroup(
                    icon: Icons.graphic_eq_rounded,
                    title: '音效',
                    options: _effects,
                    selected: _effect,
                    onSelected: (value) => setState(() => _effect = value),
                  ),
                  const SizedBox(height: 16),
                  _OptionGroup(
                    icon: Icons.speed_rounded,
                    title: '播放速度',
                    options: _speeds,
                    selected: _speed,
                    onSelected: (value) => setState(() => _speed = value),
                  ),
                  const SizedBox(height: 16),
                  _OptionGroup(
                    icon: Icons.timer_outlined,
                    title: '定时关闭',
                    options: _timers,
                    selected: _timer,
                    onSelected: (value) => setState(() => _timer = value),
                  ),
                  const SizedBox(height: 16),
                  _OptionGroup(
                    icon: Icons.speaker_rounded,
                    title: '输出设备',
                    options: _outputs,
                    selected: _output,
                    onSelected: (value) => setState(() => _output = value),
                  ),
                  const SizedBox(height: 16),
                  Divider(height: 1, thickness: 1, color: c.divider),
                  const SizedBox(height: 6),
                  _ActionRow(
                    icon: _addedToPlaylist
                        ? Icons.check_circle_rounded
                        : Icons.playlist_add_rounded,
                    title: '添加到歌单',
                    trailing: _addedToPlaylist ? '已添加' : '我喜欢的音乐',
                    highlighted: _addedToPlaylist,
                    onTap: () =>
                        setState(() => _addedToPlaylist = !_addedToPlaylist),
                  ),
                  _ActionRow(
                    icon: Icons.info_outline_rounded,
                    title: '歌曲信息',
                    trailing: _showTrackInfo ? '收起' : '展开',
                    trailingIcon: _showTrackInfo
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    onTap: () =>
                        setState(() => _showTrackInfo = !_showTrackInfo),
                  ),
                  AnimatedSize(
                    duration: ZtMotion.effective(context, ZtMotion.medium),
                    curve: ZtMotion.standard,
                    alignment: Alignment.topCenter,
                    child: _showTrackInfo
                        ? _TrackInfoCard(track: track, colors: c)
                        : const SizedBox(width: double.infinity, height: 0),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionGroup extends StatelessWidget {
  const _OptionGroup({
    required this.icon,
    required this.title,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final IconData icon;
  final String title;
  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: c.textTertiary),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options)
              _OptionPill(
                label: option,
                selected: option == selected,
                onTap: () => onSelected(option),
              ),
          ],
        ),
      ],
    );
  }
}

class _OptionPill extends StatelessWidget {
  const _OptionPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(999),
      hoverColor: c.hover,
      child: AnimatedContainer(
        duration: duration,
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.layer,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? c.accent : c.divider),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? c.accent : c.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.trailing,
    required this.onTap,
    this.trailingIcon,
    this.highlighted = false,
  });

  final IconData icon;
  final String title;
  final String trailing;
  final VoidCallback onTap;
  final IconData? trailingIcon;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final tint = highlighted ? c.accent : c.textTertiary;
    return ZtPressable(
      onTap: onTap,
      semanticLabel: title,
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: highlighted ? c.accentSoft : c.layer,
                borderRadius: BorderRadius.circular(ZtRadii.sm),
              ),
              child: Icon(
                icon,
                size: 18,
                color: highlighted ? c.accent : c.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: c.text,
                ),
              ),
            ),
            Text(
              trailing,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: highlighted ? FontWeight.w600 : FontWeight.w400,
                color: highlighted ? c.accent : c.textSecondary,
              ),
            ),
            const SizedBox(width: 2),
            Icon(
              trailingIcon ??
                  (highlighted ? Icons.check_rounded : Icons.chevron_right_rounded),
              size: 18,
              color: tint,
            ),
          ],
        ),
      ),
    );
  }
}

class _TrackInfoCard extends StatelessWidget {
  const _TrackInfoCard({required this.track, required this.colors});

  final ZtTrack? track;
  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    final t = track;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: c.divider),
      ),
      child: t == null
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '暂无可显示的歌曲信息',
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
            )
          : Column(
              children: [
                _InfoLine(label: '歌名', value: t.title, colors: c),
                _InfoLine(label: '歌手', value: t.artist, colors: c),
                _InfoLine(label: '专辑', value: t.album, colors: c),
                _InfoLine(label: '时长', value: t.duration, colors: c),
              ],
            ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({
    required this.label,
    required this.value,
    required this.colors,
  });

  final String label;
  final String value;
  final ZtColors colors;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: c.textTertiary),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: c.text),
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
      child: Container(
        width: 36,
        height: 4,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}
