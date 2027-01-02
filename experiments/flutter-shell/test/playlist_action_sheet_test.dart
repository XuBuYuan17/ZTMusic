import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_action_sheet.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/state/sidebar_pins_provider.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/theme/tokens.dart';
import 'package:zt_flutter_exp/src/widgets/cover_art.dart';
import 'package:zt_flutter_exp/src/widgets/pressable.dart';

const ZtPlaylist _playlist = ZtPlaylist(
  id: 'action-p-1',
  name: '夜航',
  subtitle: '循环中 · 12 首',
  trackCount: 12,
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '夜',
  tracks: <ZtTrack>[],
);

const ZtPlaylist _barePlaylist = ZtPlaylist(
  id: 'action-p-2',
  name: '无副标题',
  subtitle: '',
  trackCount: 4,
  coverColors: <Color>[Color(0xFF7A6CF0), Color(0xFF241C4E)],
  coverLabel: '无',
  tracks: <ZtTrack>[],
);

Widget _app(Widget home, {List<Override> overrides = const <Override>[]}) {
  return ProviderScope(
    overrides: <Override>[
      platformProvider.overrideWithValue(TargetPlatform.windows),
      ...overrides,
    ],
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: home,
    ),
  );
}

/// 一个按钮，点开面板；[open] 拿到 buildContext 后自己调 `showPlaylistActionSheet`。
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
            child: const Text('打开操作面板'),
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

Finder _semanticsLabel(String label) => find.byWidgetPredicate(
      (Widget w) => w is Semantics && w.properties.label == label,
    );

Future<void> _drainSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  group('showPlaylistActionSheet 歌单操作面板', () {
    testWidgets('面板头对照 DEV：封面 64、18px 标题、副标题与关闭键', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistActionSheet(context, playlist: _playlist),
      )));
      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();

      expect(find.text('夜航'), findsOneWidget);
      expect(find.text('循环中 · 12 首'), findsOneWidget);
      // 旧的「歌单操作」小标题与底部取消条已按 DEV 去掉，关闭改到右上角。
      expect(find.text('歌单操作'), findsNothing);
      expect(find.text('取消'), findsNothing);
      expect(find.bySemanticsLabel('关闭歌单操作'), findsOneWidget);

      // 封面 64×64（ZtRadii.sm）。
      final Size coverSize = tester.getSize(find.byType(CoverArt));
      expect(coverSize, const Size(64, 64));

      await tester.tap(find.bySemanticsLabel('关闭歌单操作'));
      await tester.pumpAndSettle();
      expect(find.text('夜航'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('无简介的歌单副标题退回「N 首歌曲」', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistActionSheet(context, playlist: _barePlaylist),
      )));
      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();

      expect(find.text('4 首歌曲'), findsOneWidget);
      expect(find.text('循环中 · 12 首'), findsNothing);
    });

    testWidgets('动作行对照 DEV：无箭头、无图标底盒，删除用 danger 色', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistActionSheet(context, playlist: _playlist),
      )));
      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();

      for (final String label in <String>['收藏', '分享歌单', '置顶到侧栏', '下一首插播', '重命名', '删除']) {
        expect(find.text(label), findsOneWidget, reason: '缺少动作 $label');
      }
      // DEV 的动作行只有图标 + 文案，没有右箭头。
      expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);
      // 动作行仍是 48px 触达高度（DEV .library-option min-height）。
      final Finder favoriteRow = find
          .ancestor(of: find.text('收藏'), matching: find.byType(ZtPressable))
          .first;
      expect(tester.getSize(favoriteRow).height, greaterThanOrEqualTo(48));
      expect(_semanticsLabel('收藏'), findsOneWidget, reason: '动作行无障碍标签');

      final ZtColors colors = ZtColors.of(tester.element(find.text('收藏')));
      final Text deleteLabel = tester.widget<Text>(find.text('删除'));
      expect(deleteLabel.style?.color, colors.danger, reason: '删除走 --danger');
      expect(deleteLabel.style?.fontWeight, FontWeight.w500);
      final Text favoriteLabel = tester.widget<Text>(find.text('收藏'));
      expect(favoriteLabel.style?.color, colors.text);
      final Icon deleteIcon = tester.widget<Icon>(find.byIcon(Icons.delete_outline));
      expect(deleteIcon.color, colors.danger);

      // 关掉面板，避免遗留路由。
      await tester.tap(find.bySemanticsLabel('关闭歌单操作'));
      await tester.pumpAndSettle();
    });

    testWidgets('给了 onPlay 时封面叠播放键，点击回传', (tester) async {
      _tall(tester);
      int played = 0;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistActionSheet(
          context,
          playlist: _playlist,
          onPlay: () => played++,
        ),
      )));
      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(_semanticsLabel('播放歌单 夜航'), findsOneWidget);
      await tester.tap(_semanticsLabel('播放歌单 夜航'));
      await tester.pumpAndSettle();
      expect(played, 1);
    });

    testWidgets('置顶到侧栏：关闭面板并写入置顶，再开显示取消置顶', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistActionSheet(context, playlist: _playlist),
      )));
      final ProviderContainer container =
          ProviderScope.containerOf(tester.element(find.text('打开操作面板')));

      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('置顶到侧栏'));
      await tester.pumpAndSettle();

      expect(container.read(sidebarPinsProvider), <String>['action-p-1']);
      expect(find.text('已置顶到侧栏'), findsOneWidget);
      expect(find.text('夜航'), findsNothing, reason: '动作后面板收起');
      await _drainSnackBar(tester);

      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();
      expect(find.text('取消置顶'), findsOneWidget);
      expect(find.text('置顶到侧栏'), findsNothing);
      await tester.tap(find.text('取消置顶'));
      await tester.pumpAndSettle();
      expect(container.read(sidebarPinsProvider), isEmpty);
      expect(find.text('已取消置顶'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('重命名（演示）弹编辑弹窗，保存后收起面板并提示', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistActionSheet(context, playlist: _playlist),
      )));
      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('重命名'));
      await tester.pumpAndSettle();
      expect(find.text('编辑歌单'), findsOneWidget);
      expect(find.text('夜航'), findsWidgets, reason: '编辑弹窗回填当前名称');

      await tester.enterText(find.byType(TextField).first, '夜航（新版）');
      await tester.pump();
      await tester.ensureVisible(find.text('保存'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(find.text('已重命名为「夜航（新版）」（演示）'), findsOneWidget);
      expect(find.text('歌单操作'), findsNothing);
      await _drainSnackBar(tester);
    });

    testWidgets('删除（演示）走 danger 确认弹窗，确认键文案「删除」，确认后收起并提示', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistActionSheet(context, playlist: _playlist),
      )));
      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();

      expect(find.text('删除歌单'), findsOneWidget);
      expect(find.text('确定删除「夜航」吗？删除后无法恢复。'), findsOneWidget);
      final Finder dialogDelete =
          find.descendant(of: find.byType(Dialog), matching: find.text('删除'));
      expect(dialogDelete, findsOneWidget, reason: '确认键文案按 DEV 为「删除」');
      final ZtColors colors = ZtColors.of(tester.element(dialogDelete));
      final Text confirmLabel = tester.widget<Text>(dialogDelete);
      expect(confirmLabel.style?.color, Colors.white);
      final Container confirmBox = tester.widget<Container>(
        find.ancestor(of: dialogDelete, matching: find.byType(Container)).first,
      );
      expect(
        (confirmBox.decoration as BoxDecoration?)?.color,
        colors.danger,
        reason: 'danger 确认键底色走 --danger',
      );

      // 先取消：面板还在、歌单没删。
      await tester.tap(find.descendant(of: find.byType(Dialog), matching: find.text('取消')));
      await tester.pumpAndSettle();
      expect(find.text('删除歌单'), findsNothing);
      expect(find.bySemanticsLabel('关闭歌单操作'), findsOneWidget);

      // 再删一次并确认。
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(Dialog), matching: find.text('删除')),
      );
      await tester.pumpAndSettle();
      expect(find.text('已删除（演示）'), findsOneWidget);
      expect(find.bySemanticsLabel('关闭歌单操作'), findsNothing);
      await _drainSnackBar(tester);
    });

    testWidgets('B 站收藏夹：隐藏收藏与分享，关闭语义读作「关闭B站收藏夹」', (tester) async {
      _tall(tester);
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistActionSheet(
          context,
          playlist: _playlist,
          isBiliFolder: true,
        ),
      )));
      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();

      expect(find.text('收藏'), findsNothing);
      expect(find.text('分享歌单'), findsNothing);
      expect(find.text('B站收藏夹'), findsNothing, reason: '小标题移入无障碍标签');
      expect(find.bySemanticsLabel('关闭B站收藏夹'), findsOneWidget);
      expect(find.text('下一首插播'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('关闭B站收藏夹'));
      await tester.pumpAndSettle();
    });

    testWidgets('页面接管重命名与删除：只收起面板，剩余动作与演示提示不下发', (tester) async {
      _tall(tester);
      int renames = 0;
      int deletes = 0;
      await tester.pumpWidget(_app(_Launcher(
        open: (context) => showPlaylistActionSheet(
          context,
          playlist: _playlist,
          onRename: () async => renames++,
          onDeletePlaylist: () async => deletes++,
        ),
      )));

      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重命名'));
      await tester.pumpAndSettle();
      expect(renames, 1);
      expect(find.bySemanticsLabel('关闭歌单操作'), findsNothing);
      expect(find.text('已重命名为「夜航」（演示）'), findsNothing);
      expect(find.text('编辑歌单'), findsNothing);

      await tester.tap(find.text('打开操作面板'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(deletes, 1);
      expect(find.text('删除歌单'), findsNothing, reason: '确认弹窗由页面自己弹');
      expect(find.bySemanticsLabel('关闭歌单操作'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
