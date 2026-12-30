# features/song_menu — 歌曲上下文菜单 / 添加到歌单（演示占位，不接真实接口）

- `Future<void> showSongContextMenu(BuildContext context, {required ZtTrack track})` — 底部「歌曲操作」面板（宽屏居中、最大宽 560、最高 85% 屏高）：封面+歌名+歌手头部，分组操作行「立即播放（接 `playerProvider.playTrack`）/ 下一首播放 / 加入播放队列 /（喜欢｜取消喜欢，本地切换）/ 添加到歌单（打开嵌套面板）/ 查看歌手 / 查看专辑 / 复制歌曲名 / 复制链接 / 分享 / 歌曲信息（就地展开曲名·歌手·专辑·时长）」，其余动作关闭面板后 SnackBar 占位。
- `Future<void> showAddToPlaylistSheet(BuildContext context, {required ZtTrack track})` — 底部「添加到歌单」面板：标题 + 曲目摘要，首行「新建歌单」复用 `showCreatePlaylistDialog`（建完插到列表首行并置为已添加），下面是 `ztPlaylists` 演示歌单（我喜欢的音乐 / 每日推荐 / 心动模式 / 漫游模式 / 私人雷达），点行本地勾选「已添加」并 SnackBar 占位；`track.liked` 时「我喜欢的音乐」初始为已添加。
- `SongContextStrip({super.key, required ZtTrack track})`（`ConsumerWidget`）— 横向操作条：分享 / 评论 / 喜欢 / 加入歌单 / 更多（打开 `showSongContextMenu`）；喜欢状态与菜单共用文件内本地覆盖，不改动 `ztTracks`。

建议接入点（当前未改动其他文件）：
- `widgets/track_tile.dart` 末尾的 `Icons.more_horiz` 外面包一层 `ZtPressable`，`onTap: () => showSongContextMenu(context, track: track)`；或给 `ZtPressable` 加 `onLongPress`。
- 播放页/歌词页的曲目信息下方放 `SongContextStrip(track: track)`；`player_more_menu.dart` 的「添加到歌单」行可换成 `showAddToPlaylistSheet(context, track: track)`。
- 面板圆角与 `showPlaylistActionSheet` 一致（`c.surface` + `ZtRadii.xl` 顶部圆角），列表正文不做玻璃化；动效走 `ZtMotion`，减弱动效时面板入场时长归零。
