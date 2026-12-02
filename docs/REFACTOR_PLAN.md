# 文档重构计划

## 🤔 当前问题

### 文档混乱
- `docs/` 目录文件太多（10+ 个 .md 文件）
- 命名不统一（有的大写有的小写）
- 职责不清（开发文档、用户文档、临时文档混在一起）
- 临时文档太多（如 `multi-source-*.md` 应该是开发过程文档）

### 项目复杂度
- 功能越加越多，代码结构需要梳理
- README 没有清晰地说明项目是什么、能做什么
- 缺少架构总览和快速开始指南

---

## 📝 重构方案

### 1. 文档结构简化

**新结构**（清晰分层）：
```
docs/
├── README.md                 # 文档导航（你现在在哪，该看什么）
├── user/                     # 用户文档（面向使用者）
│   ├── getting-started.md    # 快速开始
│   ├── features.md           # 功能说明
│   └── faq.md                # 常见问题
│
├── developer/                # 开发者文档（面向贡献者）
│   ├── architecture.md       # 架构总览
│   ├── development.md        # 开发指南（环境搭建、调试）
│   ├── contributing.md       # 贡献指南
│   └── api-reference.md      # API 参考
│
└── design/                   # 设计文档（架构决策、RFC）
    ├── multi-source-rfc.md   # 多音源架构 RFC
    └── decisions/            # 架构决策记录（ADR）
        └── 001-multi-source.md
```

**归档临时文档**：
```
docs/archive/                 # 历史文档存档
├── old-development.md        # 旧开发文档
├── multi-source-analysis.md  # 多音源分析（已实现，归档）
└── ...
```

### 2. README 重构

**新 README 结构**（清晰、简洁、有吸引力）：

```markdown
# 🎵 ZTMusic

> 第三方网易云音乐桌面客户端，支持多音源播放

[功能特性](#features) · [快速开始](#quick-start) · [开发文档](docs/developer) · [常见问题](docs/user/faq.md)

## ✨ 功能特性

- 🎵 **网易云音乐**：完整支持歌单、收藏、推荐
- 🎧 **多音源播放**：支持 B 站、本地音乐等多个音源
- 📱 **跨平台**：Windows、Linux、Android
- 🎨 **现代 UI**：Material Design，响应式布局
- 🔊 **响度标准化**：自动音量平衡
- 📝 **歌词显示**：滚动歌词、逐字歌词

## 🚀 快速开始

### 下载安装

[从 Releases 下载](https://github.com/XuBuYuan17/ZTMusic/releases/latest)

### 开发

\`\`\`bash
# 克隆项目
git clone https://github.com/XuBuYuan17/ZTMusic.git
cd ZTMusic

# 安装依赖
pnpm install

# 开发模式
pnpm dev

# 构建
pnpm build
\`\`\`

详见 [开发文档](docs/developer/development.md)

## 📸 截图

[TODO: 添加截图]

## 🤝 贡献

欢迎贡献！请查看 [贡献指南](docs/developer/contributing.md)

## 📄 许可证

MIT License
```

### 3. 核心文档内容

#### `docs/developer/architecture.md`（架构总览）
- 项目结构（前端 Svelte、后端 Rust、数据库 SQLite）
- 核心模块（播放器、音源、数据库）
- 技术栈
- 数据流图

#### `docs/design/multi-source-rfc.md`（多音源 RFC）
- 合并现有的分析文档
- 简化为 RFC 格式（背景、方案、决策）
- 移除临时实施状态

---

## 🔄 迁移步骤

1. **创建新目录结构**
2. **整理现有文档**（哪些保留，哪些合并，哪些归档）
3. **重写 README**
4. **添加文档导航**（`docs/README.md`）
5. **删除临时文档**

---

## 🎯 目标

**重构后的效果**：
- ✅ 新用户 5 分钟看懂项目是什么
- ✅ 开发者 10 分钟能跑起来
- ✅ 文档清晰分层，各司其职
- ✅ 临时文档归档，主目录整洁

---

**要现在开始重构吗？** 🚀

我可以：
1. 先重构 README（让项目看起来更专业）
2. 整理 docs/ 目录（分类、归档）
3. 写清晰的快速开始指南
