import '../../models/models.dart';

/// 歌单排序键，对照 DEV `pages/playlist-sort.ts` 的 PlaylistSortKey。
///
/// 顺序即工具栏下拉里的展示顺序：加入时间 / 歌曲 / 歌手 / 时长。
enum PlaylistSortKey { added, title, artist, duration }

/// 排序方向，对照 DEV 的 PlaylistSortDir。
enum PlaylistSortDir { asc, desc }

/// 排序键展示名（工具栏、排序面板共用），对照 `playlistSortLabel`。
String playlistSortLabel(PlaylistSortKey sort) {
  return switch (sort) {
    PlaylistSortKey.added => '加入时间',
    PlaylistSortKey.title => '歌曲',
    PlaylistSortKey.artist => '歌手',
    PlaylistSortKey.duration => '时长',
  };
}

/// 方向展示名；不同排序键的方向语义不同，对照 `playlistSortDirectionLabel`。
String playlistSortDirectionLabel(
  PlaylistSortKey sort,
  PlaylistSortDir direction,
) {
  switch (sort) {
    case PlaylistSortKey.added:
      return direction == PlaylistSortDir.desc ? '最新优先' : '最早优先';
    case PlaylistSortKey.duration:
      return direction == PlaylistSortDir.desc ? '从长到短' : '从短到长';
    case PlaylistSortKey.title:
    case PlaylistSortKey.artist:
      return direction == PlaylistSortDir.asc ? 'A 到 Z' : 'Z 到 A';
  }
}

/// 方向箭头：升序 ↑、降序 ↓（DEV 工具栏的 `direction === 'asc' ? '↑' : '↓'`）。
String playlistSortArrow(PlaylistSortDir direction) {
  return direction == PlaylistSortDir.asc ? '↑' : '↓';
}

/// 把 `m:ss` 时长串解析成秒；解析不出来按 0（对应 DEV `playlistDuration` 缺失为 0）。
int playlistDurationSeconds(String duration) {
  final parts = duration.split(':');
  if (parts.length != 2) return 0;
  final minutes = int.tryParse(parts[0]) ?? 0;
  final seconds = int.tryParse(parts[1]) ?? 0;
  return minutes * 60 + seconds;
}

String _artistText(ZtTrack track) => track.artist.trim();

String _searchText(ZtTrack track) {
  return <String>[track.title, _artistText(track), track.album]
      .where((String part) => part.isNotEmpty)
      .join(' ')
      .toLowerCase();
}

/// 只搜**已加载**的曲目（曲名 / 歌手 / 专辑），对照 `filterPlaylistTracks`。
List<ZtTrack> filterPlaylistTracks(List<ZtTrack> tracks, String search) {
  final keyword = search.trim().toLowerCase();
  if (keyword.isEmpty) return tracks;
  return tracks
      .where((ZtTrack track) => _searchText(track).contains(keyword))
      .toList(growable: false);
}

int _compareText(String a, String b) {
  final left = a.trim().toLowerCase();
  final right = b.trim().toLowerCase();
  // 已知差异：DEV 用 Intl.Collator('zh-CN-u-co-pinyin') 做拼音排序；
  // Dart 没有等价的内置排序器，这里退化成大小写无关的码点比较。
  return left.compareTo(right);
}

/// 排序键 + 方向；相同键值按原顺序稳定（DEV 的 `playlistIndex` 兜底）。
///
/// `ZtTrack` 目前没有加入时间字段：加入时间键两种方向都保持歌单原顺序
/// （DEV 里两边时间都为 0 时 `compareOptionalNumber` 返回 0，再按原索引兜底）。
List<ZtTrack> sortPlaylistTracks(
  List<ZtTrack> tracks,
  PlaylistSortKey sort,
  PlaylistSortDir direction,
) {
  final dir = direction == PlaylistSortDir.asc ? 1 : -1;
  final indexed = <({int index, ZtTrack track})>[
    for (var i = 0; i < tracks.length; i++) (index: i, track: tracks[i]),
  ];
  indexed.sort((a, b) {
    final int result;
    switch (sort) {
      case PlaylistSortKey.added:
        result = 0;
      case PlaylistSortKey.title:
        result = _compareText(a.track.title, b.track.title) * dir;
      case PlaylistSortKey.artist:
        result = _compareText(_artistText(a.track), _artistText(b.track)) * dir;
      case PlaylistSortKey.duration:
        result = (playlistDurationSeconds(a.track.duration) -
                playlistDurationSeconds(b.track.duration)) *
            dir;
    }
    return result != 0 ? result : a.index - b.index;
  });
  return <ZtTrack>[for (final entry in indexed) entry.track];
}

List<ZtTrack> filterAndSortPlaylistTracks(
  List<ZtTrack> tracks,
  String search,
  PlaylistSortKey sort,
  PlaylistSortDir direction,
) {
  return sortPlaylistTracks(
    filterPlaylistTracks(tracks, search),
    sort,
    direction,
  );
}
