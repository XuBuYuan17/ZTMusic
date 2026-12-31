import 'package:flutter/material.dart';

import '../models/models.dart';

// 网易云原始 JSON → 演示模型 ZtTrack / ZtPlaylist 的纯映射函数。
//
// 字段归一照 src/lib/music/providers/netease.ts 与 src/lib/utils/normalize.ts：
// name → title、ar → artist、al → album、dt → duration（毫秒格式化为 m:ss）、
// al.picUrl / picUrl → coverUrl。演示模型没有封面 URL 字段，封面地址只用于
// 生成确定性的占位色板（ZtTrack.coverColors）；需要真实封面时用 neteaseCoverUrl。
//
// 容错：任何非 Map 输入、缺 id 或 name 的条目都返回 null / 被跳过，不抛异常。

// ── 宽松取值助手 ─────────────────────────────────────────────────

Map<String, dynamic>? _asMap(Object? value) {
  if (value is! Map<Object?, Object?>) return null;
  final Map<String, dynamic> result = <String, dynamic>{};
  for (final MapEntry<Object?, Object?> entry in value.entries) {
    final Object? key = entry.key;
    if (key is String) result[key] = entry.value;
  }
  return result;
}

List<Object?> _asList(Object? value) {
  if (value is List<Object?>) return value;
  return const <Object?>[];
}

String _asString(Object? value) {
  if (value is String) return value.trim();
  return '';
}

String? _idString(Object? value) {
  if (value is String) {
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  if (value is num && value.isFinite) return value.toInt().toString();
  return null;
}

int _asCount(Object? value) {
  if (value is num && value.isFinite && value > 0) return value.toInt();
  return 0;
}

// ── 专辑 / 歌手模型 ──────────────────────────────────────────────

/// 专辑详情（`/album` 响应或 `/artist/album` 的 hotAlbums 条目映射而来）。
///
/// `models.dart` 属于不可改动的共享模型文件，[ZtAlbum] / [ZtArtistDetail]
/// 定义在映射层，供 MusicService 与详情页共用。
class ZtAlbum {
  const ZtAlbum({
    required this.id,
    required this.name,
    required this.artist,
    required this.coverColors,
    required this.coverLabel,
    this.releaseDate,
    this.trackCount = 0,
    this.description,
    this.company,
    this.tracks = const <ZtTrack>[],
  });

  final String id;
  final String name;
  final String artist;
  final List<Color> coverColors;
  final String coverLabel;

  /// 发行日期 `yyyy-MM-dd`；接口缺 publishTime 时为 null。
  final String? releaseDate;
  final int trackCount;
  final String? description;

  /// 发行公司（`/album` 的 `album.company`）；缺省为 null。
  final String? company;
  final List<ZtTrack> tracks;

  @override
  String toString() =>
      'ZtAlbum(id: $id, name: $name, tracks: ${tracks.length})';
}

/// 歌手详情（`/artist/detail` 主信息 + `/artist/songs` 热门歌曲 +
/// `/artist/album` 专辑列表合并）。
class ZtArtistDetail {
  const ZtArtistDetail({
    required this.id,
    required this.name,
    required this.alias,
    required this.description,
    required this.coverColors,
    required this.coverLabel,
    this.fans,
    this.songCount = 0,
    this.albumCount = 0,
    this.hotSongs = const <ZtTrack>[],
    this.albums = const <ZtAlbum>[],
  });

  final String id;
  final String name;
  final String alias;
  final String description;
  final List<Color> coverColors;
  final String coverLabel;
  final int? fans;
  final int songCount;
  final int albumCount;
  final List<ZtTrack> hotSongs;
  final List<ZtAlbum> albums;

  ZtArtistDetail copyWith({
    String? alias,
    String? description,
    int? fans,
    int? songCount,
    int? albumCount,
    List<ZtTrack>? hotSongs,
    List<ZtAlbum>? albums,
  }) {
    return ZtArtistDetail(
      id: id,
      name: name,
      alias: alias ?? this.alias,
      description: description ?? this.description,
      coverColors: coverColors,
      coverLabel: coverLabel,
      fans: fans ?? this.fans,
      songCount: songCount ?? this.songCount,
      albumCount: albumCount ?? this.albumCount,
      hotSongs: hotSongs ?? this.hotSongs,
      albums: albums ?? this.albums,
    );
  }

  @override
  String toString() => 'ZtArtistDetail(id: $id, name: $name, '
      'hotSongs: ${hotSongs.length}, albums: ${albums.length})';
}

// ── 派生字段 ─────────────────────────────────────────────────────

/// 毫秒时长 → `m:ss`。负数按 0 处理；超过 1 小时按总分钟数输出（如 `61:01`）。
String formatTrackDuration(int milliseconds) {
  int ms = milliseconds;
  if (ms < 0) ms = 0;
  final int totalSeconds = ms ~/ 1000;
  final int minutes = totalSeconds ~/ 60;
  final int seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

/// FNV-1a 32 位哈希：给色板做确定性种子（不依赖跨运行不保证稳定的 `String.hashCode`）。
int _stableHash(String input) {
  int hash = 0x811C9DC5;
  for (final int unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash;
}

List<Color> _paletteFor(String seed) {
  final int hash = _stableHash(seed);
  final double hueA = (hash % 360).toDouble();
  final double hueB = ((hash ~/ 360) % 360).toDouble();
  return <Color>[
    HSLColor.fromAHSL(1.0, hueA, 0.55, 0.62).toColor(),
    HSLColor.fromAHSL(1.0, hueB, 0.50, 0.26).toColor(),
  ];
}

String _coverLabel(String title) {
  if (title.isEmpty) return '?';
  return String.fromCharCode(title.runes.first).toUpperCase();
}

Map<String, dynamic> _albumMap(Map<String, dynamic> json) {
  return _asMap(json['al']) ?? _asMap(json['album']) ?? const <String, dynamic>{};
}

String _artistName(Map<String, dynamic> json) {
  final List<String> names = <String>[];
  final Object? rawArtists = json['ar'] ?? json['artists'];
  for (final Object? item in _asList(rawArtists)) {
    final Map<String, dynamic>? artist = _asMap(item);
    if (artist == null) continue;
    final String name = _asString(artist['name']);
    if (name.isNotEmpty) names.add(name);
  }
  if (names.isNotEmpty) return names.join(' / ');
  final String flat = _asString(json['artist']);
  return flat.isEmpty ? '未知歌手' : flat;
}

int _durationMs(Map<String, dynamic> json) {
  final Object? value = json['dt'] ?? json['duration'];
  if (value is num && value.isFinite && value > 0) return value.toInt();
  return 0;
}

// ── 公开映射 API ─────────────────────────────────────────────────

/// 从歌曲/歌单 JSON 里取封面地址：`al.picUrl` → `al.coverUrl` → `picUrl` →
/// `coverImgUrl` → `coverUrl`，全缺返回空串。
String neteaseCoverUrl(Object? input) {
  final Map<String, dynamic>? json = _asMap(input);
  if (json == null) return '';
  final Map<String, dynamic> album = _albumMap(json);
  final List<String> candidates = <String>[
    _asString(album['picUrl']),
    _asString(album['coverUrl']),
    _asString(json['picUrl']),
    _asString(json['coverImgUrl']),
    _asString(json['coverUrl']),
  ];
  for (final String candidate in candidates) {
    if (candidate.isNotEmpty) return candidate;
  }
  return '';
}

/// 单首歌曲映射。`id`（数字或非空字符串）与 `name` 任一缺失返回 null。
ZtTrack? mapNeteaseTrack(Object? input, {bool liked = false}) {
  final Map<String, dynamic>? json = _asMap(input);
  if (json == null) return null;
  final String? id = _idString(json['id']);
  final String title = _asString(json['name']);
  if (id == null || title.isEmpty) return null;

  final String album = _asString(_albumMap(json)['name']);
  final String coverUrl = neteaseCoverUrl(json);
  final String seed = coverUrl.isNotEmpty ? coverUrl : '$id|$title';
  return ZtTrack(
    id: id,
    title: title,
    artist: _artistName(json),
    album: album.isEmpty ? '未知专辑' : album,
    duration: formatTrackDuration(_durationMs(json)),
    coverColors: _paletteFor(seed),
    coverLabel: _coverLabel(title),
    liked: liked,
  );
}

/// 歌曲数组映射；非数组输入返回空列表，无效条目跳过。
List<ZtTrack> mapNeteaseTracks(Object? input, {bool liked = false}) {
  final List<ZtTrack> tracks = <ZtTrack>[];
  for (final Object? item in _asList(input)) {
    final ZtTrack? track = mapNeteaseTrack(item, liked: liked);
    if (track != null) tracks.add(track);
  }
  return tracks;
}

/// 单个歌单映射。`id` 与 `name` 任一缺失返回 null。
///
/// [tracks] 可传入已映射好的曲目列表；不传时尝试映射 JSON 里的 `tracks`。
/// `trackCount` 缺失/为 0 时回落到 `tracks.length`。
ZtPlaylist? mapNeteasePlaylist(Object? input, {List<ZtTrack>? tracks}) {
  final Map<String, dynamic>? json = _asMap(input);
  if (json == null) return null;
  final String? id = _idString(json['id']);
  final String name = _asString(json['name']);
  if (id == null || name.isEmpty) return null;

  final List<ZtTrack> resolvedTracks = tracks ?? mapNeteaseTracks(json['tracks']);
  int trackCount = _asCount(json['trackCount']);
  if (trackCount == 0 && resolvedTracks.isNotEmpty) trackCount = resolvedTracks.length;

  final Map<String, dynamic> creatorMap =
      _asMap(json['creator']) ?? const <String, dynamic>{};
  String creator = _asString(creatorMap['nickname']);
  if (creator.isEmpty) creator = _asString(json['creatorName']);

  final String coverUrl = neteaseCoverUrl(json);
  final String seed = coverUrl.isNotEmpty ? coverUrl : 'playlist|$id|$name';
  final String subtitle = creator.isEmpty ? '$trackCount 首' : '$trackCount 首 · $creator';
  return ZtPlaylist(
    id: id,
    name: name,
    subtitle: subtitle,
    trackCount: trackCount,
    coverColors: _paletteFor(seed),
    coverLabel: _coverLabel(name),
    tracks: resolvedTracks,
  );
}

/// 歌单数组映射（`/personalized`、`/user/playlist`、`/top/playlist` 的条目）。
List<ZtPlaylist> mapNeteasePlaylists(Object? input) {
  final List<ZtPlaylist> playlists = <ZtPlaylist>[];
  for (final Object? item in _asList(input)) {
    final ZtPlaylist? playlist = mapNeteasePlaylist(item);
    if (playlist != null) playlists.add(playlist);
  }
  return playlists;
}

// ── 专辑 / 歌手映射 ──────────────────────────────────────────────

/// 专辑对象的歌手文案：`ar` / `artists` 数组优先，其次 `artist` 对象，
/// 最后回退到扁平的 `artist` 字符串。
String _albumArtistName(Map<String, dynamic> json) {
  final List<String> names = <String>[];
  final Object? rawArtists = json['ar'] ?? json['artists'];
  for (final Object? item in _asList(rawArtists)) {
    final Map<String, dynamic>? artist = _asMap(item);
    if (artist == null) continue;
    final String name = _asString(artist['name']);
    if (name.isNotEmpty) names.add(name);
  }
  if (names.isEmpty) {
    final Map<String, dynamic>? single = _asMap(json['artist']);
    if (single != null) {
      final String name = _asString(single['name']);
      if (name.isNotEmpty) names.add(name);
    }
  }
  if (names.isNotEmpty) return names.join(' / ');
  final String flat = _asString(json['artist']);
  return flat.isEmpty ? '未知歌手' : flat;
}

/// 别名：接口里通常是字符串数组，也兼容单个字符串。
String _aliasText(Object? value) {
  if (value is String) return value.trim();
  final List<String> aliases = <String>[];
  for (final Object? item in _asList(value)) {
    final String alias = _asString(item);
    if (alias.isNotEmpty) aliases.add(alias);
  }
  return aliases.join(' / ');
}

/// `publishTime` 毫秒时间戳（按东八区取日期）或 `yyyy-MM-dd...` 字符串 → `yyyy-MM-dd`。
String? _releaseDate(Object? value) {
  if (value is num && value.isFinite && value > 0) {
    final DateTime date = DateTime.fromMillisecondsSinceEpoch(
      value.toInt(),
      isUtc: true,
    ).add(const Duration(hours: 8));
    final String month = date.month.toString().padLeft(2, '0');
    final String day = date.day.toString().padLeft(2, '0');
    return '${date.year}-$month-$day';
  }
  if (value is String) {
    final String text = value.trim();
    if (text.length >= 10) return text.substring(0, 10);
    if (text.isNotEmpty) return text;
  }
  return null;
}

/// 单个专辑映射。接受三种形状：
/// * `/album` 完整响应 `{album: {...}, songs: [...]}`；
/// * 裸专辑对象 `{id, name, picUrl, publishTime, songs?, ...}`；
/// * `/artist/album` 的 hotAlbums 条目（无 songs）。
///
/// `id` 或 `name` 缺失返回 null；缺字段用默认值/跳过。
ZtAlbum? mapNeteaseAlbum(Object? input) {
  final Map<String, dynamic>? root = _asMap(input);
  if (root == null) return null;
  final Map<String, dynamic>? wrapped = _asMap(root['album']);
  final Map<String, dynamic> json = wrapped ?? root;
  final String? id = _idString(json['id']);
  final String name = _asString(json['name']);
  if (id == null || name.isEmpty) return null;

  final Object? rawSongs =
      wrapped != null ? (root['songs'] ?? json['songs']) : json['songs'];
  final List<ZtTrack> tracks = mapNeteaseTracks(rawSongs);

  int trackCount = _asCount(json['size']);
  if (trackCount == 0) trackCount = _asCount(json['trackCount']);
  if (trackCount == 0) trackCount = tracks.length;

  final String coverUrl = neteaseCoverUrl(input);
  final String seed = coverUrl.isNotEmpty ? coverUrl : 'album|$id|$name';
  String description = _asString(json['description']);
  if (description.isEmpty) description = _asString(json['briefDesc']);
  final String company = _asString(json['company']);
  final String? releaseDate =
      _releaseDate(json['publishTime'] ?? json['releaseDate']);

  return ZtAlbum(
    id: id,
    name: name,
    artist: _albumArtistName(json),
    coverColors: _paletteFor(seed),
    coverLabel: _coverLabel(name),
    releaseDate: releaseDate,
    trackCount: trackCount,
    description: description.isEmpty ? null : description,
    company: company.isEmpty ? null : company,
    tracks: tracks,
  );
}

/// 专辑数组映射；非数组输入返回空列表，无效条目跳过。
List<ZtAlbum> mapNeteaseAlbums(Object? input) {
  final List<ZtAlbum> albums = <ZtAlbum>[];
  for (final Object? item in _asList(input)) {
    final ZtAlbum? album = mapNeteaseAlbum(item);
    if (album != null) albums.add(album);
  }
  return albums;
}

/// `/artist/album` 响应：顶层 `hotAlbums`（兼容 `albums` / `data.hotAlbums`）。
List<ZtAlbum> mapNeteaseArtistAlbums(Object? response) {
  if (response is List<Object?>) return mapNeteaseAlbums(response);
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return <ZtAlbum>[];
  final Map<String, dynamic>? data = _asMap(root['data']);
  final Object? list =
      root['hotAlbums'] ?? root['albums'] ?? data?['hotAlbums'];
  return mapNeteaseAlbums(list);
}

/// 歌手详情映射。接受 `/artist/detail` 完整响应（`data.artist` / `artist`）
/// 或裸 artist 对象；`id` 或 `name` 缺失返回 null。
///
/// [hotSongs] / [albums] 由调用方传入已映射好的数组（可省略）。
ZtArtistDetail? mapNeteaseArtist(
  Object? input, {
  List<ZtTrack>? hotSongs,
  List<ZtAlbum>? albums,
}) {
  final Map<String, dynamic>? root = _asMap(input);
  if (root == null) return null;
  final Map<String, dynamic>? data = _asMap(root['data']);
  final Map<String, dynamic>? wrapped =
      _asMap(root['artist']) ?? _asMap(data?['artist']);
  final Map<String, dynamic> json = wrapped ?? root;
  final String? id = _idString(json['id']);
  final String name = _asString(json['name']);
  if (id == null || name.isEmpty) return null;

  final String coverUrl = _firstNonEmptyString(<Object?>[
    json['picUrl'],
    json['cover'],
    json['img1v1Url'],
  ]);
  final String seed = coverUrl.isNotEmpty ? coverUrl : 'artist|$id|$name';
  String description = _asString(json['briefDesc']);
  if (description.isEmpty) description = _asString(json['description']);

  final Object? rawFans = json['fansCount'] ?? json['followed'];
  final int? fans = rawFans is num && rawFans.isFinite && rawFans > 0
      ? rawFans.toInt()
      : null;
  int songCount = _asCount(json['musicSize']);
  if (songCount == 0) songCount = _asCount(json['songSize']);
  final int albumCount = _asCount(json['albumSize']);

  return ZtArtistDetail(
    id: id,
    name: name,
    alias: _aliasText(json['alias']),
    description: description,
    coverColors: _paletteFor(seed),
    coverLabel: _coverLabel(name),
    fans: fans,
    songCount: songCount,
    albumCount: albumCount,
    hotSongs: hotSongs ?? const <ZtTrack>[],
    albums: albums ?? const <ZtAlbum>[],
  );
}

String _firstNonEmptyString(List<Object?> candidates) {
  for (final Object? candidate in candidates) {
    if (candidate is String) {
      final String trimmed = candidate.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
  }
  return '';
}

/// `/artist/songs` 响应：顶层 `songs`（兼容 `data.songs`）→ 曲目列表。
List<ZtTrack> mapNeteaseArtistSongs(Object? response) {
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return <ZtTrack>[];
  final Object? songs = root['songs'] ?? _asMap(root['data'])?['songs'];
  return mapNeteaseTracks(songs);
}

// ── 响应级助手 ───────────────────────────────────────────────────

/// `/search` 与 `/cloudsearch`：`result.songs`。
List<ZtTrack> mapNeteaseSearchSongs(Object? response) {
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return <ZtTrack>[];
  final Map<String, dynamic> result =
      _asMap(root['result']) ?? const <String, dynamic>{};
  return mapNeteaseTracks(result['songs']);
}

/// `/song/detail`：顶层 `songs`。
List<ZtTrack> mapNeteaseSongDetail(Object? response) {
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return <ZtTrack>[];
  return mapNeteaseTracks(root['songs']);
}

/// `/recommend/songs`：`data.dailySongs`。
List<ZtTrack> mapNeteaseRecommendSongs(Object? response) {
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return <ZtTrack>[];
  final Map<String, dynamic> data =
      _asMap(root['data']) ?? const <String, dynamic>{};
  return mapNeteaseTracks(data['dailySongs']);
}

/// `/top/song`：顶层 `data` 数组。
List<ZtTrack> mapNeteaseTopSongs(Object? response) {
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return <ZtTrack>[];
  return mapNeteaseTracks(root['data']);
}

/// `/playlist/detail`：`playlist`。
ZtPlaylist? mapNeteasePlaylistDetail(Object? response) {
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return null;
  return mapNeteasePlaylist(root['playlist']);
}

/// `/personalized`：`result` 数组。
List<ZtPlaylist> mapNeteasePersonalized(Object? response) {
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return <ZtPlaylist>[];
  return mapNeteasePlaylists(root['result']);
}

/// `/user/playlist`：`playlist` 数组。
List<ZtPlaylist> mapNeteaseUserPlaylists(Object? response) {
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return <ZtPlaylist>[];
  return mapNeteasePlaylists(root['playlist']);
}

/// `/top/playlist`：`playlists` 数组。
List<ZtPlaylist> mapNeteaseTopPlaylists(Object? response) {
  final Map<String, dynamic>? root = _asMap(response);
  if (root == null) return <ZtPlaylist>[];
  return mapNeteasePlaylists(root['playlists']);
}
