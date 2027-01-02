import 'dart:convert';

import 'api_transport.dart';
import 'ncm_endpoints.dart';

/// NCM 调用的统一结果：把 [ApiTransport] 的 `{ok,status,data,cookie,error}` 与
/// 响应体里的业务 `code` 收拢成一个不抛异常的对象。
///
/// [ok] 为 true 的条件：传输层成功（2xx 且是 JSON 对象），且 body 里没有
/// 非 200 的 `code`（NCM 的 HTTP 状态码恒为 200，成败写在 body.code 里）。
class NcmResult {
  const NcmResult({
    required this.ok,
    required this.status,
    this.data,
    this.error,
  });

  final bool ok;
  final int status;
  final Map<String, dynamic>? data;
  final String? error;
}

/// 网易云端点客户端：方法名与参数语义对齐原仓库 `src/lib/api/client.ts` 的 `ncm` 对象，
/// 底层统一走 [ApiTransport.request]（provider 固定 `netease`）。
///
/// 所有方法都返回 [NcmResult] 且不抛异常；cookie 由 [ApiTransport] 的 cookie jar
/// 自动注入（与原实现一致：只要登录过就会带上，不只是 [NcmEndpoint.requiresCookie] 的接口）。
class NcmClient {
  /// [transport] 与 [coreRequest] 二选一：单测可直接传 [ApiTransport]（带假 core /
  /// 预置 cookie jar），也可只传假的 [CoreRequest]，内部会包一层默认 [ApiTransport]。
  /// 两者都不传时走真实 Rust 核。时间戳默认取 `DateTime.now()`，单测可注入 [clock]。
  NcmClient({
    ApiTransport? transport,
    CoreRequest? coreRequest,
    String? base,
    DateTime Function()? clock,
  })  : assert(transport == null || coreRequest == null,
            'transport 与 coreRequest 只能传一个'),
        _transport = transport ?? ApiTransport(coreRequest: coreRequest),
        _base = base,
        _clock = clock ?? DateTime.now;

  final ApiTransport _transport;

  /// 覆盖所有端点的根地址；null 时用各端点自带的 [NcmEndpoint.base]（`defaultApiBase`）。
  final String? _base;

  final DateTime Function() _clock;

  ApiTransport get transport => _transport;

  int _nowMs() => _clock().millisecondsSinceEpoch;

  /// [cookie] 为 null 时由 [ApiTransport] 从 cookie jar 取；传空串表示本次强制不带
  /// cookie（对应原实现的 `noCookie: true`）。
  Future<NcmResult> _send(
    NcmEndpoint endpoint, {
    Map<String, dynamic> params = const <String, dynamic>{},
    Map<String, dynamic>? body,
    String? cookie,
    bool Function(Map<String, dynamic>? data)? shouldSaveCookie,
  }) async {
    try {
      final Map<String, dynamic> raw = await _transport.request(
        provider: ncmProviderId,
        base: _base ?? endpoint.base,
        endpoint: endpoint.endpoint,
        method: endpoint.method,
        params: params,
        body: body,
        cookie: cookie,
        allowErrorBody: endpoint.allowErrorBody,
        shouldSaveCookie: shouldSaveCookie,
      );
      return _toResult(raw);
    } catch (error) {
      return NcmResult(
        ok: false,
        status: 0,
        data: null,
        error: 'NcmClient request failed: $error',
      );
    }
  }

  NcmResult _toResult(Map<String, dynamic> raw) {
    final Object? okField = raw['ok'];
    final Object? statusField = raw['status'];
    final Object? dataField = raw['data'];
    final Object? errorField = raw['error'];

    final bool transportOk = okField is bool && okField;
    final int status = statusField is num ? statusField.toInt() : 0;
    final Map<String, dynamic>? data =
        dataField is Map<String, dynamic> ? dataField : null;
    final String? transportError = errorField is String ? errorField : null;

    if (!transportOk) {
      return NcmResult(
        ok: false,
        status: status,
        data: data,
        error: transportError ?? (status > 0 ? 'API error: $status' : 'request failed'),
      );
    }

    final int? code = _readCode(data?['code']);
    if (code != null && code != 200) {
      return NcmResult(
        ok: false,
        status: status,
        data: data,
        error: _readMessage(data) ?? 'Netease API error: $code',
      );
    }
    return NcmResult(ok: true, status: status, data: data);
  }

  static int? _readCode(Object? value) {
    if (value is num && value.isFinite) return value.toInt();
    if (value is String) return int.tryParse(value.trim());
    return null;
  }

  static String? _readMessage(Map<String, dynamic>? data) {
    if (data == null) return null;
    final Object? message = data['message'];
    if (message is String && message.trim().isNotEmpty) return message.trim();
    final Object? msg = data['msg'];
    if (msg is String && msg.trim().isNotEmpty) return msg.trim();
    return null;
  }

  // ── 搜索 ───────────────────────────────────────────────────────

  /// 歌曲搜索（`/search` type=1）。原 `ncm.searchSongs`。
  Future<NcmResult> search(String keywords, {int limit = 30, int offset = 0}) {
    return _send(NcmEndpoints.searchSongs, params: <String, dynamic>{
      'keywords': keywords,
      'limit': limit,
      'offset': offset,
      'type': 1,
    });
  }

  Future<NcmResult> searchSongs(String keywords, {int limit = 30, int offset = 0}) =>
      search(keywords, limit: limit, offset: offset);

  /// 歌手搜索（`/search` type=100）。
  Future<NcmResult> searchArtists(String keywords, {int limit = 20, int offset = 0}) {
    return _send(NcmEndpoints.searchArtists, params: <String, dynamic>{
      'keywords': keywords,
      'limit': limit,
      'offset': offset,
      'type': 100,
    });
  }

  /// 歌单搜索（`/search` type=1000）。
  Future<NcmResult> searchPlaylists(String keywords, {int limit = 20, int offset = 0}) {
    return _send(NcmEndpoints.searchPlaylists, params: <String, dynamic>{
      'keywords': keywords,
      'limit': limit,
      'offset': offset,
      'type': 1000,
    });
  }

  /// 云搜索（`/cloudsearch`），返回结果与 `/search` 同形。
  Future<NcmResult> cloudsearch(String keywords, {int limit = 30, int offset = 0}) {
    return _send(NcmEndpoints.cloudsearch, params: <String, dynamic>{
      'keywords': keywords,
      'limit': limit,
      'offset': offset,
    });
  }

  Future<NcmResult> searchHot() => _send(NcmEndpoints.searchHot);

  /// 网易云云盘（自己的上传）。
  Future<NcmResult> userCloud({int limit = 200, int offset = 0}) {
    return _send(NcmEndpoints.userCloud, params: <String, dynamic>{
      'limit': limit,
      'offset': offset,
      'timestamp': _nowMs(),
    });
  }

  // ── 歌曲 / 歌词 ────────────────────────────────────────────────

  /// `/song/url/v1`，默认 `lossless`，`unblock` 按原实现序列化为 `'true'`/`'false'`。
  Future<NcmResult> songUrl(String id, {String level = 'lossless', bool unblock = false}) {
    return _send(NcmEndpoints.songUrl, params: <String, dynamic>{
      'id': id,
      'level': level,
      'unblock': unblock ? 'true' : 'false',
    });
  }

  /// 老版 `/song/url`，用 `br` 码率，作 fallback 兜底。
  Future<NcmResult> songUrlOld(String id, {int br = 320000}) {
    return _send(NcmEndpoints.songUrlOld, params: <String, dynamic>{'id': id, 'br': br});
  }

  /// 灰色歌曲直链（UnblockNeteaseMusic）。
  Future<NcmResult> songUrlMatch(String id) {
    return _send(NcmEndpoints.songUrlMatch, params: <String, dynamic>{'id': id});
  }

  Future<NcmResult> lyric(String id) {
    return _send(NcmEndpoints.lyric, params: <String, dynamic>{'id': id});
  }

  Future<NcmResult> lyricNew(String id) {
    return _send(NcmEndpoints.lyricNew, params: <String, dynamic>{'id': id});
  }

  /// 歌曲详情；`ids` 按原实现用逗号拼接。
  Future<NcmResult> songDetail(List<String> ids) {
    return _send(NcmEndpoints.songDetail, params: <String, dynamic>{'ids': ids.join(',')});
  }

  // ── 歌单 ───────────────────────────────────────────────────────

  Future<NcmResult> playlistDetail(String id) {
    return _send(NcmEndpoints.playlistDetail, params: <String, dynamic>{'id': id});
  }

  Future<NcmResult> playlistTracks(String id, {int limit = 100, int offset = 0}) {
    return _send(NcmEndpoints.playlistTracks, params: <String, dynamic>{
      'id': id,
      'limit': limit,
      'offset': offset,
    });
  }

  Future<NcmResult> playlistAddTrack(String id, List<String> tracks) {
    return _playlistTracksOp(NcmEndpoints.playlistAddTrack, 'add', id, tracks);
  }

  Future<NcmResult> playlistRemoveTrack(String id, List<String> tracks) {
    return _playlistTracksOp(NcmEndpoints.playlistRemoveTrack, 'del', id, tracks);
  }

  Future<NcmResult> _playlistTracksOp(
    NcmEndpoint endpoint,
    String op,
    String id,
    List<String> tracks,
  ) {
    return _send(endpoint, params: <String, dynamic>{
      'op': op,
      'pid': id,
      'tracks': tracks.join(','),
      'timestamp': _nowMs(),
    });
  }

  /// 新建歌单；`privacy` 为 true 时传 `'10'`（隐私歌单），不传即公开。
  Future<NcmResult> playlistCreate(String name, {bool privacy = false}) {
    return _send(NcmEndpoints.playlistCreate, params: <String, dynamic>{
      'name': name,
      'timestamp': _nowMs(),
      if (privacy) 'privacy': '10',
    });
  }

  Future<NcmResult> playlistRename(String id, String name) {
    return _send(NcmEndpoints.playlistRename, params: <String, dynamic>{
      'id': id,
      'name': name,
      'timestamp': _nowMs(),
    });
  }

  Future<NcmResult> playlistUpdateDesc(String id, String desc) {
    return _send(NcmEndpoints.playlistUpdateDesc, params: <String, dynamic>{
      'id': id,
      'desc': desc,
      'timestamp': _nowMs(),
    });
  }

  Future<NcmResult> playlistDelete(String id) {
    return _send(NcmEndpoints.playlistDelete, params: <String, dynamic>{
      'id': id,
      'timestamp': _nowMs(),
    });
  }

  /// 收藏/取消收藏歌单：`t=1` 订阅，`t=2` 取消。
  Future<NcmResult> playlistSubscribe(String id, {bool subscribe = true}) {
    return _send(NcmEndpoints.playlistSubscribe, params: <String, dynamic>{
      'id': id,
      't': subscribe ? 1 : 2,
      'timestamp': _nowMs(),
    });
  }

  Future<NcmResult> userPlaylist(String uid, {int? limit, int? offset}) {
    return _send(NcmEndpoints.userPlaylist, params: <String, dynamic>{
      'uid': uid,
      if (limit != null) 'limit': limit,
      if (offset != null) 'offset': offset,
    });
  }

  // ── 用户 / 账号 ────────────────────────────────────────────────

  Future<NcmResult> userDetail(String uid) {
    return _send(NcmEndpoints.userDetail, params: <String, dynamic>{'uid': uid});
  }

  Future<NcmResult> userLevel() => _send(NcmEndpoints.userLevel);

  /// `/user/account`：POST，时间戳放 query，body 必须是 `{}`（原实现依赖「有 body
  /// 才把 cookie 放进表单」的浏览器路径语义，这里保持形状一致）。
  Future<NcmResult> userAccount() {
    return _send(
      NcmEndpoints.userAccount,
      params: <String, dynamic>{'timestamp': _nowMs()},
      body: const <String, dynamic>{},
    );
  }

  Future<NcmResult> userRecord(String uid, {int type = 1}) {
    return _send(NcmEndpoints.userRecord, params: <String, dynamic>{'uid': uid, 'type': type});
  }

  Future<NcmResult> recentPlayedSongs({int limit = 100}) {
    return _send(NcmEndpoints.recentPlayedSongs, params: <String, dynamic>{
      'limit': limit,
      'timestamp': _nowMs(),
    });
  }

  Future<NcmResult> userSubcount() => _send(NcmEndpoints.userSubcount);

  Future<NcmResult> userFollows(String uid, {int limit = 30, int offset = 0}) {
    return _send(NcmEndpoints.userFollows, params: <String, dynamic>{
      'uid': uid,
      'limit': limit,
      'offset': offset,
    });
  }

  Future<NcmResult> userFolloweds(String uid, {int limit = 30, int offset = 0}) {
    return _send(NcmEndpoints.userFolloweds, params: <String, dynamic>{
      'uid': uid,
      'limit': limit,
      'offset': offset,
    });
  }

  Future<NcmResult> userFollow(String id, {bool follow = true}) {
    return _send(NcmEndpoints.userFollow, params: <String, dynamic>{
      'id': id,
      't': follow ? 1 : 0,
      'timestamp': _nowMs(),
    });
  }

  /// 喜欢/取消喜欢歌曲；传了 [uid] 走 `/song/like`，否则走 `/like`（原 `ncm.like`）。
  Future<NcmResult> like(String id, {bool like = true, String? uid}) {
    final int timestamp = _nowMs();
    if (uid != null) {
      return _send(NcmEndpoints.likeByUid, params: <String, dynamic>{
        'id': id,
        'uid': uid,
        'like': like,
        'timestamp': timestamp,
      });
    }
    return _send(NcmEndpoints.like, params: <String, dynamic>{
      'id': id,
      'like': like,
      'timestamp': timestamp,
    });
  }

  Future<NcmResult> likelist(String uid) {
    return _send(NcmEndpoints.likelist, params: <String, dynamic>{'uid': uid});
  }

  /// `/song/like/check`：`ids` 是 JSON 字符串数组（`JSON.stringify` 语义）。
  Future<NcmResult> songLikeCheck(List<String> ids) {
    return _send(NcmEndpoints.songLikeCheck, params: <String, dynamic>{
      'ids': jsonEncode(ids),
      'timestamp': _nowMs(),
    });
  }

  // ── 登录 / 会话 ────────────────────────────────────────────────

  /// 二维码登录第一步：GET `/login/qr/key`。返回的 `data.unikey` 是后续两步的 key。
  /// 原实现 `noCookie` + `saveCookie: false`：不带已有 cookie。
  Future<NcmResult> loginQrKey() {
    return _send(
      NcmEndpoints.loginQrKey,
      params: <String, dynamic>{'timestamp': _nowMs(), 'noCookie': true},
      cookie: '',
    );
  }

  /// 二维码登录第二步：GET `/login/qr/create`，`qrimg=true` 让服务端一并返回 base64 图。
  /// 原实现 `noCookie` + `saveCookie: false`：不带已有 cookie。
  Future<NcmResult> loginQrCreate(String key, {bool qrimg = true}) {
    return _send(
      NcmEndpoints.loginQrCreate,
      params: <String, dynamic>{
        'key': key,
        'qrimg': qrimg,
        'timestamp': _nowMs(),
        'noCookie': true,
      },
      cookie: '',
    );
  }

  /// 二维码登录轮询：GET `/login/qr/check`。服务端把轮询状态写在 `body.code`：
  /// 800 过期 / 801 待扫码 / 802 待确认 / 803 登录成功（803 时响应带新 cookie）。
  ///
  /// 注意 803 等状态码不是 200，按 [NcmResult] 的通用判定 `ok` 会是 false，调用方应
  /// 以 `result.data?['code']` 为准（与原 `auth.svelte.ts` 的轮询逻辑一致）。
  /// 仅 803 的 cookie 会落进 [CookieJar]；[isActive] 为 false（已取消/切页）则丢弃。
  Future<NcmResult> loginQrCheck(String key, {bool Function()? isActive}) {
    return _send(
      NcmEndpoints.loginQrCheck,
      params: <String, dynamic>{
        'key': key,
        'timestamp': _nowMs(),
        'noCookie': true,
      },
      cookie: '',
      shouldSaveCookie: (Map<String, dynamic>? data) =>
          _qrCheckCode(data) == 803 && (isActive?.call() ?? true),
    );
  }

  static int? _qrCheckCode(Map<String, dynamic>? data) {
    if (data == null) return null;
    final int? outer = _readCode(data['code']);
    final Object? nested = data['data'];
    final int? inner =
        nested is Map<String, dynamic> ? _readCode(nested['code']) : null;
    if (outer == 803 || inner == 803) return 803;
    return outer != null && outer != 200 ? outer : inner ?? outer;
  }

  /// 手机号登录：POST `/login/cellphone`，`phone`/`password` 全在 body。
  /// 登录成功后响应带回的 cookie（响应头，或 body 的 `cookie` / `data.cookie`）
  /// 由 [ApiTransport] 的 [CookieJar] 自动合并且保存，后续请求自动携带。
  Future<NcmResult> loginCellphone(String phone, String password) {
    return _send(
      NcmEndpoints.loginCellphone,
      body: <String, dynamic>{'phone': phone, 'password': password},
    );
  }

  /// 邮箱登录：POST `/login`（端点是 `/login` 不是 `/login/email`），
  /// `email`/`password` 全在 body。cookie 保存行为同 [loginCellphone]。
  Future<NcmResult> loginEmail(String email, String password) {
    return _send(
      NcmEndpoints.loginEmail,
      body: <String, dynamic>{'email': email, 'password': password},
    );
  }

  /// 退出登录：POST `/logout`，timestamp 放 query，body 必须是 `{}`（与原实现一致，
  /// 依赖「有 body 才带 cookie」的语义）。请求结束后无论成败都清空 [CookieJar]
  /// （对齐原 `auth.logout()` 的 `clearCookie()`）。
  Future<NcmResult> logout() async {
    final NcmResult result = await _send(
      NcmEndpoints.logout,
      params: <String, dynamic>{'timestamp': _nowMs()},
      body: const <String, dynamic>{},
    );
    _transport.cookies.clear();
    return result;
  }

  /// 查询登录态：POST `/login/status`，params 带 `timestamp` 与 `ua=pc`，body 恒为对象；
  /// [cookie] 非空时放 body 的 `cookie` 字段（原实现 `cookie ? {cookie} : {}`）。
  ///
  /// 判定口径对齐原 `classifyLoginStatus`：`code` 301/302、`account.anonimousUser`
  /// 为 true、或 code=200 且 `account` 为 null 都表示未登录/已失效；`code` 可能在外层
  /// 也可能在 `data` 内层，两处都要看。这里只透传原始结果，不替调用方下结论。
  Future<NcmResult> loginStatus([String? cookie]) {
    return _send(
      NcmEndpoints.loginStatus,
      params: <String, dynamic>{'timestamp': _nowMs(), 'ua': 'pc'},
      body: cookie != null && cookie.isNotEmpty
          ? <String, dynamic>{'cookie': cookie}
          : <String, dynamic>{},
    );
  }

  /// 校验配对会话 cookie：POST `/login/status`，cookie 放 body。
  /// 原实现 `noCookie` + `saveCookie: false`：不发送 CookieJar 里的 cookie，也不把
  /// 响应 cookie 写进 CookieJar。校验通过后由调用方自行 `transport.cookies.set(cookie)`。
  ///
  /// [ApiTransport] 本身没有「不保存响应 cookie」开关，这里在请求前记录 CookieJar
  /// 原始值、请求后恢复，等效于 `saveCookie: false`。
  Future<NcmResult> verifyPairedCookie(String cookie) async {
    final String before = _transport.cookies.raw();
    final NcmResult result = await _send(
      NcmEndpoints.verifyPairedCookie,
      params: <String, dynamic>{'timestamp': _nowMs(), 'ua': 'pc'},
      body: <String, dynamic>{'cookie': cookie},
      cookie: '',
    );
    _transport.cookies.set(before.isEmpty ? null : before);
    return result;
  }

  // ── 首页 / 推荐 ────────────────────────────────────────────────

  Future<NcmResult> personalized({int limit = 10}) {
    return _send(NcmEndpoints.personalized, params: <String, dynamic>{'limit': limit});
  }

  Future<NcmResult> recommendResource() => _send(NcmEndpoints.recommendResource);

  Future<NcmResult> banner() => _send(NcmEndpoints.banner);

  Future<NcmResult> recommendSongs({int limit = 10}) {
    return _send(NcmEndpoints.recommendSongs, params: <String, dynamic>{'limit': limit});
  }

  Future<NcmResult> personalFm() {
    return _send(NcmEndpoints.personalFm, params: <String, dynamic>{'timestamp': _nowMs()});
  }

  Future<NcmResult> personalizedNewSong({int limit = 12}) {
    return _send(NcmEndpoints.personalizedNewSong, params: <String, dynamic>{'limit': limit});
  }

  Future<NcmResult> homepageBlockPage({bool refresh = false, Object? cursor}) {
    return _send(NcmEndpoints.homepageBlockPage, params: <String, dynamic>{
      'refresh': refresh,
      if (cursor != null) 'cursor': cursor,
    });
  }

  Future<NcmResult> historyRecommendSongs() => _send(NcmEndpoints.historyRecommendSongs);

  Future<NcmResult> historyRecommendSongsDetail({String? date}) {
    return _send(NcmEndpoints.historyRecommendSongsDetail, params: <String, dynamic>{
      if (date != null) 'date': date,
    });
  }

  Future<NcmResult> simiSong(String id) {
    return _send(NcmEndpoints.simiSong, params: <String, dynamic>{'id': id});
  }

  Future<NcmResult> simiPlaylist(String id) {
    return _send(NcmEndpoints.simiPlaylist, params: <String, dynamic>{'id': id});
  }

  Future<NcmResult> commentMusic(
    String id, {
    int limit = 20,
    int offset = 0,
    Object? before,
  }) {
    return _send(NcmEndpoints.commentMusic, params: <String, dynamic>{
      'id': id,
      'limit': limit,
      'offset': offset,
      if (before != null) 'before': before,
    });
  }

  /// 发表评论（`type`: 0 歌曲 / 2 歌单 / 3 专辑）。
  Future<NcmResult> commentAdd(String id, String content, {int type = 0}) {
    return _send(
      NcmEndpoints.commentAdd,
      params: <String, dynamic>{'timestamp': _nowMs()},
      body: <String, dynamic>{'t': 1, 'type': type, 'id': id, 'content': content},
    );
  }

  // ── 榜单 / 专辑 / 歌手 ─────────────────────────────────────────

  Future<NcmResult> topAlbum({
    String area = 'ALL',
    int limit = 20,
    int offset = 0,
    String type = 'new',
    Object? year,
    Object? month,
  }) {
    return _send(NcmEndpoints.topAlbum, params: <String, dynamic>{
      'area': area,
      'limit': limit,
      'offset': offset,
      'type': type,
      if (year != null) 'year': year,
      if (month != null) 'month': month,
    });
  }

  Future<NcmResult> albumNewest() => _send(NcmEndpoints.albumNewest);

  Future<NcmResult> albumNew({String area = 'ALL', int limit = 20, int offset = 0}) {
    return _send(NcmEndpoints.albumNew, params: <String, dynamic>{
      'area': area,
      'limit': limit,
      'offset': offset,
    });
  }

  Future<NcmResult> artistDetail(String id) {
    return _send(NcmEndpoints.artistDetail, params: <String, dynamic>{'id': id});
  }

  Future<NcmResult> artistSongs(String id, {int limit = 50, int offset = 0}) {
    return _send(NcmEndpoints.artistSongs, params: <String, dynamic>{
      'id': id,
      'limit': limit,
      'offset': offset,
    });
  }

  Future<NcmResult> artistAlbums(String id, {int limit = 50, int offset = 0}) {
    return _send(NcmEndpoints.artistAlbums, params: <String, dynamic>{
      'id': id,
      'limit': limit,
      'offset': offset,
    });
  }

  Future<NcmResult> artistSub(String id, {bool subscribe = true}) {
    return _send(NcmEndpoints.artistSub, params: <String, dynamic>{
      'id': id,
      't': subscribe ? 1 : 0,
    });
  }

  Future<NcmResult> album(String id) {
    return _send(NcmEndpoints.album, params: <String, dynamic>{'id': id});
  }

  Future<NcmResult> toplist() => _send(NcmEndpoints.toplist);

  /// 榜单详情：原 `ncm.toplistDetail` → `/top/list`。
  Future<NcmResult> toplistDetail(String id, {int limit = 50}) {
    return _send(NcmEndpoints.toplistDetail, params: <String, dynamic>{
      'id': id,
      'limit': limit,
    });
  }

  Future<NcmResult> topPlaylist({String cat = '全部', int limit = 20, int offset = 0}) {
    return _send(NcmEndpoints.topPlaylist, params: <String, dynamic>{
      'cat': cat,
      'limit': limit,
      'offset': offset,
    });
  }

  Future<NcmResult> topSongs({int type = 0}) {
    return _send(NcmEndpoints.topSongs, params: <String, dynamic>{'type': type});
  }

  // ── 其它 ───────────────────────────────────────────────────────

  /// 听歌记录上报（`/scrobble/v1`）。原实现要求 body 里 `code === 200` 且 `data`
  /// 是字符串，否则抛错；这里不抛，改为 `ok=false` + 固定错误文案。
  Future<NcmResult> scrobble(
    String id,
    num time, {
    int? total,
    String? name,
    String? artist,
    String? level,
  }) async {
    final Map<String, dynamic> body = <String, dynamic>{
      'id': id,
      'time': time.round(),
      if (total != null) 'total': total,
      if (name != null) 'name': name,
      if (artist != null) 'artist': artist,
      if (level != null) 'level': level,
    };
    final NcmResult result = await _send(
      NcmEndpoints.scrobble,
      params: <String, dynamic>{'timestamp': _nowMs()},
      body: body,
    );
    if (!result.ok) return result;
    if (result.data?['data'] is! String) {
      return NcmResult(
        ok: false,
        status: result.status,
        data: result.data,
        error: '网易云未确认听歌记录上报',
      );
    }
    return result;
  }

  Future<NcmResult> vipInfo() => _send(NcmEndpoints.vipInfo);

  Future<NcmResult> vipInfoV2() => _send(NcmEndpoints.vipInfoV2);
}
