import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/search/search_extras.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/search_page.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/music_service_availability.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/widgets/track_tile.dart';

const ZtTrack _trackSunny = ZtTrack(
  id: 'real-1',
  title: '晴天',
  artist: '周杰伦',
  album: '叶惠美',
  duration: '4:29',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '晴',
);

const ZtTrack _trackWind = ZtTrack(
  id: 'real-2',
  title: '风的形状',
  artist: '岑野',
  album: '晚风集',
  duration: '3:48',
  coverColors: <Color>[Color(0xFF3AA6A0), Color(0xFF143D4A)],
  coverLabel: '风',
);

typedef _SearchHandler = Future<ServiceResult<List<ZtTrack>>> Function(
  String keywords,
);

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

/// 假 MusicService：只覆写 searchSongs，记录每次收到的关键词。
class _FakeMusicService extends MusicService {
  _FakeMusicService(this.onSearch) : super(coreRequest: _unusedCoreRequest);

  final _SearchHandler onSearch;
  final List<String> queries = <String>[];

  @override
  Future<ServiceResult<List<ZtTrack>>> searchSongs(
    String keywords, {
    int limit = 30,
    int offset = 0,
  }) {
    queries.add(keywords);
    return onSearch(keywords);
  }
}

Widget _wrap({required bool available, MusicService? service}) {
  return ProviderScope(
    overrides: <Override>[
      searchServiceAvailableProvider.overrideWithValue(available),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const Scaffold(body: SearchPage()),
    ),
  );
}

void main() {
  testWidgets('服务不可用时保持本地演示过滤', (tester) async {
    await tester.pumpWidget(_wrap(available: false));
    await tester.pump();

    // 空查询走起始页四段（对照 SearchStartView.svelte）
    expect(find.text('最近搜索'), findsOneWidget);
    expect(find.text('清空'), findsOneWidget);
    expect(find.text('歌曲热榜'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.text('探索音乐'), findsOneWidget);
    expect(find.text('从链接导入音乐'), findsOneWidget);
    expect(find.text('支持网易云音乐链接与 Bilibili 视频链接'), findsOneWidget);
    // 音源分段（全部 / 网易云 / B站）
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('网易云'), findsOneWidget);
    expect(find.text('B站'), findsOneWidget);
    // 热榜两列 1~10
    expect(find.text('10'), findsOneWidget);

    // 清空后整段最近搜索消失
    await tester.tap(find.text('清空'));
    await tester.pump();
    expect(find.text('最近搜索'), findsNothing);

    await tester.enterText(find.byType(TextField), '夜航');
    await tester.pump();

    expect(find.text('搜索「夜航」'), findsOneWidget);
    expect(find.byType(SearchBestMatchCard), findsOneWidget);
    expect(find.byType(TrackTile), findsOneWidget);
    expect(find.text('夜航'), findsWidgets);
  });

  testWidgets('起始页分类卡点击后回填搜索词并出结果', (tester) async {
    await tester.pumpWidget(_wrap(available: false));
    await tester.pump();

    await tester.tap(find.text('ACG'));
    await tester.pump();

    expect(find.text('没有找到与「ACG」相关的歌曲'), findsOneWidget);
    expect(find.text('最近搜索'), findsNothing);
  });

  testWidgets('服务可用时防抖后请求真实接口并展示结果', (tester) async {
    final fake = _FakeMusicService(
      (String keywords) async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_trackSunny]),
    );
    await tester.pumpWidget(_wrap(available: true, service: fake));
    await tester.pump();
    expect(fake.queries, isEmpty);

    await tester.enterText(find.byType(TextField), '晴天');
    await tester.pump();
    expect(find.text('正在搜索…'), findsOneWidget);
    expect(fake.queries, isEmpty, reason: '防抖期间不应发请求');

    await tester.pump(const Duration(milliseconds: 200));
    expect(fake.queries, isEmpty);

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(fake.queries, <String>['晴天']);
    expect(find.text('正在搜索…'), findsNothing);
    expect(find.text('搜索「晴天」'), findsOneWidget);
    expect(find.byType(SearchBestMatchCard), findsOneWidget);
    expect(find.byType(TrackTile), findsOneWidget);
    expect(find.text('晴天'), findsWidgets);
  });

  testWidgets('请求失败时显示错误文案并可重试成功', (tester) async {
    int calls = 0;
    final fake = _FakeMusicService((String keywords) async {
      calls++;
      if (calls == 1) {
        return const ServiceResult<List<ZtTrack>>.fail('网络开小差了');
      }
      return const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_trackSunny]);
    });
    await tester.pumpWidget(_wrap(available: true, service: fake));
    await tester.pump();

    await tester.enterText(find.byType(TextField), '晴天');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(fake.queries, <String>['晴天']);
    expect(find.text('搜索失败'), findsOneWidget);
    expect(find.text('网络开小差了'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(fake.queries, <String>['晴天', '晴天']);
    expect(find.text('搜索失败'), findsNothing);
    expect(find.text('搜索「晴天」'), findsOneWidget);
    expect(find.byType(TrackTile), findsOneWidget);
  });

  testWidgets('旧请求晚到时被丢弃', (tester) async {
    final first = Completer<ServiceResult<List<ZtTrack>>>();
    final second = Completer<ServiceResult<List<ZtTrack>>>();
    final fake = _FakeMusicService((String keywords) {
      return keywords == '旧' ? first.future : second.future;
    });
    await tester.pumpWidget(_wrap(available: true, service: fake));
    await tester.pump();

    await tester.enterText(find.byType(TextField), '旧');
    await tester.pump(const Duration(milliseconds: 400));
    expect(fake.queries, <String>['旧']);

    await tester.enterText(find.byType(TextField), '新');
    await tester.pump(const Duration(milliseconds: 400));
    expect(fake.queries, <String>['旧', '新']);

    second.complete(
      const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_trackSunny]),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('搜索「新」'), findsOneWidget);
    expect(find.text('晴天'), findsWidgets);

    first.complete(
      const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_trackWind]),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('搜索「新」'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(TrackTile), matching: find.text('晴天')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byType(TrackTile), matching: find.text('风的形状')),
      findsNothing,
    );
  });
}
