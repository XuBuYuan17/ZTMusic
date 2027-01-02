import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/data/mock_data.dart';
import 'package:zt_flutter_exp/src/pages/cloud_disk_page.dart';
import 'package:zt_flutter_exp/src/pages/daily_history_page.dart';
import 'package:zt_flutter_exp/src/pages/liked_page.dart';
import 'package:zt_flutter_exp/src/pages/listening_report_page.dart';
import 'package:zt_flutter_exp/src/pages/playlist_page.dart';
import 'package:zt_flutter_exp/src/pages/recent_page.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

Widget _wrap(Widget page) => ProviderScope(
      child: MaterialApp(
        theme: buildZtTheme(Brightness.dark),
        home: Scaffold(body: page),
      ),
    );

void main() {
  testWidgets('我喜欢的音乐整页渲染编辑式头图与播放按钮', (tester) async {
    await tester.pumpWidget(_wrap(const LikedPage()));
    await tester.pump();

    expect(find.text('资料库 · 歌单'), findsOneWidget);
    expect(find.text('我喜欢的音乐'), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);
  });

  testWidgets('云盘页渲染 NETEASE CLOUD 头图', (tester) async {
    await tester.pumpWidget(_wrap(const CloudDiskPage()));
    await tester.pump();

    expect(find.text('我的上传'), findsOneWidget);
    expect(find.text('网易云云盘'), findsOneWidget);
    expect(find.textContaining('共 710 首歌曲'), findsOneWidget);
  });

  testWidgets('历史日推页可切换日期并渲染曲目', (tester) async {
    await tester.pumpWidget(_wrap(const DailyHistoryPage()));
    await tester.pump();

    expect(find.text('每日推荐'), findsWidgets);
    expect(find.textContaining('今日推荐'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);
    expect(find.text('随机播放'), findsOneWidget);
    await tester.tap(find.text('播放全部'));
    await tester.pump();
  });

  testWidgets('听歌报告页支持周期切换', (tester) async {
    await tester.pumpWidget(_wrap(const ListeningReportPage()));
    await tester.pump();

    expect(find.text('听歌报告'), findsOneWidget);
    expect(find.text('累计聆听时长'), findsOneWidget);
    await tester.tap(find.text('本周'));
    await tester.pumpAndSettle();
    expect(find.text('本周聆听时长'), findsOneWidget);
  });

  testWidgets('最近播放页渲染 RECENTLY PLAYED 头图', (tester) async {
    await tester.pumpWidget(_wrap(const RecentPage()));
    await tester.pump();

    expect(find.text('聆听足迹'), findsOneWidget);
    expect(find.text('最近播放'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);
  });

  testWidgets('歌单详情使用曲目表格并支持排序切换', (tester) async {
    await tester.pumpWidget(_wrap(PlaylistPage(playlist: ztLikedPlaylist)));
    await tester.pump();

    expect(find.text('我喜欢的音乐'), findsOneWidget);
    // DEV 工具栏默认排序键为「加入时间」，与 playlist-sort.ts 的 playlistSortLabel 一致。
    expect(find.text('加入时间'), findsOneWidget);
    // 原版桌面曲目表表头 display:none，无「标题」表头行
    expect(find.text('标题'), findsNothing);
    await tester.tap(find.text('加入时间'));
    await tester.pumpAndSettle();
    expect(find.text('歌曲'), findsWidgets);
  });
}
