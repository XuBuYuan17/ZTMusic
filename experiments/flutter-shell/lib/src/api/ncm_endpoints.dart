import 'api_transport.dart';

/// NCM（网易云 API 代理）provider id，与 `rust/zt_core/src/api.rs` 的白名单对应。
const String ncmProviderId = 'netease';

const int _minute = 60;
const int _hour = 60 * _minute;
const int _day = 24 * _hour;

/// 单个 NCM 端点的静态描述：路径、方法、参数形状、cookie 需求与缓存策略。
///
/// 字段语义对齐原仓库 `src/lib/api/client.ts` 的 `ncm` 对象：
/// * [paramKeys] 是 query 参数（GET/POST 都会拼进 URL，与原始传输层一致）；
/// * [bodyKeys] 是 POST 表单字段；
/// * [requiresCookie] 只表示「没有登录态一定拿不到有效结果」，并不阻止匿名调用——
///   实际发送时只要 [ApiTransport] 的 cookie jar 里有登录态就会自动带上；
/// * [cacheTtlSeconds] 逐条抄自 `src/lib/api/cache-ttl.ts`，实际缓存由
///   [ApiCache.ttlFor] 按 [endpoint] + [method] 决定，这里保留一份便于上层查询与自检。
class NcmEndpoint {
  const NcmEndpoint({
    required this.id,
    required this.endpoint,
    this.base = defaultApiBase,
    this.method = 'GET',
    this.requiresCookie = false,
    this.allowErrorBody = false,
    this.cacheTtlSeconds = 0,
    this.paramKeys = const <String>[],
    this.bodyKeys = const <String>[],
  });

  /// 原 `ncm` 方法名（个别拆分了分支，见 [NcmEndpoints.likeByUid]）。
  final String id;

  /// 默认 API 根地址，与 `session.ts` 的 `DEFAULT_API_BASE` 一致。
  final String base;

  /// 端点路径，例如 `/song/url/v1`。
  final String endpoint;

  /// `GET` 或 `POST`（大写）。
  final String method;

  final bool requiresCookie;
  final bool allowErrorBody;

  /// 缓存秒数；0 表示不缓存（TTL 表里的显式 0 与表外端点都归一成 0）。
  final int cacheTtlSeconds;

  /// query 参数键名（按原调用顺序），仅作文档/自检用。
  final List<String> paramKeys;

  /// POST 表单字段键名，仅作文档/自检用。
  final List<String> bodyKeys;

  Duration get cacheTtl => Duration(seconds: cacheTtlSeconds);

  bool get isPost => method == 'POST';
}

/// 原 `client.ts` 里 `ncm` 对象的端点表（不含私信/通知，见下方省略项）。
///
/// 对照表（本表 id ← 原 `ncm` 方法 → 路径）：
/// * searchSongs / searchArtists / searchPlaylists ← 同名 → `/search`（type 1 / 100 / 1000）
/// * cloudsearch ← `cloudsearch` → `/cloudsearch`；searchHot ← `searchHot` → `/search/hot`
/// * userCloud ← `userCloud` → `/user/cloud`
/// * songUrl ← `songUrl` → `/song/url/v1`；songUrlOld ← `songUrlOld` → `/song/url`
/// * songUrlMatch ← `songUrlMatch` → `/song/url/match`
/// * lyric ← `lyric` → `/lyric`；lyricNew ← `lyricNew` → `/lyric/new`
/// * songDetail ← `songDetail` → `/song/detail`
/// * playlistDetail ← `playlistDetail` → `/playlist/detail`
/// * playlistTracks ← `playlistTracks` → `/playlist/track/all`
/// * playlistAddTrack / playlistRemoveTrack ← 同名 → `/playlist/tracks`
/// * playlistCreate / playlistRename / playlistUpdateDesc / playlistDelete /
///   playlistSubscribe ← 同名 → `/playlist/create`、`/playlist/name/update`、
///   `/playlist/desc/update`、`/playlist/delete`、`/playlist/subscribe`
/// * userPlaylist / userDetail / userLevel / userAccount / userRecord /
///   userSubcount / userFollows / userFolloweds / userFollow ← 同名
/// * recentPlayedSongs ← `recentPlayedSongs` → `/record/recent/song`
/// * like ← `like`（无 uid 分支）→ `/like`；likeByUid ← `like`（带 uid 分支）→ `/song/like`
/// * likelist / songLikeCheck ← 同名 → `/likelist`、`/song/like/check`
/// * personalized / recommendResource / banner / recommendSongs / personalFm /
///   personalizedNewSong / homepageBlockPage / historyRecommendSongs /
///   historyRecommendSongsDetail / simiSong / simiPlaylist / commentMusic / commentAdd ← 同名
/// * topAlbum / albumNewest / albumNew / artistDetail / artistSongs / artistAlbums /
///   artistSub / album ← 同名
/// * toplist / toplistDetail / topPlaylist / topSongs ← 同名（toplistDetail → `/top/list`）
/// * scrobble / vipInfo / vipInfoV2 ← 同名
/// * loginQrKey / loginQrCreate / loginQrCheck / loginCellphone / loginEmail /
///   logout / loginStatus / verifyPairedCookie ← 同名 → `/login/qr/key`、
///   `/login/qr/create`、`/login/qr/check`、`/login/cellphone`、`/login`、`/logout`、
///   `/login/status`（`loginStatus` 与 `verifyPairedCookie` 共用 `/login/status`）
///
/// 省略项（均为真实存在但不在本次客户端范围）：
/// * 私信/通知：`msgPrivate`、`msgRecentContact`、`msgPrivateHistory`、`sendText`、
///   `sendSong`、`sendAlbum`、`sendPlaylist`、`msgComments`、`msgForwards`、`msgNotices`
/// * 心动模式：`intelligenceList`（`/playmode/intelligence/list`）
/// * 备注：TTL 表里另有 `/toplist/detail` 一项，但原 `client.ts` 未使用，本表不收。
abstract final class NcmEndpoints {
  // ── 搜索 ───────────────────────────────────────────────────────
  static const NcmEndpoint searchSongs = NcmEndpoint(
    id: 'searchSongs',
    endpoint: '/search',
    cacheTtlSeconds: 10 * _minute,
    paramKeys: <String>['keywords', 'limit', 'offset', 'type'],
  );

  static const NcmEndpoint searchArtists = NcmEndpoint(
    id: 'searchArtists',
    endpoint: '/search',
    cacheTtlSeconds: 10 * _minute,
    paramKeys: <String>['keywords', 'limit', 'offset', 'type'],
  );

  static const NcmEndpoint searchPlaylists = NcmEndpoint(
    id: 'searchPlaylists',
    endpoint: '/search',
    cacheTtlSeconds: 10 * _minute,
    paramKeys: <String>['keywords', 'limit', 'offset', 'type'],
  );

  static const NcmEndpoint cloudsearch = NcmEndpoint(
    id: 'cloudsearch',
    endpoint: '/cloudsearch',
    cacheTtlSeconds: 10 * _minute,
    paramKeys: <String>['keywords', 'limit', 'offset'],
  );

  static const NcmEndpoint searchHot = NcmEndpoint(
    id: 'searchHot',
    endpoint: '/search/hot',
  );

  // ── 歌曲 / 歌词 ────────────────────────────────────────────────
  static const NcmEndpoint songUrl = NcmEndpoint(
    id: 'songUrl',
    endpoint: '/song/url/v1',
    paramKeys: <String>['id', 'level', 'unblock'],
  );

  static const NcmEndpoint songUrlOld = NcmEndpoint(
    id: 'songUrlOld',
    endpoint: '/song/url',
    paramKeys: <String>['id', 'br'],
  );

  static const NcmEndpoint songUrlMatch = NcmEndpoint(
    id: 'songUrlMatch',
    endpoint: '/song/url/match',
    paramKeys: <String>['id'],
  );

  static const NcmEndpoint lyric = NcmEndpoint(
    id: 'lyric',
    endpoint: '/lyric',
    cacheTtlSeconds: 7 * _day,
    paramKeys: <String>['id'],
  );

  static const NcmEndpoint lyricNew = NcmEndpoint(
    id: 'lyricNew',
    endpoint: '/lyric/new',
    cacheTtlSeconds: 7 * _day,
    paramKeys: <String>['id'],
  );

  static const NcmEndpoint songDetail = NcmEndpoint(
    id: 'songDetail',
    endpoint: '/song/detail',
    cacheTtlSeconds: _day,
    paramKeys: <String>['ids'],
  );

  // ── 歌单 ───────────────────────────────────────────────────────
  static const NcmEndpoint playlistDetail = NcmEndpoint(
    id: 'playlistDetail',
    endpoint: '/playlist/detail',
    cacheTtlSeconds: 30 * _minute,
    paramKeys: <String>['id'],
  );

  static const NcmEndpoint playlistTracks = NcmEndpoint(
    id: 'playlistTracks',
    endpoint: '/playlist/track/all',
    cacheTtlSeconds: 30 * _minute,
    paramKeys: <String>['id', 'limit', 'offset'],
  );

  static const NcmEndpoint playlistAddTrack = NcmEndpoint(
    id: 'playlistAddTrack',
    endpoint: '/playlist/tracks',
    requiresCookie: true,
    paramKeys: <String>['op', 'pid', 'tracks', 'timestamp'],
  );

  static const NcmEndpoint playlistRemoveTrack = NcmEndpoint(
    id: 'playlistRemoveTrack',
    endpoint: '/playlist/tracks',
    requiresCookie: true,
    paramKeys: <String>['op', 'pid', 'tracks', 'timestamp'],
  );

  static const NcmEndpoint playlistCreate = NcmEndpoint(
    id: 'playlistCreate',
    endpoint: '/playlist/create',
    requiresCookie: true,
    allowErrorBody: true,
    paramKeys: <String>['name', 'timestamp', 'privacy'],
  );

  static const NcmEndpoint playlistRename = NcmEndpoint(
    id: 'playlistRename',
    endpoint: '/playlist/name/update',
    requiresCookie: true,
    allowErrorBody: true,
    paramKeys: <String>['id', 'name', 'timestamp'],
  );

  static const NcmEndpoint playlistUpdateDesc = NcmEndpoint(
    id: 'playlistUpdateDesc',
    endpoint: '/playlist/desc/update',
    requiresCookie: true,
    allowErrorBody: true,
    paramKeys: <String>['id', 'desc', 'timestamp'],
  );

  static const NcmEndpoint playlistDelete = NcmEndpoint(
    id: 'playlistDelete',
    endpoint: '/playlist/delete',
    requiresCookie: true,
    allowErrorBody: true,
    paramKeys: <String>['id', 'timestamp'],
  );

  static const NcmEndpoint playlistSubscribe = NcmEndpoint(
    id: 'playlistSubscribe',
    endpoint: '/playlist/subscribe',
    requiresCookie: true,
    allowErrorBody: true,
    paramKeys: <String>['id', 't', 'timestamp'],
  );

  static const NcmEndpoint userPlaylist = NcmEndpoint(
    id: 'userPlaylist',
    endpoint: '/user/playlist',
    cacheTtlSeconds: 5 * _minute,
    paramKeys: <String>['uid', 'limit', 'offset'],
  );

  // ── 用户 / 账号 ────────────────────────────────────────────────
  static const NcmEndpoint userDetail = NcmEndpoint(
    id: 'userDetail',
    endpoint: '/user/detail',
    cacheTtlSeconds: 5 * _minute,
    paramKeys: <String>['uid', 'timestamp'],
  );

  static const NcmEndpoint userLevel = NcmEndpoint(
    id: 'userLevel',
    endpoint: '/user/level',
    requiresCookie: true,
    cacheTtlSeconds: 5 * _minute,
  );

  static const NcmEndpoint userAccount = NcmEndpoint(
    id: 'userAccount',
    endpoint: '/user/account',
    method: 'POST',
    requiresCookie: true,
    paramKeys: <String>['timestamp'],
  );

  static const NcmEndpoint userRecord = NcmEndpoint(
    id: 'userRecord',
    endpoint: '/user/record',
    cacheTtlSeconds: 5 * _minute,
    paramKeys: <String>['uid', 'type'],
  );

  static const NcmEndpoint userSubcount = NcmEndpoint(
    id: 'userSubcount',
    endpoint: '/user/subcount',
    requiresCookie: true,
    cacheTtlSeconds: 5 * _minute,
  );

  static const NcmEndpoint userFollows = NcmEndpoint(
    id: 'userFollows',
    endpoint: '/user/follows',
    paramKeys: <String>['uid', 'limit', 'offset'],
  );

  static const NcmEndpoint userFolloweds = NcmEndpoint(
    id: 'userFolloweds',
    endpoint: '/user/followeds',
    paramKeys: <String>['uid', 'limit', 'offset'],
  );

  static const NcmEndpoint userFollow = NcmEndpoint(
    id: 'userFollow',
    endpoint: '/follow',
    requiresCookie: true,
    allowErrorBody: true,
    paramKeys: <String>['id', 't', 'timestamp'],
  );

  static const NcmEndpoint recentPlayedSongs = NcmEndpoint(
    id: 'recentPlayedSongs',
    endpoint: '/record/recent/song',
    requiresCookie: true,
    paramKeys: <String>['limit', 'timestamp'],
  );

  static const NcmEndpoint like = NcmEndpoint(
    id: 'like',
    endpoint: '/like',
    requiresCookie: true,
    paramKeys: <String>['id', 'like', 'timestamp'],
  );

  /// 原 `ncm.like(id, like, uid)` 传了 `uid` 时的分支：改走 `/song/like`。
  static const NcmEndpoint likeByUid = NcmEndpoint(
    id: 'likeByUid',
    endpoint: '/song/like',
    requiresCookie: true,
    paramKeys: <String>['id', 'uid', 'like', 'timestamp'],
  );

  static const NcmEndpoint likelist = NcmEndpoint(
    id: 'likelist',
    endpoint: '/likelist',
    requiresCookie: true,
    paramKeys: <String>['uid'],
  );

  static const NcmEndpoint songLikeCheck = NcmEndpoint(
    id: 'songLikeCheck',
    endpoint: '/song/like/check',
    requiresCookie: true,
    paramKeys: <String>['ids', 'timestamp'],
  );

  static const NcmEndpoint userCloud = NcmEndpoint(
    id: 'userCloud',
    endpoint: '/user/cloud',
    requiresCookie: true,
    paramKeys: <String>['limit', 'offset', 'timestamp'],
  );

  // ── 登录 / 会话 ────────────────────────────────────────────────
  /// 二维码登录第一步：取 unikey。原实现 `noCookie` + `saveCookie: false`。
  static const NcmEndpoint loginQrKey = NcmEndpoint(
    id: 'loginQrKey',
    endpoint: '/login/qr/key',
    paramKeys: <String>['timestamp', 'noCookie'],
  );

  /// 二维码登录第二步：按 key 生成二维码图。原实现 `noCookie` + `saveCookie: false`。
  static const NcmEndpoint loginQrCreate = NcmEndpoint(
    id: 'loginQrCreate',
    endpoint: '/login/qr/create',
    paramKeys: <String>['key', 'qrimg', 'timestamp', 'noCookie'],
  );

  /// 轮询扫码状态（800 过期 / 801 待扫 / 802 待确认 / 803 成功）。
  /// 原实现 `noCookie` + `saveCookie: false` + `allowErrorBody: true`。
  static const NcmEndpoint loginQrCheck = NcmEndpoint(
    id: 'loginQrCheck',
    endpoint: '/login/qr/check',
    allowErrorBody: true,
    paramKeys: <String>['key', 'timestamp', 'noCookie'],
  );

  static const NcmEndpoint loginCellphone = NcmEndpoint(
    id: 'loginCellphone',
    endpoint: '/login/cellphone',
    method: 'POST',
    bodyKeys: <String>['phone', 'password'],
  );

  /// 邮箱登录走 `/login`（不是 `/login/email`）。
  static const NcmEndpoint loginEmail = NcmEndpoint(
    id: 'loginEmail',
    endpoint: '/login',
    method: 'POST',
    bodyKeys: <String>['email', 'password'],
  );

  /// 退出登录：timestamp 在 query，body 必须是 `{}`。
  static const NcmEndpoint logout = NcmEndpoint(
    id: 'logout',
    endpoint: '/logout',
    method: 'POST',
    requiresCookie: true,
    paramKeys: <String>['timestamp'],
  );

  /// 查询登录态：timestamp / ua 在 query，显式传入的 cookie 放 body。
  static const NcmEndpoint loginStatus = NcmEndpoint(
    id: 'loginStatus',
    endpoint: '/login/status',
    method: 'POST',
    requiresCookie: true,
    paramKeys: <String>['timestamp', 'ua'],
    bodyKeys: <String>['cookie'],
  );

  /// 校验配对会话 cookie：cookie 走 body，不用也不保存 CookieJar 里的 cookie。
  static const NcmEndpoint verifyPairedCookie = NcmEndpoint(
    id: 'verifyPairedCookie',
    endpoint: '/login/status',
    method: 'POST',
    paramKeys: <String>['timestamp', 'ua'],
    bodyKeys: <String>['cookie'],
  );

  // ── 首页 / 推荐 ────────────────────────────────────────────────
  static const NcmEndpoint personalized = NcmEndpoint(
    id: 'personalized',
    endpoint: '/personalized',
    cacheTtlSeconds: 30 * _minute,
    paramKeys: <String>['limit'],
  );

  static const NcmEndpoint recommendResource = NcmEndpoint(
    id: 'recommendResource',
    endpoint: '/recommend/resource',
    requiresCookie: true,
    cacheTtlSeconds: 15 * _minute,
  );

  static const NcmEndpoint banner = NcmEndpoint(
    id: 'banner',
    endpoint: '/banner',
    cacheTtlSeconds: 30 * _minute,
  );

  static const NcmEndpoint recommendSongs = NcmEndpoint(
    id: 'recommendSongs',
    endpoint: '/recommend/songs',
    requiresCookie: true,
    cacheTtlSeconds: 10 * _minute,
    paramKeys: <String>['limit'],
  );

  static const NcmEndpoint personalFm = NcmEndpoint(
    id: 'personalFm',
    endpoint: '/personal_fm',
    requiresCookie: true,
    paramKeys: <String>['timestamp'],
  );

  static const NcmEndpoint personalizedNewSong = NcmEndpoint(
    id: 'personalizedNewSong',
    endpoint: '/personalized/newsong',
    cacheTtlSeconds: 30 * _minute,
    paramKeys: <String>['limit'],
  );

  static const NcmEndpoint homepageBlockPage = NcmEndpoint(
    id: 'homepageBlockPage',
    endpoint: '/homepage/block/page',
    cacheTtlSeconds: 20 * _minute,
    paramKeys: <String>['refresh', 'cursor'],
  );

  static const NcmEndpoint historyRecommendSongs = NcmEndpoint(
    id: 'historyRecommendSongs',
    endpoint: '/history/recommend/songs',
    requiresCookie: true,
    cacheTtlSeconds: 15 * _minute,
  );

  static const NcmEndpoint historyRecommendSongsDetail = NcmEndpoint(
    id: 'historyRecommendSongsDetail',
    endpoint: '/history/recommend/songs/detail',
    requiresCookie: true,
    cacheTtlSeconds: 15 * _minute,
    paramKeys: <String>['date'],
  );

  static const NcmEndpoint simiSong = NcmEndpoint(
    id: 'simiSong',
    endpoint: '/simi/song',
    paramKeys: <String>['id'],
  );

  static const NcmEndpoint simiPlaylist = NcmEndpoint(
    id: 'simiPlaylist',
    endpoint: '/simi/playlist',
    paramKeys: <String>['id'],
  );

  static const NcmEndpoint commentMusic = NcmEndpoint(
    id: 'commentMusic',
    endpoint: '/comment/music',
    paramKeys: <String>['id', 'limit', 'offset', 'before'],
  );

  static const NcmEndpoint commentAdd = NcmEndpoint(
    id: 'commentAdd',
    endpoint: '/comment',
    method: 'POST',
    requiresCookie: true,
    paramKeys: <String>['timestamp'],
    bodyKeys: <String>['t', 'type', 'id', 'content'],
  );

  // ── 榜单 / 专辑 / 歌手 ─────────────────────────────────────────
  static const NcmEndpoint topAlbum = NcmEndpoint(
    id: 'topAlbum',
    endpoint: '/top/album',
    paramKeys: <String>['area', 'limit', 'offset', 'type', 'year', 'month'],
  );

  static const NcmEndpoint albumNewest = NcmEndpoint(
    id: 'albumNewest',
    endpoint: '/album/newest',
    cacheTtlSeconds: 2 * _hour,
  );

  static const NcmEndpoint albumNew = NcmEndpoint(
    id: 'albumNew',
    endpoint: '/album/new',
    paramKeys: <String>['area', 'limit', 'offset'],
  );

  static const NcmEndpoint artistDetail = NcmEndpoint(
    id: 'artistDetail',
    endpoint: '/artist/detail',
    cacheTtlSeconds: 12 * _hour,
    paramKeys: <String>['id'],
  );

  static const NcmEndpoint artistSongs = NcmEndpoint(
    id: 'artistSongs',
    endpoint: '/artist/songs',
    cacheTtlSeconds: 2 * _hour,
    paramKeys: <String>['id', 'limit', 'offset'],
  );

  static const NcmEndpoint artistAlbums = NcmEndpoint(
    id: 'artistAlbums',
    endpoint: '/artist/album',
    cacheTtlSeconds: 12 * _hour,
    paramKeys: <String>['id', 'limit', 'offset'],
  );

  static const NcmEndpoint artistSub = NcmEndpoint(
    id: 'artistSub',
    endpoint: '/artist/sub',
    requiresCookie: true,
    paramKeys: <String>['id', 't'],
  );

  static const NcmEndpoint album = NcmEndpoint(
    id: 'album',
    endpoint: '/album',
    cacheTtlSeconds: 6 * _hour,
    paramKeys: <String>['id'],
  );

  static const NcmEndpoint toplist = NcmEndpoint(
    id: 'toplist',
    endpoint: '/toplist',
    cacheTtlSeconds: 60 * _minute,
  );

  /// 原 `ncm.toplistDetail` → `/top/list`（注意不是 `/toplist/detail`）。
  static const NcmEndpoint toplistDetail = NcmEndpoint(
    id: 'toplistDetail',
    endpoint: '/top/list',
    cacheTtlSeconds: 30 * _minute,
    paramKeys: <String>['id', 'limit'],
  );

  static const NcmEndpoint topPlaylist = NcmEndpoint(
    id: 'topPlaylist',
    endpoint: '/top/playlist',
    cacheTtlSeconds: 30 * _minute,
    paramKeys: <String>['cat', 'limit', 'offset'],
  );

  static const NcmEndpoint topSongs = NcmEndpoint(
    id: 'topSongs',
    endpoint: '/top/song',
    paramKeys: <String>['type'],
  );

  // ── 其它 ───────────────────────────────────────────────────────
  /// `scrobble` 的 v1 端点：允许上报没有歌单或专辑来源的有效播放。
  static const NcmEndpoint scrobble = NcmEndpoint(
    id: 'scrobble',
    endpoint: '/scrobble/v1',
    method: 'POST',
    requiresCookie: true,
    paramKeys: <String>['timestamp'],
    bodyKeys: <String>['id', 'time', 'total', 'name', 'artist', 'level'],
  );

  static const NcmEndpoint vipInfo = NcmEndpoint(
    id: 'vipInfo',
    endpoint: '/vip/info',
    requiresCookie: true,
  );

  static const NcmEndpoint vipInfoV2 = NcmEndpoint(
    id: 'vipInfoV2',
    endpoint: '/vip/info/v2',
    requiresCookie: true,
  );

  /// 全表：键与 [NcmEndpoint.id] 相同。
  static const Map<String, NcmEndpoint> all = <String, NcmEndpoint>{
    'searchSongs': searchSongs,
    'searchArtists': searchArtists,
    'searchPlaylists': searchPlaylists,
    'cloudsearch': cloudsearch,
    'searchHot': searchHot,
    'songUrl': songUrl,
    'songUrlOld': songUrlOld,
    'songUrlMatch': songUrlMatch,
    'lyric': lyric,
    'lyricNew': lyricNew,
    'songDetail': songDetail,
    'playlistDetail': playlistDetail,
    'playlistTracks': playlistTracks,
    'playlistAddTrack': playlistAddTrack,
    'playlistRemoveTrack': playlistRemoveTrack,
    'playlistCreate': playlistCreate,
    'playlistRename': playlistRename,
    'playlistUpdateDesc': playlistUpdateDesc,
    'playlistDelete': playlistDelete,
    'playlistSubscribe': playlistSubscribe,
    'userPlaylist': userPlaylist,
    'userDetail': userDetail,
    'userLevel': userLevel,
    'userAccount': userAccount,
    'userRecord': userRecord,
    'userSubcount': userSubcount,
    'userFollows': userFollows,
    'userFolloweds': userFolloweds,
    'userFollow': userFollow,
    'recentPlayedSongs': recentPlayedSongs,
    'like': like,
    'likeByUid': likeByUid,
    'likelist': likelist,
    'songLikeCheck': songLikeCheck,
    'userCloud': userCloud,
    'loginQrKey': loginQrKey,
    'loginQrCreate': loginQrCreate,
    'loginQrCheck': loginQrCheck,
    'loginCellphone': loginCellphone,
    'loginEmail': loginEmail,
    'logout': logout,
    'loginStatus': loginStatus,
    'verifyPairedCookie': verifyPairedCookie,
    'personalized': personalized,
    'recommendResource': recommendResource,
    'banner': banner,
    'recommendSongs': recommendSongs,
    'personalFm': personalFm,
    'personalizedNewSong': personalizedNewSong,
    'homepageBlockPage': homepageBlockPage,
    'historyRecommendSongs': historyRecommendSongs,
    'historyRecommendSongsDetail': historyRecommendSongsDetail,
    'simiSong': simiSong,
    'simiPlaylist': simiPlaylist,
    'commentMusic': commentMusic,
    'commentAdd': commentAdd,
    'topAlbum': topAlbum,
    'albumNewest': albumNewest,
    'albumNew': albumNew,
    'artistDetail': artistDetail,
    'artistSongs': artistSongs,
    'artistAlbums': artistAlbums,
    'artistSub': artistSub,
    'album': album,
    'toplist': toplist,
    'toplistDetail': toplistDetail,
    'topPlaylist': topPlaylist,
    'topSongs': topSongs,
    'scrobble': scrobble,
    'vipInfo': vipInfo,
    'vipInfoV2': vipInfoV2,
  };

  /// 按原 `ncm` 方法名查端点；未知 id 返回 null。
  static NcmEndpoint? byId(String id) => all[id];
}
