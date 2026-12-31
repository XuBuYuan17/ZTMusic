import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart';
import 'package:zt_flutter_exp/src/api/ncm_client.dart';
import 'package:zt_flutter_exp/src/models/models.dart';
import 'package:zt_flutter_exp/src/services/music_service.dart';
import 'package:zt_flutter_exp/src/state/account_providers.dart';

/// 假核心：记录每次收到的入参，按顺序回灌预置出参（用尽后重复最后一条）。
class _FakeCore {
  _FakeCore(this.responses);

  final List<Map<String, dynamic>> responses;
  final List<Map<String, dynamic>> requests = <Map<String, dynamic>>[];

  Map<String, dynamic> handle(Map<String, dynamic> request) {
    requests.add(request);
    final int index = requests.length - 1;
    return index < responses.length ? responses[index] : responses.last;
  }
}

Map<String, dynamic> _coreResponse({
  String body = '{"code":200}',
  int status = 200,
  bool? ok,
  String? cookie,
  String? error,
}) {
  return <String, dynamic>{
    'ok': ok ?? (status >= 200 && status < 300),
    'status': status,
    'body': body,
    'cookie': cookie,
    'error': error,
  };
}

const int _fixedMs = 1700000000000;

DateTime _fixedClock() => DateTime.fromMillisecondsSinceEpoch(_fixedMs);

Map<String, dynamic> _paramsOf(Map<String, dynamic> payload) =>
    payload['params'] as Map<String, dynamic>;

MusicService _serviceWith(_FakeCore core, {CookieJar? jar}) {
  return MusicService(
    client: NcmClient(
      transport: ApiTransport(coreRequest: core.handle, cookieJar: jar),
      clock: _fixedClock,
    ),
  );
}

ProviderContainer _containerWith(_FakeCore core, {CookieJar? jar}) {
  final MusicService service = _serviceWith(core, jar: jar);
  final ProviderContainer container = ProviderContainer(
    overrides: [musicServiceProvider.overrideWithValue(service)],
  );
  addTearDown(container.dispose);
  return container;
}

const String _searchBody = '''
{"code":200,"result":{"songCount":3,"songs":[
  {"id":1001,"name":"晴天","ar":[{"name":"周杰伦"}],"al":{"name":"叶惠美","picUrl":"https://p1.music.126.net/a.jpg"},"dt":269000},
  {"id":"1002","name":"七里香","ar":[{"name":"周杰伦"},{"name":"方文山"}],"al":{"name":"七里香"},"dt":299000},
  {"name":"缺少id","ar":[{"name":"无名"}]}
]}}
''';

const String _playlistBody = '''
{"code":200,"playlist":{
  "id":9001,"name":"私人雷达","trackCount":2,"creator":{"nickname":"小明"},
  "coverImgUrl":"https://p1.music.126.net/p.jpg",
  "tracks":[
    {"id":1,"name":"甲曲","ar":[{"name":"甲"}],"al":{"name":"专辑一"},"dt":60000},
    {"id":2,"name":"乙曲","ar":[{"name":"乙"}],"al":{"name":"专辑二"},"dt":120000}
  ]
}}
''';

const String _recommendBody = '''
{"code":200,"data":{"dailySongs":[
  {"id":2001,"name":"稻香","ar":[{"name":"周杰伦"}],"al":{"name":"魔杰座"},"dt":223000}
]}}
''';

const String _personalizedBody = '''
{"code":200,"result":[
  {"id":11,"name":"每日推荐","picUrl":"https://x/y.jpg","trackCount":30},
  {"id":12,"name":"歌单二","trackCount":5}
]}
''';

const String _accountBody = '''
{"code":200,"account":{"id":42,"userName":"小哲","anonimousUser":false},
 "profile":{"userId":42,"nickname":"小哲","avatarUrl":"https://p1.music.126.net/avatar.jpg"}}
''';

const String _lyricBody = '''
{"code":200,"lrc":{"version":1,"lyric":"[00:00.00] 晴天 - 周杰伦\\n[00:30.00] 故事的小黄花"},"tlyric":{"lyric":""}}
''';

void main() {
  group('MusicService 映射', () {
    test('searchSongs 映射 result.songs 并带上搜索参数', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _searchBody),
      ]);
      final MusicService service = _serviceWith(core);

      final ServiceResult<List<ZtTrack>> result =
          await service.searchSongs('周杰伦', limit: 10, offset: 20);

      expect(result.ok, isTrue);
      expect(result.status, 200);
      expect(result.value, isNotNull);
      final List<ZtTrack> tracks = result.value!;
      expect(tracks.length, 2);
      expect(tracks[0].id, '1001');
      expect(tracks[0].title, '晴天');
      expect(tracks[0].artist, '周杰伦');
      expect(tracks[0].album, '叶惠美');
      expect(tracks[0].duration, '4:29');
      expect(tracks[1].id, '1002');
      expect(tracks[1].artist, '周杰伦 / 方文山');

      final Map<String, dynamic> payload = core.requests.single;
      expect(payload['endpoint'], '/search');
      expect(payload['method'], 'GET');
      final Map<String, dynamic> params = _paramsOf(payload);
      expect(params['keywords'], '周杰伦');
      expect(params['limit'], 10);
      expect(params['offset'], 20);
      expect(params['type'], 1);
    });

    test('searchSongs 响应缺 result 返回 ok=false 且不抛', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"result":null}'),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core).searchSongs('x');

      expect(result.ok, isFalse);
      expect(result.value, isNull);
      expect(result.error, contains('result'));
      expect(result.status, 200);
    });

    test('songUrl 解析 data[0].url，默认请求 standard 档位', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(
          body: '{"code":200,"data":[{"id":1001,"url":"https://m7.music.126.net/a.mp3","level":"standard"}]}',
        ),
      ]);
      final ServiceResult<String> result =
          await _serviceWith(core).songUrl('1001');

      expect(result.ok, isTrue);
      expect(result.value, 'https://m7.music.126.net/a.mp3');
      final Map<String, dynamic> payload = core.requests.single;
      expect(payload['endpoint'], '/song/url/v1');
      final Map<String, dynamic> params = _paramsOf(payload);
      expect(params['id'], '1001');
      expect(params['level'], 'standard');
    });

    test('songUrl 空数组或 url 为 null 返回 ok=false 无可用播放地址', () async {
      final _FakeCore emptyCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"data":[]}'),
      ]);
      final ServiceResult<String> empty =
          await _serviceWith(emptyCore).songUrl('1001');
      expect(empty.ok, isFalse);
      expect(empty.value, isNull);
      expect(empty.error, '无可用播放地址');

      final _FakeCore nullUrlCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"data":[{"id":1001,"url":null}]}'),
      ]);
      final ServiceResult<String> nullUrl =
          await _serviceWith(nullUrlCore).songUrl('1001');
      expect(nullUrl.ok, isFalse);
      expect(nullUrl.error, '无可用播放地址');
    });

    test('songUrl 缺 data 或 data 形状不对返回 ok=false 且不抛', () async {
      final _FakeCore missingCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200}'),
      ]);
      final ServiceResult<String> missing =
          await _serviceWith(missingCore).songUrl('1001');
      expect(missing.ok, isFalse);
      expect(missing.error, contains('data'));

      final _FakeCore badShapeCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"data":{"url":"https://x/a.mp3"}}'),
      ]);
      final ServiceResult<String> badShape =
          await _serviceWith(badShapeCore).songUrl('1001');
      expect(badShape.ok, isFalse);
      expect(badShape.error, contains('格式'));
    });

    test('songDetail 映射 songs 并逗号拼接 ids；空 ids 不发请求', () async {
      final _FakeCore detailCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(
          body: '{"code":200,"songs":[{"id":1,"name":"甲曲","ar":[{"name":"甲"}],"al":{"name":"专辑一"},"dt":60000}]}',
        ),
      ]);
      final MusicService service = _serviceWith(detailCore);

      final ServiceResult<List<ZtTrack>> result =
          await service.songDetail(<String>['1', '2']);
      expect(result.ok, isTrue);
      expect(result.value!.length, 1);
      expect(result.value!.first.id, '1');
      expect(result.value!.first.title, '甲曲');
      final Map<String, dynamic> params = _paramsOf(detailCore.requests.single);
      expect(params['ids'], '1,2');
      expect(detailCore.requests.single['endpoint'], '/song/detail');

      final _FakeCore untouched = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"songs":[]}'),
      ]);
      final ServiceResult<List<ZtTrack>> empty =
          await _serviceWith(untouched).songDetail(const <String>[]);
      expect(empty.ok, isTrue);
      expect(empty.value, isEmpty);
      expect(untouched.requests, isEmpty);
    });

    test('lyric 取 lrc.lyric；缺 lrc 返回 ok=false', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _lyricBody),
      ]);
      final ServiceResult<String> result =
          await _serviceWith(core).lyric('1001');

      expect(result.ok, isTrue);
      expect(result.value, '[00:00.00] 晴天 - 周杰伦\n[00:30.00] 故事的小黄花');
      final Map<String, dynamic> payload = core.requests.single;
      expect(payload['endpoint'], '/lyric');
      expect(_paramsOf(payload)['id'], '1001');

      final _FakeCore missingCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"nolyric":true}'),
      ]);
      final ServiceResult<String> missing =
          await _serviceWith(missingCore).lyric('1001');
      expect(missing.ok, isFalse);
      expect(missing.error, contains('lrc'));
    });

    test('likelist 把数字/字符串 id 统一成字符串列表，跳过无效项', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"ids":[111,222,"333","",null,true]}'),
      ]);
      final ServiceResult<List<String>> result =
          await _serviceWith(core).likelist('42');

      expect(result.ok, isTrue);
      expect(result.value, <String>['111', '222', '333']);
      final Map<String, dynamic> payload = core.requests.single;
      expect(payload['endpoint'], '/likelist');
      expect(_paramsOf(payload)['uid'], '42');

      final _FakeCore missingCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200}'),
      ]);
      final ServiceResult<List<String>> missing =
          await _serviceWith(missingCore).likelist('42');
      expect(missing.ok, isFalse);
      expect(missing.error, contains('ids'));
    });

    test('playlistDetail 映射 playlist 及 tracks', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _playlistBody),
      ]);
      final ServiceResult<ZtPlaylist> result =
          await _serviceWith(core).playlistDetail('9001');

      expect(result.ok, isTrue);
      final ZtPlaylist playlist = result.value!;
      expect(playlist.id, '9001');
      expect(playlist.name, '私人雷达');
      expect(playlist.trackCount, 2);
      expect(playlist.subtitle, '2 首 · 小明');
      expect(playlist.tracks.map((ZtTrack t) => t.id).toList(), <String>['1', '2']);
      expect(core.requests.single['endpoint'], '/playlist/detail');
      expect(_paramsOf(core.requests.single)['id'], '9001');

      final _FakeCore missingCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"playlist":null}'),
      ]);
      final ServiceResult<ZtPlaylist> missing =
          await _serviceWith(missingCore).playlistDetail('9001');
      expect(missing.ok, isFalse);
      expect(missing.error, contains('playlist'));
    });

    test('recommendSongs 映射 data.dailySongs 并携带 cookie', () async {
      final CookieJar jar = CookieJar()..set('MUSIC_U=abc123');
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _recommendBody),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core, jar: jar).recommendSongs();

      expect(result.ok, isTrue);
      expect(result.value!.length, 1);
      expect(result.value!.first.id, '2001');
      expect(result.value!.first.title, '稻香');
      final Map<String, dynamic> payload = core.requests.single;
      expect(payload['endpoint'], '/recommend/songs');
      expect(payload['cookie'], contains('MUSIC_U=abc123'));

      final _FakeCore missingCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"data":null}'),
      ]);
      final ServiceResult<List<ZtTrack>> missing =
          await _serviceWith(missingCore).recommendSongs();
      expect(missing.ok, isFalse);
      expect(missing.error, contains('dailySongs'));
    });

    test('personalized 映射 result 数组为歌单列表', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _personalizedBody),
      ]);
      final ServiceResult<List<ZtPlaylist>> result =
          await _serviceWith(core).personalized();

      expect(result.ok, isTrue);
      expect(result.value!.length, 2);
      expect(result.value![0].id, '11');
      expect(result.value![0].name, '每日推荐');
      expect(result.value![0].trackCount, 30);
      expect(result.value![1].name, '歌单二');
      expect(core.requests.single['endpoint'], '/personalized');

      final _FakeCore missingCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200}'),
      ]);
      final ServiceResult<List<ZtPlaylist>> missing =
          await _serviceWith(missingCore).personalized();
      expect(missing.ok, isFalse);
      expect(missing.error, contains('result'));
    });

    test('userAccount 解析 profile/account 并走 POST', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _accountBody),
      ]);
      final ServiceResult<ZtAccountInfo> result =
          await _serviceWith(core).userAccount();

      expect(result.ok, isTrue);
      final ZtAccountInfo info = result.value!;
      expect(info.uid, '42');
      expect(info.nickname, '小哲');
      expect(info.avatarUrl, 'https://p1.music.126.net/avatar.jpg');
      final Map<String, dynamic> payload = core.requests.single;
      expect(payload['endpoint'], '/user/account');
      expect(payload['method'], 'POST');
      expect(payload['body'], isEmpty);
    });

    test('userAccount 未登录（code 301 / profile 为空）返回 ok=false 不抛', () async {
      final _FakeCore codeCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":301,"message":"需要登录"}'),
      ]);
      final ServiceResult<ZtAccountInfo> codeResult =
          await _serviceWith(codeCore).userAccount();
      expect(codeResult.ok, isFalse);
      expect(codeResult.value, isNull);
      expect(codeResult.error, '需要登录');

      final _FakeCore nullCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"account":null,"profile":null}'),
      ]);
      final ServiceResult<ZtAccountInfo> nullResult =
          await _serviceWith(nullCore).userAccount();
      expect(nullResult.ok, isFalse);
      expect(nullResult.value, isNull);
      expect(nullResult.error, contains('未登录'));

      final _FakeCore emptyCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: ''),
      ]);
      final ServiceResult<ZtAccountInfo> emptyResult =
          await _serviceWith(emptyCore).userAccount();
      expect(emptyResult.ok, isFalse);
      expect(emptyResult.value, isNull);
    });
  });

  group('MusicService 失败路径', () {
    test('HTTP 500 返回 ok=false 并带错误文案', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(status: 500, ok: false, error: 'gateway down'),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core).searchSongs('x');

      expect(result.ok, isFalse);
      expect(result.value, isNull);
      expect(result.error, 'gateway down');
      expect(result.status, 500);
    });

    test('HTTP 200 但非 JSON 返回 ok=false 且不抛', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '<html>bad gateway</html>'),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core).searchSongs('x');

      expect(result.ok, isFalse);
      expect(result.value, isNull);
      expect(result.error, contains('not JSON'));
    });

    test('核心抛异常 / 无核降级都收成 ok=false 且不抛', () async {
      final MusicService throwing = MusicService(
        client: NcmClient(
          transport: ApiTransport(
            coreRequest: (Map<String, dynamic> request) => throw StateError('boom'),
          ),
        ),
      );
      final ServiceResult<List<ZtTrack>> thrown =
          await throwing.searchSongs('x');
      expect(thrown.ok, isFalse);
      expect(thrown.error, contains('boom'));

      final MusicService emptyResponse = MusicService(
        client: NcmClient(
          transport: ApiTransport(
            coreRequest: (Map<String, dynamic> request) => <String, dynamic>{
              'ok': true,
              'status': 200,
              'body': '{"code":200}',
              'cookie': null,
              'error': null,
            },
          ),
        ),
      );
      final ServiceResult<String> noData = await emptyResponse.songUrl('1');
      expect(noData.ok, isFalse);
      expect(noData.error, contains('data'));
    });

    test('业务 code 非 200 时 ok=false 并透传 message', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":-460,"message":"Cheating"}'),
      ]);
      final ServiceResult<List<ZtTrack>> result =
          await _serviceWith(core).searchSongs('x');

      expect(result.ok, isFalse);
      expect(result.value, isNull);
      expect(result.error, 'Cheating');
      expect(result.status, 200);
    });
  });

  group('AccountController', () {
    test('初始态为未登录', () {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _accountBody),
      ]);
      final ProviderContainer container = _containerWith(core);

      final AccountState state = container.read(accountProvider);
      expect(state.loggedIn, isFalse);
      expect(state.uid, isNull);
      expect(state.nickname, isEmpty);
      expect(state.avatarUrl, isNull);
      expect(state.cookieLoaded, isFalse);
      expect(core.requests, isEmpty);
    });

    test('refresh 成功后更新登录态与账号资料', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _accountBody),
      ]);
      final ProviderContainer container = _containerWith(core);
      final AccountController controller =
          container.read(accountProvider.notifier);

      await controller.refresh();

      final AccountState state = container.read(accountProvider);
      expect(state.loggedIn, isTrue);
      expect(state.uid, '42');
      expect(state.nickname, '小哲');
      expect(state.avatarUrl, 'https://p1.music.126.net/avatar.jpg');
      expect(core.requests.single['endpoint'], '/user/account');
    });

    test('refresh 失败（未登录 / 网络错误）回到未登录且清空资料', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _accountBody),
        _coreResponse(body: '{"code":301,"message":"需要登录"}'),
      ]);
      final ProviderContainer container = _containerWith(core);
      final AccountController controller =
          container.read(accountProvider.notifier);

      await controller.refresh();
      expect(container.read(accountProvider).loggedIn, isTrue);

      await controller.refresh();
      final AccountState state = container.read(accountProvider);
      expect(state.loggedIn, isFalse);
      expect(state.uid, isNull);
      expect(state.nickname, isEmpty);
      expect(state.avatarUrl, isNull);

      final _FakeCore downCore = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(status: 502, ok: false, error: 'bad gateway'),
      ]);
      final ProviderContainer downContainer = _containerWith(downCore);
      await downContainer.read(accountProvider.notifier).refresh();
      expect(downContainer.read(accountProvider).loggedIn, isFalse);
    });

    test('logout 清空状态与请求层 cookie', () async {
      final CookieJar jar = CookieJar()..set('MUSIC_U=abc123');
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: _accountBody),
      ]);
      final ProviderContainer container = _containerWith(core, jar: jar);
      final AccountController controller =
          container.read(accountProvider.notifier);

      await controller.refresh();
      expect(container.read(accountProvider).loggedIn, isTrue);
      expect(jar.isLoggedIn(), isTrue);

      await controller.logout();

      final AccountState state = container.read(accountProvider);
      expect(state.loggedIn, isFalse);
      expect(state.uid, isNull);
      expect(state.nickname, isEmpty);
      expect(state.avatarUrl, isNull);
      expect(state.cookieLoaded, isFalse);
      expect(jar.isLoggedIn(), isFalse);
      expect(jar.raw(), isEmpty);
    });
  });
}
