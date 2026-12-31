# features/explore — 发现页模块（discover_modules / editorial_cards / explore_hero / song_radio）

- `RecommendedPlaylistsModule({super.key, ValueChanged<ZtPlaylist>? onOpen, String title = '推荐歌单', List<ZtPlaylist> playlists = const []})`（`ConsumerWidget`）— 推荐歌单横向卡片；`playlists` 传真实 feed 结果，为空时回退 5 个演示歌单。未传 `onOpen` 时默认把歌单写入 `openedPlaylistProvider`。
- `NewAlbumsModule({super.key, String title = '新碟上架'})`（`ConsumerWidget`）— 新碟横向卡片，点击用 `playerProvider.playTrack` 播放对应演示曲目。
- `ToplistsModule({super.key, String title = '排行榜'})`（`ConsumerWidget`）— 4 个榜单、每榜前 3 首，点击行播放并高亮当前曲目；宽屏自适应 1/2/4 列。
- `WeeklyListenModule({super.key, String title = '本周收听'})`（`ConsumerWidget`）— 本周收听统计卡片：小时数、天数、纯 `Container` 迷你柱状图（带进场动画，尊重减少动态效果）。
- `editorial_cards.dart`：`ZtDiscoverySlot`（卡位元数据，kicker 不随歌单变化）+ `ZtEditorialCard`（4:5 编辑感大图卡，悬停浮出播放钮，`onTap` / `onPlay` 都由页面传）+ `ZtPillButton`，用于「专属歌单」四个卡位。
- `explore_hero.dart`：`ZtBanner` / `ztExploreBanners` / `ZtBannerCarousel`（全宽轮播 banner + 右下角轮播点与暂停钮）；banner 仍是编辑内容占位，未接 `banner()` 接口。
- `song_radio.dart`：`ZtSongRadioModule({required String title, required List<ZtTrack> songs, required ValueChanged<ZtTrack> onPlayTrack, Widget? footer, int batchSize = 6})`（`StatefulWidget`）—「多元旋律之旅」3 列小封面网格，右上「播放全部 / 换一批」按批切换，`footer` 用于放回退提示。
- 每个模块自带 `SectionHeader` 与左对齐内容，直接作为 `ExplorePage` 的 `ListView` 子项插入（页面层用 `SizedBox(height: 26)` 留白）。
- 接入现状：`pages/explore_page.dart` 已按 `报头 → ZtBannerCarousel → 专属歌单 → ZtSongRadioModule → 分栏 → RecommendedPlaylistsModule → WeeklyListenModule → SocialPreviewSection → NewAlbumsModule → ToplistsModule` 排布，真实数据走 `feedProvider`（`personalized` 填专属歌单与推荐歌单、`recommendSongs` 填旋律之旅），失败回退演示并给小字提示。
- 依赖：`flutter_riverpod`、`models/models.dart`、`state/providers.dart`、`theme/tokens.dart`、`theme/motion.dart`、`widgets/`（CoverArt / ZtPressable / SectionHeader）。
