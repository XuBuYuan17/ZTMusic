# 页面清单（PAGE）

> v0：覆盖 `router.activeView` 的已知视图，桌面与移动入口按现状登记；详细按钮见 [controls.md](controls.md)。基线 DEV `8d857cb9`。

| ID | view 名 | 类型 | 桌面组件/宿主 | 移动组件/宿主 | 入口 | 备注 |
|---|---|---|---|---|---|---|
| PAGE-explore | `explore` | 顶层 | `pages/pc/Explore.svelte`（DesktopPageHost） | `ExplorePage`（MobileApp / 底栏可配置） | 侧栏 / 移动底栏 / 快捷菜单 | |
| PAGE-library | `library` | 顶层 | `pages/pc/Library.svelte` | `LibraryPage`（MobileApp） | 侧栏 / 移动底栏 | 未登录有访客态 |
| PAGE-search | `search` | 顶层 | `pages/SearchPage.svelte` | 同组件（MobileApp 独立挂载） | 侧栏 / 底栏 / 搜索浮层 | 全局搜索浮层另见 `SearchOverlay` |
| PAGE-recent | `recent` | 顶层(桌面)/详情(移动) | `pages/pc/Recent.svelte` | MobileApp `page.view === 'recent'` | 侧栏 / 最近播放入口 | 移动端无头封面流 |
| PAGE-localMusic | `localMusic` | 顶层 | `pages/LocalMusicPage.svelte` | 同组件 | 侧栏 / 底栏 / 快捷菜单 | |
| PAGE-messages | `messages` | 顶层 | `pages/pc/Messages.svelte` | MobileApp `page.view === 'messages'` | 侧栏（带未读徽标）/ 快捷菜单 | |
| PAGE-settings | `settings` + `settings-*` | 顶层 | `pages/Settings.svelte` | 同组件 | 侧栏 / 底栏（常驻）/ 快捷菜单 | 分类见 `pages/settings-navigation.ts` |
| PAGE-about | `about` | 顶层 | `pages/AboutPage.svelte` | MobileApp `page.view === 'about'` | 侧栏 / 快捷菜单 | |
| PAGE-playlist | `playlist`（含 `id`） | 二级 | `pages/PlaylistPage.svelte` | 同组件（详情 sheet） | 各页歌单/推荐点击 | 推荐流与专辑/歌单复用 |
| PAGE-album | `album`（含 `id`） | 二级 | `pages/PlaylistPage.svelte`（detailType 专辑） | 同组件 | 专辑点击 | |
| PAGE-recommendation | `recommendation`（含 `key`） | 二级 | `pages/PlaylistPage.svelte`（recommendation） | 同组件 | 发现页 | |
| PAGE-artist | `artist`（含 `id`） | 二级 | `pages/ArtistPage.svelte` | 同组件 | 歌手名点击 | |
| PAGE-dailyHistory | `dailyHistory` | 二级 | `pages/pc/DailyHistory.svelte` | `DailyHistoryPage` | 每日推荐历史 | |
| PAGE-cloud | `cloud` | 二级 | `pages/pc/CloudDisk.svelte` | MobileApp `page.view === 'cloud'` | 资料库/设置 | |
| PAGE-liked | `liked` | 二级 | `pages/pc/Liked.svelte` | MobileApp `page.view === 'liked'` | 资料库 | |
| PAGE-listeningStats | `listeningStats` | 二级 | `pages/pc/ListeningReport.svelte` | MobileApp | 资料库/统计入口 | |
| PAGE-home | `home` | 兼容别名 | `pages/pc/Home.svelte`（路由归一） | 归到 library | 旧入口 | `router.handleNav` 会把 home/profile 归到 library |

## 浮层/表面（非 view，但有独立 UI）

| ID | 内容 | 实现 |
|---|---|---|
| OVERLAY-player | 沉浸播放页（PC 变形层 / 移动全屏 surface） | `PlayerSurface.svelte` → `PlayerMorph` / `MobilePlayerSurface` → `PCPlayer` / `AppleMusicPlayer` → `PlayerCore` |
| OVERLAY-queue | 播放队列面板 | `QueuePanel.svelte` |
| OVERLAY-search | 全局搜索浮层 | `SearchOverlay.svelte` |
| OVERLAY-login | 登录浮层 | `LoginOverlay.svelte` |
| OVERLAY-follow | 关注/私信提示 | `FollowDialog.svelte` |
| OVERLAY-quickmenu | 移动快捷菜单 | `MobileQuickMenu.svelte` |
| OVERLAY-secondary | 播放器二级面板（音质/歌词/评论/相似等） | `PlayerSecondarySheet.svelte` |

> 待补：每页的 store 依赖、空/错误状态、移动端是否常驻 DOM、可用的返回路径。
