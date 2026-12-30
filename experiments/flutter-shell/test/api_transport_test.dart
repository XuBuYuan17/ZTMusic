import 'package:flutter_test/flutter_test.dart';
import 'package:zt_flutter_exp/src/api/api_transport.dart';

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

Map<String, dynamic> _coreJson({
  required String body,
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

class _FakeClock {
  DateTime now = DateTime(2026, 12, 31);

  DateTime read() => now;

  void advance(Duration by) {
    now = now.add(by);
  }
}

const String _base = defaultApiBase;

void main() {
  group('ApiTransport 出参解析', () {
    test('200 + JSON 对象：ok=true、data 为解析结果', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200,"result":{"songs":[1,2]}}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      final Map<String, dynamic> result = await transport.request(
        base: _base,
        endpoint: '/search',
        params: <String, dynamic>{'keywords': '周杰伦'},
      );

      expect(result['ok'], isTrue);
      expect(result['status'], 200);
      expect(result['error'], isNull);
      final Map<String, dynamic> data = result['data'] as Map<String, dynamic>;
      expect(data['code'], 200);
      expect(data['result'], <String, dynamic>{'songs': <int>[1, 2]});
    });

    test('fallback_body：200 + 非 JSON 必须判失败且不入缓存', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '<html>502 from proxy</html>'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      Future<Map<String, dynamic>> call() {
        // /search 在 TTL 表里（10 分钟），能验证「失败不写缓存」这条
        return transport.request(
          base: _base,
          endpoint: '/search',
          params: <String, dynamic>{'keywords': 'a'},
        );
      }

      final Map<String, dynamic> first = await call();
      expect(first['ok'], isFalse, reason: 'HTTP 200 的非 JSON 响应不能当成功');
      expect(first['status'], 200);
      final Map<String, dynamic> data = first['data'] as Map<String, dynamic>;
      expect(data['code'], -1);
      expect(data['message'], contains('API response not JSON'));
      expect(first['error'], isNotNull);

      await call();
      expect(core.requests.length, 2, reason: 'code:-1 的响应不进缓存');
    });

    test('fallback_body：200 + JSON 数组（非对象）同样判失败', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '[1,2,3]'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      final Map<String, dynamic> result =
          await transport.request(base: _base, endpoint: '/search');

      expect(result['ok'], isFalse);
      expect((result['data'] as Map<String, dynamic>)['code'], -1);
    });

    test('非 2xx：ok=false 并带回 error', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(
          ok: false,
          status: 502,
          body: '{"code":502}',
          error: 'API error: 502 Bad Gateway',
        ),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      final Map<String, dynamic> result =
          await transport.request(base: _base, endpoint: '/search');

      expect(result['ok'], isFalse);
      expect(result['status'], 502);
      expect(result['error'], 'API error: 502 Bad Gateway');
      expect((result['data'] as Map<String, dynamic>)['code'], 502);
    });

    test('allowErrorBody：非 2xx 仍算拿到响应，但不写缓存', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        // 开了 allowErrorBody，核心会把非 2xx 也标成 ok
        _coreJson(ok: true, status: 301, body: '{"code":301,"msg":"需要登录"}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      final Map<String, dynamic> result = await transport.request(
        base: _base,
        endpoint: '/login/status',
        allowErrorBody: true,
      );

      expect(core.requests.first['allowErrorBody'], isTrue);
      expect(result['ok'], isTrue);
      expect(result['status'], 301);
      expect(result['error'], isNull);
      expect((result['data'] as Map<String, dynamic>)['code'], 301);
    });

    test('核心降级：未加载动态库时回 ok=false 而不抛异常', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        const <String, dynamic>{
          'ok': false,
          'status': 0,
          'body': '',
          'cookie': null,
          'error': 'zt_core unavailable',
        },
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      final Map<String, dynamic> result =
          await transport.request(base: _base, endpoint: '/banner');

      expect(result['ok'], isFalse);
      expect(result['status'], 0);
      expect(result['data'], isNull, reason: '没有响应体时不编造 data');
      expect(result['error'], 'zt_core unavailable');
    });

    test('核心抛异常被收进 error，不外抛', () async {
      final ApiTransport transport = ApiTransport(
        coreRequest: (Map<String, dynamic> request) =>
            throw StateError('boom'),
      );

      final Map<String, dynamic> result =
          await transport.request(base: _base, endpoint: '/banner');

      expect(result['ok'], isFalse);
      expect(result['error'], contains('boom'));
    });
  });

  group('ApiTransport 入参形状', () {
    test('POST 全量入参按核心协议传递，method 归一大写', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      await transport.request(
        base: _base,
        endpoint: '/send/text',
        method: 'post',
        provider: 'netease',
        params: <String, dynamic>{'timestamp': 1700000000000},
        body: <String, dynamic>{'user_ids': '1', 'msg': 'hi'},
        cookie: 'MUSIC_U=abc; os=pc',
        allowErrorBody: true,
      );

      expect(core.requests.length, 1);
      final Map<String, dynamic> payload = core.requests.first;
      expect(payload['provider'], 'netease');
      expect(payload['base'], _base);
      expect(payload['endpoint'], '/send/text');
      expect(payload['method'], 'POST');
      expect(payload['params'], <String, dynamic>{'timestamp': 1700000000000});
      expect(payload['body'], <String, dynamic>{'user_ids': '1', 'msg': 'hi'});
      expect(payload['cookie'], 'MUSIC_U=abc; os=pc');
      expect(payload['allowErrorBody'], isTrue);
    });

    test('GET 默认值：params 是空对象、cookie 空串、allowErrorBody false', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      await transport.request(base: _base, endpoint: '/toplist');

      final Map<String, dynamic> payload = core.requests.first;
      expect(payload['method'], 'GET');
      expect(payload['provider'], 'netease');
      expect(payload['params'], isEmpty);
      expect(payload['body'], isNull);
      expect(payload['cookie'], '');
      expect(payload['allowErrorBody'], isFalse);
    });

    test('不传 cookie 时取会话 jar 的规范化登录态', () async {
      final CookieJar jar = CookieJar()..saveResponse('MUSIC_U=tok; __csrf=1');
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200}'),
      ]);
      final ApiTransport transport =
          ApiTransport(coreRequest: core.handle, cookieJar: jar);

      await transport.request(base: _base, endpoint: '/user/account');

      expect(core.requests.first['cookie'], 'MUSIC_U=tok; __csrf=1; os=pc');
    });
  });

  group('ApiTransport cookie', () {
    test('响应 cookie 原样回传，并落进会话', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(
          body: '{"code":200}',
          cookie: 'MUSIC_U=abc; NMTID=x; Path=/',
        ),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      final Map<String, dynamic> result =
          await transport.request(base: _base, endpoint: '/vip/info');

      expect(result['cookie'], 'MUSIC_U=abc; NMTID=x; Path=/');
      expect(transport.cookies.isLoggedIn(), isTrue);
      expect(transport.cookies.raw(), 'MUSIC_U=abc; NMTID=x');
    });

    test('body 里的 cookie 也能落盘（登录类接口）', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200,"cookie":"MUSIC_U=from-body"}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      await transport.request(base: _base, endpoint: '/login/cellphone');

      expect(transport.cookies.raw(), 'MUSIC_U=from-body');
    });

    test('匿名接口的 cookie 不会抹掉已有登录态', () async {
      final CookieJar jar = CookieJar()..set('MUSIC_U=keep; os=pc');
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200}', cookie: 'NMTID=anon; __csrf=9'),
      ]);
      final ApiTransport transport =
          ApiTransport(coreRequest: core.handle, cookieJar: jar);

      await transport.request(base: _base, endpoint: '/banner');

      expect(transport.cookies.isLoggedIn(), isTrue);
      expect(transport.cookies.raw(), contains('MUSIC_U=keep'));
    });

    test('服务端清 cookie（MUSIC_U=）会落盘并退出登录态', () async {
      final CookieJar jar = CookieJar()..set('MUSIC_U=keep; os=pc');
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200}', cookie: 'MUSIC_U=; Path=/'),
      ]);
      final ApiTransport transport =
          ApiTransport(coreRequest: core.handle, cookieJar: jar);

      await transport.request(base: _base, endpoint: '/logout');

      // 与 session.ts 一致：合并后只剩没被清的键（os=pc），但已不构成登录态
      expect(transport.cookies.raw(), 'os=pc');
      expect(transport.cookies.normalized(), isEmpty);
      expect(transport.cookies.isLoggedIn(), isFalse);
    });
  });

  group('ApiCache', () {
    test('同参数命中缓存，不再打核心', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200,"songs":[1]}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      final Map<String, dynamic> first = await transport.request(
        base: _base,
        endpoint: '/playlist/detail',
        params: <String, dynamic>{'id': 1},
      );
      final Map<String, dynamic> second = await transport.request(
        base: _base,
        endpoint: '/playlist/detail',
        params: <String, dynamic>{'id': 1},
      );

      expect(core.requests.length, 1);
      expect(second['data'], first['data']);
      expect(second['ok'], isTrue);
      expect(second['cookie'], isNull, reason: '缓存命中没有响应 cookie');
    });

    test('参数不同不共用缓存；键与参数插入顺序无关', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200,"n":1}'),
        _coreJson(body: '{"code":200,"n":2}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      await transport.request(
        base: _base,
        endpoint: '/search',
        params: <String, dynamic>{'keywords': 'a', 'limit': 30},
      );
      await transport.request(
        base: _base,
        endpoint: '/search',
        params: <String, dynamic>{'limit': 30, 'keywords': 'b'},
      );
      expect(core.requests.length, 2);

      final String keyA = createApiCacheKey(
        provider: 'netease',
        base: _base,
        endpoint: '/search',
        method: 'GET',
        params: <String, dynamic>{'keywords': 'a', 'limit': 30},
        ttl: const Duration(minutes: 10),
      );
      final String keyB = createApiCacheKey(
        provider: 'netease',
        base: _base,
        endpoint: '/search',
        method: 'GET',
        params: <String, dynamic>{'limit': 30, 'keywords': 'a'},
        ttl: const Duration(minutes: 10),
      );
      expect(keyA, keyB);
    });

    test('cookie 参与缓存键，不同账号不串数据', () {
      final String keyA = createApiCacheKey(
        provider: 'netease',
        base: _base,
        endpoint: '/user/playlist',
        method: 'GET',
        params: <String, dynamic>{'uid': 1},
        cookie: 'MUSIC_U=aaaa; os=pc',
        ttl: const Duration(minutes: 5),
      );
      final String keyB = createApiCacheKey(
        provider: 'netease',
        base: _base,
        endpoint: '/user/playlist',
        method: 'GET',
        params: <String, dynamic>{'uid': 1},
        cookie: 'MUSIC_U=bbbb; os=pc',
        ttl: const Duration(minutes: 5),
      );
      final String keyPublic = createApiCacheKey(
        provider: 'netease',
        base: _base,
        endpoint: '/user/playlist',
        method: 'GET',
        params: <String, dynamic>{'uid': 1},
        ttl: const Duration(minutes: 5),
      );
      expect(keyA, isNot(keyB));
      expect(keyA, isNot(keyPublic));
      expect(
        createApiCacheKey(
          provider: 'netease',
          base: _base,
          endpoint: '/user/playlist',
          method: 'GET',
          ttl: Duration.zero,
        ),
        isEmpty,
        reason: 'TTL 为 0 不建键',
      );
    });

    test('cookie 隔离在请求层生效', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200,"who":"a"}'),
        _coreJson(body: '{"code":200,"who":"b"}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      final Map<String, dynamic> resA = await transport.request(
        base: _base,
        endpoint: '/user/playlist',
        params: <String, dynamic>{'uid': 1},
        cookie: 'MUSIC_U=aaaa',
      );
      final Map<String, dynamic> resB = await transport.request(
        base: _base,
        endpoint: '/user/playlist',
        params: <String, dynamic>{'uid': 1},
        cookie: 'MUSIC_U=bbbb',
      );

      expect(core.requests.length, 2);
      expect((resA['data'] as Map<String, dynamic>)['who'], 'a');
      expect((resB['data'] as Map<String, dynamic>)['who'], 'b');
    });

    test('TTL 到期后重新请求', () async {
      final _FakeClock clock = _FakeClock();
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200,"n":1}'),
        _coreJson(body: '{"code":200,"n":2}'),
      ]);
      final ApiTransport transport = ApiTransport(
        coreRequest: core.handle,
        cache: ApiCache(clock: clock.read),
      );

      await transport.request(
        base: _base,
        endpoint: '/search',
        params: <String, dynamic>{'keywords': 'a'},
      );
      await transport.request(
        base: _base,
        endpoint: '/search',
        params: <String, dynamic>{'keywords': 'a'},
      );
      expect(core.requests.length, 1);

      clock.advance(const Duration(minutes: 11));
      await transport.request(
        base: _base,
        endpoint: '/search',
        params: <String, dynamic>{'keywords': 'a'},
      );
      expect(core.requests.length, 2);
    });

    test('非 GET 与表外端点不缓存', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":200}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      await transport.request(base: _base, endpoint: '/search', method: 'POST');
      await transport.request(base: _base, endpoint: '/search', method: 'POST');
      expect(core.requests.length, 2);

      await transport.request(base: _base, endpoint: '/song/url/v1');
      await transport.request(base: _base, endpoint: '/song/url/v1');
      expect(core.requests.length, 4);
    });

    test('失败响应（code != 200）不写缓存', () async {
      final _FakeCore core = _FakeCore(<Map<String, dynamic>>[
        _coreJson(body: '{"code":500,"message":"boom"}'),
      ]);
      final ApiTransport transport = ApiTransport(coreRequest: core.handle);

      await transport.request(
        base: _base,
        endpoint: '/user/playlist',
        params: <String, dynamic>{'uid': 1},
      );
      await transport.request(
        base: _base,
        endpoint: '/user/playlist',
        params: <String, dynamic>{'uid': 1},
      );

      expect(core.requests.length, 2);
      expect(transport.cache.length, 0);
    });

    test('ttlFor 取 cache-ttl.ts 的表值', () {
      expect(ApiCache.ttlFor('/lyric'), const Duration(days: 7));
      expect(ApiCache.ttlFor('/song/detail'), const Duration(days: 1));
      expect(ApiCache.ttlFor('/search'), const Duration(minutes: 10));
      expect(ApiCache.ttlFor('/search', method: 'get'), const Duration(minutes: 10));
      expect(ApiCache.ttlFor('/search', method: 'POST'), Duration.zero);
      expect(ApiCache.ttlFor('/song/url/v1'), Duration.zero);
      expect(ApiCache.ttlFor('/not-in-table'), Duration.zero);
    });

    test('LRU 淘汰、remove 与 clear', () {
      final _FakeClock clock = _FakeClock();
      final ApiCache cache = ApiCache(maxEntries: 2, clock: clock.read);

      cache.set('k1', <String, dynamic>{'code': 200, 'tag': 'k1'}, const Duration(minutes: 5));
      cache.set('k2', <String, dynamic>{'code': 200, 'tag': 'k2'}, const Duration(minutes: 5));
      expect(cache.get('k1'), isNotNull); // k1 变成最近使用
      cache.set('k3', <String, dynamic>{'code': 200, 'tag': 'k3'}, const Duration(minutes: 5));

      expect(cache.length, 2);
      expect(cache.get('k1'), isNotNull);
      expect(cache.get('k3'), isNotNull);
      expect(cache.get('k2'), isNull);

      cache.remove('k1');
      expect(cache.get('k1'), isNull);
      cache.clear();
      expect(cache.length, 0);
    });

    test('set 拒绝空键与非正 TTL', () {
      final ApiCache cache = ApiCache();
      cache.set('', <String, dynamic>{'code': 200}, const Duration(minutes: 1));
      cache.set('k', <String, dynamic>{'code': 200}, Duration.zero);
      expect(cache.length, 0);
    });

    test('isCacheableResponse 只放行成功或无 code 的响应', () {
      expect(isCacheableResponse(<String, dynamic>{'code': 200}), isTrue);
      expect(isCacheableResponse(<String, dynamic>{'code': 502}), isFalse);
      expect(isCacheableResponse(<String, dynamic>{'code': -1}), isFalse);
      expect(isCacheableResponse(<String, dynamic>{'code': '200'}), isFalse);
      expect(isCacheableResponse(<String, dynamic>{'songs': <int>[1]}), isTrue);
    });
  });

  group('CookieJar', () {
    test('extractCookie 剥掉属性段', () {
      expect(
        extractCookie('MUSIC_U=a; Path=/; Domain=.music.163.com; HttpOnly'),
        'MUSIC_U=a',
      );
      expect(extractCookie(''), isEmpty);
    });

    test('mergeCookies：新值覆盖同名键、保留未提及键、空值删键', () {
      expect(
        mergeCookies('MUSIC_U=old; os=pc', 'MUSIC_U=new; NMTID=n'),
        'MUSIC_U=new; os=pc; NMTID=n',
      );
      expect(mergeCookies('MUSIC_U=old; os=pc', 'MUSIC_U='), 'os=pc');
      expect(mergeCookies(), isEmpty);
    });

    test('normalizeCookieForRequest：非空 MUSIC_U 才算登录，补 os=pc', () {
      expect(normalizeCookieForRequest('MUSIC_U=a'), 'MUSIC_U=a; os=pc');
      expect(normalizeCookieForRequest('MUSIC_U=a; os=android'), 'MUSIC_U=a; os=android');
      expect(normalizeCookieForRequest('MUSIC_U=; os=pc'), isEmpty);
      expect(normalizeCookieForRequest('NMTID=x; os=pc'), isEmpty);
      expect(normalizeCookieForRequest(''), isEmpty);
    });

    test('按 scope 隔离账号', () {
      final CookieJar jar = CookieJar();
      jar.set('MUSIC_U=one', scope: 'acct1');
      jar.set('MUSIC_U=two', scope: 'acct2');

      expect(jar.raw(scope: 'acct1'), 'MUSIC_U=one');
      expect(jar.raw(scope: 'acct2'), 'MUSIC_U=two');
      expect(jar.raw(), isEmpty);
      expect(jar.scopeCount, 2);

      jar.clear(scope: 'acct1');
      expect(jar.raw(scope: 'acct1'), isEmpty);
      expect(jar.isLoggedIn(scope: 'acct2'), isTrue);
      expect(jar.scopeCount, 1);
    });

    test('saveResponse 返回值表示是否变化', () {
      final CookieJar jar = CookieJar();
      expect(jar.saveResponse(null), isFalse);
      expect(jar.saveResponse(''), isFalse);
      expect(jar.saveResponse('MUSIC_U=a'), isTrue);
      expect(jar.saveResponse('MUSIC_U=a'), isFalse);
    });
  });
}
