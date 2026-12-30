import 'package:flutter/material.dart';

import '../widgets/aurora_background.dart';
import '../widgets/glass_panel.dart';
import '../widgets/lyric_view.dart';

const _demoDuration = Duration(seconds: 240);

const _demoLines = [
  '风从海面吹过来',
  '带着夏天的温度',
  '路口的灯还亮着',
  '照见慢下来的人',
  '把耳机音量调大一点',
  '让城市退到身后去',
  '歌词滚过一行又一行',
  '像潮水漫过脚背',
  '如果明天醒来',
  '记得带上今晚的月亮',
  '晚安，未眠的人',
  '晚安，这首还没唱完的歌',
];

/// 播放页原型：极光背景 + 毛玻璃控制栏 + 滚动歌词。
/// 目前没有真实音频，进度由 AnimationController 模拟（4 分钟循环）。
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  bool _playing = true;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(vsync: this, duration: _demoDuration);
    _clock.addStatusListener((status) {
      if (status == AnimationStatus.completed && _playing) {
        _clock.forward(from: 0);
      }
    });
    _clock.forward();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _togglePlay() {
    setState(() {
      _playing = !_playing;
      if (_playing) {
        if (_clock.isCompleted) {
          _clock.forward(from: 0);
        } else {
          _clock.forward();
        }
      } else {
        _clock.stop();
      }
    });
  }

  void _seek(double seconds) {
    _clock.value = (seconds / _demoDuration.inSeconds).clamp(0.0, 1.0).toDouble();
    if (_playing) _clock.forward();
  }

  String _fmt(double seconds) {
    final total = seconds.round();
    final m = total ~/ 60;
    final s = total % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const AuroraBackground(),
        SafeArea(
          child: AnimatedBuilder(
            animation: _clock,
            builder: (context, _) {
              final position = _clock.value * _demoDuration.inSeconds;
              final lyricIndex =
                  (_clock.value * _demoLines.length).floor().clamp(0, _demoLines.length - 1).toInt();
              return Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(24, 12, 16, 0),
                    child: Row(
                      children: [
                        Text('正在播放',
                            style: TextStyle(fontSize: 13, color: Colors.white60)),
                        Spacer(),
                        Icon(Icons.more_horiz, color: Colors.white60),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 168,
                    height: 168,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF8E7CFF), Color(0xFF2E3A8C)],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 24,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.music_note, size: 64, color: Colors.white70),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '夜航（原型曲目）',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  const Text('哲听实验壳',
                      style: TextStyle(fontSize: 14, color: Colors.white60)),
                  const SizedBox(height: 4),
                  Expanded(
                    child: LyricView(
                      lines: _demoLines,
                      currentIndex: lyricIndex,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      children: [
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape:
                                const RoundSliderThumbShape(enabledThumbRadius: 6),
                            overlayShape:
                                const RoundSliderOverlayShape(overlayRadius: 14),
                          ),
                          child: Slider(
                            value: position,
                            max: _demoDuration.inSeconds.toDouble(),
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
                                  style: const TextStyle(
                                      fontSize: 12, color: Colors.white54)),
                              const Spacer(),
                              const Text('-0:00',
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.white54)),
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
                          const Icon(Icons.skip_previous_rounded,
                              color: Colors.white, size: 34),
                          IconButton(
                            onPressed: _togglePlay,
                            iconSize: 52,
                            color: Colors.white,
                            icon: Icon(_playing
                                ? Icons.pause_circle_filled
                                : Icons.play_circle_filled),
                          ),
                          const Icon(Icons.skip_next_rounded,
                              color: Colors.white, size: 34),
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
    );
  }
}
