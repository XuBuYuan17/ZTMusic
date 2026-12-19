# 调试技巧

ZTmusic 的调试方法、常见问题排查和开发工具使用。

---

## 开发者工具

### 桌面端

**开发版**：

- 按 `F12` 或 `Ctrl+Shift+I` 打开 DevTools
- Console、Network、Elements、Application 全部可用
- 源码映射（Sourcemap）自动启用

**正式版**：

- DevTools 已禁用
- 需要调试请使用开发版

### Web 端

浏览器自带开发者工具：

- Chrome/Edge：`F12` 或 `Ctrl+Shift+I`
- Firefox：`F12` 或 `Ctrl+Shift+I`
- Safari：需先在设置中开启"开发"菜单

---

## 播放调试

### 开启播放日志

在开发者工具 Console 中执行：

```js
localStorage.setItem('debug_playback', 'true')
```

刷新页面后，播放时会输出详细日志：

- `[play-url:*]` — URL 获取过程（缓存、API 请求、降级）
- `[playback:*]` — 播放状态变化（播放、暂停、切歌、错误）

**示例日志**：

```
[play-url:cache] Hit memory cache for song 123456
[play-url:phase1] Trying preferred quality: lossless
[play-url:phase1] Fallback to higher quality
[playback:play] Started playing: 歌曲名 - 歌手
[playback:error] Playback failed: 403 Forbidden
[play-url:fallback] Trying official fallback URL
```

### 检查音频 URL

**Network 面板**：

1. 打开 Network 面板
2. 筛选 **Media** 类型
3. 查找 `.mp3` / `.flac` 请求
4. 检查：
   - **状态码**：200 = 成功，403/404 = 失败
   - **URL**：是否 HTTPS，是否过期
   - **响应头**：Content-Type、Content-Length

**常见错误**：

| 状态码 | 含义 | 解决方案 |
|---|---|---|
| 200 | 成功 | - |
| 403 | 权限不足 | 重新登录 / 检查 VIP |
| 404 | URL 不存在或过期 | 清除缓存 / 重新获取 |
| net::ERR_BLOCKED_BY_CLIENT | 浏览器插件拦截 | 关闭广告拦截器 |

### 检查 API 请求

**Network 面板**：

1. 筛选 **XHR** 或 **Fetch** 类型
2. 关注：
   - `/song/url/v1` — 播放链接
   - `/lyric` — 歌词
   - `/playlist/detail` — 歌单
   - `/login/status` — 登录态

3. 检查：
   - **请求头**：Cookie 是否包含 `MUSIC_U`
   - **响应**：`code` 是否为 200
   - **响应体**：数据是否完整

### 播放器状态检查

```js
// 查看 Audio 元素（双缓冲）
document.querySelectorAll('audio')  // 应该有 2 个

// 检查播放状态（需在源码中暴露调试接口）
// 当前实现未暴露全局调试接口，建议在源码中添加
```

---

## B 站辅助服务（仅浏览器开发）

桌面端 B 站调用走 Rust IPC；浏览器开发由 Vite 插件直接挂载辅助处理器，请求走同源 `/__bili_preview`：

```bash
node scripts/bilibili-preview.mjs     # 可选：独立运行 http://127.0.0.1:5715
```

- 扫码登录态落在 `.local/bilibili-session.json`，重启预览服务会自动读回
- 端口被占用时先关掉旧进程；独立辅助服务没起时，直接访问 `/__bili_preview` 会失败
- 想确认前端有没有调用到后端：Network 面板筛 `__bili_preview`

## 登录态调试

### 检查 Cookie

```js
// 查看当前 Cookie
localStorage.getItem('api_cookie')

// 应该包含 MUSIC_U=...
// 示例：MUSIC_U=abc123...; os=pc; ...
```

如果为空或缺少 `MUSIC_U`，需要重新登录。

### 检查登录状态

```js
// 查看用户信息（如已暴露到全局）
// 或在 Console 中调用 /login/status 端点
```

### 清除登录态

```js
localStorage.removeItem('api_cookie')
// 刷新页面，会回到登录页
```

---

## 缓存调试

### 查看缓存内容

**Application 面板**：

1. 打开 Application 面板
2. 展开 **Local Storage** / **IndexedDB**
3. 查看：
   - `api_cookie` — 登录 Cookie
   - `zheting-theme` — 主题设置
   - IndexedDB 中的 API 缓存、本地音乐

### 清除特定缓存

```js
// 清除 URL 缓存（慎用，影响所有歌曲）
// 当前实现不提供单曲 URL 缓存清除

// 清除 API 响应缓存
// 在 Application → IndexedDB 中手动删除对应键值
```

### 清除所有应用数据

**桌面端**：

- **Windows**：设置 → 应用 → 哲听 → 高级选项 → 重置
- **Linux**：删除 `~/.local/share/zheting/`

**Web 端**：

- 浏览器设置 → 清除网站数据 → 选择对应域名

⚠️ **会丢失**：登录态、听歌记录、本地音乐、自定义设置。

---

## 样式调试

### 检查布局模式

```js
// 当前布局模式
document.documentElement.classList.contains('mobile-runtime')
// true = 移动端，false = PC 端

// 强制切换（URL 参数）
// 访问 http://localhost:5177?mobile
```

### 检查全局 CSS

**Elements 面板**：

1. 选中元素
2. 查看 **Computed** 样式
3. 追踪样式来源（文件名 + 行号）

### CSS 类名检查

⚠️ 不要动态拼接 class 名（`class={\`x-${v}\`}`），会导致 CSS 清理脚本误判。

### 字体权重检查

只允许 400/500/700：

```bash
node scripts/maintenance/converge-font-weight.mjs --dry
```

---

## 路由调试

### 查看当前路由

```js
// 当前页面（需在源码中暴露调试接口）
// 或检查 URL 参数
```

### 路由跳转

在源码中添加调试按钮，调用 `router` store 的方法。

---

## 桌面端特定调试

### Tauri IPC 调试

**检查 IPC 调用**：

```js
// 在 Console 中手动调用（需导入 @tauri-apps/api）
import { invoke } from '@tauri-apps/api/core'

// 测试 API 请求
await invoke('api_request', {
  url: 'https://music.xubuyuan.top/login/status',
  method: 'POST',
  body: '{}',
  headers: { 'Content-Type': 'application/json' }
})
```

### Rust 日志

**桌面端日志位置**：

- **Windows**：`%APPDATA%\com.zheting.music\logs\`
- **Linux**：`~/.local/share/zheting/logs/`

**日志内容**：

- Tauri 插件日志
- 原生媒体控制（SMTC / MPRIS）
- WebDAV 操作

### Referrer 策略检查

**常见问题**：音频加载失败，CORS 错误。

**检查** `index.html`：

```html
<meta name="referrer" content="no-referrer">
```

如果被删除或修改，会导致跨域失败。

### Host 白名单检查

**src-tauri/src/api.rs**：

```rust
// 允许的 host 列表
// 如果请求其他域名，会被拒绝
```

---

## 移动端调试

### Android 真机调试

通过 Chrome DevTools 远程调试：

1. 手机开启 USB 调试
2. 连接电脑
3. Chrome 访问 `chrome://inspect`
4. 选择 ZTmusic WebView

详见 [Android 指南](../guides/android.md)。

### 移动浏览器调试

**iOS Safari**：

1. 手机：设置 → Safari → 高级 → 网页检查器
2. Mac：Safari → 开发 → 选择设备

**Android Chrome**：

同上述真机调试。

---

## 常见问题排查

### 播放失败

1. 开启 `debug_playback`
2. 查看 Console 日志，确认走到哪一步
3. 检查 Network 面板，音频请求状态码
4. 检查 Cookie 是否有效

详见 [播放问题排查](../guides/playback-troubleshooting.md)。

### 登录失效

1. 检查 `localStorage.getItem('api_cookie')`
2. 检查是否包含 `MUSIC_U`
3. 重新登录

### UI 异常

1. 检查布局模式（PC / 移动）
2. 检查 Console 是否有错误
3. 检查元素 CSS 样式

### 性能问题

**Performance 面板**：

1. 录制操作过程
2. 分析 CPU / 内存占用
3. 查找耗时函数

---

## 测试相关

### 运行单个测试

```bash
node src/lib/player/fallback.test.ts
```

退出码：0 = 通过，1 = 失败。

### 运行全部测试

```bash
pnpm test
```

每个测试文件在独立子进程运行，避免全局污染。

### 测试覆盖范围

- 单元测试：纯逻辑模块
- 集成测试：浏览器手动检查（`tests/`）
- 仓库检查：路径、密钥格式

---

## 开发工具脚本

### CSS 维护

```bash
# 查找零引用 class
node scripts/maintenance/find-dead-css.mjs

# 预览删除零引用 class
node scripts/maintenance/prune-dead-css.mjs --dry

# 收敛 font-weight
node scripts/maintenance/converge-font-weight.mjs --dry

# 收敛 border-radius
node scripts/maintenance/converge-border-radius.mjs --dry
```

### 版本检查

```bash
pnpm check:versions   # 检查 4 处版本号一致
```

### 仓库检查

```bash
node scripts/repo-hygiene.test.mjs
```

---

## 断点调试

### 浏览器断点

1. 打开 Sources 面板
2. 找到源文件（有 Sourcemap）
3. 点击行号设置断点
4. 触发代码执行

### debugger 语句

在源码中添加：

```js
debugger;  // 执行到这里会自动暂停
```

---

## 日志输出

### Console 日志

```js
console.log('[模块名]', '信息', 变量)
```

**推荐格式**：

```js
console.log('[play-url:cache]', 'Hit cache for song', songId)
console.error('[playback:error]', 'Failed to play', error)
```

### 条件日志

```js
if (localStorage.getItem('debug_playback') === 'true') {
  console.log('[playback]', '...')
}
```

---

## 参考资料

- **架构说明**：[architecture.md](architecture.md)
- **播放问题排查**：[../guides/playback-troubleshooting.md](../guides/playback-troubleshooting.md)
- **Chrome DevTools 文档**：https://developer.chrome.com/docs/devtools/
