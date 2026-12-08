<p align="center">
  <img src="public/app-icon.png" width="96" alt="哲听">
</p>

<h1 align="center">哲听 · ZTMusic</h1>

<p align="center">一个开源的第三方音乐播放器。</p>

<p align="center">
  <a href="https://github.com/XuBuYuan17/ZTMusic/releases">下载</a> ·
  <a href="docs/getting-started.md">使用指南</a> ·
  <a href="docs/README.md">开发文档</a>
</p>

<img src="docs/assets/readme/desktop-showcase.png" alt="桌面端发现页和歌词页" width="100%">

哲听以网易云音乐为主要入口，也支持 B 站音频、本地文件和 WebDAV 音乐库。不同来源的歌曲可以放在同一个播放队列中，不必为不同的音乐库来回切换播放器。

项目使用 Svelte 5 和 Tauri 2 开发。桌面端与移动端共享播放状态、歌词和主要交互组件，但保留各自的布局。Android 使用 Media3 原生播放引擎，仍处于测试阶段。

## 界面

<table>
  <tr>
    <td width="50%"><img src="docs/assets/readme/desktop-library-light.png" alt="浅色资料库" width="100%"></td>
    <td width="50%"><img src="docs/assets/readme/desktop-queue-dark.png" alt="深色播放队列" width="100%"></td>
  </tr>
  <tr>
    <td>资料库 · 浅色</td>
    <td>播放队列 · 深色</td>
  </tr>
</table>

<p align="center">
  <img src="docs/assets/readme/mobile-discovery-dark.png" alt="移动端发现页" width="300">
</p>
<p align="center"><sub>移动端发现页</sub></p>

## 下载与运行

| 平台 | 获取方式 |
| --- | --- |
| Windows | [Releases](https://github.com/XuBuYuan17/ZTMusic/releases) · `.exe` 安装包 |
| Linux | [Releases](https://github.com/XuBuYuan17/ZTMusic/releases) · `.deb` / `.rpm` |
| Android | [Actions](https://github.com/XuBuYuan17/ZTMusic/actions/workflows/build.yml) · ARM64 测试 APK |
| Web | 从源码运行，部分音源需要辅助服务 |
| macOS | 暂无预构建包 |

桌面正式包由版本标签触发构建。如果 Releases 暂无可用安装包，可以在 Actions 中查找成功的手动构建，从 Artifacts 下载开发包。下载 Artifacts 需要登录 GitHub，产物保留 14 天。

桌面开发版与正式版使用独立的应用标识和数据目录，可以同时安装。Android 测试包也使用独立包名与测试签名，暂不随桌面正式版发布。

## 音乐与播放

- **网易云音乐**：账号登录、每日推荐、搜索、歌单、收藏和云盘。
- **B 站音频**：独立账号登录、搜索、收藏夹浏览与管理；播放失败时尝试其他可用 CDN。此音源仍在完善中。
- **本地音乐**：导入音频文件并读取元数据；桌面端可以连接 WebDAV 音乐库。
- **播放器**：播放队列、音质选择、预加载、播放记录、歌词同步与手动匹配。
- **外观**：深浅色主题、封面取色的歌词背景、可自定义的经典与悬浮移动底栏，以及不同页面之间的连续过渡。
- **系统集成**：Windows SMTC、Linux MPRIS；Android 原生播放与悬浮歌词尚需持续真机验证。

网页版还提供实验性的 LX 自定义音源支持。不同来源的登录权限、曲库范围和播放能力不完全相同；哲听不提供音乐版权授权，也不保证所有歌曲均可播放。

关于配置及使用限制，见[多音源指南](docs/guides/multi-source.md)、[本地音乐指南](docs/guides/local-music.md)和 [Android 指南](docs/guides/android.md)。

## 从源码开始

需要 Node.js 24 或更高版本，以及 pnpm 10.28.1。

```bash
git clone https://github.com/XuBuYuan17/ZTMusic.git
cd ZTMusic
pnpm install
pnpm dev
```

在浏览器中打开 `http://localhost:5173`。这足以进行大部分界面开发；涉及系统媒体会话、原生音频或安装程序的改动，则需要使用对应平台的应用包验证。

```bash
pnpm verify
```

该命令依次检查版本一致性、Svelte / TypeScript、回归测试及前端生产构建。安装包通常交由 GitHub Actions 构建，不需要为了修改 UI 在本地配置完整的 Rust 或 Android 工具链。

### 代码结构

| 路径 | 内容 |
| --- | --- |
| `src/lib/components/`、`src/lib/pages/` | 界面与共享组件 |
| `src/lib/player/`、`src/lib/player-motion/` | 播放引擎、手势与过渡 |
| `src/lib/music/`、`src/lib/services/` | 音乐服务、音源与歌词 |
| `src/lib/stores/`、`src/lib/db/` | 应用状态与本地存储 |
| `src-tauri/` | Rust 原生端 |
| `plugins/tauri-plugin-zt-player/` | Android 原生播放器 |

进一步阅读：[架构说明](docs/development/architecture.md) · [UI 设计规范](docs/design/ui-design.md) · [构建与发版](docs/development/build-and-release.md)。

## 反馈与贡献

遇到播放失败、界面异常或安装问题，可以提交 [Issue](https://github.com/XuBuYuan17/ZTMusic/issues)。请尽量附上系统版本、应用版本、音源和复现步骤；播放问题也可以参考[故障排查文档](docs/guides/playback-troubleshooting.md)。提交日志前请移除账号凭据等敏感信息。

开发分支为 `DEV`，功能 PR 提交至 `DEV`，稳定版本由 `main` 发布。详见[贡献指南](CONTRIBUTING.md)。

## 致谢与许可

哲听的源码采用 [MIT License](LICENSE)。音乐、封面、歌词等内容的权利归相应权利人；第三方服务的使用须遵守其服务条款。项目仅供个人学习与技术交流，请勿用于未经授权的商业用途。随应用分发的 HarmonyOS Sans SC 字体遵循其原始许可证。

感谢 [NeteaseCloudMusicApi Enhanced](https://github.com/NeteaseCloudMusicApiEnhanced)、[BBPlayer](https://github.com/bbplayer-app/BBPlayer) 和 [Bili Music](https://github.com/Jmiao11/bili-music) 提供的实现与参考。

维护者：[XuBuYuan17](https://github.com/XuBuYuan17)
