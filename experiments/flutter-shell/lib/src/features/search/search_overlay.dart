import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/pressable.dart';
import '../../widgets/section_header.dart';
import '../../widgets/track_tile.dart';
import 'search_extras.dart';

/// 从任意页面呼出的搜索浮层：桌面为居中卡片（顶部对齐、半透明毛玻璃），
/// 手持端为全屏页。输入为空展示搜索发现，输入时本地过滤 [ztTracks] 实时出结果，
/// 回车切换到完整搜索页。关闭方式：点遮罩、Esc 或「取消」。
Future<void> showSearchOverlay(BuildContext context, {bool isMobile = false}) async {
  final reduced = ZtMotion.reduced(context);
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭搜索',
    barrierColor: Colors.black.withValues(alpha: reduced ? 0.34 : 0.5),
    transitionDuration: ZtMotion.effective(context, ZtMotion.medium),
    pageBuilder: (dialogContext, primaryAnimation, secondaryAnimation) {
      return SearchOverlay(isMobile: isMobile);
    },
    transitionBuilder: (dialogContext, animation, _, child) {
      if (reduced) {
        return Opacity(opacity: animation.value, child: child);
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: ZtMotion.emphasized,
        reverseCurve: ZtMotion.standard,
      );
      final t = curved.value;
      if (isMobile) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 24),
            child: child,
          ),
        );
      }
      return Opacity(
        opacity: t,
        child: Transform.scale(
          scale: 0.97 + 0.03 * t,
          alignment: Alignment.topCenter,
          child: child,
        ),
      );
    },
  );
}

class SearchOverlay extends ConsumerStatefulWidget {
  const SearchOverlay({super.key, this.isMobile = false, this.onClose});

  final bool isMobile;
  final VoidCallback? onClose;

  @override
  ConsumerState<SearchOverlay> createState() => _SearchOverlayState();
}

class _SearchOverlayState extends ConsumerState<SearchOverlay> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncQuery);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_syncQuery);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _syncQuery() {
    setState(() => _query = _controller.text);
  }

  void _close() {
    Navigator.of(context).pop();
    widget.onClose?.call();
  }

  /// 选中一个建议词：回填输入框并聚焦，触发实时过滤。
  void _applySuggestion(String word) {
    _controller.text = word;
    _controller.selection = TextSelection.collapsed(offset: word.length);
    _focusNode.requestFocus();
  }

  /// 回车：切到完整搜索页并关闭浮层（空输入不响应）。
  void _openFullSearch() {
    if (_query.trim().isEmpty) return;
    ref.read(activeViewProvider.notifier).state = ZtView.search;
    _close();
  }

  List<ZtTrack> _filter(String q) {
    return ztTracks
        .where((t) =>
            t.title.contains(q) || t.artist.contains(q) || t.album.contains(q))
        .toList();
  }

  Widget _header(ZtColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _focusNode,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _openFullSearch(),
              style: TextStyle(fontSize: 15, color: c.text),
              cursorColor: c.accent,
              decoration: InputDecoration(
                hintText: '搜索歌曲、歌手或歌单',
                hintStyle: TextStyle(fontSize: 14, color: c.textTertiary),
                prefixIcon: Icon(Icons.search, size: 20, color: c.textTertiary),
                suffixIcon: _query.isEmpty
                    ? null
                    : ZtPressable(
                        onTap: () {
                          _controller.clear();
                          _focusNode.requestFocus();
                        },
                        semanticLabel: '清空搜索',
                        pressedScale: 0.9,
                        child: Padding(
                          padding: const EdgeInsets.all(11),
                          child: Icon(Icons.close_rounded,
                              size: 15, color: c.textTertiary),
                        ),
                      ),
                filled: true,
                fillColor: c.elevated,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(ZtRadii.md),
                  borderSide: BorderSide(color: c.accent, width: 1.2),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          ZtPressable(
            onTap: _close,
            semanticLabel: '取消',
            pressedScale: 0.96,
            borderRadius: BorderRadius.circular(ZtRadii.md),
            hoverColor: c.hover,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
              child: Text(
                '取消',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: c.textSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scrollContent(ZtColors c, String trimmed, List<ZtTrack> results) {
    if (trimmed.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SearchSuggestionPanel(onSelect: _applySuggestion),
          const SizedBox(height: 20),
        ],
      );
    }
    if (results.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 24),
        child: Column(
          children: [
            Icon(Icons.search_off_rounded,
                size: 38, color: c.textTertiary.withValues(alpha: 0.55)),
            const SizedBox(height: 12),
            Text(
              '没有找到与「$trimmed」相关的歌曲',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: c.textSecondary),
            ),
            const SizedBox(height: 6),
            Text(
              '换个关键词试试，或按 Enter 在完整搜索页继续',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: c.textTertiary),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: '歌曲'),
        const SizedBox(height: 2),
        for (final t in results) TrackTile(track: t),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _footer(ZtColors c, String trimmed, int count) {
    final hint = trimmed.isEmpty
        ? '输入关键词开始搜索 · 回车打开完整搜索页'
        : '按 Enter 打开完整搜索页';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: c.divider))),
      child: Row(
        children: [
          Icon(Icons.keyboard_return, size: 14, color: c.textTertiary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: c.textTertiary),
            ),
          ),
          Text(
            '共 $count 个结果',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: c.textSecondary),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final trimmed = _query.trim();
    final List<ZtTrack> results =
        trimmed.isEmpty ? <ZtTrack>[] : _filter(trimmed);
    final body = _scrollContent(c, trimmed, results);

    Widget content;
    if (widget.isMobile) {
      content = Material(
        color: c.layer,
        child: SafeArea(
          child: Column(
            children: [
              _header(c),
              Divider(height: 1, thickness: 1, color: c.divider),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 8, 16),
                  child: body,
                ),
              ),
              _footer(c, trimmed, results.length),
            ],
          ),
        ),
      );
    } else {
      final viewH = MediaQuery.sizeOf(context).height;
      final bottomGap = MediaQuery.paddingOf(context).bottom + 28;
      final maxPanelH =
          (viewH * 0.88 - viewH * 0.12 - bottomGap).clamp(200.0, viewH).toDouble();
      content = Material(
        type: MaterialType.transparency,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 640, maxHeight: maxPanelH),
              child: Padding(
                padding: EdgeInsets.only(top: viewH * 0.12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(ZtRadii.xl),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.surface.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(ZtRadii.xl),
                        border: Border.all(color: c.divider),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _header(c),
                          Divider(height: 1, thickness: 1, color: c.divider),
                          Flexible(
                            fit: FlexFit.loose,
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(12, 12, 8, 14),
                              child: body,
                            ),
                          ),
                          _footer(c, trimmed, results.length),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            ),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: content,
    );
  }
}
