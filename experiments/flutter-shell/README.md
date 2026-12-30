# 哲听 Flutter 实验壳（`experiment/flutter-ui`）

验证「Flutter（Dart UI，Windows + Android 共用一套）+ Rust 核心通过 FFI 调用」这条替代 Tauri/WebView 的路线。**当前处于 UI 先行阶段**：界面骨架与主要页面已用演示数据搭出，播放、网络、数据库尚未接入。设计决策见 [docs/architecture-decisions.md](docs/architecture-decisions.md)。

## 目录

```
experiments/flutter-shell/
├── pubspec.yaml              # flutter + ffi + flutter_riverpod
├── lib/
│   ├── main.dart             # ProviderScope + ZtExperimentApp
│   └── src/
│       ├── app.dart          # MaterialApp，深/浅主题
│       ├── theme/            # tokens.dart（取 Tauri 版 app.css 的颜色/布局规则）、app_theme.dart
│       ├── models/           # ZtTrack / ZtPlaylist 等
│       ├── data/mock_data.dart   # 演示数据（UI 阶段占位，后续逐块替换为真实数据源）
│       ├── state/providers.dart  # Riverpod：主题、当前视图、模拟播放队列
│       ├── shell/            # app_shell（PC/手持两套外壳）、desktop_sidebar、player_bar、mobile_chrome
│       ├── pages/            # library / explore / search / recent / local_music / messages / settings / about / playlist / player
│       ├── widgets/          # cover_art、section_header、track_tile、page_title、aurora_background、glass_panel、lyric_view
│       └── native/zt_core.dart   # dart:ffi 绑定（动态库缺失时降级）
├── rust/zt_core/             # Rust 核心 FFI（cdylib），零第三方依赖
├── test/widget_test.dart     # widget 冒烟测试
└── docs/architecture-decisions.md
```

`windows/`、`android/` 平台工程不入库，由 CI 里的 `flutter create --platforms=... .` 现场生成。

## 当前界面范围（演示数据）

- **PC 外壳**（宽 > 高）：可折叠侧栏 + 底部播放条 + 全屏播放页（极光背景 / 毛玻璃控制栏 / 滚动歌词）。
- **手持端外壳**（Android 或 竖屏窗口）：底部四标签（发现 / 搜索 / 资料库 / 设置）+ 迷你播放条。
- **页面**：资料库（个人卡片、扇形私人歌单、最近播放、歌单网格）、歌单详情、发现（今日私藏、专属歌单、新歌速递）、搜索（本地过滤演示曲目、热榜、探索音乐分类）、最近播放、本地音乐空态、通知、设置（主题切换 + Rust 内核 FFI 检测）、关于。
- **Rust 核 `zt_core`**：C ABI 导出 `zt_core_abi_version` / `zt_core_version` / `zt_core_string_free` / `zt_core_host_allowed`（与 `src-tauri/src/api.rs` 的网易云白名单一致，含单元测试）。

## 构建（全部交给 GitHub，不在本机装工具链）

推送到 `experiment/flutter-ui` 自动触发 `.github/workflows/flutter-experiment.yml`（`workflow_dispatch` 要等工作流进默认分支后才可用）：

```bash
gh run list --workflow=flutter-experiment.yml
gh run download <runId> -D ./artifacts
```

- Windows job：`cargo test` → `flutter create --platforms=windows` → `flutter analyze --no-fatal-infos` → `flutter test` → `flutter build windows` → 复制 `zt_core.dll` → 上传 `zt-flutter-exp-windows`
- Android job：`cargo-ndk` 编三 ABI `.so` → `flutter build apk --release` → 上传 `zt-flutter-exp-android-apk`（debug 签名，仅测试安装）

## 本机验证范围（如实）

本机不装 Flutter/Dart/SDK：Dart 侧只靠 CI 的 `flutter analyze` / `flutter test` / 两端编译验证；本地可以用 `cargo fmt --check` / `cargo check` 验 Rust 核。

## 下一步

1. UI：对照 Tauri 版补齐剩余视图（播放队列、歌词匹配、评论/消息详情、设置子页、搜索子页、发现更多模块、移动端播放页手势）。
2. M1 网络：把 `src-tauri/src/api.rs` 的 `api_request` 代理搬进 `zt_core`，Dart 侧 ApiClient 替换 mock 数据。
3. M2 播放：media_kit 双实例预加载 + 移植 `url-resolver` / `fallback`。
4. M3 起：rusqlite 数据层、桌面系统集成（SMTC/托盘/媒体键）、Android Media3 插件移植（同等功能）、PocketBase 同步。
