# 哲听 Flutter 迁移：已定设计（ADR 摘要）

2026-12-31 与用户确认的决策。后续实现以此为准，变动需在此更新。

## 范围

- 目标形态：Flutter（Dart UI，一套代码覆盖 Windows + Android）+ Rust 核心经 FFI 调用，替代 Tauri/WebView。
- **Android 保留与 Tauri 版同等功能**（前台服务、通知、悬浮歌词、蓝牙歌词、听歌响度/听歌记录这些 Kotlin Media3 插件的活要移植，不是只做播放）。
- **放弃 Web 版**，不再维护浏览器运行时。
- **UI 先行**：先按现有 153 个 Svelte 组件与两套外壳把界面迁出来（演示数据），再按 M1–M6 接真实数据。

## 技术选型

| 项 | 决定 |
|---|---|
| FFI | 手写 C ABI + JSON 字符串（`zt_core_*` 导出），不用 flutter_rust_bridge；Dart 用 `dart:ffi` + `package:ffi` |
| 状态管理 | `flutter_riverpod`（2.x，不用代码生成） |
| 播放引擎 | 计划 `media_kit`（libmpv），双实例预加载；Android 后续接 Kotlin Media3 插件 |
| 数据库 | 计划 Rust `rusqlite`，取代 WebView 里的 SQLocal/IndexedDB |
| 网络 | 计划把 `src-tauri/src/api.rs` 整体搬进 `zt_core`（reqwest + rustls + cookie + SSRF 白名单） |
| 平台顺序 | Windows 先打通完整链路，Android 随后（UI 同步受益） |

## 外壳规则（对齐 Tauri 版）

- 布局：`utils/layout-mode.ts` 的 `shouldUseMobileLayout` —— Android 固定手持端；桌面 auto 模式下 **宽 > 高** 用 PC 外壳，否则手持端。Flutter 侧在 `theme/tokens.dart` 的 `shouldUseMobileLayout()` 复刻。
- PC 外壳：左侧栏（资料库：资料库/发现/搜索/最近播放/本地音乐/通知；设置：切换主题/设置/关于/退出登录）+ 底部 PlayerBar + 主内容区。
- 手持端外壳：底部四标签（发现/搜索/资料库/设置）+ 迷你播放条；二级页（最近播放/本地音乐/通知/关于/歌单详情）带返回回到资料库。
- 主题色取 `src/app.css`：深色 bg `#0a0a0a` / surface `#1a1a1a` / accent `#ff3b30`；浅色 bg `#d2d6df` / surface `#e7eaf0` / accent `#e60012`。见 `lib/src/theme/tokens.dart`。
- 全屏播放页：极光背景（CustomPainter，3 个径向渐变）+ 毛玻璃控制栏（`BackdropFilter`）+ 滚动歌词。

## 设计规范

- 界面实现与审查遵循 **apple-design skill**（用户 2026-12-31 指定，来源 https://github.com/MrRoam/apple-design-skill ，已安装到 `~/.claude/skills/apple-design`）。
- 落地要点：内容优先、层级靠间距与字重；按压即反馈、状态切换用可中断的弹簧动效（Flutter `SpringSimulation`/`AnimationController`），从克制无过冲起步；毛玻璃材质只用于内容上方的关键功能层（播放控制栏、导航），不玻璃化列表和正文；支持文字放大与减少动态效果（`MediaQuery.disableAnimations`）。
- 该 skill 里的 CSS/JS 参数属于网页适配起点，不逐值照搬，按 Flutter 能力实现并实测。

## 构建约束

- 本机不装 Flutter/Dart/SDK，一切编译、analyze、测试在 GitHub Actions（`flutter-experiment.yml`，push 到 `experiment/flutter-ui` 触发）。
- `flutter create --platforms=... .` 在 CI 里生成 `windows/`、`android/` 工程，不入库。
- Flutter 3.50 把 `package:flutter/material.dart` 标为 deprecated info；`flutter analyze --no-fatal-infos` 只拦 error/warning。
