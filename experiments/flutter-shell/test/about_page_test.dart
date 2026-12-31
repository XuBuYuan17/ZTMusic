import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/pages/about_page.dart';

Widget _wrap(Widget page) => MaterialApp(
      home: Scaffold(body: page),
    );

void main() {
  testWidgets('PC 关于页对照原版成分渲染', (tester) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(const AboutPage()));
    await tester.pumpAndSettle();

    // 头部：图标 + 哲听 + 版本胶囊 + 副标题（原版 `.about-head`）。
    expect(find.text('哲听'), findsOneWidget);
    expect(find.text('v0.1.0'), findsOneWidget);
    expect(find.text('一个安静的网易云音乐客户端'), findsOneWidget);
    // 卡片 1：检查更新；版本发布页行在检查完成后才出现（原版行为）。
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('对比最新正式版本'), findsOneWidget);
    expect(find.text('检查'), findsOneWidget);
    expect(find.text('版本发布页'), findsNothing);
    // 卡片 2：群组 + 项目主页。
    expect(find.text('群组'), findsOneWidget);
    expect(find.text('暂无群组'), findsOneWidget);
    expect(find.text('项目主页'), findsOneWidget);
    expect(find.text('GitHub · ZTMusic'), findsOneWidget);
    // 卡片 3：贡献者 chips。
    for (final name in ['XuBuYuan17（本人）', 'Claude Code', 'ChatGPT', 'DeepSeek', 'LongChat']) {
      expect(find.text(name), findsOneWidget);
    }
    // 卡片 4/5：作者的话与两段免责声明（原版全文）。
    expect(find.text('作者的话'), findsOneWidget);
    expect(
      find.textContaining('最初只是想给自己做一个安静的听歌工具'),
      findsOneWidget,
    );
    expect(find.text('免责声明'), findsOneWidget);
    expect(find.textContaining('音乐版权归网易云音乐'), findsOneWidget);
    expect(find.textContaining('本项目仅供个人学习与技术交流'), findsOneWidget);
    // 卡片 6：技术栈与开源许可。
    expect(find.text('技术栈与开源'), findsOneWidget);
  });

  testWidgets('检查更新落定后出现状态文案与版本发布页行', (tester) async {
    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_wrap(const AboutPage()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('检查更新'));
    await tester.pump();
    expect(find.text('检查中…'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('当前已是最新版本（v0.1.0）'), findsOneWidget);
    expect(find.text('检查中…'), findsNothing);
    expect(find.text('检查'), findsOneWidget);
    expect(find.text('版本发布页'), findsOneWidget);
  });
}
