import 'dart:ui' show FontFeature, ImageFilter, TileMode;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/player/player_extras.dart';
import '../features/player/queue_panel.dart';
import '../models/models.dart';
import '../pages/player_page.dart';
import '../state/like_providers.dart';
import '../state/providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/cover_art.dart';
import '../widgets/pressable.dart';

/// PC 外壳底部悬浮播放条。
///
/// 对照原版 `src/lib/components/PlayerBar.svelte`（把 `desktop` 透传给
/// `MobileMiniPlayer.svelte` 渲染）与 `src/styles/player-bar.css` 的
/// `.player-bar.desktop-mini-player` 规则：
/// 高 60px、`border-radius: var(--radius-lg)`=16、1px `--dock-glass-border` 描边、
/// `--dock-glass-bg` 半透明底 + `blur(24px)` 毛玻璃、`--dock-glass-shadow` 投影；
/// 顶边 `.mini-player-seek` 是 2.5px 进度线（当前进度为 `--accent`）。
/// 内容顺序与原版一致：封面+曲名/歌手 → 时间 → 上一首 → 播放 → 下一首 → 喜欢 → 音量 → 队列，
/// 原版 PC 播放条上没有随机/循环按钮。
///
/// 定位（`.player-bar-wrap`）由 `app_shell.dart` 负责：
/// `bottom: 24px`、`left: 12px + 侧栏 + 10px`、`right: 12px`、`max-width: 760px` 居中。
class PlayerBar extends ConsumerStatefulWidget {
  const PlayerBar({super.key});

  /// `.player-bar-wrap .player-bar { max-width: 760px }`
  static const double maxWidth = 760;

  /// `.player-bar.desktop-mini-player { height: 60px }`
  static const double height = 60;

  @override
  ConsumerState<PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends ConsumerState<PlayerBar> {
  /// `--desktop-mini-control-size`
  static const double _control = 40;

  /// `.mini-player-artwork` 44x44 / `--radius-sm`
  static const double _artwork = 44;

  /// `.desktop-mini-volume.open { flex-basis: 164px }`
  static const double _volumeOpenWidth = 164;

  bool _volumeOpen = false;

  /// 红心状态与全屏播放页、歌曲菜单共用 [likeProvider]：核可用时走 `/like`
  /// （失败由 [LikeController] 回滚并提示），核不可用时只在本地切换、不提示。
  Future<void> _toggleLike(ZtTrack track) async {
    final result = await ref.read(likeProvider.notifier).toggle(track);
    if (!mounted || result.ok || result.error == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(result.error!),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  /// `clock(seconds)`：分:秒，不显示负剩余。
  static String _clock(int ms) {
    final total = ms > 0 ? ms ~/ 1000 : 0;
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  /// 原生时长未上报时退回曲目元数据的 `m:ss` 字符串。
  static int _parseDuration(String text) {
    final parts = text.split(':');
    if (parts.length == 2) {
      final m = int.tryParse(parts[0].trim()) ?? 0;
      final s = int.tryParse(parts[1].trim()) ?? 0;
      return (m * 60 + s) * 1000;
    }
    final s = int.tryParse(text.trim());
    return s == null ? 0 : s * 1000;
  }

  void _seekTo(double dx, double width, int totalMs) {
    if (width <= 0 || totalMs <= 0) return;
    final ratio = (dx / width).clamp(0.0, 1.0).toDouble();
    ref.read(playerProvider.notifier).seek((ratio * totalMs).round());
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final state = ref.watch(playerProvider);
    final track = state.track;
    final player = ref.read(playerProvider.notifier);

    final totalMs = state.durationMs > 0
        ? state.durationMs
        : _parseDuration(track.duration);
    final progress = totalMs > 0
        ? (state.positionMs / totalMs).clamp(0.0, 1.0).toDouble()
        : 0.0;
    // 覆盖表优先，没记过就回退曲目自带的 liked。
    final liked = ref.watch(likeProvider)[track.id] ?? track.liked;

    // `--dock-glass-*`：tokens.dart 没有玻璃材质位，按 app.css 原值成对定义。
    final glassFill = dark
        ? const Color(0xFA1E1E22) // rgba(30,30,34,.98)
        : const Color(0xFAF5F5F7); // rgba(245,245,247,.98)
    final glassBorder = dark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.62);
    final glassShadow = dark
        ? Colors.black.withValues(alpha: 0.34)
        : const Color(0x240F172A); // rgba(15,23,42,.14)

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: glassShadow,
            blurRadius: 30,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        child: BackdropFilter(
          // CSS blur(24px) 的模糊半径约等于 Flutter 的 2 倍 sigma。
          filter: ImageFilter.blur(
            sigmaX: 12,
            sigmaY: 12,
            tileMode: TileMode.decal,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: glassFill,
              borderRadius: BorderRadius.circular(ZtRadii.lg),
              border: Border.all(color: glassBorder),
            ),
            child: SizedBox(
              width: double.infinity,
              height: PlayerBar.height,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  // 原版在窗口 ≤899px 时隐藏 `.desktop-mini-extra`，
                  // 这里按播放条实际可用宽度分级退让，避免窄窗口溢出。
                  final showTime = width >= 640;
                  final showSkip = width >= 520;
                  final showLike = width >= 560;
                  final showVolume = width >= 640;

                  return Stack(
                    // 非定位子项按居中对齐，让 48px 高的控制行在 60px 条内垂直居中。
                    alignment: Alignment.center,
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 10, 0),
                        child: Row(
                          children: <Widget>[
                            // `.mini-player-open`：flex 1，点击进全屏播放页
                            Expanded(
                              child: ZtPressable(
                                semanticLabel: '打开播放页：${track.title}',
                                pressedScale: 0.99,
                                onTap: () => openPlayerPage(context),
                                child: SizedBox(
                                  height: 48,
                                  child: Row(
                                    children: <Widget>[
                                      CoverArt(
                                        colors: track.coverColors,
                                        label: track.coverLabel,
                                        size: _artwork,
                                        radius: ZtRadii.sm,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              track.title,
                                              maxLines: 1,
                                              overflow:
                                                  TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 15,
                                                height: 20 / 15,
                                                fontWeight: FontWeight.w500,
                                                color: c.text,
                                              ),
                                            ),
                                            Text(
                                              track.artist,
                                              maxLines: 1,
                                              overflow:
                                                  TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 12,
                                                height: 16 / 12,
                                                color: c.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (showTime) ...<Widget>[
                              _time(c, state.positionMs, totalMs),
                              const SizedBox(width: 4),
                            ],
                            if (showSkip) ...<Widget>[
                              _button(
                                c,
                                Icons.skip_previous_rounded,
                                21,
                                '上一首',
                                player.previous,
                              ),
                              const SizedBox(width: 4),
                            ],
                            _button(
                              c,
                              state.playing
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              22,
                              state.playing ? '暂停' : '播放',
                              player.togglePlay,
                              foreground: c.text,
                            ),
                            const SizedBox(width: 4),
                            if (showSkip) ...<Widget>[
                              _button(
                                c,
                                Icons.skip_next_rounded,
                                21,
                                '下一首',
                                player.next,
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (showLike) ...<Widget>[
                              _button(
                                c,
                                liked
                                    ? Icons.favorite
                                    : Icons.favorite_border,
                                19,
                                liked ? '取消喜欢' : '喜欢',
                                () => _toggleLike(track),
                                foreground:
                                    liked ? c.accent : c.textSecondary,
                              ),
                              const SizedBox(width: 4),
                            ],
                            if (showVolume) ...<Widget>[
                              _volume(c, state, player),
                              const SizedBox(width: 4),
                            ],
                            _button(
                              c,
                              Icons.queue_music,
                              22,
                              '播放队列',
                              () => showQueuePanel(context),
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: _seek(c, progress, width, totalMs),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// `.mini-player-seek`：贴顶 2.5px 进度线，可点/拖跳转（命中区加高到 6px）。
  Widget _seek(
    ZtColors c,
    double progress,
    double width,
    int totalMs,
  ) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (details) => _seekTo(details.localPosition.dx, width, totalMs),
      onHorizontalDragStart: (details) =>
          _seekTo(details.localPosition.dx, width, totalMs),
      onHorizontalDragUpdate: (details) =>
          _seekTo(details.localPosition.dx, width, totalMs),
      child: SizedBox(
        height: 6,
        child: Align(
          alignment: Alignment.topCenter,
          child: ClipRRect(
            borderRadius:
                const BorderRadius.vertical(bottom: Radius.circular(2)),
            child: SizedBox(
              height: 2.5,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  const ColoredBox(color: Color(0x2E808080)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: progress,
                      child: ColoredBox(color: c.accent),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _time(ZtColors c, int positionMs, int totalMs) {
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: Text(
        '${_clock(positionMs)} / ${_clock(totalMs)}',
        style: TextStyle(
          fontSize: 11,
          color: c.textSecondary,
          fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _button(
    ZtColors c,
    IconData icon,
    double iconSize,
    String label,
    VoidCallback onTap, {
    Color? foreground,
  }) {
    return ZtPressable(
      semanticLabel: label,
      hoverColor: c.hover,
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      // `.ctrl-btn:active { transform: scale(.82) }`
      pressedScale: 0.82,
      onTap: onTap,
      child: SizedBox(
        width: _control,
        height: _control,
        child: Center(
          child: Icon(icon, size: iconSize, color: foreground ?? c.textSecondary),
        ),
      ),
    );
  }

  /// `.desktop-mini-volume`：点击音量图标把滑杆从 40px 展开到 164px。
  Widget _volume(ZtColors c, PlayerState state, PlayerController player) {
    final muted = state.volume <= 0;
    return AnimatedContainer(
      duration: ZtMotion.effective(context, const Duration(milliseconds: 340)),
      curve: ZtMotion.emphasized,
      width: _volumeOpen ? _volumeOpenWidth : _control,
      height: _control,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        color: _volumeOpen ? c.hover : Colors.transparent,
      ),
      child: Row(
        children: <Widget>[
          ZtPressable(
            semanticLabel: _volumeOpen ? '收起音量调节' : '展开音量调节',
            pressedScale: 0.88,
            onTap: () => setState(() => _volumeOpen = !_volumeOpen),
            child: SizedBox(
              width: _control,
              height: _control,
              child: Center(
                child: Icon(
                  muted ? Icons.volume_off : Icons.volume_up,
                  size: 21,
                  color: _volumeOpen ? c.text : c.textSecondary,
                ),
              ),
            ),
          ),
          if (_volumeOpen) ...<Widget>[
            const SizedBox(width: 10),
            Expanded(
              child: ZtVolumeSlider(
                semanticLabel: '调整音量',
                initialValue: state.volume,
                activeColor: c.accent,
                onChanged: player.setVolume,
              ),
            ),
            const SizedBox(width: 12),
          ],
        ],
      ),
    );
  }
}
