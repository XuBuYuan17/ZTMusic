import 'package:flutter/material.dart';

import '../../data/mock_data.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 资料库顶部账号资料卡，对照原版 `src/lib/components/LibraryAccountCard.svelte`。
///
/// 原版把「网易云 / B站」两套资料卡叠在同一张卡里，底部一条整宽分段 pill 切换
/// （`.account-card__pill` + `.account-card__status-dot` + `.account-card__plat-btn`）。
class LibraryAccountCard extends StatelessWidget {
  const LibraryAccountCard({
    super.key,
    required this.slide,
    required this.onSlide,
  });

  /// 0 = 网易云，1 = B站。状态由资料库页持有，和歌单柜分组筛选联动。
  final int slide;
  final ValueChanged<int> onSlide;

  static const Color biliTint = Color(0xFFFB7299);

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final onBili = slide == 1;
    final accent = onBili ? biliTint : c.accent;

    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        border: Border.all(color: c.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // 原版 .account-card__aura：两团缓慢漂移的色雾，这里取静态相位。
          Positioned(top: -92, left: -60, child: _Aura(color: accent.withValues(alpha: 0.20))),
          Positioned(right: 40, bottom: -98, child: _Aura(color: accent.withValues(alpha: 0.13))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _Avatar(onBili: onBili, accent: accent),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  onBili ? '尚未连接 B 站' : ztProfileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    color: c.text,
                                  ),
                                ),
                              ),
                              if (!onBili) ...[
                                const SizedBox(width: 6),
                                _Badge(text: ztProfileLevel, tone: accent, solid: true),
                              ] else ...[
                                const SizedBox(width: 6),
                                _Badge(text: 'B站', tone: accent),
                              ],
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            onBili
                                ? '连接后可查看 B 站资料、粉丝数据与收藏夹'
                                : ztProfileTagline,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: c.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                _StatRow(onBili: onBili),
                const SizedBox(height: 14),
                _SourcePill(slide: slide, onSlide: onSlide),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Aura extends StatelessWidget {
  const _Aura({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 300,
        height: 220,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: color, blurRadius: 52)],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.onBili, required this.accent});

  final bool onBili;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      width: 72,
      height: 72,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        border: Border.all(color: c.divider),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: onBili
              ? const [Color(0xFFFF8FB4), Color(0xFFC2356C)]
              : [accent, accent.withValues(alpha: 0.65)],
        ),
      ),
      child: Text(
        onBili ? 'B' : ztProfileName.substring(0, 1),
        style: const TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.tone, this.solid = false});

  final String text;
  final Color tone;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: solid ? tone.withValues(alpha: 0.16) : c.divider,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: solid ? tone.withValues(alpha: 0.36) : c.divider),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: solid ? FontWeight.w700 : FontWeight.w500,
          color: solid ? tone : c.textSecondary,
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.onBili});

  final bool onBili;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final stats = onBili
        ? const <_StatCell>[
            _StatCell('—', '关注'),
            _StatCell('—', '粉丝'),
            _StatCell('—', '收藏夹'),
          ]
        : [
            for (final s in ztProfileStats) _StatCell(s.value, s.label),
          ];

    return Column(
      children: [
        Container(height: 1, color: c.divider),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                if (i > 0) Container(width: 1, height: 34, color: c.divider),
                Expanded(child: stats[i]),
              ],
            ],
          ),
        ),
        Container(height: 1, color: c.divider),
      ],
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell(this.value, this.label);

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Column(
      children: [
        Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: c.text)),
        const SizedBox(height: 3),
        Text(label, style: TextStyle(fontSize: 12, color: c.textSecondary)),
      ],
    );
  }
}

class _SourcePill extends StatelessWidget {
  const _SourcePill({required this.slide, required this.onSlide});

  final int slide;
  final ValueChanged<int> onSlide;

  static const List<String> _labels = ['网易云', 'B站'];

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final reduced = ZtMotion.reduced(context);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: c.hover,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.divider),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final half = constraints.maxWidth / 2;
          return Stack(
            alignment: Alignment.center,
            children: [
              AnimatedPositioned(
                duration: reduced ? Duration.zero : ZtMotion.medium,
                curve: ZtMotion.standard,
                left: slide == 0 ? 0 : half,
                top: 0,
                bottom: 0,
                width: half,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.elevated,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 6,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < 2; i++)
                    Expanded(
                      child: ZtPressable(
                        key: ValueKey('library-source-$i'),
                        borderRadius: BorderRadius.circular(999),
                        pressedScale: 0.97,
                        semanticLabel: _labels[i],
                        onTap: () => onSlide(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i == 0 ? c.accent : LibraryAccountCard.biliTint,
                                  boxShadow: [
                                    BoxShadow(
                                      color: (i == 0 ? c.accent : LibraryAccountCard.biliTint)
                                          .withValues(alpha: 0.55),
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  _labels[i],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: slide == i ? FontWeight.w700 : FontWeight.w500,
                                    color: slide == i
                                        ? (i == 0 ? c.accent : c.text)
                                        : c.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
