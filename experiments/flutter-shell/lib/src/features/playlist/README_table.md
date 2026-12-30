# PlaylistTrackTable

`class PlaylistTrackTable extends ConsumerWidget` · `const PlaylistTrackTable({super.key, required List<ZtTrack> tracks, bool mobile = false, ValueChanged<ZtTrack>? onTapTrack})`

**与 `widgets/track_tile.dart` 的差异**：TrackTile 是单行组件（序号+封面+标题/歌手+时长+更多，信息两行堆叠）；本组件渲染整张列表——自带表头 `#`/`标题`/`歌手`/`专辑`/`时长`、专辑独立成列、序号位在播放中换成 `graphic_eq`/`pause`、当前行铺 `accentSoft`、空列表渲染「还没有歌曲」。`mobile: true` 去表头退化为紧凑行。列几何由私有 `_TrackColumns` 统一（44 / flex 5 / flex 3 / flex 3 / 64 / 40），表头与行共用同一份宽度保证不错位。

**接入 `pages/playlist_page.dart`**：加 `import '../features/playlist/playlist_track_table.dart';`，把第 223 行 `for (var i = 0; i < tracks.length; i++) TrackTile(track: tracks[i], index: i),` 换成 `PlaylistTrackTable(tracks: tracks, mobile: widget.isMobile)`。
页面第 196 行已有 `tracks.isEmpty` 分支，想让组件自己管空态就把那个 `if/else` 收成一行直接渲染组件。
行点击默认走 `playerProvider.playTrack(track)`，要「播放整张歌单」语义就传 `onTapTrack: (t) => ...`。
