# features/details — 歌手页 / 专辑详情页（UI 先行，演示数据自备）

- `ArtistDetailPage({super.key, bool isMobile = false, VoidCallback? onBack})` — `ConsumerStatefulWidget`；编辑式头图（圆形渐变封面 + 「歌手」身份标签 + 别名 + 粉丝/单曲/专辑统计）、播放热门歌曲 / 关注（本地切换）、分段标签「单曲 / 专辑 / 简介」；单曲用 `TrackTile` 播 `playerProvider`，专辑网格点击进入提示「专辑详情（演示）」，简介可展开收起。
- `AlbumDetailPage({super.key, bool isMobile = false, VoidCallback? onBack})` — `ConsumerWidget`；头图（封面 + ALBUM 标记 + 标题 + 歌手 / 发行日期 / 曲目数 / 时长）+ 播放全部 / 收藏（`_FavoritePill` 本地切换）+ 标签「曲目列表 / 简介」。
- 两个页面都返回裸 `ListView`（同 `pages/playlist_page.dart`、`pages/liked_page.dart`），背景与滚动容器由外壳提供。
- 建议接入：`state/providers.dart` 的 `ZtView` 增 `artist` / `album` 两个视图，`shell/app_shell.dart` 按 `openedArtistProvider` / `openedAlbumProvider`（待新增）渲染本页并接 `onBack`；或桌面端走路由 `push(MaterialPageRoute(builder: (context) => Scaffold(body: AlbumDetailPage(onBack: () => Navigator.pop(context)))))`。
- 依赖：`flutter_riverpod`、`models/`、`state/providers.dart`、`theme/`、`widgets/`（CoverArt / ZtPressable / SectionHeader / TrackTile）；未改动任何已有文件，未新增依赖。
