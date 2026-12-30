# 哲听 Flutter 实验壳（`experiment/flutter-ui`）

对照原仓库 `main`（Tauri 2 + Svelte 5 版）一比一迁移到 **Flutter（Dart UI，Windows + Android）+ Riverpod + Rust 核心（C ABI JSON FFI）+ Android 原生插件** 的实验分支。设计决策见 [docs/architecture-decisions.md](docs/architecture-decisions.md)。

当前状态：**UI 全部页面完成（演示数据）；M1 网络 / M2 纯逻辑 / M3 数据库 / M4 媒体会话 / 同步 / WebDAV / B 站纯逻辑的 Rust+Dart 层已落地并有测试；Android 原生插件已编译通过**。真实播放器接线（Dart 播放状态 → 原生/后端）与双设备真实同步尚未做。

## 目录

```
experiments/flutter-shell/
├── pubspec.yaml              # flutter + ffi + flutter_riverpod + zt_player(path)
├── lib/src/
│   ├── app.dart / shell/     # 双外壳、启动动画门、键盘快捷键、Ctrl+K 搜索浮层
│   ├── theme/                # tokens（取自 app.css）、motion（apple-design 动效常量）
│   ├── models/ data/ state/  # ZtTrack/ZtPlaylist、演示数据、Riverpod（主题/视图/播放器/音量）
│   ├── pages/                # library/explore/search/recent/liked/cloud/disk/daily/listening/settings/about/playlist/player/local_music/messages
│   ├── features/             # auth/explore/search/player/playlist/settings/diagnostics/social/sync/local_music/startup/details/messages/song_menu
│   ├── api/                  # M1 Dart 传输层：ApiTransport / CookieJar / ApiCache
│   ├── player/               # M2 纯逻辑：FallbackMachine / QueueController / UrlResolver
│   └── native/zt_core.dart   # Rust 核 FFI 门面（api/db/db_invoke/webdav/sync/media/pending/nagi/bili + 能力探测）
├── rust/zt_core/             # Rust 核心（cdylib）：api / db(schema,prefs,accounts,library,outbox,track_uid,ffi) / webdav / sync / native_media / pending_action / nagi_bridge / bilibili
├── packages/zt_player/       # Android Flutter 插件：16 个 Kotlin 类移植 + MethodChannel/EventChannel
├── test/                     # widget_test、pages_test、components_test、api_transport_test、player_fallback_test
└── docs/architecture-decisions.md
```

## 已落地模块（对照 origin/main）

- **界面**：双外壳（宽 > 高走 PC / Android 竖屏走手持端）、全部主要视图、全部设置分类子页（外观/播放/音源/同步/通用/数据/高级/Android/关于）、发现/搜索/歌单/播放页/队列面板/歌词匹配/次级面板/快捷菜单/诊断页/启动动画/壁纸层/social/配对等；apple-design 约定（`ZtPressable`、`ZtMotion`、尊重减少动态效果）。
- **M1 网络**：`rust/zt_core/src/api.rs`（`zt_core_api_request`）+ `lib/src/api/api_transport.dart`（CookieJar/ApiCache、`fallback_body` 非 JSON 判失败、TTL 表、cookie 隔离键，28 单测）；WebDAV（`webdav.rs`）。
- **M2 播放逻辑**：`lib/src/player/{fallback,queue,url_resolver}.dart`（44 单测）；真实音频引擎接入待做。
- **M3 数据库**：`rust/zt_core/src/db*`（schema v4 逐字搬迁、prefs、accounts argon2、library、outbox、track_uid、`zt_core_db_invoke` 28 方法）；Dart `ZtCore.dbOpen/dbPrefs*/dbInvoke`。
- **M4 媒体/同步/B站**：`native_media.rs`、`pending_action.rs`、`nagi_bridge.rs`、`sync.rs`（PocketBase 推拉）、`bilibili.rs`（WBI 签名/BV 解析/响应映射/表单，35 方法分发）及对应 Dart 绑定。
- **Android 原生**：`packages/zt_player` 插件包——`PlaybackService`(Media3)、`LyricsOverlayService`、`BluetoothLyricsPublisher`、`StreamResolver`、`ListeningJournal`、`NativeLyricsRepository`、`NativeListeningSync`、`AndroidSystemAdapter`、`NativePlaybackStore`、`NativeLyricTimeline`、`Loudness` 等逐行移植；`ZtPlayerPlugin` MethodChannel（getVersion/lyricLookup/loudness/playbackSnapshot/systemCapabilities/streamResolverProbe/listeningJournal/diagnosticsStatus/prepare/play/pause/seek/stop/getState）+ EventChannel 状态流；Dart 门面 `ZtPlayer`。
- **测试**：CI `flutter test` 共 110+ 用例（API 28、M2 44、页面 6、组件 32、widget 4）；Rust `cargo test` 228 用例（本地 windows-gnu 实测）。

## 构建（全部交给 GitHub，不在本机装工具链）

推送到 `experiment/flutter-ui` 自动触发 `.github/workflows/flutter-experiment.yml`：

- Windows job：`cargo test/build --release`（zt_core）→ `flutter create --platforms=windows` → `flutter analyze --no-fatal-infos` → `flutter test` → `flutter build windows` → 复制 `zt_core.dll` → 上传 `zt-flutter-exp-windows`
- Android job：`cargo-ndk` 三 ABI → `flutter create --platforms=android` → `flutter build apk --release`（含 `packages/zt_player` 插件与 Media3）→ 上传 `zt-flutter-exp-android-apk`

```bash
gh run list --branch experiment/flutter-ui --limit 3
gh run download <runId> -D ./artifacts
```

## 本机验证范围（如实）

本机没有 Flutter/Dart/Android SDK，Dart 侧与 Android 插件只能靠 CI 的 `flutter analyze`/`flutter test`/两端打包验证；Rust 侧可用 windows-gnu 工具链 + MSYS2 gcc 本地 `cargo test --offline` 与 `cargo fmt --check`（见 `rust/zt_core`）。

## 下一步

1. 真实播放：把 `PlaybackService`（Android）/ 桌面音频引擎接到 Dart `PlayerController` 与 `ZtCore` 媒体会话/待取动作。
2. 真实数据：`ncm` 端点表 + `musicService` 映射接到 `ApiTransport`；SQLite 状态层替换演示数据。
3. 同步：Dart 侧登录后 `syncSetSession` + `syncFlush` 的调度与冲突 UI；双设备收敛验证。
4. Android 剩余：`switchSource`/`volume`/`overlay`/`bluetoothLyrics` 等桥接方法、`PlaybackStartupProbe`、宿主 Activity `ZtStartupHost`。
5. B 站：网络命令（二维码登录/搜索/收藏夹/播放地址解析）与 `sources/*`、`bili_audio` 代理。
