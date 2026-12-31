import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../native/zt_core.dart';

/// [parseMusicLink] 能识别的链接类型。
///
/// [bilibili] 只用于给出「暂未接入」的提示（B 站导入尚未接线）；
/// [unsupported] 覆盖所有识别不了、只提示不发请求的输入。
enum LinkImportKind { song, playlist, bilibili, unsupported }

/// 链接解析结果：[LinkImportKind.song] / [LinkImportKind.playlist] 带网易云
/// 数字 [id]；[LinkImportKind.bilibili] 带 [bvid]（短链无法离线展开时为 null）；
/// [LinkImportKind.unsupported] 带 [reason] 提示文案。
class LinkImportTarget {
  const LinkImportTarget._(this.kind, {this.id, this.bvid, this.reason});

  final LinkImportKind kind;
  final String? id;
  final String? bvid;
  final String? reason;

  @override
  String toString() =>
      'LinkImportTarget($kind, id: $id, bvid: $bvid, reason: $reason)';
}

/// BV 号：`BV` + 10 位字母数字，共 12 字符（与原版 links.ts 的 BVID 一致）。
final RegExp _bvidExact = RegExp(r'^BV[0-9A-Za-z]{10}$');
final RegExp _biliVideo = RegExp(
  r'^(?:https?://)?(?:www\.|m\.)?bilibili\.com/video/(BV[0-9A-Za-z]{10})',
  caseSensitive: false,
);
final RegExp _biliShort = RegExp(
  r'^(?:https?://)?b23\.tv/[A-Za-z0-9]+',
  caseSensitive: false,
);
final RegExp _ncmShort = RegExp(
  r'^(?:https?://)?163cn\.tv/',
  caseSensitive: false,
);
/// 网易云域：music.163.com / y.music.163.com / m.music.163.com，允许省略协议头。
final RegExp _ncmHost = RegExp(
  r'^(?:https?://)?(?:(?:y|m)\.)?music\.163\.com/',
  caseSensitive: false,
);
final RegExp _ncmHash = RegExp(
  r'#/(song|playlist|album)\?id=(\d+)',
  caseSensitive: false,
);
final RegExp _ncmKind = RegExp(
  r'/(song|playlist|album)(?:\?|$|/)',
  caseSensitive: false,
);
final RegExp _ncmPathId = RegExp(
  r'/(song|playlist)/(\d+)',
  caseSensitive: false,
);
final RegExp _ncmQueryId = RegExp(r'[?&]id=(\d+)');

LinkImportTarget _unsupported(String reason) =>
    LinkImportTarget._(LinkImportKind.unsupported, reason: reason);

/// 把用户粘贴的文本识别成导入目标；识别不了返回 [LinkImportKind.unsupported]
///（带提示文案），纯函数、不联网、不改状态。
///
/// 判定顺序与规则对照原仓库 `src/lib/search/links.ts` 的 `parseMusicLink`，
/// 另按本壳任务补充：`/song/{数字}` 与 `/playlist/{数字}` 路径形态、
/// `163cn.tv` 短链与 `/album` 专辑链接归 unsupported、`b23.tv` 归 bilibili
///（bvid 为空，提示暂不接入）。
LinkImportTarget parseMusicLink(String input) {
  final String value = input.trim();
  if (value.isEmpty) return _unsupported('请输入要导入的链接');

  if (_bvidExact.hasMatch(value)) {
    return LinkImportTarget._(LinkImportKind.bilibili, bvid: value);
  }
  final RegExpMatch? video = _biliVideo.firstMatch(value);
  if (video != null) {
    return LinkImportTarget._(LinkImportKind.bilibili, bvid: video.group(1));
  }
  if (_biliShort.hasMatch(value)) {
    // b23.tv 短链离线解析不出 BV 号，仍按 B 站处理、统一提示暂不接入。
    return const LinkImportTarget._(LinkImportKind.bilibili);
  }

  if (_ncmShort.hasMatch(value)) {
    return _unsupported('网易云短链接请展开为完整歌曲或歌单链接');
  }
  if (!_ncmHost.hasMatch(value)) {
    return _unsupported('无法识别的链接，目前支持网易云音乐歌曲或歌单链接');
  }

  String? kind;
  String id = '';
  final RegExpMatch? hash = _ncmHash.firstMatch(value);
  if (hash != null) {
    kind = hash.group(1)!.toLowerCase();
    id = hash.group(2)!;
  } else {
    kind = _ncmKind.firstMatch(value)?.group(1)?.toLowerCase();
    id = _ncmQueryId.firstMatch(value)?.group(1) ??
        _ncmPathId.firstMatch(value)?.group(2) ??
        '';
  }
  if (kind == null) {
    return _unsupported('无法从链接里识别出歌曲或歌单类型');
  }
  if (kind == 'album') {
    return _unsupported('目前支持网易云歌曲或歌单链接，暂不支持专辑');
  }
  if (id.isEmpty) {
    return _unsupported('无法从链接里识别出歌曲或歌单 ID');
  }
  return kind == 'song'
      ? LinkImportTarget._(LinkImportKind.song, id: id)
      : LinkImportTarget._(LinkImportKind.playlist, id: id);
}

/// 导入不继续时的提示文案（bilibili / unsupported）；可导入时返回 null。
String? linkImportHintMessage(LinkImportTarget target) {
  switch (target.kind) {
    case LinkImportKind.song:
    case LinkImportKind.playlist:
      return null;
    case LinkImportKind.bilibili:
      return 'B 站链接导入暂未接入，请粘贴网易云音乐歌曲或歌单链接';
    case LinkImportKind.unsupported:
      return target.reason ?? '目前支持网易云音乐歌曲或歌单链接';
  }
}

/// 链接导入是否走真实接口：与 [searchServiceAvailableProvider] 判定一致
///（Rust 核已加载且暴露 `zt_core_api_request`）。测试可独立 override：
/// false 时「从链接导入音乐」保持演示行为（把焦点交回输入框）。
final linkImportAvailableProvider = Provider<bool>(
  (ref) => ZtCore.maybe?.supportsApiRequest == true,
);
