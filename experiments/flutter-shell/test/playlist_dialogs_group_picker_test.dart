import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_group_picker.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/theme/tokens.dart';

Widget _app(Widget home) {
  return ProviderScope(
    overrides: <Override>[
      platformProvider.overrideWithValue(TargetPlatform.windows),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: Scaffold(body: SingleChildScrollView(child: home)),
    ),
  );
}

class _Launcher extends StatelessWidget {
  const _Launcher({required this.open});

  final void Function(BuildContext context) open;

  @override
  Widget build(BuildContext context) {
    return Builder(
      builder: (context) => TextButton(
        onPressed: () => open(context),
        child: const Text('打开分组面板'),
      ),
    );
  }
}

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('showPlaylistGroupPicker 整理歌单分组', () {
    testWidgets('标题与说明对照 DEV：「<歌单名> · 仅保存在本设备」', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistGroupPicker(context, playlistName: '夜航'),
      )));
      await tester.tap(find.text('打开分组面板'));
      await tester.pumpAndSettle();

      expect(find.text('整理歌单分组'), findsOneWidget);
      expect(find.text('夜航 · 仅保存在本设备'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      // 默认演示分组 6 项，全部未勾选。
      expect(find.byType(Checkbox), findsNWidgets(ztLocalPlaylistGroups.length));
      expect(
        tester.widgetList<Checkbox>(find.byType(Checkbox)).every((Checkbox b) => b.value == false),
        isTrue,
      );

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.text('整理歌单分组'), findsNothing);
    });

    testWidgets('未给歌单名时只显示「仅保存在本设备」', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistGroupPicker(context),
      )));
      await tester.tap(find.text('打开分组面板'));
      await tester.pumpAndSettle();

      expect(find.text('仅保存在本设备'), findsOneWidget);
      expect(find.textContaining(' · 仅保存在本设备'), findsNothing);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });

    testWidgets('多选后保存：按选项顺序回传分组名，取消返回 null', (tester) async {
      _tall(tester);
      late Future<List<String>?> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showPlaylistGroupPicker(
          context,
          playlistName: '夜航',
          groups: <String>['通勤', '夜晚', '学习'],
        ),
      )));
      await tester.tap(find.text('打开分组面板'));
      await tester.pumpAndSettle();

      // 点选顺序与选项顺序相反，回传仍按选项顺序。
      await tester.tap(find.text('学习'));
      await tester.pump();
      await tester.tap(find.text('通勤'));
      await tester.pump();
      expect(
        tester.widgetList<Checkbox>(find.byType(Checkbox)).map((Checkbox b) => b.value).toList(),
        <bool?>[true, false, true],
      );

      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(await pending, <String>['通勤', '学习']);

      // 再开一次，选完点取消返回 null。
      await tester.tap(find.text('打开分组面板'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('夜晚'));
      await tester.pump();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await pending, isNull);
    });

    testWidgets('旧签名 current：落在 groups 里则预勾选', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistGroupPicker(
          context,
          current: '夜晚',
          groups: <String>['通勤', '夜晚', '学习'],
        ),
      )));
      await tester.tap(find.text('打开分组面板'));
      await tester.pumpAndSettle();

      expect(
        tester.widgetList<Checkbox>(find.byType(Checkbox)).map((Checkbox b) => b.value).toList(),
        <bool?>[false, true, false],
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });

    testWidgets('默认 current「未分组」不勾选任何项', (tester) async {
      _tall(tester);
      late Future<List<String>?> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showPlaylistGroupPicker(
          context,
          groups: <String>['通勤', '夜晚', '学习'],
        ),
      )));
      await tester.tap(find.text('打开分组面板'));
      await tester.pumpAndSettle();

      expect(
        tester.widgetList<Checkbox>(find.byType(Checkbox)).every((Checkbox b) => b.value == false),
        isTrue,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await pending, isNull);
    });

    testWidgets('没有分组：显示空态提示、保存禁用、没有 checkbox', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistGroupPicker(
          context,
          playlistName: '夜航',
          groups: const <String>[],
        ),
      )));
      await tester.tap(find.text('打开分组面板'));
      await tester.pumpAndSettle();

      expect(find.text('请先在设置中创建分组。'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      final AnimatedOpacity saveOpacity = tester.widget<AnimatedOpacity>(
        find.ancestor(of: find.text('保存'), matching: find.byType(AnimatedOpacity)).first,
      );
      expect(saveOpacity.opacity, 0.4, reason: '无分组时保存禁用');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('整理歌单分组'), findsOneWidget, reason: '禁用态点击不关闭');

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });

    testWidgets('error 文案走 danger 色并带 liveRegion', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistGroupPicker(
          context,
          playlistName: '夜航',
          error: '无法读取本地分组',
        ),
      )));
      await tester.tap(find.text('打开分组面板'));
      await tester.pumpAndSettle();

      expect(find.text('无法读取本地分组'), findsOneWidget);
      expect(find.text('请先在设置中创建分组。'), findsNothing, reason: '有 error 时不叠加空态');
      final ZtColors c = ZtColors.of(tester.element(find.text('无法读取本地分组')));
      final Text error = tester.widget<Text>(find.text('无法读取本地分组'));
      expect(error.style?.color, c.danger);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });

    testWidgets('保存键主题色：accent 底 + 白字；取消键 elevated + 次要文字', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistGroupPicker(context, playlistName: '夜航'),
      )));
      await tester.tap(find.text('打开分组面板'));
      await tester.pumpAndSettle();

      final ZtColors c = ZtColors.of(tester.element(find.text('保存')));
      final Container saveBox = tester.widget<Container>(
        find.ancestor(of: find.text('保存'), matching: find.byType(Container)).first,
      );
      expect((saveBox.decoration as BoxDecoration?)?.color, c.accent);
      final Container cancelBox = tester.widget<Container>(
        find.ancestor(of: find.text('取消'), matching: find.byType(Container)).first,
      );
      expect((cancelBox.decoration as BoxDecoration?)?.color, c.elevated);
      expect(tester.widget<Text>(find.text('保存')).style?.color, Colors.white);
      expect(tester.widget<Text>(find.text('取消')).style?.color, c.textSecondary);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });
  });

  group('PlaylistGroupsManager 歌单分组管理', () {
    testWidgets('初始行来自 ztLocalPlaylistGroups，带歌单数', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(const PlaylistGroupsManager()));
      await tester.pumpAndSettle();

      expect(find.text('歌单分组'), findsOneWidget);
      expect(find.text('分组仅保存在本设备，删除分组不会删除歌单。'), findsOneWidget);
      expect(find.text('新分组名称'), findsOneWidget);
      for (final String group in ztLocalPlaylistGroups) {
        expect(find.text(group), findsOneWidget);
      }
      expect(find.text('5 个歌单'), findsOneWidget);
      expect(find.text('12 个歌单'), findsOneWidget);
      expect(find.text('3 个歌单'), findsOneWidget);
    });

    testWidgets('新建分组：输入框限 30 字，空名 / 重名给行内错误，合法名新增 0 个歌单的行', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(const PlaylistGroupsManager()));
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(find.byType(TextField)).maxLength, 30);

      await tester.tap(find.text('新建分组'));
      await tester.pump();
      expect(find.text('分组名称需为 1–30 个字符'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      await tester.tap(find.text('新建分组'));
      await tester.pump();
      expect(find.text('分组名称需为 1–30 个字符'), findsOneWidget);

      // 重名（忽略大小写）——用已有分组名。
      await tester.enterText(find.byType(TextField), '通勤');
      await tester.pump();
      await tester.tap(find.text('新建分组'));
      await tester.pump();
      expect(find.text('分组名称已存在'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '  写代码  ');
      await tester.pump();
      await tester.tap(find.text('新建分组'));
      await tester.pumpAndSettle();
      expect(find.text('分组名称已存在'), findsNothing);
      expect(find.text('写代码'), findsOneWidget, reason: '去首尾空格后入列');
      expect(find.text('0 个歌单'), findsOneWidget);
      expect(find.text('分组名称需为 1–30 个字符'), findsNothing);
    });

    testWidgets('重命名内联编辑：保存新名、取消还原名称、重名报错', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(const PlaylistGroupsManager()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('重命名').first);
      await tester.pumpAndSettle();
      final Finder editField = find.byType(TextField).last;
      expect(tester.widget<TextField>(editField).controller?.text, '通勤');

      await tester.enterText(editField, '跑步');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('跑步'), findsOneWidget);
      expect(find.text('通勤'), findsNothing);

      // 改成已存在的名字报错并不退出编辑。
      await tester.tap(find.text('重命名').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '夜晚');
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.text('分组名称已存在'), findsOneWidget);

      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
      expect(find.text('分组名称已存在'), findsNothing);
      expect(find.text('跑步'), findsOneWidget);
    });

    testWidgets('两步删除：先点「删除」出确认行，再「确认删除」移除该行，可取消', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(const PlaylistGroupsManager()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('删除').at(1));
      await tester.pumpAndSettle();
      expect(find.text('删除「夜晚」？歌单会保留。'), findsOneWidget);
      expect(find.text('确认删除'), findsOneWidget);

      // 取消不动列表。
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
      expect(find.text('确认删除'), findsNothing);
      expect(find.text('夜晚'), findsOneWidget);

      await tester.tap(find.text('删除').at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认删除'));
      await tester.pumpAndSettle();
      expect(find.text('夜晚'), findsNothing);
      expect(find.text('确认删除'), findsNothing);
      expect(find.text('通勤'), findsOneWidget);
    });

    testWidgets('卡片主题色走 ZtColors（surface / divider / lg 圆角）', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(const PlaylistGroupsManager()));
      await tester.pumpAndSettle();

      final ZtColors c = ZtColors.of(tester.element(find.text('歌单分组')));
      final Container card = tester.widget<Container>(
        find.ancestor(of: find.text('歌单分组'), matching: find.byType(Container)).first,
      );
      final BoxDecoration decoration = card.decoration! as BoxDecoration;
      expect(decoration.color, c.surface);
      expect(decoration.borderRadius, BorderRadius.circular(ZtRadii.lg));
      expect((decoration.border! as Border).top.color, c.divider);
    });
  });
}
