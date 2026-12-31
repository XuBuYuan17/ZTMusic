import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';

/// 本地曲目行，对照 `components/local-music/LocalTrackRow.svelte` +
/// `styles/local-music.css` 的 `.local-track`：
/// 桌面端是 `序号 / 封面 / 曲名 / 歌手+专辑 / 格式+来源 / 时长 / 删除` 的表格行，
/// 手持端是 `封面 / 曲名 + 歌手·格式 / 更多` 的列表行（无序号、无时长）。
class LocalTrackRow extends ConsumerStatefulWidget {
  const LocalTrackRow({
    super.key,
    required this.track,
    this.index = 0,
    this.mobile = false,
    this.onDelete,
    this.onMenu,
  });

  final ZtTrack track;

  /// 列表中的下标（0 基），界面显示 `index + 1`。
  final int index;
  final bool mobile;

  /// 桌面端「从曲库移除」；为 null 时不渲染删除按钮。
  final VoidCallback? onDelete;

  /// 手持端「更多操作」；为 null 时不渲染菜单按钮。
  final VoidCallback? onMenu;

  @override
  ConsumerState<LocalTrackRow> createState() => _LocalTrackRowState();
}

class _LocalTrackRowState extends ConsumerState<LocalTrackRow> {
  bool _hovered = false;
  bool _deleteHovered = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final track = widget.track;
    final isCurrent =
        ref.watch(playerProvider.select((s) => s.track.id == track.id));
    final playing = ref.watch(playerProvider.select((s) => s.playing));
    final String format = localTrackFormatLabel(track);
    final bool lossless = isLosslessFormat(format);
    final Color titleColor = isCurrent ? c.accent : c.text;

    return ZtPressable(
      onTap: () => ref.read(playerProvider.notifier).playTrack(track),
      borderRadius: BorderRadius.circular(ZtRadii.md),
      pressedScale: 0.99,
      semanticLabel: '播放 ${track.title}，${track.artist}',
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        // `.local-track`（styles/local-music.css:85）
        // `transition: background-color 120ms var(--ease-out)`。
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, const Duration(milliseconds: 120)),
          curve: Curves.easeOut,
          constraints: BoxConstraints(minHeight: widget.mobile ? 58 : 56),
          padding: widget.mobile
              ? const EdgeInsets.fromLTRB(4, 8, 0, 8)
              : const EdgeInsets.fromLTRB(12, 8, 4, 8),
          decoration: BoxDecoration(
            color: _hovered ? c.hover : Colors.transparent,
            borderRadius: BorderRadius.circular(ZtRadii.md),
          ),
          child: Row(
            children: [
              if (!widget.mobile) ...[
                SizedBox(
                  width: 30,
                  child: Center(
                    child: playing
                        ? Icon(Icons.play_arrow, size: 13, color: c.accent)
                        : Text(
                            '${widget.index + 1}',
                            style: TextStyle(
                              fontSize: 12,
                              color: isCurrent ? c.accent : c.textTertiary,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              _CoverPlaceholder(c: c, size: widget.mobile ? 40 : 40),
              const SizedBox(width: 10),
              Expanded(
                child: widget.mobile
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w400,
                              color: titleColor,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  track.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: c.textSecondary,
                                  ),
                                ),
                              ),
                              if (format.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                _Tag(
                                  label: format,
                                  accent: lossless,
                                  compact: true,
                                  bold: true,
                                ),
                              ],
                            ],
                          ),
                        ],
                      )
                    : _DesktopCopy(
                        track: track,
                        titleColor: titleColor,
                        format: format,
                        lossless: lossless,
                      ),
              ),
              if (!widget.mobile) ...[
                const SizedBox(width: 10),
                SizedBox(
                  width: 54,
                  child: Center(
                    child: Text(
                      track.duration,
                      style: TextStyle(
                        fontSize: 12,
                        color: c.textTertiary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
              if (widget.onDelete != null && !widget.mobile)
                // `.local-track-delete`（styles/local-music.css:102-104）：
                // 平时 `opacity: 0`，行 hover 时显形；只有指针落在按钮上才转成
                // danger 前景 + `--danger-bg` 底色，所以取色跟按钮自己的 hover 走。
                AnimatedOpacity(
                  duration: ZtMotion.effective(context, const Duration(milliseconds: 120)),
                  curve: Curves.easeOut,
                  opacity: _hovered ? 1 : 0,
                  child: MouseRegion(
                    onEnter: (_) => setState(() => _deleteHovered = true),
                    onExit: (_) => setState(() => _deleteHovered = false),
                    child: ZtPressable(
                      onTap: widget.onDelete,
                      borderRadius: BorderRadius.circular(ZtRadii.sm),
                      hoverColor: c.accentSoft,
                      pressedScale: 0.9,
                      semanticLabel: '从曲库移除 ${track.title}',
                      child: SizedBox(
                        width: 36,
                        height: 36,
                        child: Center(
                          child: Icon(
                            Icons.delete_outline,
                            size: 17,
                            color: _deleteHovered ? c.accent : c.textTertiary,
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (widget.onMenu != null && widget.mobile)
                ZtPressable(
                  onTap: widget.onMenu,
                  borderRadius: BorderRadius.circular(ZtRadii.sm),
                  hoverColor: c.hover,
                  pressedScale: 0.9,
                  semanticLabel: '更多操作：${track.title}',
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Icon(Icons.more_horiz, size: 20, color: c.textSecondary),
                    ),
                  ),
                )
              else
                SizedBox(width: widget.mobile ? 4 : 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// 桌面端中段：曲名（1.4fr）+ 歌手/专辑（.9fr）+ 格式与来源标签。
class _DesktopCopy extends StatelessWidget {
  const _DesktopCopy({
    required this.track,
    required this.titleColor,
    required this.format,
    required this.lossless,
  });

  final ZtTrack track;
  final Color titleColor;
  final String format;
  final bool lossless;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // 对照 `@media (max-width: 1040px)`：窄屏隐藏歌手/专辑列。
        final bool showMeta = constraints.maxWidth >= 300;
        return Row(
          children: [
            Expanded(
              flex: showMeta ? 14 : 1,
              child: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: titleColor,
                ),
              ),
            ),
            if (showMeta) ...[
              const SizedBox(width: 10),
              Expanded(
                flex: 9,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.textSecondary),
                    ),
                    Text(
                      track.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: c.textTertiary),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(width: 10),
            if (format.isNotEmpty) ...[
              _Tag(label: format, accent: lossless, bold: true),
              const SizedBox(width: 6),
            ],
            _Tag(label: localTrackSourceLabel(track), bold: false),
          ],
        );
      },
    );
  }
}

/// `.local-track-cover`：40x40 的中性占位块，本地曲目没有网络封面。
class _CoverPlaceholder extends StatelessWidget {
  const _CoverPlaceholder({required this.c, required this.size});

  final ZtColors c;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(ZtRadii.sm),
      ),
      child: Icon(Icons.music_note_outlined, size: 20, color: c.textTertiary),
    );
  }
}

/// `.local-format` / `.local-source-tag`：10px 小标签，无损格式用强调色。
class _Tag extends StatelessWidget {
  const _Tag({
    required this.label,
    required this.bold,
    this.accent = false,
    this.compact = false,
  });

  final String label;

  /// 格式标签 700 字重带字距，来源标签 500 字重无字距。
  final bool bold;
  final bool accent;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Container(
      height: compact ? 18 : 20,
      padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 6),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent ? c.accentSoft : c.elevated,
        borderRadius: BorderRadius.circular(ZtRadii.sm / 2),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: compact ? 9 : 10,
          height: 1,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          letterSpacing: bold ? 0.4 : 0,
          color: accent ? c.accent : c.textTertiary,
        ),
      ),
    );
  }
}

const Set<String> _audioExtensions = <String>{
  'aac', 'flac', 'm4a', 'mp3', 'oga', 'ogg', 'opus', 'wav',
};

/// 对照 `local-music/track-list.ts` 的 `audioFormatLabel`：
/// 按文件名/地址后缀取格式标签，取不到返回空串（界面就不渲染该标签）。
String localTrackFormatLabel(ZtTrack track) {
  for (final String value in <String>[track.title, track.id, track.album]) {
    final String cleaned = value.split(RegExp(r'[?#]')).first;
    final RegExpMatch? match =
        RegExp(r'\.([a-z0-9]+)$', caseSensitive: false).firstMatch(cleaned);
    final String ext = match?.group(1)?.toLowerCase() ?? '';
    if (_audioExtensions.contains(ext)) {
      return ext == 'oga' ? 'OGG' : ext.toUpperCase();
    }
  }
  return '';
}

/// 对照 `isLosslessFormat`。
bool isLosslessFormat(String label) => label == 'FLAC' || label == 'WAV';

/// `parseWebDavTracks` 生成的曲目 id 形如 `webdav:*` 或远程 url，本机演示曲目用 `t*`。
bool isWebDavTrack(ZtTrack track) =>
    track.id.startsWith('webdav:') || track.id.startsWith('http');

/// 对照 `sourceLabel`：WebDAV 显示「云端」，本机显示「本机」。
String localTrackSourceLabel(ZtTrack track) =>
    isWebDavTrack(track) ? '云端' : '本机';
