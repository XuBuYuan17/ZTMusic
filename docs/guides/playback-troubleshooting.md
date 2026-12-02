# 播放问题排查指南

遇到播放失败、音质切换、缓存问题？这里提供系统化的排查步骤。

---

## 常见问题快速诊断

| 症状 | 可能原因 | 解决方案 |
|---|---|---|
| 歌曲显示灰色 | VIP 专属 / 版权限制 | 见 [VIP 与版权](#vip-与版权问题) |
| 只播放 30 秒 | 试听片段（非 VIP） | 开通 VIP 或配置多音源 |
| 播放失败 403/404 | Cookie 失效 / URL 过期 | 重新登录 |
| 切歌卡顿 | 网络慢 / 预加载失败 | 见 [播放卡顿](#播放卡顿) |
| 歌词不显示 | 歌曲无歌词 / 加载失败 | 见 [歌词问题](#歌词问题) |
| 音质不符合预期 | 权限不足 / 自动降级 | 见 [音质切换](#音质切换) |

---

## VIP 与版权问题

### VIP 专属歌曲

**症状**：歌曲显示灰色，或只能播放 30 秒。

**原因**：

- 歌曲需要网易云音乐 VIP 权限
- 非 VIP 用户只能播放试听片段

**解决方案**：

1. **开通 VIP**：在网易云音乐官方 App 或网页开通
2. **配置多音源**：尝试 B 站音源或 LX 自定义音源（见 [多音源指南](multi-source.md)）
3. **本地音乐**：导入本地文件（见 [本地音乐指南](local-music.md)）

### 版权限制

**症状**：歌曲完全无法播放，显示"因版权保护无法播放"。

**原因**：

- 地区版权限制
- 平台下架
- 歌手要求

**解决方案**：

- 多音源播放（B 站、LX 音源）
- 本地音乐库

---

## 登录态问题

### Cookie 失效

**症状**：

- 突然无法播放（之前可以）
- 返回登录页
- API 请求返回 403

**原因**：

- Cookie 过期（通常 30 天）
- 在其他设备登录导致会话被挤掉
- 网易云账号安全检查

**解决方案**：

1. 重新登录
2. 确认 `localStorage` 中的 `api_cookie` 包含 `MUSIC_U`
3. 如果反复失效，检查是否有其他设备同时登录

### 检查 Cookie

打开开发者工具（桌面端 `F12`）：

```js
// 查看当前 Cookie
localStorage.getItem('api_cookie')

// 应该包含 MUSIC_U=...
```

如果为空或缺少 `MUSIC_U`，需要重新登录。

---

## 音质切换

### 音质档位

| 音质 | 格式 | 比特率 | 权限要求 |
|---|---|---|---|
| 标准 | MP3 | 128kbps | 免费 |
| 较高 | MP3 | 192kbps | 免费 |
| 极高 | MP3 | 320kbps | VIP |
| 无损 | FLAC | ~1000kbps | VIP |
| Hi-Res | FLAC | 24bit/192kHz | 黑胶 VIP |

### 自动降级

**行为**：

- 设置中选择"无损"，但实际播放"极高"
- 这是正常的自动降级

**原因**：

1. **权限不足**：非 VIP 用户无法播放 VIP 音质
2. **歌曲不支持**：部分老歌只有低音质版本
3. **临时不可用**：服务器当前不提供该音质

**URL 获取顺序**：

```
Phase 1（快速出声）：
  1. 预取内存缓存
  2. IndexedDB 持久缓存
  3. 用户偏好音质（如"无损"）
  4. standard / higher 降级

Phase 2（unblock）：
  5. /song/url/v1 的 unblock 端点

Phase 3（官方 fallback）：
  6. 旧版 /song/url
  7. 试听片段（30 秒）
  8. 官方外链模板

Phase 4（后台填充）：
  9. 后台 fillFallbackUrls 补充更多候选
```

源码：`src/lib/player/url-resolver.ts`

### 强制音质

当前不支持强制音质（必须播放指定音质，失败则不播放）。建议：

- 设置优先音质为最高权限允许的档位
- 播放前检查当前用户 VIP 状态

---

## 播放卡顿

### 切歌延迟

**症状**：点击下一首，等待 2-3 秒才开始播放。

**可能原因**：

1. **预加载失败**：网络慢，预加载未完成
2. **URL 获取慢**：网易云 API 响应慢
3. **音频解码慢**：FLAC 无损文件较大

**解决方案**：

- 降低音质（极高 → 较高）
- 检查网络连接
- 清除缓存后重试

### 播放中断

**症状**：播放到一半突然停止，自动切下一首。

**可能原因**：

1. **URL 过期**：播放链接有时效性（通常 20 分钟）
2. **网络中断**：临时断网
3. **403/404**：服务器拒绝访问

**解决方案**：

- 开启播放调试日志（见 [调试技巧](#调试技巧)）
- 检查 Network 面板的 403/404
- 重新登录

---

## 歌词问题

### 歌词不显示

**症状**：播放正常，但歌词页空白。

**可能原因**：

1. **歌曲无歌词**：纯音乐 / 未上传歌词
2. **歌词加载失败**：API 请求失败
3. **歌词解析错误**：LRC 格式异常

**解决方案**：

1. 切换到其他歌曲测试
2. 打开开发者工具，检查 Console 是否有错误
3. 检查 Network 面板，`/lyric` 请求是否成功

### 歌词不同步

**症状**：歌词显示与音频不匹配。

**可能原因**：

1. **LRC 时间轴错误**：上传者标注不准
2. **播放延迟**：音频解码延迟
3. **浏览器计时偏差**

**解决方案**：

- 当前不支持手动调整歌词偏移
- 建议在网易云官方平台反馈歌词问题

---

## 缓存问题

### 清除播放 URL 缓存

**症状**：播放失败，怀疑是缓存的旧 URL。

**方法**：

```js
// 打开开发者工具
localStorage.setItem('debug_playback', 'true')  // 开启调试日志
// 播放失败时查看 Console 的 [play-url:*] 日志

// 清除 URL 缓存（慎用，会影响所有歌曲）
// 当前实现不提供单曲 URL 缓存清除，需要重新登录或清除应用数据
```

### 清除 API 响应缓存

**症状**：歌单、歌词等数据过期，刷新不生效。

**方法**：

打开开发者工具 → Application → IndexedDB / Local Storage，删除相关键值。

**缓存 TTL**（见 `src/lib/api/cache-ttl.ts`）：

- 歌词：7 天
- 歌单详情：30 分钟
- 播放 URL：不走 API 响应缓存（单独管理）

### 清除所有应用数据

**桌面端**：

- **Windows**：设置 → 应用 → 哲听 → 高级选项 → 重置
- **Linux**：删除 `~/.local/share/zheting/` 或对应 WebView 数据目录

**Web 端**：

浏览器设置 → 清除网站数据 → 选择 `localhost:5173` 或部署域名

⚠️ **会丢失**：登录态、听歌记录、本地音乐、自定义设置。

---

## 调试技巧

### 开启播放调试日志

```js
// 在开发者工具 Console 中执行
localStorage.setItem('debug_playback', 'true')

// 刷新页面后，播放时会输出详细日志：
// [play-url:*] — URL 获取过程
// [playback:*] — 播放状态变化
```

### 检查音频 URL

```js
// 在开发者工具 Network 面板中：
// 1. 筛选 Media 类型
// 2. 查找 .mp3 / .flac 请求
// 3. 检查状态码（200 = 成功，403/404 = 失败）
```

### 检查 API 请求

```js
// 筛选 XHR / Fetch 类型
// 关注：
// - /song/url/v1 — 播放链接
// - /lyric — 歌词
// - /playlist/detail — 歌单
// - /login/status — 登录态
```

### 常见错误日志

| 日志 | 含义 | 解决方案 |
|---|---|---|
| `Failed to fetch` | 网络请求失败 | 检查网络连接 |
| `403 Forbidden` | 权限不足 | 重新登录 / 检查 VIP |
| `404 Not Found` | URL 过期或不存在 | 清除缓存 / 重新获取 |
| `net::ERR_BLOCKED_BY_CLIENT` | 浏览器插件拦截 | 关闭广告拦截器 |

---

## 桌面端特定问题

### Referrer 策略

**症状**：音频加载失败，Network 显示 CORS 错误。

**检查**：`index.html` 中必须有：

```html
<meta name="referrer" content="no-referrer">
```

如果被删除或修改，会导致跨域失败。

### Tauri IPC 问题

**症状**：桌面端播放失败，但浏览器开发模式正常。

**检查**：

1. `src-tauri/src/api.rs` 的 host 白名单是否包含目标域名
2. `api_cookie` 权限是否正确配置
3. Rust 日志（Tauri DevTools）

---

## 移动端特定问题

### Android 播放

见 [Android 指南](android.md)。

### 移动浏览器

**症状**：移动浏览器播放失败。

**可能原因**：

1. **自动播放限制**：浏览器要求用户交互后才能播放
2. **HTTPS 要求**：音频 URL 必须是 HTTPS
3. **跨域限制**：Referrer 策略

**解决方案**：

- 确保用户点击播放按钮（不是自动播放）
- 检查音频 URL 是否 HTTPS（`normalizePlayUrl()` 自动转换）

---

## 高级排查

### 播放引擎状态

打开开发者工具 Console：

```js
// 查看当前播放状态
// （需要在源码中添加调试接口）

// 检查 Audio 元素
document.querySelectorAll('audio')  // 应该有 2 个（双缓冲）
```

### URL 解析链路

播放失败时，查看 `[play-url:*]` 日志，确认走到了哪一步：

1. `[play-url:cache]` — 命中缓存
2. `[play-url:phase1]` — 尝试用户偏好音质
3. `[play-url:phase2]` — unblock 端点
4. `[play-url:fallback]` — 官方 fallback
5. `[play-url:failed]` — 所有方案失败

### Fallback 状态机

源码：`src/lib/player/fallback.ts`

- 纯同步状态机，只管 URL 列表遍历/重试
- 不碰引擎和 UI
- 超时/容量等魔数在 `src/lib/utils/constants.ts`

---

## 仍然无法解决？

1. 查看 [GitHub Issues](https://github.com/XuBuYuan17/ZTMusic/issues)，搜索类似问题
2. 提交新 Issue，附上：
   - 操作系统 / 浏览器版本
   - 复现步骤
   - Console 日志（开启 `debug_playback`）
   - Network 面板截图
3. 避免粘贴完整 Cookie（包含 `MUSIC_U`）

---

## 参考资料

- **播放架构**：`docs/development/architecture.md`
- **调试技巧**：`docs/development/debugging.md`
- **多音源**：`docs/guides/multi-source.md`
- **源码**：
  - `src/lib/player/engine.ts` — 播放引擎
  - `src/lib/player/url-resolver.ts` — URL 获取
  - `src/lib/player/fallback.ts` — 失败重试
