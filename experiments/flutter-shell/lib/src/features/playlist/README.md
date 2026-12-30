# playlist 功能层

- `Future<String?> showCreatePlaylistDialog(BuildContext context)` — 新建歌单；名称为空时禁用创建并提示，标签多选，默认私密；返回名称或 null。
- `Future<bool> showDeleteConfirmDialog(BuildContext context, {required String title, String? message})` — 危险操作确认；确认 true，取消/点遮罩 false。
- `Future<void> showPlaylistActionSheet(BuildContext context, {required ZtPlaylist playlist, bool isBiliFolder = false})` — 歌单操作面板；`isBiliFolder` 隐藏收藏/分享；删除确认后提示「已删除（演示）」。
- `Future<String?> showPlaylistSortSheet(BuildContext context, {String current = '默认排序'})` — 排序单选，返回选中项名称。

建议接入点（当前未改动其他文件）：
- `lib/src/features/playlist/playlist_action_sheet.dart` 接到 `pages/playlist_page.dart` 的更多按钮与 `widgets/track_tile.dart` 的长按/更多入口。
- `showPlaylistSortSheet` 接到 `pages/playlist_page.dart` 曲目列表头部；`showCreatePlaylistDialog` 接到 `pages/library_page.dart` 的新建歌单入口。
