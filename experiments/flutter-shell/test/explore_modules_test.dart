import 'dart:convert' show jsonEncode;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart';
import 'package:zt_flutter_exp/src/api/netease_mapper.dart' show ZtAlbum;
import 'package:zt_flutter_exp/src/api/ncm_client.dart';
import 'package:zt_flutter_exp/src/features/explore/discover_modules.dart';
import 'package:zt_flutter_exp/src/features/social/preview_card.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/explore_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/feed_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/widgets/pressable.dart';

const _colors = <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)];

void _useViewport(WidgetTester tester, double width, double height) {
  final Size originalSize = tester.view.physicalSize;
  final double originalRatio = tester.view.devicePixelRatio;
  addTearDown(() {
    tester.view.physicalSize = originalSize;
    tester.view.devicePixelRatio = originalRatio;
  });
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, height);
}

ZtPlaylist _playlist(String id, String name) => ZtPlaylist(
      id: id,
      name: name,
      subtitle: '测试歌单',
      trackCount: 10,
      coverColors: _colors,
      coverLabel: name.substring(0, 1),
      tracks: const <ZtTrack>[],
    );

ZtAlbum _album(int index) => ZtAlbum(
      id: 'album-$index',
      name: '专辑 $index',
      artist: '歌手 $index',
      coverColors: _colors,
      coverLabel: '专',
    );

ZtToplist _chart(int index, String name) => ZtToplist(
      id: 'chart-$index',
      name: name,
      updateFrequency: '每日更新',
    );

Widget _wrapModule(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    ),
  );
}

Widget _wrapPage(Widget child, {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: Scaffold(body: child),
    ),
  );
}

Map<String, dynamic> _coreOk(Object body) => <String, dynamic>{
      'ok': true,
      'status': 200,
      'body': jsonEncode(body),
      'cookie': null,
      'error': null,
    };

Map<String, dynamic> _handleBackend(Map<String, dynamic> request) {
  final String endpoint = request['endpoint'] as String? ?? '';
  switch (endpoint) {
    case '/personalized':
      return _coreOk(<String, dynamic>{
        'code': 200,
        'result': <Object?>[
          <String, dynamic>{'id': 11, 'name': '真实歌单甲', 'trackCount': 3},
          <String, dynamic>{'id': 12, 'name': '真实歌单乙', 'trackCount': 4},
        ],
      });
    case '/recommend/songs':
      return _coreOk(<String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'dailySongs': <Object?>[
            <String, dynamic>{
              'id': 201,
              'name': '真实推荐曲',
              'ar': <Object?>[
                <String, dynamic>{'name': '测试歌手'},
              ],
              'al': <String, dynamic>{'name': '测试专辑'},
              'dt': 210000,
            },
          ],
        },
      });
    case '/album/newest':
      return _coreOk(<String, dynamic>{
        'code': 200,
        'albums': <Object?>[
          <String, dynamic>{
            'id': 901,
            'name': '真实新碟',
            'artist': <String, dynamic>{'name': '歌手甲'},
            'picUrl': 'https://example.test/album.jpg',
          },
        ],
      });
    case '/toplist':
      return _coreOk(<String, dynamic>{
        'code': 200,
        'list': <Object?>[
          <String, dynamic>{
            'id': 19723756,
            'name': '热歌榜',
            'updateFrequency': '每小时更新',
          },
          <String, dynamic>{
            'id': 3779629,
            'name': '新歌榜',
            'updateFrequency': '每日更新',
          },
        ],
      });
    default:
      return _coreOk(<String, dynamic>{'code': 200});
  }
}

void main() {
  testWidgets('推荐歌单：雷达/推荐分栏切换、最多 6 张、打开与播放回调', (tester) async {
    _useViewport(tester, 1200, 900);
    final List<ZtPlaylist> recommended = <ZtPlaylist>[
      for (var i = 1; i <= 8; i++) _playlist('p$i', '推荐歌单$i'),
    ];
    ZtPlaylist? opened;
    ZtPlaylist? played;

    await tester.pumpWidget(_wrapModule(
      RecommendedPlaylistsModule(
        playlists: recommended,
        onOpen: (ZtPlaylist playlist) => opened = playlist,
        onPlay: (ZtPlaylist playlist) => played = playlist,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('雷达歌单'), findsOneWidget);
    expect(find.text('推荐歌单'), findsOneWidget);
    expect(find.text('晨间雷达'), findsOneWidget);
    expect(find.text('推荐歌单1'), findsNothing);

    await tester.tap(find.text('推荐歌单'));
    await tester.pumpAndSettle();
    expect(find.text('推荐歌单1'), findsOneWidget);
    expect(find.text('推荐歌单6'), findsOneWidget);
    expect(find.text('推荐歌单7'), findsNothing);

    await tester.tap(find.text('推荐歌单1'));
    await tester.pump();
    expect(opened?.id, 'p1');

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final Finder card = find.ancestor(
        of: find.text('推荐歌单1'), matching: find.byType(PreviewCard));
    await mouse.moveTo(tester.getCenter(card));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('播放 推荐歌单1'));
    await tester.pump();
    expect(played?.id, 'p1');
  });

  testWidgets('推荐歌单：首载显示 6 个骨架，显式空分栏加载完整块隐藏', (tester) async {
    _useViewport(tester, 1200, 900);
    await tester.pumpWidget(_wrapModule(
      const RecommendedPlaylistsModule(
          playlists: <ZtPlaylist>[], loading: true),
    ));
    await tester.pump();
    expect(find.text('雷达歌单'), findsOneWidget);
    expect(find.text('推荐歌单'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('recommend-skeleton-0')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('recommend-skeleton-5')),
        findsOneWidget);
    expect(find.text('晨间雷达'), findsNothing);
    expect(find.byType(PreviewCard), findsNothing);

    await tester.pumpWidget(_wrapModule(
      const RecommendedPlaylistsModule(
        tabs: <ZtPlaylistTab>[
          ZtPlaylistTab(key: 'primary', title: '推荐歌单'),
        ],
      ),
    ));
    await tester.pump();
    expect(find.text('推荐歌单'), findsNothing);
    expect(find.byType(PreviewCard), findsNothing);
  });

  testWidgets('本周新发行：每页 6 张、翻页分页器与打开回调', (tester) async {
    _useViewport(tester, 1200, 900);
    final List<ZtAlbum> albums = <ZtAlbum>[
      for (var i = 1; i <= 8; i++) _album(i),
    ];
    ZtAlbum? opened;

    await tester.pumpWidget(_wrapModule(
      NewAlbumsModule(
        albums: albums,
        onOpen: (ZtAlbum album) => opened = album,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('本周新发行'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('专辑 1'), findsOneWidget);
    expect(find.text('专辑 6'), findsOneWidget);
    expect(find.text('专辑 7'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('album-pager-next')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('专辑 1'), findsNothing);
    expect(find.text('专辑 7'), findsOneWidget);
    expect(find.text('专辑 8'), findsOneWidget);
    final ZtPressable nextButton = tester.widget<ZtPressable>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('album-pager-next')),
        matching: find.byType(ZtPressable),
      ),
    );
    expect(nextButton.onTap, isNull);

    await tester.tap(find.text('专辑 8'));
    await tester.pump();
    expect(opened?.id, 'album-8');
  });

  testWidgets('本周新发行：首载骨架，空列表隐藏整块', (tester) async {
    _useViewport(tester, 1200, 900);
    await tester.pumpWidget(_wrapModule(
      const NewAlbumsModule(albums: <ZtAlbum>[], loading: true),
    ));
    await tester.pump();
    expect(
        find.byKey(const ValueKey<String>('album-skeleton-0')), findsOneWidget);
    expect(
        find.byKey(const ValueKey<String>('album-skeleton-5')), findsOneWidget);

    await tester.pumpWidget(_wrapModule(
      const NewAlbumsModule(albums: <ZtAlbum>[]),
    ));
    await tester.pump();
    expect(find.text('本周新发行'), findsNothing);
    expect(find.byType(PreviewCard), findsNothing);
  });

  testWidgets('排行榜：6 个胶囊、全部展开/收起与打开回调', (tester) async {
    _useViewport(tester, 1200, 700);
    final List<ZtToplist> charts = <ZtToplist>[
      _chart(1, '热歌榜'),
      _chart(2, '新歌榜'),
      _chart(3, '飙升榜'),
      _chart(4, '原创榜'),
      _chart(5, '电音榜'),
      _chart(6, '说唱榜'),
      _chart(7, '欧美榜'),
      _chart(8, '韩语榜'),
    ];
    ZtToplist? opened;

    await tester.pumpWidget(_wrapModule(
      ToplistsModule(
        toplists: charts,
        onOpen: (ZtToplist chart) => opened = chart,
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('排行榜'), findsOneWidget);
    expect(find.text('热歌榜'), findsOneWidget);
    expect(find.text('说唱榜'), findsOneWidget);
    expect(find.text('欧美榜'), findsNothing);
    expect(find.text('全部 8 个'), findsOneWidget);

    await tester.tap(find.text('全部 8 个'));
    await tester.pumpAndSettle();
    expect(find.text('欧美榜'), findsOneWidget);
    expect(find.text('韩语榜'), findsOneWidget);
    expect(find.text('收起'), findsOneWidget);

    await tester.tap(find.text('韩语榜'));
    await tester.pump();
    expect(opened?.id, 'chart-8');

    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.text('欧美榜'), findsNothing);
    expect(find.text('全部 8 个'), findsOneWidget);
  });

  testWidgets('排行榜：骨架、失败重试与加载完为空隐藏', (tester) async {
    _useViewport(tester, 1200, 700);
    await tester.pumpWidget(_wrapModule(
      const ToplistsModule(toplists: <ZtToplist>[], loading: true),
    ));
    await tester.pump();
    expect(find.text('排行榜'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('toplist-skeleton-0')),
        findsOneWidget);
    expect(find.byKey(const ValueKey<String>('toplist-skeleton-5')),
        findsOneWidget);

    int retries = 0;
    await tester.pumpWidget(_wrapModule(
      ToplistsModule(
        toplists: const <ZtToplist>[],
        error: '网络错误',
        onRetry: () => retries++,
      ),
    ));
    await tester.pump();
    expect(find.text('榜单加载失败'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('toplist-retry')));
    await tester.pump();
    expect(retries, 1);

    await tester.pumpWidget(_wrapModule(
      const ToplistsModule(toplists: <ZtToplist>[]),
    ));
    await tester.pump();
    expect(find.text('排行榜'), findsNothing);
    expect(find.text('榜单加载失败'), findsNothing);
  });

  testWidgets('发现页按 DEV 顺序装配模块，不渲染主页的本周收听/好友在听', (tester) async {
    _useViewport(tester, 1200, 5000);
    await tester.pumpWidget(_wrapPage(
      const ExplorePage(),
      overrides: <Override>[
        feedServiceAvailableProvider.overrideWithValue(false),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('本周收听'), findsNothing);
    expect(find.text('好友在听'), findsNothing);
    expect(find.text('雷达歌单'), findsOneWidget);
    expect(find.text('推荐歌单'), findsOneWidget);
    expect(find.text('本周新发行'), findsOneWidget);
    expect(find.text('排行榜'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('全部 8 个'), findsOneWidget);

    const List<String> titles = <String>[
      '专属歌单',
      '多元旋律之旅',
      '雷达歌单',
      '本周新发行',
      '排行榜',
    ];
    double? previous;
    for (final String title in titles) {
      final double y = tester.getTopLeft(find.text(title)).dy;
      if (previous != null) expect(y, greaterThan(previous));
      previous = y;
    }
  });

  testWidgets('发现页真实数据：分栏/新碟/榜单加载，宿主打开回调保持且不写 provider', (tester) async {
    _useViewport(tester, 1200, 5000);
    ZtPlaylist? openedPlaylist;
    ZtAlbum? openedAlbum;
    final MusicService service = MusicService(
      client: NcmClient(
        transport: ApiTransport(coreRequest: _handleBackend),
        clock: () => DateTime.fromMillisecondsSinceEpoch(1700000000000),
      ),
    );

    await tester.pumpWidget(_wrapPage(
      ExplorePage(
        onOpenPlaylist: (ZtPlaylist playlist) => openedPlaylist = playlist,
        onOpenAlbum: (ZtAlbum album) => openedAlbum = album,
      ),
      overrides: <Override>[
        feedServiceAvailableProvider.overrideWithValue(true),
        musicServiceProvider.overrideWithValue(service),
      ],
    ));
    await tester.pumpAndSettle();

    expect(find.text('真实歌单甲'), findsOneWidget);
    expect(find.text('真实歌单乙'), findsNothing);
    await tester.tap(find.text('推荐歌单'));
    await tester.pumpAndSettle();
    expect(find.text('真实歌单乙'), findsOneWidget);
    await tester.tap(find.text('真实歌单乙'));
    await tester.pump();
    expect(openedPlaylist?.id, '12');
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(ExplorePage)));
    expect(container.read(openedPlaylistProvider), isNull);

    expect(find.text('真实新碟'), findsOneWidget);
    await tester.tap(find.text('真实新碟'));
    await tester.pump();
    expect(openedAlbum?.id, '901');

    expect(find.text('热歌榜'), findsOneWidget);
    expect(find.text('新歌榜'), findsOneWidget);
    expect(find.text('榜单加载失败'), findsNothing);
    await tester.tap(find.text('热歌榜'));
    await tester.pump();
    expect(openedPlaylist?.id, '19723756');
    expect(openedPlaylist?.name, '热歌榜');
  });
}
