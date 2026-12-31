import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/mock_data.dart';
import '../../models/models.dart';
import '../../state/local_music_providers.dart';
import '../../theme/motion.dart';
import '../../theme/tokens.dart';
import '../../widgets/page_title.dart';
import '../../widgets/pressable.dart';
import '../../widgets/section_header.dart';
import '../playlist/playlist_status.dart';
import 'local_track_row.dart';
import 'webdav_panel.dart';

/// 本地音乐页正文（对照 `pages/LocalMusicPage.svelte`）：页头 + 导入入口 +
/// WebDAV 面板 + 本地曲目演示列表 + 接入说明。不含外层 Scaffold。
class LocalMusicContent extends StatelessWidget {
  const LocalMusicContent({super.key, this.isMobile = false, this.onBack});

  final bool isMobile;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final pad = isMobile ? 16.0 : 8.0;
    return ListView(
      padding: EdgeInsets.fromLTRB(pad, isMobile ? 10 : 8, pad, 28),
      children: [
        ZtPageTitle(
          title: '本地音乐',
          subtitle: '本机音频与 WebDAV 曲库放进同一个列表里播放',
          showBrand: isMobile,
          onBack: onBack,
        ),
        const SizedBox(height: 14),
        const _ImportSection(),
        const SizedBox(height: 20),
        const _DemoTrackSection(),
        const SizedBox(height: 18),
        _footnote(c),
      ],
    );
  }

  Widget _footnote(ZtColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(height: 1, color: c.divider),
        const SizedBox(height: 12),
        Text(
          '当前曲目取自 mock_data.dart，仅作界面演示。接入真实曲库后：本机扫描为空且未连接 WebDAV 时，'
          '保留 pages/local_music_page.dart 里那张「还没有本地音乐」空态卡片；'
          '「播放全部」与批量移出需要 PlayerController 提供 playQueue、原生侧提供删除接口后再开放。',
          style: TextStyle(fontSize: 11.5, height: 1.6, color: c.textTertiary),
        ),
      ],
    );
  }
}

/// 导入入口：选择音频文件 / 连接 WebDAV，WebDAV 面板就地展开收起。
class _ImportSection extends StatefulWidget {
  const _ImportSection();

  @override
  State<_ImportSection> createState() => _ImportSectionState();
}

class _ImportSectionState extends State<_ImportSection> {
  bool _webdavOpen = false;
  String _note = '';

  void _pickFiles() {
    setState(() => _note = '文件选择与拖放需在原生侧接入系统面板，当前演示壳不会读取真实文件。');
  }

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.layer,
                borderRadius: BorderRadius.circular(ZtRadii.sm),
                border: Border.all(color: c.divider),
              ),
              child: Icon(Icons.folder_open, size: 19, color: c.textSecondary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '导入本地音乐',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: c.text,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '支持 FLAC · WAV · MP3 · M4A，桌面端可把文件直接拖进窗口',
                    style: TextStyle(fontSize: 11.5, color: c.textTertiary),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            _Pill(
              label: '选择音频文件',
              icon: Icons.add,
              filled: true,
              onTap: _pickFiles,
            ),
            _Pill(
              label: _webdavOpen ? '收起 WebDAV' : '连接 WebDAV',
              icon: Icons.cloud_outlined,
              active: _webdavOpen,
              onTap: () => setState(() => _webdavOpen = !_webdavOpen),
            ),
          ],
        ),
        if (_note.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            _note,
            style: TextStyle(fontSize: 11.5, height: 1.5, color: c.textSecondary),
          ),
        ],
        _reveal(
          context,
          open: _webdavOpen,
          child: const Padding(
            padding: EdgeInsets.only(top: 12),
            child: WebDavPanel(),
          ),
        ),
      ],
    );
  }
}

/// 本地曲目区：WebDAV 可用且有远程曲目时显示远程列表，否则回退演示数据。
class _DemoTrackSection extends ConsumerStatefulWidget {
  const _DemoTrackSection();

  @override
  ConsumerState<_DemoTrackSection> createState() => _DemoTrackSectionState();
}

class _DemoTrackSectionState extends ConsumerState<_DemoTrackSection> {
  bool _batchNote = false;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final bool available = ref.watch(localMusicServiceAvailableProvider);
    final LocalMusicState music = ref.watch(localMusicProvider);
    final List<ZtTrack> remote = music.remoteTracks;
    final bool showRemote = available && remote.isNotEmpty;
    final bool showLoading = available && music.loading;
    final Iterable<ZtTrack> rows =
        showRemote ? remote : ztRecentTracks.take(4);
    final String subtitle = showLoading
        ? '正在读取 WebDAV 曲库…'
        : showRemote
            ? 'WebDAV 曲库 · 共 ${remote.length} 首音频'
            : '演示数据 · 接入后显示本机与 WebDAV 曲目总数';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: '本地曲目',
          action: '批量管理',
          onAction: () => setState(() => _batchNote = true),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(fontSize: 11.5, color: c.textTertiary),
        ),
        if (_batchNote) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: c.accentSoft,
              borderRadius: BorderRadius.circular(ZtRadii.sm),
            ),
            child: Text(
              '批量选择、移出曲库与清空本机导入待原生扫描接口就绪后开放。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: c.textSecondary,
              ),
            ),
          ),
        ],
        const SizedBox(height: 4),
        if (showLoading)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: PlaylistStatus(
              kind: PlaylistStatusKind.loading,
              message: '正在读取 WebDAV 曲库',
              detail: '列出远端音频文件',
            ),
          ),
        for (final track in rows) LocalTrackRow(track: track),
      ],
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

class _Pill extends StatelessWidget {
  const _Pill({
    required this.label,
    required this.icon,
    required this.onTap,
    this.filled = false,
    this.active = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool filled;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = ZtColors.of(context);
    final Color fg = filled ? Colors.white : (active ? c.accent : c.text);
    final Color bg = filled ? c.accent : (active ? c.accentSoft : c.surface);
    final Color border = filled ? c.accent : (active ? c.accent : c.divider);
    return ZtPressable(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      hoverColor: filled ? null : c.hover,
      pressedScale: 0.98,
      semanticLabel: label,
      child: AnimatedContainer(
        duration: ZtMotion.effective(context, ZtMotion.fast),
        curve: ZtMotion.standard,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: fg),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
