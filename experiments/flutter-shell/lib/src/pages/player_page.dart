import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/player/lyric_match_panel.dart';
import '../features/player/player_more_menu.dart';
import '../features/player/player_secondary_sheet.dart';
import '../features/song_menu/song_context_menu.dart';
import '../state/providers.dart';
import '../theme/app_theme.dart';
import '../theme/motion.dart';
import '../widgets/aurora_background.dart';
import '../widgets/glass_panel.dart';
import '../widgets/lyric_view.dart';
import '../widgets/pressable.dart';

void openPlayerPage(BuildContext context) {
  final reduced = ZtMotion.reduced(context);
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 320),
      reverseTransitionDuration: reduced ? Duration.zero : const Duration(milliseconds: 240),
      pageBuilder: (context, animation, secondaryAnimation) => const PlayerPage(),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(parent: animation, curve: ZtMotion.emphasized);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.98, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

/// 全屏播放页：极光背景 + 毛玻璃控制栏 + 滚动歌词。
/// 没有真实音频，进度由 AnimationController 模拟（4 分钟循环）。
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key});

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(seconds: 240);

  late final AnimationController _clock;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(vsync: this, duration: _duration);
    _clock.addStatusListener((status) {
      if (status == AnimationStatus.completed &&
          ref.read(playerProvider).playing) {
        _clock.forward(from: 0);
      }
    });
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _togglePlay() {
    final controller = ref.read(playerProvider.notifier);
    final wasPlaying = ref.read(playerProvider).playing;
    controller.togglePlay();
    if (wasPlaying) {
      _clock.stop();
    } else {
      if (_clock.isCompleted) {
        _clock.forward(from: 0);
      } else {
        _clock.forward();
      }
    }
  }

  void _seek(double seconds) {
    _clock.value = (seconds / _duration.inSeconds).clamp(0.0, 1.0).toDouble();
    if (ref.read(playerProvider).playing) _clock.forward();
  }

  void _openLyricMatch(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
        height: MediaQuery.sizeOf(sheetContext).height * 0.75,
        clipBehavior: Clip.antiAlias,
        decoration: const BoxDecoration(
          color: Color(0xFF141826),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        // 播放页始终是极光深色底，歌词匹配面板固定用深色主题保证对比度。
        child: SafeArea(
          top: false,
          child: Theme(
            data: buildZtTheme(Brightness.dark),
            child: const LyricMatchPanel(),
          ),
        ),
      ),
    );
  }

  String _fmt(double seconds) {
    final total = seconds.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(playerProvider);
    final track = state.track;

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AuroraBackground(),
          SafeArea(
            child: AnimatedBuilder(
              animation: _clock,
              builder: (context, _) {
                final position = _clock.value * _duration.inSeconds;
                final lyricIndex = (_clock.value * ztLyricsDemo.length)
                    .floor()
                    .clamp(0, ztLyricsDemo.length - 1)
                    .toInt();
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
                      child: Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.expand_more, color: Colors.white70),
                          ),
                          const Spacer(),
                          const Text('正在播放',
                              style: TextStyle(fontSize: 13, color: Colors.white60)),
                          const Spacer(),
                          ZtPressable(
                            semanticLabel: '歌词与音效设置',
                            pressedScale: 0.88,
                            onTap: () => showPlayerSecondarySheet(context),
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(Icons.tune, color: Colors.white60),
                            ),
                          ),
                          ZtPressable(
                            semanticLabel: '歌词匹配',
                            pressedScale: 0.88,
                            onTap: () => _openLyricMatch(context),
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(Icons.subtitles_outlined, color: Colors.white60),
                            ),
                          ),
                          ZtPressable(
                            semanticLabel: '更多',
                            pressedScale: 0.88,
                            onTap: () => showPlayerMoreMenu(context),
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(Icons.more_horiz, color: Colors.white60),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: 168,
                      height: 168,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: track.coverColors,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.35),
                            blurRadius: 24,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Text(
                        track.coverLabel,
                        style: const TextStyle(
                          fontSize: 64,
                          fontWeight: FontWeight.w800,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      track.title,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                    const SizedBox(height: 4),
                    Text(track.artist,
                        style: const TextStyle(fontSize: 14, color: Colors.white60)),
                    const SizedBox(height: 10),
                    // 播放页始终是极光深色底，操作条固定用深色主题保证对比度。
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: Theme(
                        data: buildZtTheme(Brightness.dark),
                        child: SongContextStrip(track: track),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: LyricView(lines: ztLyricsDemo, currentIndex: lyricIndex),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Column(
                        children: [
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                            ),
                            child: Slider(
                              value: position,
                              max: _duration.inSeconds.toDouble(),
                              activeColor: Colors.white,
                              inactiveColor: Colors.white24,
                              onChanged: _seek,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Row(
                              children: [
                                Text(_fmt(position),
                                    style: const TextStyle(fontSize: 12, color: Colors.white54)),
                                const Spacer(),
                                Text('-${_fmt(_duration.inSeconds - position)}',
                                    style: const TextStyle(fontSize: 12, color: Colors.white54)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: GlassPanel(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Icon(Icons.shuffle, color: Colors.white54),
                            ZtPressable(
                              onTap: () => ref.read(playerProvider.notifier).previous(),
                              semanticLabel: '上一首',
                              pressedScale: 0.9,
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(Icons.skip_previous_rounded, color: Colors.white, size: 34),
                              ),
                            ),
                            IconButton(
                              onPressed: _togglePlay,
                              iconSize: 52,
                              color: Colors.white,
                              icon: Icon(state.playing
                                  ? Icons.pause_circle_filled
                                  : Icons.play_circle_filled),
                            ),
                            ZtPressable(
                              onTap: () => ref.read(playerProvider.notifier).next(),
                              semanticLabel: '下一首',
                              pressedScale: 0.9,
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(Icons.skip_next_rounded, color: Colors.white, size: 34),
                              ),
                            ),
                            const Icon(Icons.repeat, color: Colors.white54),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
