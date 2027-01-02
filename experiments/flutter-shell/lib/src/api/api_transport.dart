import 'dart:async';
import 'dart:convert';

import '../native/zt_core.dart';

/// Rust 核 `zt_core_api_request` 的调用函数类型。
///
/// 入参/出参形状见 `rust/zt_core/src/api.rs` 的「C ABI 协议」注释：入参是
/// `{provider, base, endpoint, method, params, body, cookie, allowErrorBody}`，
/// 出参是 `{ok, status, headers?, body, cookie, error}`，其中 `body` 是**原始响应文本**，
/// JSON 解析（含 `fallback_body` 的 code:-1 兜底）由本文件负责。
///
/// 真核由后台 isolate 调用；测试可注入同步或异步假实现。
typedef CoreRequest = FutureOr<Map<String, dynamic>> Function(
  Map<String, dynamic> request,
);

/// 默认 API 根地址，与 `src/lib/api/session.ts` 的 `DEFAULT_API_BASE` 一致。
const String defaultApiBase = 'https://music.xubuyuan.top';

/// Rust 核缺失时的降级出参，形状对齐 `zt_core_api_request`。
const Map<String, dynamic> _coreUnavailable = <String, dynamic>{
  'ok': false,
  'status': 0,
  'body': '',
  'cookie': null,
  'error': 'zt_core unavailable',
};

Map<String, dynamic> _ztCoreRequest(Map<String, dynamic> request) {
  final ZtCore? core = ZtCore.maybe;
  if (core == null || !core.supportsApiRequest) return _coreUnavailable;
  return core.apiRequest(request);
}

// ── cookie：对齐 src/lib/api/session.ts ─────────────────────────

final RegExp _cookieAttributePattern =
    RegExp(r'^(Path|Domain|Expires|Max-Age|HttpOnly|Secure|SameSite)', caseSensitive: false);

/// 剥掉 Set-Cookie 的属性段，只留 `k=v`（session.ts 的 `extractCookie`）。
/// Rust 侧 `collect_set_cookie` 已经截过一次，这里兜住调用方直接塞原始头的情况。
String extractCookie(String raw) {
  if (raw.isEmpty) return '';
  final List<String> parts = <String>[];
  for (final String part in raw.split(';')) {
    final String kv = part.trim();
    if (!kv.contains('=') || _cookieAttributePattern.hasMatch(kv)) continue;
    parts.add(kv);
  }
  return parts.join('; ');
}

/// 合并两个 cookie 串：[incoming] 覆盖 [existing] 的同名键，保留 [existing] 未被提及的键。
///
/// 两侧规则不同是刻意的（照抄 session.ts 的 `mergeCookies`）：新值里的空值
/// （`MUSIC_U=; Expires=...`，属性已被截掉）表示服务端在清这个 cookie，必须删键；
/// 留成空串会让 `startsWith('MUSIC_U=')` 仍判定为已登录。
String mergeCookies([String existing = '', String incoming = '']) {
  final Map<String, String> map = <String, String>{};
  for (final String part in existing.split(';')) {
    final String kv = part.trim();
    final int eq = kv.indexOf('=');
    if (eq > 0) map[kv.substring(0, eq)] = kv.substring(eq + 1);
  }
  for (final String part in incoming.split(';')) {
    final String kv = part.trim();
    final int eq = kv.indexOf('=');
    if (eq <= 0) continue;
    final String key = kv.substring(0, eq);
    final String value = kv.substring(eq + 1);
    if (value.trim().isEmpty) {
      map.remove(key);
    } else {
      map[key] = value;
    }
  }
  final StringBuffer buffer = StringBuffer();
  map.forEach((String key, String value) {
    if (buffer.isNotEmpty) buffer.write('; ');
    buffer.write('$key=$value');
  });
  return buffer.toString();
}

/// 出网前的 cookie 规范化：非空 `MUSIC_U` 才算登录态，否则整串作废；缺 `os=` 补 `os=pc`。
String normalizeCookieForRequest(String cookieString) {
  if (cookieString.isEmpty) return '';
  final List<String> parts = <String>[];
  for (final String part in cookieString.split(';')) {
    final String kv = part.trim();
    if (kv.contains('=')) parts.add(kv);
  }
  if (!parts.any((String p) => p.startsWith('MUSIC_U=') && p.length > 'MUSIC_U='.length)) {
    return '';
  }
  if (!parts.any((String p) => p.startsWith('os='))) parts.add('os=pc');
  return parts.join('; ');
}

/// 响应里出现空值 cookie（`MUSIC_U=`）＝ 服务端明确在清登录态。
bool _serverClearedCookie(String extracted) {
  for (final String part in extracted.split(';')) {
    final int eq = part.indexOf('=');
    if (eq > 0 && part.substring(eq + 1).trim().isEmpty) return true;
  }
  return false;
}

/// 会话 cookie 容器：按 scope（账号/会话）保存原始 cookie 串。
///
/// 纯 Dart、不落盘，持久化留给上层；语义取自 session.ts 的 `apiSession`。
class CookieJar {
  CookieJar({this.defaultScope = 'default'});

  /// 未显式传 scope 时使用的账号槽位名。
  final String defaultScope;

  final Map<String, String> _rawByScope = <String, String>{};
  int _revision = 0;

  /// 会话被改写（登录、退出、取消）的次数；用于丢弃迟到的登录响应。
  int get revision => _revision;

  /// 原样保存的 cookie（可能还不是有效登录态）。
  String raw({String? scope}) => _rawByScope[scope ?? defaultScope] ?? '';

  /// 可以直接发给服务端的 cookie；非登录态返回空串。
  String normalized({String? scope}) => normalizeCookieForRequest(raw(scope: scope));

  bool isLoggedIn({String? scope}) => normalized(scope: scope).isNotEmpty;

  /// 整体覆盖某个 scope（对应 `setCookie` / `clearCookie`）。
  void set(String? cookie, {String? scope}) {
    _revision++;
    final String key = scope ?? defaultScope;
    if (cookie == null || cookie.isEmpty) {
      _rawByScope.remove(key);
      return;
    }
    _rawByScope[key] = cookie;
  }

  void clear({String? scope}) {
    _revision++;
    _rawByScope.remove(scope ?? defaultScope);
  }

  /// 把响应带回的 cookie 并进会话，返回是否真的改了。
  ///
  /// 与 `saveCookieFromResponse` 同规则：合并后仍含非空 `MUSIC_U`、或者服务端在清
  /// cookie，才落盘。否则匿名接口回来的 `__csrf`/`NMTID` 会把登录态整串抹掉。
  bool saveResponse(String? incoming, {String? scope}) {
    final String extracted = extractCookie(incoming ?? '');
    if (extracted.isEmpty) return false;
    final String key = scope ?? defaultScope;
    final String old = _rawByScope[key] ?? '';
    if (extracted == old) return false;
    final String merged = mergeCookies(old, extracted);
    if (!_serverClearedCookie(extracted) && normalizeCookieForRequest(merged).isEmpty) {
      return false;
    }
    _rawByScope[key] = merged;
    _revision++;
    return true;
  }

  int get scopeCount => _rawByScope.length;
}

// ── 缓存：对齐 src/lib/api/cache-ttl.ts / cache-policy.ts ─────────

/// 端点默认 TTL（秒），逐条抄自 cache-ttl.ts 的 `CACHE_TTL`。表里没有的端点不缓存。
const Map<String, int> _cacheTtlSeconds = <String, int>{
  '/lyric': 7 * 24 * 60 * 60,
  '/lyric/new': 7 * 24 * 60 * 60,
  '/song/detail': 24 * 60 * 60,
  '/playlist/detail': 30 * 60,
  '/playlist/track/all': 30 * 60,
  '/album': 6 * 60 * 60,
  '/artist/detail': 12 * 60 * 60,
  '/artist/songs': 2 * 60 * 60,
  '/artist/album': 12 * 60 * 60,
  '/banner': 30 * 60,
  '/personalized': 30 * 60,
  '/top/playlist': 30 * 60,
  '/personalized/newsong': 30 * 60,
  '/recommend/songs': 10 * 60,
  '/album/newest': 2 * 60 * 60,
  '/homepage/block/page': 20 * 60,
  '/recommend/resource': 15 * 60,
  '/cloudsearch': 10 * 60,
  '/search': 10 * 60,
  '/user/playlist': 5 * 60,
  '/user/record': 5 * 60,
  '/user/subcount': 5 * 60,
  '/user/detail': 5 * 60,
  '/user/level': 5 * 60,
  '/toplist': 60 * 60,
  '/toplist/detail': 30 * 60,
  '/top/list': 30 * 60,
  '/history/recommend/songs': 15 * 60,
  '/history/recommend/songs/detail': 15 * 60,
  // 以下是明确不缓存的端点（TTL 0），列出来只为「查过表」和「没查过表」可区分。
  '/song/url/v1': 0,
  '/song/url': 0,
  '/song/url/match': 0,
  '/vip/info': 0,
  '/vip/info/v2': 0,
  '/login/status': 0,
};

/// 响应能不能进缓存（cache-ttl.ts 的 `isCacheableResponse`）。
///
/// NCM 把成败放在 body 的 `code` 里、HTTP 永远 200，失败响应长得跟成功一样，
/// 不挡掉就会出现「代理抽一次 502、歌词一周没了」。没有 `code` 字段的照缓存。
bool isCacheableResponse(Map<String, dynamic> data) {
  final Object? code = data['code'];
  if (code == null) return true;
  return code is num && code == 200;
}

/// 参数稳定序列化：Map 的键排序后输出，保证同参不同插入顺序得到同一个缓存键。
String _stableEncode(Object? value) {
  if (value is Map<Object?, Object?>) {
    final List<String> keys = <String>[];
    for (final Object? key in value.keys) {
      keys.add('$key');
    }
    keys.sort();
    final StringBuffer buffer = StringBuffer('{');
    for (var i = 0; i < keys.length; i++) {
      if (i > 0) buffer.write(',');
      buffer.write(keys[i]);
      buffer.write(':');
      buffer.write(_stableEncode(value[keys[i]]));
    }
    buffer.write('}');
    return buffer.toString();
  }
  if (value is List<Object?>) {
    final StringBuffer buffer = StringBuffer('[');
    for (var i = 0; i < value.length; i++) {
      if (i > 0) buffer.write(',');
      buffer.write(_stableEncode(value[i]));
    }
    buffer.write(']');
    return buffer.toString();
  }
  if (value is String) return jsonEncode(value);
  return '$value';
}

/// 缓存键（cache-policy.ts 的 `createApiCacheKey`）。TTL 为 0 表示不缓存，返回空串。
///
/// 用**完整 cookie**参与 key：早期版本截了前 48 字符，不同账号前缀相同
/// （`MUSIC_U=/os=pc; MUSIC_U=`）会跨账号串数据。
String createApiCacheKey({
  required String provider,
  required String base,
  required String endpoint,
  required String method,
  Map<String, dynamic>? params,
  Map<String, dynamic>? body,
  String cookie = '',
  required Duration ttl,
}) {
  if (ttl <= Duration.zero) return '';
  return <String>[
    provider,
    base,
    endpoint,
    method.toUpperCase(),
    _stableEncode(params),
    _stableEncode(body),
    cookie.isEmpty ? 'public' : cookie,
    '${ttl.inMilliseconds}',
  ].join('\n');
}

class _CacheEntry {
  const _CacheEntry(this.value, this.expiresAt);

  final Map<String, dynamic> value;
  final DateTime expiresAt;
}

/// 进程内 TTL 缓存，LRU 淘汰（Map 的插入顺序即访问顺序，命中时重插一次）。
///
/// 只到「热数据」这一层：持久层（Rust rusqlite）还没接，所以体积不做预算。
class ApiCache {
  ApiCache({this.maxEntries = 200, DateTime Function()? clock})
      : _clock = clock ?? (() => DateTime.now());

  final int maxEntries;
  final DateTime Function() _clock;

  final Map<String, _CacheEntry> _entries = <String, _CacheEntry>{};

  /// 端点默认 TTL；非 GET 与表外端点都是零（getApiCacheTtl 的规则）。
  static Duration ttlFor(String endpoint, {String method = 'GET'}) {
    if (method.toUpperCase() != 'GET') return Duration.zero;
    final int? seconds = _cacheTtlSeconds[endpoint];
    if (seconds == null || seconds <= 0) return Duration.zero;
    return Duration(seconds: seconds);
  }

  /// 命中返回**同一个 Map 引用**（不深拷贝），调用方别改它。
  Map<String, dynamic>? get(String key) {
    final _CacheEntry? entry = _entries.remove(key);
    if (entry == null) return null;
    if (!entry.expiresAt.isAfter(_clock())) return null;
    _entries[key] = entry;
    return entry.value;
  }

  void set(String key, Map<String, dynamic> value, Duration ttl) {
    if (key.isEmpty || ttl <= Duration.zero) return;
    _entries.remove(key);
    _entries[key] = _CacheEntry(value, _clock().add(ttl));
    while (_entries.length > maxEntries && _entries.isNotEmpty) {
      _entries.remove(_entries.keys.first);
    }
  }

  void remove(String key) => _entries.remove(key);

  void clear() => _entries.clear();

  int get length => _entries.length;
}

// ── 传输层 ────────────────────────────────────────────────────

/// 「怎么发请求」这一层：拼 core 入参、解析出参、缓存、cookie 进出。
/// 端点定义在业务层，这里不放具体接口。
class ApiTransport {
  /// [coreRequest] 注入点：单测传真值假实现，不传就走 `ZtCore.maybe`（核心缺失降级）。
  /// [cookieJar] / [cache] 同理，缺省各自新建一个。
  ApiTransport({
    CoreRequest? coreRequest,
    CookieJar? cookieJar,
    ApiCache? cache,
  })  : _coreRequest = coreRequest ?? _ztCoreRequest,
        cookies = cookieJar ?? CookieJar(),
        cache = cache ?? ApiCache();

  final CoreRequest _coreRequest;

  /// 会话 cookie；`request` 不传 `cookie` 时从这里取，响应 cookie 也写回这里。
  final CookieJar cookies;

  /// GET 结果的 TTL 缓存；不想要缓存的上层传 `ApiCache(maxEntries: 0)` 或自行 clear。
  final ApiCache cache;

  /// 发一次请求。返回 `{ok, status, data, cookie, error}`：
  ///
  /// * `data` 是解析后的 JSON 对象；拿不到对象时按 `fallback_body` 规则合成
  ///   `{code, message}`，**HTTP 2xx + 非 JSON 会把 ok 打成 false**（这是原实现立的不变量：
  ///   否则所有 `code === 200` 判定会把 HTML 错误页当成功，而原始响应体已经丢了）。
  /// * `cookie` 是本次响应带回的 Set-Cookie（缓存命中时为 null），默认并进 [cookies]；
  ///   [shouldSaveCookie] 可在解析后按业务状态码筛选，期间会话被改写则一律放弃。
  /// * 该方法不抛异常：core 调用失败也会以 `ok: false` + `error` 返回。
  Future<Map<String, dynamic>> request({
    required String base,
    required String endpoint,
    String method = 'GET',
    String provider = 'netease',
    Map<String, dynamic>? params,
    Map<String, dynamic>? body,
    String? cookie,
    bool allowErrorBody = false,
    bool Function(Map<String, dynamic>? data)? shouldSaveCookie,
    String? cookieScope,
  }) async {
    final String verb = method.toUpperCase();
    final String effectiveCookie = cookie ?? cookies.normalized(scope: cookieScope);
    final int cookieRevision = cookies.revision;

    final Duration ttl = ApiCache.ttlFor(endpoint, method: verb);
    final String cacheKey = createApiCacheKey(
      provider: provider,
      base: base,
      endpoint: endpoint,
      method: verb,
      params: params,
      body: body,
      cookie: effectiveCookie,
      ttl: ttl,
    );
    if (cacheKey.isNotEmpty) {
      final Map<String, dynamic>? hit = cache.get(cacheKey);
      if (hit != null) {
        return _result(ok: true, status: 200, data: hit);
      }
    }

    final Map<String, dynamic> payload = <String, dynamic>{
      'provider': provider,
      'base': base,
      'endpoint': endpoint,
      'method': verb,
      // params 始终是对象：Rust 侧对非对象的 params 连 query 都不拼（GET 的 cookie
      // 也要靠 query 带），空对象是原实现里 `params: RequestParams = {}` 的形状。
      'params': params ?? const <String, dynamic>{},
      // body 为 null 时原样传 null：Rust 侧 POST 会把 null 当 `{}`。
      'body': body,
      'cookie': effectiveCookie,
      'allowErrorBody': allowErrorBody,
    };

    final Map<String, dynamic> raw = await _invoke(payload);
    final Object? okField = raw['ok'];
    final Object? statusField = raw['status'];
    final Object? errorField = raw['error'];
    final Object? cookieField = raw['cookie'];
    final Object? bodyField = raw['body'];

    final int status = statusField is num ? statusField.toInt() : 0;
    final bool statusOk = status >= 200 && status < 300;
    // 核心没给 ok 时按状态码推；给了就以它为准（allowErrorBody 已折进核心侧的 ok）。
    bool ok = okField is bool ? okField : statusOk;
    String? error = errorField is String ? errorField : null;
    final String? responseCookie = cookieField is String ? cookieField : null;
    final String bodyText = bodyField is String ? bodyField : '';

    Object? decoded;
    if (bodyText.isNotEmpty) {
      try {
        decoded = jsonDecode(bodyText);
      } on FormatException {
        decoded = null;
      }
    }

    Map<String, dynamic>? data;
    if (decoded is Map<String, dynamic>) {
      data = decoded;
    } else if (!statusOk && bodyText.isEmpty) {
      // 网络层失败且没有响应体（超时、DNS、核心缺失），没有 data 可给。
      data = null;
    } else if (statusOk) {
      final String message = 'API response not JSON: $status';
      data = <String, dynamic>{'code': -1, 'message': message};
      ok = false;
      error ??= message;
    } else {
      final String message = error ?? 'API error: $status';
      data = <String, dynamic>{'code': status, 'message': message};
    }

    final String? bodyCookie = _cookieFromData(data);
    // 登录接口可能只在 body 给 cookie，已有响应头时也要合并，不能丢掉 MUSIC_U。
    final String incoming = <String>[
      if (bodyCookie != null && bodyCookie.isNotEmpty) bodyCookie,
      if (responseCookie != null && responseCookie.isNotEmpty) responseCookie,
    ].join('; ');
    // 登出或切换账号后，旧请求的响应不得覆盖新会话。
    if (incoming.isNotEmpty &&
        cookieRevision == cookies.revision &&
        (shouldSaveCookie?.call(data) ?? true)) {
      cookies.saveResponse(incoming, scope: cookieScope);
    }

    if (ok && data != null && cacheKey.isNotEmpty && isCacheableResponse(data)) {
      cache.set(cacheKey, data, ttl);
    }

    return _result(ok: ok, status: status, data: data, cookie: responseCookie, error: error);
  }

  Future<Map<String, dynamic>> _invoke(Map<String, dynamic> payload) async {
    try {
      return await _coreRequest(payload);
    } catch (error) {
      return <String, dynamic>{
        'ok': false,
        'status': 0,
        'body': '',
        'cookie': null,
        'error': 'zt_core call failed: $error',
      };
    }
  }

  Map<String, dynamic> _result({
    required bool ok,
    int status = 0,
    Map<String, dynamic>? data,
    String? cookie,
    String? error,
  }) {
    return <String, dynamic>{
      'ok': ok,
      'status': status,
      'data': data,
      'cookie': cookie,
      'error': error,
    };
  }

  /// 登录类接口会把新 cookie 放在 body 里（`{cookie: "..."}` 或 `{data: {cookie: ...}}`），
  /// 响应头没有时才用它，优先级与 session.ts 一致。
  static String? _cookieFromData(Map<String, dynamic>? data) {
    if (data == null) return null;
    final Object? direct = data['cookie'];
    if (direct is String && direct.isNotEmpty) return direct;
    final Object? nested = data['data'];
    if (nested is Map<String, dynamic>) {
      final Object? inner = nested['cookie'];
      if (inner is String && inner.isNotEmpty) return inner;
    }
    return null;
  }
}
