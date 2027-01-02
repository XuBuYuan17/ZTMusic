import 'dart:async' show Completer;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/search/search_overlay.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/music_service_availability.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

const ZtTrack _sunny = ZtTrack(
  id: 's1',
  title: '晴天',
  artist: '周杰伦',
  album: '叶惠美',
  duration: '4:29',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '晴',
);

const ZtTrack _wind = ZtTrack(
  id: 's2',
  title: '风的形状',
  artist: '岑野',
  album: '晚风集',
  duration: '3:48',
  coverColors: <Color>[Color(0xFF3AA6A0), Color(0xFF143D4A)],
  coverLabel: '风',
);

const ZtTrack _neon = ZtTrack(
  id: 's3',
  title: '霓虹海',
  artist: 'Kira',
  album: '霓虹海',
  duration: '4:18',
  coverColors: <Color>[Color(0xFFE05B8E), Color(0xFF3D1E5C)],
  coverLabel: '霓',
);

ZtTrack _song(int i) => ZtTrack(
      id: 'x$i',
      title: '歌曲$i',
      artist: '歌手$i',
      album: '专辑$i',
      duration: '3:0$i',
      coverColors: const <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
      coverLabel: '歌',
    );

Map<String, dynamic> _unusedCoreRequest(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'error': 'unused',
  };
}

typedef _SearchHandler = Future<ServiceResult<List<ZtTrack>>> Function(
  String keywords,
);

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

/// 宿主页面：点按钮后按真实入口 `showSearchOverlay` 打开浮层。
class _OverlayHost extends StatelessWidget {
  const _OverlayHost();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Builder(
          builder: (BuildContext inner) => TextButton(
            onPressed: () => showSearchOverlay(inner),
            child: const Text('open-overlay'),
          ),
        ),
      ),
    );
  }
}

Widget _app({bool available = true, MusicService? service}) {
  return ProviderScope(
    overrides: <Override>[
      searchServiceAvailableProvider.overrideWithValue(available),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: const _OverlayHost(),
    ),
  );
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('open-overlay'));
  await tester.pumpAndSettle();
  expect(find.byType(SearchOverlay), findsOneWidget);
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

/// 只匹配普通 Text；输入框里的 EditableText 不算。
Finder _label(String text) => find.byWidgetPredicate(
      (Widget w) => w is Text && w.data == text,
    );

void main() {
  testWidgets('初始态：输入提示、底部提示条，无分类 tab；取消可关闭', (tester) async {
    await tester.pumpWidget(_app());
    await _open(tester);

    expect(find.text('输入关键词搜索歌曲、歌手或歌单'), findsOneWidget);
    expect(find.text('回车立即搜索'), findsOneWidget);
    expect(find.text('跨源检索：网易云 · B站'), findsOneWidget);
    // 空查询不出分类 tab（对照 SearchOverlay.svelte: total > 0 && !loading）
    expect(find.text('综合'), findsNothing);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchOverlay), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Esc 关闭浮层', (tester) async {
    await tester.pumpWidget(_app());
    await _open(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(SearchOverlay), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('输入 250ms 防抖后检索一次；综合页给出最佳匹配 + 网易云音乐分组', (
    tester,
  ) async {
    final Completer<ServiceResult<List<ZtTrack>>> pending =
        Completer<ServiceResult<List<ZtTrack>>>();
    final _FakeMusicService service = _FakeMusicService((String kw) => pending.future);
    await tester.pumpWidget(_app(service: service));
    await _open(tester);

    // 连续输入只触发一次检索：停手 250ms 后才发请求。
    await _type(tester, '晴');
    await tester.pump(const Duration(milliseconds: 100));
    await _type(tester, '晴天');
    await tester.pump(const Duration(milliseconds: 240));
    expect(service.queries, isEmpty);
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    expect(service.queries, <String>['晴天']);
    expect(find.text('搜索中…'), findsOneWidget);

    pending.complete(
      const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_sunny, _wind, _neon]),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('搜索中…'), findsNothing);
    expect(find.text('最佳匹配'), findsOneWidget);
    expect(find.text('网易云音乐'), findsOneWidget);
    // 分类 tab：综合 / 歌曲 / 歌手 / 歌单
    expect(find.text('综合'), findsOneWidget);
    expect(_label('歌曲'), findsNWidgets(2)); // tab + 最佳匹配小标
    expect(_label('歌手'), findsOneWidget);
    expect(_label('歌单'), findsOneWidget);
    // 第一首只在最佳匹配卡里出现一次，其余在网易云音乐分组
    expect(_label('晴天'), findsOneWidget);
    expect(_label('风的形状'), findsOneWidget);
    expect(_label('霓虹海'), findsOneWidget);
    expect(find.text('查看全部 3 首歌曲'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点结果行：整首播放并关闭浮层', (tester) async {
    final _FakeMusicService service = _FakeMusicService(
      (String kw) async => const ServiceResult<List<ZtTrack>>.ok(
        <ZtTrack>[_sunny, _wind, _neon],
      ),
    );
    await tester.pumpWidget(_app(service: service));
    await _open(tester);
    final ProviderContainer container =
        ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));

    await _type(tester, '风');
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();

    await tester.tap(find.text('风的形状'));
    await tester.pumpAndSettle();

    expect(find.byType(SearchOverlay), findsNothing);
    expect(container.read(playerProvider).track.id, 's2');
    expect(tester.takeException(), isNull);
  });

  testWidgets('结果多于 6 首出现「查看全部」，点击切到歌曲 tab', (tester) async {
    final List<ZtTrack> many = <ZtTrack>[for (int i = 1; i <= 8; i++) _song(i)];
    final _FakeMusicService service = _FakeMusicService(
      (String kw) async => ServiceResult<List<ZtTrack>>.ok(many),
    );
    await tester.pumpWidget(_app(service: service));
    await _open(tester);

    await _type(tester, '歌');
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();

    expect(find.text('最佳匹配'), findsOneWidget);
    expect(find.text('查看全部 8 首歌曲'), findsOneWidget);
    // 综合页只列前 6 首（最佳匹配 + 5 行）
    expect(find.text('歌曲6'), findsOneWidget);
    expect(find.text('歌曲7'), findsNothing);

    await tester.ensureVisible(find.text('查看全部 8 首歌曲'));
    await tester.pump();
    await tester.tap(find.text('查看全部 8 首歌曲'));
    await tester.pump();
    expect(find.text('最佳匹配'), findsNothing);
    expect(find.text('歌曲7'), findsOneWidget);
    expect(find.text('歌曲8'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('回车立即检索，不等防抖', (tester) async {
    final _FakeMusicService service = _FakeMusicService(
      (String kw) async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_sunny]),
    );
    await tester.pumpWidget(_app(service: service));
    await _open(tester);

    await _type(tester, '晴天');
    await tester.pump(const Duration(milliseconds: 40));
    expect(service.queries, isEmpty);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(service.queries, <String>['晴天']);
    await tester.pump();
    expect(find.text('最佳匹配'), findsOneWidget);
  });

  testWidgets('接口失败展示错误文案', (tester) async {
    final _FakeMusicService service = _FakeMusicService(
      (String kw) async => const ServiceResult<List<ZtTrack>>.fail('网络异常'),
    );
    await tester.pumpWidget(_app(service: service));
    await _open(tester);

    await _type(tester, '晴天');
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();

    expect(find.text('网络异常'), findsOneWidget);
    expect(find.text('最佳匹配'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('空结果显示「没有找到「关键词」的相关结果」', (tester) async {
    final _FakeMusicService service = _FakeMusicService(
      (String kw) async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[]),
    );
    await tester.pumpWidget(_app(service: service));
    await _open(tester);

    await _type(tester, '不存在的歌');
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();

    expect(find.text('没有找到「不存在的歌」的相关结果'), findsOneWidget);
    expect(find.text('综合'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('核不可用：不走接口，按本地演示曲库过滤', (tester) async {
    final _FakeMusicService service = _FakeMusicService(
      (String kw) async => const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[]),
    );
    await tester.pumpWidget(_app(available: false, service: service));
    await _open(tester);

    await _type(tester, '夜航');
    await tester.pump();

    expect(service.queries, isEmpty);
    expect(find.text('最佳匹配'), findsOneWidget);
    expect(_label('夜航'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('关闭再打开不残留上一条关键词与结果', (tester) async {
    final _FakeMusicService service = _FakeMusicService(
      (String kw) async =>
          const ServiceResult<List<ZtTrack>>.ok(<ZtTrack>[_sunny]),
    );
    await tester.pumpWidget(_app(service: service));
    await _open(tester);
    await _type(tester, '晴天');
    await tester.pump(const Duration(milliseconds: 260));
    await tester.pump();
    expect(find.text('最佳匹配'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchOverlay), findsNothing);

    await _open(tester);
    expect(find.text('输入关键词搜索歌曲、歌手或歌单'), findsOneWidget);
    expect(find.text('最佳匹配'), findsNothing);
    expect(find.text('晴天'), findsNothing);
  });
}
