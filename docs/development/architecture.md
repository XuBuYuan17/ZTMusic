# ZTmusic 架构说明

本文描述 ZTmusic 的技术架构、代码地图、数据流和播放链路。

---

## 技术栈

| 层级 | 技术 |
|---|---|
| 前端框架 | Svelte 5 + Vite |
| 桌面壳 | Tauri 2 + Rust |
| 音频播放 | HTML5 Audio（双缓冲预加载） |
| 本地存储 | IndexedDB / SQLocal（SQLite in OPFS） |
| 后端 API | NeteaseCloudMusicApi Enhanced |

**依赖极少**：`@tauri-apps/api`、`qrcode`（二维码登录）、`sqlocal`（本地 SQLite）。

---

## 代码地图

### 源码结构

```
ZTmusic/
├── src/                        # 前端源码（Svelte 5）
│   ├── App.svelte               # 根组件：路由、布局、overlay
│   ├── main.js                  # 启动入口、全局样式加载
│   └── lib/
│       ├── api/                 # API 客户端 + 缓存策略
│       ├── components/          # UI 组件（播放器、overlay、侧栏）
│       ├── pages/               # 页面（PC / 移动分开）
│       │   ├── pc/              # PC 专用页面
│       │   ├── mobile/          # 移动端专用页面
│       │   └── *.svelte         # 共享详情页面
│       ├── player/              # 音频引擎 + fallback 链
│       ├── stores/              # 状态管理（auth / player / router）
│       ├── music/               # Provider 契约 + 业务模型
│       ├── services/            # 数据加载
│       ├── db/                  # 数据库封装
│       ├── local-music/         # 本地音乐库
│       ├── utils/               # 工具函数
│       └── styles/              # 全局样式
├── src-tauri/                  # Tauri / Rust
│   ├── src/                     # Rust 端：IPC、HTTP 转发、媒体控制
│   ├── capabilities/            # Tauri 权限配置
│   └── icons/
├── public/                     # 静态资源（SVG 图标）
├── scripts/                    # CI、版本、测试入口
│   └── maintenance/             # CSS / 字体维护工具
├── tests/                      # 浏览器手动集成检查
├── docs/                       # 文档
└── .github/workflows/          # CI/CD
```

### 核心模块职责

| 位置 | 职责 |
|---|---|
| `src/main.js`、`src/App.svelte` | 启动、全局样式、布局选择、页面与浮层装配 |
| `src/lib/pages/pc/`、`mobile/`、`/` | PC 页面、手机浏览器页面、共享详情页面 |
| `src/lib/components/` | 导航、播放器、对话框和通用组件 |
| `src/lib/stores/` | Svelte 5 rune 状态：登录、路由、播放、本地曲库等 |
| `src/lib/music/` | Provider 契约、业务模型映射及 `musicService` |
| `src/lib/api/` | 后端端点、传输、会话 Cookie 和 API 缓存策略 |
| `src/lib/player/` | HTMLAudio 引擎、队列、URL 解析、预取与媒体控制 |
| `src/lib/db/`、`local-music/` | SQLite/IndexedDB 持久化与本地音频 |
| `src/styles/`、`src/app*.css` | 全局设计令牌、功能样式、PC/手机布局 |
| `src-tauri/src/` | Rust IPC、HTTP 转发、WebDAV、Windows SMTC、Linux MPRIS |

---

## 路由与布局

### 路由系统

**无客户端路由库**，通过 `activeView` 切换页面：

- `src/lib/stores/router.svelte.ts` — 路由状态管理
- `src/App.svelte` — 条件渲染（`{#if}/{:else if}`）
- 页面懒加载：`lazyModule(() => import(...))`

二级页面（歌单 / 专辑 / 歌手 / 歌词页 / 云盘…）共用同一套详情渲染：歌单、专辑、推荐、B 站收藏夹都走 `PlaylistDetail`，云盘走独立的 `cloud` 视图，资料库里的歌单柜由 `components/library/PlaylistCabinet.svelte` 承担收纳 / 翻阅 / 网格三态。

调试：URL 加 `?mobile` 强制移动端布局。

### 布局模式

**唯一真相源**：`src/lib/utils/layout-mode.ts`

决定因素（优先级从高到低）：

1. **Android 容器：永远是移动外壳**（`isAndroidRuntime()`）——APK 里没有 PC 外壳这回事，横屏也一样；
   横屏两栏布局（播放页 / 歌词页）是移动外壳内部的样式，不靠切外壳实现
2. `?mobile` URL 参数（调试，强制移动）
3. 用户设置（强制 PC / 移动）
4. 窗口朝向：**宽 > 高走 PC 外壳，否则走移动外壳**（不看触摸、不看短边阈值）
   —— 桌面 APP 窗口拖窄到 `< DESKTOP_MIN_WIDTH` 时会自动退回移动外壳

`main.js` 订阅并同步到 `<html class="mobile-runtime">`，CSS 通过 class 门控：

```css
/* PC 专用 */
html:not(.mobile-runtime) .some-element { ... }

/* 移动端专用 */
html.mobile-runtime .some-element { ... }
```

`utils/responsive.ts` 是兼容层，委托给 `layout-mode.ts`。

---

## 请求与数据流

### 两个运行时，两条请求链路

| 环境 | 请求路径 |
|---|---|
| 浏览器开发 | `/ncm-api` → Vite proxy → `https://music.xubuyuan.top` |
| Tauri 桌面 | `invoke('api_request')` → `src-tauri/src/api.rs` → reqwest |

**关键代码**：

- `src/lib/api/transport.ts` 的 `isBrowserDevRuntime()` / `isTauriRuntime()` 决定走哪条（超时、重试、缓存写入、登录态失效判定都在这里）
- `src-tauri/src/api.rs` 实现 SSRF 白名单、Referer、重定向策略
- IPC 命令名是 `api_request`（不是 `ncm_request`）

### Provider 与业务数据

**数据访问分层**（重要）：

```
页面/组件 → musicService（稳定门面）→ MusicProvider（服务适配器）→ ncm 端点客户端 → API
```

**核心模块**：

- `lib/music/service.ts` — 页面该用的入口，已注册网易云 Provider
- `lib/music/providers/netease.ts` — 把网易云字段映射成中立模型
- `lib/types/music.ts` — 领域中立类型（`providerId/sourceId/artists/album/durationMs/coverUrl`）
- `lib/api/client.ts` 的 `ncm` 对象 — 网易云端点（传输细节在 `lib/api/transport.ts`）

**兼容字段**：`ar/al/dt/picUrl` 播放器迁移期间还在用，别删。

**Provider 是能力型契约**，不要求实现全部方法。登录、收藏、歌单写操作、关注、评论、消息**仍直接用 `ncm`**（带账号态或平台特色能力，不强行统一）。

⚠️ `lib/music/provider-boundary.test.js` 检查已迁移模块没有重新引用 `ncm` / `api/client.ts`。

### 会话与缓存

**Cookie 管理**：

- 持久化在 `api_cookie`（`src/lib/api/session.ts` 管理）
- 有效 Cookie 必须含 `MUSIC_U`，缺少 `os` 时补 `os=pc`
- 响应中的 Cookie 按键合并，避免覆盖已有登录字段

**登录流程**：

- `src/lib/stores/auth.svelte.ts` 支持手机号、邮箱、二维码
- 二维码轮询：取消上一轮、网络错误退避、90 秒超时
- 启动恢复：`/login/status` → 刷新 VIP 信息 → 失效时检查快照 → 延迟清理

**API 缓存**：

- TTL 定义：`src/lib/api/cache-ttl.ts`（歌词 7 天、歌单 30 分钟、播放 URL 不走响应缓存）
- 策略：`cache-policy.ts`（完整 Cookie 参与缓存键隔离账号，非 200 不缓存）
- 持久化：`src/lib/db/cache.ts`（优先 SQLocal/OPFS，降级 IndexedDB）

---

## 播放链路

### 播放状态机

**核心模块**：

- `stores/player.svelte.ts`（约 1000 行，播放状态机）
- `player/engine.ts`（双 Audio 元素引擎）
- `player/queue.ts`（队列和播放模式）

### 双缓冲预加载

`engine.ts` 使用**两个 `HTMLAudioElement`**：

1. **当前播放元素**：正在播放的歌曲
2. **预加载元素**：下一首在隐藏元素上加载

切歌流程：

```
preload() 在隐藏元素上加载下一首
  ↓
用户点击下一首
  ↓
swapToPreloaded() 零延迟换位
  ↓
立即播放（无需等待加载）
```

### URL 解析链路

`player/url-resolver.ts` — URL 获取顺序：

```
Phase 1（快速出声）：
  1. 预取内存缓存
  2. IndexedDB 持久缓存
  3. 用户偏好音质（standard/higher/极高/无损/Hi-Res）
     ↓ 自动降级

Phase 2（unblock）：
  4. /song/url/v1 的 unblock 端点

Phase 3（官方 fallback）：
  5. 旧版 /song/url
  6. 试听片段（30 秒）
  7. 官方外链模板

Phase 4（后台填充）：
  8. 后台 fillFallbackUrls 补充更多候选
```

### Fallback 状态机

`player/fallback.ts` — **纯同步状态机**：

- 只管 URL 列表遍历/重试
- 不碰引擎和 UI
- 超时/容量等魔数在 `utils/constants.ts`（`PLAYBACK`、`LIMITS`、`QUALITY_ORDER`）

### 预取与取消

- `player/prefetch.ts` — 预取下一首 URL 和音频
- 切歌后只使用仍然对应当前队列的预取结果
- 超时封装与调用方取消信号会让当前等待尽快结束

⚠️ 当前 `musicService.getStream()` 没有传入网络取消信号，不能据此认定底层请求已被取消。

### 原生媒体控制

- **桌面端**：`player/native-media.ts` → Rust 系统媒体控制
  - Windows：`src-tauri/src/windows_smtc.rs`（SMTC）
  - Linux：`src-tauri/src/linux_mpris.rs`（MPRIS）
- **Web**：Media Session API

`player/native-media-platform.ts` 的 `selectMediaBackend()` 决定用哪个。

---

## 本地音乐库

### 文件导入

- `stores/local-music.svelte.ts` — 状态管理
- `local-music/metadata.ts` — 解析 ID3v2（`TIT2`/`TPE1`/`TALB`/`APIC`）
- `local-music/storage.ts` — 曲目元数据与 Blob 分别写 IndexedDB

**限制**：单文件上限 1 GiB。

### WebDAV 同步

- `local-music/webdav.ts` — 前端接口（非 Tauri 环境报错）
- `src-tauri/src/webdav.rs` — Rust 实现
- 扫描与音频缓存走 Tauri IPC

**队列持久化**：只保存定位信息，不保存 Blob URL。

---

## 数据库与存储

### 存储策略

`lib/db/` 优先 SQLite（SQLocal），不可用时降级到 IndexedDB / localStorage：

- **SQLocal**：SQLite in OPFS（需 SharedArrayBuffer 跨源隔离）
- **IndexedDB**：降级方案
- **localStorage**：设置、Cookie

非 Tauri 浏览器没有跨源隔离时，`db/init.ts` 跳过 SQLite。

### 存储内容

| 存储 | 内容 |
|---|---|
| `api_cookie` | 完整 Cookie（含 `MUSIC_U`） |
| IndexedDB | API 缓存、本地音乐 Blob、听歌记录 |
| SQLocal | 结构化数据（如可用） |
| localStorage | 设置、主题、调试开关 |

---

## UI 与样式

### 全局样式加载

`src/main.js` 顶部**静态导入**，顺序有依赖：

```js
import './app.css'           // 全局令牌
import './app-pc.css'        // PC 布局
import './app-mobile.css'    // 移动布局
// ... 其他功能样式
```

⚠️ **不要改回动态 `import()`**：Vite 生产构建无法静态分析变量路径，会导致 CSS 丢失。

新增全局 CSS 必须同步改 `main.js` **和** `scripts/maintenance/css-files.mjs`。

### CSS 约束（硬性）

1. **不动态拼接 class**（`class={\`x-${v}\`}`）：CSS 清理脚本靠静态字面量扫描
2. **`font-weight` 只用 400/500/700**：只分发三个字面，其余会被合成假粗体
3. **圆角只允许语义档**：6/8/12/16/20px 等（`border-radius.test.js` 守护）
4. **字体文件禁止修改**：许可证要求，不 subset、不转 woff2

### 设计令牌

- `src/app.css` — 颜色、圆角、阴影、层级令牌
- `src/styles/` — 功能样式（播放器、歌词、队列等）
- 组件私有样式写在 `<style>` 中

详细规范见 [UI 设计文档](../design/ui-design.md)。

---

## 状态管理

`lib/stores/` 下用 Svelte 5 rune（`$state`）：

- `auth.svelte.ts` — 登录态、用户信息
- `player.svelte.ts` — 播放状态、队列、进度
- `router.svelte.ts` — 路由、页面栈
- `wallpaper.svelte.ts` — 壁纸、模糊背景
- `toast.svelte.ts` — 全局提示
- `local-music.svelte.ts` — 本地音乐库

播放器的 localStorage 持久化不写在 store 里：`lib/player/persisted-state.ts` 统一管理 `player_*` 那组键的读写、脏数据清洗和队列窗口化，store 只把内存状态递进去（`readPersistedSession` / `writePersistedQueue` / `writePersistedTime` …）。Android 传 `includeQueue: false`，避免解析第二条大队列。

---

## 桌面原生（Rust）

### IPC 命令

| 命令 | 功能 | 文件 |
|---|---|---|
| `api_request` | HTTP 代理（provider + host 白名单，防 SSRF） | `api.rs` |
| `updateMetadata` / `updatePlaybackState` / `pollPendingAction` | 系统媒体控制 | `media_metadata.rs` / `media_playback.rs` / `pending_action.rs` |
| `webdav_list_audio` / `webdav_cache_audio` | WebDAV 列表与缓存 | `webdav.rs` |
| `bili_qr_start` / `bili_qr_poll` / `bili_qr_cancel` / `bili_session` / `bili_profile` / `bili_logout` | B 站扫码登录、会话与资料卡数据（cookie 落盘到应用数据目录，重启免扫码） | `bilibili.rs` |
| `bili_favorites` / `bili_favorite_items` | B 站收藏夹与内容分页 | `bilibili.rs` |
| `bili_wbi_keys` / `bili_search` | B 站 WBI 签名与搜索 | `bilibili.rs` |
| `bili_resolve` | 取 B 站音轨地址（优先 AAC），登记到本机代理 | `bilibili.rs` |
| `biliaudio://`（自定义协议） | 转发 B 站音频并补 `Referer`，支持 Range | `bili_audio.rs` |
| `open_external_url` | 外部链接（HTTP/HTTPS 白名单） | `lib.rs` |

> 命令名与前端 `invoke` 一一对应，参数按 Tauri 的 camelCase 约定传（`coverUrl` ↔ `cover_url`）。浏览器开发没有这些命令，统一由 `player/bilibili-transport.ts` 改走 `/__bili_preview` 辅助服务。

**为什么 B 站音频要过代理**：B 站 CDN 不带 `Referer: https://www.bilibili.com/` 会直接 403，而 WebView 的 `<audio src>` 无法设请求头。`bili_resolve` 只把直链登记成 token，返回 `http://biliaudio.localhost/audio/<token>`（macOS / Linux 是 `biliaudio://localhost/audio/<token>`），由 `bili_audio.rs` 补头转发，并原样转发 `Range` 以支持拖动进度条。

### 原生模块

- `windows_smtc.rs` — Windows 系统媒体传输控制
- `linux_mpris.rs` — Linux MPRIS D-Bus
- `media_playback.rs` / `media_metadata.rs` — 媒体控制抽象
- `pending_action.rs` — 待办动作队列

### Cargo 配置

`crate-type` 仅保留 `rlib`，由桌面端 `main.rs` 调用 `app_lib::run()`。

---

## 参考资料

- **构建与发版**：[build-and-release.md](build-and-release.md)
- **调试技巧**：[debugging.md](debugging.md)
- **UI 设计**：[../design/ui-design.md](../design/ui-design.md)
- **代码约定**：[../.github/copilot-instructions.md](../.github/copilot-instructions.md)

## 架构预算（重构棘轮）

`scripts/architecture-budget.test.mjs` 跟着 `pnpm test` 一起跑，把当前的技术债做成只许变小不许变大的刻度：

| 预算 | 现状 | 改的时候怎么办 |
|---|---|---|
| 单文件 ≤ 400 行 | 24 个存量文件登记在 `LEGACY_BIG_FILES` | 新逻辑开新模块；拆小一个就从名单里删一条并下调数字 |
| 手写底部面板 ≤ 7 个 | `class="m-sheet-handle"` 的计数 | 新面板一律用 `ui/MobileSheet.svelte`（portal + 遮罩 + dialog 语义 + 抓手 + 下拉关闭） |
| 页面直连 `api/client.ts` ≤ 18 个 | 已迁移模块应走 `music/service.ts` | 新代码走 service / provider 门面 |
| `src/**/*.css` 总行数 ≤ 10401 | 存量样式（29 个文件） | 先删死样式再加新的，`node scripts/maintenance/find-dead-css.mjs` 可查 |

确实需要放宽时（例如某个文件合理变大），改预算数字并在 PR 说明理由，别默默让它涨。
