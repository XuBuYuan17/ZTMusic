import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart';
import 'package:zt_flutter_exp/src/api/ncm_client.dart';
import 'package:zt_flutter_exp/src/api/netease_mapper.dart';
import 'package:zt_flutter_exp/src/features/details/album_detail_page.dart';
import 'package:zt_flutter_exp/src/features/details/artist_detail_page.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_hero.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/detail_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

const ZtTrack _realAlbumTrackOne = ZtTrack(
  id: 'real-album-track-1',
  title: '真实曲目一',
  artist: '真实歌手甲',
  album: '真实专辑',
  duration: '3:21',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '真',
);

const ZtTrack _realAlbumTrackTwo = ZtTrack(
  id: 'real-album-track-2',
  title: '真实曲目二',
  artist: '真实歌手乙',
  album: '真实专辑',
  duration: '4:02',
  coverColors: <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '实',
);

const ZtAlbum _realAlbum = ZtAlbum(
  id: 'real-album-1',
  name: '真实专辑',
  artist: '真实歌手',
  coverColors: <Color>[Color(0xFF2FA27A), Color(0xFF12372C)],
  coverLabel: '真',
  releaseDate: '2024-05-01',
  trackCount: 2,
  description: '这是真实专辑的简介文本。',
  company: '真实唱片',
  tracks: <ZtTrack>[_realAlbumTrackOne, _realAlbumTrackTwo],
);

const ZtTrack _realHotTrackOne = ZtTrack(
  id: 'real-hot-track-1',
  title: '热门曲目一',
  artist: '真实歌手',
  album: '真实作品集',
  duration: '3:33',
  coverColors: <Color>[Color(0xFF2FA27A), Color(0xFF12372C)],
  coverLabel: '热',
);

const ZtTrack _realHotTrackTwo = ZtTrack(
  id: 'real-hot-track-2',
  title: '热门曲目二',
  artist: '真实歌手',
  album: '真实作品集',
  duration: '4:12',
  coverColors: <Color>[Color(0xFFF0B77A), Color(0xFF6B3B1E)],
  coverLabel: '门',
);

const ZtAlbum _realArtistAlbum = ZtAlbum(
  id: 'real-album-9',
  name: '真实作品集',
  artist: '真实歌手',
  coverColors: <Color>[Color(0xFF2FA27A), Color(0xFF12372C)],
  coverLabel: '作',
  releaseDate: '2024-05-01',
  trackCount: 9,
);

const ZtArtistDetail _realArtist = ZtArtistDetail(
  id: 'real-artist-1',
  name: '真实歌手',
  alias: '别名甲',
  description: '这是真实歌手的简介文本。',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '真',
  fans: 126000,
  songCount: 27,
  albumCount: 3,
  hotSongs: <ZtTrack>[_realHotTrackOne, _realHotTrackTwo],
  albums: <ZtAlbum>[_realArtistAlbum],
);

/// 假核心：按调用顺序回灌预置响应（用尽后重复最后一条）。
class _FakeCore {
  _FakeCore(this.responses);

  final List<Map<String, dynamic>> responses;
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];

  Map<String, dynamic> handle(Map<String, dynamic> request) {
    requests.add(request);
    final int index = requests.length - 1;
    return index < responses.length ? responses[index] : responses.last;
  }
}

Map<String, dynamic> _coreResponse(String body) {
  return <String, dynamic>{
    'ok': true,
    'status': 200,
    'body': body,
    'cookie': null,
    'error': null,
  };
}

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

typedef _AlbumHandler = Future<ServiceResult<ZtAlbum>> Function(String id);
typedef _ArtistHandler = Future<ServiceResult<ZtArtistDetail>> Function(String id);

/// 假 MusicService：只覆写 albumDetail / artistDetail，记录请求的 id。
class _FakeMusicService extends MusicService {
  _FakeMusicService({this.onAlbum, this.onArtist})
      : super(coreRequest: _unusedCoreRequest);

  final _AlbumHandler? onAlbum;
  final _ArtistHandler? onArtist;
  final List<String> albumIds = <String>[];
  final List<String> artistIds = <String>[];

  @override
  Future<ServiceResult<ZtAlbum>> albumDetail(String id) {
    albumIds.add(id);
    final _AlbumHandler? handler = onAlbum;
    if (handler == null) {
      return Future<ServiceResult<ZtAlbum>>.value(
          const ServiceResult<ZtAlbum>.fail('未配置 album'));
    }
    return handler(id);
  }

  @override
  Future<ServiceResult<ZtArtistDetail>> artistDetail(String id) {
    artistIds.add(id);
    final _ArtistHandler? handler = onArtist;
    if (handler == null) {
      return Future<ServiceResult<ZtArtistDetail>>.value(
          const ServiceResult<ZtArtistDetail>.fail('未配置 artist'));
    }
    return handler(id);
  }
}

List<Override> _overrides({required bool available, MusicService? service}) {
  return <Override>[
    detailsServiceAvailableProvider.overrideWithValue(available),
    if (service != null) musicServiceProvider.overrideWithValue(service),
  ];
}

Widget _wrap(List<Override> overrides, Widget page) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: Scaffold(body: page),
    ),
  );
}

/// SnackBar 自带 2s 计时器，收尾要把它跑完，否则测试会留下挂起计时器。
Future<void> _drainSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
  expect(find.byType(SnackBar), findsNothing);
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

void main() {
  testWidgets('服务不可用时专辑与歌手页渲染演示数据且不调用接口', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService();
    final List<Override> overrides =
        _overrides(available: false, service: fake);

    await tester.pumpWidget(_wrap(overrides, const AlbumDetailPage()));
    await tester.pumpAndSettle();

    expect(fake.albumIds, isEmpty);
    expect(find.text('专辑'), findsOneWidget);
    expect(find.text('夜航'), findsWidgets);
    expect(find.text('灯下白'), findsOneWidget);
    expect(find.text('曲目列表 8 首'), findsOneWidget);
    expect(find.text('发行 2025-11-28'), findsOneWidget);
    expect(find.text('8 首曲目'), findsOneWidget);
    expect(find.textContaining('专辑详情加载失败'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // 报头走歌单同款 PlaylistHero：标题在 hero 上，次级按钮是随机播放 + 收藏。
    final PlaylistHero demoAlbumHero =
        tester.widget<PlaylistHero>(find.byType(PlaylistHero));
    expect(demoAlbumHero.title, '夜航');
    expect(demoAlbumHero.detailType, '专辑');
    expect(demoAlbumHero.description, isNull);
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.text('随机播放'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
    await tester.tap(find.text('收藏'));
    await tester.pumpAndSettle();
    expect(find.text('已收藏'), findsOneWidget);
    expect(find.textContaining('已收藏《夜航》（演示）'), findsOneWidget);
    await _drainSnackBar(tester);
    await tester.tap(find.text('已收藏'));
    await tester.pumpAndSettle();
    expect(find.text('收藏'), findsOneWidget);
    expect(find.textContaining('已取消收藏（演示）'), findsOneWidget);
    await _drainSnackBar(tester);

    final ProviderContainer albumContainer = ProviderScope.containerOf(
        tester.element(find.byType(AlbumDetailPage)));
    expect(albumContainer.read(albumDetailProvider).id, isNull);
    expect(albumContainer.read(albumDetailProvider).loaded, isFalse);

    await tester.pumpWidget(_wrap(overrides, const ArtistDetailPage()));
    await tester.pumpAndSettle();

    expect(fake.artistIds, isEmpty);
    expect(find.text('艺人档案'), findsOneWidget);
    expect(find.text('林间信'), findsWidgets);
    expect(find.text('12.6万 粉丝'), findsOneWidget);
    expect(find.text('28 单曲'), findsOneWidget);
    expect(find.text('4 专辑'), findsOneWidget);
    expect(find.text('热门歌曲 5 首'), findsOneWidget);
    expect(find.text('灯下白'), findsOneWidget);
    expect(find.textContaining('歌手详情加载失败'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // 歌手报头是原版 ArtistPage 的形态：圆形头像、加大标题、无随机播放、只有关注。
    final PlaylistHero demoArtistHero =
        tester.widget<PlaylistHero>(find.byType(PlaylistHero));
    expect(demoArtistHero.title, '林间信');
    expect(demoArtistHero.detailType, '艺人档案');
    expect(demoArtistHero.circularCover, isTrue);
    expect(demoArtistHero.metaSeparator, isFalse);
    expect(demoArtistHero.showShuffle, isFalse);
    expect(demoArtistHero.titleSize, isNotNull);
    expect(find.text('播放热门歌曲'), findsOneWidget);
    expect(find.text('关注'), findsOneWidget);
    await tester.tap(find.text('关注'));
    await tester.pumpAndSettle();
    expect(find.text('已关注'), findsOneWidget);
    expect(find.textContaining('已关注 林间信（演示）'), findsOneWidget);
    await _drainSnackBar(tester);

    final ProviderContainer artistContainer = ProviderScope.containerOf(
        tester.element(find.byType(ArtistDetailPage)));
    expect(artistContainer.read(artistDetailProvider).id, isNull);
    expect(artistContainer.read(artistDetailProvider).loaded, isFalse);
  });

  testWidgets('服务可用时专辑页按 albumId 拉取真实专辑并替换标题与曲目', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onAlbum: (String id) async =>
          const ServiceResult<ZtAlbum>.ok(_realAlbum),
    );

    await tester.pumpWidget(
      _wrap(_overrides(available: true, service: fake),
          const AlbumDetailPage(albumId: 'real-album-1')),
    );
    await tester.pumpAndSettle();

    expect(fake.albumIds, <String>['real-album-1']);
    // 专辑名同时出现在报头标题与曲目行的专辑列，所以按整段文本命中多处。
    expect(find.text('真实专辑'), findsWidgets);
    expect(
      tester.widget<PlaylistHero>(find.byType(PlaylistHero)).title,
      '真实专辑',
    );
    expect(find.text('夜航'), findsNothing);
    expect(find.text('灯下白'), findsNothing);
    expect(find.text('真实曲目一'), findsOneWidget);
    expect(find.text('真实曲目二'), findsOneWidget);
    expect(find.text('发行 2024-05-01'), findsOneWidget);
    expect(find.text('2 首曲目'), findsOneWidget);
    expect(find.text('曲目列表 2 首'), findsOneWidget);
    expect(find.textContaining('专辑详情加载失败'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(AlbumDetailPage)));
    expect(container.read(albumDetailProvider).id, 'real-album-1');
    expect(container.read(albumDetailProvider).loaded, isTrue);
    expect(container.read(albumDetailProvider).error, isNull);
    expect(container.read(albumDetailProvider).album?.name, '真实专辑');
    expect(container.read(albumDetailProvider).album?.tracks.length, 2);

    // 切到「简介」标签：真实简介与发行公司替换演示文案。
    await tester.tap(find.text('简介'));
    await tester.pumpAndSettle();
    expect(find.textContaining('这是真实专辑的简介文本'), findsOneWidget);
    expect(find.text('真实唱片'), findsOneWidget);
    expect(find.textContaining('《夜航》是林间信的第四张录音室专辑'), findsNothing);
  });

  testWidgets('服务可用时歌手页按 artistId 拉取真实歌手与热门歌曲', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onArtist: (String id) async =>
          const ServiceResult<ZtArtistDetail>.ok(_realArtist),
    );

    await tester.pumpWidget(
      _wrap(_overrides(available: true, service: fake),
          const ArtistDetailPage(artistId: 'real-artist-1')),
    );
    await tester.pumpAndSettle();

    expect(fake.artistIds, <String>['real-artist-1']);
    expect(find.text('真实歌手'), findsWidgets);
    expect(
      tester.widget<PlaylistHero>(find.byType(PlaylistHero)).title,
      '真实歌手',
    );
    expect(find.text('林间信'), findsNothing);
    expect(find.text('12.6万 粉丝'), findsOneWidget);
    expect(find.text('27 单曲'), findsOneWidget);
    expect(find.text('3 专辑'), findsOneWidget);
    expect(find.text('热门歌曲 2 首'), findsOneWidget);
    expect(find.text('热门曲目一'), findsOneWidget);
    expect(find.text('热门曲目二'), findsOneWidget);
    expect(find.text('灯下白'), findsNothing);
    expect(find.textContaining('歌手详情加载失败'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(ArtistDetailPage)));
    expect(container.read(artistDetailProvider).id, 'real-artist-1');
    expect(container.read(artistDetailProvider).loaded, isTrue);
    expect(container.read(artistDetailProvider).error, isNull);
    expect(container.read(artistDetailProvider).artist?.name, '真实歌手');
    expect(container.read(artistDetailProvider).artist?.hotSongs.length, 2);

    // 「专辑」标签：真实专辑网格替换演示四张专辑。
    await tester.tap(find.text('专辑').last);
    await tester.pumpAndSettle();
    expect(find.text('专辑作品 1 张'), findsOneWidget);
    expect(find.text('真实作品集'), findsOneWidget);
    expect(find.text('2024-05-01 · 9 首'), findsOneWidget);
    expect(find.text('雾中来信'), findsNothing);
    expect(find.text('山海之间'), findsNothing);

    // 「简介」标签：真实简介替换演示文案。
    await tester.tap(find.text('简介'));
    await tester.pumpAndSettle();
    expect(find.textContaining('这是真实歌手的简介文本'), findsOneWidget);
    expect(find.textContaining('独立音乐人'), findsNothing);
  });

  testWidgets('专辑加载中显示 loading 状态条，完成后替换为真实专辑', (tester) async {
    _useTallViewport(tester);
    final Completer<ServiceResult<ZtAlbum>> completer =
        Completer<ServiceResult<ZtAlbum>>();
    final fake = _FakeMusicService(onAlbum: (String id) => completer.future);

    await tester.pumpWidget(
      _wrap(_overrides(available: true, service: fake),
          const AlbumDetailPage(albumId: 'real-album-1')),
    );
    await tester.pump();

    expect(fake.albumIds, <String>['real-album-1']);
    expect(find.text('正在加载专辑详情'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('曲目列表 8 首'), findsNothing);
    expect(find.text('真实曲目一'), findsNothing);

    completer.complete(const ServiceResult<ZtAlbum>.ok(_realAlbum));
    await tester.pumpAndSettle();

    expect(find.text('正在加载专辑详情'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('真实专辑'), findsWidgets);
    expect(
      tester.widget<PlaylistHero>(find.byType(PlaylistHero)).title,
      '真实专辑',
    );
    expect(find.text('真实曲目一'), findsOneWidget);
    expect(find.text('夜航'), findsNothing);
  });

  testWidgets('专辑接口失败时按演示 id 回退演示并展示失败提示', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onAlbum: (String id) async =>
          const ServiceResult<ZtAlbum>.fail('网络超时'),
    );

    await tester.pumpWidget(
      _wrap(_overrides(available: true, service: fake), const AlbumDetailPage()),
    );
    await tester.pumpAndSettle();

    expect(fake.albumIds, <String>[kDemoAlbumId]);
    expect(find.text('夜航'), findsWidgets);
    expect(find.text('灯下白'), findsOneWidget);
    expect(find.text('真实专辑'), findsNothing);
    expect(find.textContaining('专辑详情加载失败，显示演示数据'), findsOneWidget);
    expect(find.textContaining('网络超时'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('播放全部'), findsOneWidget);

    final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(AlbumDetailPage)));
    expect(container.read(albumDetailProvider).loaded, isTrue);
    expect(container.read(albumDetailProvider).error, '网络超时');
    expect(container.read(albumDetailProvider).album, isNull);
  });

  testWidgets('歌手接口失败时按演示 id 回退演示并展示失败提示', (tester) async {
    _useTallViewport(tester);
    final fake = _FakeMusicService(
      onArtist: (String id) async =>
          const ServiceResult<ZtArtistDetail>.fail('连接失败'),
    );

    await tester.pumpWidget(
      _wrap(_overrides(available: true, service: fake),
          const ArtistDetailPage()),
    );
    await tester.pumpAndSettle();

    expect(fake.artistIds, <String>[kDemoArtistId]);
    expect(find.text('林间信'), findsWidgets);
    expect(find.text('12.6万 粉丝'), findsOneWidget);
    expect(find.text('热门歌曲 5 首'), findsOneWidget);
    expect(find.textContaining('歌手详情加载失败，显示演示数据'), findsOneWidget);
    expect(find.textContaining('连接失败'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('播放热门歌曲'), findsOneWidget);

    final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(ArtistDetailPage)));
    expect(container.read(artistDetailProvider).loaded, isTrue);
    expect(container.read(artistDetailProvider).error, '连接失败');
    expect(container.read(artistDetailProvider).artist, isNull);
  });

  group('专辑 / 歌手映射', () {
    test('mapNeteaseAlbum 映射 /album 响应的 album 与 songs', () {
      final ZtAlbum? album = mapNeteaseAlbum(<String, dynamic>{
        'code': 200,
        'album': <String, dynamic>{
          'id': 123,
          'name': '测试专辑',
          'picUrl': 'https://p1.music.126.net/a.jpg',
          'artist': <String, dynamic>{'name': '测试歌手'},
          'publishTime': 1704067200000,
          'description': ' 专辑简介 ',
          'company': '测试唱片',
          'size': 1,
        },
        'songs': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 1,
            'name': '歌曲一',
            'dt': 210000,
            'ar': <Map<String, dynamic>>[
              <String, dynamic>{'name': '测试歌手'},
            ],
            'al': <String, dynamic>{'name': '测试专辑'},
          },
        ],
      });

      expect(album, isNotNull);
      expect(album!.id, '123');
      expect(album.name, '测试专辑');
      expect(album.artist, '测试歌手');
      expect(album.releaseDate, '2024-01-01');
      expect(album.description, '专辑简介');
      expect(album.company, '测试唱片');
      expect(album.coverLabel, '测');
      expect(album.trackCount, 1);
      expect(album.tracks.length, 1);
      expect(album.tracks.first.title, '歌曲一');
      expect(album.tracks.first.duration, '3:30');

      expect(mapNeteaseAlbum(const <String, dynamic>{'id': 1}), isNull);
      expect(mapNeteaseAlbums(const <Object?>[null, <String, dynamic>{'id': 2, 'name': '无歌曲专辑'}]),
          hasLength(1));
    });

    test('mapNeteaseArtist 映射 /artist/detail 与 songs/hotAlbums', () {
      final ZtArtistDetail? artist = mapNeteaseArtist(<String, dynamic>{
        'code': 200,
        'data': <String, dynamic>{
          'artist': <String, dynamic>{
            'id': 456,
            'name': '测试歌手',
            'alias': <String>['别名一', '别名二'],
            'briefDesc': '歌手简介',
            'picUrl': 'https://p1.music.126.net/b.jpg',
            'fansCount': 126000,
            'musicSize': 28,
            'albumSize': 4,
          },
        },
      });

      expect(artist, isNotNull);
      expect(artist!.id, '456');
      expect(artist.name, '测试歌手');
      expect(artist.alias, '别名一 / 别名二');
      expect(artist.description, '歌手简介');
      expect(artist.fans, 126000);
      expect(artist.songCount, 28);
      expect(artist.albumCount, 4);
      expect(artist.coverLabel, '测');

      final List<ZtTrack> songs = mapNeteaseArtistSongs(<String, dynamic>{
        'songs': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 11,
            'name': '热门一',
            'dt': 200000,
            'ar': <Map<String, dynamic>>[
              <String, dynamic>{'name': '测试歌手'},
            ],
            'al': <String, dynamic>{'name': '专辑A'},
          },
        ],
      });
      expect(songs, hasLength(1));
      expect(songs.first.title, '热门一');

      final List<ZtAlbum> albums = mapNeteaseArtistAlbums(<String, dynamic>{
        'hotAlbums': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 22,
            'name': '专辑A',
            'picUrl': 'https://p1.music.126.net/c.jpg',
            'publishTime': 1704067200000,
            'size': 5,
            'artist': <String, dynamic>{'name': '测试歌手'},
          },
        ],
      });
      expect(albums, hasLength(1));
      expect(albums.first.name, '专辑A');
      expect(albums.first.releaseDate, '2024-01-01');
      expect(albums.first.trackCount, 5);
      expect(albums.first.artist, '测试歌手');

      expect(mapNeteaseArtist(const <String, dynamic>{'data': <String, dynamic>{}}), isNull);
    });
  });

  group('MusicService 专辑 / 歌手详情', () {
    test('albumDetail 调 /album 并映射 album+songs', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(
          '{"code":200,"album":{"id":123,"name":"测试专辑","artist":{"name":"测试歌手"},'
          '"size":1},"songs":[{"id":1,"name":"歌曲一","dt":210000,'
          '"ar":[{"name":"测试歌手"}],"al":{"name":"测试专辑"}}]}',
        ),
      ]);
      final MusicService service = MusicService(
        client: NcmClient(
          transport: ApiTransport(coreRequest: core.handle),
        ),
      );

      final ServiceResult<ZtAlbum> result = await service.albumDetail('123');
      expect(result.ok, isTrue);
      expect(result.value?.name, '测试专辑');
      expect(result.value?.tracks.length, 1);
      expect(result.value?.tracks.first.title, '歌曲一');
      final Map<String, dynamic> payload = core.requests.single;
      expect(payload['endpoint'], '/album');
      expect((payload['params'] as Map<String, dynamic>)['id'], '123');
    });

    test('artistDetail 合并 /artist/detail + /artist/songs + /artist/album', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(
          '{"code":200,"data":{"artist":{"id":456,"name":"测试歌手","alias":["别名"],'
          '"briefDesc":"简介","fansCount":100,"musicSize":28,"albumSize":4}}}',
        ),
        _coreResponse(
          '{"code":200,"songs":[{"id":11,"name":"热门一","dt":200000,'
          '"ar":[{"name":"测试歌手"}],"al":{"name":"专辑A"}}]}',
        ),
        _coreResponse(
          '{"code":200,"hotAlbums":[{"id":22,"name":"专辑A","size":5,'
          '"publishTime":1704067200000,"artist":{"name":"测试歌手"}}]}',
        ),
      ]);
      final MusicService service = MusicService(
        client: NcmClient(
          transport: ApiTransport(coreRequest: core.handle),
        ),
      );

      final ServiceResult<ZtArtistDetail> result =
          await service.artistDetail('456');
      expect(result.ok, isTrue);
      expect(result.value?.name, '测试歌手');
      expect(result.value?.hotSongs.length, 1);
      expect(result.value?.hotSongs.first.title, '热门一');
      expect(result.value?.albums.length, 1);
      expect(result.value?.albums.first.name, '专辑A');
      expect(result.value?.albums.first.releaseDate, '2024-01-01');
      expect(
        core.requests.map((Map<String, dynamic> r) => r['endpoint']).toList(),
        <Object?>['/artist/detail', '/artist/songs', '/artist/album'],
      );
      final Map<String, dynamic> songsParams =
          core.requests[1]['params'] as Map<String, dynamic>;
      expect(songsParams['id'], '456');
      expect(songsParams['limit'], 20);
      final Map<String, dynamic> albumsParams =
          core.requests[2]['params'] as Map<String, dynamic>;
      expect(albumsParams['limit'], 50);
    });

    test('artistDetail 附属请求失败时仍返回主信息', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(
          '{"code":200,"data":{"artist":{"id":456,"name":"测试歌手"}}}',
        ),
        _coreResponse('{"code":500,"message":"songs failed"}'),
        _coreResponse('{"code":500,"message":"albums failed"}'),
      ]);
      final MusicService service = MusicService(
        client: NcmClient(
          transport: ApiTransport(coreRequest: core.handle),
        ),
      );

      final ServiceResult<ZtArtistDetail> result =
          await service.artistDetail('456');
      expect(result.ok, isTrue);
      expect(result.value?.name, '测试歌手');
      expect(result.value?.hotSongs, isEmpty);
      expect(result.value?.albums, isEmpty);
    });
  });
}
