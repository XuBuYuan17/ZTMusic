import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart';
import 'package:zt_flutter_exp/src/api/ncm_client.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/player/desktop_audio_engine.dart';
import 'package:zt_flutter_exp/src/player/playback_url_fetcher.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';
import 'package:zt_flutter_exp/src/state/providers.dart';

const ZtTrack _trackA = ZtTrack(
  id: '1001',
  title: '第一首',
  artist: '歌手甲',
  album: '专辑',
  duration: '3:00',
  coverColors: <Color>[Color(0xFF111111), Color(0xFF222222)],
  coverLabel: '一',
);

const ZtTrack _trackB = ZtTrack(
  id: '1002',
  title: '第二首',
  artist: '歌手乙',
  album: '专辑',
  duration: '4:00',
  coverColors: <Color>[Color(0xFF333333), Color(0xFF444444)],
  coverLabel: '二',
);

const ZtTrack _trackC = ZtTrack(
  id: 'blocked',
  title: '无版权',
  artist: '歌手丙',
  album: '专辑',
  duration: '2:00',
  coverColors: <Color>[Color(0xFF555555), Color(0xFF666666)],
  coverLabel: '三',
);

class _BackendCore {
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];

  Map<String, dynamic> handle(Map<String, dynamic> request) {
    requests.add(request);
    final String endpoint = request['endpoint'] as String;
    if (endpoint == '/login/qr/check') {
      return <String, dynamic>{
        'ok': true,
        'status': 200,
        'body': '{"code":803,"message":"授权登陆成功","cookie":"MUSIC_U=qr-token; __csrf=abc"}',
        'cookie': 'NMTID=header',
      };
    }
    if (endpoint == '/user/account') {
      return <String, dynamic>{
        'ok': true,
        'status': 200,
        'body':
            '{"code":200,"account":{"id":42},"profile":{"userId":42,"nickname":"扫码账号"}}',
      };
    }
    if (endpoint == '/song/url/v1') {
      final Object? id =
          (request['params'] as Map<String, dynamic>?)?['id'];
      final String url = id == _trackC.id
          ? 'null'
          : '"https://cdn.example.com/$id.mp3"';
      return <String, dynamic>{
        'ok': true,
        'status': 200,
        'body': '{"code":200,"data":[{"id":${jsonEncode(id)},"url":$url}]}',
      };
    }
    return <String, dynamic>{
      'ok': false,
      'status': 0,
      'body': '',
      'error': 'unexpected endpoint $endpoint',
    };
  }
}

class _FakeDesktopEngine implements DesktopAudioEngine {
  final StreamController<Duration> _position =
      StreamController<Duration>.broadcast();
  final StreamController<Duration> _duration =
      StreamController<Duration>.broadcast();
  final StreamController<bool> _playing =
      StreamController<bool>.broadcast();
  final StreamController<bool> _completed =
      StreamController<bool>.broadcast();
  final List<String> openedUrls = <String>[];

  @override
  bool get available => true;

  @override
  Stream<Duration> get positionStream => _position.stream;

  @override
  Stream<Duration> get durationStream => _duration.stream;

  @override
  Stream<bool> get playingStream => _playing.stream;

  @override
  Stream<bool> get completedStream => _completed.stream;

  @override
  Future<void> open(String url, {bool play = true}) async {
    openedUrls.add(url);
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setVolume(double volume0to1) async {}

  @override
  Future<void> dispose() async {
    await _position.close();
    await _duration.close();
    await _playing.close();
    await _completed.close();
  }
}

Future<void> _flush() async {
  for (int i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

MusicService _serviceWith(_BackendCore core) {
  return MusicService(
    client: NcmClient(
      transport: ApiTransport(coreRequest: core.handle),
      clock: () => DateTime.fromMillisecondsSinceEpoch(1700000000000),
    ),
  );
}

ProviderContainer _container(MusicService service, _FakeDesktopEngine engine) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      musicServiceProvider.overrideWithValue(service),
      playerProvider.overrideWith(
        () => PlayerController(
          urlFetcher: MusicServiceUrlFetcher(service).fetch,
          desktopEngine: engine,
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('扫码 803 保存 cookie → 账号资料刷新 → playTrack 带登录态取链并交给引擎', () async {
    final _BackendCore core = _BackendCore();
    final MusicService service = _serviceWith(core);
    final _FakeDesktopEngine engine = _FakeDesktopEngine();
    final ProviderContainer container = _container(service, engine);

    final NcmResult qr = await service.client.loginQrCheck('qr-key');
    expect(qr.data?['code'], 803);
    expect(
      service.cookies.normalized(),
      'MUSIC_U=qr-token; __csrf=abc; NMTID=header; os=pc',
    );

    await container.read(accountProvider.notifier).refresh();
    expect(container.read(accountProvider).loggedIn, isTrue);
    expect(container.read(accountProvider).nickname, '扫码账号');

    container.read(playerProvider.notifier).playTrack(_trackA);
    await _flush();

    final Map<String, dynamic> accountReq = core.requests
        .firstWhere((Map<String, dynamic> r) => r['endpoint'] == '/user/account');
    expect(accountReq['cookie'],
        'MUSIC_U=qr-token; __csrf=abc; NMTID=header; os=pc');
    final Map<String, dynamic> urlReq = core.requests
        .firstWhere((Map<String, dynamic> r) => r['endpoint'] == '/song/url/v1');
    expect(urlReq['cookie'],
        'MUSIC_U=qr-token; __csrf=abc; NMTID=header; os=pc');
    expect((urlReq['params'] as Map<String, dynamic>)['id'], _trackA.id);
    expect(engine.openedUrls, <String>['https://cdn.example.com/1001.mp3']);
    expect(container.read(playerProvider).nativeConnected, isTrue);
  });

  test('playQueue 替换队列后从指定曲目取直链并打开', () async {
    final _BackendCore core = _BackendCore();
    final MusicService service = _serviceWith(core);
    final _FakeDesktopEngine engine = _FakeDesktopEngine();
    final ProviderContainer container = _container(service, engine);
    await service.client.loginQrCheck('qr-key');

    container
        .read(playerProvider.notifier)
        .playQueue(<ZtTrack>[_trackA, _trackB], startIndex: 1);
    await _flush();

    expect(container.read(playerProvider).queue.map((ZtTrack t) => t.id),
        <String>[ _trackA.id, _trackB.id ]);
    expect(container.read(playerProvider).track.id, _trackB.id);
    expect(engine.openedUrls, <String>['https://cdn.example.com/1002.mp3']);
    expect(container.read(playerProvider).nativeConnected, isTrue);
  });

  test('已登录但歌曲无直链时降级：不调用引擎 open，队列状态保留', () async {
    final _BackendCore core = _BackendCore();
    final MusicService service = _serviceWith(core);
    final _FakeDesktopEngine engine = _FakeDesktopEngine();
    final ProviderContainer container = _container(service, engine);
    await service.client.loginQrCheck('qr-key');

    final ServiceResult<String> result = await service.songUrl(_trackC.id);
    expect(result.ok, isFalse);
    expect(result.error, '无可用播放地址');

    container.read(playerProvider.notifier).playTrack(_trackC);
    await _flush();
    expect(engine.openedUrls, isEmpty);
    expect(container.read(playerProvider).track.id, _trackC.id);
    expect(container.read(playerProvider).nativeConnected, isFalse);
    expect(container.read(playerProvider).playing, isTrue);
  });

  test('无 Rust 核时取链失败但不崩溃，桌面引擎不会被调用', () async {
    final MusicService service = MusicService();
    final _FakeDesktopEngine engine = _FakeDesktopEngine();
    final ProviderContainer container = _container(service, engine);

    final ServiceResult<String> result = await service.songUrl(_trackA.id);
    expect(result.ok, isFalse);
    expect(result.error, 'zt_core unavailable');

    container.read(playerProvider.notifier).playTrack(_trackA);
    await _flush();
    expect(engine.openedUrls, isEmpty);
    expect(container.read(playerProvider).nativeConnected, isFalse);
  });
}
