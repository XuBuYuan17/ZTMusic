# 快速开始

5 分钟上手 ZTmusic（哲听）。

---

## 安装

### 桌面端（Windows / Linux）

1. 前往 [GitHub Releases](https://github.com/XuBuYuan17/ZTMusic/releases) 下载最新版本
   - **Windows**：`.exe` 安装包（NSIS）
   - **Linux**：`.deb`（Debian/Ubuntu）或 `.rpm`（Fedora/RHEL）

2. 运行安装程序，按提示完成安装

3. 启动"哲听"

### 开发版（测试新功能）

开发版与稳定版可同时安装，数据独立：

1. 前往 [GitHub Actions](https://github.com/XuBuYuan17/ZTMusic/actions/workflows/build.yml)
2. 选择最新的成功运行
3. 下载 **Artifacts** 中的安装包（需登录 GitHub）
4. 解压后安装"哲听 Dev"

> 开发版按 `F12` 或 `Ctrl+Shift+I` 可打开开发者工具。

### Web 版（浏览器）

如果有公开部署的 Web 版实例，直接在浏览器访问即可。本地开发见下方"开发者模式"。

---

## 登录

首次启动需要登录网易云音乐账号：

1. 点击左上角"登录"按钮
2. 选择登录方式：
   - **扫码登录**：用网易云音乐 App 扫描二维码（推荐）
   - **手机号登录**：输入手机号和密码
   - **邮箱登录**：输入邮箱和密码

3. 登录成功后会显示你的昵称和头像

> ⚠️ 账号信息仅存储在本地，不会上传到第三方服务器。

---

## 开始听歌

### 发现音乐

- **发现页**：每日推荐、推荐歌单、排行榜
- **搜索**：点击顶部搜索框，输入歌曲、歌手、专辑或歌单
- **资料库**：我喜欢的音乐、创建/收藏的歌单

### 播放控制

- 底部播放栏显示当前播放状态
- 点击封面进入全屏歌词页
- 右下角打开播放队列

### 多音源播放

哲听支持多个音源：

- **网易云音乐**：默认音源，需登录
- **B 站音频**：设置中可添加 B 站账号（实验性）
- **本地音乐**：导入本地音频文件或 WebDAV

详见 [多音源使用指南](guides/multi-source.md)。

---

## 设置

点击左下角"设置"按钮可以调整：

- **外观**：深色/浅色主题
- **语言**：中文/English
- **音质**：标准/较高/极高/无损/Hi-Res（根据 VIP 权限）
- **音源**：管理多音源、本地音乐、WebDAV

---

## 开发者模式

想要参与开发或运行最新代码？

### 环境要求

- Node.js 22+
- pnpm（`npm install -g pnpm`）

### 运行

```bash
git clone https://github.com/XuBuYuan17/ZTMusic.git
cd ZTmusic
pnpm install
pnpm dev
```

浏览器会自动打开 `http://localhost:5173`。

详细开发指南见 [架构说明](development/architecture.md) 和 [构建与发版](development/build-and-release.md)。

---

## 常见问题

### 播放失败 / 灰色歌曲

- **VIP 歌曲**：需要网易云音乐 VIP 权限
- **版权问题**：部分歌曲因版权限制无法播放
- **试听片段**：非 VIP 用户可能只能播放 30 秒试听
- **多音源回退**：自动尝试其他音源（如已配置）

详见 [播放问题排查](guides/playback-troubleshooting.md)。

### 登录失效

登录态可能因以下原因失效：

- Cookie 过期（通常 30 天）
- 在其他设备登录导致会话被挤掉
- 网易云账号安全检查

重新登录即可。

### Windows Defender / 杀毒软件误报

部分杀毒软件可能误报，这是因为：

- 使用了 Tauri 框架打包的 Rust 二进制
- 未购买代码签名证书

如遇误报，请添加信任或在 GitHub 查看源码自行构建。

---

## 下一步

- [多音源使用指南](guides/multi-source.md) — 解锁更多音乐来源
- [本地音乐库](guides/local-music.md) — 导入你的本地收藏
- [开发者文档](development/architecture.md) — 参与贡献或深度定制
