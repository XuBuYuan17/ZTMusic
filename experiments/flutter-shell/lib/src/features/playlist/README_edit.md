# 歌单编辑 / 工具栏 / 分组（补充说明，未改动任何已有文件）

- `Future<ZtPlaylistEdit?> showPlaylistEditDialog(BuildContext context, {ZtPlaylist? playlist})` — 编辑现有歌单或新建（`playlist == null`）；名称/简介/标签多选/私密开关，名称为空时在表单内提示且不提交。`ZtPlaylistEdit` 带 `initialName`、`initialDescription` 与 `nameChanged` / `descriptionChanged`，对应原仓库「只发改过的字段」；`applyTo(ZtPlaylist)` 只并回名称与简介（`ZtPlaylist` 没有 tags / 私密字段），这两项需调用方自行落库或用于决定封面首字。
- `PlaylistToolbar({Key? key, required int trackCount, VoidCallback? onSort, VoidCallback? onEdit, VoidCallback? onDelete, ValueChanged<bool>? onSelectMode, VoidCallback? onAddSongs, String sortLabel = '默认排序', bool selecting = false})` — StatefulWidget；`LayoutBuilder + Wrap`，窄屏自动换行不溢出。搜索框只做本地输入与清空，过滤由页面持有；传 null 的动作按钮不渲染，删除只在 `selecting` 时出现。
- `Future<String?> showPlaylistGroupPicker(BuildContext context, {String current = '未分组'})` — 底部面板单选演示分组（未分组/通勤/夜晚/学习/运动/工作/助眠），返回分组名，点遮罩返回 null；列表来自静态 `_demoGroups`，与 `PlaylistGroupsManager` 的内存列表不互通，接入时换成同一个分组数据源。
- `PlaylistGroupsManager({Key? key})` — StatefulWidget 卡片；对照 `PlaylistGroupsSettings.svelte`：分组名 + 歌单数、新建输入行、重命名内联编辑、两步删除（先「删除」再「确认删除」），重名/空名给行内错误。状态仅存内存，不落存储。

建议接入点（本实验不代改）：`pages/playlist_page.dart` 顶部 `SectionHeader('歌曲 N 首')` 之前插 `PlaylistToolbar(trackCount: tracks.length, ...)`，排序走已有 `showPlaylistSortSheet`，编辑走 `showPlaylistEditDialog(context, playlist: playlist)`；`features/playlist/playlist_action_sheet.dart` 的「重命名」可替换为该弹窗；分组入口在 `PlaylistToolbar` 的编辑项旁加一行 `showPlaylistGroupPicker`，`PlaylistGroupsManager` 放 `features/settings/advanced_settings_page.dart` 的「歌单分组」说明块内。
