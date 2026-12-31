import '../api/api_transport.dart' show CoreRequest, CookieJar;
import '../api/ncm_client.dart';
import '../api/netease_mapper.dart';
import '../models/models.dart';

/// 业务服务层的统一结果：成功带 [value]，失败带 [error]，不抛异常。
///
/// 与 [NcmResult] 的区别：把映射后的领域对象（[ZtTrack] / [ZtPlaylist] /
/// [ZtAccountInfo] 等）直接装进来；[status] 保留传输层 HTTP 状态码便于诊断。
class ServiceResult<T> {
  const ServiceResult._({
    required this.ok,
    this.value,
    this.error,
    required this.status,
  });

  /// 成功；[status] 默认 200，便于与失败结果区分。
  const ServiceResult.ok(T value, {int status = 200})
      : this._(ok: true, value: value, status: status);

  /// 失败；[error] 是给 UI/日志看的中文或英文说明，[value] 恒为 null。
  const ServiceResult.fail(String message, {int status = 0})
      : this._(ok: false, error: message, status: status);

  final bool ok;
  final T? value;
  final String? error;
  final int status;

  @override
  String toString() =>
      ok ? 'ServiceResult.ok($value)' : 'ServiceResult.fail($error, status: $status)';
}

/// 网易云账号的轻量信息（`/user/account` 的 `profile`/`account` 归一）。
class ZtAccountInfo {
  const ZtAccountInfo({
    required this.uid,
    required this.nickname,
    this.avatarUrl,
  });

  final String uid;
  final String nickname;
  final String? avatarUrl;

  @override
  String toString() => 'ZtAccountInfo(uid: $uid, nickname: $nickname)';
}

/// 映射阶段的可预期失败（缺字段/格式不符），由 [_run] 转成 `ok=false`。
class _MappingError implements Exception {
  const _MappingError(this.message);

  final String message;

  @override
  String toString() => message;
}

Map<String, dynamic>? _mapOf(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map<Object?, Object?>) {
    final Map<String, dynamic> result = <String, dynamic>{};
    value.forEach((Object? key, Object? item) {
      if (key is String) result[key] = item;
    });
    return result;
  }
  return null;
}

String? _idString(Object? value) {
  if (value is String) {
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  if (value is num && value.isFinite) return value.toInt().toString();
  return null;
}

String? _firstNonEmpty(List<Object?> candidates) {
  for (final Object? candidate in candidates) {
    if (candidate is String) {
      final String trimmed = candidate.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
  }
  return null;
}

/// Dart 业务服务门面：聚合 [NcmClient] 请求与 [netease_mapper] 映射，
/// 给页面层提供「领域对象进、领域对象出」的入口。
///
/// 所有方法都不抛异常：传输失败、业务 `code != 200`、响应形状不符一律返回
/// `ServiceResult.fail(...)`。构造只注入依赖、不触碰 [ZtCore]：
/// `MusicService(client: ...)` 传现成的 [NcmClient]（单测常用），
/// `MusicService(coreRequest: ...)` 用假/真 [CoreRequest] 内部包一层默认传输层。
class MusicService {
  MusicService({NcmClient? client, CoreRequest? coreRequest})
      : assert(client == null || coreRequest == null, 'client 与 coreRequest 只能传一个'),
        _client = client ?? NcmClient(coreRequest: coreRequest);

  final NcmClient _client;

  /// 底层 NCM 客户端（后续接线需要调用本门面尚未封装的方法时用）。
  NcmClient get client => _client;

  /// 会话 cookie 容器，登录/退出时由账号状态层读写。
  CookieJar get cookies => _client.transport.cookies;

  Future<ServiceResult<T>> _run<T>(
    Future<NcmResult> Function() send,
    T Function(Map<String, dynamic> data) map,
  ) async {
    NcmResult result;
    try {
      result = await send();
    } catch (error) {
      return ServiceResult<T>.fail('请求失败: $error');
    }
    if (!result.ok) {
      final String error = result.error ??
          (result.status > 0 ? 'API error: ${result.status}' : '请求失败');
      return ServiceResult<T>.fail(error, status: result.status);
    }
    final Map<String, dynamic>? data = result.data;
    if (data == null) {
      return ServiceResult<T>.fail('响应数据为空', status: result.status);
    }
    try {
      return ServiceResult<T>.ok(map(data), status: result.status);
    } on _MappingError catch (error) {
      return ServiceResult<T>.fail(error.message, status: result.status);
    } catch (error) {
      return ServiceResult<T>.fail('响应格式异常: $error', status: result.status);
    }
  }

  /// 歌曲搜索（`/search` type=1）：`result.songs` → 曲目列表。
  Future<ServiceResult<List<ZtTrack>>> searchSongs(
    String keywords, {
    int limit = 30,
    int offset = 0,
  }) {
    return _run(
      () => _client.searchSongs(keywords, limit: limit, offset: offset),
      (Map<String, dynamic> data) {
        if (_mapOf(data['result']) == null) {
          throw const _MappingError('搜索响应缺少 result');
        }
        return mapNeteaseSearchSongs(data);
      },
    );
  }

  /// 歌曲播放地址（`/song/url/v1`）：取 `data[0].url`。
  ///
  /// 无版权/VIP 受限时网易云常返回 `data: []` 或 `url: null`，按失败处理
  /// （`error` 为「无可用播放地址」）；响应缺 `data` 时另给错误文案。
  Future<ServiceResult<String>> songUrl(String id, {String level = 'standard'}) {
    return _run(
      () => _client.songUrl(id, level: level),
      (Map<String, dynamic> data) {
        final Object? rawList = data['data'];
        if (rawList == null) {
          throw const _MappingError('歌曲链接响应缺少 data');
        }
        if (rawList is! List<Object?>) {
          throw const _MappingError('歌曲链接响应格式异常');
        }
        for (final Object? entry in rawList) {
          final Map<String, dynamic>? item = _mapOf(entry);
          final Object? url = item?['url'];
          if (url is String && url.trim().isNotEmpty) return url.trim();
        }
        throw const _MappingError('无可用播放地址');
      },
    );
  }

  /// 歌曲详情（`/song/detail`）：`songs` → 曲目列表。空 [ids] 直接返回空列表。
  Future<ServiceResult<List<ZtTrack>>> songDetail(List<String> ids) async {
    if (ids.isEmpty) {
      return ServiceResult<List<ZtTrack>>.ok(const <ZtTrack>[]);
    }
    return _run(
      () => _client.songDetail(ids),
      (Map<String, dynamic> data) {
        if (data['songs'] is! List<Object?>) {
          throw const _MappingError('歌曲详情响应缺少 songs');
        }
        return mapNeteaseSongDetail(data);
      },
    );
  }

  /// 歌词（`/lyric`）：取 `lrc.lyric` 的 LRC 原文；纯音乐可能是空串。
  Future<ServiceResult<String>> lyric(String id) {
    return _run(
      () => _client.lyric(id),
      (Map<String, dynamic> data) {
        final Map<String, dynamic>? lrc = _mapOf(data['lrc']);
        final Object? text = lrc?['lyric'];
        if (text is String) return text;
        throw const _MappingError('歌词响应缺少 lrc.lyric');
      },
    );
  }

  /// 歌词原文 + 翻译原文（`/lyric` 的 `lrc.lyric` / `tlyric.lyric`）。
  ///
  /// 与 [lyric] 的差别：保留 `tlyric` 供解析层配对译文；`/lyric` 响应里完全没有
  /// `lrc` 字段时（形状不符）再试一次 `/lyric/new`。`ok` 且 [ZtLyric.hasLyric] 为
  /// false 表示接口正常但这首歌没有歌词（纯音乐 / 未收录），不算失败。
  Future<ServiceResult<ZtLyric>> lyricWithTranslation(String id) async {
    final ServiceResult<ZtLyric> legacy = await _run(
      () => _client.lyric(id),
      _mapLyricPayload,
    );
    if (legacy.ok && (legacy.value?.hasLrcField ?? false)) return legacy;
    // status == 0 是传输层/原生核不可用，兄弟端点只会同样失败，别白等一次往返。
    if (!legacy.ok && legacy.status == 0) {
      return ServiceResult<ZtLyric>.fail(
        legacy.error ?? '歌词请求失败',
        status: 0,
      );
    }

    final ServiceResult<ZtLyric> fresh = await _run(
      () => _client.lyricNew(id),
      _mapLyricPayload,
    );
    if (fresh.ok && (fresh.value?.hasLrcField ?? false)) return fresh;
    // 任一接口给出了 `lrc` 字段（哪怕是空串）就采用，别把「无歌词」当成失败。
    if (legacy.ok) return legacy;
    if (fresh.ok) return fresh;
    return ServiceResult<ZtLyric>.fail(
      legacy.error ?? fresh.error ?? '歌词响应缺少 lrc',
      status: legacy.status > 0 ? legacy.status : fresh.status,
    );
  }

  /// 喜欢歌曲 id 列表（`/likelist`）：`ids` → 字符串 id 列表（数字 id 转字符串）。
  Future<ServiceResult<List<String>>> likelist(String uid) {
    return _run(
      () => _client.likelist(uid),
      (Map<String, dynamic> data) {
        Object? rawIds = data['ids'];
        if (rawIds == null) {
          rawIds = _mapOf(data['data'])?['ids'];
        }
        if (rawIds is! List<Object?>) {
          throw const _MappingError('喜欢列表响应缺少 ids');
        }
        final List<String> ids = <String>[];
        for (final Object? item in rawIds) {
          final String? id = _idString(item);
          if (id != null) ids.add(id);
        }
        return ids;
      },
    );
  }

  /// 歌单详情（`/playlist/detail`）：`playlist` → [ZtPlaylist]（含 `tracks` 映射）。
  Future<ServiceResult<ZtPlaylist>> playlistDetail(String id) {
    return _run(
      () => _client.playlistDetail(id),
      (Map<String, dynamic> data) {
        final ZtPlaylist? playlist = mapNeteasePlaylistDetail(data);
        if (playlist == null) {
          throw const _MappingError('歌单不存在或响应缺少 playlist');
        }
        return playlist;
      },
    );
  }

  /// 每日推荐歌曲（`/recommend/songs`，需登录）：`data.dailySongs` → 曲目列表。
  Future<ServiceResult<List<ZtTrack>>> recommendSongs() {
    return _run(
      () => _client.recommendSongs(),
      (Map<String, dynamic> data) {
        final Map<String, dynamic>? body = _mapOf(data['data']);
        if (body == null || body['dailySongs'] is! List<Object?>) {
          throw const _MappingError('推荐歌曲响应缺少 data.dailySongs');
        }
        return mapNeteaseRecommendSongs(data);
      },
    );
  }

  /// 推荐歌单（`/personalized`）：`result` 数组 → 歌单列表。
  Future<ServiceResult<List<ZtPlaylist>>> personalized() {
    return _run(
      () => _client.personalized(),
      (Map<String, dynamic> data) {
        if (data['result'] is! List<Object?>) {
          throw const _MappingError('推荐歌单响应缺少 result');
        }
        return mapNeteasePersonalized(data);
      },
    );
  }

  /// 当前账号信息（`/user/account`，需登录）：取 `profile`/`account`（兼容
  /// 包在 `data` 下的形状）；拿不到 uid 视为未登录，返回 `ok=false`。
  Future<ServiceResult<ZtAccountInfo>> userAccount() {
    return _run(
      () => _client.userAccount(),
      (Map<String, dynamic> data) {
        final Map<String, dynamic>? payload = _mapOf(data['data']);
        final Map<String, dynamic>? profile =
            _mapOf(data['profile']) ?? _mapOf(payload?['profile']);
        final Map<String, dynamic>? account =
            _mapOf(data['account']) ?? _mapOf(payload?['account']);
        final String? uid = _idString(profile?['userId']) ??
            _idString(account?['id']) ??
            _idString(profile?['id']) ??
            _idString(account?['userId']);
        if (uid == null) {
          throw const _MappingError('未登录或账号信息缺失');
        }
        final String nickname = _firstNonEmpty(<Object?>[
              profile?['nickname'],
              account?['nickname'],
              account?['userName'],
            ]) ??
            '用户';
        final String? avatarUrl = _firstNonEmpty(<Object?>[
          profile?['avatarUrl'],
          account?['avatarUrl'],
        ]);
        return ZtAccountInfo(uid: uid, nickname: nickname, avatarUrl: avatarUrl);
      },
    );
  }

  /// 最近播放歌曲（`/record/recent/song`，需登录）：`data.list` 里每条取
  /// `data`（或 `song`）歌曲对象映射为曲目列表。
  Future<ServiceResult<List<ZtTrack>>> recentPlayedSongs({int limit = 100}) {
    return _run(
      () => _client.recentPlayedSongs(limit: limit),
      (Map<String, dynamic> data) {
        final Map<String, dynamic>? body = _mapOf(data['data']);
        final Object? rawList = body?['list'];
        if (rawList is! List<Object?>) {
          throw const _MappingError('最近播放响应缺少 data.list');
        }
        final List<ZtTrack> tracks = <ZtTrack>[];
        for (final Object? entry in rawList) {
          final Map<String, dynamic>? item = _mapOf(entry);
          if (item == null) continue;
          final Object? song = item['data'] ?? item['song'] ?? item;
          final ZtTrack? track = mapNeteaseTrack(song);
          if (track != null) tracks.add(track);
        }
        return tracks;
      },
    );
  }

  /// 网易云云盘（`/user/cloud`，需登录）：`data` 数组条目映射为曲目列表。
  ///
  /// 兼容两种条目形状：带 `simpleSong` 完整歌曲对象的，和只有 `songId` /
  /// `songName` / `artist` / `album` / `duration` 平铺字段的（对照原仓库
  /// `src/lib/services/cloud-disk.ts` 的 `cloudTracks`）。
  Future<ServiceResult<List<ZtTrack>>> userCloud({int limit = 200, int offset = 0}) {
    return _run(
      () => _client.userCloud(limit: limit, offset: offset),
      (Map<String, dynamic> data) {
        final Object? rawList = data['data'];
        if (rawList is! List<Object?>) {
          throw const _MappingError('云盘响应缺少 data');
        }
        final List<ZtTrack> tracks = <ZtTrack>[];
        for (final Object? entry in rawList) {
          final Map<String, dynamic>? item = _mapOf(entry);
          if (item == null) continue;
          final Map<String, dynamic>? simple = _mapOf(item['simpleSong']);
          final String? id =
              _idString(simple?['id']) ?? _idString(item['songId']) ?? _idString(item['id']);
          if (id == null) continue;
          final String title = _firstNonEmpty(<Object?>[
                simple?['name'],
                item['songName'],
                item['name'],
              ]) ??
              '';
          if (title.isEmpty) continue;
          final Object? rawArtists = simple?['ar'] ?? simple?['artists'];
          final Object? rawArtist = item['artist'];
          final Object? rawAlbum = simple?['al'] ?? simple?['album'] ?? item['album'];
          final Object? rawDuration = simple?['dt'] ?? item['duration'];
          final Map<String, dynamic> song = <String, dynamic>{
            'id': id,
            'name': title,
            if (rawDuration is num) 'dt': rawDuration,
          };
          if (rawArtists is List<Object?>) {
            song['ar'] = rawArtists;
          } else if (rawArtist is String && rawArtist.trim().isNotEmpty) {
            song['ar'] = <Object?>[
              <String, dynamic>{'name': rawArtist},
            ];
          }
          if (rawAlbum is Map<Object?, Object?>) {
            song['al'] = rawAlbum;
          } else if (rawAlbum is String && rawAlbum.trim().isNotEmpty) {
            song['al'] = <String, dynamic>{'name': rawAlbum};
          }
          final ZtTrack? track = mapNeteaseTrack(song);
          if (track != null) tracks.add(track);
        }
        return tracks;
      },
    );
  }

  /// 专辑详情（`/album`）：响应顶层 `album` + `songs` → [ZtAlbum]。
  ///
  /// 网易云 `/album` 响应自带完整 `songs` 数组（含 `dt`/`ar`/`al`），
  /// 因此不再二次调用 `/song/detail`；`songs` 缺失时曲目列表为空。
  Future<ServiceResult<ZtAlbum>> albumDetail(String id) {
    return _run(
      () => _client.album(id),
      (Map<String, dynamic> data) {
        if (_mapOf(data['album']) == null) {
          throw const _MappingError('专辑响应缺少 album');
        }
        final ZtAlbum? album = mapNeteaseAlbum(data);
        if (album == null) {
          throw const _MappingError('专辑不存在或响应缺少专辑信息');
        }
        return album;
      },
    );
  }

  /// 歌手详情（`/artist/detail`），并合并 `/artist/songs` 热门歌曲（前 20 首）
  /// 与 `/artist/album` 专辑列表（前 50 张）。
  ///
  /// 两个附属请求失败时忽略（保留主信息，歌曲/专辑为空），不拖垮详情。
  Future<ServiceResult<ZtArtistDetail>> artistDetail(String id) async {
    final ServiceResult<ZtArtistDetail> base = await _run(
      () => _client.artistDetail(id),
      (Map<String, dynamic> data) {
        final ZtArtistDetail? artist = mapNeteaseArtist(data);
        if (artist == null) {
          throw const _MappingError('歌手不存在或响应缺少 artist');
        }
        return artist;
      },
    );
    final ZtArtistDetail? baseValue = base.ok ? base.value : null;
    if (baseValue == null) {
      return ServiceResult<ZtArtistDetail>.fail(
        base.error ?? '歌手详情加载失败',
        status: base.status,
      );
    }

    List<ZtTrack> hotSongs = baseValue.hotSongs;
    final ServiceResult<List<ZtTrack>> songsResult = await _run(
      () => _client.artistSongs(id, limit: 20),
      (Map<String, dynamic> data) {
        if (data['songs'] is! List<Object?>) {
          throw const _MappingError('歌手歌曲响应缺少 songs');
        }
        return mapNeteaseArtistSongs(data);
      },
    );
    if (songsResult.ok && songsResult.value != null) {
      hotSongs = songsResult.value!;
    }

    List<ZtAlbum> albums = baseValue.albums;
    final ServiceResult<List<ZtAlbum>> albumsResult = await _run(
      () => _client.artistAlbums(id, limit: 50),
      (Map<String, dynamic> data) {
        final Object? raw = data['hotAlbums'] ?? data['albums'];
        if (raw is! List<Object?>) {
          throw const _MappingError('歌手专辑响应缺少 hotAlbums');
        }
        return mapNeteaseArtistAlbums(data);
      },
    );
    if (albumsResult.ok && albumsResult.value != null) {
      albums = albumsResult.value!;
    }

    return ServiceResult<ZtArtistDetail>.ok(
      baseValue.copyWith(hotSongs: hotSongs, albums: albums),
      status: base.status,
    );
  }

  /// 喜欢 / 取消喜欢歌曲（[NcmClient.like]）：成功返回 `ok=true`。
  ///
  /// 网易云的成败写在响应体 `code` 里，已由 [NcmClient] 收拢进 [NcmResult.ok]
  /// （`code != 200` 即 `ok=false` 并带中文/英文错误说明），因此这里不再校验
  /// 响应体形状——`/like` 成功时可能只回 `{"code":200}`，走 [_run] 会被误判成
  /// 「响应数据为空」。[uid] 非空时底层改走 `/song/like`，为空走 `/like`。
  Future<ServiceResult<bool>> like(
    String id, {
    required bool like,
    String? uid,
  }) async {
    try {
      final NcmResult result = await _client.like(id, like: like, uid: uid);
      if (!result.ok) {
        final String error = result.error ??
            (result.status > 0 ? 'API error: ${result.status}' : '请求失败');
        return ServiceResult<bool>.fail(error, status: result.status);
      }
      return ServiceResult<bool>.ok(true, status: result.status);
    } catch (error) {
      return ServiceResult<bool>.fail('请求失败: $error');
    }
  }

  /// 历史日推日期列表（`/history/recommend/songs`，需登录）→ `yyyy-MM-dd` 字符串列表。
  ///
  /// 解析对照原仓库 `src/lib/services/dailyHistory.ts` 的 `toDateItems`：日期数组在
  /// `data.dates`（兼容顶层 `dates`、`data` 直接是数组共三种形状），条目可能是
  /// `'2026-11-19'` 这样的字符串，也可能是 `{ date: '2026-11-19', weekday: '周四' }`
  /// 这样的对象；按接口顺序（最新在前）去重。只有匹配 `yyyy-MM-dd` 的条目保留，
  /// 一条都不剩时返回空列表（页面据此回退演示数据）。
  Future<ServiceResult<List<String>>> historyRecommendDates() {
    return _run(
      () => _client.historyRecommendSongs(),
      (Map<String, dynamic> data) {
        final Map<String, dynamic>? body = _mapOf(data['data']);
        final Object? rawDates = body?['dates'] ?? data['dates'] ?? data['data'];
        if (rawDates is! List<Object?>) {
          throw const _MappingError('历史日推响应缺少 dates');
        }
        final RegExp datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
        final List<String> dates = <String>[];
        for (final Object? entry in rawDates) {
          final Object? value = entry is String ? entry : _mapOf(entry)?['date'];
          if (value is! String) continue;
          final String date = value.trim();
          if (!datePattern.hasMatch(date) || dates.contains(date)) continue;
          dates.add(date);
        }
        return dates;
      },
    );
  }

  /// 某日历史日推歌曲（`/history/recommend/songs/detail?date=yyyy-MM-dd`）→ 曲目列表。
  ///
  /// 解析对照原仓库 `dailyHistory.ts` 的 `loadDailyHistoryDetailData`：歌曲数组在
  /// `data.songs`（兼容顶层 `songs` 与 `data.dailySongs`）。空 [date] 不发请求，
  /// 直接返回空列表（与原实现一致）。
  Future<ServiceResult<List<ZtTrack>>> historyRecommendSongsDetail({
    String? date,
  }) async {
    final String target = (date ?? '').trim();
    if (target.isEmpty) {
      return ServiceResult<List<ZtTrack>>.ok(const <ZtTrack>[]);
    }
    return _run(
      () => _client.historyRecommendSongsDetail(date: target),
      (Map<String, dynamic> data) {
        final Map<String, dynamic>? body = _mapOf(data['data']);
        final Object? rawSongs =
            body?['songs'] ?? data['songs'] ?? body?['dailySongs'];
        if (rawSongs is! List<Object?>) {
          throw const _MappingError('历史日推歌曲响应缺少 songs');
        }
        final List<ZtTrack> tracks = <ZtTrack>[];
        for (final Object? entry in rawSongs) {
          final ZtTrack? track = mapNeteaseTrack(entry);
          if (track != null) tracks.add(track);
        }
        return tracks;
      },
    );
  }

  /// 搜索热榜（`/search/hot`）→ 热搜词列表（最多 [_hotSearchLimit] 条）。
  ///
  /// 解析对照原仓库 `src/lib/music/providers/netease.ts` 的 `getHotSearch`：
  /// 条目数组在 `result.hots`（`/search/hot`，字段 `first` 歌名 / `second` 歌手），
  /// 兼容 `data`（`/search/hot/detail`，字段 `searchWord` / `score`）；
  /// 名称取 `searchWord` 优先、其次 `first`，副题取 `second`、其次 `score`。
  /// 两种形状都拿不到、或一条有效词条都没有时按响应形状不符返回失败，
  /// 由调用方（热榜控制器）决定回退。
  Future<ServiceResult<List<ZtHotSearch>>> searchHot() {
    return _run(
      () => _client.searchHot(),
      (Map<String, dynamic> data) {
        final Object? rawList =
            _mapOf(data['result'])?['hots'] ?? data['data'];
        if (rawList is! List<Object?>) {
          throw const _MappingError('热榜响应缺少 result.hots 或 data');
        }
        final List<ZtHotSearch> items = <ZtHotSearch>[];
        for (final Object? entry in rawList) {
          final Map<String, dynamic>? item = _mapOf(entry);
          if (item == null) continue;
          final String? title = _firstNonEmpty(
              <Object?>[item['searchWord'], item['first']]);
          if (title == null) continue;
          final Object? rawSubtitle = item['second'] ?? item['score'];
          String subtitle = '';
          if (rawSubtitle is String) {
            subtitle = rawSubtitle.trim();
          } else if (rawSubtitle is num && rawSubtitle.isFinite) {
            subtitle = rawSubtitle.toInt().toString();
          }
          items.add(ZtHotSearch(title: title, subtitle: subtitle));
          if (items.length >= _hotSearchLimit) break;
        }
        if (items.isEmpty) {
          throw const _MappingError('热榜响应缺少有效词条');
        }
        return items;
      },
    );
  }

  /// 我的歌单（`/user/playlist`，需登录）→ 可以写入的**歌单摘要**列表。
  ///
  /// 响应形状：`{"code":200,"playlist":[{id,name,coverImgUrl,trackCount,
  /// creator:{userId,nickname},specialType,subscribed,...}]}`。字段映射复用
  /// [mapNeteasePlaylist]（封面色 / 首字标签与推荐歌单一致），但 [ZtPlaylist.tracks]
  /// 恒为空——本接口只给曲目数量，不给你歌单内容；`subtitle` 放创建者昵称，
  /// 因为面板自己会拼「N 首」，再塞一份数量会变成「23 首 · 23 首 · 小明」。
  ///
  /// 过滤条件对照原仓库 `src/lib/components/SongPlaylistPanel.svelte` 的
  /// `isEditablePlaylist`：只保留自己创建（`creator.userId == uid`，接口偶发不带
  /// 该字段时按可写处理、交给服务端校验）且 `specialType != 5` 的歌单——
  /// 「我喜欢的音乐」是虚拟歌单，加歌要走 `/like`，列在这里点了也不会生效。
  /// 顺序保持接口返回顺序，缺 `playlist` 数组按响应形状不符失败。
  Future<ServiceResult<List<ZtPlaylist>>> myPlaylists(String uid) async {
    final String owner = uid.trim();
    if (owner.isEmpty) {
      return const ServiceResult<List<ZtPlaylist>>.fail('缺少用户 uid');
    }
    return _run(
      () => _client.userPlaylist(owner, limit: 100),
      (Map<String, dynamic> data) {
        final Object? rawList = data['playlist'];
        if (rawList is! List<Object?>) {
          throw const _MappingError('我的歌单响应缺少 playlist');
        }
        final List<ZtPlaylist> playlists = <ZtPlaylist>[];
        for (final Object? entry in rawList) {
          final ZtPlaylist? playlist = _myPlaylistSummary(entry, uid: owner);
          if (playlist != null) playlists.add(playlist);
        }
        return playlists;
      },
    );
  }

  /// 新建歌单（`/playlist/create`）→ 新歌单 id（字符串）。
  ///
  /// 响应形状：`{"code":200,"id":<数字 id>,"playlist":{"id":…,…}}`；顶层 `id`
  /// 优先，缺失时回退 `playlist.id`（部分代理只回后者）。两处都拿不到 id 视为
  /// 失败——没有 id 后续 `/playlist/tracks` 无从拼参数。空 [name] 不发请求。
  Future<ServiceResult<String>> createPlaylist(
    String name, {
    bool privacy = false,
  }) async {
    final String title = name.trim();
    if (title.isEmpty) {
      return const ServiceResult<String>.fail('歌单名称不能为空');
    }
    return _run(
      () => _client.playlistCreate(title, privacy: privacy),
      (Map<String, dynamic> data) {
        final String? id = _idString(data['id']) ??
            _idString(_mapOf(data['playlist'])?['id']);
        if (id == null) {
          throw const _MappingError('新建歌单响应缺少 id');
        }
        return id;
      },
    );
  }

  /// 往歌单里加歌（`/playlist/tracks` `op=add`）：成功返回 `ok=true`。
  ///
  /// 与 [like] 同形，不走 [_run]：成败写在响应体 `code` 里（已由 [NcmClient]
  /// 收拢进 [NcmResult.ok]），成功时响应往往只有 `{"code":200}`，套 [_run] 会被
  /// 误判成「响应数据为空」。空 [trackIds] / 空 [playlistId] 直接失败，不发请求。
  Future<ServiceResult<bool>> addTracksToPlaylist(
    String playlistId,
    List<String> trackIds,
  ) async {
    final String pid = playlistId.trim();
    if (pid.isEmpty) {
      return const ServiceResult<bool>.fail('缺少歌单 id');
    }
    final List<String> ids =
        trackIds.where((String id) => id.trim().isNotEmpty).toList();
    if (ids.isEmpty) {
      return const ServiceResult<bool>.fail('缺少歌曲 id');
    }
    try {
      final NcmResult result = await _client.playlistAddTrack(pid, ids);
      if (!result.ok) {
        final String error = result.error ??
            (result.status > 0 ? 'API error: ${result.status}' : '请求失败');
        return ServiceResult<bool>.fail(error, status: result.status);
      }
      return ServiceResult<bool>.ok(true, status: result.status);
    } catch (error) {
      return ServiceResult<bool>.fail('请求失败: $error');
    }
  }

  /// 只关心成败的写接口共用的收拢（[renamePlaylist] / [updatePlaylistDesc] /
  /// [deletePlaylist] / [removeTracksFromPlaylist]）：语义与 [like]、
  /// [addTracksToPlaylist] 一致——成败已写在响应体 `code` 里并由 [NcmClient]
  /// 归并进 [NcmResult.ok]，所以不走 [_run]（成功时往往只有 `{"code":200}`，
  /// 套 [_run] 会被误判成「响应数据为空」）。异常不外抛。
  Future<ServiceResult<bool>> _write(
    Future<NcmResult> Function() send,
  ) async {
    try {
      final NcmResult result = await send();
      if (!result.ok) {
        final String error = result.error ??
            (result.status > 0 ? 'API error: ${result.status}' : '请求失败');
        return ServiceResult<bool>.fail(error, status: result.status);
      }
      return ServiceResult<bool>.ok(true, status: result.status);
    } catch (error) {
      return ServiceResult<bool>.fail('请求失败: $error');
    }
  }

  /// 重命名歌单（[NcmClient.playlistRename]，`/playlist/name/update`）。
  ///
  /// 空 [playlistId] 或空 [name] 都不发请求，直接失败——网易云会把空名改成
  /// 「未命名歌单」，不如自己拦住。[name] 会先 trim。
  Future<ServiceResult<bool>> renamePlaylist(String playlistId, String name) async {
    final String pid = playlistId.trim();
    if (pid.isEmpty) {
      return const ServiceResult<bool>.fail('缺少歌单 id');
    }
    final String title = name.trim();
    if (title.isEmpty) {
      return const ServiceResult<bool>.fail('歌单名称不能为空');
    }
    return _write(() => _client.playlistRename(pid, title));
  }

  /// 修改歌单简介（[NcmClient.playlistUpdateDesc]，`/playlist/desc/update`）。
  ///
  /// 与 [renamePlaylist] 的差别：简介**允许空串**——清空简介是合法操作，只有
  /// 空 [playlistId] 才拦下来不发请求。
  Future<ServiceResult<bool>> updatePlaylistDesc(
    String playlistId,
    String desc,
  ) async {
    final String pid = playlistId.trim();
    if (pid.isEmpty) {
      return const ServiceResult<bool>.fail('缺少歌单 id');
    }
    return _write(() => _client.playlistUpdateDesc(pid, desc));
  }

  /// 删除歌单（[NcmClient.playlistDelete]）。空 [playlistId] 不发请求。
  ///
  /// 这个接口不可逆，调用方（页面）必须自己先弹确认；本方法只管发一次请求。
  Future<ServiceResult<bool>> deletePlaylist(String playlistId) async {
    final String pid = playlistId.trim();
    if (pid.isEmpty) {
      return const ServiceResult<bool>.fail('缺少歌单 id');
    }
    return _write(() => _client.playlistDelete(pid));
  }

  /// 从歌单移除歌曲（[NcmClient.playlistRemoveTrack]，`/playlist/tracks` `op=del`）。
  ///
  /// 与 [addTracksToPlaylist] 同形：空 [playlistId] / 空（或全空白）[trackIds]
  /// 都不发请求——`tracks=` 传空串时服务端语义不确定，宁可自己拦。传入的 id
  /// 会去掉空白项后原样逗号拼接（拼接由 [NcmClient] 负责）。
  Future<ServiceResult<bool>> removeTracksFromPlaylist(
    String playlistId,
    List<String> trackIds,
  ) async {
    final String pid = playlistId.trim();
    if (pid.isEmpty) {
      return const ServiceResult<bool>.fail('缺少歌单 id');
    }
    final List<String> ids =
        trackIds.where((String id) => id.trim().isNotEmpty).toList();
    if (ids.isEmpty) {
      return const ServiceResult<bool>.fail('缺少歌曲 id');
    }
    return _write(() => _client.playlistRemoveTrack(pid, ids));
  }
}

/// `/user/playlist` 的单条 → 面板用的歌单摘要；不可写或关键字段缺失返回 null。
///
/// 交给 [mapNeteasePlaylist] 做 id / 名称 / 曲目数 / 封面色的解析（缺 id 或名称
/// 它会返回 null），这里只补它没暴露的 `creator.userId` / `specialType` 判定。
ZtPlaylist? _myPlaylistSummary(Object? entry, {required String uid}) {
  final Map<String, dynamic>? json = _mapOf(entry);
  if (json == null) return null;
  final Map<String, dynamic>? creator = _mapOf(json['creator']);
  final String? ownerId =
      _idString(creator?['userId']) ?? _idString(json['creatorUserId']);
  if (ownerId != null && ownerId != uid) return null;
  final Object? special = json['specialType'];
  if (special is num && special.isFinite && special.toInt() == 5) return null;

  final ZtPlaylist? base =
      mapNeteasePlaylist(entry, tracks: const <ZtTrack>[]);
  if (base == null) return null;
  final String creatorName =
      _firstNonEmpty(<Object?>[creator?['nickname'], json['creatorName']]) ?? '';
  return ZtPlaylist(
    id: base.id,
    name: base.name,
    subtitle: creatorName.isEmpty ? '我的歌单' : creatorName,
    trackCount: base.trackCount,
    coverColors: base.coverColors,
    coverLabel: base.coverLabel,
    tracks: const <ZtTrack>[],
  );
}

/// `/search/hot` 返回的热榜条目上限（原版展示 1~10）。
const int _hotSearchLimit = 10;

/// 搜索热榜条目：[title] 是热搜词/歌名，[subtitle] 是歌手或热度值（可能为空串）。
class ZtHotSearch {
  const ZtHotSearch({required this.title, this.subtitle = ''});

  final String title;
  final String subtitle;

  @override
  String toString() => 'ZtHotSearch(title: $title, subtitle: $subtitle)';
}

/// 歌词端点的原始载荷：主歌词与译文的 LRC 原文，未提供时为 null。
///
/// 解析交给 `player/lrc_parser.dart`，本类只负责把接口字段取出来，所以这里
/// 不做任何时间轴处理，也不区分「纯音乐」和「接口没数据」——见 [hasLrcField]
/// 与 [hasLyric] 两个粒度。
class ZtLyric {
  const ZtLyric({this.lrc, this.tlyric});

  /// `lrc.lyric` 原文（可能为空串）。
  final String? lrc;

  /// `tlyric.lyric` 原文（多数歌曲没有）。
  final String? tlyric;

  /// 响应里是否带了 `lrc` 字段：空串也算带（表示「这首歌没有歌词」）。
  bool get hasLrcField => lrc != null;

  /// 是否有非空主歌词文本。
  bool get hasLyric => lrc != null && lrc!.trim().isNotEmpty;

  @override
  String toString() =>
      'ZtLyric(lrc: ${lrc?.length ?? 0} chars, tlyric: ${tlyric?.length ?? 0} chars)';
}

/// `/lyric`、`/lyric/new` 的响应 → [ZtLyric]。
///
/// 兼容 `{"lrc":{"lyric":"…"},"tlyric":{"lyric":"…"}}` 的标准形状，以及少数代理
/// 把歌词平铺在顶层 `lyric` / `tlyric` 的形状。两个字段都不是字符串时视为响应
/// 形状不符（抛 [_MappingError]，由调用方决定是否换端点重试）。
ZtLyric _mapLyricPayload(Map<String, dynamic> data) {
  final Object? rawLrc = _mapOf(data['lrc'])?['lyric'] ?? data['lyric'];
  final Object? rawTlyric = _mapOf(data['tlyric'])?['lyric'] ?? data['tlyric'];
  final String? lrc = rawLrc is String ? rawLrc : null;
  final String? tlyric = rawTlyric is String ? rawTlyric : null;
  if (lrc == null && tlyric == null) {
    throw const _MappingError('歌词响应缺少 lrc');
  }
  return ZtLyric(lrc: lrc, tlyric: tlyric);
}
