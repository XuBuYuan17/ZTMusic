# FLOW-mobile-split：移动端拆分迁移计划与进度

对应决策 [DEC-0002](../decisions/0002-mobile-split-app-plus-core.md)。目标：同仓库 monorepo，移动端独立 app（独立入口/页面/组件/样式/构建/调试）+ 共享 core，桌面端保持现状。

## 阶段与状态

| 阶段 | 内容 | 状态 |
|---|---|---|
| M0 盘点 | 现状入口/依赖/样式/CI 盘点，确认拆分边界 | 已完成（2027-01-01） |
| M1 独立入口骨架 | `apps/mobile/` 独立 Vite 应用：`index.html`、`src/main.ts`、`src/MobileRoot.svelte`、`src/styles.css`、`vite.config.mjs`；`html[data-app="mobile"]` 始终走手持端布局；移植 App.svelte 的移动端启动/主题/返回键/浮层编排；根 `package.json` 增加 `dev:mobile` / `build:mobile` / `preview:mobile`；`tsconfig` 纳入移动源码；守卫测试 `mobile-app-shell.test.mjs` | 已完成（2027-01-01，构建与检查通过；未接 Android 打包、未浏览器/真机验收） |
| M2 Android/CI 切换 | 新增 `src-tauri/tauri.android.conf.json`（`frontendDist=../apps/mobile/dist`、`devUrl=5178`、`beforeBuildCommand=pnpm build:mobile`）；CI Android job 增加 mobile bundle 校验；`pnpm verify` 增加 `build:mobile`；守卫测试纳入 `android-build.test.mjs` / `mobile-app-shell.test.mjs` | 已完成（2027-01-01，本地构建与测试通过；Tauri Android/APK 未在本机打包，待在 CI 手动 dispatch 验证） |
| M3 移动 UI 落地 apps/mobile | M3a：`MobileApp`、`MobileQuickMenu`、`MobilePageBar`、`AppleMusicPlayer`、`MobilePlayerSurface` 迁入 `apps/mobile/src/components`；`app-mobile.css`、`lyrics/mobile.css`、`styles/mobile/*.css` 迁入 `apps/mobile/src/styles`；测试/预算/CSS 兼容扫描纳入 `apps/mobile/src`。M3b：布局形态由 app 入口固定（`src/lib/app/layout-surface.ts`），共享页面/组件改为读取显式布局；剩余移动组件迁入 apps/mobile | 进行中（M3a 已完成；M3b 布局上下文第一批已完成，见下） |
| M4 抽 packages/core | 纯逻辑（api/music/player stores/db/sync/types/utils）抽到共享 core 包，桌面与移动只依赖 core；解决当前 workspace/lockfile 约束 | 待办 |
| M5 清理旧壳 | 桌面 `App.svelte` 去掉 `isMobileRuntime`/MobileApp 懒加载/移动 CSS 分支；删除 `html.mobile-runtime` 双运行时门控 | 待办（需 M2-M4 完成后） |

## M1 文件与入口

| 文件 | 职责 |
|---|---|
| `apps/mobile/index.html` | 首帧前写 `data-app="mobile"` + `mobile-runtime`；主题预置；启动失败兜底；入口 `/src/main.ts` |
| `apps/mobile/src/main.ts` | 安装原生壳/恢复守卫/空闲休眠/触感/Android 启动；LaunchAnimation → 挂载 MobileRoot → `ztmusic:startup-ready` |
| `apps/mobile/src/MobileRoot.svelte` | 移动端唯一根：主题/强调色、auth/player/ztSync 初始化、Android 返回键与抽屉/sheet/队列返回层、MobileApp 宿主、Sidebar 抽屉、MobileMiniPlayer、移动 PlayerSurface 与各浮层 |
| `apps/mobile/src/styles.css` | 与 `src/main.js` 一致的全局 CSS 导入顺序（过渡期全部导入，后续裁掉仅桌面文件） |
| `apps/mobile/vite.config.mjs` | root=apps/mobile，base `./`，outDir `apps/mobile/dist`，端口 5178，复用 `/ncm-api` 代理与 Tauri crossorigin 清理 |
| `src/lib/utils/layout-mode.ts` | 新增 `isMobileAppShell()`：`data-app="mobile"` 时 `shouldUseMobileLayout` 恒为 true |

## M2 Android/CI 路由

| 配置 | 作用 |
|---|---|
| `src-tauri/tauri.android.conf.json` | Tauri Android 平台配置（CLI 自动与 `tauri.conf.json` 合并）：`frontendDist=../apps/mobile/dist`、`devUrl=http://localhost:5178`、`beforeDevCommand=pnpm dev:mobile`、`beforeBuildCommand=pnpm build:mobile` |
| `.github/workflows/build.yml` Android job | 构建后校验 `apps/mobile/dist/index.html` 存在且含 `data-app="mobile"`；测试包身份仍由 `ANDROID_CONFIG` 覆盖 |
| `package.json` `verify` | 追加 `pnpm build:mobile`，普通推送/PR 即验证独立移动入口可构建 |
| `scripts/android-build.test.mjs` | 守卫 Android 平台配置、CI 测试身份只覆盖 `productName`/`identifier`、CI mobile bundle 校验步骤 |
| `src/lib/app/mobile-app-shell.test.mjs` | 补充守卫 `verify` 包含 `build:mobile` |

## M3 迁移进度

### M3a 已完成（2027-01-01）

- 组件：`apps/mobile/src/components/` 下的 `MobileApp.svelte`、`MobileQuickMenu.svelte`、`MobilePageBar.svelte`、`AppleMusicPlayer.svelte`、`MobilePlayerSurface.svelte`；移动根 `apps/mobile/src/MobileRoot.svelte` 直接引用本地 `MobileApp`。
- 样式：`apps/mobile/src/styles/app-mobile.css`、`apps/mobile/src/styles/lyrics/mobile.css`、`apps/mobile/src/styles/mobile/*.css`（含 `action-panels.test.mjs`）；`apps/mobile/src/styles.css` 改为混合导入共享 CSS 与本地移动 CSS。
- 测试与守卫：`scripts/run-tests.mjs` 扫描 `apps/mobile/src`；`scripts/architecture-budget.test.mjs` 将 `apps/mobile/src` 纳入行数/CSS 总行数预算（`MobileApp.svelte` 继续登记 446 行上限）；`scripts/check-css-compat.mjs` 同时扫描 `apps/mobile/src`；所有引用移动文件路径的测试同步更新。
- 过渡期反向引用（M5 清理）：`src/App.svelte`/`src/main.js` 仍为旧桌面移动兜底懒加载 `apps/mobile/src/components/MobileApp.svelte` 并导入 `apps/mobile/src/styles/*`；`src/lib/components/PlayerSurface.svelte` 仍导入移动 `MobilePlayerSurface.svelte`；`scripts/browser/MobileRenderFixture.svelte` 与 `mobile-fixture.js` 同步指向新位置。

### M3b 第一批已完成（2027-01-01）

- 决策：移动端与 PC 布局分开，移动端禁用 PC 布局（任何窗口尺寸/设置都只走移动布局）。
- 新增 `src/lib/app/layout-surface.ts`：Svelte 上下文 `provideLayoutSurface/useLayoutSurface`；`MobileRoot` 与 `MobileApp` 固定 `'mobile'`，`DesktopPageHost` 固定 `'desktop'`，桌面 `App` 按现有运行时状态显式提供；`MobileRenderFixture` 同步提供。
- 14 个共享页面/组件去掉 `$responsive.isMobile`，改为 `layoutSurface() === 'mobile'`：`Library`、`Settings`、`ArtistPage`、`PlaylistHero`、`SongContextMenu`、`PlayerMoreMenu`、`PlayerCore`、`CompactTrackList`、`LibraryPlaylistCard`、`PlaylistHand`、`SettingsSources`、`SettingSelect`、`MobileDockSettings`、`ChatDialog`。
- 经典底栏/迷你播放条对齐 10 月经典版：`border-top: 2px solid var(--border)` / `1px solid var(--border)`，背景 `var(--bg)`；悬浮底栏规则仍覆盖于其后。
- 守卫：`mobile-app-shell.test.mjs` 校验各入口的 layout surface 提供；相关旧断言更新为显式 `mobile`。

### M3b 剩余待办

- `apps/mobile/src/components/AppleMusicPlayer.svelte` 仍读取 `$responsive.isMobile`（移动壳下恒为 true），待改为纯移动实现并清理对应测试断言。
- `MobileMiniPlayer.svelte`（桌面 `PlayerBar` 也复用）、`MobileDockSettings.svelte`、`FeaturedMobile.svelte`、`ui/MobileSheet.svelte` 仍在 `src/lib/components`；桌面 `App` 的旧移动兜底仍保留（M5 清理）。
- 移动交互逻辑模块（`src/lib/app/mobile-*.ts`、`mobile-dock` 等）留在共享逻辑层，随 M4 一起归入 core。
- 后续如需把共享页面物理拆成 `apps/mobile` 副本（目前为显式布局 + 上下文方案）。

## 当前已知限制

- `apps/mobile` 仍通过相对路径引用 `src/lib` 里的共享页面、组件、store 与共享 CSS，尚未形成 `packages/core` 包边界（M3b/M4）。
- `apps/mobile/src/styles.css` 仍导入桌面 CSS（`app-pc.css` 等在 `html.mobile-runtime` 下失效），后续裁剪；旧桌面移动兜底在 M5 清理前仍反向引用 `apps/mobile/src/styles/*` 与 `MobileApp`。
- Android 打包已经 `tauri.android.conf.json` 切到 `apps/mobile/dist`；本机无 Android SDK/NDK，未执行 `tauri android init/build` 与 APK 真机验证，首次验证需在 CI 分支手动 dispatch Android job。
- 尚未在浏览器/Android 真机运行 `apps/mobile`（只通过 `vite build`、`svelte-check` 与守卫测试）。
