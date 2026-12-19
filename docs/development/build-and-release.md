# 构建与发版

ZTmusic 的分支策略、CI/CD 流程和版本管理。

---

## 分支策略

### 主要分支

- **`main`** — 稳定分支
  - 要求 PR 和 **Source checks** 通过
  - 禁止强推和删除
  - 不要求他人审批，不设置管理员绕过
  - 只接收 `DEV → main` PR 和版本更新 PR

- **`DEV`** — 日常开发分支
  - 允许直接推送
  - 接收新功能与外部 PR
  - 验证后通过 `DEV → main` PR 更新稳定版

- **功能分支** — 从 `DEV` 创建，PR 目标设为 `DEV`

> GitHub 默认分支仍是 `main`，创建 PR 时注意目标分支。

### 工作流

```
功能开发 → DEV 分支
  ↓
验证通过
  ↓
DEV → main PR
  ↓
合入 main
  ↓
（可选）发版流程
```

---

## CI/CD 流程

### 自动触发

| 事件 | 构建内容 | 产物 |
|---|---|---|
| 推送 `DEV` | 仅 Source checks（不产出安装包） | 无 |
| PR → `DEV/main` | 仅 Source checks（不产出安装包） | 无 |
| 手动 dispatch（任意分支） | 按需勾选 Windows / Linux / Android 测试 APK | Artifacts（14 天） |
| 推送 `main` | 仅 Source checks | 无（不发布） |
| 正式标签（`v*.*.*`） | Windows/Linux 正式包 | GitHub Release |

### 工作流入口（两个）

- **Build Installers**：自动源码检查；手动按需构建 Windows、Linux、Android；正式标签自动发布桌面安装包。
- **Release Management**：仅在 main 手动准备版本 PR，合入本仓库的正式版本 PR 后自动创建标签并触发 Build Installers。

Android 测试包使用独立包名与测试签名，不进入正式桌面 Release。
为控制 debug APK 体积，Android CI 的 Cargo dev profile 不包含 Rust 原生调试信息；WebView 调试和测试包身份不变，原生符号级调试需要另行构建带调试信息的版本。

### 手动触发

**Build Installers**（`.github/workflows/build.yml`）：

1. 进入 [Actions - Build Installers](https://github.com/XuBuYuan17/ZTMusic/actions/workflows/build.yml)
2. 点击 **Run workflow**
3. 选择：
   - **分支**：`DEV` / `main` / 其他
   - **Windows / Linux / Android**：均默认关闭，可独立勾选或组合
   - **Android APK build type**：debug / release（仅勾选 Android 时使用）
4. 等待构建完成
5. 下载 **Artifacts**（保留 14 天）

> 正式标签始终构建两平台，手动运行可单独选择。

---

## 开发包 vs 正式包

### 开发包（哲听 Dev）

**标识**：

- 产品名：`哲听 Dev`
- 包名：`com.zheting.music.dev`
- 可执行文件：`zheting-dev.exe`

**特点**：

- ✅ 独立安装（与稳定版同时存在）
- ✅ 独立数据（登录、设置、缓存）
- ✅ 开启 DevTools（`F12` / `Ctrl+Shift+I`）
- ✅ 源码映射（Sourcemap）
- ✅ 播放调试日志默认开启
- ✅ Console 显示 `[build]` 标识（渠道 + 提交 SHA）

**配置**：

- `src-tauri/tauri.dev.conf.json`
- Cargo feature：`dev-channel`
- 环境变量：`VITE_APP_CHANNEL=dev`
- 构建模式：优化构建（非完整 Debug）

### 正式包（哲听）

**标识**：

- 产品名：`哲听`
- 包名：`com.zheting.music`
- 可执行文件：`zheting.exe`

**特点**：

- ❌ 关闭 DevTools
- ❌ 无源码映射
- ✅ 完整优化构建

---

## 版本管理

### 版本号要求

版本号必须在 **4 处一致**（`package.json` 为准）：

1. `package.json` — `"version": "x.y.z"`
2. `src-tauri/tauri.conf.json` — `"version": "x.y.z"`
3. `src-tauri/Cargo.toml` — `version = "x.y.z"`
4. `src-tauri/Cargo.lock` — 自动更新

**守护检查**：

```bash
pnpm check:versions   # 校验 4 处版本号一致
```

⚠️ 改版本**别手改单个文件**，用发版流程自动生成。

### 语义化版本

遵循 [SemVer](https://semver.org/)：

- **Major（x.0.0）**：破坏性更新、架构重构
- **Minor（0.x.0）**：新功能、向后兼容
- **Patch（0.0.x）**：Bug 修复、小改进

---

## 正式发版流程

### 准备阶段（Release Management）

1. 确保 `main` 分支代码已验证通过
2. 进入 [Actions - Release Management](https://github.com/XuBuYuan17/ZTMusic/actions/workflows/release-prepare.yml)
3. 点击 **Run workflow**
4. 选择版本类型：
   - `auto` — 根据提交自动判断（推荐）
   - `patch` — 补丁版本（0.0.x）
   - `minor` — 次版本（0.x.0）
   - `major` — 主版本（x.0.0）
5. 运行完成后自动创建 PR：
   - 标题：`chore: prepare release vx.y.z`
   - 内容：版本号更新 + CHANGELOG
   - 目标分支：`main`

### 审核与合入

6. 检查 PR 内容：
   - 4 处版本号是否一致
   - CHANGELOG 是否准确
   - Source checks 是否通过
7. 如果 GitHub 要求批准机器人 PR 的检查，先批准对应运行
8. 合入 PR

### 标签与构建（Release Management 自动执行）

9. 版本 PR 合入 main 后，Release Management 自动触发，无需再手动运行工作流。
10. 工作流会：
    - 校验版本号、CHANGELOG、`main` 祖先关系
    - 创建正式标签（`vx.y.z`）
    - 显式 dispatch **Build Installers**
11. 构建完成后自动发布 GitHub Release

### 同步回 dev

12. 创建 `main → DEV` PR，同步版本更新
13. 合入 PR

---

## 发版检查清单

- [ ] `DEV` 分支已合入 `main` 并验证
- [ ] `pnpm verify` 本地通过
- [ ] 运行 **Release Management**，自动生成版本 PR
- [ ] 检查 PR 内容（版本号、CHANGELOG）
- [ ] Source checks 通过
- [ ] 合入版本 PR
- [ ] 确认 Release Management 自动创建标签
- [ ] 构建完成，检查 Release 产物
- [ ] 下载测试安装包
- [ ] 创建 `main → DEV` PR 同步版本

---

## 本地开发与构建

### 日常开发

```bash
pnpm install          # 装依赖（首次）
pnpm dev              # 浏览器开发
pnpm check            # Svelte/TypeScript 检查
pnpm test             # 单元测试
pnpm verify           # 完整门禁：check + test + build
```

**本地不需要**：

- ❌ 安装 Rust 工具链
- ❌ 编译 Rust 代码
- ❌ 构建安装包

浏览器适合验证 UI；系统媒体控制、窗口与安装行为使用 GitHub 构建的包验证。

### 运行单个测试

```bash
node src/lib/player/fallback.test.ts   # 直接运行
node --experimental-strip-types ...    # 仅 Node 22.18 以前需要加标志，24 默认开启
```

测试无框架、无夹具，可直接执行。`pnpm test` 会收集并在独立子进程运行（避免全局污染）。

### 本地构建前端

```bash
pnpm build            # Vite 生产构建，输出 dist/
```

输出静态文件，无代理。公开部署需自行配置后端 CORS 或代理。

---

## CI 检查项

### Source checks（`build.yml`）

```bash
pnpm check:versions   # 版本号一致性
pnpm check            # Svelte/TypeScript
pnpm test             # 单元测试 + 仓库检查
pnpm build            # Vite 生产构建
```

### 仓库检查（`repo-hygiene.test.mjs`）

- Git 跟踪路径检查（不提交 `.env`、凭据、产物）
- 常见密钥格式扫描（不回显值，只报文件/行号）
- 暂存内容检查

### Rust 编译（桌面构建）

- Windows：`cargo build --release`（NSIS 安装包）
- Linux：`cargo build --release`（`.deb` / `.rpm`）

---

## 构建产物

### Windows

- **NSIS 安装包**：`zheting_x.y.z_x64-setup.exe`
- **便携版**：`zheting_x.y.z_x64.msi`（如有）

### Linux

- **Debian/Ubuntu**：`zheting_x.y.z_amd64.deb`
- **Fedora/RHEL**：`zheting-x.y.z-1.x86_64.rpm`

### 命名规则

- 开发包：`zheting-{channel}-{run_id}-{sha}-{os}.{ext}`
- 正式包：`zheting_{version}_{arch}.{ext}`

---

## 调试构建问题

### 本地检查

```bash
pnpm check:versions   # 版本号
pnpm check            # 类型检查
pnpm test             # 单元测试 + 仓库检查
pnpm build            # 前端构建
```

### CI 日志

1. 进入失败的 Actions 运行
2. 展开失败的步骤
3. 查看完整日志

常见问题：

- **版本号不一致**：运行 `pnpm check:versions` 本地修复
- **类型错误**：`pnpm check` 本地修复
- **测试失败**：`pnpm test` 本地复现
- **仓库检查失败**：`node scripts/repo-hygiene.test.mjs` 查看具体文件

### Rust 编译问题

- Rust 编译只在 CI 执行，本地无法复现
- 检查 `src-tauri/Cargo.toml` 和 `Cargo.lock`
- 推送到 `DEV` 分支，让 CI 验证

---

## 权限配置

### GitHub Actions

仓库需开启：

- **Actions 创建 PR**：Settings → Actions → General → Allow GitHub Actions to create pull requests
- **Workflow 权限**：Settings → Actions → General → Read and write permissions

### Secrets（未来）

正式签名需配置：

- `WINDOWS_CERTIFICATE` — Windows 代码签名证书
- `WINDOWS_CERTIFICATE_PASSWORD` — 证书密码
- `APPLE_CERTIFICATE` — macOS 签名（如支持）

---

## 参考资料

- **架构说明**：[architecture.md](architecture.md)
- **调试技巧**：[debugging.md](debugging.md)
- **贡献指南**：[../CONTRIBUTING.md](../CONTRIBUTING.md)
- **Tauri 构建文档**：https://v2.tauri.app/distribute/
