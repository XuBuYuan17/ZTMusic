# ZTmusic 文档导航

欢迎来到 ZTmusic（哲听）文档中心。这里提供从快速开始到深度开发的完整指南。

---

## 🚀 新用户快速开始

- **[5 分钟快速开始](getting-started.md)** — 安装、登录、开始听歌
- **项目 README** — [../README.md](../README.md)

---

## 📖 用户指南

| 文档 | 说明 |
|---|---|
| [多音源使用指南](guides/multi-source.md) | 网易云 + B 站 + 云盘 + 本地音乐，多音源播放 |
| [本地音乐库](guides/local-music.md) | 导入本地文件、WebDAV 同步 |
| [播放问题排查](guides/playback-troubleshooting.md) | 常见播放错误、音质切换、缓存清理 |
| [Android 安装与使用](guides/android.md) | Android APK 下载、安装、原生播放 |

---

## 🛠️ 开发者文档

### 核心指南

| 文档 | 说明 |
|---|---|
| [架构说明](development/architecture.md) | 技术栈、代码地图、数据流、播放链路 |
| [构建与发版](development/build-and-release.md) | 分支策略、CI/CD、版本管理、发布流程 |
| [调试技巧](development/debugging.md) | 播放调试、DevTools、日志、常见问题 |

### 设计文档

| 文档 | 说明 |
|---|---|
| [UI 设计规范](design/ui-design.md) | 视觉令牌、组件规范、响应式布局 |
| [平台适配现状](design/platform-adaptation.md) | Windows/Linux/Web/Android 适配情况 |
| [ZT 跨设备同步设计](design/zt-sync.md) | PocketBase 同步底座、阶段规划、账号偏好同步与设置页 UI |

### 项目管理（v0）

| 文档 | 说明 |
|---|---|
| [项目管理索引](project/README.md) | 页面/控件/组件/接口/后端/链路台账与 ID 规则 |
| [产品目标与体验标准](project/00-goal.md) | “流畅丝滑”验收指标草案 |
| [分层地图](project/10-map.md) | 从 UI 到后端的查找路径 |
| [播放链路样张](project/flows/FLOW-playback.md) | 点歌到出声与歌词的端到端链路 |
| [任务看板](project/board.md) | 待办/进行中/已完成/待决策 |
| [决策记录](project/decisions/README.md) | ADR（DEC-xxxx） |

### 贡献指南

- **[CONTRIBUTING.md](../CONTRIBUTING.md)** — 分支、PR、文件归类、提交检查

---

## 📦 快速命令参考

```bash
# 开发
pnpm install              # 装依赖（首次）
pnpm dev                  # 浏览器开发
pnpm check                # Svelte/TypeScript 检查
pnpm test                 # 运行全部测试

# 验证
pnpm verify               # 完整门禁：check + test + build

# 单个测试
node src/lib/player/fallback.test.ts
```

---

## 🗂️ 归档文档

历史审计记录、临时研究笔记归档在 [`archive/`](archive/)，作为参考保留但不代表当前状态。

---

## 🔗 外部资源

- [GitHub 仓库](https://github.com/XuBuYuan17/ZTMusic)
- [Issues](https://github.com/XuBuYuan17/ZTMusic/issues)
- [Actions（下载开发包）](https://github.com/XuBuYuan17/ZTMusic/actions)
- [NeteaseCloudMusicApi Enhanced](https://github.com/NeteaseCloudMusicApiEnhanced) — 后端 API
