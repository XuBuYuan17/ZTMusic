/// Android 播放链路的直链获取抽象层：把 `MusicService.songUrl` 包装成可注入的
/// [TrackUrlFetcher]，并提供带竞态检查的单曲直链映射函数，脱离 Android 也能单测。
library;

import '../models/models.dart';
import '../services/music_service.dart';

/// 取一首曲目的播放直链；失败/无版权/未登录返回 null，不抛异常。
typedef TrackUrlFetcher = Future<String?> Function(ZtTrack track);

/// 基于 [MusicService] 的直链接口：调用 `songUrl(id, level: 'standard')`，
/// `ok` 且值非空时返回去空白后的 URL；`ok=false`、空串、异常一律返回 null。
class MusicServiceUrlFetcher {
  MusicServiceUrlFetcher(this._service, {this.level = 'standard'});

  final MusicService _service;
  final String level;

  Future<String?> fetch(ZtTrack track) async {
    try {
      final ServiceResult<String> result =
          await _service.songUrl(track.id, level: level);
      if (!result.ok) return null;
      final String? value = result.value;
      if (value == null) return null;
      final String trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    } catch (_) {
      return null;
    }
  }
}

/// 取 [track] 的直链并包成 `{trackId: url}`，供 `prepareQueue(urls: ...)` 按 id 查用。
///
/// - [fetcher] 为 null、返回 null/空白或抛异常 → 返回空映射（调用方仍应下发队列，
///   由原生 `StreamResolver` 按 id 解析）；
/// - 等待期间 [isStale] 变为 true（已切歌/队列已更新）→ 返回 null，调用方丢弃本次下发。
Future<Map<String, String>?> fetchCurrentTrackUrlMap(
  ZtTrack track, {
  required TrackUrlFetcher? fetcher,
  required bool Function() isStale,
}) async {
  if (isStale()) return null;
  String? url;
  if (fetcher != null) {
    try {
      url = await fetcher(track);
    } catch (_) {
      url = null;
    }
  }
  if (isStale()) return null;
  final String trimmed = url?.trim() ?? '';
  if (trimmed.isEmpty) return const <String, String>{};
  return <String, String>{track.id: trimmed};
}

/// 异步准备请求的序号门闩：每次 [begin] 让此前所有序号失效，
/// 旧的取直链结果回来后用 [isCurrent] 判断是否还能下发。
class PrepareSequence {
  int _current = 0;

  int begin() => ++_current;

  bool isCurrent(int sequence) => sequence == _current;
}
