# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 项目简介

**ZTmusic（哲听）** —— 网易云音乐第三方跨平台客户端，Svelte 5 + Tauri 2，支持 Windows / Linux / Web。包名是 `zheting`（拼音），仓库名是 `ZTmusic`（"哲听"缩写），历史遗留不一致。

> 仅供个人学习与技术交流，音乐数据来自第三方 API。

## 常用命令

```bash
pnpm install              # 装依赖（pnpm，有 lockfile）
pnpm dev                  # 浏览器开发（Vite，/ncm-api 代理转发）
pnpm check                # Svelte / TypeScript 检查
pnpm lint:compat          # JS/Web API + CSS 目标浏览器兼容检查
pnpm test                 # 全部自检（node scripts/run-tests.mjs）
pnpm check:versions       # 校验 4 处版本号一致
pnpm verify               # CI 门禁：check:versions + check + test + build
```

**跑单个测试**：测试就是可直接执行的 node 脚本，没有框架：

```bash
node src/lib/player/fallback.test.ts   # Node 自动类型擦除；Node 22 早期版本需加 --experimental-strip-types
```

`pnpm test` 递归收集 `src/` 和 `scripts/` 下所有 `*.test.{js,mjs,ts}`，**每个文件用独立子进程跑**（它们会装浏览器全局变量、patch 模块单例，同进程会互相污染）。`.ts` 测试由 runner 自动加 `--experimental-strip-types`，不引入测试框架。测试不依赖 `node_modules`，未装依赖也能跑。

日常在 `dev` 分支写 UI，通过 `pnpm dev` 在浏览器预览；本地运行检查和测试，安装包交给 GitHub，不安装 Rust、不运行本地 Tauri 构建。新功能 PR 指向 `dev`，验证后通过 `dev → main` PR 更新稳定版。

## 工具链基线与兼容验证

- CI/锁文件基线：Node 26、pnpm 10.28.1、Svelte 5.56.3、Vite 8.0.16、TypeScript 6.0.3、Tauri 2.11.2、Rust 1.100.1；
  `src-tauri/Cargo.toml` 的 `rust-version = "1.88.0"` 是 **MSRV 下限**，与 CI 实际用的 `RUST_TOOLCHAIN` 是两件事：
  下限保持不变好让别人用旧工具链也能构建，但 cargo 会按 MSRV 解析依赖，所以升 `RUST_TOOLCHAIN` 不会自动带高依赖版本；Android 使用 Java 17、compileSdk/targetSdk 36、NDK 27.2.12479018、minSdk 24、Media3 1.10.0。版本来源分别是 `package.json` / `pnpm-lock.yaml`、`src-tauri/Cargo.toml` / `Cargo.lock`、`.github/workflows/build.yml`、Tauri CLI 2.11.2 Android 模板及插件 `android/build.gradle.kts`；调整时以这些文件为准。
- Web 构建目标在 `vite.config.js` 明确设为 `chrome100`，但它只约束构建转译，不保证 Web API 或 CSS 特性兼容。`.browserslistrc` 的 `production` 环境是 Chrome 100 硬门禁/Autoprefixer 目标；`android-webview-risk` 单独以 Chrome 80 筛查旧 WebView 风险，不代表设备实际 provider。`pnpm lint:compat` 会将旧基线问题作为提示，不让它们遮盖 Chrome 100 的不兼容错误。Autoprefixer 只补前缀，不会为不支持的 CSS 特性生成语义回退。
- Android System WebView 由设备的系统 WebView provider 提供，版本不由仓库锁定；用真机 `adb shell dumpsys webviewupdate` 记录 provider 和版本。Android 播放走原生 Media3 插件，不等同于浏览器 HTMLAudio 或桌面媒体控制。
- `.vscode/mcp.json` 与根目录 `.mcp.json` 分别供 VS Code 和 Claude Code 使用 Context7；Playwright MCP 只用于本地浏览器辅助检查，不是 WebView2 或 Android APK 验收环境。Tauri MCP bridge 0.13.3 要求 Rust 1.90，高于仓库 CI 锁定的 1.88，不能直接加入原生构建。跨端改动遵守 [`.github/copilot-instructions.md`](.github/copilot-instructions.md)，浏览器测试不能代替 Windows WebView2 与 Android 真机验证。

可复用 CSS / 字体工具放在 `scripts/maintenance/`，一次性实验放在被忽略的 `.local/`；历史审计记录在 `docs/archive/`。不提交个人代理配置、环境文件、签名材料、登录 Cookie 或数据库导出。提交前的路径与常见密钥检查已纳入 `pnpm test`；完整约定见 [CONTRIBUTING.md](CONTRIBUTING.md)。

## 架构

### 两个运行时，两条请求链路

| 环境 | 请求路径 |
|---|---|
| 浏览器开发 | `/ncm-api` → Vite proxy → `https://music.xubuyuan.top` |
| Tauri 桌面 | `invoke('api_request')` → `src-tauri/src/api.rs` → reqwest |

`client.ts` 里的 `isBrowserDevRuntime()` / `isTauriRuntime()` 决定走哪条。**SSRF 白名单、Referer、重定向策略都在 Rust 端** (`api.rs`)，只允许精确匹配的 host。IPC 命令名是 `api_request`（不是 `ncm_request`）。

### 数据访问的分层（重要）

```
页面/组件 → musicService（稳定门面）→ MusicProvider（服务适配器）→ ncm 端点客户端 → API
```

- `lib/music/service.ts` —— 页面该用的入口，已注册网易云 Provider
- `lib/music/providers/netease.ts` —— 把网易云字段映射成中立模型
- `lib/types/` —— 领域中立类型（music / player / api），TS 类型检查走 `pnpm check`（svelte-check）（`providerId/sourceId/artists/album/durationMs/coverUrl`；兼容字段 `ar/al/dt/picUrl` 播放器还在用，别删）
- `lib/api/client.ts` 的 `ncm` 对象 —— 网易云端点、缓存、cookie

Provider 是**能力型契约**，不要求实现全部方法。登录、收藏、歌单写操作、关注、评论、消息**仍直接用 `ncm`**（带账号态或平台特色能力，不强行统一）。

⚠️ `lib/music/provider-boundary.test.js` 会检查已迁移的模块没有重新引用 `ncm` / `api/client.ts` —— 在已迁移模块里直接调 `ncm` 会让测试挂。

### 播放链路

- `stores/player.svelte.ts`（约 1000 行，播放状态机）+ `player/engine.ts`
- `engine.ts` 用**双 Audio 元素**做预加载：`preload()` 在隐藏元素上加载 → `swapToPreloaded()` 零延迟换位
- `player/url-resolver.ts` —— URL 获取顺序：预取内存缓存 → IndexedDB → Phase 1 快速出声（standard/higher/用户偏好）→ Phase 2 unblock → 官方 fallback → 后台填充更多音质
- `player/fallback.ts` —— 纯同步状态机，只管 URL 列表遍历/重试，不碰引擎和 UI
- 超时/容量等魔数集中在 `utils/constants.ts`（`PLAYBACK`、`LIMITS`、`QUALITY_ORDER`）

### 布局与响应式

`utils/layout-mode.ts` 是**唯一真相源**。`main.js` 订阅它切换 `<html>` 上的 `mobile-runtime` class，CSS 全部靠 `html:not(.mobile-runtime)` / `html.mobile-runtime` 前缀门控。`utils/responsive.ts` 只是委托给它的兼容层。

`App.svelte` 是根组件，按 `router.activeView` 做 `{#if}/{:else if}` 条件渲染（**不是客户端路由**），页面都用 `lazyModule(() => import(...))` 懒加载。调试时 URL 加 `?mobile` 强制移动端布局。

### 状态管理

`lib/stores/` 下用 Svelte 5 rune（`$state`）：`auth` / `player` / `router` / `wallpaper` / `toast` / `local-music`。

### 存储

`lib/db/` 优先 SQLite（SQLocal），不可用时降级到 IndexedDB / localStorage。API 缓存 TTL 在 `api/cache-ttl.ts`，策略在 `api/cache-policy.ts`；完整 Cookie 参与缓存键以隔离账号，失败响应不写缓存。不要把运行时数据库或 Cookie 导出提交到仓库。

### 桌面原生（`src-tauri/src/`）

`api.rs`（IPC HTTP 代理）、`windows_smtc.rs`（Windows SMTC）、`linux_mpris.rs`（Linux MPRIS）、`media_playback.rs` / `media_metadata.rs`、`pending_action.rs`、`webdav.rs`。

`player/native-media-platform.ts` 的 `selectMediaBackend()` 决定用原生还是 Web Media Session；Linux / Windows 走原生媒体控制。

Cargo `crate-type` 仅保留 `rlib`，由桌面端 `main.rs` 调用 `app_lib::run()`。

## CSS 的硬约束

样式在 `main.js` 顶部**静态导入**，顺序有依赖。新增全局 CSS 文件必须同步改 `main.js` **和** `scripts/maintenance/css-files.mjs`（自检与清理脚本共享的清单）。

⚠️ **不要改回动态 `import()`**：Vite 生产构建无法静态分析变量路径，动态导入的 CSS 不会被打包，曾导致生产版 `app-pc.css` 丢失、歌词页空白。

⚠️ **不要动态拼接 class 名**（`class={`x-${v}`}`）：CSS 清理脚本靠静态字面量扫描，一旦有动态拼接就会漏判。

⚠️ **`font-weight` 只能写 400 / 500 / 700** —— 随包只分发 HarmonyOS Sans SC 三个字面，其余字重会被合成假粗体。字体文件**禁止修改**（许可证要求，所以不 subset、不转 woff2），「关于」页的字体声明**不能删**。

部分"测试"其实是 CSS 设计令牌守卫，会扫描全局 CSS 并让 `pnpm test` 失败：`utils/font-weight.test.js`、`type-scale.test.js`（字距）、`border-radius.test.js`（圆角只允许 6/8/12/16/20px 等语义档）、`ui-harmony.test.js`（对比度）。配套的批量收敛脚本：

```bash
node scripts/maintenance/converge-font-weight.mjs --dry
node scripts/maintenance/converge-border-radius.mjs --dry
node scripts/maintenance/find-dead-css.mjs            # 列零引用 class
node scripts/maintenance/prune-dead-css.mjs --dry     # 预览删除
```

## 调试

```js
localStorage.setItem('debug_playback', 'true')  // Console 输出 [play-url:*] / [playback:*]
```

播放失败排查：`index.html` 的 `<meta name="referrer" content="no-referrer">` 是否还在 → 音频 URL 是否 HTTPS（`normalizePlayUrl()` 自动转）→ Network 面板查 403/404 → `api_cookie` 权限。

`vite.config.js` 里的 `stripCrossorigin` 插件移除 `crossorigin` 属性 —— Tauri WebView 用自定义协议加载资源，带 `crossorigin` 的 module 脚本/样式会被 CORS 拦截导致只显示裸 HTML。它保留封面取色用的 `crossOrigin="anonymous"`，改这块要两端实机验证。

## 代码风格：ponytail 懒 Senior 模式

完整规则见 [`.github/copilot-instructions.md`](.github/copilot-instructions.md)。要点：

- 动手前逐级自问：真需要建吗 → 标准库有吗 → 平台特性有吗 → 已装依赖能解吗 → 能一行吗
- 没明确要求就不加抽象、不加依赖、不加 boilerplate
- **删减优于添加，无聊优于巧妙，文件越少越好**
- 有意简化用 `ponytail:` 注释标注，并写明已知上限与升级路径（代码里已有多处，照此风格写）
- 非平凡逻辑留**一个**可运行的检查（assert 自检或一个最小测试文件，不用框架/夹具）；一行逻辑不用测
- 不能偷懒：信任边界输入校验、防数据丢失的错误处理、安全、无障碍

## 版本与发版

版本号有 4 处必须一致（`package.json` 为准）：`package.json`、`src-tauri/tauri.conf.json`、`src-tauri/Cargo.toml`、`src-tauri/Cargo.lock`。`pnpm check:versions` 守这条，改版本别手改单个文件。

发版走 GitHub Actions：在 `main` 手动运行 **Prepare Release** → 生成版本和 CHANGELOG 更新 PR → 检查通过后合入 → **Tag Prepared Release** 校验并创建正式标签 → 显式 dispatch **Build Installers**。不直接向 `main` 写入版本更新，也不依赖 `GITHUB_TOKEN` 推送标签的隐式触发。

`dev` 推送与 `dev/main` PR 构建 Windows 开发包，**Artifacts** 保留 14 天。开发包使用独立标识 `com.zheting.music.dev` 和 `zheting-dev.exe`，按 `F12` / `Ctrl+Shift+I` 打开 DevTools；正式标签构建 Windows/Linux 并发布 Release。详细流程见 [构建与发版](docs/development/build-and-release.md)。

## 延伸文档

- [`docs/README.md`](docs/README.md) —— 文档导航入口
- [`docs/getting-started.md`](docs/getting-started.md) —— 5 分钟快速开始
- [`docs/development/architecture.md`](docs/development/architecture.md) —— 架构说明（代码地图、数据流、播放链路）
- [`docs/development/build-and-release.md`](docs/development/build-and-release.md) —— 构建与发版流程
- [`docs/development/debugging.md`](docs/development/debugging.md) —— 调试技巧
- [`docs/design/ui-design.md`](docs/design/ui-design.md) —— 全局 UI 设计规范与视觉令牌
- [`docs/design/platform-adaptation.md`](docs/design/platform-adaptation.md) —— 各平台适配现状
- [`docs/guides/multi-source.md`](docs/guides/multi-source.md) —— 多音源使用指南（网易云 + B 站 + 本地）
- [`docs/guides/android.md`](docs/guides/android.md) —— Android 安装与使用
