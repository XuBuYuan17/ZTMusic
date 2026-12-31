import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart';
import 'package:zt_flutter_exp/src/api/ncm_client.dart';
import 'package:zt_flutter_exp/src/api/ncm_endpoints.dart';
import 'package:zt_flutter_exp/src/api/netease_mapper.dart';
import 'package:zt_flutter_exp/src/models/models.dart';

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

Map<String, dynamic> _bodyOf(Map<String, dynamic> payload) =>
    payload['body'] as Map<String, dynamic>;

NcmClient _clientWith(_FakeCore core, {CookieJar? jar, DateTime Function()? clock}) {
  return NcmClient(
    transport: ApiTransport(coreRequest: core.handle, cookieJar: jar),
    clock: clock,
  );
}

void main() {
  group('NcmEndpoints 端点表', () {
    test('核心端点与原 client.ts 的 ncm 方法名/路径/方法对齐', () {
      expect(NcmEndpoints.searchSongs.endpoint, '/search');
      expect(NcmEndpoints.searchSongs.method, 'GET');
      expect(NcmEndpoints.searchSongs.requiresCookie, isFalse);
      expect(NcmEndpoints.cloudsearch.endpoint, '/cloudsearch');
      expect(NcmEndpoints.searchHot.endpoint, '/search/hot');
      expect(NcmEndpoints.songUrl.endpoint, '/song/url/v1');
      expect(NcmEndpoints.songUrlOld.endpoint, '/song/url');
      expect(NcmEndpoints.songUrlMatch.endpoint, '/song/url/match');
      expect(NcmEndpoints.songDetail.endpoint, '/song/detail');
      expect(NcmEndpoints.lyric.endpoint, '/lyric');
      expect(NcmEndpoints.lyricNew.endpoint, '/lyric/new');
      expect(NcmEndpoints.userAccount.endpoint, '/user/account');
      expect(NcmEndpoints.userAccount.method, 'POST');
      expect(NcmEndpoints.userAccount.isPost, isTrue);
      expect(NcmEndpoints.userAccount.requiresCookie, isTrue);
      expect(NcmEndpoints.likelist.endpoint, '/likelist');
      expect(NcmEndpoints.likelist.requiresCookie, isTrue);
      expect(NcmEndpoints.playlistDetail.endpoint, '/playlist/detail');
      expect(NcmEndpoints.recommendSongs.endpoint, '/recommend/songs');
      expect(NcmEndpoints.recommendSongs.requiresCookie, isTrue);
      expect(NcmEndpoints.personalized.endpoint, '/personalized');
      expect(NcmEndpoints.toplist.endpoint, '/toplist');
      expect(NcmEndpoints.toplistDetail.endpoint, '/top/list');
      expect(NcmEndpoints.topPlaylist.endpoint, '/top/playlist');
      expect(NcmEndpoints.topSongs.endpoint, '/top/song');
      expect(NcmEndpoints.playlistCreate.allowErrorBody, isTrue);
      expect(NcmEndpoints.playlistCreate.requiresCookie, isTrue);
      expect(NcmEndpoints.byId('searchSongs'), same(NcmEndpoints.searchSongs));
      expect(NcmEndpoints.byId('not-exist'), isNull);
    });

    test('全表 id 与键一致、base 为默认地址、路径以 / 开头、方法仅 GET/POST', () {
      expect(NcmEndpoints.all.length, greaterThanOrEqualTo(50));
      for (final MapEntry<String, NcmEndpoint> entry in NcmEndpoints.all.entries) {
        final NcmEndpoint endpoint = entry.value;
        expect(endpoint.id, entry.key);
        expect(endpoint.base, defaultApiBase, reason: entry.key);
        expect(endpoint.endpoint.startsWith('/'), isTrue, reason: entry.key);
        expect(
          endpoint.method == 'GET' || endpoint.method == 'POST',
          isTrue,
          reason: '${entry.key} method=${endpoint.method}',
        );
        expect(endpoint.isPost, endpoint.method == 'POST', reason: entry.key);
      }
      expect(NcmEndpoints.searchSongs.paramKeys,
          <String>['keywords', 'limit', 'offset', 'type']);
      expect(NcmEndpoints.commentAdd.bodyKeys,
          <String>['t', 'type', 'id', 'content']);
      expect(NcmEndpoints.scrobble.method, 'POST');
      expect(NcmEndpoints.scrobble.bodyKeys,
          <String>['id', 'time', 'total', 'name', 'artist', 'level']);
    });

    test('cacheTtlSeconds 与 ApiCache.ttlFor 逐条一致', () {
      for (final MapEntry<String, NcmEndpoint> entry in NcmEndpoints.all.entries) {
        final NcmEndpoint endpoint = entry.value;
        expect(
          endpoint.cacheTtl,
          ApiCache.ttlFor(endpoint.endpoint, method: endpoint.method),
          reason: '${endpoint.id} (${endpoint.endpoint})',
        );
        expect(endpoint.cacheTtl, Duration(seconds: endpoint.cacheTtlSeconds));
      }
    });

    test('关键端点 TTL 与原 cache-ttl.ts 数值一致', () {
      expect(NcmEndpoints.lyric.cacheTtlSeconds, 7 * 24 * 60 * 60);
      expect(NcmEndpoints.lyricNew.cacheTtlSeconds, 7 * 24 * 60 * 60);
      expect(NcmEndpoints.songDetail.cacheTtlSeconds, 24 * 60 * 60);
      expect(NcmEndpoints.searchSongs.cacheTtlSeconds, 10 * 60);
      expect(NcmEndpoints.cloudsearch.cacheTtlSeconds, 10 * 60);
      expect(NcmEndpoints.personalized.cacheTtlSeconds, 30 * 60);
      expect(NcmEndpoints.recommendSongs.cacheTtlSeconds, 10 * 60);
      expect(NcmEndpoints.playlistDetail.cacheTtlSeconds, 30 * 60);
      expect(NcmEndpoints.toplist.cacheTtlSeconds, 60 * 60);
      expect(NcmEndpoints.toplistDetail.cacheTtlSeconds, 30 * 60);
      expect(NcmEndpoints.songUrl.cacheTtlSeconds, 0);
      expect(NcmEndpoints.songUrlOld.cacheTtlSeconds, 0);
      expect(NcmEndpoints.likelist.cacheTtlSeconds, 0);
      expect(NcmEndpoints.userAccount.cacheTtlSeconds, 0);
    });
  });

  group('NcmClient 请求形状', () {
    test('search：GET /search，type=1，返回 NcmResult', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"result":{"songs":[{"id":1,"name":"晴天"}]}}'),
      ]);
      final NcmClient client = NcmClient(coreRequest: core.handle);

      final NcmResult result = await client.search('周杰伦', limit: 10, offset: 20);

      expect(core.requests.length, 1);
      final Map<String, dynamic> payload = core.requests.first;
      expect(payload['provider'], 'netease');
      expect(payload['base'], defaultApiBase);
      expect(payload['endpoint'], '/search');
      expect(payload['method'], 'GET');
      expect(payload['body'], isNull);
      expect(payload['allowErrorBody'], isFalse);
      expect(payload['cookie'], '');
      expect(_paramsOf(payload), <String, dynamic>{
        'keywords': '周杰伦',
        'limit': 10,
        'offset': 20,
        'type': 1,
      });
      expect(result.ok, isTrue);
      expect(result.status, 200);
      expect(result.error, isNull);
      expect(result.data, isNotNull);
      expect(result.data!['code'], 200);
    });

    test('搜索变体：searchSongs/searchArtists/searchPlaylists/cloudsearch/searchHot', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200}'),
      ]);
      final NcmClient client = _clientWith(core);

      await client.searchSongs('a');
      await client.searchArtists('b');
      await client.searchPlaylists('c');
      await client.cloudsearch('d', limit: 5, offset: 1);
      await client.searchHot();

      expect(core.requests.length, 5);
      expect(core.requests[0]['endpoint'], '/search');
      expect(_paramsOf(core.requests[0]),
          <String, dynamic>{'keywords': 'a', 'limit': 30, 'offset': 0, 'type': 1});
      expect(core.requests[1]['endpoint'], '/search');
      expect(_paramsOf(core.requests[1]),
          <String, dynamic>{'keywords': 'b', 'limit': 20, 'offset': 0, 'type': 100});
      expect(core.requests[2]['endpoint'], '/search');
      expect(_paramsOf(core.requests[2]),
          <String, dynamic>{'keywords': 'c', 'limit': 20, 'offset': 0, 'type': 1000});
      expect(core.requests[3]['endpoint'], '/cloudsearch');
      expect(_paramsOf(core.requests[3]),
          <String, dynamic>{'keywords': 'd', 'limit': 5, 'offset': 1});
      expect(core.requests[4]['endpoint'], '/search/hot');
      expect(_paramsOf(core.requests[4]), isEmpty);
    });

    test('songUrl：默认 lossless、unblock 字符串化，可覆盖', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[_coreResponse()]);
      final NcmClient client = _clientWith(core);

      await client.songUrl('123');
      await client.songUrl('456', level: 'standard', unblock: true);

      expect(core.requests[0]['endpoint'], '/song/url/v1');
      expect(_paramsOf(core.requests[0]),
          <String, dynamic>{'id': '123', 'level': 'lossless', 'unblock': 'false'});
      expect(core.requests[1]['endpoint'], '/song/url/v1');
      expect(_paramsOf(core.requests[1]),
          <String, dynamic>{'id': '456', 'level': 'standard', 'unblock': 'true'});
    });

    test('songUrlOld / songUrlMatch / lyric / lyricNew / songDetail 的参数', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[_coreResponse()]);
      final NcmClient client = _clientWith(core);

      await client.songUrlOld('1');
      await client.songUrlOld('2', br: 128000);
      await client.songUrlMatch('3');
      await client.lyric('4');
      await client.lyricNew('5');
      await client.songDetail(<String>['6', '7', '8']);

      expect(core.requests[0]['endpoint'], '/song/url');
      expect(_paramsOf(core.requests[0]), <String, dynamic>{'id': '1', 'br': 320000});
      expect(_paramsOf(core.requests[1]), <String, dynamic>{'id': '2', 'br': 128000});
      expect(core.requests[2]['endpoint'], '/song/url/match');
      expect(_paramsOf(core.requests[2]), <String, dynamic>{'id': '3'});
      expect(core.requests[3]['endpoint'], '/lyric');
      expect(_paramsOf(core.requests[3]), <String, dynamic>{'id': '4'});
      expect(core.requests[4]['endpoint'], '/lyric/new');
      expect(_paramsOf(core.requests[4]), <String, dynamic>{'id': '5'});
      expect(core.requests[5]['endpoint'], '/song/detail');
      expect(_paramsOf(core.requests[5]), <String, dynamic>{'ids': '6,7,8'});
    });

    test('userAccount：POST、body 为 {}、timestamp 进 params、cookie 由 jar 注入', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"account":{"id":7}}'),
      ]);
      final CookieJar jar = CookieJar()..set('MUSIC_U=tok; __csrf=1');
      final NcmClient client = _clientWith(core, jar: jar, clock: _fixedClock);

      final NcmResult result = await client.userAccount();

      final Map<String, dynamic> payload = core.requests.first;
      expect(payload['endpoint'], '/user/account');
      expect(payload['method'], 'POST');
      expect(_paramsOf(payload), <String, dynamic>{'timestamp': _fixedMs});
      expect(payload['body'], isA<Map<String, dynamic>>());
      expect(_bodyOf(payload), isEmpty);
      expect(payload['cookie'], 'MUSIC_U=tok; __csrf=1; os=pc');
      expect(result.ok, isTrue);
      expect(result.data!['account'], <String, dynamic>{'id': 7});
    });

    test('likelist / userLevel / userSubcount：端点、参数与登录 cookie 传递', () async {
      final CookieJar jar = CookieJar()..set('MUSIC_U=abc');
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[_coreResponse()]);
      final NcmClient client = _clientWith(core, jar: jar);

      await client.likelist('99');
      await client.userLevel();
      await client.userSubcount();

      expect(core.requests[0]['endpoint'], '/likelist');
      expect(_paramsOf(core.requests[0]), <String, dynamic>{'uid': '99'});
      expect(core.requests[1]['endpoint'], '/user/level');
      expect(_paramsOf(core.requests[1]), isEmpty);
      expect(core.requests[2]['endpoint'], '/user/subcount');
      expect(_paramsOf(core.requests[2]), isEmpty);
      for (final Map<String, dynamic> payload in core.requests) {
        expect(payload['cookie'], 'MUSIC_U=abc; os=pc');
      }
    });

    test('playlistDetail / playlistTracks / userPlaylist：参数与可空字段省略', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[_coreResponse()]);
      final NcmClient client = _clientWith(core);

      await client.playlistDetail('9');
      await client.playlistTracks('9', limit: 50, offset: 10);
      await client.userPlaylist('5');
      await client.userPlaylist('5', limit: 30, offset: 0);

      expect(core.requests[0]['endpoint'], '/playlist/detail');
      expect(_paramsOf(core.requests[0]), <String, dynamic>{'id': '9'});
      expect(core.requests[1]['endpoint'], '/playlist/track/all');
      expect(_paramsOf(core.requests[1]),
          <String, dynamic>{'id': '9', 'limit': 50, 'offset': 10});
      expect(core.requests[2]['endpoint'], '/user/playlist');
      expect(_paramsOf(core.requests[2]), <String, dynamic>{'uid': '5'});
      expect(_paramsOf(core.requests[3]),
          <String, dynamic>{'uid': '5', 'limit': 30, 'offset': 0});
    });

    test('歌单写操作：op / privacy / t / timestamp 与 allowErrorBody', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[_coreResponse()]);
      final NcmClient client = _clientWith(core, clock: _fixedClock);

      await client.playlistAddTrack('9', <String>['1', '2']);
      await client.playlistRemoveTrack('9', <String>['3']);
      await client.playlistCreate('新歌单');
      await client.playlistCreate('私密', privacy: true);
      await client.playlistRename('9', '改名');
      await client.playlistUpdateDesc('9', '描述');
      await client.playlistDelete('9');
      await client.playlistSubscribe('9');
      await client.playlistSubscribe('9', subscribe: false);

      expect(core.requests.length, 9);
      expect(core.requests[0]['endpoint'], '/playlist/tracks');
      expect(core.requests[0]['method'], 'GET');
      expect(_paramsOf(core.requests[0]), <String, dynamic>{
        'op': 'add',
        'pid': '9',
        'tracks': '1,2',
        'timestamp': _fixedMs,
      });
      expect(_paramsOf(core.requests[1]), <String, dynamic>{
        'op': 'del',
        'pid': '9',
        'tracks': '3',
        'timestamp': _fixedMs,
      });
      expect(core.requests[2]['endpoint'], '/playlist/create');
      expect(core.requests[2]['allowErrorBody'], isTrue);
      expect(_paramsOf(core.requests[2]),
          <String, dynamic>{'name': '新歌单', 'timestamp': _fixedMs});
      expect(_paramsOf(core.requests[3]),
          <String, dynamic>{'name': '私密', 'timestamp': _fixedMs, 'privacy': '10'});
      expect(core.requests[4]['endpoint'], '/playlist/name/update');
      expect(core.requests[4]['allowErrorBody'], isTrue);
      expect(_paramsOf(core.requests[4]),
          <String, dynamic>{'id': '9', 'name': '改名', 'timestamp': _fixedMs});
      expect(core.requests[5]['endpoint'], '/playlist/desc/update');
      expect(core.requests[5]['allowErrorBody'], isTrue);
      expect(_paramsOf(core.requests[5]),
          <String, dynamic>{'id': '9', 'desc': '描述', 'timestamp': _fixedMs});
      expect(core.requests[6]['endpoint'], '/playlist/delete');
      expect(_paramsOf(core.requests[6]), <String, dynamic>{'id': '9', 'timestamp': _fixedMs});
      expect(core.requests[7]['endpoint'], '/playlist/subscribe');
      expect(_paramsOf(core.requests[7]),
          <String, dynamic>{'id': '9', 't': 1, 'timestamp': _fixedMs});
      expect(_paramsOf(core.requests[8]),
          <String, dynamic>{'id': '9', 't': 2, 'timestamp': _fixedMs});
      expect(core.requests[8]['allowErrorBody'], isTrue);
    });

    test('推荐与榜单：路径与默认 limit 对齐原文', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[_coreResponse()]);
      final NcmClient client = _clientWith(core);

      await client.recommendSongs();
      await client.personalized();
      await client.personalizedNewSong();
      await client.toplist();
      await client.toplistDetail('19723756');
      await client.topSongs();
      await client.topPlaylist();

      expect(core.requests[0]['endpoint'], '/recommend/songs');
      expect(_paramsOf(core.requests[0]), <String, dynamic>{'limit': 10});
      expect(core.requests[1]['endpoint'], '/personalized');
      expect(_paramsOf(core.requests[1]), <String, dynamic>{'limit': 10});
      expect(core.requests[2]['endpoint'], '/personalized/newsong');
      expect(_paramsOf(core.requests[2]), <String, dynamic>{'limit': 12});
      expect(core.requests[3]['endpoint'], '/toplist');
      expect(_paramsOf(core.requests[3]), isEmpty);
      expect(core.requests[4]['endpoint'], '/top/list');
      expect(_paramsOf(core.requests[4]), <String, dynamic>{'id': '19723756', 'limit': 50});
      expect(core.requests[5]['endpoint'], '/top/song');
      expect(_paramsOf(core.requests[5]), <String, dynamic>{'type': 0});
      expect(core.requests[6]['endpoint'], '/top/playlist');
      expect(_paramsOf(core.requests[6]),
          <String, dynamic>{'cat': '全部', 'limit': 20, 'offset': 0});
    });

    test('like：无 uid 走 /like，带 uid 走 /song/like', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[_coreResponse()]);
      final NcmClient client = _clientWith(core, clock: _fixedClock);

      await client.like('1');
      await client.like('2', like: false, uid: '77');

      expect(core.requests[0]['endpoint'], '/like');
      expect(_paramsOf(core.requests[0]),
          <String, dynamic>{'id': '1', 'like': true, 'timestamp': _fixedMs});
      expect(core.requests[1]['endpoint'], '/song/like');
      expect(_paramsOf(core.requests[1]), <String, dynamic>{
        'id': '2',
        'uid': '77',
        'like': false,
        'timestamp': _fixedMs,
      });
    });

    test('songLikeCheck：ids 以 JSON 字符串数组传递', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[_coreResponse()]);
      final NcmClient client = _clientWith(core, clock: _fixedClock);

      await client.songLikeCheck(<String>['1', '2']);

      expect(core.requests.first['endpoint'], '/song/like/check');
      expect(_paramsOf(core.requests.first),
          <String, dynamic>{'ids': '["1","2"]', 'timestamp': _fixedMs});
    });

    test('POST 端点：commentAdd / scrobble 的 params 与 body', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200}'),
        _coreResponse(body: '{"code":200,"data":"ok"}'),
      ]);
      final NcmClient client = _clientWith(core, clock: _fixedClock);

      await client.commentAdd('11', '好听');
      final NcmResult scrobble = await client.scrobble(
        '11',
        120.6,
        total: 200,
        name: '歌',
        artist: '手',
        level: 'standard',
      );

      final Map<String, dynamic> comment = core.requests[0];
      expect(comment['endpoint'], '/comment');
      expect(comment['method'], 'POST');
      expect(_paramsOf(comment), <String, dynamic>{'timestamp': _fixedMs});
      expect(_bodyOf(comment),
          <String, dynamic>{'t': 1, 'type': 0, 'id': '11', 'content': '好听'});

      final Map<String, dynamic> scrobbleReq = core.requests[1];
      expect(scrobbleReq['endpoint'], '/scrobble/v1');
      expect(scrobbleReq['method'], 'POST');
      expect(_paramsOf(scrobbleReq), <String, dynamic>{'timestamp': _fixedMs});
      expect(_bodyOf(scrobbleReq), <String, dynamic>{
        'id': '11',
        'time': 121,
        'total': 200,
        'name': '歌',
        'artist': '手',
        'level': 'standard',
      });
      expect(scrobble.ok, isTrue);
      expect(scrobble.error, isNull);
    });

    test('base 构造参数可覆盖端点默认根地址', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[_coreResponse()]);
      final NcmClient client =
          NcmClient(coreRequest: core.handle, base: 'https://music.163.com');

      await client.personalized(limit: 3);

      expect(core.requests.first['base'], 'https://music.163.com');
      expect(_paramsOf(core.requests.first), <String, dynamic>{'limit': 3});
    });
  });

  group('NcmClient 结果处理', () {
    test('NCM 业务 code != 200：HTTP 200 也判失败并带回 message/msg', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":301,"message":"需要登录"}'),
        _coreResponse(body: '{"code":-460,"msg":"网络太拥挤"}'),
      ]);
      final NcmClient client = _clientWith(core);

      final NcmResult first = await client.likelist('1');
      expect(first.ok, isFalse);
      expect(first.status, 200);
      expect(first.error, '需要登录');
      expect(first.data, isNotNull);
      expect(first.data!['code'], 301);

      final NcmResult second = await client.likelist('2');
      expect(second.ok, isFalse);
      expect(second.status, 200);
      expect(second.error, '网络太拥挤');
      expect(second.data, isNotNull);
      expect(second.data!['code'], -460);
    });

    test('scrobble：data 不是字符串时 ok=false 且不抛异常', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200,"data":{"bad":true}}'),
      ]);
      final NcmClient client = _clientWith(core, clock: _fixedClock);

      final NcmResult result = await client.scrobble('1', 10);

      expect(result.ok, isFalse);
      expect(result.status, 200);
      expect(result.error, '网易云未确认听歌记录上报');
    });

    test('fallback_body 非 JSON：走 ApiTransport 判失败、不抛、不缓存', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '<html>502 from proxy</html>'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);
      final NcmClient client = NcmClient(transport: transport);

      final NcmResult first = await client.search('a');
      final NcmResult second = await client.search('a');

      expect(first.ok, isFalse);
      expect(first.status, 200);
      expect(first.error, contains('API response not JSON'));
      expect(first.data, isNotNull);
      expect(first.data!['code'], -1);
      expect(second.ok, isFalse);
      expect(core.requests.length, 2, reason: 'code:-1 的响应不进缓存');
      expect(transport.cache.length, 0);
    });

    test('核心缺失与核心抛异常：收成 ok=false，不向外抛', () async {
      final _FakeCore unavailable = _FakeCore(<Map<String, dynamic>>[
        const <String, dynamic>{
          'ok': false,
          'status': 0,
          'body': '',
          'cookie': null,
          'error': 'zt_core unavailable',
        },
      ]);
      final NcmResult missing = await _clientWith(unavailable).userAccount();
      expect(missing.ok, isFalse);
      expect(missing.status, 0);
      expect(missing.data, isNull);
      expect(missing.error, 'zt_core unavailable');

      final NcmClient throwing = NcmClient(
        coreRequest: (Map<String, dynamic> _) => throw StateError('boom'),
      );
      final NcmResult thrown = await throwing.banner();
      expect(thrown.ok, isFalse);
      expect(thrown.status, 0);
      expect(thrown.error, contains('boom'));
    });

    test('HTTP 502：透传 status 与 error，并保留 data', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(
          ok: false,
          status: 502,
          body: '{"code":502}',
          error: 'API error: 502 Bad Gateway',
        ),
      ]);

      final NcmResult result = await _clientWith(core).banner();

      expect(result.ok, isFalse);
      expect(result.status, 502);
      expect(result.error, 'API error: 502 Bad Gateway');
      expect(result.data, isNotNull);
      expect(result.data!['code'], 502);
    });

    test('响应 cookie 落进 transport.cookies，后续请求自动携带', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreResponse(body: '{"code":200}', cookie: 'MUSIC_U=from-server; Path=/'),
        _coreResponse(body: '{"code":200}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);
      final NcmClient client = NcmClient(transport: transport);

      await client.userAccount();
      expect(transport.cookies.isLoggedIn(), isTrue);
      expect(transport.cookies.raw(), 'MUSIC_U=from-server');

      await client.likelist('1');
      expect(core.requests[1]['cookie'], 'MUSIC_U=from-server; os=pc');
    });
  });

  group('netease_mapper', () {
    test('mapNeteaseTrack：name/ar/al/dt/picUrl 字段归一', () {
      final Map<String, dynamic> json = <String, dynamic>{
        'id': 186016,
        'name': '晴天',
        'ar': <Map<String, dynamic>>[
          <String, dynamic>{'id': 6452, 'name': '周杰伦'},
        ],
        'al': <String, dynamic>{
          'id': 18905,
          'name': '叶惠美',
          'picUrl': 'http://p1.music.126.net/abc.jpg',
        },
        'dt': 269000,
      };

      final ZtTrack? mapped = mapNeteaseTrack(json, liked: true);

      expect(mapped, isNotNull);
      final ZtTrack track = mapped!;
      expect(track.id, '186016');
      expect(track.title, '晴天');
      expect(track.artist, '周杰伦');
      expect(track.album, '叶惠美');
      expect(track.duration, '4:29');
      expect(track.coverLabel, '晴');
      expect(track.coverColors.length, 2);
      expect(track.liked, isTrue);
      expect(neteaseCoverUrl(json), 'http://p1.music.126.net/abc.jpg');
    });

    test('formatTrackDuration：m:ss 与边界', () {
      expect(formatTrackDuration(0), '0:00');
      expect(formatTrackDuration(59000), '0:59');
      expect(formatTrackDuration(59999), '0:59');
      expect(formatTrackDuration(60000), '1:00');
      expect(formatTrackDuration(222000), '3:42');
      expect(formatTrackDuration(3600000), '60:00');
      expect(formatTrackDuration(-5), '0:00');
    });

    test('mapNeteaseTrack / mapNeteaseTracks：缺字段与错误类型跳过', () {
      expect(mapNeteaseTrack(null), isNull);
      expect(mapNeteaseTrack(<String, dynamic>{}), isNull);
      expect(mapNeteaseTrack(<String, dynamic>{'id': 1}), isNull);
      expect(mapNeteaseTrack(<String, dynamic>{'name': '无 id'}), isNull);
      expect(mapNeteaseTrack(<String, dynamic>{'id': <int>[], 'name': '坏 id'}), isNull);
      expect(mapNeteaseTrack(<String, dynamic>{'id': 2, 'name': 3}), isNull);
      expect(mapNeteaseTrack('not a map'), isNull);

      final List<ZtTrack> tracks = mapNeteaseTracks(<Object?>[
        <String, dynamic>{'id': 1, 'name': '一'},
        <String, dynamic>{'id': 2},
        null,
        'x',
        <String, dynamic>{'name': '缺 id'},
        <String, dynamic>{'id': '3', 'name': '三'},
      ]);
      expect(tracks.map((ZtTrack t) => t.id).toList(), <String>['1', '3']);
      expect(mapNeteaseTracks('not a list'), isEmpty);
    });

    test('mapNeteaseTrack：artists/album/duration 兜底与未知歌手/未知专辑', () {
      final ZtTrack? mappedTrack = mapNeteaseTrack(<String, dynamic>{
        'id': '42',
        'name': '无名',
        'artists': <Map<String, dynamic>>[
          <String, dynamic>{'name': 'A'},
          <String, dynamic>{'name': 'B'},
        ],
        'album': <String, dynamic>{'name': '合集'},
        'duration': 61000,
      });
      expect(mappedTrack, isNotNull);
      final ZtTrack track = mappedTrack!;
      expect(track.artist, 'A / B');
      expect(track.album, '合集');
      expect(track.duration, '1:01');

      final ZtTrack? bareMapped = mapNeteaseTrack(<String, dynamic>{'id': 7, 'name': 'bare'});
      expect(bareMapped, isNotNull);
      final ZtTrack bare = bareMapped!;
      expect(bare.artist, '未知歌手');
      expect(bare.album, '未知专辑');
      expect(bare.duration, '0:00');
      expect(bare.coverLabel, 'B');
    });

    test('封面占位色板确定性；不同种子色板不同', () {
      final Map<String, dynamic> song = <String, dynamic>{
        'id': 1,
        'name': '晴天',
        'al': <String, dynamic>{'picUrl': 'http://x/a.jpg'},
      };
      final ZtTrack? first = mapNeteaseTrack(song);
      final ZtTrack? second = mapNeteaseTrack(song);
      expect(first, isNotNull);
      expect(second, isNotNull);
      final ZtTrack a = first!;
      final ZtTrack b = second!;
      expect(a.coverColors, b.coverColors);
      expect(a.coverColors[0], isNot(a.coverColors[1]));

      final ZtTrack? otherMapped = mapNeteaseTrack(<String, dynamic>{
        'id': 2,
        'name': '雨天',
        'al': <String, dynamic>{'picUrl': 'http://x/b.jpg'},
      });
      expect(otherMapped, isNotNull);
      expect(otherMapped!.coverColors, isNot(a.coverColors));
    });

    test('mapNeteasePlaylist / mapNeteasePlaylistDetail：字段与曲目映射', () {
      final Map<String, dynamic> playlistJson = <String, dynamic>{
        'id': 100,
        'name': '我喜欢的音乐',
        'trackCount': 220,
        'coverImgUrl': 'http://p1.music.126.net/pl.jpg',
        'creator': <String, dynamic>{'nickname': '小哲'},
        'tracks': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 1,
            'name': '晴天',
            'ar': <Map<String, dynamic>>[
              <String, dynamic>{'name': '周杰伦'},
            ],
            'dt': 269000,
          },
          <String, dynamic>{'id': 2},
        ],
      };

      final ZtPlaylist? mapped = mapNeteasePlaylist(playlistJson);

      expect(mapped, isNotNull);
      final ZtPlaylist playlist = mapped!;
      expect(playlist.id, '100');
      expect(playlist.name, '我喜欢的音乐');
      expect(playlist.subtitle, '220 首 · 小哲');
      expect(playlist.trackCount, 220);
      expect(playlist.coverLabel, '我');
      expect(playlist.coverColors.length, 2);
      expect(playlist.tracks.length, 1);
      expect(playlist.tracks.first.title, '晴天');

      final ZtPlaylist? detailMapped = mapNeteasePlaylistDetail(
        <String, dynamic>{'code': 200, 'playlist': playlistJson},
      );
      expect(detailMapped, isNotNull);
      final ZtPlaylist detail = detailMapped!;
      expect(detail.id, '100');
      expect(detail.tracks.length, 1);
    });

    test('mapNeteasePlaylist：缺 id/name 返回 null，trackCount 缺失回落曲目数', () {
      expect(mapNeteasePlaylist(null), isNull);
      expect(mapNeteasePlaylist(<String, dynamic>{'id': 1}), isNull);
      expect(mapNeteasePlaylist(<String, dynamic>{'name': '无 id'}), isNull);

      final ZtPlaylist? fallback = mapNeteasePlaylist(<String, dynamic>{
        'id': 5,
        'name': '临时歌单',
        'tracks': <Map<String, dynamic>>[
          <String, dynamic>{'id': 1, 'name': 'a'},
          <String, dynamic>{'id': 2, 'name': 'b'},
        ],
      });
      expect(fallback, isNotNull);
      final ZtPlaylist fallbackPlaylist = fallback!;
      expect(fallbackPlaylist.trackCount, 2);
      expect(fallbackPlaylist.subtitle, '2 首');

      final List<ZtTrack> preset = <ZtTrack>[
        mapNeteaseTrack(<String, dynamic>{'id': 9, 'name': '预置'})!,
      ];
      final ZtPlaylist? withTracksMapped = mapNeteasePlaylist(
        <String, dynamic>{'id': 6, 'name': '覆盖曲目', 'trackCount': 1},
        tracks: preset,
      );
      expect(withTracksMapped, isNotNull);
      expect(withTracksMapped!.tracks.single.id, '9');
    });

    test('响应级映射助手：search / songDetail / recommend / topSongs / personalized / playlists', () {
      final Map<String, dynamic> songA = <String, dynamic>{'id': 1, 'name': 'a'};
      final Map<String, dynamic> playlist = <String, dynamic>{'id': 9, 'name': '推荐歌单'};

      expect(
        mapNeteaseSearchSongs(<String, dynamic>{
          'code': 200,
          'result': <String, dynamic>{
            'songs': <Object?>[songA, <String, dynamic>{'id': 2}],
          },
        }).length,
        1,
      );
      expect(mapNeteaseSongDetail(<String, dynamic>{'songs': <Object?>[songA]}).single.id, '1');
      expect(
        mapNeteaseRecommendSongs(<String, dynamic>{
          'data': <String, dynamic>{'dailySongs': <Object?>[songA]},
        }).single.title,
        'a',
      );
      expect(mapNeteaseTopSongs(<String, dynamic>{'data': <Object?>[songA]}).length, 1);
      expect(
        mapNeteasePersonalized(<String, dynamic>{'result': <Object?>[playlist]}).single.id,
        '9',
      );
      expect(
        mapNeteaseUserPlaylists(<String, dynamic>{'playlist': <Object?>[playlist]}).single.name,
        '推荐歌单',
      );
      expect(
        mapNeteaseTopPlaylists(<String, dynamic>{'playlists': <Object?>[playlist]}).length,
        1,
      );

      expect(mapNeteaseSearchSongs(null), isEmpty);
      expect(mapNeteasePlaylistDetail(null), isNull);
      expect(mapNeteaseSongDetail(<String, dynamic>{'songs': 'bad'}), isEmpty);
    });

    test('neteaseCoverUrl：优先级与空值', () {
      expect(
        neteaseCoverUrl(<String, dynamic>{
          'al': <String, dynamic>{'picUrl': 'a'},
          'picUrl': 'b',
        }),
        'a',
      );
      expect(neteaseCoverUrl(<String, dynamic>{'al': <String, dynamic>{}, 'picUrl': 'b'}), 'b');
      expect(neteaseCoverUrl(<String, dynamic>{'coverImgUrl': 'c'}), 'c');
      expect(neteaseCoverUrl(<String, dynamic>{}), '');
      expect(neteaseCoverUrl(null), '');
    });
  });
}
