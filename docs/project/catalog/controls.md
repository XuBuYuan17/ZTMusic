# 控件与手势清单（UI）

> v0 先覆盖播放链路、侧栏/移动壳；其余页面按钮待补。**按钮必须有 aria-label；点击调用与测试归属写在同一行。**

## 播放链路（OVERLAY-player / 底栏）

| ID | 控件 | 位置 | 动作/绑定 | 备注 |
|---|---|---|---|---|
| UI-bar-prev | 上一首 | `PlayerBar.svelte` | `player.prev()` | 桌面迷你条 |
| UI-bar-next | 下一首 | `PlayerBar.svelte` | `player.next()` | |
| UI-bar-like | 喜欢 | `PlayerBar.svelte` | `like.toggle()` | `aria-pressed` 仅网易云曲目 |
| UI-bar-volume | 展开/收起音量 | `PlayerBar.svelte` | 切换 `showVolume`；range 调 `player.setVolume` | 键盘 Esc 关闭 |
| UI-bar-open | 打开沉浸播放 | `PlayerBar.svelte` | `onOpenSheet()` | 移动端由 `MobileMiniPlayer` 上拉手势替代 |
| UI-bar-queue | 队列 | `PlayerBar.svelte` | `onToggleQueue()` | |
| UI-player-mode | 播放模式切换 | `PlaybackControls.svelte` | `player.setMode(cycleMode)` | list→repeat→shuffle |
| UI-player-prev | 上一首 | `PlaybackControls.svelte` | `player.prev()` | 沉浸页 |
| UI-player-playpause | 播放/暂停/重试/取消等待 | `PlaybackControls.svelte` | `player.togglePlay()` / `player.retryPlayback()` | aria-label 随状态变化 |
| UI-player-next | 下一首 | `PlaybackControls.svelte` | `player.next()` | |
| UI-player-queue | 播放列表 | `PlaybackControls.svelte` | `onqueue()` | |
| UI-progress | 播放进度条 | `ProgressBar.svelte` | 指针/键盘 seek → `player.seek(t)` | `role=slider`，rAF 本地插值 |
| UI-progress-time | 剩余/总时长切换 | `ProgressBar.svelte` | `toggleTime()` | 读设置 `player_show_remaining` |
| UI-lyrics-line | 歌词行 | `PlayerLyrics.svelte` | 点击 → `jumpToLine` → `player.seek` | 拖动/滚轮手动浏览见 FLOW-playback |
| UI-mobile-lyrics-entry | “词”入口 | `apps/mobile/src/components/AppleMusicPlayer.svelte` | 轻点切歌词，长按开歌词设置 | 长按 450ms |
| UI-mobile-cover | 移动封面 | `PlayerCore.svelte` | 点击切歌词；`playerSurfaceGesture` 横向切歌 | `$responsive.isMobile` 下启用横向手势 |
| UI-mobile-dismiss | 移动收起把手 | `apps/mobile/src/components/MobilePlayerSurface.svelte` | 下滑关闭；`playerSurfaceGesture` | 触摸显示把手 |
| UI-more-menu | 更多菜单 | `AppleMusicPlayer` / `PCPlayer` / `PlayerMoreMenu` | 打开 `PlayerMoreMenu` 二级动作 | 菜单项待逐条登记 |
| UI-sidebar-toggle | 侧栏收起/展开 | `Sidebar.svelte` | `collapsed = !collapsed` | 桌面；宽度过渡 + 标签淡出 |
| UI-sidebar-nav-* | 侧栏导航项 | `Sidebar.svelte` | `nav(view)` → `router.handleNav` | 对应 PAGE-* |
| UI-sidebar-theme | 切换主题 | `Sidebar.svelte` | `onToggleTheme` | |
| UI-sidebar-logout | 退出登录 | `Sidebar.svelte` | 弹确认框 → `auth.logout()` | ConfirmDialog |
| UI-mobile-tab-* | 移动底部主导航 | `apps/mobile/src/components/MobileApp.svelte` | `handleNav(item.id)` | 可配置，最多 4（`mobile-dock.ts`） |
| UI-mobile-pagebar-back | 移动页面返回 | `MobilePageBar` / `BackButton` | `router.requestBack()` | 详情页 |
| UI-mobile-quickmenu | 移动快捷菜单入口 | `apps/mobile/src/components/MobileApp.svelte` | `openQuickMenu()` | 页面标题打开 |

## 待补

- 各页面（资料库/发现/搜索/歌单/艺人/设置/通知/本地音乐/云盘）的按钮、菜单项、输入框、手势；
- `PlayerMoreMenu` 菜单项逐条 ID；`SongContextMenu` 行菜单；批量操作与快捷键。
