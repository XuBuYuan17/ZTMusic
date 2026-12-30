# 播放页次级面板 + 手持端快捷菜单（实验壳，本地演示态）

- `Future<void> showPlayerSecondarySheet(BuildContext context)` — 底部弹出播放页次级面板：透明背景 + 自绘圆角毛玻璃，宽屏居中 `maxWidth: 560`，最高 82% 屏高，进出场用 `sheetAnimationStyle: AnimationStyle(...)` 且时长过 `ZtMotion.effective`（尊重「减少动态效果」）。
- `class PlayerSecondarySheet extends StatefulWidget` / `const PlayerSecondarySheet({super.key})` — 面板正文，可单独嵌进测试或别处（自带圆角底，需有界宽度）。三段本地切换：歌词（对齐、字号、双语对照、时间轴偏移 -2~2s 与 ±0.1/±0.5s 快捷微调、桌面歌词开关 + 样式预览/锁定位置/点击穿透/透明度）、音效（启用均衡器、5 个预设、低/中/高 3 段 -6~+6 dB、恢复预设默认、音量均衡、空间音频）、播放（顺序播放/单曲循环/随机播放、淡入淡出及渐变时长、无缝播放、后台继续播放）。全部是 `State` 私有字段，弹层关闭即回到初始值，不写 provider。
- `Future<void> showMobileQuickMenu(BuildContext context)` — 底部弹出手持端快捷菜单（同套样式，最高 80% 屏高），内部已接好 `onClose` 收起弹层。
- `class MobileQuickMenu extends ConsumerWidget` / `const MobileQuickMenu({super.key, this.onNavigate, this.onClose})` — 账号块 + 明暗切换 / 设置 + 「更多页面」4 列网格。给了 `onNavigate(String id)` 就只回调并收起；否则默认写 `activeViewProvider` 并清空 `openedPlaylistProvider` / `openedChatProvider`。id：`cloud` `liked` `dailyHistory` `listeningStats` `localMusic` `recent` `messages` `about` `settings`；未传 `onClose` 时回退为 `Navigator.pop`。
- 接入建议：`pages/player_page.dart` 顶部工具条在 `Icons.subtitles_outlined` 左边加一个 `Icons.tune` 调 `showPlayerSecondarySheet(context)`（次级面板，与右上「更多」并列）；手持端入口放 `shell/mobile_chrome.dart` 的 MiniPlayer 尾部图标或资料库页头像处调 `showMobileQuickMenu(context)`；桌面侧栏若想少一层弹层，可直接嵌 `MobileQuickMenu(onNavigate: ..., onClose: ...)`。
- 未改动任何已有文件，未新增 pub 依赖。
