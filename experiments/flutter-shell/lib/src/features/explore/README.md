# features/explore — 发现页模块（discover_modules.dart）

- `RecommendedPlaylistsModule({Key? key, ValueChanged<ZtPlaylist>? onOpen, String title = '推荐歌单'})` — 推荐歌单横向卡片（5 个演示歌单）；未传 `onOpen` 时默认把歌单写入 `openedPlaylistProvider`。
- `NewAlbumsModule({Key? key, String title = '新碟上架'})` — 新碟横向卡片，点击用 `playerProvider.playTrack` 播放对应演示曲目。
- `ToplistsModule({Key? key, String title = '排行榜'})` — 4 个榜单、每榜前 3 首，点击行播放并高亮当前曲目；宽屏自适应 1/2/4 列。
- `WeeklyListenModule({Key? key, String title = '本周收听'})` — 本周收听统计卡片：小时数、天数、纯 `Container` 迷你柱状图（带进场动画，尊重减少动态效果）。
- 每个模块自带 `SectionHeader` 与左对齐内容，直接作为 `ExplorePage` 的 `ListView` 子项插入，模块之间用 `SizedBox(height: 20)` 留白。
- 建议位置：`专属歌单` 之后放 `RecommendedPlaylistsModule` / `WeeklyListenModule`，`新歌速递` 之后放 `NewAlbumsModule`、`ToplistsModule`。
- 依赖：`flutter_riverpod`、`models/models.dart`、`state/providers.dart`、`theme/tokens.dart`、`theme/motion.dart`、`widgets/`（CoverArt / ZtPressable / SectionHeader）。
