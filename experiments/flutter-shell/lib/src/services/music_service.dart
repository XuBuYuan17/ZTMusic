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
}
