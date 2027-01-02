import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_edit_modal.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_group_picker.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

const ZtPlaylist _playlist = ZtPlaylist(
  id: 'edit-p-1',
  name: '雾中来信',
  subtitle: '循环中 · 12 首',
  trackCount: 12,
  coverColors: <Color>[Color(0xFF7A6CF0), Color(0xFF241C4E)],
  coverLabel: '雾',
  tracks: <ZtTrack>[],
);

Widget _app(Widget home) {
  return ProviderScope(
    overrides: <Override>[
      platformProvider.overrideWithValue(TargetPlatform.windows),
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: home,
    ),
  );
}

class _Launcher extends StatelessWidget {
  const _Launcher({required this.open});

  final void Function(BuildContext context) open;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context),
            child: const Text('打开编辑弹窗'),
          ),
        ),
      ),
    );
  }
}

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _tapButton(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  group('showPlaylistEditDialog 编辑歌单（本地分组对齐 DEV）', () {
    testWidgets('编辑模式：字段对照 DEV（名称 / 歌单简介（可留空） / 本地分组）', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistEditDialog(context, playlist: _playlist),
      )));
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      expect(find.text('编辑歌单'), findsOneWidget);
      expect(find.text('名称'), findsOneWidget);
      expect(find.text('歌单名称'), findsOneWidget, reason: '名称输入占位');
      expect(find.text('简介（可留空）'), findsOneWidget);
      expect(find.text('这个歌单想放点什么'), findsOneWidget, reason: '简介占位');
      expect(find.text('本地分组'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('创建'), findsNothing);

      // 名称与简介回填当前歌单。
      final List<TextField> fields = tester.widgetList<TextField>(find.byType(TextField)).toList();
      expect(fields.first.controller?.text, '雾中来信');
      expect(fields.first.maxLength, 30);
      expect(fields[1].controller?.text, '循环中 · 12 首');
      expect(fields[1].maxLength, 1000);
      expect(fields[1].maxLines, 5);

      await _tapButton(tester, '取消');
      expect(find.text('编辑歌单'), findsNothing);
    });

    testWidgets('本地分组多选：默认勾选 assignedGroups，保存回传 groups/initialGroups 且 groupsChanged', (tester) async {
      _tall(tester);
      late Future<ZtPlaylistEdit?> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showPlaylistEditDialog(
          context,
          playlist: _playlist,
          assignedGroups: <String>['通勤'],
          groupOptions: <String>['通勤', '夜晚', '学习'],
        ),
      )));
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      expect(find.byType(Checkbox), findsNWidgets(3));
      List<bool?> values() => tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .map((Checkbox box) => box.value)
          .toList();
      expect(values(), <bool?>[true, false, false]);

      // 勾上「学习」、取消「通勤」。
      await tester.tap(find.text('学习'));
      await tester.pump();
      await tester.tap(find.text('通勤'));
      await tester.pump();
      expect(values(), <bool?>[false, false, true]);

      await _tapButton(tester, '保存');
      final ZtPlaylistEdit? edit = await pending;
      expect(edit, isNotNull);
      expect(edit!.groups, <String>['学习']);
      expect(edit.initialGroups, <String>['通勤']);
      expect(edit.groupsChanged, isTrue);
      expect(edit.nameChanged, isFalse);
      expect(edit.descriptionChanged, isFalse);

      // 没改名称/简介时 applyTo 原样并回。
      final ZtPlaylist merged = edit.applyTo(_playlist);
      expect(merged.name, '雾中来信');
      expect(merged.subtitle, '循环中 · 12 首');
    });

    testWidgets('本地分组勾选不改变 groupsChanged 判定：未改动时 false', (tester) async {
      _tall(tester);
      late Future<ZtPlaylistEdit?> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showPlaylistEditDialog(
          context,
          playlist: _playlist,
          assignedGroups: <String>['夜晚'],
        ),
      )));
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      await _tapButton(tester, '保存');
      final ZtPlaylistEdit? edit = await pending;
      expect(edit, isNotNull);
      expect(edit!.groupsChanged, isFalse);
      expect(edit.groups, <String>['夜晚']);
      expect(edit.initialGroups, <String>['夜晚']);
    });

    testWidgets('没有分组时给 DEV 空态提示「可在设置中创建分组，仅保存在本设备。」', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistEditDialog(
          context,
          playlist: _playlist,
          groupOptions: const <String>[],
        ),
      )));
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      expect(find.text('本地分组'), findsOneWidget);
      expect(find.text('可在设置中创建分组，仅保存在本设备。'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);

      await _tapButton(tester, '取消');
    });

    testWidgets('新建模式不显示本地分组（DEV 新建走 CreatePlaylistModal），默认私密', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistEditDialog(context),
      )));
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      expect(find.text('新建歌单'), findsOneWidget);
      expect(find.text('本地分组'), findsNothing);
      expect(find.byType(Checkbox), findsNothing);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

      await _tapButton(tester, '取消');
    });

    testWidgets('建组选项默认取演示分组 ztLocalPlaylistGroups', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistEditDialog(context, playlist: _playlist),
      )));
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      expect(find.byType(Checkbox), findsNWidgets(ztLocalPlaylistGroups.length));
      for (final String group in ztLocalPlaylistGroups) {
        expect(find.text(group), findsOneWidget);
      }

      await _tapButton(tester, '取消');
    });

    testWidgets('名称为空提交时只提示、不关闭（DEV 提示「歌单名称不能为空」）', (tester) async {
      _tall(tester);
      late Future<ZtPlaylistEdit?> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showPlaylistEditDialog(context, playlist: _playlist),
      )));
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, '   ');
      await tester.pump();
      await _tapButton(tester, '保存');

      expect(find.text('歌单名称不能为空'), findsOneWidget);
      expect(find.text('编辑歌单'), findsOneWidget);
      // 补上名称后提示消失，再保存才提交。
      await tester.enterText(find.byType(TextField).first, '雾中来信 2');
      await tester.pump();
      expect(find.text('歌单名称不能为空'), findsNothing);
      await _tapButton(tester, '保存');

      final ZtPlaylistEdit? edit = await pending;
      expect(edit, isNotNull);
      expect(edit!.name, '雾中来信 2');
      expect(edit.nameChanged, isTrue);
    });

    testWidgets('简介改动标记 descriptionChanged，并写回 subtitle（含清空）', (tester) async {
      _tall(tester);
      late Future<ZtPlaylistEdit?> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showPlaylistEditDialog(context, playlist: _playlist),
      )));
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).at(1), '');
      await tester.pump();
      await _tapButton(tester, '保存');

      final ZtPlaylistEdit? edit = await pending;
      expect(edit, isNotNull);
      expect(edit!.descriptionChanged, isTrue);
      final ZtPlaylist merged = edit.applyTo(_playlist);
      expect(merged.subtitle, '');
      expect(merged.name, '雾中来信');
    });
  });
}
