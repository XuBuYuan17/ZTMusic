import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 哲听 Android 原生能力的 Dart 门面（插件 `packages/zt_player`）。
///
/// 只有 Android 有原生实现；Windows 等平台上通道没有 handler，所有方法都返回降级值
/// （null / 空流），不抛异常，调用方按「原生能力不可用」处理即可。
/// 通道协议：入参 Map，返回 JSON 字符串，成功带 `ok: true`，详见 `ZtPlayerPlugin.kt`。
class ZtPlayer {
  static const MethodChannel _channel = MethodChannel('com.zheting.zt_player/methods');
  static const EventChannel _stateChannel = EventChannel('com.zheting.zt_player/state');

  /// 把队列交给原生 `PlaybackService`（Media3 MediaSessionService）并开始播放。
  ///
  /// 返回下发后的状态（见 [states] 的字段），原生不可用或命令失败时为 null。
  /// [ZtPlaybackItem.url] 留空时由原生 `StreamResolver` 按 `id` 解析音源；
  /// 带 http(s)/file/content 直链时插件直接把地址写进服务队列（跳过原生解析）。
  /// [startIndex] 越界会被夹到队列范围内。
  static Future<Map<String, dynamic>?> prepare(
    List<ZtPlaybackItem> queue, {
    int startIndex = 0,
    bool playWhenReady = true,
    Duration startPosition = Duration.zero,
    String? mode,
  }) async {
    final Map<String, dynamic>? result = await _invoke('prepare', <String, Object?>{
      'queue': <Map<String, Object?>>[
        for (final ZtPlaybackItem item in queue) item.toMap(),
      ],
      'startIndex': startIndex,
      'playWhenReady': playWhenReady,
      'positionMs': startPosition.inMilliseconds,
      if (mode != null) 'mode': mode,
    });
    return _stateOf(result);
  }

  /// 继续播放（队列为空时只把播放器置为准备状态，不报错）。
  static Future<Map<String, dynamic>?> play() async => _stateOf(await _invoke('play'));

  static Future<Map<String, dynamic>?> pause() async => _stateOf(await _invoke('pause'));

  /// 跳到 [positionMs] 毫秒。
  static Future<Map<String, dynamic>?> seek(int positionMs) async =>
      _stateOf(await _invoke('seek', <String, Object?>{'positionMs': positionMs}));

  /// 停止并清空原生队列（同时关悬浮歌词/蓝牙歌词的当次会话）。
  static Future<Map<String, dynamic>?> stop() async => _stateOf(await _invoke('stop'));

  /// 主动读一次状态；原生服务在跑时返回里会带完整快照 `state['snapshot']`（听歌模式、音量、队列曲目等）。
  static Future<Map<String, dynamic>?> getState() async => _stateOf(await _invoke('getState'));

  /// 播放状态流：`{connected, playing, positionMs, durationMs, index, trackId, title, artist,
  /// queueLength, buffering, ended, volume, error}`，原生侧由 `Player.Listener` 事件 + 每秒采样推送，
  /// 内容不变不重复发。广播流，多次 `listen` 共享同一个原生订阅（同一实例只回一次，避免原生侧重复建流）；
  /// 最后一个订阅取消即停采样。非 Android 返回空流。
  static Stream<Map<String, dynamic>> get states => _states ??= _buildStates();
  static Stream<Map<String, dynamic>>? _states;

  static Stream<Map<String, dynamic>> _buildStates() {
    if (!_isSupported) return const Stream<Map<String, dynamic>>.empty();
    return _stateChannel
        .receiveBroadcastStream()
        .expand<Map<String, dynamic>>((Object? event) {
          final Map<String, dynamic>? state = _decodeState(event);
          return state == null ? const <Map<String, dynamic>>[] : <Map<String, dynamic>>[state];
        })
        .handleError((Object error) {
          debugPrint('[zt_player] 状态流异常：$error');
        }, test: (Object? error) => error is PlatformException || error is MissingPluginException);
  }

  /// 原生版本号；非 Android 或插件未注册时为 null。
  static Future<String?> getVersion() async {
    final Object? version = (await _invoke('getVersion'))?['version'];
    return version is String ? version : null;
  }

  /// 解析 LRC 文本并定位到 [position] 对应的行（`index` 为 -1 表示还没到第一行）。
  static Future<ZtLyricLookup?> lyricLookup({required String lrc, Duration position = Duration.zero}) async {
    final Map<String, dynamic>? result = await _invoke('lyricLookup', <String, Object?>{
      'raw': lrc,
      'positionMs': position.inMilliseconds,
    });
    if (result == null) return null;
    return ZtLyricLookup(
      lines: _mapList(result['lines'])
          .map((Map<String, dynamic> row) => ZtLyricLine(
                at: (row['at'] as num?)?.toInt() ?? 0,
                text: row['text'] as String? ?? '',
                translation: row['translation'] as String? ?? '',
              ))
          .toList(),
      index: (result['index'] as num?)?.toInt() ?? -1,
    );
  }

  /// 响度均衡：[gain] 是曲目音量调整（dB），[peak] 是峰值幅度（0～2）。
  /// 元数据不合法时 [ZtLoudness.attenuationDb] 为 null，factor 退回 1.0。
  static Future<ZtLoudness?> loudness({double? gain, double? peak}) async {
    final Map<String, dynamic>? result = await _invoke('loudness', <String, Object?>{
      'gain': gain,
      'peak': peak,
    });
    if (result == null) return null;
    return ZtLoudness(
      factor: (result['factor'] as num?)?.toDouble() ?? 1.0,
      attenuationDb: (result['attenuationDb'] as num?)?.toDouble(),
    );
  }

  /// 原生播放检查点（进程被杀后恢复队列用的静默快照）。
  static Future<Map<String, dynamic>?> playbackSnapshot() async {
    final Map<String, dynamic>? result = await _invoke('playbackSnapshot');
    final Object? snapshot = result?['snapshot'];
    return snapshot is Map<String, dynamic> ? snapshot : null;
  }

  /// 系统能力探测（API 等级、机型、悬浮窗权限、电池优化等），纯只读，不弹任何授权框。
  static Future<Map<String, dynamic>?> systemCapabilities() async {
    final Map<String, dynamic>? result = await _invoke('systemCapabilities');
    final Object? capabilities = result?['capabilities'];
    return capabilities is Map<String, dynamic> ? capabilities : null;
  }

  /// StreamResolver 本地逻辑演示：[id]/[choice] 能否构成跨源绑定、[base] 是否音源白名单。不发网络请求。
  static Future<ZtStreamProbe?> streamResolverProbe({String id = '', String choice = '', String base = ''}) async {
    final Map<String, dynamic>? result = await _invoke('streamResolverProbe', <String, Object?>{
      'id': id,
      'choice': choice,
      'base': base,
    });
    if (result == null) return null;
    return ZtStreamProbe(
      cross: result['cross'] == true,
      crossUri: result['crossUri'] as String? ?? '',
      validatedBase: result['validatedBase'] is String ? result['validatedBase'] as String : null,
    );
  }

  /// 本地听歌日志增量（SQLite 只读；未起过服务时 rows 为空、cursor 为 0）。
  static Future<ZtListeningJournal?> listeningJournal({int cursor = 0}) async {
    final Map<String, dynamic>? result = await _invoke('listeningJournal', <String, Object?>{'cursor': cursor});
    final Object? journal = result?['journal'];
    if (journal is! Map<String, dynamic>) return null;
    return ZtListeningJournal(
      cursor: (journal['cursor'] as num?)?.toInt() ?? 0,
      rows: _mapList(journal['rows']),
      cloudSyncFailed: journal['cloudSyncFailed'] == true,
    );
  }

  /// 诊断状态：是否 debuggable 构建、原生 PlaybackService 是否在跑、MediaController 是否已连上。
  static Future<ZtDiagnosticsStatus?> diagnosticsStatus() async {
    final Map<String, dynamic>? result = await _invoke('diagnosticsStatus');
    if (result == null) return null;
    return ZtDiagnosticsStatus(
      debuggable: result['debuggable'] == true,
      serviceActive: result['serviceActive'] == true,
      controllerConnected: result['controllerConnected'] == true,
    );
  }

  static bool get _isSupported => defaultTargetPlatform == TargetPlatform.android;

  static Future<Map<String, dynamic>?> _invoke(String method, [Map<String, Object?>? arguments]) async {
    if (!_isSupported) return null;
    try {
      final String? raw = await _channel.invokeMethod<String>(method, arguments);
      if (raw == null) return null;
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['ok'] != true) {
        debugPrint('[zt_player] $method 返回异常：$decoded');
        return null;
      }
      return decoded;
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      debugPrint('[zt_player] $method 失败：${error.message}');
      return null;
    } on FormatException catch (error) {
      debugPrint('[zt_player] $method 返回非 JSON：${error.message}');
      return null;
    }
  }

  static Map<String, dynamic>? _stateOf(Map<String, dynamic>? result) {
    final Object? state = result?['state'];
    return state is Map<String, dynamic> ? state : null;
  }

  static Map<String, dynamic>? _decodeState(Object? event) {
    if (event is String) {
      try {
        return _stringKeyMap(jsonDecode(event));
      } on FormatException {
        return null;
      }
    }
    return _stringKeyMap(event);
  }

  static Map<String, dynamic>? _stringKeyMap(Object? value) {
    if (value is! Map<Object?, Object?>) return null;
    return <String, dynamic>{
      for (final MapEntry<Object?, Object?> entry in value.entries) entry.key.toString(): entry.value,
    };
  }
}

/// 交给原生播放服务的一首歌。
///
/// [id] 是跨源稳定 ID（网易云数字 ID / BV 号），原生侧用它解析音源、写听歌日志和恢复队列，
/// 必须非空。[url] 留空表示由原生 `StreamResolver` 解析；
/// `ztmusic://song|bili|local/<id>` 与 http(s)/file/content 直链也被接受（后者跳过原生解析）。
class ZtPlaybackItem {
  const ZtPlaybackItem({
    required this.id,
    required this.title,
    this.artist = '',
    this.album = '',
    this.coverUrl = '',
    this.durationMs = 0,
    this.url = '',
    this.headers,
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final String coverUrl;
  final int durationMs;
  final String url;

  /// 直链请求头（如 `Referer`）。media3 1.10 没有公开的「按曲目请求头」接口，
  /// 当前只随元数据透传到原生侧留用，不会注入 HTTP 数据源；全局 UA 由 `StreamResolver.BROWSER_UA` 固定。
  final Map<String, String>? headers;

  Map<String, Object?> toMap() {
    final Map<String, String>? itemHeaders = headers;
    return <String, Object?>{
      'id': id,
      'title': title,
      'artist': artist,
      'album': album,
      'coverUrl': coverUrl,
      'durationMs': durationMs,
      'url': url,
      if (itemHeaders != null) 'headers': itemHeaders,
    };
  }
}

class ZtLyricLine {
  const ZtLyricLine({required this.at, required this.text, this.translation = ''});

  /// 行时间戳（毫秒）。
  final int at;
  final String text;
  final String translation;
}

class ZtLyricLookup {
  const ZtLyricLookup({required this.lines, required this.index});

  final List<ZtLyricLine> lines;

  /// 当前应显示的行下标，-1 表示尚未开始。
  final int index;
}

class ZtLoudness {
  const ZtLoudness({required this.factor, this.attenuationDb});

  /// 直接给播放器用的线性增益。
  final double factor;

  /// 计算出的衰减量（dB）；元数据不可用时为 null。
  final double? attenuationDb;
}

class ZtStreamProbe {
  const ZtStreamProbe({required this.cross, required this.crossUri, this.validatedBase});

  /// [id]/[choice] 是否构成合法的跨源绑定（纯本地正则判定）。
  final bool cross;

  /// 绑定成功时的稳定 URI（`ztmusic://…`），否则为空串。
  final String crossUri;

  /// [base] 通过音源白名单校验后的规范化地址；不合法时为 null。
  final String? validatedBase;
}

class ZtListeningJournal {
  const ZtListeningJournal({required this.cursor, required this.rows, required this.cloudSyncFailed});

  /// 下次增量读取的游标。
  final int cursor;

  /// 听歌记录行（day/session/milliseconds/plays/hours 等字段，原样来自 SQLite）。
  final List<Map<String, dynamic>> rows;

  /// 云同步（网易红心上报）是否处于失败状态。
  final bool cloudSyncFailed;
}

class ZtDiagnosticsStatus {
  const ZtDiagnosticsStatus({required this.debuggable, required this.serviceActive, this.controllerConnected = false});

  final bool debuggable;
  final bool serviceActive;

  /// 插件的 MediaController 是否已连上 `PlaybackService`（未下发过播放命令时为 false）。
  final bool controllerConnected;
}

List<Map<String, dynamic>> _mapList(Object? value) {
  if (value is! List<Object?>) return const <Map<String, dynamic>>[];
  return <Map<String, dynamic>>[
    for (final Object? item in value)
      if (item is Map<String, dynamic>) item,
  ];
}
