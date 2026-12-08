<div align="center">

<img src="public/icon.png" alt="ZTmusic Logo" width="120"/>

# ZTmusic（哲听）

**简洁、安静的第三方音乐客户端**

无广告 · 多音源 · 跨平台

[![License](https://img.shields.io/badge/license-MIT-blue.svg)](./LICENSE)
[![Svelte](https://img.shields.io/badge/Svelte-5-FF3E00?logo=svelte)](https://svelte.dev)
[![Tauri](https://img.shields.io/badge/Tauri-2-24C8DB?logo=tauri)](https://tauri.app)
[![GitHub Release](https://img.shields.io/github/v/release/XuBuYuan17/ZTMusic)](https://github.com/XuBuYuan17/ZTMusic/releases)

**[📥 立即下载](https://github.com/XuBuYuan17/ZTMusic/releases)** · **[📖 使用文档](docs/getting-started.md)** · **[💻 开发指南](docs/README.md)**

</div>

---

## 📸 界面预览

<img src="docs/assets/readme/desktop-showcase.png" alt="ZTmusic 深色发现页与沉浸歌词界面" width="100%"/>

<p align="center"><em>发现页与沉浸歌词 · 内容和播放自然连在一起</em></p>

<table>
<tr>
<td width="50%">
<img src="docs/assets/readme/desktop-library-light.png" alt="ZTmusic 浅色资料库与私人歌单"/>
<p align="center"><em>浅色资料库 · 账号、收藏与私人歌单</em></p>
</td>
<td width="50%">
<img src="docs/assets/readme/desktop-queue-dark.png" alt="ZTmusic 深色主题播放队列"/>
<p align="center"><em>播放队列 · 当前歌曲与队列状态随时可见</em></p>
</td>
</tr>
</table>

<p align="center">
  <img src="docs/assets/readme/mobile-discovery-dark.png" alt="ZTmusic 移动端发现页" width="360"/>
</p>

<p align="center"><em>移动端布局 · 同一套资料库和播放体验</em></p>

---

## ⚡ 核心亮点

<table>
<tr>
<td width="50%" valign="top">

### 🎵 多音源播放

**解决版权问题的最佳方案**

- **网易云音乐** — 主要音源，完整生态
- **B 站音频** — 搜索、扫码登录、收藏夹直接并进资料库
- **网易云云盘** — 自己上传的歌，和在线歌曲同一个列表体验
- **本地音乐库** — 完全离线，ID3v2 解析
- **自动回退** — VIP 歌曲降级，灰色歌曲切源

[多音源使用指南 →](docs/guides/multi-source.md)

</td>
<td width="50%" valign="top">

### 🚀 极致播放体验

**技术细节决定使用体验**

- **双缓冲预加载** — 零延迟切歌
- **智能音质选择** — 4 阶段 URL 获取策略
- **系统媒体控制** — Windows SMTC / Linux MPRIS
- **IndexedDB 缓存** — 减少重复请求

[播放架构说明 →](docs/development/architecture.md#播放链路)

</td>
</tr>
<tr>
<td valign="top">

### 🎨 精致设计

**Apple Music 的视觉 + 网易云的功能**

- **深色/浅色主题** — 自动跟随系统，浅色下压暗面板避免刺眼
- **资料库唱片柜** — 歌单收纳 / 翻阅 / 网格三态，进出带封面过渡
- **全屏歌词** — 沉浸式显示 + 滚动同步
- **封面壁纸** — 自动提取主色调
- **响应式布局** — PC / 移动端自适应

[UI 设计规范 →](docs/design/ui-design.md)

</td>
<td valign="top">

### 📦 本地音乐库

**不只是在线播放器**

- **文件导入** — 拖拽添加，支持 MP3/FLAC/M4A
- **WebDAV 同步** — 连接 NAS，远程访问
- **元数据解析** — 自动读取封面、歌词
- **播放统计** — 本地记录，跨设备同步

[本地音乐指南 →](docs/guides/local-music.md)

</td>
</tr>
</table>

---

## Nagi 桌面联动（开发中）

Windows 端新增可选 [Nagi](https://github.com/XuBuYuan17/Nagi) 本地数据桥：在 Nagi 托盘开启 `ZTMusic lyrics and queue` 后，哲听将当前同步歌词及已确定的待播曲目提供给 Nagi；播放控制继续使用系统 SMTC。不开启不发布，关闭后清理快照，不暴露网络端口。需要双方对应开发版，尚待云端构建和实机联调。

## 📥 下载安装

### 稳定版

| 平台 | 下载链接 | 要求 | 状态 |
|---|---|---|---|
| **Windows** | [`.exe` 安装包](https://github.com/XuBuYuan17/ZTMusic/releases) | Windows 10+ | ✅ 推荐 |
| **Linux** | [`.deb`](https://github.com/XuBuYuan17/ZTMusic/releases) / [`.rpm`](https://github.com/XuBuYuan17/ZTMusic/releases) | Ubuntu 20.04+ / Fedora 36+ | ✅ 推荐 |
| **Web** | [浏览器直开](https://music.example.com) | Chrome 90+ / Firefox 88+ | ✅ 体验 |

### 实验版

| 平台 | 说明 | 状态 |
|---|---|---|
| **Android** | [测试 APK](docs/guides/android.md) · 原生播放 · 后台运行 | 🧪 测试中 |
| **macOS** | 暂无预构建包，可[自行编译](docs/development/build-and-release.md) | ⏳ 计划中 |

> **开发版**：推送到 `dev` 只跑源码检查；要安装包请在 [Build Installers](https://github.com/XuBuYuan17/ZTMusic/actions/workflows/build.yml) 手动 Run workflow 勾选 Windows / Linux，从 Artifacts 下载（保留 14 天）

---

## 🚀 5 分钟上手

### 用户

```bash
# 1. 下载对应平台的安装包
# 2. 安装并启动"哲听"
# 3. 登录网易云账号（扫码/手机号/邮箱）
# 4. 开始听歌 🎵
```

**详细指南**：[快速开始文档](docs/getting-started.md)

### 开发者

```bash
# 克隆仓库
git clone https://github.com/XuBuYuan17/ZTMusic.git
cd ZTmusic

# 安装依赖
pnpm install

# 启动开发服务器
pnpm dev

# 类型检查 + 测试
pnpm check
pnpm test
```

**详细指南**：[架构说明](docs/development/architecture.md) · [构建与发版](docs/development/build-and-release.md)

---

## 🛠️ 技术栈

<table>
<tr>
<td align="center" width="20%">
<img src="https://svelte.dev/svelte-logo-horizontal.svg" width="80"/><br/>
<strong>Svelte 5</strong><br/>
<sub>现代化响应式框架</sub>
</td>
<td align="center" width="20%">
<img src="https://tauri.app/meta/logo_dark.svg" width="80"/><br/>
<strong>Tauri 2</strong><br/>
<sub>轻量级桌面应用</sub>
</td>
<td align="center" width="20%">
<img src="https://www.rust-lang.org/static/images/rust-logo-blk.svg" width="80"/><br/>
<strong>Rust</strong><br/>
<sub>原生后端逻辑</sub>
</td>
<td align="center" width="20%">
<img src="https://vitejs.dev/logo.svg" width="80"/><br/>
<strong>Vite</strong><br/>
<sub>快速构建工具</sub>
</td>
<td align="center" width="20%">
<img src="https://indexeddb.org/assets/images/logo.png" width="80"/><br/>
<strong>IndexedDB</strong><br/>
<sub>本地存储 + 缓存</sub>
</td>
</tr>
</table>

**核心依赖**：
- 前端：Svelte 5、Vite、`@tauri-apps/api`
- 桌面：Tauri 2、reqwest、tokio
- 存储：IndexedDB、SQLocal（SQLite in OPFS）
- API：[NeteaseCloudMusicApi Enhanced](https://github.com/NeteaseCloudMusicApiEnhanced)

**代码统计**：
- 源码文件：256 个（.svelte / .ts / .js）
- 测试文件：143 个（56% 覆盖率）
- 依赖数量：极少（3 个核心依赖）

---

## 📚 文档导航

| 类型 | 文档 | 说明 |
|---|---|---|
| **用户** | [快速开始](docs/getting-started.md) | 5 分钟上手指南 |
| | [多音源使用](docs/guides/multi-source.md) | 网易云 + B 站 + 本地音乐 |
| | [本地音乐库](docs/guides/local-music.md) | 文件导入 + WebDAV 同步 |
| | [播放问题排查](docs/guides/playback-troubleshooting.md) | 常见问题与解决方案 |
| **开发者** | [架构说明](docs/development/architecture.md) | 技术栈 + 代码地图 + 数据流 |
| | [构建与发版](docs/development/build-and-release.md) | CI/CD + 版本管理 |
| | [调试技巧](docs/development/debugging.md) | 播放调试 + 常见错误 |
| **设计** | [UI 设计规范](docs/design/ui-design.md) | 视觉令牌 + 组件规范 |
| | [平台适配](docs/design/platform-adaptation.md) | Windows/Linux/Web/Android |

**完整文档导航**：[docs/README.md](docs/README.md)

---

## 🤝 参与贡献

欢迎提交 Issue 和 Pull Request！

**贡献指南**：[CONTRIBUTING.md](CONTRIBUTING.md)

**开发约定**：
- 分支：功能分支 → `dev` → `main`
- 测试：`pnpm test` 包含类型检查 + 单元测试 + 仓库检查
- 代码风格：ponytail 懒 Senior 模式（见 [`.github/copilot-instructions.md`](.github/copilot-instructions.md)）

---

## 📄 许可证

[MIT License](./LICENSE)

**版权说明**：
- 音乐数据来自第三方 API，版权归网易云音乐及各版权方
- 本项目仅供个人学习与技术交流，请勿用于商业用途
- HarmonyOS Sans SC 字体遵循其原始许可证

---

## 🙏 致谢

- [NeteaseCloudMusicApi Enhanced](https://github.com/NeteaseCloudMusicApiEnhanced) — 网易云 API 服务
- [BBPlayer](https://github.com/bbplayer-app/BBPlayer) — 多音源参考
- [Bili Music](https://github.com/Jmiao11/bili-music) — B 站 WBI 参考

---

<div align="center">

**如果觉得有用，欢迎 ⭐ Star 支持！**

Made with ❤️ by [XuBuYuan17](https://github.com/XuBuYuan17)

</div>
