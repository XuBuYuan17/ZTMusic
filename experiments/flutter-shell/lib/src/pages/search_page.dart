import 'dart:async' show Timer, unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/mock_data.dart';
import '../features/playlist/playlist_status.dart';
import '../features/search/link_import.dart';
import '../features/search/search_extras.dart';
import '../features/search/search_start_view.dart';
import '../models/models.dart';
import '../services/music_service.dart';
import '../state/account_providers.dart';
import '../state/music_service_availability.dart';
import '../state/providers.dart';
import '../state/search_providers.dart';
import '../theme/motion.dart';
import '../theme/tokens.dart';
import '../widgets/pressable.dart';
import '../widgets/section_header.dart';
import '../widgets/track_tile.dart';

/// PC 版搜索页，对照原仓库 `pages/SearchPage.svelte` +
/// `components/search/SearchHeader.svelte` / `SearchStartView.svelte`：
/// 标题与输入框同行、右侧音源分段；空查询走起始页四段，有查询走结果区。
/// 真实搜索（防抖 + 竞态丢弃 + 失败重试）逻辑保持不变。
class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.isMobile = false});

  final bool isMobile;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  static const Duration _debounceDuration = Duration(milliseconds: 350);

  /// 对应原 `.sr-page { width: min(100%, 1080px) }`。
  static const double _maxContentWidth = 1080;
  static const List<String> _sourceLabels = <String>['全部', '网易云', 'B站'];
  static const double _segmentItemWidth = 56;

  final TextEditingController _controller = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  Timer? _debounce;
  int _requestSeq = 0;
  int _sourceIndex = 0;
  bool _barFocused = false;
  String _query = '';
  String _remoteQuery = '';
  List<ZtTrack> _remoteResults = const <ZtTrack>[];
  bool _loading = false;
  String? _error;
  bool _importBusy = false;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() {
      if (!mounted) return;
      setState(() => _barFocused = _searchFocus.hasFocus);
    });
    // 搜索历史从持久层读一次（内存 store 会在控制器里直接跳过）。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(searchHistoryProvider.notifier).load();
    });
  }

  /// 提交/回填搜索词时记入历史（去重前移，见 SearchHistoryController）。
  void _rememberHistory(String term) {
    final String trimmed = term.trim();
    if (trimmed.isEmpty) return;
    ref.read(searchHistoryProvider.notifier).add(trimmed);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchFocus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _search(String value) {
    _controller.text = value;
    _controller.selection = TextSelection.collapsed(offset: value.length);
    _rememberHistory(value);
    _onQueryChanged(value);
  }

  void _onQueryChanged(String value) {
    final bool available = ref.read(searchServiceAvailableProvider);
    final String trimmed = value.trim();
    _debounce?.cancel();
    _debounce = null;
    // 输入一变就作废在途请求，只接受最新一次请求的结果。
    _requestSeq++;
    setState(() {
      _query = value;
      if (available) {
        _remoteQuery = trimmed;
        _remoteResults = const <ZtTrack>[];
        _loading = trimmed.isNotEmpty;
        _error = null;
      }
    });
    if (!available || trimmed.isEmpty) return;
    _debounce = Timer(_debounceDuration, () {
      _debounce = null;
      _runSearch(trimmed);
    });
  }

  void _retrySearch() {
    final String trimmed = _query.trim();
    if (trimmed.isEmpty) return;
    _debounce?.cancel();
    _debounce = null;
    _runSearch(trimmed);
  }

  /// 回车：真实模式下立刻发请求；演示模式已经在输入时本地过滤完，不需要额外动作。
  void _submit() {
    if (!ref.read(searchServiceAvailableProvider)) return;
    _retrySearch();
  }

  Future<void> _runSearch(String keywords) async {
    final int seq = ++_requestSeq;
    final MusicService service = ref.read(musicServiceProvider);
    _rememberHistory(keywords);
    setState(() {
      _remoteQuery = keywords;
      _remoteResults = const <ZtTrack>[];
      _loading = true;
      _error = null;
    });
    final ServiceResult<List<ZtTrack>> result = await service.searchSongs(keywords);
    if (!mounted || seq != _requestSeq) return;
    setState(() {
      _loading = false;
      if (result.ok) {
        _remoteResults = result.value ?? const <ZtTrack>[];
      } else {
        _error = result.error ?? '搜索失败';
      }
    });
  }

  /// 「从链接导入音乐」行：核不可用时保持原演示行为（把焦点交回输入框）；
  /// 可用时弹输入框走真实导入。请求在途时忽略重复点击。
  void _handleImportTap() {
    if (!ref.read(linkImportAvailableProvider)) {
      _searchFocus.requestFocus();
      return;
    }
    if (_importBusy) return;
    unawaited(_runImportFlow());
  }

  Future<void> _runImportFlow() async {
    final String? text = await showDialog<String>(
      context: context,
      builder: (_) => const _LinkImportDialog(),
    );
    if (!mounted) return;
    final String value = text?.trim() ?? '';
    if (value.isEmpty) return;
    await _importLink(value);
  }

  /// 歌曲链接 → songDetail 取真实曲目后整队列单曲播放；
  /// 歌单链接 → playlistDetail 写入 openedPlaylistProvider 并切到资料库，
  /// 由 AppShell 的 `_pageFor` 渲染 PlaylistPage 详情。
  Future<void> _importLink(String value) async {
    final LinkImportTarget target = parseMusicLink(value);
    final String? hint = linkImportHintMessage(target);
    if (hint != null) {
      _showImportMessage(hint);
      return;
    }
    _importBusy = true;
    try {
      final MusicService service = ref.read(musicServiceProvider);
      final String id = target.id!;
      if (target.kind == LinkImportKind.song) {
        final ServiceResult<List<ZtTrack>> result =
            await service.songDetail(<String>[id]);
        if (!mounted) return;
        final List<ZtTrack> tracks = result.value ?? const <ZtTrack>[];
        if (result.ok && tracks.isNotEmpty) {
          ref.read(playerProvider.notifier).playQueue(<ZtTrack>[tracks.first]);
          _showImportMessage('已开始播放：${tracks.first.title}');
        } else {
          _showImportMessage(result.error ?? '导入失败');
        }
      } else {
        final ServiceResult<ZtPlaylist> result =
            await service.playlistDetail(id);
        if (!mounted) return;
        final ZtPlaylist? playlist = result.value;
        if (result.ok && playlist != null) {
          ref.read(activeViewProvider.notifier).state = ZtView.library;
          ref.read(openedPlaylistProvider.notifier).state = playlist;
          _showImportMessage('已导入歌单：${playlist.name}');
        } else {
          _showImportMessage(result.error ?? '导入失败');
        }
      }
    } catch (error) {
      if (mounted) _showImportMessage('导入失败: $error');
    } finally {
      _importBusy = false;
    }
  }

  void _showImportMessage(String message) {
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  List<Widget> _buildRemoteBody(ZtColors c) {
    if (_loading) {
      return const <Widget>[
        PlaylistStatus(
          kind: PlaylistStatusKind.loading,
          message: '正在搜索…',
          detail: '正在从网易云获取结果',
        ),
      ];
    }
    final String? error = _error;
    if (error != null) {
      return <Widget>[
        PlaylistStatus(
          kind: PlaylistStatusKind.error,
          message: '搜索失败',
          detail: error,
          onRetry: _retrySearch,
        ),
      ];
    }
    final List<ZtTrack> results = _remoteResults;
    if (results.isEmpty) {
      return <Widget>[
        _EmptyNotice(c: c, text: '没有找到与「$_remoteQuery」相关的内容'),
      ];
    }
    return _buildResults(query: _remoteQuery, results: results);
  }

  List<Widget> _buildResults({
    required String query,
    required List<ZtTrack> results,
  }) {
    return <Widget>[
      SearchBestMatchCard(track: results.first),
      const SizedBox(height: 14),
      const SearchCategoryChips(),
      const SizedBox(height: 12),
      SectionHeader(title: '搜索「$query」'),
      const SizedBox(height: 6),
      for (final ZtTrack t in results) TrackTile(track: t),
      const SizedBox(height: 16),
      SearchCollectionsSection(
        onOpen: (p) => ref.read(openedPlaylistProvider.notifier).state = p,
      ),
    ];
  }

  Widget _searchBar(ZtColors c) {
    final duration = ZtMotion.effective(context, ZtMotion.fast);
    final bool hasText = _query.isNotEmpty;
    return AnimatedContainer(
      duration: duration,
      curve: ZtMotion.standard,
      height: 42,
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _barFocused ? c.accent : c.divider),
        boxShadow: _barFocused
            ? <BoxShadow>[BoxShadow(color: c.accentSoft, spreadRadius: 3)]
            : null,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 42,
            child: Center(
              child: Icon(Icons.search, size: 17, color: c.textTertiary),
            ),
          ),
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _searchFocus,
              onChanged: _onQueryChanged,
              onSubmitted: (_) => _submit(),
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: 14, color: c.text),
              cursorColor: c.accent,
              decoration: InputDecoration(
                hintText: '搜索歌曲、歌手、歌单，或直接粘贴 B 站链接…',
                hintStyle: TextStyle(fontSize: 13, color: c.textTertiary),
                isDense: true,
                filled: false,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
          if (hasText)
            Padding(
              padding: const EdgeInsets.only(right: 9),
              child: ZtPressable(
                onTap: () => _onQueryChanged(''),
                semanticLabel: '清空搜索',
                pressedScale: 0.86,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.hover,
                  ),
                  child: Center(
                    child: Icon(Icons.close_rounded, size: 13, color: c.textSecondary),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 音源分段（全部 / 网易云 / B站），对照 `.sr-segment` 与滑动的 `__thumb`。
  /// `NcmClient.search` 只有 `type=1` 的歌曲检索、没有音源类型参数，
  /// 因此这里保持为本地选择状态，不改变真实搜索调用。
  Widget _sourceSegment(ZtColors c) {
    final duration = ZtMotion.effective(context, ZtMotion.medium);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.elevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.divider),
      ),
      child: SizedBox(
        height: 26,
        width: _segmentItemWidth * _sourceLabels.length,
        child: Stack(
          children: [
            // 三格等宽，用 AnimatedAlign 在 -1 / 0 / 1 之间滑动选中块（对照 `.sr-segment__thumb`）
            AnimatedAlign(
              duration: duration,
              curve: ZtMotion.emphasized,
              alignment: Alignment(-1.0 + _sourceIndex.toDouble(), 0.0),
              child: Container(
                width: _segmentItemWidth,
                height: 26,
                decoration: BoxDecoration(
                  color: c.hover,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(
              children: [
                for (var i = 0; i < _sourceLabels.length; i++)
                  SizedBox(
                    width: _segmentItemWidth,
                    child: ZtPressable(
                      onTap: () => setState(() => _sourceIndex = i),
                      semanticLabel: _sourceLabels[i],
                      pressedScale: 0.96,
                      borderRadius: BorderRadius.circular(999),
                      child: SizedBox(
                        height: 26,
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: duration,
                            curve: ZtMotion.standard,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight:
                                  i == _sourceIndex ? FontWeight.w700 : FontWeight.w500,
                              color: i == _sourceIndex ? c.text : c.textSecondary,
                            ),
                            child: Text(_sourceLabels[i]),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(ZtColors c) {
    return Row(
      children: [
        if (!widget.isMobile) ...[
          Text(
            '搜索',
            style: TextStyle(
              fontSize: 24,
              height: 32 / 24,
              fontWeight: FontWeight.w700,
              color: c.text,
            ),
          ),
          const SizedBox(width: 16),
        ],
        Expanded(child: _searchBar(c)),
        if (!widget.isMobile) ...[
          const SizedBox(width: 16),
          _sourceSegment(c),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = widget.isMobile ? 16.0 : 8.0;
    final trimmed = _query.trim();
    final bool available = ref.watch(searchServiceAvailableProvider);
    final results = trimmed.isEmpty
        ? <ZtTrack>[]
        : ztTracks
            .where((t) => t.title.contains(trimmed) || t.artist.contains(trimmed))
            .toList();

    // 热榜：热歌榜歌单（原版 HOT_CHART_ID），核可用且还没加载过时补拉一次；
    // 不可用/已加载都不再调度。起始页只由热歌榜驱动，`searchHotProvider`
    // （热搜词接口）不再接到这里。
    final bool hotAvailable = ref.watch(hotChartAvailableProvider);
    final HotChartState hotState = ref.watch(hotChartProvider);
    if (trimmed.isEmpty &&
        hotAvailable &&
        !hotState.loading &&
        !hotState.loaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(hotChartProvider.notifier).load();
      });
    }
    final bool hotReady =
        hotAvailable && hotState.loaded && hotState.tracks.isNotEmpty;
    final bool hotLoading = hotAvailable && hotState.loading;
    final String? hotNotice =
        hotAvailable && !hotLoading && hotState.error != null
            ? '热榜暂不可用，展示演示数据'
            : null;
    final List<String> history = ref.watch(searchHistoryProvider);

    final List<Widget> body = <Widget>[
      if (trimmed.isEmpty)
        SearchStartView(
          onQuery: _search,
          onPlayHot: (track) =>
              ref.read(playerProvider.notifier).playTrack(track),
          // 热歌榜整榜进队列，从点这首开始（原版 playHot）
          onPlayHotChart: (index) => ref
              .read(playerProvider.notifier)
              .playQueue(hotState.tracks, startIndex: index),
          onImportTap: _handleImportTap,
          history: history,
          onRemoveHistory: (term) =>
              ref.read(searchHistoryProvider.notifier).remove(term),
          onClearHistory: () => ref.read(searchHistoryProvider.notifier).clear(),
          hotChartTracks: hotReady ? hotState.tracks : null,
          hotLoading: hotLoading,
          hotNotice: hotNotice,
        )
      else if (available)
        ..._buildRemoteBody(c)
      else if (results.isEmpty)
        ...<Widget>[_EmptyNotice(c: c, text: '没有找到与「$trimmed」相关的歌曲')]
      else
        ..._buildResults(query: trimmed, results: results),
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxContentWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10.0 : 8.0, pad, 0),
              child: _header(c),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(pad, 22, pad, 28),
                children: body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyNotice extends StatelessWidget {
  const _EmptyNotice({required this.c, required this.text});

  final ZtColors c;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Center(
        child: Text(
          text,
          style: TextStyle(fontSize: 13, color: c.textSecondary),
        ),
      ),
    );
  }
}

/// 「从链接导入音乐」输入框：样式对照 `playlist_dialogs.dart` 的
/// 新建歌单对话框（Dialog + ZtColors 深色表面 + 圆角输入框 + 右下按钮组）。
/// 确认返回去掉首尾空白的链接文本，取消返回 null；解析与请求由页面执行。
class _LinkImportDialog extends StatefulWidget {
  const _LinkImportDialog();

  @override
  State<_LinkImportDialog> createState() => _LinkImportDialogState();
}

class _LinkImportDialogState extends State<_LinkImportDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final String value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  OutlineInputBorder _border(BorderSide side) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(ZtRadii.md),
        borderSide: side,
      );

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool canSubmit = _controller.text.trim().isNotEmpty;
    return Dialog(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ZtRadii.xl),
        side: BorderSide(color: c.divider),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.accentSoft,
                    ),
                    child: Icon(Icons.link, size: 18, color: c.accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '从链接导入音乐',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: c.text,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '粘贴网易云音乐歌曲或歌单链接',
                style: TextStyle(fontSize: 13, height: 1.5, color: c.textSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _controller,
                autofocus: true,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
                style: TextStyle(fontSize: 14, color: c.text),
                cursorColor: c.accent,
                decoration: InputDecoration(
                  hintText: 'https://music.163.com/song?id=…',
                  hintStyle: TextStyle(fontSize: 13, color: c.textTertiary),
                  filled: true,
                  fillColor: c.elevated,
                  isDense: true,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  border: _border(BorderSide(color: c.divider)),
                  enabledBorder: _border(BorderSide(color: c.divider)),
                  focusedBorder: _border(BorderSide(color: c.accent, width: 1.2)),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _ImportDialogButton(
                    label: '取消',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  _ImportDialogButton(
                    label: '确定',
                    filled: true,
                    onPressed: canSubmit ? _submit : null,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 对话框按钮，样式对照 playlist_dialogs.dart 的 `_PressButton`。
class _ImportDialogButton extends StatelessWidget {
  const _ImportDialogButton({
    required this.label,
    required this.onPressed,
    this.filled = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool enabled = onPressed != null;
    return AnimatedOpacity(
      opacity: enabled ? 1.0 : 0.4,
      duration: ZtMotion.effective(context, ZtMotion.fast),
      child: ZtPressable(
        onTap: onPressed,
        pressedScale: 0.96,
        borderRadius: BorderRadius.circular(ZtRadii.md),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: filled ? c.accent : c.elevated,
            borderRadius: BorderRadius.circular(ZtRadii.md),
            border: filled ? null : Border.all(color: c.divider),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: filled ? Colors.white : c.text,
            ),
          ),
        ),
      ),
    );
  }
}
