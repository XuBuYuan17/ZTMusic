import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_edit_modal.dart';
import 'package:zt_flutter_exp/src/features/playlist/playlist_status.dart';
import 'package:zt_flutter_exp/src/features/settings/settings_kit.dart';
import 'package:zt_flutter_exp/src/features/social/follow_dialog.dart';
import 'package:zt_flutter_exp/src/features/social/preview_card.dart';
import 'package:zt_flutter_exp/src/features/social/social_preview.dart';
import 'package:zt_flutter_exp/src/features/sync/device_pairing.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/pages/about_page.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';

Widget _wrap(Widget page) => ProviderScope(
      child: MaterialApp(
        theme: buildZtTheme(Brightness.dark),
        home: Scaffold(body: page),
      ),
    );

/// 小尺寸组件（卡片、按钮、行）放在 Center 里按内容自适应，避免撑满视口后的落点歧义。
Widget _wrapCentered(Widget content) => _wrap(Center(child: content));

const ZtTrack _trackNight = ZtTrack(
  id: 'comp-t1',
  title: '夜航',
  artist: '林间信',
  album: '潮声',
  duration: '4:12',
  coverColors: <Color>[Color(0xFF3E6BD9), Color(0xFF101B3D)],
  coverLabel: '夜',
);

const ZtTrack _trackWind = ZtTrack(
  id: 'comp-t2',
  title: '风的形状',
  artist: '岑野',
  album: '晚风集',
  duration: '3:48',
  coverColors: <Color>[Color(0xFF3AA6A0), Color(0xFF143D4A)],
  coverLabel: '风',
);

const ZtPlaylist _fogPlaylist = ZtPlaylist(
  id: 'comp-p-fog',
  name: '雾中来信',
  subtitle: '循环中 · 12 首',
  trackCount: 12,
  coverColors: <Color>[Color(0xFFD97A3E), Color(0xFF4A2611)],
  coverLabel: '雾',
  tracks: <ZtTrack>[_trackNight, _trackWind],
);

/// 从当前树里挑出「单独一格数字」的 Text，即配对码的 6 位展示。
List<String> _singleDigitTexts(WidgetTester tester) {
  final Iterable<String> all = tester
      .widgetList<Text>(find.byType(Text))
      .map((Text w) => w.data ?? '')
      .where((String s) =>
          s.length == 1 && s.codeUnitAt(0) >= 0x30 && s.codeUnitAt(0) <= 0x39);
  return all.toList();
}

void main() {
  group('PlaylistStatus 歌单页级状态', () {
    testWidgets('loading 态渲染转圈与默认主副标题', (tester) async {
      await tester.pumpWidget(
        _wrap(const PlaylistStatus(kind: PlaylistStatusKind.loading)),
      );
      await tester.pump();
      // 入场是 260ms 的 TweenAnimationBuilder，另外 CircularProgressIndicator
      // 是无限动画，这里只能用定时 pump，不能 pumpAndSettle。
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('正在打开歌单'), findsOneWidget);
      expect(find.text('同步封面、介绍与歌曲信息'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
    });

    testWidgets('loading 态可用 message / detail 覆盖默认文案', (tester) async {
      await tester.pumpWidget(_wrap(const PlaylistStatus(
        kind: PlaylistStatusKind.loading,
        message: '正在打开私人雷达',
        detail: '按口味挑选中',
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('正在打开私人雷达'), findsOneWidget);
      expect(find.text('按口味挑选中'), findsOneWidget);
      expect(find.text('正在打开歌单'), findsNothing);
      expect(find.text('同步封面、介绍与歌曲信息'), findsNothing);
    });

    testWidgets('empty 态渲染曲库图标与默认说明', (tester) async {
      await tester.pumpWidget(
        _wrap(const PlaylistStatus(kind: PlaylistStatusKind.empty)),
      );
      await tester.pumpAndSettle();

      expect(find.text('没有找到详情信息'), findsOneWidget);
      expect(find.byIcon(Icons.library_music_outlined), findsOneWidget);
      expect(find.text('重试'), findsNothing);
    });

    testWidgets('error 态自定义文案并可点重试回调', (tester) async {
      int retryCalls = 0;
      await tester.pumpWidget(_wrap(PlaylistStatus(
        kind: PlaylistStatusKind.error,
        message: '歌单暂时打不开',
        detail: '网络异常，请稍后再试',
        onRetry: () => retryCalls += 1,
      )));
      await tester.pump();

      expect(find.text('歌单暂时打不开'), findsOneWidget);
      expect(find.text('网络异常，请稍后再试'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      await tester.tap(find.text('重试'));
      await tester.pump();
      await tester.tap(find.text('重试'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(retryCalls, 2);
    });

    testWidgets('error 态没有 onRetry 时不出现重试按钮', (tester) async {
      await tester.pumpWidget(
        _wrap(const PlaylistStatus(kind: PlaylistStatusKind.error)),
      );
      await tester.pumpAndSettle();

      expect(find.text('歌单打开失败'), findsOneWidget);
      expect(find.text('重试'), findsNothing);
    });

    testWidgets('retrying 为真时按钮换成正在重试且点击无效', (tester) async {
      int retryCalls = 0;
      await tester.pumpWidget(_wrap(PlaylistStatus(
        kind: PlaylistStatusKind.error,
        onRetry: () => retryCalls += 1,
        retrying: true,
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('正在重试…'), findsOneWidget);
      expect(find.text('重试'), findsNothing);

      await tester.tap(find.text('正在重试…'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(retryCalls, 0);
    });
  });

  group('DevicePairingCard 设备配对卡', () {
    testWidgets('初始渲染 6 位配对码与三个操作入口', (tester) async {
      await tester.pumpWidget(_wrap(const DevicePairingCard()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('授权另一台哲听'), findsOneWidget);
      expect(find.text('在另一台设备输入下面的 6 位配对码'), findsOneWidget);
      expect(find.text('开始配对'), findsOneWidget);
      expect(
        find.text('配对码仅本次配对有效，可点右上角刷新。'),
        findsOneWidget,
      );
      // 一格一位，共 6 个数字 Text
      expect(_singleDigitTexts(tester), hasLength(6));
      expect(find.byIcon(Icons.qr_code_2), findsOneWidget);
      expect(find.byIcon(Icons.sync), findsOneWidget);
      expect(find.byIcon(Icons.content_copy), findsOneWidget);
      expect(find.text('已配对（演示）'), findsNothing);
    });

    testWidgets('点开始配对先进入配对中，计时走完后落定为已配对', (tester) async {
      await tester.pumpWidget(_wrap(const DevicePairingCard()));
      await tester.pump();

      await tester.tap(find.text('开始配对'));
      await tester.pump();

      expect(find.text('正在配对…'), findsOneWidget);
      expect(find.text('正在等待另一台设备确认…'), findsOneWidget);

      // 组件内部是 1500ms 的 Timer，推进到它走完，否则测试结束会留下 pending timer；
      // 再多推进一帧让状态文案的淡入淡出把旧文案换掉。
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('已配对（演示）'), findsOneWidget);
      expect(find.text('重新配对'), findsOneWidget);
      expect(find.text('正在配对…'), findsNothing);
      expect(find.text('正在等待另一台设备确认…'), findsNothing);
    });

    testWidgets('配对中点刷新会回到待开始态', (tester) async {
      await tester.pumpWidget(_wrap(const DevicePairingCard()));
      await tester.pump();

      await tester.tap(find.text('开始配对'));
      await tester.pump();
      expect(find.text('正在配对…'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.sync));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('开始配对'), findsOneWidget);
      expect(find.text('正在配对…'), findsNothing);
      expect(_singleDigitTexts(tester), hasLength(6));
    });
  });

  group('showFollowDialog 关注弹窗', () {
    testWidgets('展示用户名与关注文案，直接确定返回 false', (tester) async {
      late Future<bool?> pending;
      await tester.pumpWidget(_wrap(Builder(
        builder: (BuildContext context) => SettingsPrimaryButton(
          label: '打开关注弹窗',
          onPressed: () {
            pending = showFollowDialog(context, userName: '阿蕙');
          },
        ),
      )));
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开关注弹窗'));
      await tester.pumpAndSettle();

      expect(find.text('社交'), findsOneWidget);
      expect(find.text('阿蕙'), findsOneWidget);
      expect(find.text('关注'), findsOneWidget);
      expect(find.text('关注后可看到 TA 的听歌动态'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('确定'), findsOneWidget);

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(await pending, isFalse);
      expect(find.text('社交'), findsNothing);
    });

    testWidgets('点关注切到已关注后确定返回 true', (tester) async {
      late Future<bool?> pending;
      await tester.pumpWidget(_wrap(Builder(
        builder: (BuildContext context) => SettingsPrimaryButton(
          label: '打开关注弹窗',
          onPressed: () {
            pending = showFollowDialog(context, userName: '岑野');
          },
        ),
      )));
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开关注弹窗'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('关注'));
      await tester.pumpAndSettle();
      expect(find.text('已关注'), findsOneWidget);
      expect(find.text('已关注，会看到 TA 的听歌动态'), findsOneWidget);

      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();

      expect(await pending, isTrue);
    });

    testWidgets('initialFollowed 为真时初始即已关注，取消返回 null', (tester) async {
      late Future<bool?> pending;
      await tester.pumpWidget(_wrap(Builder(
        builder: (BuildContext context) => SettingsPrimaryButton(
          label: '打开关注弹窗',
          onPressed: () {
            pending = showFollowDialog(
              context,
              userName: 'Kira',
              initialFollowed: true,
            );
          },
        ),
      )));
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开关注弹窗'));
      await tester.pumpAndSettle();

      expect(find.text('已关注'), findsOneWidget);
      expect(find.text('关注'), findsNothing);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(await pending, isNull);
    });
  });

  group('showPlaylistEditDialog 编辑歌单弹窗', () {
    testWidgets('新建模式渲染表单且默认私密，取消返回 null', (tester) async {
      late Future<ZtPlaylistEdit?> pending;
      await tester.pumpWidget(_wrap(Builder(
        builder: (BuildContext context) => SettingsPrimaryButton(
          label: '打开编辑弹窗',
          onPressed: () {
            pending = showPlaylistEditDialog(context);
          },
        ),
      )));
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      expect(find.text('新建歌单'), findsOneWidget);
      expect(find.text('名称'), findsOneWidget);
      expect(find.text('歌单名称'), findsOneWidget);
      expect(find.text('简介（可留空）'), findsOneWidget);
      expect(find.text('标签（可选）'), findsOneWidget);
      expect(find.text('私密歌单'), findsOneWidget);
      expect(find.text('仅自己可见'), findsOneWidget);
      expect(find.text('创建'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
      expect(find.text('歌单名称不能为空'), findsNothing);

      await tester.ensureVisible(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(await pending, isNull);
    });

    testWidgets('名称为空点创建只在表单内提示，补上名字后才提交', (tester) async {
      late Future<ZtPlaylistEdit?> pending;
      await tester.pumpWidget(_wrap(Builder(
        builder: (BuildContext context) => SettingsPrimaryButton(
          label: '打开编辑弹窗',
          onPressed: () {
            pending = showPlaylistEditDialog(context);
          },
        ),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('创建'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('创建'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('歌单名称不能为空'), findsOneWidget);
      expect(find.text('新建歌单'), findsOneWidget, reason: '校验失败时弹窗不应关闭');

      await tester.enterText(find.byType(TextField).first, '晨间通勤');
      await tester.pump();
      expect(find.text('歌单名称不能为空'), findsNothing);

      await tester.ensureVisible(find.text('创建'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('创建'));
      await tester.pumpAndSettle();

      final ZtPlaylistEdit? edit = await pending;
      expect(edit, isNotNull);
      expect(edit!.name, '晨间通勤');
      expect(edit.isNew, isTrue);
      expect(edit.nameChanged, isTrue);
      expect(edit.descriptionChanged, isFalse);
      expect(edit.isPrivate, isTrue);
    });

    testWidgets('编辑模式回填原名与简介，保存后可并回歌单', (tester) async {
      late Future<ZtPlaylistEdit?> pending;
      await tester.pumpWidget(_wrap(Builder(
        builder: (BuildContext context) => SettingsPrimaryButton(
          label: '打开编辑弹窗',
          onPressed: () {
            pending = showPlaylistEditDialog(context, playlist: _fogPlaylist);
          },
        ),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      expect(find.text('编辑歌单'), findsOneWidget);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('雾中来信'), findsOneWidget);
      expect(find.text('循环中 · 12 首'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      await tester.enterText(find.byType(TextField).first, '雾中来信（新版）');
      await tester.pump();

      await tester.ensureVisible(find.text('保存'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final ZtPlaylistEdit? edit = await pending;
      expect(edit, isNotNull);
      expect(edit!.isNew, isFalse);
      expect(edit.name, '雾中来信（新版）');
      expect(edit.nameChanged, isTrue);
      expect(edit.descriptionChanged, isFalse);
      expect(edit.original, _fogPlaylist);

      final ZtPlaylist merged = edit.applyTo(_fogPlaylist);
      expect(merged.name, '雾中来信（新版）');
      expect(merged.subtitle, '循环中 · 12 首');
      expect(merged.trackCount, 12);
    });

    testWidgets('标签可反复点选切换选中态', (tester) async {
      await tester.pumpWidget(_wrap(Builder(
        builder: (BuildContext context) => SettingsPrimaryButton(
          label: '打开编辑弹窗',
          onPressed: () {
            showPlaylistEditDialog(context, playlist: _fogPlaylist);
          },
        ),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开编辑弹窗'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_rounded), findsNothing);

      await tester.ensureVisible(find.text('流行'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('流行'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      await tester.tap(find.text('摇滚'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));

      await tester.tap(find.text('流行'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);

      // 关掉弹窗，避免遗留路由
      await tester.ensureVisible(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });
  });

  group('settings_kit 设置页基础件', () {
    testWidgets('SettingsCard 与 SettingsSectionTitle 渲染内容', (tester) async {
      await tester.pumpWidget(_wrapCentered(
        Column(
          children: <Widget>[
            const SettingsSectionTitle('播放'),
            SettingsCard(
              child: Text('卡片内容', style: TextStyle(fontSize: 14)),
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsSectionTitle), findsOneWidget);
      expect(find.text('播放'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SettingsCard),
          matching: find.text('卡片内容'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('SettingsSwitchRow 点开关回调新值', (tester) async {
      final List<bool> values = <bool>[];
      await tester.pumpWidget(_wrapCentered(
        SettingsCard(
          child: SettingsSwitchRow(
            title: '休眠时继续播放',
            subtitle: '关闭窗口后仍保留播放内核',
            icon: Icons.nightlight_round,
            value: false,
            onChanged: (bool value) => values.add(value),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('休眠时继续播放'), findsOneWidget);
      expect(find.text('关闭窗口后仍保留播放内核'), findsOneWidget);
      expect(find.byIcon(Icons.nightlight_round), findsOneWidget);
      expect(find.byType(Switch), findsOneWidget);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      expect(values, <bool>[true]);
      // 受控组件：父层没回写 value，开关本身仍应停在 false
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });

    testWidgets('SettingsSwitchRow 传 null onChanged 时开关禁用', (tester) async {
      await tester.pumpWidget(_wrapCentered(
        SettingsSwitchRow(title: '仅本机可用', value: true, onChanged: null),
      ));
      await tester.pumpAndSettle();

      expect(find.text('仅本机可用'), findsOneWidget);
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    });

    testWidgets('SettingsRadioDot 只在选中态画勾', (tester) async {
      await tester.pumpWidget(_wrapCentered(
        Row(
          children: const <Widget>[
            SettingsRadioDot(selected: true),
            SizedBox(width: 12),
            SettingsRadioDot(selected: false),
          ],
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsRadioDot), findsNWidgets(2));
      expect(find.byIcon(Icons.check), findsOneWidget);
    });

    testWidgets('SettingsPrimaryButton 渲染图标并回调点击', (tester) async {
      int taps = 0;
      await tester.pumpWidget(_wrapCentered(
        SizedBox(
          width: 240,
          child: SettingsPrimaryButton(
            label: '保存设置',
            icon: Icons.save_outlined,
            onPressed: () => taps += 1,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('保存设置'), findsOneWidget);
      expect(find.byIcon(Icons.save_outlined), findsOneWidget);

      await tester.tap(find.text('保存设置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(taps, 1);
    });

    testWidgets('SettingsPrimaryButton 禁用态不回调、加载态出转圈', (tester) async {
      int taps = 0;
      await tester.pumpWidget(_wrapCentered(
        Column(
          children: <Widget>[
            SizedBox(
              width: 240,
              child: SettingsPrimaryButton(
                label: '禁用按钮',
                onPressed: null,
              ),
            ),
            const SizedBox(height: 12),
            const SizedBox(
              width: 240,
              child: SettingsPrimaryButton(
                label: '登录中',
                loading: true,
                onPressed: null,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: 240,
              child: SettingsPrimaryButton(
                label: '可点按钮',
                onPressed: () => taps += 1,
              ),
            ),
          ],
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('禁用按钮'), findsOneWidget);
      expect(find.text('登录中'), findsOneWidget);
      // loading 态自带 CircularProgressIndicator，只能定时 pump
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(find.text('禁用按钮'));
      await tester.pump();
      expect(taps, 0);

      await tester.tap(find.text('可点按钮'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, 1);
    });
  });

  group('PreviewCard 与 SocialPreview', () {
    testWidgets('PreviewCard 渲染封面字、标题副标题与角标并可点击', (tester) async {
      int taps = 0;
      await tester.pumpWidget(_wrapCentered(
        PreviewCard(
          title: '夜航',
          subtitle: '林间信 · 新歌',
          badge: '新碟',
          onTap: () => taps += 1,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('夜航'), findsOneWidget);
      expect(find.text('林间信 · 新歌'), findsOneWidget);
      expect(find.text('新碟'), findsOneWidget);
      // label 留空时取标题首字作为封面字
      expect(find.text('夜'), findsOneWidget);

      await tester.tap(find.text('夜航'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, 1);
    });

    testWidgets('PreviewCard 显式 label 覆盖首字，空角标不渲染', (tester) async {
      await tester.pumpWidget(_wrapCentered(
        PreviewCard(
          title: '私人雷达',
          subtitle: '按口味推荐',
          label: '雷',
          badge: '',
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('雷'), findsOneWidget);
      expect(find.text('私'), findsNothing, reason: '显式 label 应覆盖标题首字');
      expect(
        find.descendant(
          of: find.byType(PreviewCard),
          matching: find.byType(Positioned),
        ),
        findsNothing,
        reason: 'badge 为空串时不渲染角标',
      );
    });

    testWidgets('SocialPreview 渲染标题副标题与曲目封面，播放钮独立回调',
        (tester) async {
      int taps = 0;
      int plays = 0;
      await tester.pumpWidget(_wrap(
        SocialPreview(
          title: '阿蕙 正在听',
          subtitle: '夜航 · 林间信',
          tracks: <ZtTrack>[_trackNight, _trackWind],
          onTap: () => taps += 1,
          onPlay: () => plays += 1,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('阿蕙 正在听'), findsOneWidget);
      expect(find.text('夜航 · 林间信'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      // 头像字取标题首字，曲目小封面各自用 coverLabel
      expect(find.text('阿'), findsOneWidget);
      expect(find.text('夜'), findsOneWidget);
      expect(find.text('风'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(plays, 1);
      expect(taps, 0);

      await tester.tap(find.text('阿蕙 正在听'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(taps, 1);
      expect(plays, 1);
    });

    testWidgets('SocialPreview 无曲目时仍可只有播放钮', (tester) async {
      int plays = 0;
      await tester.pumpWidget(_wrap(
        SocialPreview(
          title: '小满',
          subtitle: '刚收藏了一首歌',
          onPlay: () => plays += 1,
        ),
      ));
      await tester.pumpAndSettle();

      expect(find.text('小满'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      // 没有曲目时头像走兜底渐变，标题首字仍是 '小'
      expect(find.text('小'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(plays, 1);
    });

    testWidgets('SocialPreviewSection 渲染好友在听横滑列表', (tester) async {
      await tester.pumpWidget(_wrap(const SocialPreviewSection()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('好友在听'), findsOneWidget);
      expect(find.byType(SocialPreview), findsWidgets);
      expect(find.text('阿蕙 正在听'), findsOneWidget);
    });
  });

  group('AboutPage 关于页', () {
    testWidgets('渲染头部标识、版本与检查更新入口', (tester) async {
      await tester.pumpWidget(_wrap(const AboutPage()));
      await tester.pumpAndSettle();

      expect(find.text('关于'), findsOneWidget);
      expect(find.text('哲听'), findsOneWidget);
      expect(find.text('v0.1.0'), findsOneWidget);
      expect(find.text('一个安静的网易云音乐客户端'), findsOneWidget);
      expect(find.text('检查更新'), findsOneWidget);
      expect(find.text('对比最新正式版本'), findsOneWidget);
      expect(find.text('检查'), findsOneWidget);
      expect(find.text('当前已是最新版本（v0.1.0）'), findsNothing);
    });

    testWidgets('点检查更新先转成检查中，计时结束后落定最新版本', (tester) async {
      await tester.pumpWidget(_wrap(const AboutPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('检查更新'));
      await tester.pump();
      expect(find.text('检查中…'), findsOneWidget);
      expect(find.text('检查'), findsNothing);

      // _checkUpdates 内部是 600ms 的 Future.delayed，推进到走完再收尾。
      await tester.pump(const Duration(milliseconds: 700));

      expect(find.text('当前已是最新版本（v0.1.0）'), findsOneWidget);
      expect(find.text('检查中…'), findsNothing);
      expect(find.text('检查'), findsOneWidget);
    });

    testWidgets('长内容整页渲染（贡献者/作者的话/免责声明/技术栈）', (tester) async {
      // 默认视口只有 600 逻辑像素高，列表尾部要靠 cacheExtent 才会被构建；
      // 这里把测试视口拉高，避免依赖滚动态与缓存范围带来的不确定性。
      final Size originalSize = tester.view.physicalSize;
      final double originalRatio = tester.view.devicePixelRatio;
      addTearDown(() {
        tester.view.physicalSize = originalSize;
        tester.view.devicePixelRatio = originalRatio;
      });
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(800, 2400);

      await tester.pumpWidget(_wrap(const AboutPage()));
      await tester.pumpAndSettle();

      expect(find.text('贡献者'), findsOneWidget);
      expect(find.text('Claude Code'), findsOneWidget);
      expect(find.text('作者的话'), findsOneWidget);
      expect(find.text('免责声明'), findsOneWidget);
      expect(find.textContaining('音乐版权归网易云音乐'), findsOneWidget);
      expect(find.text('技术栈与开源'), findsOneWidget);
      expect(find.text('Flutter 3.50'), findsOneWidget);
      expect(find.textContaining('HarmonyOS Sans'), findsOneWidget);
      expect(find.text('NeteaseCloudMusicApi Enhanced'), findsOneWidget);
    });

    testWidgets('手持端形态显示品牌行与返回键', (tester) async {
      int backs = 0;
      await tester.pumpWidget(_wrap(
        AboutPage(isMobile: true, onBack: () => backs += 1),
      ));
      await tester.pumpAndSettle();

      expect(find.text('关于'), findsOneWidget);
      // 品牌行 + 大标题各一处
      expect(find.text('哲听'), findsNWidgets(2));
      expect(find.byIcon(Icons.arrow_back), findsOneWidget);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(backs, 1);
    });
  });

  group('ZtPlaylistEdit 纯逻辑', () {
    test('简介改过时 applyTo 按编辑结果写回，未改时保留原副标题', () {
      const ZtPlaylistEdit cleared = ZtPlaylistEdit(
        name: '雾中来信',
        description: '',
        tags: <String>['民谣'],
        isPrivate: false,
        initialName: '雾中来信',
        initialDescription: '循环中 · 12 首',
        original: _fogPlaylist,
      );
      expect(cleared.isNew, isFalse);
      expect(cleared.nameChanged, isFalse);
      // 留空提交算「清空简介」：applyTo 与 descriptionChanged 语义一致，副标题跟着清空。
      expect(cleared.descriptionChanged, isTrue);
      expect(cleared.applyTo(_fogPlaylist).subtitle, '');

      const ZtPlaylistEdit untouched = ZtPlaylistEdit(
        name: '雾中来信',
        description: '循环中 · 12 首',
        tags: <String>['民谣'],
        isPrivate: false,
        initialName: '雾中来信',
        initialDescription: '循环中 · 12 首',
        original: _fogPlaylist,
      );
      expect(untouched.descriptionChanged, isFalse);
      expect(untouched.applyTo(_fogPlaylist).subtitle, '循环中 · 12 首');

      final ZtPlaylistEdit overwrite = ZtPlaylistEdit(
        name: ' 雾中来信 ',
        description: '雨天循环',
        tags: <String>['民谣', '电子'],
        isPrivate: true,
        initialName: '雾中来信',
        initialDescription: '循环中 · 12 首',
      );
      expect(overwrite.isNew, isTrue);
      expect(overwrite.applyTo(_fogPlaylist).subtitle, '雨天循环');
      expect(overwrite.applyTo(_fogPlaylist).trackCount, 12);
    });
  });
}
