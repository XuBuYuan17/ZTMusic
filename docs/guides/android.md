# Android 安装与使用指南

ZTmusic Android 版本（测试阶段）提供原生播放体验。

---

## 当前状态

🧪 **测试版本**，功能仍在开发中：

- ✅ 基本播放、队列、歌词
- ✅ 登录、搜索、歌单
- ✅ 前台播放
- 🚧 后台播放（ExoPlayer + MediaSession，待真机验收）
- 🚧 锁屏控制、蓝牙控制
- 🚧 原生悬浮歌词

---

## 下载安装

### GitHub Actions 下载

1. 前往 [GitHub Actions - Build Installers](https://github.com/XuBuYuan17/ZTMusic/actions/workflows/build.yml)
2. 选择包含 Android arm64 test APK 成功任务的运行
3. 下载 **Artifacts** 中的 `zheting-android-arm64-debug-...` 或 `zheting-android-arm64-release-...`（需登录 GitHub）
4. 解压 ZIP，得到 `.apk` 文件
5. 将 APK 传输到手机

### 安装 APK

1. 在手机上找到 APK 文件
2. 点击安装
3. 按提示允许"安装未知来源应用"
4. 完成安装

> ⚠️ 测试版使用包名 `com.zheting.music.androidtest`，与未来正式版独立。

### 设备要求

- **架构**：ARM64（arm64-v8a）
- **系统**：Android 7.0（API 24）及以上
- **推荐**：Android 10+ 以获得更好体验

---

## 构建自己的 APK

如果你想自己构建（无需本地安装 Android SDK）：

1. Fork 仓库
2. 确保默认分支包含 `.github/workflows/build.yml`
3. 进入 **Actions → Build Installers → Run workflow**
4. 选择分支，勾选 `build_android`，选择构建类型（debug / release）
5. 等待构建完成，下载 Artifacts

详见 [构建说明](#构建流程)。

---

## 功能说明

### 基本功能

- ✅ 网易云音乐登录（扫码、手机号、邮箱）
- ✅ 搜索、歌单、发现页、资料库
- ✅ 播放、暂停、切歌、进度控制
- ✅ 播放队列、循环模式、随机播放
- ✅ 全屏歌词
- ✅ 音质切换（标准/较高/极高/无损/Hi-Res）
- ✅ 深色/浅色主题

### 原生播放（开发中）

**已实现源码，待真机验收**：

- 🚧 **后台播放**：ExoPlayer + MediaSessionService
- 🚧 **系统媒体控制**：锁屏、通知栏、蓝牙/耳机按键
- 🚧 **音频焦点**：来电、其他音频应用打断时自动暂停
- 🚧 **耳机拔出暂停**
- 🚧 **原生悬浮歌词**：独立 TextView + WindowManager，不依赖 WebView

详细技术说明见 [原生播放技术细节](#原生播放技术细节)。

### 听歌统计

- ✅ 本地统计（每 5 秒保存到 SQLite）
- ✅ 恢复可见后导入累计记录
- ❌ 网易云在线上报（尚未从 Web 引擎迁移）

---

## 已知问题

### UI 层

- **软键盘布局**：启动配置为主 Activity 设置 `adjustResize`；WebView 的可视高度由 `mobileViewport` 读取，安全区由 CSS `env(safe-area-inset-*)` 消费，不再叠加原生 padding。Android 15–17 的真实 APK/输入法行为仍待验收
- **下拉手柄**：队列面板的下拉关闭手势待验证
- **系统返回键**：弹层返回逻辑已修复，但需新 APK 验收

### 播放层

- **后台播放**：长时间后台、进程终止后恢复待验证
- **媒体通知**：Media3 `MediaSessionService` 管理的标准媒体会话通知适用 Android 的 `POST_NOTIFICATIONS` 豁免；仓库没有该权限的运行时请求流程。若新增普通通知功能，再单独设计权限声明与申请
- **锁屏控制**：待真机测试

### 其他

- **厂商兼容**：OEM 音乐增强（小米、OPPO 等）默认关闭
- **Android Auto**：暂不支持
- **自动续播**：进程终止后不自动续播

---

## 原生播放技术细节

### 架构

```
Svelte PlayerStore → AndroidEngine → Tauri 插件 → MediaController → PlaybackService
```

- **Service 持有唯一 ExoPlayer**：Activity 销毁只释放 Controller
- **UI 重建先读取 Service 状态**：不用旧会话覆盖后台播放
- **Android 不再创建 HTML Audio**：桌面和浏览器沿用原引擎

### 媒体会话

- **标准媒体通知**：由 MediaSessionService 提供
- **锁屏/蓝牙/耳机控制**：使用标准媒体会话
- **权限限制**：外部 Controller 不获得私有命令或修改播放源

### 听歌记录

- **Native 记录**：每 5 秒保存到 SQLite
- **前端导入**：恢复可见后按游标导入累计记录
- **去重**：相同 key 覆盖，避免重复累计
- **单曲循环**：开启新记录

### 原生悬浮歌词

- **独立 Service**：LyricsOverlayService 绑定播放 Service
- **原生渲染**：TextView + WindowManager，不依赖 WebView
- **自己解析 LRC**：不依赖前端歌词状态
- **权限**：仅在用户点击设置入口时申请 `SYSTEM_ALERT_WINDOW`
- **支持功能**：拖动、锁定、穿透、透明度、字号、三种系统字体、双语

### 厂商兼容

**Standard Android First / OEM Enhancement Second / Graceful Fallback Always**

| 厂商 | 增强状态 | 标准行为 |
|---|---|---|
| 原生 Android、Pixel | Fallback | Media3 媒体会话与系统媒体通知 |
| 小米 HyperOS | 默认关闭 | 同上 |
| OPPO / OnePlus | 默认关闭 | 同上 |
| vivo / Honor / Huawei | 默认关闭 | 同上 |

能力检测集中在 `AndroidSystemAdapter`。SDK 缺失或权限异常禁用增强，不触碰 ExoPlayer 和标准媒体通知。

---

## 构建流程

### 云端构建（推荐）

通过 `.github/workflows/build.yml` 在 GitHub Actions 构建：

**触发步骤**：

1. 提交并推送改动到仓库
2. 确保默认分支包含 `build.yml`
3. 进入 **Actions → Build Installers → Run workflow**
4. 选择分支，勾选 `build_android`，选择构建类型（`debug` / `release`）
5. 等待构建完成
6. 下载 **Artifacts**

**构建内容**：

- Node 24、pnpm 12.30.1、Rust 1.88.0
- Java 17、Android API 36、Build Tools 36.0.0、NDK 27.2.12479018
- 运行 `pnpm install --frozen-lockfile` + `pnpm check` + `pnpm test`
- 执行 `tauri android init`（生成 `src-tauri/gen/android`）
- 构建前端（`beforeBuildCommand`）
- 打包 APK（`tauri android build --ci --apk --target aarch64`）
- 校验签名，上传 APK（保留 14 天）

**签名**：

- 两种测试构建均使用 GitHub Secrets 中的持久测试签名密钥
- 签名密钥仅在签名步骤临时解码，不进入缓存或 Artifacts
- 正式版签名与测试版独立

### 本地构建（不推荐）

> ⚠️ 本地不需要安装 Android SDK/NDK，推荐使用云端构建。

如果你坚持本地构建，需要安装：

- Java 17+
- Android SDK（API 36）
- Android NDK（27.2.12479018）
- Rust + Android targets

参考 [Tauri Android 文档](https://v2.tauri.app/start/prerequisites/#android)。

---

## 验证与测试

### 本地检查

```bash
pnpm check              # Svelte/TypeScript 检查
pnpm test               # 单元测试
node scripts/android-build.test.mjs  # Android 边界检查
```

### 记录真实 WebView 运行时

Android APK 使用设备系统提供的 Android System WebView；它与桌面 WebView2、桌面浏览器和 Chrome 的设备模拟不是同一运行环境。提交兼容性结果时，记录设备型号、Android 版本/API、WebView provider/版本、APK 构建类型、布局方向与复现步骤。

连接设备并读取实际运行时信息：

```bash
adb devices -l
adb shell getprop ro.build.version.release
adb shell getprop ro.build.version.sdk
adb shell dumpsys webviewupdate
```

调试 APK 可在设备开启 USB 调试后，通过桌面 Chrome/Edge 的 `chrome://inspect/#devices` 检查应用 WebView；同时用 Android Studio Logcat 或 `adb logcat -v time` 查看设备日志。正式版可能关闭 WebView 调试，不能据此判断 APK 未运行。

先区分故障来自 WebView 渲染/生命周期、Tauri IPC、Rust API 请求，还是 Android Media3 原生播放链路，再采集对应证据。浏览器开发、Playwright MCP 和单元测试只用于辅助定位；涉及 Android 的改动必须在真实 APK 上回归，不能以这些结果替代真机验收。

### 真机测试

**基本功能**：

1. 安装 APK
2. 启动应用
3. 登录网易云账号
4. 播放在线歌单
5. 检查队列、歌词、音质切换

**后台播放（待验收）**：

1. 播放歌曲
2. 关闭屏幕 / 切换应用 / 划走 Activity
3. 确认 Service、通知、下一首仍工作
4. 锁屏控制、通知按键、蓝牙按键
5. 拔出耳机，确认自动暂停
6. 插入来电或其他音频焦点请求，确认暂停和恢复

**原生歌词（待验收）**：

1. 开启原生歌词
2. 切换应用，确认悬浮歌词显示
3. 拖动、锁定、穿透、字体切换
4. 播放过程中撤销悬浮权限，确认音乐和标准通知正常

**通知权限与媒体服务边界（PR-6 真机复核清单）**：

1. 首次启动（Android 13+ / API 33+）：应弹出 `POST_NOTIFICATIONS` 系统授权对话框；`adb shell dumpsys package <包名> | grep POST_NOTIFICATIONS` 确认权限已声明
2. 授权后播放歌曲并退到后台/锁屏：通知栏出现 MediaStyle 播放通知，上一首/播放暂停/下一首可用
3. 拒绝通知权限后播放：音频仍可播放；可用 `adb shell dumpsys activity services <包名>` 确认 `PlaybackService` 运行且无崩溃；通知栏不显示属预期
4. 再次进入「设置 → Android 功能」重新请求/查看通知权限状态（若系统不再弹窗，需到应用通知设置手动开启）
5. 导出边界：`adb shell dumpsys package <包名> | grep -A5 PlaybackService` 确认 `exported=false`；应用内播放控制、队列、歌词同步、通知栏控制均正常
6. 回归回归：蓝牙/耳机按键、拔耳机自动暂停、来电音频焦点、悬浮歌词、后台下一首、彻底划掉 Activity 后通知控制仍可恢复
7. 若后续需要 Android Auto / 系统外部媒体控制器接入，再评估是否放开 `exported` 并加签名级权限，不要直接改回无保护导出

详细验收步骤见源文档 `docs/archive/android-native-technical.md`。

---

## 常见问题

### 安装失败

- **不支持的架构**：当前只构建 ARM64（arm64-v8a），老设备可能不支持
- **签名冲突**：测试证书变化后无法覆盖安装，需卸载旧版
- **权限不足**：需允许"安装未知来源应用"

### 启动黑屏

- 等待 3-5 秒，可能是首次加载较慢
- 如果超过 10 秒仍黑屏，检查设备是否符合最低要求（Android 7.0+）

### 播放没有声音

- 检查音量设置
- 检查是否登录网易云账号
- 检查歌曲是否有版权限制
- 查看是否需要 VIP 权限

### 后台播放停止

- 当前版本后台播放待验收
- 部分厂商系统会激进杀后台，需手动设置"允许后台运行"
- 检查电池优化设置

### 听歌统计不累计

- 旧版本（2026-10-02 前）确实没有统计移动端
- 新版本已修复，但旧版本漏记的时长无法补回

---

## 参考资料

### 技术文档

- **原生播放详细说明**：`docs/archive/android-native-technical.md`
- **构建流程详解**：`docs/archive/android-build-technical.md`
- **启动链路**：`docs/archive/android-startup-technical.md`
- **真机测试记录**：`docs/archive/android-device-test.md`

### 外部链接

- [Tauri Android 文档](https://v2.tauri.app/develop/mobile/android/)
- [Media3 后台播放](https://developer.android.com/media/media3/session/background-playback)
- [MediaSession 权限](https://developer.android.com/reference/androidx/media3/session/MediaSession.ConnectionResult)

---

## 未来计划

- 🚧 完成后台播放真机验收
- 🚧 实现原生悬浮歌词
- 🚧 厂商音乐增强适配（小米、OPPO 等）
- 🚧 本地音乐播放（无需复制到缓存）
- 🚧 Android Auto 支持
- 🚧 AAB 打包与 Play Store 发布
