import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/local_music/local_music_content.dart';
import 'package:zt_flutter_exp/src/features/local_music/local_track_row.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_status.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/state/local_music_providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

class _FakeWebDav {
  _FakeWebDav(this.handler);

  final Future<Map<String, dynamic>> Function(Map<String, dynamic> request)
      handler;
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];

  Future<Map<String, dynamic>> call(Map<String, dynamic> request) {
    requests.add(request);
    return handler(request);
  }
}

Map<String, dynamic> _okTracks(List<Map<String, dynamic>> tracks) =>
    <String, dynamic>{'ok': true, 'tracks': tracks, 'error': null};

Widget _wrap({required bool available, _FakeWebDav? fake}) {
  return ProviderScope(
    overrides: <Override>[
      localMusicServiceAvailableProvider.overrideWithValue(available),
      if (fake != null) webDavListProvider.overrideWithValue(fake.call),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: LocalMusicContent()),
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
  tester.view.physicalSize = const Size(1000, 2400);
}

Future<void> _openAndFill(
  WidgetTester tester, {
  required String url,
  String username = 'alice',
  String password = 'secret',
  String path = '',
}) async {
  await tester.tap(find.text('连接 WebDAV'));
  await tester.pumpAndSettle();
  final Finder fields = find.byType(TextField);
  await tester.enterText(fields.at(0), url);
  await tester.enterText(fields.at(1), username);
  await tester.enterText(fields.at(2), password);
  await tester.enterText(fields.at(3), path);
  await tester.pump();
}

void main() {
  group('WebDAV 演示路径（核不可用）', () {
    testWidgets('保持原渲染与 1.2s 演示连接文案', (WidgetTester tester) async {
      _useTallViewport(tester);
      final _FakeWebDav fake = _FakeWebDav((_) async => _okTracks(const []));
      await tester.pumpWidget(_wrap(available: false, fake: fake));

      expect(find.byType(LocalTrackRow), findsNWidgets(4));
      // 曲名与专辑列都是「夜航」
      expect(find.text('夜航'), findsWidgets);
      expect(find.text('演示数据 · 接入后显示本机与 WebDAV 曲目总数'), findsOneWidget);

      await _openAndFill(
        tester,
        url: 'https://dav.example.com/music/',
        path: '/ignored',
      );
      expect(
        find.text('凭据仅保存在本次界面状态中，不会写入磁盘，也不会发送请求。'),
        findsOneWidget,
      );

      await tester.tap(find.text('连接'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('连接中…'), findsOneWidget);
      expect(find.text('连接成功（演示）· 未发起真实网络请求'), findsNothing);

      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();
      expect(find.text('连接成功（演示）· 未发起真实网络请求'), findsOneWidget);
      expect(find.text('已连接'), findsOneWidget);
      expect(fake.requests, isEmpty);
    });

    testWidgets('非 http(s) 地址 1.2s 后保留原失败文案', (WidgetTester tester) async {
      _useTallViewport(tester);
      await tester.pumpWidget(_wrap(available: false));

      await _openAndFill(tester, url: 'dav.example.com/music');
      await tester.tap(find.text('连接'));
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pump();

      expect(
        find.text('连接失败：地址需以 http:// 或 https:// 开头'),
        findsOneWidget,
      );
      expect(find.text('失败'), findsOneWidget);
    });
  });

  group('WebDAV 真实路径（核可用）', () {
    testWidgets('调用参数正确、loading 可见、成功后写入远程曲目',
        (WidgetTester tester) async {
      _useTallViewport(tester);
      final Completer<Map<String, dynamic>> gate =
          Completer<Map<String, dynamic>>();
      final _FakeWebDav fake = _FakeWebDav((_) => gate.future);
      await tester.pumpWidget(_wrap(available: true, fake: fake));

      expect(find.byType(LocalTrackRow), findsNWidgets(4));
      await _openAndFill(
        tester,
        url: 'https://dav.example.com/dav/',
        username: 'alice',
        password: 'secret',
        path: '/music/',
      );

      await tester.tap(find.text('连接'));
      await tester.pump();

      expect(fake.requests, hasLength(1));
      expect(fake.requests.single, <String, dynamic>{
        'url': 'https://dav.example.com/dav/music/',
        'username': 'alice',
        'password': 'secret',
      });
      expect(find.text('连接中…'), findsOneWidget);
      expect(find.byType(PlaylistStatus), findsOneWidget);
      expect(find.text('正在读取 WebDAV 曲库'), findsOneWidget);

      gate.complete(_okTracks(<Map<String, dynamic>>[
        <String, dynamic>{
          'id': 'webdav:1',
          'name': '夜曲.flac',
          'url': 'https://dav.example.com/music/%E5%A4%9C%E6%9B%B2.flac',
          'fileSize': 1024,
          'mime': 'audio/flac',
          'lastModified': 'Mon, 01 Dec 2025 10:00:00 GMT',
        },
        <String, dynamic>{
          'id': 'webdav:2',
          'name': '晨光',
          'url': 'https://dav.example.com/music/chenguang.mp3',
        },
      ]));
      await tester.pumpAndSettle();

      expect(find.text('已连接（2 首音频）'), findsOneWidget);
      expect(find.byType(PlaylistStatus), findsNothing);
      expect(find.byType(LocalTrackRow), findsNWidgets(2));
      expect(find.text('夜曲.flac'), findsOneWidget);
      expect(find.text('晨光'), findsOneWidget);
      // 两行专辑列 + 面板已连接地址行
      expect(find.text('dav.example.com'), findsNWidgets(3));
      expect(find.text('--:--'), findsNWidgets(2));
      expect(find.text('夜航'), findsNothing);
      expect(find.text('WebDAV 曲库 · 共 2 首音频'), findsOneWidget);

      await tester.tap(find.text('断开连接'));
      await tester.pumpAndSettle();
      expect(find.byType(LocalTrackRow), findsNWidgets(4));
      // 曲名与专辑列都是「夜航」
      expect(find.text('夜航'), findsWidgets);
      expect(find.text('夜曲.flac'), findsNothing);
    });

    testWidgets('失败如实展示错误并保留演示曲目', (WidgetTester tester) async {
      _useTallViewport(tester);
      final _FakeWebDav fake = _FakeWebDav((_) async => <String, dynamic>{
            'ok': false,
            'tracks': <Object?>[],
            'error': 'WebDAV scan failed: 401 Unauthorized',
          });
      await tester.pumpWidget(_wrap(available: true, fake: fake));

      await _openAndFill(tester, url: 'https://dav.example.com/music/');
      await tester.tap(find.text('连接'));
      await tester.pumpAndSettle();

      expect(fake.requests, hasLength(1));
      expect(
        find.text('连接失败：WebDAV scan failed: 401 Unauthorized'),
        findsOneWidget,
      );
      expect(find.text('失败'), findsOneWidget);
      expect(find.byType(LocalTrackRow), findsNWidgets(4));
      // 曲名与专辑列都是「夜航」
      expect(find.text('夜航'), findsWidgets);
    });

    testWidgets('列表调用抛异常时也展示失败文案', (WidgetTester tester) async {
      _useTallViewport(tester);
      final _FakeWebDav fake =
          _FakeWebDav((_) async => throw StateError('boom'));
      await tester.pumpWidget(_wrap(available: true, fake: fake));

      await _openAndFill(tester, url: 'https://dav.example.com/music/');
      await tester.tap(find.text('连接'));
      await tester.pumpAndSettle();

      expect(find.textContaining('连接失败：'), findsOneWidget);
      expect(find.textContaining('boom'), findsOneWidget);
      expect(find.text('失败'), findsOneWidget);
    });
  });

  group('parseWebDavTracks', () {
    test('字段容错与封面首字符按 rune 取', () {
      final List<ZtTrack> tracks = parseWebDavTracks(<Object?>[
        <String, dynamic>{
          'id': 'webdav:abc',
          'name': '',
          'url': 'https://dav.example.com/music/%E5%A4%9C%E6%9B%B2.flac',
          'artist': '',
        },
        <String, dynamic>{
          'name': '没有 id 与 url',
          'artist': '某歌手',
        },
        'not a map',
      ], 'https://dav.example.com/music/');

      expect(tracks, hasLength(2));
      expect(tracks[0].id, 'webdav:abc');
      expect(tracks[0].title, '夜曲.flac');
      expect(tracks[0].artist, 'WebDAV');
      expect(tracks[0].album, 'dav.example.com');
      expect(tracks[0].duration, '--:--');
      expect(tracks[0].coverLabel, '夜');
      expect(tracks[1].id, '没有 id 与 url');
      expect(tracks[1].title, '没有 id 与 url');
      expect(tracks[1].artist, '某歌手');
      expect(tracks[1].album, 'dav.example.com');
      expect(tracks[1].coverLabel, '没');
    });
  });
}
