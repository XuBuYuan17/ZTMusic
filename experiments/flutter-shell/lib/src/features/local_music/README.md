# local_music 功能层

- `LocalTrackRow({Key? key, required ZtTrack track})` — `ConsumerWidget`，本地曲目行：`CoverArt` 封面占位 + 本机角标 + 「本机」标签 + 歌手 · 专辑 + 时长 + 当前播放高亮，点击 `ref.read(playerProvider.notifier).playTrack(track)`。行尾 `Icons.more_horiz` 与 `TrackTile` 保持一致，暂未挂菜单。
- `WebDavPanel({Key? key})` — `StatefulWidget`，`SettingsCard` 卡片：服务器地址 / 用户名 / 密码（可显隐）/ 远端路径四个输入框，地址·用户名·密码为空时在该框下方提示且「连接」禁用；点击后 loading 1.2 秒，地址以 `http(s)://` 开头 → 「连接成功（演示）」，否则提示失败；已连接时展示状态胶囊 + 主机名，提供「浏览目录」「断开连接」。凭据只存在 State，不落盘、不发请求。
- `LocalMusicContent({Key? key, bool isMobile = false})` — `StatelessWidget`，本地音乐页正文（自带 `ListView`，不含 Scaffold）：页头 → 导入入口（选择音频文件 / 连接 WebDAV，后者就地展开 `WebDavPanel`）→ 4 条演示曲目 + 批量管理占位 → 空态与接入说明。

建议接入点（本目录未改动任何既有文件）：
- 把 `pages/local_music_page.dart` 的 build 换成 `return LocalMusicContent(isMobile: isMobile);`；该签名没有 `onBack`，需要返回按钮时给 `LocalMusicContent` 增补 `onBack` 透传到内部 `ZtPageTitle`，或在页面层保留原标题行。
- 演示列表来自 `ztRecentTracks.take(4)`，接真实曲库后改为监听 `LocalMusicStore`；本机与 WebDAV 都为空时切回原页面的「还没有本地音乐」空态卡片。
- 「播放全部」需要 `PlayerController.playQueue`，「浏览目录」需要原生 WebDAV PROPFIND，二者当前以文字说明占位。
