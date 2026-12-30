# features/player — 播放器增强 UI（占位，不接真实音频/内核）

- `queue_panel.dart`：`Future<void> showQueuePanel(BuildContext context)` 底部弹出播放队列（毛玻璃功能层，最高 70% 屏高）；`QueuePanel` 读 `playerProvider`，高亮当前曲目（accent + 小图标），点行 `playTrack`，空队列有占位文案。接入：`player_page.dart` 右上队列图标、`player_bar.dart` 的 `Icons.queue_music`。
- `player_more_menu.dart`：`Future<void> showPlayerMoreMenu(BuildContext context)` 底部弹出「更多」菜单（最高 85% 屏高）；`PlayerMoreMenu` 在本地维护音质/音效/播放速度/定时关闭/输出设备的选择态，以及添加到歌单、歌曲信息展开。接入：`player_page.dart` 右上 `Icons.more_horiz`。
- `lyric_match_panel.dart`：`LyricMatchPanel({super.key})`（`ConsumerStatefulWidget`，自带 20px 水平内边距与透明 Material），搜索框 + 5 条演示歌词版本，点「匹配」本地变为「已应用」。接入：播放页次级面板，或自定义 bottom sheet 内（外层包 `GlassPanel`，并按 `MediaQuery.viewInsetsOf` 留出键盘高度）。
- `player_extras.dart`：`ZtVolumeSlider({Key? key, double initialValue = 0.7, ValueChanged<double>? onChanged, String semanticLabel = '音量', Color? activeColor})`，本地状态细滑条，拖拽直接跟随指针、按下圆点轻微放大；需放在有界宽度容器（`Expanded` / `SizedBox`）内。接入：`player_bar.dart` 音量图标旁或播放页音量弹层。
- 演示数据（歌词候选）为文件内 private 常量；未改 `providers.dart` / `player_page.dart` / `pubspec.yaml` 等任何其他文件，未新增依赖。
