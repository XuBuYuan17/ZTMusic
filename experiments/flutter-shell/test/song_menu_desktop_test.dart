import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/features/song_menu/add_to_playlist_sheet.dart';
import 'package:zt_flutter_exp/src/features/song_menu/song_context_menu.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/shell/window_driver.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/like_providers.dart';
import 'package:zt_flutter_exp/src/state/playlist_actions_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';
import 'package:zt_flutter_exp/src/theme/app_theme.dart';
import 'package:zt_flutter_exp/src/widgets/track_tile.dart';

const ZtTrack _track = ZtTrack(
  id: 'menu-9001',
  title: '右键菜单测试曲',
  artist: '菜单歌手',
  album: '菜单专辑',
  duration: '3:21',
  coverColors: <Color>[Color(0xFF123456), Color(0xFF654321)],
  coverLabel: '菜',
);

const AccountState _loggedIn = AccountState(loggedIn: true, uid: '42');

void main() {
  group('桌面歌曲菜单入口与定位', () {
    testWidgets('TrackTile 右键按指针打开 278px 浮层，不触发播放', (tester) async {
      _useDesktopViewport(tester);
      final ProviderContainer container = _container();
      await tester.pumpWidget(
        _app(
          container,
          const Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: EdgeInsets.all(40),
              child: SizedBox(
                width: 480,
                height: 58,
                child: TrackTile(track: _track),
              ),
            ),
          ),
        ),
      );
      final PlayerState before = container.read(playerProvider);
      final Rect tile = tester.getRect(find.byType(TrackTile));
      final Offset point = Offset(tile.left + 240, tile.top + 22);

      await tester.tapAt(point, buttons: kSecondaryButton);
      await tester.pumpAndSettle();

      final Finder popup = find.byKey(const ValueKey<String>('song-popup'));
      expect(popup, findsOneWidget);
      final Rect rect = tester.getRect(popup);
      expect(rect.width, 278);
      expect(rect.left, closeTo(point.dx, 0.5));
      expect(rect.top, closeTo(point.dy, 0.5));
      for (final String label in <String>[
        '立即播放',
        '下一首播放',
        '加入播放队列',
        '喜欢',
        '添加到歌单',
        '查看歌手',
        '查看专辑',
        '复制歌曲名',
        '复制链接',
        '分享',
        '歌曲信息',
        '从歌单移除',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('占位'), findsOneWidget, reason: '分享明确标注占位');
      expect(find.text('歌曲操作'), findsNothing, reason: '桌面头部不再显示移动端小标题');
      expect(find.byType(BottomSheet), findsNothing);
      expect(container.read(playerProvider).playing, before.playing);
      expect(container.read(playerProvider).index, before.index);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(popup, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TrackTile 的「更多」按按钮中心打开同一浮层', (tester) async {
      _useDesktopViewport(tester);
      final ProviderContainer container = _container();
      await tester.pumpWidget(
        _app(
          container,
          const Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: EdgeInsets.all(40),
              child: SizedBox(
                width: 480,
                height: 58,
                child: TrackTile(track: _track),
              ),
            ),
          ),
        ),
      );
      final Finder more = find.byIcon(Icons.more_horiz);
      expect(more, findsOneWidget);
      expect(find.bySemanticsLabel('歌曲操作'), findsOneWidget);
      final Offset center = tester.getCenter(more);
      await tester.tap(more);
      await tester.pumpAndSettle();

      final Rect rect = tester.getRect(
        find.byKey(const ValueKey<String>('song-popup')),
      );
      expect(rect.width, 278);
      expect(rect.left, closeTo(center.dx, 0.5));
      expect(rect.top, closeTo(center.dy, 0.5));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    });

    testWidgets('避开 54px 标题安全区，越过右边和底边时向内钳制', (tester) async {
      _useDesktopViewport(tester, size: const Size(1000, 700));
      final ProviderContainer container = _container(chrome: true);
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(40, 2)),
        ),
      );
      await tester.tap(find.text('打开菜单'));
      await tester.pumpAndSettle();
      Rect rect = tester.getRect(
        find.byKey(const ValueKey<String>('song-popup')),
      );
      expect(rect.top, 66, reason: 'Windows 标题安全区 54 + 外边距 12');
      expect(rect.left, 40);
      expect(rect.height, lessThanOrEqualTo(620));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(990, 690)),
        ),
      );
      await tester.tap(find.text('打开菜单'));
      await tester.pumpAndSettle();
      rect = tester.getRect(find.byKey(const ValueKey<String>('song-popup')));
      expect(rect.right, closeTo(1000 - 12, 0.5));
      expect(rect.bottom, closeTo(700 - 12, 0.5));
      expect(rect.width, 278);
      expect(rect.height, lessThanOrEqualTo(620));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    });

    testWidgets('方向键移动到下一行，Enter 激活；Esc 关闭', (tester) async {
      _useDesktopViewport(tester);
      final ProviderContainer container = _container();
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      final int initialLength = container.read(playerProvider).queue.length;
      final int initialIndex = container.read(playerProvider).index;
      await tester.tap(find.text('打开菜单'));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(container.read(playerProvider).queue.length, initialLength + 1);
      expect(
          container.read(playerProvider).queue[initialIndex + 1].id, _track.id);
      expect(find.text('已设为下一首播放'), findsOneWidget);
      await _drainSnackBar(tester);
      expect(find.byKey(const ValueKey<String>('song-popup')), findsNothing);
    });
  });

  group('桌面主菜单动作', () {
    testWidgets('立即播放、下一首播放、加入播放队列接到真实队列', (tester) async {
      _useDesktopViewport(tester);
      final ProviderContainer container = _container();
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      final List<ZtTrack> initialQueue = container.read(playerProvider).queue;
      final int initialIndex = container.read(playerProvider).index;

      await _openMenu(tester);
      await tester.tap(find.text('下一首播放'));
      await tester.pumpAndSettle();
      expect(
          container.read(playerProvider).queue.length, initialQueue.length + 1);
      expect(
          container.read(playerProvider).queue[initialIndex + 1].id, _track.id);
      expect(find.text('已设为下一首播放'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('song-popup')), findsNothing);
      await _drainSnackBar(tester);

      await _openMenu(tester);
      await tester.tap(find.text('加入播放队列'));
      await tester.pumpAndSettle();
      expect(container.read(playerProvider).queue.last.id, _track.id);
      expect(find.text('已加入播放队列'), findsOneWidget);
      await _drainSnackBar(tester);

      await _openMenu(tester);
      await tester.tap(find.text('立即播放'));
      await tester.pumpAndSettle();
      expect(container.read(playerProvider).track.id, _track.id);
      expect(container.read(playerProvider).playing, isTrue);
      expect(find.text('已开始播放「${_track.title}」'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('空队列：下一首直接起播，加入队列只入队不播放', (tester) async {
      _useDesktopViewport(tester);
      final ProviderContainer container = _container();
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      container.read(playerProvider.notifier).clearQueue();
      await tester.pump();

      await _openMenu(tester);
      await tester.tap(find.text('下一首播放'));
      await tester.pumpAndSettle();
      expect(container.read(playerProvider).queue.map((ZtTrack t) => t.id),
          <String>[_track.id]);
      expect(container.read(playerProvider).playing, isTrue);
      expect(find.text('开始播放'), findsOneWidget);
      await _drainSnackBar(tester);

      container.read(playerProvider.notifier).clearQueue();
      await tester.pump();
      await _openMenu(tester);
      await tester.tap(find.text('加入播放队列'));
      await tester.pumpAndSettle();
      expect(container.read(playerProvider).queue.map((ZtTrack t) => t.id),
          <String>[_track.id]);
      expect(container.read(playerProvider).playing, isFalse);
      expect(find.text('已加入播放队列'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('队列满 500 时插入下一首截尾、尾追加提示已满', (tester) async {
      _useDesktopViewport(tester);
      final ProviderContainer container = _container();
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      final List<ZtTrack> fullQueue = List<ZtTrack>.generate(
        500,
        (int i) => ZtTrack(
          id: 'q-$i',
          title: '队列 $i',
          artist: '歌手',
          album: '专辑',
          duration: '3:00',
          coverColors: const <Color>[Color(0xFF111111), Color(0xFF222222)],
          coverLabel: '队',
        ),
      );
      container.read(playerProvider.notifier).playQueue(fullQueue);
      await tester.pump();

      await _openMenu(tester);
      await tester.tap(find.text('下一首播放'));
      await tester.pumpAndSettle();
      final PlayerState afterNext = container.read(playerProvider);
      expect(afterNext.queue.length, 500);
      expect(afterNext.queue[1].id, _track.id);
      expect(afterNext.queue.last.id, 'q-498');
      await _drainSnackBar(tester);

      await _openMenu(tester);
      await tester.tap(find.text('加入播放队列'));
      await tester.pumpAndSettle();
      expect(container.read(playerProvider).queue.length, 500);
      expect(find.text('播放队列已满'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('喜欢就地切换、信息展开收起、查看歌手和专辑跳转并关闭', (tester) async {
      _useDesktopViewport(tester);
      final ProviderContainer container = _container();
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      await _openMenu(tester);
      await tester.tap(find.text('喜欢'));
      await tester.pumpAndSettle();
      expect(find.text('取消喜欢'), findsOneWidget);
      expect(find.text('已喜欢「${_track.title}」（演示）'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('song-popup')), findsOneWidget);
      await _drainSnackBar(tester);

      await tester.tap(find.text('歌曲信息'));
      await tester.pumpAndSettle();
      expect(find.text('收起'), findsOneWidget);
      expect(find.text('专辑'), findsOneWidget);
      expect(find.text('时长'), findsOneWidget);
      expect(find.text('${_track.artist} · ${_track.duration}'), findsNothing);
      await tester.tap(find.text('歌曲信息'));
      await tester.pumpAndSettle();
      expect(find.text('展开'), findsOneWidget);
      expect(find.text('时长'), findsNothing);

      await tester.tap(find.text('查看专辑'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('song-popup')), findsNothing);
      expect(container.read(activeViewProvider), ZtView.album);

      container.read(activeViewProvider.notifier).state = ZtView.library;
      await tester.pump();
      await _openMenu(tester);
      await tester.tap(find.text('查看歌手'));
      await tester.pumpAndSettle();
      expect(container.read(activeViewProvider), ZtView.artist);
    });

    testWidgets('复制歌曲名、复制链接写入剪贴板，分享占位有提示', (tester) async {
      _useDesktopViewport(tester);
      final List<MethodCall> calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform,
              (MethodCall call) async {
        calls.add(call);
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final ProviderContainer container = _container();
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );

      await _openMenu(tester);
      await tester.tap(find.text('复制歌曲名'));
      await tester.pumpAndSettle();
      expect(
        calls.last.arguments,
        <String, dynamic>{'text': _track.title},
      );
      expect(find.text('已复制歌曲名'), findsOneWidget);
      await _drainSnackBar(tester);

      await _openMenu(tester);
      await tester.tap(find.text('复制链接'));
      await tester.pumpAndSettle();
      expect(
        calls.last.arguments,
        <String, dynamic>{
          'text': 'https://music.163.com/#/song?id=${_track.id}',
        },
      );
      expect(find.text('已复制歌曲链接'), findsOneWidget);
      await _drainSnackBar(tester);

      await _openMenu(tester);
      await tester.tap(find.text('分享'));
      await tester.pumpAndSettle();
      expect(find.text('已生成分享链接（演示）'), findsOneWidget);
      await _drainSnackBar(tester);
    });
  });

  group('桌面「添加到歌单 / 从歌单移除」子面板', () {
    testWidgets('子面板切到 310px：返回回主菜单，列表有加载与空态', (tester) async {
      _useDesktopViewport(tester);
      final Completer<ServiceResult<List<ZtPlaylist>>> gate =
          Completer<ServiceResult<List<ZtPlaylist>>>();
      final _FakeMenuService service = _FakeMenuService()
        ..myPlaylistsGate = gate;
      final ProviderContainer container = _container(
          playlistAvailable: true, account: _loggedIn, service: service);
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );

      await _openMenu(tester);
      await tester.tap(find.text('添加到歌单'));
      await tester.pump();
      await tester.pump();
      expect(find.text('返回'), findsOneWidget);
      expect(find.text('正在加载歌单…'), findsOneWidget);
      expect(find.text('新建歌单'), findsNothing);
      expect(
          tester
              .getRect(find.byKey(const ValueKey<String>('song-popup')))
              .width,
          310);
      expect(service.myPlaylistsUids, <String>['42']);

      gate.complete(const ServiceResult<List<ZtPlaylist>>.ok(<ZtPlaylist>[]));
      await tester.pumpAndSettle();
      expect(find.text('没有可用歌单'), findsOneWidget);

      await tester.tap(find.text('返回'));
      await tester.pumpAndSettle();
      expect(find.text('返回'), findsNothing);
      expect(find.text('立即播放'), findsOneWidget);
      expect(
          tester
              .getRect(find.byKey(const ValueKey<String>('song-popup')))
              .width,
          278);
    });

    testWidgets('核可用列表加歌：在途禁用全部行并显示处理中，成功提示后返回主菜单', (tester) async {
      _useDesktopViewport(tester);
      final Completer<ServiceResult<bool>> addGate =
          Completer<ServiceResult<bool>>();
      final _FakeMenuService service = _FakeMenuService()
        ..myPlaylistsValue = <ZtPlaylist>[
          _playlist('111', '晨间通勤', 23),
          _playlist('222', '深夜工作', 3),
        ]
        ..addGate = addGate;
      final ProviderContainer container = _container(
          playlistAvailable: true, account: _loggedIn, service: service);
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      await _openMenu(tester);
      await tester.tap(find.text('添加到歌单'));
      await tester.pumpAndSettle();
      expect(find.text('晨间通勤'), findsOneWidget);
      expect(find.text('23 首'), findsOneWidget);
      expect(find.text('新建歌单'), findsNothing);

      await tester.tap(find.text('晨间通勤'));
      await tester.pump();
      expect(service.addCalls.length, 1);
      expect(service.addCalls.single.playlistId, '111');
      expect(service.addCalls.single.trackIds, <String>[_track.id]);
      expect(find.text('处理中'), findsOneWidget);
      expect(find.text('3 首'), findsOneWidget);
      // 其余行在途禁用，不会发出第二个请求。
      await tester.tap(find.text('深夜工作'));
      await tester.pump();
      expect(service.addCalls.length, 1);

      addGate.complete(const ServiceResult<bool>.ok(true));
      await tester.pumpAndSettle();
      expect(find.text('已添加到歌单'), findsOneWidget);
      expect(find.text('返回'), findsNothing);
      expect(find.text('立即播放'), findsOneWidget);
      expect(service.myPlaylistsUids.length, 2, reason: '打开加载一次 + 成功后刷新');
      await _drainSnackBar(tester);
    });

    testWidgets('加歌失败提示「添加失败」、留在子面板，加载失败可重试', (tester) async {
      _useDesktopViewport(tester);
      final _FakeMenuService service = _FakeMenuService()
        ..myPlaylistsValue = <ZtPlaylist>[_playlist('111', '晨间通勤', 23)]
        ..addResult = const ServiceResult<bool>.fail('无权限');
      final ProviderContainer container = _container(
          playlistAvailable: true, account: _loggedIn, service: service);
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      await _openMenu(tester);
      await tester.tap(find.text('添加到歌单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('晨间通勤'));
      await tester.pumpAndSettle();
      expect(find.text('添加失败'), findsOneWidget);
      expect(find.text('返回'), findsOneWidget);
      expect(service.myPlaylistsUids.length, 1, reason: '失败不刷新');
      await _drainSnackBar(tester);

      await tester.tap(find.text('返回'));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      final _FakeMenuService errorService = _FakeMenuService()
        ..myPlaylistsFailure =
            const ServiceResult<List<ZtPlaylist>>.fail('歌单加载失败');
      final ProviderContainer errorContainer = _container(
        playlistAvailable: true,
        account: _loggedIn,
        service: errorService,
      );
      await tester.pumpWidget(
        _app(
          errorContainer,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      await _openMenu(tester);
      await tester.tap(find.text('添加到歌单'));
      await tester.pumpAndSettle();
      expect(find.text('歌单加载失败'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      errorService
        ..myPlaylistsFailure = null
        ..myPlaylistsValue = <ZtPlaylist>[_playlist('333', '雨夜书房', 9)];
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('雨夜书房'), findsOneWidget);
      expect(find.text('9 首'), findsOneWidget);
    });

    testWidgets('从歌单移除走真实移除接口，成功回主菜单', (tester) async {
      _useDesktopViewport(tester);
      final _FakeMenuService service = _FakeMenuService()
        ..myPlaylistsValue = <ZtPlaylist>[_playlist('111', '晨间通勤', 23)];
      final ProviderContainer container = _container(
          playlistAvailable: true, account: _loggedIn, service: service);
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      await _openMenu(tester);
      await tester.tap(find.text('从歌单移除'));
      await tester.pumpAndSettle();
      expect(find.text('返回'), findsOneWidget);
      expect(find.text('晨间通勤'), findsOneWidget);
      await tester.tap(find.text('晨间通勤'));
      await tester.pumpAndSettle();
      expect(service.removeCalls.single.playlistId, '111');
      expect(service.removeCalls.single.trackIds, <String>[_track.id]);
      expect(find.text('已从歌单移除'), findsOneWidget);
      expect(find.text('返回'), findsNothing);
      expect(find.text('立即播放'), findsOneWidget);
      await _drainSnackBar(tester);
    });

    testWidgets('核可用但未登录 / 缺少 uid：提示并留在主菜单，不发请求', (tester) async {
      _useDesktopViewport(tester);
      final _FakeMenuService service = _FakeMenuService();
      final ProviderContainer container =
          _container(playlistAvailable: true, service: service);
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      await _openMenu(tester);
      await tester.tap(find.text('添加到歌单'));
      await tester.pumpAndSettle();
      expect(find.text('请先登录'), findsOneWidget);
      expect(find.text('返回'), findsNothing);
      expect(service.myPlaylistsUids, isEmpty);
      await _drainSnackBar(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      final ProviderContainer broken = _container(
        playlistAvailable: true,
        account: const AccountState(loggedIn: true),
        service: service,
      );
      await tester.pumpWidget(
        _app(
          broken,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      await _openMenu(tester);
      await tester.tap(find.text('从歌单移除'));
      await tester.pumpAndSettle();
      expect(find.text('登录状态异常'), findsOneWidget);
      expect(find.text('返回'), findsNothing);
      expect(service.myPlaylistsUids, isEmpty);
      await _drainSnackBar(tester);
    });

    testWidgets('核不可用：仍列演示歌单，点击本地提示并返回，不发请求', (tester) async {
      _useDesktopViewport(tester);
      final _FakeMenuService service = _FakeMenuService();
      final ProviderContainer container =
          _container(service: service, account: _loggedIn);
      await tester.pumpWidget(
        _app(
          container,
          const _MenuLauncher(track: _track, position: Offset(80, 90)),
        ),
      );
      await _openMenu(tester);
      await tester.tap(find.text('添加到歌单'));
      await tester.pumpAndSettle();
      expect(find.text('返回'), findsOneWidget);
      expect(find.text('私人雷达'), findsOneWidget);
      expect(find.text('新建歌单'), findsNothing);
      await tester.tap(find.text('私人雷达'));
      await tester.pumpAndSettle();
      expect(find.text('已添加到「私人雷达」（演示）'), findsOneWidget);
      expect(find.text('返回'), findsNothing);
      expect(find.text('立即播放'), findsOneWidget);
      expect(service.myPlaylistsUids, isEmpty);
      expect(service.addCalls, isEmpty);
      await _drainSnackBar(tester);
    });
  });

  testWidgets('手持端仍保留底部歌曲操作面板与直接打开的歌单面板', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ProviderContainer container = _container(
      account: _loggedIn,
      platform: TargetPlatform.android,
    );
    await tester.pumpWidget(
      _app(
        container,
        const Column(
          children: <Widget>[
            _MenuLauncher(track: _track, position: Offset(80, 90)),
            _AddSheetLauncher(),
          ],
        ),
      ),
    );
    await tester.tap(find.text('打开菜单'));
    await tester.pumpAndSettle();
    expect(find.text('歌曲操作'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('song-popup')), findsNothing);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开歌单'));
    await tester.pumpAndSettle();
    expect(find.text('添加到歌单'), findsOneWidget);
    expect(find.text('新建歌单'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
  });
}

void _useDesktopViewport(WidgetTester tester,
    {Size size = const Size(1000, 700)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _app(ProviderContainer container, Widget home) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: buildZtTheme(Brightness.dark),
      home: Scaffold(body: home),
    ),
  );
}

ProviderContainer _container({
  bool playlistAvailable = false,
  bool chrome = false,
  AccountState account = const AccountState(),
  _FakeMenuService? service,
  TargetPlatform platform = TargetPlatform.windows,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      platformProvider.overrideWithValue(platform),
      likeServiceAvailableProvider.overrideWithValue(false),
      playlistActionsAvailableProvider.overrideWithValue(playlistAvailable),
      accountProvider.overrideWith(() => _FakeAccountController(account)),
      if (chrome) windowChromeSupportedProvider.overrideWithValue(true),
      if (service != null) musicServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.text('打开菜单'));
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey<String>('song-popup')), findsOneWidget);
}

Future<void> _drainSnackBar(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
  expect(find.byType(SnackBar), findsNothing);
}

class _MenuLauncher extends StatelessWidget {
  const _MenuLauncher({required this.track, this.position});

  final ZtTrack track;
  final Offset? position;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: TextButton(
          onPressed: () =>
              showSongContextMenu(context, track: track, position: position),
          child: const Text('打开菜单'),
        ),
      ),
    );
  }
}

class _AddSheetLauncher extends StatelessWidget {
  const _AddSheetLauncher();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: TextButton(
          onPressed: () => showAddToPlaylistSheet(context, track: _track),
          child: const Text('打开歌单'),
        ),
      ),
    );
  }
}

class _FakeAccountController extends AccountController {
  _FakeAccountController(this.account);

  final AccountState account;

  @override
  AccountState build() => account;
}

class _WriteCall {
  _WriteCall(this.playlistId, this.trackIds);

  final String playlistId;
  final List<String> trackIds;
}

Map<String, dynamic> _unavailableCore(Map<String, dynamic> request) {
  return const <String, dynamic>{
    'ok': false,
    'status': 0,
    'body': '',
    'cookie': null,
    'error': 'zt_core unavailable',
  };
}

class _FakeMenuService extends MusicService {
  _FakeMenuService() : super(coreRequest: _unavailableCore);

  List<ZtPlaylist>? myPlaylistsValue;
  ServiceResult<List<ZtPlaylist>>? myPlaylistsFailure;
  Completer<ServiceResult<List<ZtPlaylist>>>? myPlaylistsGate;
  ServiceResult<bool>? addResult;
  Completer<ServiceResult<bool>>? addGate;
  ServiceResult<bool>? removeResult;

  final List<String> myPlaylistsUids = <String>[];
  final List<_WriteCall> addCalls = <_WriteCall>[];
  final List<_WriteCall> removeCalls = <_WriteCall>[];

  @override
  Future<ServiceResult<List<ZtPlaylist>>> myPlaylists(String uid) {
    myPlaylistsUids.add(uid);
    final Completer<ServiceResult<List<ZtPlaylist>>>? gate = myPlaylistsGate;
    if (gate != null) return gate.future;
    final ServiceResult<List<ZtPlaylist>>? failure = myPlaylistsFailure;
    if (failure != null)
      return Future<ServiceResult<List<ZtPlaylist>>>.value(failure);
    return Future<ServiceResult<List<ZtPlaylist>>>.value(
      ServiceResult<List<ZtPlaylist>>.ok(
        myPlaylistsValue ?? const <ZtPlaylist>[],
      ),
    );
  }

  @override
  Future<ServiceResult<bool>> addTracksToPlaylist(
    String playlistId,
    List<String> trackIds,
  ) {
    addCalls.add(_WriteCall(playlistId, List<String>.of(trackIds)));
    final Completer<ServiceResult<bool>>? gate = addGate;
    if (gate != null) return gate.future;
    return Future<ServiceResult<bool>>.value(
      addResult ?? const ServiceResult<bool>.ok(true),
    );
  }

  @override
  Future<ServiceResult<bool>> removeTracksFromPlaylist(
    String playlistId,
    List<String> trackIds,
  ) {
    removeCalls.add(_WriteCall(playlistId, List<String>.of(trackIds)));
    return Future<ServiceResult<bool>>.value(
      removeResult ?? const ServiceResult<bool>.ok(true),
    );
  }
}

ZtPlaylist _playlist(String id, String name, int trackCount) {
  return ZtPlaylist(
    id: id,
    name: name,
    subtitle: '小明',
    trackCount: trackCount,
    coverColors: const <Color>[Color(0xFF123456), Color(0xFF654321)],
    coverLabel: name.isEmpty ? '?' : String.fromCharCode(name.runes.first),
    tracks: const <ZtTrack>[],
  );
}
