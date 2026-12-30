import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import '../settings/settings_kit.dart';

/// 界面性能诊断页，对应原仓库 `src/lib/components/FrameDiagnostics.svelte`。
/// 真实实现在前端只采集 rAF 回调间隔；这里改为本地 1 秒定时器的确定性演示数值，
/// 不接入 WidgetsBinding 帧回调，也不生成可复制的报告。
class FrameDiagnosticsPage extends ConsumerStatefulWidget {
  const FrameDiagnosticsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<FrameDiagnosticsPage> createState() =>
      _FrameDiagnosticsPageState();
}

class _FrameDiagnosticsPageState extends ConsumerState<FrameDiagnosticsPage> {
  static const int _maxLog = 12;
  static const int _droppedBudget = 60;

  static const List<int> _fpsWave = [58, 60, 59, 57, 60, 58, 56, 60, 59, 58];
  static const List<int> _longestWave = [42, 38, 55, 47, 36, 61, 44, 33, 49, 41];
  static const List<int> _gpuWave = [22, 26, 24, 31, 27, 19, 28, 23, 35, 25];
  static const List<int> _dropWave = [0, 1, 0, 3, 1, 0, 5, 1, 2, 0];

  Timer? _timer;
  bool _sampling = false;
  int _tick = 0;

  int _fps = 58;
  double _avgFrameMs = 17.2;
  int _droppedFrames = 3;
  double _longestFrameMs = 42;
  int _gpuPercent = 22;
  int _memoryMb = 191;

  final List<_FrameSample> _log = <_FrameSample>[];

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggleSampling() {
    _timer?.cancel();
    _timer = null;
    if (!_sampling) {
      _timer = Timer.periodic(const Duration(seconds: 1), _onTick);
    }
    setState(() => _sampling = !_sampling);
  }

  void _onTick(Timer timer) {
    final int i = _tick % _fpsWave.length;
    setState(() {
      _fps = _fpsWave[i];
      _avgFrameMs = 1000 / _fps;
      _longestFrameMs = _longestWave[i].toDouble();
      _gpuPercent = _gpuWave[i];
      _memoryMb = 186 + _gpuWave[i] ~/ 4;
      _droppedFrames += _dropWave[i];
      _log.insert(
        0,
        _FrameSample(
          at: _stamp(),
          fps: _fps,
          frameMs: _avgFrameMs,
          dropped: _dropWave[i],
        ),
      );
      if (_log.length > _maxLog) _log.removeRange(_maxLog, _log.length);
      _tick += 1;
    });
  }

  String _stamp() {
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final track = ref.read(playerProvider).track;
    final pad = widget.isMobile ? 16.0 : 8.0;
    final double droppedRatio =
        (_droppedFrames / _droppedBudget).clamp(0.0, 1.0).toDouble();

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10.0 : 8.0, pad, 28),
      children: [
        ZtPageTitle(
          title: '界面性能',
          showBrand: widget.isMobile,
          onBack: widget.onBack,
          trailing: _IconToggle(
            icon: Icons.speed_rounded,
            label: _sampling ? '采样中' : '已停止',
            active: _sampling,
            onTap: _toggleSampling,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '仅采集前台的帧回调间隔，不代表屏幕实际渲染帧率或 GPU 耗时。'
          '本实验壳内数值为本地演示，每 1 秒更新一次。',
          style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
        ),
        const SizedBox(height: 18),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MetricRow(
                a: _MetricTile(
                  icon: Icons.speed_rounded,
                  label: '当前回调频率',
                  value: '$_fps',
                  unit: 'Hz',
                  sub: _sampling ? '最近一次采样' : '采样已停止',
                ),
                b: _MetricTile(
                  icon: Icons.timer_outlined,
                  label: '平均帧耗时',
                  value: _avgFrameMs.toStringAsFixed(1),
                  unit: 'ms',
                  sub: _sampling ? '按 1 秒窗口统计' : '保持上一次结果',
                ),
              ),
              const SizedBox(height: 8),
              _MetricRow(
                a: _MetricTile(
                  icon: Icons.error_outline,
                  label: '掉帧数',
                  value: '$_droppedFrames',
                  unit: '帧',
                  sub: '超过 16.7 ms 的回调间隔',
                  warn: _droppedFrames > 0,
                ),
                b: _MetricTile(
                  icon: Icons.swap_vert_rounded,
                  label: '最长帧',
                  value: _longestFrameMs.toStringAsFixed(0),
                  unit: 'ms',
                  sub: '本次会话的最大间隔',
                ),
              ),
              const SizedBox(height: 8),
              _MetricRow(
                a: _MetricTile(
                  icon: Icons.desktop_windows,
                  label: 'GPU 占用',
                  value: '$_gpuPercent',
                  unit: '%',
                  sub: '演示占位，未接入平台指标',
                ),
                b: _MetricTile(
                  icon: Icons.dns_outlined,
                  label: '内存占用',
                  value: '$_memoryMb',
                  unit: 'MB',
                  sub: '演示占位，未接入平台指标',
                ),
              ),
              const SizedBox(height: 16),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '播放页动画帧',
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                    TextSpan(
                      text: '  $_droppedFrames / $_droppedBudget',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: c.text,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: droppedRatio,
                  minHeight: 5,
                  backgroundColor: c.layer,
                  color: c.accent,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '固定阈值只用于发现明显卡顿，不是掉帧数量；'
                '高刷新率设备需结合中位间隔一起判断。',
                style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
              ),
              const SizedBox(height: 14),
              SettingsPrimaryButton(
                label: _sampling ? '停止采样' : '开始采样',
                icon: _sampling ? Icons.pause : Icons.play_arrow,
                onPressed: _toggleSampling,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SettingsSectionTitle('最近采样（保留 $_maxLog 条）'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: _log.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Row(
                    children: [
                      Icon(Icons.history, size: 18, color: c.textTertiary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _sampling ? '等待第一个采样周期' : '尚无采样记录，点「开始采样」生成演示数据。',
                          style: TextStyle(fontSize: 13, color: c.textSecondary, height: 1.45),
                        ),
                      ),
                    ],
                  ),
                )
              : Column(
                  children: _logRows(c),
                ),
        ),
        const SizedBox(height: 20),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '当前播放上下文',
                style: TextStyle(fontSize: 14, color: c.text),
              ),
              const SizedBox(height: 6),
              Text(
                '${track.title} · ${track.artist}',
                style: TextStyle(fontSize: 13, color: c.textSecondary),
              ),
              const SizedBox(height: 4),
              Text(
                '切换曲目会重置动画驱动的演示帧计数，与真实采样一致。',
                style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Align(
          alignment: Alignment.centerLeft,
          child: _OutlineAction(
            label: '清除采样记录',
            onTap: _log.isEmpty
                ? null
                : () => setState(() {
                      _log.clear();
                      _tick = 0;
                      _droppedFrames = 0;
                    }),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          '本页只做界面演示：不采集真实帧回调、不读取 GPU 与内存指标，'
          '也不会导出可提交的诊断报告。',
          style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
        ),
      ],
    );
  }

  List<Widget> _logRows(ZtColors c) {
    final List<Widget> rows = <Widget>[];
    for (var i = 0; i < _log.length; i++) {
      if (i > 0) rows.add(Divider(height: 1, color: c.divider));
      rows.add(_LogTile(sample: _log[i]));
    }
    return rows;
  }
}

class _FrameSample {
  const _FrameSample({
    required this.at,
    required this.fps,
    required this.frameMs,
    required this.dropped,
  });

  final String at;
  final int fps;
  final double frameMs;
  final int dropped;
}

class _LogTile extends StatelessWidget {
  const _LogTile({required this.sample});

  final _FrameSample sample;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool slow = sample.frameMs > 20;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Text(
            sample.at,
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 0.2,
              color: c.textTertiary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${sample.fps} Hz · ${sample.frameMs.toStringAsFixed(1)} ms',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: c.text,
              ),
            ),
          ),
          Text(
            sample.dropped == 0 ? '无慢帧' : '慢帧 ${sample.dropped}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: slow ? c.accent : c.textTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({required this.a, required this.b});

  final _MetricTile a;
  final _MetricTile b;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: a),
          const SizedBox(width: 8),
          Expanded(child: b),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
    required this.sub,
    this.warn = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final String unit;
  final String sub;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final Color valueColor = warn ? c.accent : c.text;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(color: c.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: warn ? c.accent : c.textTertiary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: c.textSecondary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: valueColor,
                    height: 1.1,
                  ),
                ),
                TextSpan(
                  text: ' $unit',
                  style: TextStyle(fontSize: 11.5, color: c.textTertiary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 3),
          Text(
            sub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: c.textTertiary, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _IconToggle extends StatelessWidget {
  const _IconToggle({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      pressedScale: 0.96,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active ? c.accentSoft : c.layer,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? c.accent : c.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: active ? c.accent : c.textSecondary),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: active ? c.accent : c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OutlineAction extends StatelessWidget {
  const _OutlineAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool enabled = onTap != null;
    return ZtPressable(
      onTap: onTap,
      pressedScale: 0.97,
      semanticLabel: label,
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(ZtRadii.sm),
          border: Border.all(color: enabled ? c.divider : c.divider.withValues(alpha: 0.5)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: enabled ? c.textSecondary : c.textTertiary.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
  }
}
