import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/lyric_providers.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/lyric_view.dart' show ztDemoLyricLines;
import '../../widgets/pressable.dart';

class _LyricCandidate {
  const _LyricCandidate({
    required this.id,
    required this.title,
    required this.artist,
    required this.duration,
    required this.tag,
    required this.label,
    required this.colors,
  });

  final String id;
  final String title;
  final String artist;
  final String duration;
  final String tag;
  final String label;
  final List<Color> colors;
}

const List<_LyricCandidate> _lyricCandidates = [
  _LyricCandidate(
    id: 'official',
    title: '夜航',
    artist: '林间信',
    duration: '4:00',
    tag: '官方歌词',
    label: '夜',
    colors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
  ),
  _LyricCandidate(
    id: 'word-by-word',
    title: '夜航（逐字版）',
    artist: '林间信',
    duration: '4:00',
    tag: '逐字滚动',
    label: '逐',
    colors: [Color(0xFF3AA6A0), Color(0xFF143D4A)],
  ),
  _LyricCandidate(
    id: 'live',
    title: '夜航（现场版）',
    artist: '林间信',
    duration: '4:12',
    tag: '现场',
    label: '现',
    colors: [Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  ),
  _LyricCandidate(
    id: 'acoustic',
    title: '夜航（不插电版）',
    artist: '林间信',
    duration: '3:58',
    tag: '不插电',
    label: '不',
    colors: [Color(0xFFD98A3D), Color(0xFF3F2A14)],
  ),
  _LyricCandidate(
    id: 'cover',
    title: '夜航（翻唱对照）',
    artist: '岑野',
    duration: '3:56',
    tag: '双语对照',
    label: '翻',
    colors: [Color(0xFF6E8FBF), Color(0xFF1F2C44)],
  ),
];

/// 歌词匹配 / 搜索面板：搜索框 + 候选歌词版本列表，点击「匹配」在本地显示「已应用」。
/// 自带 20px 水平内边距；放在有界高度的容器（bottom sheet）里会自动改为内部滚动。
class LyricMatchPanel extends ConsumerStatefulWidget {
  const LyricMatchPanel({super.key});

  @override
  ConsumerState<LyricMatchPanel> createState() => _LyricMatchPanelState();
}

class _LyricMatchPanelState extends ConsumerState<LyricMatchPanel> {
  final TextEditingController _query = TextEditingController();
  String? _appliedId;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  List<_LyricCandidate> get _filtered {
    final keyword = _query.text.trim().toLowerCase();
    if (keyword.isEmpty) return _lyricCandidates;
    return _lyricCandidates
        .where((candidate) =>
            candidate.title.toLowerCase().contains(keyword) ||
            candidate.artist.toLowerCase().contains(keyword) ||
            candidate.tag.toLowerCase().contains(keyword))
        .toList();
  }

  void _clearQuery() {
    _query.clear();
    setState(() {});
  }

  /// 应用候选版本：写入共享歌词状态（`manual = true`），播放页来源行随即出现
  /// 「· 手动匹配」。对照原版 `useLyrics.adopt()`。
  ///
  /// TODO(PC 歌词页): 候选版本的真实歌词行由父线程的歌词源提供；这里先用演示行占位。
  void _apply(_LyricCandidate candidate, String? trackId) {
    setState(() => _appliedId = candidate.id);
    ref.read(lyricProvider.notifier).applyManual(
          trackId: trackId,
          lines: ztDemoLyricLines,
          source: LyricSource.demo,
        );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final state = ref.watch(playerProvider);
    final track = state.queue.isEmpty ? null : state.track;
    final results = _filtered;

    final Widget body = Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(ZtRadii.sm),
                ),
                child: Icon(Icons.subtitles_rounded, size: 18, color: c.accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '歌词匹配',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: c.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track == null
                          ? '搜索并选择与歌曲对齐的歌词版本'
                          : '当前：${track.title} · ${track.artist}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _query,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            style: TextStyle(fontSize: 14, color: c.text),
            cursorColor: c.accent,
            decoration: InputDecoration(
              isDense: true,
              hintText: '搜索歌名、歌手或歌词版本',
              hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
              prefixIcon:
                  Icon(Icons.search_rounded, size: 20, color: c.textTertiary),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : ZtPressable(
                      onTap: _clearQuery,
                      semanticLabel: '清空搜索',
                      borderRadius: BorderRadius.circular(999),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.cancel_rounded,
                          size: 18,
                          color: c.textTertiary,
                        ),
                      ),
                    ),
              filled: true,
              fillColor: c.layer,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(ZtRadii.md),
                borderSide: BorderSide(color: c.divider),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(ZtRadii.md),
                borderSide: BorderSide(color: c.accent, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (results.isEmpty)
            _EmptyResult(
              colors: c,
              query: _query.text.trim(),
              onClear: _clearQuery,
            )
          else ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                '找到 ${results.length} 个歌词版本',
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
            ),
            const SizedBox(height: 6),
            for (final candidate in results) ...[
              _CandidateTile(
                candidate: candidate,
                applied: _appliedId == candidate.id,
                onApply: () => _apply(candidate, track?.id),
              ),
              const SizedBox(height: 8),
            ],
          ],
        ],
      ),
    );

    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!constraints.hasBoundedHeight) return body;
          // 放进固定高度的容器（如 bottom sheet）时内部滚动，并为键盘和底部安全区留白。
          final bottomSpace = MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom;
          return SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.only(bottom: bottomSpace),
            child: body,
          );
        },
      ),
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.applied,
    required this.onApply,
  });

  final _LyricCandidate candidate;
  final bool applied;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    return AnimatedContainer(
      duration: duration,
      curve: ZtMotion.standard,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: applied ? c.accentSoft : c.layer,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        border: Border.all(
          color: applied ? c.accent.withValues(alpha: 0.6) : c.divider,
        ),
      ),
      child: Row(
        children: [
          CoverArt(
            colors: candidate.colors,
            label: candidate.label,
            size: 42,
            radius: ZtRadii.sm,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  candidate.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: applied ? c.accent : c.text,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        '${candidate.artist} · ${candidate.duration}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: c.textSecondary),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.hover,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        candidate.tag,
                        style: TextStyle(fontSize: 10, color: c.textSecondary),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _ApplyButton(applied: applied, onTap: onApply),
        ],
      ),
    );
  }
}

class _ApplyButton extends StatelessWidget {
  const _ApplyButton({required this.applied, required this.onTap});

  final bool applied;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    return ZtPressable(
      onTap: onTap,
      semanticLabel: applied ? '已应用歌词' : '匹配歌词',
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: duration,
        curve: ZtMotion.standard,
        constraints: const BoxConstraints(minWidth: 76, minHeight: 34),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: applied ? c.accent : c.elevated,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: applied ? c.accent : c.divider),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (applied) ...[
              const Icon(Icons.check_rounded, size: 14, color: Colors.white),
              const SizedBox(width: 4),
            ],
            Text(
              applied ? '已应用' : '匹配',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: applied ? Colors.white : c.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyResult extends StatelessWidget {
  const _EmptyResult({
    required this.colors,
    required this.query,
    required this.onClear,
  });

  final ZtColors colors;
  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(Icons.search_off_rounded, size: 28, color: c.textTertiary),
          const SizedBox(height: 10),
          Text(
            '没有找到与「$query」匹配的歌词版本',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: c.textSecondary),
          ),
          const SizedBox(height: 12),
          ZtPressable(
            onTap: onClear,
            semanticLabel: '清空搜索查看全部版本',
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '查看全部版本',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: c.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
