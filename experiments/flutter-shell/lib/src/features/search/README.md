# features/search — 搜索页增强组件（search_extras.dart）

- `SearchSuggestionPanel({Key? key, ValueChanged<String>? onSelect, List<String> history = 演示数据, List<String> hotSearches = 演示数据, String title = '搜索发现'})` — 搜索历史胶囊（可本地清空、点选后自动记入）+ 热门搜索胶囊；点选回调词文本。
- `SearchBestMatchCard({Key? key, required ZtTrack track, VoidCallback? onPlay})` — 最佳匹配大卡片：封面渐变底、封面、标题、歌手·专辑、「立即播放」按钮；`onPlay` 为空时默认 `playerProvider.playTrack(track)`。
- `SearchCollectionsSection({Key? key, List<ZtPlaylist> playlists = const [], ValueChanged<ZtPlaylist>? onOpen, String title = '相关结果'})` — 歌单 / 专辑 / 歌手分组小卡片；`playlists` 为空用内置演示歌单；`onOpen` 为空时默认写入 `openedPlaylistProvider`；专辑/歌手点击播放演示曲目。
- `SearchCategoryChips({Key? key, List<String> labels = 演示数据, int initialIndex = 0, ValueChanged<int>? onSelected})` — 单选胶囊分类条，选中态用 accent 强调。
- 接入：`SearchPage` 输入为空时，把 `SearchSuggestionPanel(onSelect: _search)` 放在搜索框下方替换现有热榜/分类区；有结果时在 `TrackTile` 列表前插入 `SearchCategoryChips`，再放 `SearchBestMatchCard(track: results.first)` 与 `SearchCollectionsSection(...)`。
