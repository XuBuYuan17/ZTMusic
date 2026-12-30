import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import '../settings/settings_kit.dart';
import 'cover_preview.dart';

/// 播放诊断页，对应原仓库 `src/lib/components/PlaybackDiagnostics.svelte`。
/// 真实实现记录前端播放状态与 Rust 侧 B 站解析 / CDN 诊断；这里只读 `playerProvider`
/// 的当前曲目与播放态，其余字段是演示值，不发起解析请求、不导出报告。
class PlaybackDiagnosticsPage extends ConsumerStatefulWidget {
  const PlaybackDiagnosticsPage({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<PlaybackDiagnosticsPage> createState() =>
      _PlaybackDiagnosticsPageState();
}

class _PlaybackDiagnosticsPageState extends ConsumerState<PlaybackDiagnosticsPage> {
  static const List<_SourceSpec> _sources = [
    _SourceSpec('standard', '标准音质直链，解析最快但不保证高码率。', Icons.link, 612, 1380, 2040, 1, 18),
    _SourceSpec('higher', '较高音质直链，当前播放链的默认选择。', Icons.settings, 486, 1240, 1810, 0, 27),
    _SourceSpec('ex', '外链回退地址，依赖第三方中转，耗时更高。', Icons.tune, 1290, 2410, 3180, 2, 9),
    _SourceSpec('fallback', '前三级都失败后的兜底地址。', Icons.error_outline, 2130, 3620, 4470, 3, 6),
  ];

  static const List<_AttemptSpec> _attempts = [
    _AttemptSpec('09:41', '夜航', 'higher', '成功', true),
    _AttemptSpec('09:38', '风的形状', 'standard', '回退 1 次', true),
    _AttemptSpec('09:35', '晚潮', 'ex', '超时后回退', false),
  ];

  int _sourceIndex = 1;
  int _resolveMs = 486;
  int _readyMs = 1240;
  int _playingMs = 1810;
  int _failures = 0;
  int _fallbacks = 0;
  int _bufferSeconds = 27;
  String _refreshedAt = '';

  /// 选择来源只是把该来源的演示耗时写入本地状态，不触发任何解析请求。
  void _applySource(int index) {
    final _SourceSpec spec = _sources[index];
    setState(() {
      _sourceIndex = index;
      _resolveMs = spec.resolveMs;
      _readyMs = spec.readyMs;
      _playingMs = spec.playingMs;
      _failures = 0;
      _fallbacks = spec.fallbacks;
      _bufferSeconds = spec.bufferSeconds;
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
    final player = ref.watch(playerProvider);
    final ZtTrack track = player.track;
    final pad = widget.isMobile ? 16.0 : 8.0;
    final _SourceSpec source = _sources[_sourceIndex];

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10.0 : 8.0, pad, 28),
      children: [
        ZtPageTitle(
          title: '播放诊断',
          subtitle: player.playing
              ? '播放中 · ${track.title} · ${track.artist}'
              : '已暂停 · ${track.title} · ${track.artist}',
          showBrand: widget.isMobile,
          onBack: widget.onBack,
        ),
        const SizedBox(height: 6),
        Text(
          '手动开始，复现故障后停止并复制。这里只做界面演示：音源地址已脱敏，'
          '不包含账号、Cookie 或原始响应。',
          style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
        ),
        const SizedBox(height: 18),
        const SettingsSectionTitle('当前曲目'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            children: [
              Row(
                children: [
                  ZtPressable(
                    onTap: () => showCoverPreview(context, track: track),
                    pressedScale: 0.96,
                    semanticLabel: '预览 ${track.title} 的封面',
                    borderRadius: BorderRadius.circular(ZtRadii.sm),
                    child: CoverArt(
                      colors: track.coverColors,
                      label: track.coverLabel,
                      size: 46,
                      radius: ZtRadii.sm,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: c.text,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${track.artist} · ${track.duration}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: c.textTertiary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    player.playing ? Icons.pause_circle_filled : Icons.play_circle_outline,
                    size: 20,
                    color: player.playing ? c.accent : c.textSecondary,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _InfoRow(
                label: '队列位置',
                value: '第 ${player.index + 1} / ${player.queue.length} 首',
              ),
              Divider(height: 18, color: c.divider),
              _InfoRow(label: '音质', value: '320 kbps'),
              Divider(height: 18, color: c.divider),
              _InfoRow(label: '播放引擎', value: 'Rust 请求链'),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SettingsSectionTitle('点播耗时'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _StatTile(label: '音源解析', value: '$_resolveMs ms'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatTile(label: '可播放状态', value: '$_readyMs ms'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(label: '观察到播放', value: '$_playingMs ms'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatTile(
                      label: '失败 / 回退',
                      value: '$_failures / $_fallbacks',
                      warn: _fallbacks > 0,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '时间为点播后的观测耗时，包含平台通信延迟，不是实际音频首帧或 CDN 延迟。',
                style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SettingsSectionTitle('URL 来源'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _sources.length; i++)
                    _SourceChip(
                      spec: _sources[i],
                      selected: _sourceIndex == i,
                      onTap: () => _applySource(i),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                source.desc,
                style: TextStyle(fontSize: 12, color: c.textSecondary, height: 1.5),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: c.layer,
                  borderRadius: BorderRadius.circular(ZtRadii.sm),
                  border: Border.all(color: c.divider),
                ),
                child: Text(
                  'https://redacted.invalid/${track.id}/${source.name}?sig=***',
                  style: TextStyle(
                    fontSize: 12,
                    color: c.textSecondary,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SettingsSectionTitle('播放链状态'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            children: [
              _InfoRow(
                label: '已缓冲',
                value: '$_bufferSeconds 秒',
              ),
              Divider(height: 18, color: c.divider),
              _InfoRow(
                label: '输出设备',
                value: player.playing ? '默认扬声器' : '未占用',
              ),
              Divider(height: 18, color: c.divider),
              _InfoRow(
                label: '缓冲中断',
                value: _fallbacks > 0 ? '$_fallbacks 次' : '无',
              ),
              Divider(height: 18, color: c.divider),
              Row(
                children: [
                  Icon(Icons.error_outline, size: 18, color: c.textTertiary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '错误记录 0 条',
                          style: TextStyle(fontSize: 14, color: c.text),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '本次会话未记录到解码失败或音源回退异常。',
                          style: TextStyle(
                            fontSize: 12,
                            color: c.textTertiary,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SettingsSectionTitle('最近点播记录'),
        SettingsCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (var i = 0; i < _attempts.length; i++) ...[
                if (i > 0) Divider(height: 1, color: c.divider),
                _AttemptRow(spec: _attempts[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        SettingsPrimaryButton(
          label: _refreshedAt.isEmpty ? '刷新诊断快照' : '刷新（上次 $_refreshedAt）',
          icon: Icons.restart_alt,
          onPressed: () => setState(() => _refreshedAt = _stamp()),
        ),
        const SizedBox(height: 20),
        Text(
          '本页只做界面演示：不读取真实解析结果、不调用后端抓取接口，'
          '也不会生成可提交的诊断报告。',
          style: TextStyle(fontSize: 12, color: c.textTertiary, height: 1.5),
        ),
      ],
    );
  }
}

class _SourceSpec {
  const _SourceSpec(
    this.name,
    this.desc,
    this.icon,
    this.resolveMs,
    this.readyMs,
    this.playingMs,
    this.fallbacks,
    this.bufferSeconds,
  );

  final String name;
  final String desc;
  final IconData icon;
  final int resolveMs;
  final int readyMs;
  final int playingMs;
  final int fallbacks;
  final int bufferSeconds;
}

class _AttemptSpec {
  const _AttemptSpec(this.at, this.title, this.source, this.result, this.ok);

  final String at;
  final String title;
  final String source;
  final String result;
  final bool ok;
}

class _AttemptRow extends StatelessWidget {
  const _AttemptRow({required this.spec});

  final _AttemptSpec spec;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(
            spec.ok ? Icons.check_circle : Icons.error_outline,
            size: 16,
            color: spec.ok ? c.textTertiary : c.accent,
          ),
          const SizedBox(width: 10),
          Text(
            spec.at,
            style: TextStyle(fontSize: 12, color: c.textTertiary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              spec.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: c.text),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            spec.source,
            style: TextStyle(fontSize: 12, color: c.textTertiary),
          ),
          const SizedBox(width: 8),
          Text(
            spec.result,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: spec.ok ? c.textSecondary : c.accent,
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({
    required this.spec,
    required this.selected,
    required this.onTap,
  });

  final _SourceSpec spec;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return ZtPressable(
      onTap: onTap,
      pressedScale: 0.96,
      semanticLabel: spec.name,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.layer,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: selected ? c.accent : c.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              spec.icon,
              size: 14,
              color: selected ? c.accent : c.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              spec.name,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? c.accent : c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    this.warn = false,
  });

  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        border: Border.all(color: c.divider),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.textSecondary),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: warn ? c.accent : c.text,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(fontSize: 13, color: c.textSecondary)),
        ),
        const SizedBox(width: 10),
        Text(value, style: TextStyle(fontSize: 13, color: c.text)),
      ],
    );
  }
}
