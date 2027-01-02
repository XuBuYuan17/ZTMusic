import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_copy.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_sort.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_sort_sheet.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_status.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_toolbar.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_track_table.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/playlist_page.dart';
import 'package:zt_flutter_exp/src/state/playlist_detail_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

const List<Color> _cover = <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)];

const ZtTrack _trackB = ZtTrack(
  id: 't-b',
  title: 'Bravo',
  artist: '乙歌手',
  album: '专辑一',
  duration: '3:00',
  coverColors: _cover,
  coverLabel: 'B',
);

const ZtTrack _trackA = ZtTrack(
  id: 't-a',
  title: 'Alpha',
  artist: '甲歌手',
  album: '专辑一',
  duration: '10:00',
  coverColors: _cover,
  coverLabel: 'A',
);

const ZtTrack _trackC = ZtTrack(
  id: 't-c',
  title: 'Charlie',
  artist: '丙歌手',
  album: '专辑二',
  duration: '2:00',
  coverColors: _cover,
  coverLabel: 'C',
);

const ZtPlaylist _sortPlaylist = ZtPlaylist(
  id: 'p-sort',
  name: '排序测试歌单',
  subtitle: '',
  trackCount: 3,
  coverColors: _cover,
  coverLabel: '排',
  tracks: <ZtTrack>[_trackB, _trackA, _trackC],
);

const ZtPlaylist _emptyPlaylist = ZtPlaylist(
  id: 'p-empty',
  name: '空歌单',
  subtitle: '',
  trackCount: 0,
  coverColors: _cover,
  coverLabel: '空',
  tracks: <ZtTrack>[],
);

Widget _wrap(Widget child, {List<Override> overrides = const <Override>[]}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: Scaffold(body: child),
    ),
  );
}

void _useTallViewport(WidgetTester tester) {
  final Size originalSize = tester.view.physicalSize;
  final double originalRatio = tester.view.devicePixelRatio;
  addTearDown(() {
    tester.view.physicalSize = originalSize;
    tester.view.devicePixelRatio = originalRatio;
  });
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1000, 2000);
}

void _useWideViewport(WidgetTester tester) {
  _useTallViewport(tester);
}

double _topOf(WidgetTester tester, String text) {
  return tester.getTopLeft(find.text(text)).dy;
}

void main() {
  group('歌单排序（playlist_sort）', () {
    test('排序键与方向文案对照 DEV playlistSortLabel / DirectionLabel', () {
      expect(playlistSortLabel(PlaylistSortKey.added), '加入时间');
      expect(playlistSortLabel(PlaylistSortKey.title), '歌曲');
      expect(playlistSortLabel(PlaylistSortKey.artist), '歌手');
      expect(playlistSortLabel(PlaylistSortKey.duration), '时长');

      expect(
        playlistSortDirectionLabel(PlaylistSortKey.added, PlaylistSortDir.desc),
        '最新优先',
      );
      expect(
        playlistSortDirectionLabel(PlaylistSortKey.added, PlaylistSortDir.asc),
        '最早优先',
      );
      expect(
        playlistSortDirectionLabel(PlaylistSortKey.title, PlaylistSortDir.asc),
        'A 到 Z',
      );
      expect(
        playlistSortDirectionLabel(PlaylistSortKey.artist, PlaylistSortDir.desc),
        'Z 到 A',
      );
      expect(
        playlistSortDirectionLabel(
            PlaylistSortKey.duration, PlaylistSortDir.desc),
        '从长到短',
      );
      expect(
        playlistSortDirectionLabel(
            PlaylistSortKey.duration, PlaylistSortDir.asc),
        '从短到长',
      );
      expect(playlistSortArrow(PlaylistSortDir.asc), '↑');
      expect(playlistSortArrow(PlaylistSortDir.desc), '↓');
    });

    test('sortPlaylistTracks：加入时间保持歌单原顺序（ZtTrack 无时间字段）', () {
      final List<ZtTrack> tracks = <ZtTrack>[_trackB, _trackA, _trackC];
      expect(
        sortPlaylistTracks(tracks, PlaylistSortKey.added, PlaylistSortDir.desc)
            .map((ZtTrack t) => t.id),
        <String>['t-b', 't-a', 't-c'],
      );
      expect(
        sortPlaylistTracks(tracks, PlaylistSortKey.added, PlaylistSortDir.asc)
            .map((ZtTrack t) => t.id),
        <String>['t-b', 't-a', 't-c'],
      );
    });

    test('sortPlaylistTracks：歌曲 / 歌手 / 时长按方向排序且稳定', () {
      final List<ZtTrack> tracks = <ZtTrack>[_trackB, _trackA, _trackC];
      expect(
        sortPlaylistTracks(tracks, PlaylistSortKey.title, PlaylistSortDir.asc)
            .map((ZtTrack t) => t.title),
        <String>['Alpha', 'Bravo', 'Charlie'],
      );
      expect(
        sortPlaylistTracks(tracks, PlaylistSortKey.title, PlaylistSortDir.desc)
            .map((ZtTrack t) => t.title),
        <String>['Charlie', 'Bravo', 'Alpha'],
      );
      // 歌手：丙 < 乙 < 甲（UTF-16 码点顺序；DEV 用拼音 Collator，
      // Dart 侧为已知差异，见 playlist_sort.dart 注释）。
      expect(
        sortPlaylistTracks(tracks, PlaylistSortKey.artist, PlaylistSortDir.asc)
            .map((ZtTrack t) => t.id),
        <String>['t-c', 't-b', 't-a'],
      );
      expect(
        sortPlaylistTracks(tracks, PlaylistSortKey.duration, PlaylistSortDir.asc)
            .map((ZtTrack t) => t.id),
        <String>['t-c', 't-b', 't-a'],
      );
      expect(
        sortPlaylistTracks(tracks, PlaylistSortKey.duration, PlaylistSortDir.desc)
            .map((ZtTrack t) => t.id),
        <String>['t-a', 't-b', 't-c'],
      );
      // 相同键值保持原索引顺序（DEV playlistIndex 兜底）。
      const ZtTrack dup = ZtTrack(
        id: 't-dup',
        title: 'Alpha',
        artist: '甲歌手',
        album: '专辑一',
        duration: '4:00',
        coverColors: _cover,
        coverLabel: 'A',
      );
      final List<ZtTrack> withDup = <ZtTrack>[_trackA, _trackB, dup];
      expect(
        sortPlaylistTracks(withDup, PlaylistSortKey.title, PlaylistSortDir.asc)
            .map((ZtTrack t) => t.id),
        <String>['t-a', 't-dup', 't-b'],
      );
    });

    test('playlistDurationSeconds 解析 m:ss，坏值按 0', () {
      expect(playlistDurationSeconds('3:00'), 180);
      expect(playlistDurationSeconds('10:00'), 600);
      expect(playlistDurationSeconds(''), 0);
      expect(playlistDurationSeconds('bad'), 0);
    });

    test('filterPlaylistTracks 只搜曲名 / 歌手 / 专辑，大小写无关', () {
      final List<ZtTrack> tracks = <ZtTrack>[_trackB, _trackA, _trackC];
      expect(
        filterPlaylistTracks(tracks, 'alpha').map((ZtTrack t) => t.id),
        <String>['t-a'],
      );
      expect(
        filterPlaylistTracks(tracks, '甲歌手').map((ZtTrack t) => t.id),
        <String>['t-a'],
      );
      expect(
        filterPlaylistTracks(tracks, '专辑二').map((ZtTrack t) => t.id),
        <String>['t-c'],
      );
      expect(
        filterPlaylistTracks(tracks, 'zzz').isEmpty,
        isTrue,
      );
      expect(filterPlaylistTracks(tracks, '  ').length, 3);
    });
  });

  group('歌单边界文案与 hero 播放态（playlist_copy）', () {
    test('playlistEmptyText 区分空歌单 / 局部匹配 / 无匹配', () {
      expect(playlistEmptyText(loadedCount: 0), '这个歌单还没有歌曲');
      expect(
        playlistEmptyText(loadedCount: 20, hasMore: true),
        '已加载的 20 首里没有匹配，继续下滑加载更多',
      );
      expect(
        playlistEmptyText(loadedCount: 20),
        '没有匹配的歌曲',
      );
    });

    test('playlistCountLabel 说明局部范围', () {
      expect(
        playlistCountLabel(visibleCount: 3, loadedCount: 10),
        '匹配 3 首，已加载 10 首',
      );
      expect(
        playlistCountLabel(visibleCount: 3, loadedCount: 10, hasMore: true),
        '匹配 3 首，已加载 10 首，还有未加载的歌曲',
      );
    });

    test('playlistHeroPlayback 对照 DEV heroPlayback', () {
      final PlaylistHeroPlayback idle = playlistHeroPlayback(
        containsCurrentTrack: false,
        playing: false,
        visibleCount: 3,
      );
      expect(idle.toggle, isFalse);
      expect(idle.pressed, isFalse);
      expect(idle.label, '播放全部');
      expect(idle.disabled, isFalse);

      final PlaylistHeroPlayback compactIdle = playlistHeroPlayback(
        containsCurrentTrack: false,
        playing: false,
        visibleCount: 3,
        compact: true,
      );
      expect(compactIdle.label, '播放');

      // 当前曲目属于本歌单：即使暂停中也走 toggle，文案回到 idle。
      final PlaylistHeroPlayback pausedInPlaylist = playlistHeroPlayback(
        containsCurrentTrack: true,
        playing: false,
        visibleCount: 0,
      );
      expect(pausedInPlaylist.toggle, isTrue);
      expect(pausedInPlaylist.pressed, isFalse);
      expect(pausedInPlaylist.label, '播放全部');
      expect(pausedInPlaylist.disabled, isFalse);

      final PlaylistHeroPlayback playingInPlaylist = playlistHeroPlayback(
        containsCurrentTrack: true,
        playing: true,
        visibleCount: 3,
      );
      expect(playingInPlaylist.pressed, isTrue);
      expect(playingInPlaylist.label, '暂停');

      final PlaylistHeroPlayback emptyIdle = playlistHeroPlayback(
        containsCurrentTrack: false,
        playing: true,
        visibleCount: 0,
      );
      expect(emptyIdle.disabled, isTrue);
    });
  });

  group('PlaylistStatus DEV 对齐', () {
    testWidgets('loading 使用 DEV 默认主副标题', (tester) async {
      await tester.pumpWidget(_wrap(
        const PlaylistStatus(kind: PlaylistStatusKind.loading),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('正在打开歌单'), findsOneWidget);
      expect(find.text('同步封面、介绍与歌曲信息'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('waiting 是紧凑条文案', (tester) async {
      await tester.pumpWidget(_wrap(
        const PlaylistStatus(kind: PlaylistStatusKind.waiting),
      ));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('正在准备歌曲列表'), findsOneWidget);
      expect(find.text('歌单信息已就绪'), findsOneWidget);
    });

    testWidgets('error 支持 返回 / 重新登录 / 重试 三个动作', (tester) async {
      int back = 0;
      int login = 0;
      int retry = 0;
      await tester.pumpWidget(_wrap(PlaylistStatus(
        kind: PlaylistStatusKind.error,
        message: '歌单打开失败',
        onBack: () => back += 1,
        onOpenLogin: () => login += 1,
        onRetry: () => retry += 1,
      )));
      await tester.pump();

      expect(find.text('重新登录'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.text('返回'), findsOneWidget);

      await tester.tap(find.text('重新登录'));
      await tester.pump();
      await tester.tap(find.text('重试'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('返回'));
      await tester.pump();

      expect(login, 1);
      expect(retry, 1);
      expect(back, 1);
    });

    testWidgets('empty 带 onBack 时出现返回按钮', (tester) async {
      int back = 0;
      await tester.pumpWidget(_wrap(PlaylistStatus(
        kind: PlaylistStatusKind.empty,
        onBack: () => back += 1,
      )));
      await tester.pumpAndSettle();
      expect(find.text('没有找到详情信息'), findsOneWidget);
      await tester.tap(find.text('返回'));
      await tester.pump();
      expect(back, 1);
    });
  });

  group('PlaylistToolbar DEV 对齐', () {
    testWidgets('桌面：排序下拉 + 方向胶囊 + 计数', (tester) async {
      _useWideViewport(tester);
      PlaylistSortKey? picked;
      int flips = 0;
      await tester.pumpWidget(_wrap(SizedBox(
        width: 900,
        child: PlaylistToolbar(
          trackCount: 3,
          visibleCount: 2,
          sort: PlaylistSortKey.added,
          direction: PlaylistSortDir.desc,
          countLabel: '匹配 2 首，已加载 3 首',
          onPickSort: (PlaylistSortKey key) => picked = key,
          onFlipDirection: () => flips += 1,
        ),
      )));

      expect(find.text('加入时间'), findsOneWidget);
      expect(find.text('最新优先'), findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);

      await tester.tap(find.text('加入时间'));
      await tester.pumpAndSettle();
      expect(find.text('歌曲'), findsOneWidget);
      expect(find.text('歌手'), findsOneWidget);
      expect(find.text('时长'), findsOneWidget);

      await tester.tap(find.text('歌曲'));
      await tester.pumpAndSettle();
      expect(picked, PlaylistSortKey.title);

      await tester.tap(find.text('最新优先'));
      await tester.pump();
      expect(flips, 1);
    });

    testWidgets('等待曲目时计数显示「正在加载歌曲…」', (tester) async {
      _useWideViewport(tester);
      await tester.pumpWidget(_wrap(SizedBox(
        width: 900,
        child: const PlaylistToolbar(
          trackCount: 0,
          waiting: true,
          sort: PlaylistSortKey.added,
          direction: PlaylistSortDir.desc,
        ),
      )));
      expect(find.text('正在加载歌曲…'), findsOneWidget);
    });

    testWidgets('手持端：排序入口打开底部面板', (tester) async {
      _useWideViewport(tester);
      int opened = 0;
      await tester.pumpWidget(_wrap(SizedBox(
        width: 420,
        child: PlaylistToolbar(
          trackCount: 3,
          sort: PlaylistSortKey.title,
          direction: PlaylistSortDir.asc,
          mobile: true,
          onOpenSortSheet: () => opened += 1,
        ),
      )));
      expect(find.text('歌曲'), findsOneWidget);
      expect(find.text('A 到 Z'), findsOneWidget);
      await tester.tap(find.text('歌曲'));
      await tester.pump();
      expect(opened, 1);
    });

    testWidgets('保留实验壳工具行：编辑 / 添加歌曲 / 多选 / 删除', (tester) async {
      _useWideViewport(tester);
      await tester.pumpWidget(_wrap(SizedBox(
        width: 900,
        child: PlaylistToolbar(
          trackCount: 3,
          selecting: true,
          onEdit: () {},
          onAddSongs: () {},
          onSelectMode: (_) {},
          onDelete: () {},
        ),
      )));
      expect(find.text('编辑'), findsOneWidget);
      expect(find.text('添加歌曲'), findsOneWidget);
      expect(find.text('完成'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
    });
  });

  group('PlaylistSortSheet 手持端底部排序面板', () {
    testWidgets('展示四个排序键与升降序，改动即时回调并「完成」关闭', (tester) async {
      _useTallViewport(tester);
      PlaylistSortKey? picked;
      PlaylistSortDir? pickedDir;
      await tester.pumpWidget(_wrap(Builder(
        builder: (BuildContext context) => Center(
          child: TextButton(
            onPressed: () {
              showPlaylistSortSheet(
                context,
                sort: PlaylistSortKey.added,
                direction: PlaylistSortDir.desc,
                onSort: (PlaylistSortKey key) => picked = key,
                onDirection: (PlaylistSortDir dir) => pickedDir = dir,
              );
            },
            child: const Text('打开排序'),
          ),
        ),
      )));

      await tester.tap(find.text('打开排序'));
      await tester.pumpAndSettle();

      expect(find.text('歌曲排序'), findsOneWidget);
      expect(find.text('完成'), findsOneWidget);
      expect(find.text('加入时间'), findsOneWidget);
      expect(find.text('歌曲'), findsOneWidget);
      expect(find.text('歌手'), findsOneWidget);
      expect(find.text('时长'), findsOneWidget);
      expect(find.text('↑ 升序'), findsOneWidget);
      expect(find.text('↓ 降序'), findsOneWidget);

      await tester.tap(find.text('歌手'));
      await tester.pump();
      expect(picked, PlaylistSortKey.artist);

      await tester.tap(find.text('↑ 升序'));
      await tester.pump();
      expect(pickedDir, PlaylistSortDir.asc);

      await tester.tap(find.text('完成'));
      await tester.pumpAndSettle();
      expect(find.text('歌曲排序'), findsNothing);
    });
  });

  group('PlaylistTrackTable 边界', () {
    testWidgets('空列表渲染 emptyText 一行', (tester) async {
      await tester.pumpWidget(_wrap(const PlaylistTrackTable(
        tracks: <ZtTrack>[],
        emptyText: '这个歌单还没有歌曲',
      )));
      expect(find.text('这个歌单还没有歌曲'), findsOneWidget);
    });

    testWidgets('骨架模式渲染 10 行骨架且不可交互', (tester) async {
      _useTallViewport(tester);
      await tester.pumpWidget(_wrap(const PlaylistTrackTable(
        tracks: <ZtTrack>[],
        skeleton: true,
      )));
      expect(find.bySemanticsLabel('加载详情歌曲'), findsOneWidget);
      final Finder rows = find.byWidgetPredicate(
        (Widget widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith('skeleton-row-'),
      );
      expect(rows, findsNWidgets(10));
    });

    testWidgets('缺失歌手 / 专辑 / 时长显示占位符', (tester) async {
      _useTallViewport(tester);
      const ZtTrack missing = ZtTrack(
        id: 't-missing',
        title: '信息缺失',
        artist: '   ',
        album: '',
        duration: '',
        coverColors: _cover,
        coverLabel: '缺',
      );
      await tester.pumpWidget(_wrap(const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: PlaylistTrackTable(tracks: <ZtTrack>[missing]),
          ),
        ),
      )));
      expect(find.text('信息缺失'), findsOneWidget);
      expect(find.text('未知歌手'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(2));
    });

    testWidgets('行点击走 onTapTrack，更多按钮打开歌曲菜单', (tester) async {
      _useTallViewport(tester);
      ZtTrack? tapped;
      await tester.pumpWidget(_wrap(SizedBox(
        width: 900,
        child: PlaylistTrackTable(
          tracks: const <ZtTrack>[_trackA],
          onTapTrack: (ZtTrack track) => tapped = track,
        ),
      )));

      await tester.tap(find.text('Alpha'));
      await tester.pump();
      expect(tapped?.id, 't-a');

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('立即播放'), findsOneWidget);
    });
  });

  group('PlaylistPage 与 DEV 对齐', () {
    testWidgets('默认「加入时间 / 最新优先」，换键重置方向、点方向胶囊翻转', (tester) async {
      _useTallViewport(tester);
      await tester.pumpWidget(_wrap(
        const PlaylistPage(playlist: _sortPlaylist),
        overrides: <Override>[
          playlistServiceAvailableProvider.overrideWithValue(false),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.text('加入时间'), findsOneWidget);
      expect(find.text('最新优先'), findsOneWidget);
      expect(find.text('3 / 3'), findsOneWidget);
      // 加入时间排序 = 歌单原顺序。
      expect(_topOf(tester, 'Bravo') < _topOf(tester, 'Alpha'), isTrue);
      expect(_topOf(tester, 'Alpha') < _topOf(tester, 'Charlie'), isTrue);

      await tester.tap(find.text('加入时间'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('歌曲'));
      await tester.pumpAndSettle();
      // 换到「歌曲」按语义重置为升序。
      expect(find.text('A 到 Z'), findsOneWidget);
      expect(_topOf(tester, 'Alpha') < _topOf(tester, 'Bravo'), isTrue);
      expect(_topOf(tester, 'Bravo') < _topOf(tester, 'Charlie'), isTrue);

      await tester.tap(find.text('A 到 Z'));
      await tester.pumpAndSettle();
      expect(find.text('Z 到 A'), findsOneWidget);
      expect(_topOf(tester, 'Charlie') < _topOf(tester, 'Bravo'), isTrue);
      expect(_topOf(tester, 'Bravo') < _topOf(tester, 'Alpha'), isTrue);
    });

    testWidgets('搜索只过滤已加载曲目，无匹配时表内给出说明', (tester) async {
      _useTallViewport(tester);
      await tester.pumpWidget(_wrap(
        const PlaylistPage(playlist: _sortPlaylist),
        overrides: <Override>[
          playlistServiceAvailableProvider.overrideWithValue(false),
        ],
      ));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '甲歌手');
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Bravo'), findsNothing);
      expect(find.text('Charlie'), findsNothing);
      expect(find.text('1 / 3'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的歌曲'), findsOneWidget);
      expect(find.text('0 / 3'), findsOneWidget);
    });

    testWidgets('空歌单不隐藏工具栏，表内显示「这个歌单还没有歌曲」', (tester) async {
      _useTallViewport(tester);
      await tester.pumpWidget(_wrap(
        const PlaylistPage(playlist: _emptyPlaylist),
        overrides: <Override>[
          playlistServiceAvailableProvider.overrideWithValue(false),
        ],
      ));
      await tester.pumpAndSettle();

      expect(find.text('空歌单'), findsOneWidget);
      expect(find.text('加入时间'), findsOneWidget);
      expect(find.text('0 / 0'), findsOneWidget);
      expect(find.text('这个歌单还没有歌曲'), findsOneWidget);
      expect(find.text('没有找到详情信息'), findsNothing);
    });

    testWidgets('播放全部入列，播放中主按钮变暂停；点行从该首起播整张可见列表',
        (tester) async {
      _useTallViewport(tester);
      await tester.pumpWidget(_wrap(
        const PlaylistPage(playlist: _sortPlaylist),
        overrides: <Override>[
          playlistServiceAvailableProvider.overrideWithValue(false),
        ],
      ));
      await tester.pumpAndSettle();

      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.byType(PlaylistPage)));

      await tester.tap(find.text('播放全部'));
      await tester.pump();
      expect(container.read(playerProvider).track.id, 't-b');
      expect(container.read(playerProvider).playing, isTrue);
      expect(find.text('暂停'), findsOneWidget);

      await tester.tap(find.text('暂停'));
      await tester.pump();
      expect(container.read(playerProvider).playing, isFalse);
      expect(find.text('播放全部'), findsOneWidget);

      await tester.tap(find.text('Charlie'));
      await tester.pump();
      expect(container.read(playerProvider).track.id, 't-c');
      expect(
        container
            .read(playerProvider)
            .queue
            .map((ZtTrack t) => t.id)
            .toList(),
        <String>['t-b', 't-a', 't-c'],
      );
    });
  });
}
