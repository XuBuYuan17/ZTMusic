import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../state/local_music_providers.dart';
import '../../state/providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import '../playlist/playlist_status.dart';
import '../song_menu/song_context_menu.dart';
import 'local_track_row.dart';
import 'webdav_panel.dart';

/// 本地音乐页正文（对照 `pages/LocalMusicPage.svelte` + `styles/local-music.css`）：
/// 桌面端页头（标题 + 曲目数徽标 + WebDAV 状态胶囊 + 播放全部 + 导入菜单）、
/// 来源分段筛选 / 搜索 / 排序 / 重新扫描工具条、曲目列表与两级空态。
///
/// 原版 WebDAV 面板在桌面端是居中模态（`.local-sheet`），这里保持实验壳既有的
/// 就地展开面板形态，避免与演示数据状态出现两份真值。
class LocalMusicContent extends ConsumerStatefulWidget {
  const LocalMusicContent({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  ConsumerState<LocalMusicContent> createState() => _LocalMusicContentState();
}

class _LocalMusicContentState extends ConsumerState<LocalMusicContent> {
  static const List<String> _sortLabels = <String>['最近添加', '按歌名', '按歌手'];

  final TextEditingController _searchCtrl = TextEditingController();
  final GlobalKey _importKey = GlobalKey();
  final GlobalKey _sortKey = GlobalKey();

  /// 0 全部 / 1 本机 / 2 WebDAV，对应原版 `sourceFilters`。
  int _source = 0;
  int _sort = 0;
  String _query = '';
  bool _webdavOpen = false;
  bool _webdavConnected = false;
  String _note = '';

  /// 演示壳的「从曲库移除」只记在界面状态里，不写任何存储。
  final Set<String> _removed = <String>{};

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  /// 对照 `selectLocalTracks`：先按来源与关键词过滤，再按排序方式排。
  List<ZtTrack> _applyFilters(List<ZtTrack> base) {
    final String keyword = _query.trim().toLowerCase();
    final List<ZtTrack> picked = <ZtTrack>[];
    for (final ZtTrack track in base) {
      if (_source == 1 && isWebDavTrack(track)) continue;
      if (_source == 2 && !isWebDavTrack(track)) continue;
      if (keyword.isEmpty) {
        picked.add(track);
        continue;
      }
      final String haystack = <String>[
        track.title,
        track.artist,
        track.album,
        track.id,
      ].join(' ').toLowerCase();
      if (haystack.contains(keyword)) picked.add(track);
    }
    if (_sort == 0) return picked;
    // 原版用 Intl.Collator('zh-Hans-CN')，这里退化为忽略大小写的码位序，
    // 同值时保持原顺序（对照 `|| a.index - b.index`）。
    final List<int> order = List<int>.generate(picked.length, (int i) => i);
    order.sort((int a, int b) {
      final String left = (_sort == 1 ? picked[a].title : picked[a].artist)
          .toLowerCase();
      final String right = (_sort == 1 ? picked[b].title : picked[b].artist)
          .toLowerCase();
      final int cmp = left.compareTo(right);
      return cmp != 0 ? cmp : a.compareTo(b);
    });
    return <ZtTrack>[for (final int i in order) picked[i]];
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool available = ref.watch(localMusicServiceAvailableProvider);
    final LocalMusicState music = ref.watch(localMusicProvider);
    final List<ZtTrack> remote = music.remoteTracks;
    final bool showRemote = available && remote.isNotEmpty;
    final List<ZtTrack> base = <ZtTrack>[
      for (final ZtTrack track in showRemote ? remote : ztRecentTracks.take(4))
        if (!_removed.contains(track.id)) track,
    ];
    final bool loading = available && music.loading;
    final List<ZtTrack> visible = _applyFilters(base);
    final List<int> counts = <int>[
      base.length,
      base.where((ZtTrack t) => !isWebDavTrack(t)).length,
      base.where(isWebDavTrack).length,
    ];
    final String summary = loading
        ? '正在读取 WebDAV 曲库…'
        : showRemote
            ? 'WebDAV 曲库 · 共 ${remote.length} 首音频'
            : '演示数据 · 接入后显示本机与 WebDAV 曲目总数';
    final double pad = widget.isMobile ? 16.0 : 8.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(pad, widget.isMobile ? 10 : 8, pad, 28),
      children: <Widget>[
        if (widget.isMobile)
          ZtPageTitle(
            title: '本地音乐',
            subtitle: '本机音频与 WebDAV 曲库放进同一个列表里播放',
            showBrand: true,
            onBack: widget.onBack,
          )
        else
          _desktopHeader(c, base.length, visible),
        if (widget.isMobile) ...<Widget>[
          const SizedBox(height: 12),
          _mobileFilters(c, counts),
        ],
        if (_note.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          _statusBar(c, _note),
        ],
        _reveal(
          context,
          open: _webdavOpen,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: WebDavPanel(
              onConnectedChanged: (bool connected) {
                if (!mounted || _webdavConnected == connected) return;
                setState(() => _webdavConnected = connected);
              },
            ),
          ),
        ),
        if (base.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          _toolbar(c, counts, loading),
          const SizedBox(height: 10),
          Text(summary, style: TextStyle(fontSize: 11.5, color: c.textTertiary)),
        ],
        const SizedBox(height: 6),
        if (loading)
          const PlaylistStatus(
            kind: PlaylistStatusKind.loading,
            message: '正在读取 WebDAV 曲库',
            detail: '列出远端音频文件',
          )
        else if (base.isEmpty)
          _bigEmpty(c)
        else if (visible.isEmpty)
          _compactEmpty(c)
        else
          for (var i = 0; i < visible.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: LocalTrackRow(
                track: visible[i],
                index: i,
                mobile: widget.isMobile,
                onDelete: widget.isMobile ? null : () => _removeTrack(visible[i]),
                onMenu: widget.isMobile
                    ? () => showSongContextMenu(context, track: visible[i])
                    : null,
              ),
            ),
      ],
    );
  }

  /// `.local-header`：标题 + 曲目数徽标 + 右侧操作（WebDAV 状态 / 播放全部 / 导入）。
  Widget _desktopHeader(ZtColors c, int total, List<ZtTrack> visible) {
    return Wrap(
      spacing: 24,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: <Widget>[
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              '本地音乐',
              style: TextStyle(
                fontSize: 36,
                height: 1.08,
                fontWeight: FontWeight.w700,
                color: c.text,
              ),
            ),
            if (total > 0) ...<Widget>[
              const SizedBox(width: 10),
              Container(
                constraints: const BoxConstraints(minWidth: 26),
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$total',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: c.accent,
                  ),
                ),
              ),
            ],
          ],
        ),
        if (total > 0)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              _webdavPill(c),
              _PillButton(
                kind: _PillKind.primary,
                label: '播放全部',
                icon: Icons.play_arrow,
                onTap: visible.isEmpty
                    ? null
                    : () => ref
                        .read(playerProvider.notifier)
                        .playQueue(visible),
              ),
              _PillButton(
                buttonKey: _importKey,
                kind: _PillKind.secondary,
                label: '导入',
                icon: Icons.add,
                onTap: _openImportMenu,
              ),
            ],
          ),
      ],
    );
  }

  /// 手持端 `.local-mobile-filters`：分段筛选 + WebDAV 状态胶囊。
  Widget _mobileFilters(ZtColors c, List<int> counts) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        _SourceSegment(
          index: _source,
          counts: counts,
          onSelect: (int i) => setState(() => _source = i),
        ),
        _webdavPill(c),
      ],
    );
  }

  /// `.local-toolbar`：分段筛选 + 搜索 + 排序 + 重新扫描。
  Widget _toolbar(ZtColors c, List<int> counts, bool loading) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        if (!widget.isMobile)
          _SourceSegment(
            index: _source,
            counts: counts,
            onSelect: (int i) => setState(() => _source = i),
          ),
        SizedBox(
          width: widget.isMobile ? 240 : 340,
          child: _SearchField(
            controller: _searchCtrl,
            hasQuery: _query.isNotEmpty,
            onChanged: (String value) => setState(() => _query = value),
            onClear: () {
              _searchCtrl.clear();
              setState(() => _query = '');
            },
          ),
        ),
        _PillButton(
          buttonKey: _sortKey,
          kind: _PillKind.tool,
          label: _sortLabels[_sort],
          icon: Icons.view_stream,
          onTap: _openSortMenu,
        ),
        ZtPressable(
          onTap: _rescan,
          borderRadius: BorderRadius.circular(999),
          hoverColor: c.hover,
          pressedScale: 0.92,
          semanticLabel: '重新扫描曲库',
          child: Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.elevated,
              shape: BoxShape.circle,
            ),
            // `.local-icon-btn .spinning`（styles/local-music.css:51,61）
            // `animation: local-spin 900ms linear infinite`。
            child: _Spinning(
              spinning: loading,
              child: Icon(
                Icons.refresh,
                size: 17,
                color: loading ? c.accent : c.textSecondary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _webdavPill(ZtColors c) {
    return ZtPressable(
      onTap: () => setState(() => _webdavOpen = !_webdavOpen),
      borderRadius: BorderRadius.circular(999),
      hoverColor: c.hover,
      pressedScale: 0.97,
      semanticLabel: _webdavConnected ? 'WebDAV 已连接' : '连接 WebDAV',
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: c.elevated,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (_webdavConnected)
              // 原版 `.local-webdav-dot` 的 2.4s 呼吸（styles/local-music.css:59）。
              const ZtWebDavDot(color: Color(0xFF30C759))
            else
              Icon(Icons.link, size: 14, color: c.textTertiary),
            const SizedBox(width: 7),
            Text(
              _webdavConnected ? 'WebDAV · 已连接' : '连接 WebDAV',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: _webdavConnected ? c.textSecondary : c.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// `.local-message`：状态条（导入 / 扫描 / 占位说明）。
  Widget _statusBar(ZtColors c, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: c.accentSoft,
        borderRadius: BorderRadius.circular(ZtRadii.md),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, height: 1.45, color: c.accent),
      ),
    );
  }

  /// `.local-empty`：整页空态（图标 + 标题 + 说明 + 导入按钮 + WebDAV 入口 + 格式提示）。
  Widget _bigEmpty(ZtColors c) {
    final double minHeight = MediaQuery.sizeOf(context).height * 0.46;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight > 320 ? 320 : minHeight),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Container(
                width: 72,
                height: 72,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.folder_outlined, size: 30, color: c.accent),
              ),
              const SizedBox(height: 10),
              Text(
                '还没有本地歌曲',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: c.text),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(
                  '导入音频文件或整个文件夹，把它们收进同一个曲库，随时播放。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.6,
                    color: c.textTertiary,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  _PillButton(
                    kind: _PillKind.primary,
                    label: '导入文件夹',
                    icon: Icons.folder_outlined,
                    onTap: _importFolder,
                  ),
                  _PillButton(
                    kind: _PillKind.secondary,
                    label: '选择文件',
                    icon: Icons.add,
                    onTap: _pickFiles,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ZtPressable(
                onTap: () => setState(() => _webdavOpen = true),
                borderRadius: BorderRadius.circular(8),
                pressedScale: 0.97,
                semanticLabel: '连接 WebDAV 远程曲库',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  child: Text(
                    '或连接 WebDAV 远程曲库 ›',
                    style: TextStyle(fontSize: 13, color: c.textTertiary),
                  ),
                ),
              ),
              Text(
                widget.isMobile
                    ? '支持 FLAC · WAV · MP3 · M4A 等常见格式'
                    : '支持直接拖入 FLAC · WAV · MP3 · M4A',
                style: TextStyle(fontSize: 12, color: c.textTertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// `.local-empty--compact`：筛选或搜索无结果。
  Widget _compactEmpty(ZtColors c) {
    final String keyword = _query.trim();
    final String text = keyword.isNotEmpty
        ? '没有匹配“$keyword”的本地歌曲'
        : _source == 2
            ? '还没有 WebDAV 歌曲'
            : '还没有本机歌曲';
    return Container(
      constraints: const BoxConstraints(minHeight: 200),
      alignment: Alignment.center,
      child: Text(text, style: TextStyle(fontSize: 13, color: c.textTertiary)),
    );
  }

  void _pickFiles() {
    setState(() => _note = '文件选择与拖放需在原生侧接入系统面板，当前演示壳不会读取真实文件。');
  }

  void _importFolder() {
    setState(() => _note = '文件夹导入需在原生侧递归枚举音频文件，当前演示壳不会读取真实文件。');
  }

  void _rescan() {
    setState(() => _note = '本机曲库索引与 WebDAV 重新扫描需在原生侧接入，'
        '可在上方 WebDAV 面板里重新连接以刷新远程曲目。');
  }

  Future<void> _openImportMenu() async {
    final ZtColors c = ZtColors.of(context);
    final bool available = ref.read(localMusicServiceAvailableProvider);
    final List<ZtTrack> remote = ref.read(localMusicProvider).remoteTracks;
    final Iterable<ZtTrack> source =
        (available && remote.isNotEmpty) ? remote : ztRecentTracks.take(4);
    final bool hasLocal = source
        .any((ZtTrack t) => !_removed.contains(t.id) && !isWebDavTrack(t));
    final String? action = await _openMenu(
      anchorKey: _importKey,
      entries: <_MenuEntry>[
        const _MenuEntry(id: 'folder', label: '导入文件夹', icon: Icons.folder_outlined),
        const _MenuEntry(id: 'file', label: '导入音频文件', icon: Icons.add),
        _MenuEntry(
          id: 'webdav',
          label: _webdavConnected ? '编辑 WebDAV' : '连接 WebDAV',
          icon: Icons.link,
        ),
        if (hasLocal)
          const _MenuEntry(id: 'clear', label: '清空本机导入', danger: true),
      ],
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'folder':
        _importFolder();
      case 'file':
        _pickFiles();
      case 'webdav':
        setState(() {
          _webdavOpen = true;
          _note = '';
        });
      case 'clear':
        await _confirmClear(c);
    }
  }

  Future<void> _confirmClear(ZtColors c) async {
    final bool ok = await _confirm(
      c,
      title: '清空本机导入',
      message: '将删除哲听保存的本地导入副本，不会删除原始文件。WebDAV 列表会保留。',
      confirmText: '清空',
    );
    if (!ok || !mounted) return;
    setState(() {
      for (final ZtTrack track in ztRecentTracks.take(4)) {
        _removed.add(track.id);
      }
      _note = '';
    });
  }

  Future<void> _removeTrack(ZtTrack track) async {
    final ZtColors c = ZtColors.of(context);
    final bool webdav = isWebDavTrack(track);
    final bool ok = await _confirm(
      c,
      title: webdav ? '移除 WebDAV 歌曲' : '移除本地歌曲',
      message: webdav
          ? '将从本次 WebDAV 列表中移除“${track.title}”，不会删除远程文件。'
          : '将删除哲听保存的“${track.title}”副本，不会删除原始文件。',
      confirmText: '移除',
    );
    if (!ok || !mounted) return;
    setState(() => _removed.add(track.id));
  }

  Future<bool> _confirm(
    ZtColors c, {
    required String title,
    required String message,
    required String confirmText,
  }) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: c.elevated,
        title: Text(
          title,
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.text),
        ),
        content: Text(
          message,
          style: TextStyle(fontSize: 13, height: 1.5, color: c.textSecondary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('取消', style: TextStyle(fontSize: 14, color: c.textSecondary)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(
              confirmText,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: c.accent,
              ),
            ),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _openSortMenu() async {
    final String? picked = await _openMenu(
      anchorKey: _sortKey,
      entries: <_MenuEntry>[
        for (var i = 0; i < _sortLabels.length; i++)
          _MenuEntry(id: '$i', label: _sortLabels[i], checked: _sort == i),
      ],
    );
    if (picked == null) return;
    final int? index = int.tryParse(picked);
    if (index == null) return;
    setState(() => _sort = index);
  }

  /// `.local-menu`：贴在对齐按钮下方的下拉菜单。
  Future<String?> _openMenu({
    required GlobalKey anchorKey,
    required List<_MenuEntry> entries,
  }) {
    final ZtColors c = ZtColors.of(context);
    final RenderObject? render = anchorKey.currentContext?.findRenderObject();
    if (render is! RenderBox) return Future<String?>.value();
    final Offset origin = render.localToGlobal(Offset.zero);
    final Size size = render.size;
    final double viewportWidth = MediaQuery.sizeOf(context).width;
    // 原版 `.local-menu { right: 0 }`：菜单右缘对齐按钮右缘。
    final double menuLeft = origin.dx + size.width - 168;
    return showMenu<String>(
      context: context,
      color: c.elevated,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ZtRadii.lg),
        side: BorderSide(color: c.divider),
      ),
      constraints: const BoxConstraints(minWidth: 168),
      position: RelativeRect.fromLTRB(
        menuLeft > 8 ? menuLeft : origin.dx,
        origin.dy + size.height + 6,
        viewportWidth - origin.dx - size.width,
        0,
      ),
      items: <PopupMenuEntry<String>>[
        for (final _MenuEntry entry in entries)
          PopupMenuItem<String>(
            value: entry.id,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: <Widget>[
                if (entry.icon != null) ...<Widget>[
                  Icon(entry.icon, size: 16, color: c.textSecondary),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    entry.label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: entry.checked ? FontWeight.w700 : FontWeight.w400,
                      color: entry.danger
                          ? c.accent
                          : (entry.checked ? c.accent : c.text),
                    ),
                  ),
                ),
                if (entry.checked)
                  Icon(Icons.check, size: 15, color: c.accent),
              ],
            ),
          ),
      ],
    );
  }
}

class _MenuEntry {
  const _MenuEntry({
    required this.id,
    required this.label,
    this.icon,
    this.danger = false,
    this.checked = false,
  });

  final String id;
  final String label;
  final IconData? icon;
  final bool danger;
  final bool checked;
}

/// `.local-btn--primary` / `.local-btn--secondary` / `.local-menu-btn` 三种胶囊按钮。
enum _PillKind { primary, secondary, tool }

class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.kind,
    required this.label,
    required this.onTap,
    this.buttonKey,
    this.icon,
  });

  final _PillKind kind;
  final String label;
  final VoidCallback? onTap;
  final GlobalKey? buttonKey;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    final bool enabled = onTap != null;
    final double height = 38;
    final double hpad = kind == _PillKind.tool ? 12 : 16;
    final Color fg = switch (kind) {
      _PillKind.primary => Colors.white,
      _PillKind.secondary => c.text,
      _PillKind.tool => c.textSecondary,
    };
    final Color bg = kind == _PillKind.primary ? c.accent : c.elevated;
    final Color border = kind == _PillKind.secondary ? c.divider : Colors.transparent;
    final FontWeight weight = kind == _PillKind.tool
        ? FontWeight.w500
        : FontWeight.w700;

    return AnimatedOpacity(
      opacity: enabled ? 1 : 0.48,
      duration: ZtMotion.effective(context, ZtMotion.fast),
      child: ZtPressable(
        key: buttonKey,
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        hoverColor: kind == _PillKind.primary ? null : c.hover,
        pressedScale: 0.97,
        semanticLabel: label,
        child: AnimatedContainer(
          duration: ZtMotion.effective(context, ZtMotion.fast),
          curve: ZtMotion.standard,
          height: height,
          padding: EdgeInsets.symmetric(horizontal: hpad),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: kind == _PillKind.tool ? 16 : 17, color: fg),
                const SizedBox(width: 7),
              ],
              Text(
                label,
                style: TextStyle(fontSize: 13, fontWeight: weight, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `.local-seg`：三列等宽分段控件，选中块用弹簧曲线平移。
class _SourceSegment extends StatelessWidget {
  const _SourceSegment({
    required this.index,
    required this.counts,
    required this.onSelect,
  });

  final int index;
  final List<int> counts;
  final ValueChanged<int> onSelect;

  static const List<String> _labels = <String>['全部', '本机', 'WebDAV'];
  static const double _cell = 88;

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return SizedBox(
      width: _cell * 3 + 6,
      height: 40,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.hover,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          AnimatedPositioned(
            duration: ZtMotion.effective(context, const Duration(milliseconds: 320)),
            curve: ZtMotion.standard,
            left: 3 + index * _cell,
            top: 3,
            bottom: 3,
            width: _cell,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.elevated,
                borderRadius: BorderRadius.circular(999),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 4,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: <Widget>[
              for (var i = 0; i < _labels.length; i++)
                Expanded(
                  child: ZtPressable(
                    onTap: () => onSelect(i),
                    borderRadius: BorderRadius.circular(999),
                    pressedScale: 1,
                    semanticLabel: '${_labels[i]} ${counts[i]} 首',
                    child: SizedBox(
                      height: 34,
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            _labels[i],
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: i == index ? FontWeight.w700 : FontWeight.w500,
                              color: i == index ? c.text : c.textTertiary,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '${counts[i]}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: c.textTertiary,
                            ),
                          ),
                        ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// `.local-search`：999 圆角搜索框。
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.hasQuery,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasQuery;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  OutlineInputBorder _outline(Color color, [double width = 1]) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(999),
      borderSide: BorderSide(color: color, width: width),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ZtColors c = ZtColors.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: TextField(
        controller: controller,
        maxLength: 40,
        textInputAction: TextInputAction.search,
        onChanged: onChanged,
        style: TextStyle(fontSize: 13, color: c.text),
        cursorColor: c.accent,
        decoration: InputDecoration(
          hintText: '搜索歌曲、歌手或文件名',
          hintStyle: TextStyle(fontSize: 13, color: c.textTertiary),
          filled: true,
          fillColor: c.elevated,
          isDense: true,
          counterText: '',
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          prefixIcon: Icon(Icons.search, size: 17, color: c.textTertiary),
          prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 0),
          suffixIcon: hasQuery
              ? ZtPressable(
                  onTap: onClear,
                  pressedScale: 0.9,
                  semanticLabel: '清空搜索',
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(11),
                    child: Icon(Icons.close_rounded, size: 15, color: c.textSecondary),
                  ),
                )
              : null,
          suffixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 0),
          border: _outline(Colors.transparent),
          enabledBorder: _outline(Colors.transparent),
          focusedBorder: _outline(c.accent, 1.2),
        ),
      ),
    );
  }
}

/// 展开 / 收起：用 heightFactor 做高度过渡，收起时子树仍挂载，输入内容不丢。
Widget _reveal(
  BuildContext context, {
  required bool open,
  required Widget child,
}) {
  return TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0.0, end: open ? 1.0 : 0.0),
    duration: ZtMotion.effective(context, ZtMotion.medium),
    curve: ZtMotion.standard,
    builder: (context, factor, _) => ClipRect(
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: factor,
        child: child,
      ),
    ),
    child: child,
  );
}

/// busy 图标自转，对照 `.local-icon-btn .spinning`
/// （`styles/local-music.css:51,61`）：`animation: local-spin 900ms linear infinite`。
/// 常驻循环动画在 FLUTTER_TEST（`pumpAndSettle` 会卡死）与 reduced-motion
/// （原版 `animation: none`，同文件 167 行）下都不启动，只留静态图标。
class _Spinning extends StatefulWidget {
  const _Spinning({required this.spinning, required this.child});

  final bool spinning;
  final Widget child;

  @override
  State<_Spinning> createState() => _SpinningState();
}

class _SpinningState extends State<_Spinning> with SingleTickerProviderStateMixin {
  static final bool _animationsEnabled =
      !Platform.environment.containsKey('FLUTTER_TEST');

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Spinning oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spinning != widget.spinning) _sync();
  }

  void _sync() {
    final bool shouldSpin = widget.spinning &&
        _animationsEnabled &&
        !ZtMotion.reduced(context);
    if (shouldSpin) {
      if (!_controller.isAnimating) _controller.repeat();
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_controller.isAnimating) return widget.child;
    return RotationTransition(turns: _controller, child: widget.child);
  }
}
