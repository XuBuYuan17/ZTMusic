# SearchOverlay 搜索浮层

对齐 Tauri 版 `SearchOverlay.svelte` 的搜索浮层：从任意页面呼出，桌面为居中卡片（顶部对齐 + 半透明毛玻璃），手持端为全屏。输入为空显示搜索发现，输入时本地过滤 `ztTracks`（歌名/歌手/专辑）实时出 `TrackTile`，回车切到完整搜索页。关闭：点遮罩 / Esc / 取消。

## 公开 API

- `Future<void> showSearchOverlay(BuildContext context, {bool isMobile = false})` — 用 `showGeneralDialog` 展示浮层（透明遮罩、淡入 + 缩放/上移动画，`ZtMotion` 时长并尊重减少动态）。
- `class SearchOverlay extends ConsumerStatefulWidget` — `const SearchOverlay({super.key, this.isMobile = false, this.onClose})`；`onClose` 为关闭回调，浮层关闭时触发（点遮罩关闭由路由 pop 完成，不走 `onClose`）。

## 建议接入点（本实验壳暂未接线，需自行改宿主文件）

- 桌面：`shell/desktop_sidebar.dart` 的「搜索」项，或全局快捷键（如 Cmd/Ctrl+K）调 `showSearchOverlay(context)`。
- 手持端：`shell/mobile_chrome.dart` 的 `MobileBottomNav` 搜索项，或顶栏搜索图标调 `showSearchOverlay(context, isMobile: true)`。

## 注意

回车仅切换 `activeViewProvider = ZtView.search`，不会把当前输入词带进 `SearchPage`（其输入框状态独立，接入时可加初始 query 参数）。
