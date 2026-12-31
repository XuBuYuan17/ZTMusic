import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/search/link_import.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/search_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/music_service_availability.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/state/search_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

const ZtTrack _trackReal = ZtTrack(
  id: 'real-1',
  title: '晴天',
  artist: '周杰伦',
  album: '叶惠美',
  duration: '4:29',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '晴',
);

const ZtPlaylist _playlistReal = ZtPlaylist(
  id: 'pl-1',
  name: '深夜民谣',
  subtitle: '睡前收集站',
  trackCount: 2,
  coverColors: <Color>[Color(0xFF3AA6A0), Color(0xFF143D4A)],
  coverLabel: '夜',
  tracks: <ZtTrack>[_trackReal],
);

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

/// 假 MusicService：只记录并返回注入的歌曲/歌单详情结果。
class _FakeMusicService extends MusicService {
  _FakeMusicService({this.songResult, this.playlistResult})
      : super(coreRequest: _unusedCoreRequest);

  final ServiceResult<List<ZtTrack>>? songResult;
  final ServiceResult<ZtPlaylist>? playlistResult;

  final List<List<String>> songDetailCalls = <List<String>>[];
  final List<String> playlistDetailCalls = <String>[];

  @override
  Future<ServiceResult<List<ZtTrack>>> songDetail(List<String> ids) async {
    songDetailCalls.add(ids);
    return songResult ??
        const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_trackReal]);
  }

  @override
  Future<ServiceResult<ZtPlaylist>> playlistDetail(String id) async {
    playlistDetailCalls.add(id);
    return playlistResult ??
        const ServiceResult<ZtPlaylist>.ok(_playlistReal);
  }
}

Widget _wrap({
  required bool importAvailable,
  MusicService? service,
}) {
  return ProviderScope(
    overrides: <Override>[
      searchServiceAvailableProvider.overrideWithValue(false),
      searchHotServiceAvailableProvider.overrideWithValue(false),
      linkImportAvailableProvider.overrideWithValue(importAvailable),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: SearchPage()),
    ),
  );
}

ProviderContainer _containerOf(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(SearchPage)));

/// 高视口：起始页四段在默认 800x600 下把导入行推出屏幕，tap 会落空。
void _useTallViewport(WidgetTester tester) {
  final Size originalSize = tester.view.physicalSize;
  final double originalRatio = tester.view.devicePixelRatio;
  addTearDown(() {
    tester.view.physicalSize = originalSize;
    tester.view.devicePixelRatio = originalRatio;
  });
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(1000, 2400);
}

/// 点导入行 → 对话框输入 → 确定。返回后请求已发、SnackBar 已挂上。
Future<void> _submitLink(WidgetTester tester, String link) async {
  await tester.tap(find.text('从链接导入音乐'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    ),
    link,
  );
  await tester.pump();
  await tester.tap(find.text('确定'));
  await tester.pump(); // 对话框开始退场
  await tester.pump(const Duration(milliseconds: 350)); // 退场结束，showDialog future 完成
  await tester.pump(); // 请求微任务落地、SnackBar 挂上
  await tester.pump();
}

/// 收尾：等 SnackBar 自行消失，避免遗留定时器。
Future<void> _drainSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  group('parseMusicLink 纯解析', () {
    void expectSong(String input, String id) {
      final LinkImportTarget t = parseMusicLink(input);
      expect(t.kind, LinkImportKind.song, reason: input);
      expect(t.id, id, reason: input);
    }

    void expectPlaylist(String input, String id) {
      final LinkImportTarget t = parseMusicLink(input);
      expect(t.kind, LinkImportKind.playlist, reason: input);
      expect(t.id, id, reason: input);
    }

    void expectUnsupported(String input) {
      expect(parseMusicLink(input).kind, LinkImportKind.unsupported,
          reason: input);
    }

    test('网易云歌曲：query / hash / 路径 / m 站 / http / 带空格与多余参数', () {
      expectSong('https://music.163.com/song?id=1901371647', '1901371647');
      expectSong('https://music.163.com/#/song?id=1901371647', '1901371647');
      expectSong('https://music.163.com/song/186016', '186016');
      expectSong('https://y.music.163.com/m/song?id=186016', '186016');
      expectSong('http://music.163.com/song?id=186016', '186016');
      expectSong('music.163.com/song?id=186016', '186016');
      expectSong('  https://music.163.com/song?extra=1&id=186016&t=1  ',
          '186016');
    });

    test('网易云歌单：query / hash / m 站 / 路径', () {
      expectPlaylist('https://music.163.com/playlist?id=24381616', '24381616');
      expectPlaylist(
          'https://music.163.com/#/playlist?id=24381616', '24381616');
      expectPlaylist(
          'https://y.music.163.com/m/playlist?id=24381616&x=1', '24381616');
      expectPlaylist('https://music.163.com/playlist/24381616', '24381616');
    });

    test('B 站：BV 号文本、视频链接、b23.tv 短链', () {
      LinkImportTarget t = parseMusicLink('BV1B7411m7LV');
      expect(t.kind, LinkImportKind.bilibili);
      expect(t.bvid, 'BV1B7411m7LV');

      t = parseMusicLink(' https://www.bilibili.com/video/BV1xx411c7mD?p=2 ');
      expect(t.kind, LinkImportKind.bilibili);
      expect(t.bvid, 'BV1xx411c7mD');

      t = parseMusicLink('https://m.bilibili.com/video/BV1xx411c7mD');
      expect(t.kind, LinkImportKind.bilibili);
      expect(t.bvid, 'BV1xx411c7mD');

      // 短链离线解不出 BV 号：仍归 bilibili，bvid 为 null
      t = parseMusicLink('https://b23.tv/abcdE12');
      expect(t.kind, LinkImportKind.bilibili);
      expect(t.bvid, isNull);
    });

    test('不支持与识别不了的输入一律 unsupported', () {
      expectUnsupported('');
      expectUnsupported('   ');
      expectUnsupported('红昭愿');
      expectUnsupported('186016');
      expectUnsupported('BV1B7411m7L'); // 少一位，不是 BV 号
      expectUnsupported('https://music.163.com/album?id=123');
      expectUnsupported('https://music.163.com/#/album?id=123');
      expectUnsupported('https://music.163.com/song?id=abc');
      expectUnsupported('https://music.163.com/song');
      expectUnsupported('https://163cn.tv/xxxxxx');
      expectUnsupported('https://evil.example/video/BV1xx411c7mD');
      expectUnsupported('http://bilibili.com.evil.example/video/BV1xx411c7mD');
      expectUnsupported('https://example.com/playlist?id=123');
    });

    test('提示文案：可导入返回 null，B 站与 unsupported 给出说明', () {
      expect(linkImportHintMessage(parseMusicLink('https://music.163.com/song?id=1')),
          isNull);
      expect(
          linkImportHintMessage(
              parseMusicLink('https://music.163.com/playlist?id=1')),
          isNull);
      expect(linkImportHintMessage(parseMusicLink('BV1B7411m7LV')),
          contains('B 站链接导入暂未接入'));
      expect(linkImportHintMessage(parseMusicLink('红昭愿')), isNotNull);
      expect(linkImportHintMessage(parseMusicLink('')), isNotNull);
    });
  });

  group('搜索页接线', () {
    testWidgets('核不可用时保持演示行为：点导入行不弹对话框', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService();
      await tester.pumpWidget(_wrap(importAvailable: false, service: fake));
      await tester.pump();

      await tester.tap(find.text('从链接导入音乐'));
      await tester.pump();

      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
      expect(fake.songDetailCalls, isEmpty);
      expect(fake.playlistDetailCalls, isEmpty);
    });

    testWidgets('歌曲链接：songDetail 取真实曲目并进队列播放', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService();
      await tester.pumpWidget(_wrap(importAvailable: true, service: fake));
      await tester.pump();

      await _submitLink(tester, 'https://music.163.com/song?id=1901371647');

      expect(fake.songDetailCalls, <List<String>>[
        <String>['1901371647']
      ]);
      expect(fake.playlistDetailCalls, isEmpty);
      expect(_containerOf(tester).read(playerProvider).track.id, 'real-1');
      expect(find.byType(Dialog), findsNothing);
      expect(find.text('已开始播放：晴天'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('歌单链接：写入 openedPlaylist 并切到资料库视图', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService();
      await tester.pumpWidget(_wrap(importAvailable: true, service: fake));
      await tester.pump();

      await _submitLink(tester, 'https://music.163.com/playlist?id=24381616');

      expect(fake.playlistDetailCalls, <String>['24381616']);
      expect(fake.songDetailCalls, isEmpty);
      final ProviderContainer container = _containerOf(tester);
      expect(container.read(activeViewProvider), ZtView.library);
      expect(container.read(openedPlaylistProvider)?.id, 'pl-1');
      expect(find.text('已导入歌单：深夜民谣'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('songDetail 失败时用接口错误文案提示', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService(
        songResult:
            const ServiceResult<List<ZtTrack>>.fail('该歌曲需要 VIP'),
      );
      await tester.pumpWidget(_wrap(importAvailable: true, service: fake));
      await tester.pump();

      await _submitLink(tester, 'https://music.163.com/song?id=1901371647');

      expect(fake.songDetailCalls.length, 1);
      expect(find.text('该歌曲需要 VIP'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('B 站与无法识别链接只提示、不发请求', (tester) async {
      _useTallViewport(tester);
      final _FakeMusicService fake = _FakeMusicService();
      await tester.pumpWidget(_wrap(importAvailable: true, service: fake));
      await tester.pump();

      await _submitLink(tester, 'https://www.bilibili.com/video/BV1xx411c7mD');
      expect(find.text('B 站链接导入暂未接入，请粘贴网易云音乐歌曲或歌单链接'),
          findsOneWidget);
      expect(fake.songDetailCalls, isEmpty);
      expect(fake.playlistDetailCalls, isEmpty);
      await _drainSnackBar(tester);

      await _submitLink(tester, '红昭愿');
      expect(find.text('无法识别的链接，目前支持网易云音乐歌曲或歌单链接'),
          findsOneWidget);
      expect(fake.songDetailCalls, isEmpty);
      await _drainSnackBar(tester);
    });
  });
}
