# 哲听 Flutter 实验壳（`experiment/flutter-ui`）

验证「Flutter（Dart UI，Windows + Android 共用一套）+ Rust 核心通过 FFI 调用」这条替代 Tauri/WebView 的路线。**只是可行性原型**：目前有界面骨架和 FFI 链路，没有真实播放、网易云请求、数据库和同步。

## 目录

```
experiments/flutter-shell/
├── pubspec.yaml           # Dart 依赖（flutter + ffi）
├── lib/
│   ├── main.dart
│   └── src/
│       ├── app.dart       # 底部三标签壳：播放 / 资料库 / 设置
│       ├── native/zt_core.dart   # dart:ffi 绑定（库缺失时降级为纯界面）
│       ├── screens/       # player / library / settings 原型页
│       └── widgets/       # 极光背景、毛玻璃面板、歌词滚动列表
├── rust/zt_core/          # Rust 核心 FFI（cdylib），零第三方依赖
└── test/widget_test.dart  # 两个 widget 冒烟测试
```

`windows/`、`android/` 平台工程不入库，由 CI 里的 `flutter create --platforms=... .` 现场生成。

## 已做什么

- **播放页原型**：3 个径向渐变的极光背景（`CustomPainter`，每帧无 blur）、毛玻璃控制栏（`BackdropFilter`，故意保留以对照 WebView 的开销）、滚动高亮歌词、进度条与播放/暂停（进度为 `AnimationController` 模拟的 4 分钟循环，无音频）。
- **资料库 / 设置**：占位列表；设置页调用 Rust 核并显示加载状态、ABI 版本、SSRF 白名单自检结果。
- **Rust 核 `zt_core`**：C ABI 导出 `zt_core_abi_version` / `zt_core_version` / `zt_core_string_free` / `zt_core_host_allowed`（与 `src-tauri/src/api.rs` 的网易云白名单一致，含单元测试）。
- **CI**：`.github/workflows/flutter-experiment.yml`，推送到 `experiment/flutter-ui` 即触发（`workflow_dispatch` 要等工作流进默认分支后才可用）。

## 怎么构建（全部交给 GitHub，不在本机装工具链）

```bash
# 推送到 experiment/flutter-ui 自动触发；或手动触发（合并后）
gh workflow run flutter-experiment.yml --ref experiment/flutter-ui \
  -f build_windows=true -f build_android=true
gh run download <runId> -D ./artifacts
```

- Windows 产物：`zt-flutter-exp-windows`（含 `zt_flutter_exp.exe` 与同目录 `zt_core.dll`）
- Android 产物：`zt-flutter-exp-android-apk`（debug 签名，仅测试安装）

## 本机验证范围（如实）

本机没有安装 Flutter/Dart 和 MSVC 链接器，因此 Dart 侧只做了人工检查，`flutter analyze` / `flutter test` 和两端编译都靠上面的 CI；本地能用 `cargo fmt --check` / `cargo check` 验 Rust 核（已跑）。

## 下一步（按优先级）

1. CI 跑通 Windows 与 Android 产物；Android 上验证 `libzt_core.so` 的 `DynamicLibrary.open`。
2. 把 `src-tauri/src/api.rs` 的 `api_request` 代理（SSRF 校验 + reqwest + cookie）搬到 `zt_core`，用 JSON 字符串过 FFI；Android 侧注意 TLS 后端（rustls 可免 OpenSSL）。
3. 播放引擎选型：Dart 侧 `just_audio` / `media_kit` 直接出声音，还是 Rust 侧解码输出；Android 对接 Media3 的前台服务。
4. SQLite：`drift`/`sqflite` 或 Rust `rusqlite`，替换 WebView 里的 SQLocal。
5. 性能对照：同一台 G14、2560×1600@120Hz、同一首歌词滚动，量 Windows 版 GPU/内存/冷启动，对比 WebView 基线（最小化 0%，可见播放 40–53% GPU）。
