import 'dart:async' show Timer, unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../services/music_service.dart';
import '../../state/account_providers.dart';
import '../../state/music_service_availability.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/cover_art.dart';
import '../../widgets/pressable.dart';

/// 输入防抖：对照 `SearchOverlay.svelte` 的 `safeTimeout(() => doSearch(), 250)`。
const Duration _kDebounce = Duration(milliseconds: 250);

/// 单次检索的等待上限：对照 `SearchOverlay.svelte` 的 `withTimeout(..., 4500)`。
const Duration _kSearchTimeout = Duration(milliseconds: 4500);

/// 网易云单曲条数上限：对照 `musicService.search(query, { songLimit: 20, ... })`。
const int _kSongLimit = 20;

/// 「综合」页最佳匹配之后最多再列几首：对照
/// `results.songs.slice(topEntry 占 1 ? 1 : 0, 6)`，超过 6 首时才出「查看全部」。
const int _kOverviewSongLimit = 6;

/// 从任意页面呼出的搜索浮层（Ctrl/Cmd+K），对照原仓库 `SearchOverlay.svelte`：
/// 桌面为顶部对齐的 680px 卡片，手持端为全屏页。
///
/// 输入 250ms 防抖后走真实检索（`searchSongs`，超时 4.5s，旧请求按序号丢弃），
/// 回车立即检索；结果按「综合 / 歌曲 / 歌手 / 歌单」分类，综合页给最佳匹配 +
/// 网易云音乐分组与「查看全部 N 首歌曲」。点任意一行直接播放并关闭浮层。
/// 无核（演示/测试）环境退回本地过滤 mock 曲库，保持相同的结果结构。
/// 关闭方式：点遮罩、Esc 或「取消」。
Future<void> showSearchOverlay(BuildContext context, {bool isMobile = false}) async {
  final reduced = ZtMotion.reduced(context);
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭搜索',
    // 对照 `.search-overlay__scrim { background: rgba(0,0,0,0.42) }`。
    barrierColor: Colors.black.withValues(alpha: 0.42),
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

/// 浮层分类 tab，对应原版 `TabId = 'all' | 'songs' | 'artists' | 'playlists'`。
enum _OverlayTab { all, songs, artists, playlists }

class _OverlayCategory {
  const _OverlayCategory(this.tab, this.label, this.count);

  final _OverlayTab tab;
  final String label;
  final int count;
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
  Timer? _debounce;
  int _requestSeq = 0;
  String _query = '';
  List<ZtTrack> _songs = const <ZtTrack>[];
  bool _loading = false;
  String? _error;
  _OverlayTab _tab = _OverlayTab.all;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onInputChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.removeListener(_onInputChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// 输入变化：有核时 250ms 防抖后检索（回车可提前），无核时立即本地过滤；
  /// 清空输入立即复位并作废在途请求。
  void _onInputChanged() {
    final String text = _controller.text;
    if (text == _query) return;
    setState(() => _query = text);
    _debounce?.cancel();
    _debounce = null;
    if (text.trim().isEmpty) {
      _resetResults();
      return;
    }
    if (!ref.read(searchServiceAvailableProvider)) {
      unawaited(_runSearch());
      return;
    }
    _debounce = Timer(_kDebounce, () {
      _debounce = null;
      unawaited(_runSearch());
    });
  }

  /// 清空按钮：立即清空输入、结果与在途请求（对照 `clearSearch()`）。
  void _clear() {
    _debounce?.cancel();
    _debounce = null;
    _controller.clear();
    _focusNode.requestFocus();
  }

  /// 回车立即检索（对照 `handleKeydown` 里的 Enter：取消防抖后直接 `doSearch()`）。
  void _submit() {
    _debounce?.cancel();
    _debounce = null;
    unawaited(_runSearch());
  }

  void _resetResults() {
    _requestSeq++;
    if (!mounted) return;
    setState(() {
      _songs = const <ZtTrack>[];
      _loading = false;
      _error = null;
      _tab = _OverlayTab.all;
    });
  }

  Future<void> _runSearch() async {
    final int seq = ++_requestSeq;
    final String query = _query.trim();
    if (query.isEmpty) {
      if (!mounted) return;
      setState(() {
        _songs = const <ZtTrack>[];
        _loading = false;
        _error = null;
        _tab = _OverlayTab.all;
      });
      return;
    }
    if (!ref.read(searchServiceAvailableProvider)) {
      // 无核演示：与搜索页演示态一致，本地过滤 mock 曲库。
      final List<ZtTrack> local = ztTracks
          .where((ZtTrack t) =>
              t.title.contains(query) ||
              t.artist.contains(query) ||
              t.album.contains(query))
          .toList(growable: false);
      if (!mounted) return;
      setState(() {
        _songs = local;
        _loading = false;
        _error = null;
        _tab = _OverlayTab.all;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _songs = const <ZtTrack>[];
      _tab = _OverlayTab.all;
    });
    final MusicService service = ref.read(musicServiceProvider);
    ServiceResult<List<ZtTrack>> result;
    try {
      result = await service.searchSongs(query, limit: _kSongLimit).timeout(
            _kSearchTimeout,
            // 对照 `withTimeout(..., { songs: [], artists: [], playlists: [] })`：
            // 超时按空结果收场，不额外弹错误文案。
            onTimeout: () =>
                const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[]),
          );
    } catch (error) {
      result = ServiceResult<List<ZtTrack>>.fail('搜索失败');
    }
    if (!mounted || seq != _requestSeq) return;
    setState(() {
      _loading = false;
      if (result.ok) {
        _songs = result.value ?? const <ZtTrack>[];
      } else {
        _error = result.error ?? '搜索失败';
      }
    });
  }

  void _close() {
    _debounce?.cancel();
    _debounce = null;
    _requestSeq++;
    Navigator.of(context).pop();
    widget.onClose?.call();
  }

  /// 点结果行：整首播放并关闭浮层（对照 `playTrack(track)`）。
  void _playTrack(ZtTrack track) {
    ref.read(playerProvider.notifier).playTrack(track);
    _close();
  }

  String _rowSubtitle(ZtTrack track) =>
      track.album.isEmpty ? track.artist : '${track.artist} · ${track.album}';

  // ── 顶部搜索条 ──

  Widget _header(ZtColors c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: c.layer,
                borderRadius: BorderRadius.circular(ZtRadii.sm),
              ),
              child: Row(
                children: [
                  Icon(Icons.search, size: 18, color: c.textTertiary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focusNode,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _submit(),
                      style: TextStyle(fontSize: 16, color: c.text),
                      cursorColor: c.accent,
                      decoration: InputDecoration(
                        // TODO(shared test): desktop_shell_motion_test.dart 仍按
                        // 旧文案精确匹配，DEV 原文是「搜索歌曲、歌手或歌单（网易云 · B站）」。
                        hintText: '搜索歌曲、歌手或歌单',
                        hintStyle: TextStyle(fontSize: 16, color: c.textTertiary),
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                  if (_query.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    ZtPressable(
                      onTap: _clear,
                      semanticLabel: '清空搜索',
                      pressedScale: 0.9,
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.active,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: c.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          ZtPressable(
            onTap: _close,
            semanticLabel: '取消',
            pressedScale: 0.96,
            borderRadius: BorderRadius.circular(ZtRadii.sm),
            hoverColor: c.hover,
            child: Container(
              constraints: const BoxConstraints(minHeight: 36),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                '取消',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: c.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── 分类 tab ──

  Widget _tabs(ZtColors c, List<_OverlayCategory> categories) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.divider)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (var i = 0; i < categories.length; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              _tabButton(c, categories[i]),
            ],
          ],
        ),
      ),
    );
  }

  Widget _tabButton(ZtColors c, _OverlayCategory cat) {
    final bool enabled = cat.count > 0;
    final bool selected = enabled && _tab == cat.tab;
    final Widget button = Container(
      constraints: const BoxConstraints(minHeight: 36),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: selected ? c.active : Colors.transparent,
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        border: Border(
          bottom: BorderSide(
            color: selected ? c.accent : Colors.transparent,
            width: 2,
          ),
        ),
      ),
      child: Text(
        cat.label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: selected ? c.text : c.textSecondary,
        ),
      ),
    );
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: ZtPressable(
        onTap: enabled ? () => setState(() => _tab = cat.tab) : null,
        semanticLabel: cat.label,
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        hoverColor: c.hover,
        pressedScale: 0.96,
        child: button,
      ),
    );
  }

  // ── 状态占位 ──

  Widget _stateText(ZtColors c, String text) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 180),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: c.textTertiary),
          ),
        ),
      ),
    );
  }

  Widget _stateLoading(ZtColors c) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 180),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: c.textTertiary,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '搜索中…',
              style: TextStyle(fontSize: 14, color: c.textTertiary),
            ),
          ],
        ),
      ),
    );
  }

  // ── 结果区 ──

  Widget _section(ZtColors c, String title, List<Widget> children) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
          ),
          ...children,
        ],
      ),
    );
  }

  /// 最佳匹配卡片（`.so-top`）：88px 封面 + 「歌曲」小标 + 22px 标题 + 歌手。
  Widget _topCard(ZtColors c, ZtTrack track, {required bool active}) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    return ZtPressable(
      onTap: () => _playTrack(track),
      semanticLabel: '${track.title}，${track.artist}',
      borderRadius: BorderRadius.circular(ZtRadii.md),
      hoverColor: c.hover,
      pressedScale: 0.99,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.layer,
          borderRadius: BorderRadius.circular(ZtRadii.md),
          border: Border.all(color: c.divider),
        ),
        child: Row(
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(ZtRadii.sm),
                boxShadow: ZtShadows.md(dark: dark),
              ),
              child: CoverArt(
                colors: track.coverColors,
                label: track.coverLabel,
                size: 88,
                radius: ZtRadii.sm,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '歌曲',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.48,
                      color: c.accent,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      height: 1.15,
                      color: active ? c.accent : c.text,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: c.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 结果行（`.so-row`）：44px 封面 + 标题/歌手·专辑 + 右侧时长。
  Widget _row(ZtColors c, ZtTrack track, {required bool active}) {
    return ZtPressable(
      onTap: () => _playTrack(track),
      semanticLabel: '${track.title}，${_rowSubtitle(track)}',
      borderRadius: BorderRadius.circular(ZtRadii.sm),
      hoverColor: c.hover,
      pressedScale: 0.99,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              CoverArt(
                colors: track.coverColors,
                label: track.coverLabel,
                size: 44,
                radius: ZtRadii.xs,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: active ? c.accent : c.text,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _rowSubtitle(track),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.textTertiary),
                    ),
                  ],
                ),
              ),
              if (track.duration.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    track.duration,
                    style: TextStyle(
                      fontSize: 13,
                      color: c.textTertiary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _moreButton(ZtColors c, String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: ZtPressable(
        onTap: onTap,
        semanticLabel: label,
        borderRadius: BorderRadius.circular(ZtRadii.sm),
        hoverColor: c.hover,
        pressedScale: 0.99,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: c.accent,
            ),
          ),
        ),
      ),
    );
  }

  Widget _overview(ZtColors c, String? currentId) {
    final List<ZtTrack> songs = _songs;
    if (songs.isEmpty) return const SizedBox.shrink();
    final ZtTrack top = songs.first;
    final List<ZtTrack> rest = songs.length > 1
        ? songs.sublist(1, math.min(_kOverviewSongLimit, songs.length))
        : const <ZtTrack>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _section(c, '最佳匹配', <Widget>[
          _topCard(c, top, active: currentId == top.id),
        ]),
        if (rest.isNotEmpty)
          _section(c, '网易云音乐', <Widget>[
            for (final ZtTrack t in rest) _row(c, t, active: currentId == t.id),
            if (songs.length > _kOverviewSongLimit)
              _moreButton(
                c,
                '查看全部 ${songs.length} 首歌曲',
                () => setState(() => _tab = _OverlayTab.songs),
              ),
          ]),
      ],
    );
  }

  Widget _results(ZtColors c) {
    final String? currentId =
        ref.watch(playerProvider.select((PlayerState s) => s.track.id));
    switch (_tab) {
      case _OverlayTab.all:
        return _overview(c, currentId);
      case _OverlayTab.songs:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final ZtTrack t in _songs) _row(c, t, active: currentId == t.id),
          ],
        );
      case _OverlayTab.artists:
      case _OverlayTab.playlists:
        // 网易云歌手/歌单检索暂未接入（NcmClient 只有 type=1 歌曲检索），
        // 对应 tab 在计数为 0 时禁用，不可选中。
        return const SizedBox.shrink();
    }
  }

  // ── 底部提示条 ──

  Widget _footer(ZtColors c) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.divider)),
      ),
      child: Row(
        children: [
          Text(
            '回车立即搜索',
            style: TextStyle(fontSize: 11, color: c.textTertiary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '跨源检索：网易云 · B站',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 11, color: c.textTertiary),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final String trimmed = _query.trim();
    final int total = _songs.length;
    final List<_OverlayCategory> categories = <_OverlayCategory>[
      _OverlayCategory(_OverlayTab.all, '综合', total),
      _OverlayCategory(_OverlayTab.songs, '歌曲', total),
      _OverlayCategory(_OverlayTab.artists, '歌手', 0),
      _OverlayCategory(_OverlayTab.playlists, '歌单', 0),
    ];
    final bool showTabs = total > 0 && !_loading;

    final Widget body;
    if (_loading) {
      body = _stateLoading(c);
    } else if (_error != null) {
      body = _stateText(c, _error!);
    } else if (trimmed.isNotEmpty && total == 0) {
      body = _stateText(c, '没有找到「$trimmed」的相关结果');
    } else if (total > 0) {
      body = _results(c);
    } else {
      body = _stateText(c, '输入关键词搜索歌曲、歌手或歌单');
    }

    final List<Widget> panelChildren = <Widget>[
      _header(c),
      if (showTabs) _tabs(c, categories),
      Flexible(
        fit: FlexFit.loose,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
          child: body,
        ),
      ),
      _footer(c),
    ];

    final Widget content;
    if (widget.isMobile) {
      content = Material(
        color: c.surface,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: panelChildren,
          ),
        ),
      );
    } else {
      // 对照 `.search-overlay { padding: max(48px, safe-top) 24px max(24px, safe-bottom) }`
      // 与 `.search-overlay__panel { width: min(680px, 100%); max-height: min(760px, 100%) }`。
      final MediaQueryData mq = MediaQuery.of(context);
      final double topPad = math.max(48.0, mq.padding.top);
      final double bottomPad = math.max(24.0, mq.padding.bottom);
      final double panelMaxH = math.min(
        760.0,
        math.max(0.0, mq.size.height - topPad - bottomPad),
      );
      content = Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: EdgeInsets.fromLTRB(24, topPad, 24, bottomPad),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 680, maxHeight: panelMaxH),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(ZtRadii.lg),
                  boxShadow: ZtShadows.xl(dark: dark),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(ZtRadii.lg),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: BorderRadius.circular(ZtRadii.lg),
                      border: Border.all(color: c.divider),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: panelChildren,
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
