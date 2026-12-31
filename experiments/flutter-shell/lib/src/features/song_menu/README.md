# features/song_menu — 歌曲上下文菜单 / 添加到歌单（喜欢与歌单按核可用性分流，核不可用时保持演示）

- `Future<void> showSongContextMenu(BuildContext context, {required ZtTrack track})` — 底部「歌曲操作」面板（宽屏居中、最大宽 560、最高 85% 屏高）：封面+歌名+歌手头部，分组操作行「立即播放（接 `playerProvider.playTrack`）/ 下一首播放 / 加入播放队列 /（喜欢｜取消喜欢，接 `likeProvider`，核可用时真实 `/like`、失败回滚并提示，核不可用时只在本地切换并标「（演示）」）/ 添加到歌单（打开嵌套面板）/ 查看歌手 / 查看专辑 / 复制歌曲名 / 复制链接 / 分享 / 歌曲信息（就地展开曲名·歌手·专辑·时长）」，其余动作关闭面板后 SnackBar 占位。
- `Future<void> showAddToPlaylistSheet(BuildContext context, {required ZtTrack track})` — 底部「添加到歌单」面板，按 `playlistActionsAvailableProvider` 走两条路径：
  - 核可用：打开面板即拉真实 `/user/playlist`（`myPlaylistsProvider`），只列自己创建、可写入的歌单（过滤别人创建与 `specialType == 5` 的「我喜欢的音乐」，后者加歌得走 `/like`，与原实现 `isEditablePlaylist` 一致）；点行调 `playlistActionsProvider.addTrack`（内部 `MusicService.addTracksToPlaylist` → `/playlist/tracks`），「新建歌单」走 `createAndAdd`（`createPlaylist` → `/playlist/create` 建单后再补一次加歌），建成的新单先在本面板顶部占位，服务端列表刷新回来后让位给它（`retry()` 可手动重拉）；在途加歌会禁用其余行，失败给提示且可重试。
  - 核不可用：完全保持演示行为——列 `ztPlaylists`（我喜欢的音乐 / 每日推荐 / 心动模式 / 漫游模式 / 私人雷达），首行「新建歌单」复用 `showCreatePlaylistDialog` 本地追加，点行只在本面板内勾选「已添加」并 SnackBar 占位，不发任何请求；`track.liked` 时「我喜欢的音乐」初始为已添加。
- `SongContextStrip({super.key, required ZtTrack track})`（`ConsumerWidget`）— 横向操作条：分享 / 评论 / 喜欢 / 加入歌单（打开 `showAddToPlaylistSheet`）/ 更多（打开 `showSongContextMenu`）；喜欢状态与菜单共用 `likeProvider`，不改动 `ztTracks`。

接入现状：
- `widgets/track_tile.dart`、`widgets/editorial_track_row.dart`、`features/library/library_track_row.dart`、`features/playlist/playlist_track_table.dart`、`features/local_music/local_music_content.dart` 都已接上 `showSongContextMenu`（点行尾 `Icons.more_horiz` 或长按行）。
- 待接：播放页/歌词页的曲目信息下方放 `SongContextStrip(track: track)`；`player_more_menu.dart` 的「添加到歌单」行仍是本地切换，可换成 `showAddToPlaylistSheet(context, track: track)`。
- 面板圆角与 `showPlaylistActionSheet` 一致（`c.surface` + `ZtRadii.xl` 顶部圆角），列表正文不做玻璃化；动效走 `ZtMotion`，减弱动效时面板入场时长归零。
