import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 哲听 Android 原生能力的 Dart 门面（插件 `packages/zt_player`）。
///
/// 只有 Android 有原生实现；Windows 等平台上通道没有 handler，所有方法都返回降级值
/// （null / 空），不抛异常，调用方按「原生能力不可用」处理即可。
/// 通道协议：入参 Map，返回 JSON 字符串，成功带 `ok: true`，详见 `ZtPlayerPlugin.kt`。
class ZtPlayer {
  static const MethodChannel _channel = MethodChannel('com.zheting.zt_player/methods');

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

List<Map<String, dynamic>> _mapList(Object? value) {
  if (value is! List<Object?>) return const <Map<String, dynamic>>[];
  return <Map<String, dynamic>>[
    for (final Object? item in value)
      if (item is Map<String, dynamic>) item,
  ];
}
