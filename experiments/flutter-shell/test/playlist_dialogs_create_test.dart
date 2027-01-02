import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_dialogs.dart';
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
            child: const Text('打开'),
          ),
        ),
      ),
    );
  }
}

void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 960);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  group('showCreatePlaylistDialog 新建歌单', () {
    testWidgets('对照 DEV CreatePlaylistModal：标题、占位、隐私勾选默认不勾，无标签/简介栏', (tester) async {
      _tall(tester);
      late Future<String?> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showCreatePlaylistDialog(context),
      )));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('新建歌单'), findsOneWidget);
      expect(find.text('请输入歌单名称'), findsOneWidget);
      expect(find.text('设为隐私歌单'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('创建'), findsOneWidget);
      // DEV 新建弹窗没有标签与简介（那些只在编辑歌单里）。
      expect(find.text('标签（可选）'), findsNothing);
      expect(find.text('简介（可留空）'), findsNothing);
      final Checkbox checkbox = tester.widget<Checkbox>(find.byType(Checkbox));
      expect(checkbox.value, isFalse, reason: 'DEV privacy 默认 false');
      final TextField field = tester.widget<TextField>(find.byType(TextField));
      expect(field.maxLength, 30);
      expect(field.autofocus, isTrue);
      expect(field.decoration?.counterText, '');

      // 取消返回 null。
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await pending, isNull);
      expect(find.text('新建歌单'), findsNothing);
    });

    testWidgets('名称为空（含纯空格）时创建禁用，填名后返回去空格名称', (tester) async {
      _tall(tester);
      late Future<String?> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showCreatePlaylistDialog(context),
      )));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      AnimatedOpacity createOpacity() => tester.widget<AnimatedOpacity>(
            find.ancestor(of: find.text('创建'), matching: find.byType(AnimatedOpacity)).first,
          );
      expect(createOpacity().opacity, 0.4, reason: '空名称时创建禁用（半透明）');
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();
      expect(find.text('新建歌单'), findsOneWidget, reason: '禁用态点击不关闭');

      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      expect(createOpacity().opacity, 0.4, reason: '纯空格不算名称');

      await tester.enterText(find.byType(TextField), '  晨间跑步  ');
      await tester.pump();
      expect(createOpacity().opacity, 1.0);
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();

      expect(await pending, '晨间跑步');
      expect(find.text('新建歌单'), findsNothing);
    });

    testWidgets('隐私勾选整行可点、只切换一次（checkbox 自身不双触发）', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showCreatePlaylistDialog(context),
      )));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('设为隐私歌单'));
      await tester.pump();
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);

      await tester.tap(find.text('设为隐私歌单'));
      await tester.pump();
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);

      await tester.ensureVisible(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });

    testWidgets('回车提交（TextInputAction.done）', (tester) async {
      _tall(tester);
      late Future<String?> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showCreatePlaylistDialog(context),
      )));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '夜航');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(await pending, '夜航');
      expect(find.text('新建歌单'), findsNothing);
    });

    testWidgets('主题色走 ZtColors：主键 accent、输入框 elevated/divider', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showCreatePlaylistDialog(context),
      )));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      final ZtColors c = ZtColors.of(tester.element(find.text('创建')));
      final Container createBox = tester.widget<Container>(
        find.ancestor(of: find.text('创建'), matching: find.byType(Container)).first,
      );
      expect((createBox.decoration as BoxDecoration?)?.color, c.accent);
      final Text createLabel = tester.widget<Text>(find.text('创建'));
      expect(createLabel.style?.color, Colors.white);
      expect(createLabel.style?.fontWeight, FontWeight.w500);

      final Container cancelBox = tester.widget<Container>(
        find.ancestor(of: find.text('取消'), matching: find.byType(Container)).first,
      );
      expect((cancelBox.decoration as BoxDecoration?)?.color, c.elevated);
      final Text cancelLabel = tester.widget<Text>(find.text('取消'));
      expect(cancelLabel.style?.color, c.textSecondary);

      await tester.ensureVisible(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });
  });

  group('showDeleteConfirmDialog 危险操作确认', () {
    testWidgets('默认 confirmLabel「确认」、取消返回 false、确认返回 true', (tester) async {
      _tall(tester);
      late Future<bool> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showDeleteConfirmDialog(
          context,
          title: '清空播放历史',
          message: '清空后无法恢复。',
        ),
      )));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('清空播放历史'), findsOneWidget);
      expect(find.text('清空后无法恢复。'), findsOneWidget);
      expect(find.text('确认'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(await pending, isFalse);
      expect(find.text('清空播放历史'), findsNothing);

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(await pending, isTrue);
    });

    testWidgets('danger 时确认键走 c.danger，且能自定义 confirmLabel/message', (tester) async {
      _tall(tester);
      late Future<bool> pending;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => pending = showDeleteConfirmDialog(
          context,
          title: '删除歌单',
          confirmLabel: '删除',
          danger: true,
        ),
      )));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('删除'), findsOneWidget);
      expect(find.text('确认'), findsNothing);
      expect(find.text('此操作无法撤销，请确认是否继续。'), findsOneWidget, reason: '未给 message 时的默认说明');

      final ZtColors c = ZtColors.of(tester.element(find.text('删除')));
      final Container box = tester.widget<Container>(
        find.ancestor(of: find.text('删除'), matching: find.byType(Container)).first,
      );
      expect((box.decoration as BoxDecoration?)?.color, c.danger);
      final Text label = tester.widget<Text>(find.text('删除'));
      expect(label.style?.color, Colors.white);

      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(await pending, isTrue);
    });

    testWidgets('Dialog 底色 surface、描边 divider、圆角 xl', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showDeleteConfirmDialog(context, title: '删除歌单'),
      )));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      final ZtColors c = ZtColors.of(tester.element(find.text('删除歌单')));
      final Dialog dialog = tester.widget<Dialog>(find.byType(Dialog));
      expect(dialog.backgroundColor, c.surface);
      expect(dialog.surfaceTintColor, Colors.transparent);
      final RoundedRectangleBorder shape = dialog.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(ZtRadii.xl));
      expect(shape.side.color, c.divider);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });
  });
}
