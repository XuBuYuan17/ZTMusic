# 更新日志

本项目所有值得注意的变更都会记录在此文件中。

格式基于 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.0.0/)，
版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [Unreleased]

## [1.7.0] - 2026-12-27

### 新增
- 阶段 2 歌词匹配偏好出站埋点与 PocketBase 同步
- 前端接入本地曲库同步命令与待同步状态展示
- 阶段 2 收藏/歌单/歌单曲目 PocketBase 运输层与命令
- ZT 账号偏好跨设备同步与设置页状态 UI
- PC 歌曲列表同步显示移动端音质标记
- 移动端设计令牌对齐桌面设计系统
- 收口双端设计系统与动效，桌面五档密度与 24 栏栅格，修复抽屉关闭闪断
- 设置页加入开机自启动开关
- 设置页与登录页加入 ZT 账户 UI
- 托盘图标按系统主题与 DPI 选单色资源，替代彩色 logo 硬缩
- 邀请码准入（迁移 005 + pb_hooks），并接进部署链路
- 证书链路（acme.sh HTTP-01）+ sync.xubuyuan.top 公网入口已上线
- 自助注册显式化（迁移 004）+ 限流加固脚本，并修正"无自助注册"的错误结论
- 交付块②部署与守护——锁版本+SHA256、systemd、备份/回滚、1Panel 反代模板
- 远端模型对齐端侧线上契约（trackUid 单键 + 逐曲歌词绑定 + 镜像歌单）
- 本机演示数据种子脚本（含墓碑与密文信封样例）
- PocketBase 低频同步底座 schema/权限规则与冒烟套件（本机 17/17 实测）
- wire the local library, sources registry and lyric engine into invoke (PR-E)
- add the four-level lyric preference engine (PR-D2)
- add local accounts with argon2id password hashing (PR-D1)
- add NetEase provider with local WEAPI signing (PR-C)
- add provider contract, registry and fallback matching (PR-B)
- add local SQLite foundation for accounts, libraries and lyric prefs

### 修复
- 上拉展开改用纯 transform，彻底去掉 clip-path 动画
- 展开完成后保留填满的时间线，避免取消动画时闪回一帧探索页
- 重测时间线前先撤掉导航动画，修复上拉时底栏闪烁
- 修复移动端歌词点击误吞并收敛间奏倒计时点
- 预热播放器表面隐藏时压住子层 visibility
- 恢复底栏上拉播放器的裁剪展开动效并调校 Android WebView
- 让 lint:compat 在 TypeScript 7 主包下恢复运行
- 清零 Chrome 100 兼容门禁
- 播放器转场改纯 transform 并停掉手牌常驻 rAF
- rust-tests 工具链对齐 DEV 基线 1.100.1
- 发布工作流去掉硬编码 pnpm 版本，文档同步 12.30.1
- 去掉 PNPM_VERSION，让 packageManager 成为 pnpm 版本的唯一来源
- include_image! 路径按 crate 根解析，去掉多余的 ../
- dev 通道 Linux 只打 deb，保住中文显示名「哲听 Dev」
- dev 通道 productName 改为 ASCII，过 Tauri 2.13 的包名校验
- on_menu_event 闭包加 move，修 E0373 生命周期错误
- on_menu_event 闭包加 move，修 E0373 生命周期错误
- 用 CheckMenuItem 与 autolaunch()，修掉 CI 上的 4 个编译错误
- 音源耗尽自动跳下一首，并堵掉两条"静默无声"路径
- 装机实测暴露的两个假通过——CLI 后归还属主、验收必须验写路径
- 部署套件钉死 LF 换行，补换行门禁与实测状态码
- make one spelling for source identity across the wire
- keep one camelCase wire format across the local API
- keep the Arc alive while the db guard is held
- make AccountView comparable
- repair four build breaks CI caught in the pref engine
- bind the row iterator before collecting it
- suffix the oversized track id literal in the fixture
- align NetEase provider with what the live API actually returns
- reject hostile MUSIC_U before it reaches a header
- let Upstream count as a switchable error
- repair two build breaks CI caught in the NetEase provider
- only strip balanced bracket runs when normalising titles
- repair four build breaks CI caught in PR-B
- drop a non-existent rusqlite variant and actually build schema in tests
- drop the unused FromSql impl that broke the build
- release a chrome hold when the pointer presses outside it
- make dock surfaces opaque enough to read without blur
- estimate sizes by sampling so big playlists stay memory-cached
- poll native minimized state instead of trusting focus events
- keep interactive loops alive when playback pauses
- stop per-frame repaint pinning WebView2 at 47% GPU

### 优化
- 移动端空闲预热全屏播放器表面，优化首次上拉
- 手牌空闲预加载相邻封面并移除移动端提示模糊
- 迷你播放器提前加载全屏封面，降低首次上拉掉帧
- 清除移动端残留 backdrop-filter
- 手牌切换期间按需提升合成层并跳过不可见卡片写入
- 收敛页面转场与持续动画，降低 Android WebView 逐帧重绘
- 清理剩余移动端模糊并补齐图片异步解码
- 去毛玻璃重绘、收敛手势写入并补 Chrome 100 兜底
- unify top-chrome visibility into one shared clock
- let the compositor interpolate the 10Hz playhead writes
- drop composited layers for rows more than a screen away
- cut forced composited surfaces and idle animation layers
- drop lyric depth blur while the row stack is moving

### 重构
- 移动端设计令牌收口到 app.css 共享令牌
- share one header block across NetEase request paths

### 文档
- 补充阶段 2 本地曲库同步实施清单

### 其他
- 统一 rustls 客户端构造器并收口 ZT 同步 TLS 后端
- 同步移动端导航文档并清理废弃导航面板残留
- pnpm 升到 12.30.1（lockfileVersion 仍是 9.0，纯增量）
- TypeScript 7 作主包，测试改用 Node 的类型剥离
- 前端依赖刷新（Svelte 5.63 / Vite 8.4 / svelte-check 4.8）
- Tauri 升到 2.13.1，并接入官方 autostart 插件
- 基线升到 Node 26 LTS 与 Rust 1.100.1
- move the provider trait import into the test module
- drop the two unused imports CI flagged in registry
- ignore tmp/ for local evaluation clones
- dev 显示名断言改 ASCII，附改动画龙
- 双设备同步收敛演示（18 项）与 URL 编码收口，文档写入协议不变式
- seed the parent user row before the v1 fixture insert
- fix expected table order and make the assertion order-insensitive
- Merge pull request #101 from XuBuYuan17/DEV
- [LOOP] HANDOFF: 记录 PR-1..PR-6 全队列交接摘要
- Merge pull request #100 from XuBuYuan17/feat/music-provider-contract
- [LOOP] PR-5 feat(sources): 落地跨端统一音源契约 TrackKey / StreamInfo / SourceError
- Merge pull request #99 from XuBuYuan17/fix/android-notification-service-boundary
- [LOOP] PR-6 fix(android): 补齐通知权限申请并收口播放服务导出边界
- Merge pull request #98 from XuBuYuan17/chore/debug-gated-probes
- [LOOP] PR-4 chore(debug): 统一探针受 debug flag 门控并清理过时注释
- Merge pull request #97 from XuBuYuan17/chore/key-model-cache-isolation
- [LOOP] PR-3 feat(db): 迁移 v4 显式 source_kind/source_version 并加 native-audio 缓存上限
- Merge pull request #96 from XuBuYuan17/fix/url-cache-sensitive-data
- [LOOP] PR-2 fix(db): 签名直链仅保留内存并收口播放历史敏感字段
- Merge pull request #95 from XuBuYuan17/chore/tls-http-client-consolidation
- Merge pull request #94 from XuBuYuan17/feat/zt-sync-lyric-prefs
- Merge pull request #93 from XuBuYuan17/feat/zt-sync-local-frontend
- Merge pull request #92 from XuBuYuan17/feat/zt-sync-local-library
- Merge pull request #91 from XuBuYuan17/fix/mobile-player-transform-reveal
- Merge pull request #90 from XuBuYuan17/fix/player-open-release-flash
- Merge pull request #89 from XuBuYuan17/fix/mobile-revert-player-prewarm
- revert(player): 撤掉移动端播放器空闲预热，恢复展开时才挂载
- Merge pull request #88 from XuBuYuan17/fix/player-nav-remeasure-flash
- Merge pull request #87 from XuBuYuan17/docs/zt-sync-phase2
- Merge pull request #86 from XuBuYuan17/fix/lyrics-touch-and-countdown
- Merge pull request #85 from XuBuYuan17/feat/zt-account-prefs-sync
- Merge pull request #84 from XuBuYuan17/fix/mobile-warm-surface-leak
- Merge pull request #83 from XuBuYuan17/feat/pc-quality-badge
- Merge pull request #82 from XuBuYuan17/perf/player-surface-prewarm
- Merge pull request #81 from XuBuYuan17/perf/hand-cover-preload
- Merge pull request #80 from XuBuYuan17/perf/player-cover-preload
- Merge pull request #79 from XuBuYuan17/perf/mobile-backdrop-cleanup
- Merge pull request #78 from XuBuYuan17/chore/mobile-token-consolidation
- Merge pull request #77 from XuBuYuan17/chore/docs-mobile-nav-cleanup
- Merge pull request #76 from XuBuYuan17/fix/mobile-player-pullup-anim
- Merge pull request #75 from XuBuYuan17/feat/mobile-design-tokens
- Merge pull request #74 from XuBuYuan17/fix/android-webview-hand-deck
- Merge pull request #73 from XuBuYuan17/fix/android-webview-anim-paths
- Merge pull request #72 from XuBuYuan17/fix/compat-lint-and-residual
- Merge pull request #71 from XuBuYuan17/fix/android-webview-compat
- Merge pull request #70 from XuBuYuan17/fix/android-webview-flash
- Merge pull request #55 from XuBuYuan17/feat/local-commands
- Merge remote-tracking branch 'origin/DEV' into feat/local-commands
- Merge pull request #54 from XuBuYuan17/feat/lyric-prefs
- Merge remote-tracking branch 'origin/DEV' into feat/lyric-prefs
- Merge pull request #53 from XuBuYuan17/feat/accounts-lyric-prefs
- Merge remote-tracking branch 'origin/DEV' into feat/accounts-lyric-prefs
- Merge pull request #52 from XuBuYuan17/feat/sources-netease-provider
- Merge remote-tracking branch 'origin/DEV' into feat/sources-netease-provider
- Merge pull request #51 from XuBuYuan17/feat/local-sqlite-sources-eval
- Merge remote-tracking branch 'origin/DEV' into feat/local-sqlite-sources-eval
- Merge pull request #68 from XuBuYuan17/feat/autostart-setting
- Merge remote-tracking branch 'origin/DEV' into feat/autostart-setting
- Merge pull request #67 from XuBuYuan17/feat/zt-account
- Merge pull request #69 from XuBuYuan17/feat/design-system-closure
- Merge pull request #66 from XuBuYuan17/chore/pnpm-12-retry
- Merge pull request #65 from XuBuYuan17/chore/typescript-7-retry
- Merge pull request #64 from XuBuYuan17/feat/tray-icon-polish
- Merge pull request #63 from XuBuYuan17/chore/frontend-to-dev
- merge: Svelte 5.63 / Vite 8.4 / svelte-check 4.8 依赖刷新
- Merge pull request #59 from XuBuYuan17/chore/tauri-deps-refresh
- merge: 改用 dev 只出 deb 的方案，保住中文显示名
- Revert "test(build-workflow): dev 显示名断言改 ASCII..." 与 dev productName 改名
- merge: 带上 dev 命名与守卫断言修复
- merge: 带上 dev 包名修复
- merge: 带上 #59 的托盘编译修复
- Merge pull request #58 from XuBuYuan17/chore/toolchain-baseline-20261222
- Merge pull request #57 from XuBuYuan17/feat/hk-invite-codes
- Merge pull request #56 from XuBuYuan17/fix/hk-pocketbase-sync
- ci: add a cargo test workflow for src-tauri
- Merge pull request #50 from XuBuYuan17/main
- Merge pull request #49 from XuBuYuan17/fix/desktop-performance
- Merge pull request #48 from XuBuYuan17/fix/desktop-performance
- Revert "perf(player): drop lyric depth blur while the row stack is moving"
- Merge pull request #47: chore: sync v1.6.0 release back to DEV

## [1.6.0] - 2026-12-19

### 新增
- refine mobile transitions, quick menu and search polish
- add physical playlist hand deck and editorial home cards
- refine library and player surfaces across desktop and mobile
- restore pure-CSS ambient background with darkroom vignette and vinyl sheen
- draggable nav sheet with card-style layout
- tighten surface spring and allow per-controller overrides
- initialize optional Nagi bridge with app lifecycle
- publish authoritative ZTMusic lyrics and known upcoming tracks
- register local Nagi bridge
- register local Nagi bridge
- opt-in local Nagi snapshot publisher

### 修复
- refine carousel accessibility and image loading
- restore spring option, guard gesture DOM access, and linearize interrupted drag
- measure exact navigation exit travel
- type the tween transition driver
- restore legacy drag settle easing
- restore original cover FLIP geometry
- measure integrated dock as drag origin
- restore legacy click easing
- restore legacy swipe geometry
- restore legacy drag commit thresholds
- prevent duplicate integrated dock artwork
- avoid idle resume event on mount
- restore original sheet and cover transition
- measure cover target without panel offset
- keep translated panel visible at open endpoint
- resolve menu source check regressions
- align queue layout and entrance motion with runtime mode
- publish known shuffle order when a fresh round is pending
- clear dismissed nested picker and guard delayed focus restoration
- restore desktop menu focus to originating action after back

### 重构
- name measured nav travel consistently
- remove obsolete open tracking
- remove obsolete direction state
- remove obsolete translated sheet geometry
- extract dedicated mobile surface component
- use opaque translated surface and shared loading indicator
- unify song and player menu surfaces
- unify settings switches and login sheet handle
- share visible menu action focus restoration across player shells
- share secondary sheet handle and panel types
- unify mobile panel state without changing motion
- use shared context panels in PC player
- share context and secondary panel state between shells
- share mobile menu message lifecycle and timer reset
- share PC menu message lifecycle and cleanup
- share menu feedback lifecycle across desktop and mobile
- use shared favorite action on Android player
- use shared favorite action on desktop player
- share like and Bilibili favorite button across player shells
- use shared toggle control for feature switches
- extract accessible shared settings toggle switch
- reuse icon actions for queue header controls
- let shared icon action buttons keep host geometry classes
- share song menu action rows and sheet handle across runtimes
- support menu details and legacy icon geometry in shared action rows
- replace ambient background with static theme surfaces

### 文档
- clarify synchronous remeasure
- expose shared runtime compatibility rules to Codex agents
- require runtime-aware Windows WebView2 and Android WebView regression
- document optional Nagi desktop integration

### 其他
- consolidate local UI and Android updates
- update transition lifecycle wording
- verify measured nav handoff distance
- assert legacy sheet duration
- assert legacy tween timing and easing
- align controller test with legacy tween
- verify measured mini travel distance
- guard legacy transition easing
- guard legacy gesture thresholds
- verify legacy drag snap thresholds
- verify integrated artwork handoff
- assert integrated cover ownership
- drop obsolete translated panel assertions
- model dock navigation travel
- cover legacy sheet transition lifecycle
- assert restored panel after remeasure
- parse panel offset in fixture
- harden transformed cover fixture
- cover translated target measurement
- fix duplicate renderer binding
- align geometry checks with translated surface
- guard menu back order and focus restoration on both runtimes
- exercise menu focus restoration with detached and hidden actions
- guard shared panel state, nested back behavior and WebView gesture contracts
- prevent stale menu feedback timers across player shells
- guard shared favorite button and Android morph selectors
- verify reduced motion in extracted toggle component
- follow queue locator accessibility through shared icon action
- guard shared queue icon actions and settings toggle semantics
- correct literal regression assertions for shared song actions
- lock shared song menu actions and platform-specific sheet contracts
- Merge pull request #45: release sync DEV into main
- Merge pull request #43: UI system refactor
- Merge pull request #44 from XuBuYuan17/feature/mobile-player-surface-rebuild
- ci: keep feature builds manual-only
- ci: run source checks on feature branches
- Merge remote-tracking branch 'origin/DEV' into refactor/ui-system
- Merge pull request #40 from XuBuYuan17/feature/nagi-bridge
- Merge remote-tracking branch 'origin/DEV' into feature/nagi-bridge
- ci(android): omit Rust debug info from debug APKs

## [1.5.0] - 2026-12-08

### 新增
- morph both mobile dock styles into configurable navigation surface
- add queue undo, local dislike and live search suggestions
- unify like state and playback feedback
- polish shared lyrics, seeking and queue actions
- unify library profile layout with responsive visual slot
- rank API-issued CDN mirrors by bounded passive host health
- capture structured Bilibili backend and playback failures in app
- add low-resolution Alive Orb lyric background prototype
- edit real Bilibili folder title, description and privacy
- manage real Bilibili favorite memberships with explicit differential saves
- shared Bilibili favorite picker for playback and song menus
- independent Bilibili library and real folder management actions
- shared ambient lyric backgrounds with palette extraction and presets
- add short-lived circuit breaker for user-configured playback plugins
- separate README logo and generate contour-safe application icons
- add bounded foreground frame cadence diagnostics with mobile motion markers
- add opt-in playback diagnostics and redacted reports
- share native lyrics cache and synchronize cross-source lyrics
- shared audio and lyric selector with persistent tab views
- shared candidate search, confirmation and remembered cross-provider binding
- apply confirmed cross-platform bindings and recover to original source on failure
- resolve saved cross-provider IDs natively, without storing stream URLs
- wire cross-source selection through native contract and regression harness
- wire cross-source selection through native contract and regression harness
- wire cross-source selection through native contract and regression harness
- wire cross-source selection through native contract and regression harness
- resolve cross-provider selections and saved source preferences without changing track IDs
- resolve remembered matches with original-source fallback on lookup failure
- rank cross-platform candidates and resolve only selected provider IDs
- store validated cross-provider track bindings by canonical identity
- Media3 原生音源切换与失败恢复
- 双端音源与词源选择卡片
- polish app experience for v0.14.1
- 多音源歌词匹配系统，布局按朝向判定并适配小屏
- 登录态落盘，重启后不必重新扫码
- 双音源搜索、资料库唱片柜与云盘，补齐 B 站桌面播放
- add guest preview and Bilibili search foundations
- begin independent Bilibili session and source matching
- refine discovery and player interfaces
- add Zheting QR sign-in option and configure packaging
- integrate device pairing and refine player and discovery UI
- animate cold launch and refresh mobile, playlist and player surfaces
- animate the ZTmusic cold launch
- replace app icon with centered record artwork
- refine mobile artist and settings experience
- replace app icon with new artwork
- reveal mobile player drag handle on touch
- stack mobile song and player action sheets
- add playlist action to mobile player menu
- improve mobile library and listening sync
- two-row floating dock, unified menus and settings polish
- add floating dock, word lyrics and app update check
- integrate status bar with mobile pages
- adapt layout for landscape screens
- add loudness normalization and refine player UI
- slide playlist detail from the bottom and refine page surfaces
- converge library, daily history and report onto flat cards
- add playlist groups and collection cover motion
- share pages and interactions across layouts
- share categorized preferences across layouts
- unify player surface transitions with Motion
- expose playback source plugins
- expose playback source plugins
- add playback source plugin manager
- use source plugins as controlled fallback
- add pluggable playback source registry
- add optimized arm64 APK and mobile startup experience
- preserve system launch with shared adaptive portrait and first-frame splash handoff
- add compact daily, heart, roaming and private radar entrances
- share folded song poster
- allow cached song poster sharing
- expose cached share posters with FileProvider
- share song poster through native chooser
- generate folded record share poster
- add interactive playlist swipe-down dismissal
- mirror reference route transitions
- add reversible playlist cover motion
- add Bluetooth and island lyrics toggle
- wire Bluetooth lyric metadata into playback service
- publish current lyric through MediaSession title
- redesign Android desktop lyrics controls
- add overlay settings state model
- refine desktop lyrics settings and permission flow
- unify mobile music experience
- add native Media3 playback and mobile navigation
- improve mobile layouts and interaction motion
- add Android APK build workflow
- add dev builds and clean repository layout
- 完善播放体验与客户端功能
- 页面加载优化、听歌报告、歌词页交互重排
- refine desktop playback experience
- refine library playlist UI
- refine lyrics player UI
- refine frontend search and playlist UI

### 修复
- narrow dock element type across morph renderer callbacks
- keep navigation dismiss handle interactive through its drag
- prevent uncomposed frames during mobile player swipe handoff
- use shared radius and font weights in compact profile
- flatten narrow library profile card into one editorial surface
- cover polish edge cases and preserve swipe regression
- preserve list rendering boundary and unify previous/retry controls
- isolate mobile route stacking during playlist dismissal
- guard cloud cache and retire obsolete state styles with cascade checks
- unify page feedback and recover safely from list loading failures
- guard interrupted gesture completions and detached player transitions
- keep shared control styles scoped and update migrated control tests
- fall back across independent audio renditions and trace denied redirects
- accept bounded large Bilibili metadata and recover from blocked CDN redirects
- correct optional API error code regex syntax
- keep capture state across navigation and include OS error codes
- use Windows native TLS for CDN audio and classify transport failures
- reserve persistent desktop window chrome above app surfaces
- refresh edited Bilibili folder metadata and verify actual favorite selection UI
- refresh Bilibili folder counts and exercise real management UI in browser regression
- restore explicit Android desktop layout and guard against leaked template text
- remove leaked handler text from shared mobile playback controls
- preserve tuple types for parallel IndexedDB counts
- keep fallback cache accounting accurate and clear hot API cache with persistent data
- end outgoing player surface lifecycle on layout changes
- keep legacy online resume while rejecting ambiguous restored tracks
- preserve provider-scoped track identity across queue selection and restoration
- align Android startup test with generated adaptive foreground
- preserve pause intent during delayed queue preparation
- distinguish Media3 playback intent from observed playback state
- suppress resampling alpha outside icon silhouette
- retain architecture budgets and wire diagnostics into regression harness
- observe actual media playing events and avoid disabled native tracking
- bound lyric cache and cancel superseded fallback work
- preserve Windows icon alpha and fit Android adaptive launcher safe zone
- normalize media MIME parameters and tighten regression assertion
- retain validated same-rendition CDN mirrors and log resolution metadata
- validate CDN audio responses and align desktop media requests
- prevent stale switch completion from committing state
- wait for matching native transaction result rather than command acceptance
- commit source bindings only at Media3 READY and roll back failed or timed-out switches
- validate desktop candidate before replacing the current stream
- prepare replacement audio without interrupting current playback
- isolate lyric reset and file import across track changes
- reconcile source selection with playback state and preserve bindings on quality changes
- accept optional auth hooks when resolving remembered audio sources
- stable track identity for editing and lyric loading lifecycle
- stable track identity for editing and lyric loading lifecycle
- stable track identity for editing and lyric loading lifecycle
- preserve manually edited lyric keywords across native same-track snapshots
- 未登录的 /login/status 也被判成有效，导致 cookie 丢了不提示重登
- B 站 CDN 403 —— 工厂 UA 必须用浏览器 UA
- 允许 bili 音轨进原生队列，否则整条队列被拒
- B 站请求头只作用于 B 站音轨，不再全局影响网易云
- 手动搜索不再按当前曲目元数据过滤候选
- B 站 CDN 403 —— 原生播放器改用浏览器 UA
- 旧队列里 B 站曲目仍带 song 前缀，按 BV 号兜底解析
- B 站歌曲在原生播放器里解析失败导致整条播放卡死
- 迷你播放器上滑展开被页面滚动抢走手势
- localStorage 配额满时清接口缓存重试，设置不再静默丢失
- 桌面端 B 站歌曲无法播放
- validate search identity and shared styling
- smooth fullscreen player return to mini player
- keep daily history collection above its transition backdrop
- make mobile daily history a compact date browser
- keep player sheet stable when picking a playlist
- persist Android test APK signing identity
- accept the DEV branch name case-insensitively
- remove duplicate settings back control
- preserve layout and loudness defaults
- avoid unnecessary root layout measurement when no outgoing controls
- converge mobile search radii and skip dynamic values in the radius guard
- release startup class and load mobile shell in parallel
- preserve sessions across layout handoff
- prevent page action loops and render desktop menus
- keep shared artwork visible and clear desktop titlebar
- redesign mobile settings and set version to 0.14.0
- reject non-persistent SQLite backends
- harden playback recovery and async session handling
- remove visible startup animation
- restore mini player to lyrics transition
- tolerate iconless splash and exercise system media controls
- distinguish user HUD feedback from native hydration and bootstrap native theme
- coordinate splash reveal and restore native queues without service activation
- reveal first WebView frame without requiring a splash overlay
- allow WebView drawing under system splash and report landscape first frames
- release refreshed documents and respect disabled native motion
- type first-frame action and guard legacy animation API
- preserve explicit shuffle playback in recommendation playlists
- type cached continuations and show replenished songs in the playlist
- present personal recommendations as regular playlist cards and lists
- tighten mobile spacing and use outlined recommendation icons
- use shared radius tokens and accessible context menus
- apply library menu theme within existing header tracks
- restore pre-PR player cover transition and ease playlist flights
- keep comments sheet header interactive under nested focus management
- preserve outgoing playlist positioning across CSS cascade
- prevent comment compression and synchronize visible cover flights
- isolate comments and surface cover flights
- rebuild comments and shared cover motion
- narrow playlist surface frame
- unify comments and shared transitions
- isolate share file provider
- keep shared poster cache files immutable
- harden song poster share fallbacks
- keep hot comment composer above safe area
- align hot comment type weight with bundled fonts
- compact hot comment layout
- sync playlist hero playback with active track
- recover swipe dismiss when route import fails
- narrow playlist dismiss scroll host
- bind playlist play control to active queue tracks
- reverse playlist surface back to source cover
- toggle playlist hero play and pause state
- preserve player artwork aspect during lyric morph
- constrain action sheets to safe viewport
- flatten island lyric metadata hierarchy
- normalize artist and search overflow icons
- load interaction polish after panel styles
- restore panel motion and unify overflow controls
- redesign playlist dismissal motion
- keep diagnostic shell token-safe
- preserve navigation frame tuple contract
- redesign playlist return motion
- keep playlist transition surface opaque
- make playlist surface transitions opaque and smooth
- only show playlist record while playing
- install playlist record motion controller
- animate playlist cover as a spinning record
- keep shared cover return origin stable
- use request cursor for pagination completion
- make overlay permission state authoritative
- actively reconcile stuck loading state
- reconcile stale native playback snapshots
- align loading state with actual playback
- normalize prefetch ids
- bound initial and incremental track loading
- suppress startup-only 100 percent volume HUD
- keep mini player loading state consistent with playback
- recover WebView surface after background resume
- add non-destructive WebView resume repaint guard
- restore mobile listening stats and Android interactions
- avoid obsolete Android SDK tools package
- 统一歌词页 UI，优化滚动流畅性与面板动画
- playlist pagination, request races, cache retention, WebDAV timeouts
- recent plays use all-time record instead of week only
- offset fixed overlays below custom titlebar
- stabilize queue database and WebDAV caching
- align settings copy across PC and mobile
- restore SQLite on Tauri desktop and share runtime detection
- survive missing D-Bus and add media key fallback
- use bundled font weights in lyrics styles
- parse LRC timestamps without milliseconds
- pin resolved href to the base origin
- add Android mobile entry point
- build Android shared library

### 优化
- cancel stale queue layout work and guard cached list interactions
- suspend hidden lyric frames and report interaction-specific frame cadence
- skip redundant native media and playback state work
- coalesce concurrent cache budget maintenance
- reuse IndexedDB connection and await cache maintenance transactions
- unify morph artwork loading and skip palettes for fixed player backgrounds
- skip offscreen mobile playlist rendering and reuse date formatter
- reuse playlist sort results across search changes and precompute text keys
- avoid persistence on native state reads and reuse audio buffer sizing
- lazy-load noncritical mobile routes without changing page cache
- reuse warm cover preloads and limit unused image work
- keep cache trimming off response path and bound fallback scan memory
- bound persistent data cache with configurable budget and complete clearing
- skip unused artwork and sheet geometry; retain queue panel budget
- reduce lyric timeline scans and coalesce queue drag layout work
- reuse unchanged Android queues and keep lyric animation loop stable
- restore discovery and library snapshots on startup
- keep lyrics scroll quiet until damped cover motion settles
- restore damped cover choreography with compositor-only lyric reveal
- batch layout reads and avoid clipping scrolling lyrics during mode change
- snap initial lyric position during cover transition
- allow cancelling lyric scroll when cover mode returns
- simplify lyrics entrance animation
- remove branded splash and shorten Android launch
- render local shell before media connection and avoid duplicate queue parsing
- remove animated splash screen
- mount app without splash delay
- tighten player lyrics transition
- prewarm top playlist results
- track pagination cursor independently
- make prefetch cache progressive and bounded
- expose cache age for fresh-entry reuse
- cancel stale results and prefetch playlists
- prefetch details from library cards
- dedupe and prefetch playlist details

### 重构
- centralize calibrated timings and remove duplicate player menu animation
- extract mobile page bar and share overlay handles and action rows
- share page headings and icon actions; fix avatar fallback typing
- share profile avatar, identity badges and connection status
- share profile stat grid and preserve visual animation phase
- share more and back controls across player layouts
- simplify lyrics to one flowing cover palette and remove artwork shadows
- remove unused player close path and hidden lyric overlay
- share the actual player core layout and fix browser test contracts
- keep cache capacity policy outside the storage facade
- share player metadata, menu and lyric lifecycle under one surface host
- unify playback controls and seek bar across player layouts
- share lyric and artwork rendering with square cover geometry
- centralize source selection and isolate file playback recovery
- isolate playback request ownership and guard stale play promises and timers
- keep playlist cabinet within architecture budget
- remove redundant stored track ID parser and preserve architecture budget
- render artist tracks through playlist table
- defer router access for swipe dismissal
- keep shared surface easing scoped to cover geometry
- use dedicated settings page
- simplify mobile hierarchy and controls
- 移动端复用 PC 界面
- 移动端复用 PC 界面
- rename VolumeHud to PlayerHud
- split oversized UI into focused Svelte components
- migrate codebase from JavaScript to TypeScript
- drop dead error guard and broken cache stats wrapper

### 文档
- refresh README showcase images
- display the packaged rounded app icon in README
- rewrite README as a concise project introduction
- document single canonical icon source and actual artifact verification
- update Android build entry and preserve test signing instructions
- describe two consolidated workflow entries and explicit platform switches
- redesign README with modern layout
- restructure documentation with multi-source guide
- update CLAUDE.md references to new doc structure
- restructure documentation with multi-source guide
- document Android live preview
- define playback source plugin protocol
- update references after TypeScript migration
- soften backend URL and add a note from the author
- document Fedora build setup and correct letter-spacing rule
- add CLAUDE.md

### 其他
- keep only installer build and release management workflows
- regenerate application icon assets
- sync main into DEV
- remove obsolete PR9 rendering workflow
- remove completed one-off Android test packaging workflow
- remove one-off discovery test APK workflow after successful build
- settle shared navigation files before gesture work
- finalize shared navigation test batch
- finalize reversible shared surface batch
- keep reversible navigation regression coverage
- preserve reversible playlist navigation implementation
- remove Android support and refine desktop UI
- adopt TypeScript with svelte-check and strip-types test runner
- ignore generated Tauri mobile scaffold
- rebuild daily history with shared playlist layout
- remove classic mobile dock selection line
- animate mobile dock selection in both layouts
- remove duplicate library header actions on mobile
- enlarge mobile player drag handle
- synchronize floating mobile dock and mini player
- use playlist sheet motion for daily history
- restore cover waterfall for mobile liked music
- unify mobile playlist management sheets
- match mobile action sheets to queue palette
- align mobile player more sheet with song actions
- simplify mobile song action sheet
- align library appearance without changing layout
- load playlist layout polish
- tighten playlist hero hierarchy
- redesign mobile search hierarchy
- load unified action panel system
- unify compact floating action panels
- load mobile artist polish
- unify mobile artist page
- refine playlist record center label
- keep paused playlist record circular
- load playlist motion layer
- add playlist record playback morph
- unify mobile visual language
- load mobile search polish
- align mobile search with current surfaces
- align lyrics settings with design tokens
- refine lyrics player action overlay
- enlarge window title
- Apple Music-style flat cover grid and liked collage
- verify both mobile surfaces reset when switching layouts
- measure percentage radii in pixels and exercise shared surface host
- add real desktop and mobile player browser regression workflow
- validate native lyric payload identity, offsets and bounds
- exercise 206, 403 and ignored seek ranges via loopback HTTP
- guard large icon geometry and transparency against canonical logo
- inspect canonical and packaged icon alpha, geometry and resource selection
- keep desktop source panel width and flush shell edges
- reject invalid source transaction result payloads
- guard native commit and timeout rollback ordering
- cover failed candidate and cancelled source preparation
- guard shared source selector entrypoints and interaction structure
- preserve Android package and signing checks inside unified workflow
- assert unified workflow routing and release permission boundaries
- validate cross-source binding isolation and lyric keyword draft guard
- correct minimum-reveal geometry fixture
- lock damped cover timing and clip-free lyric reveal
- cover transition cancels lyric scroll frame
- update guards for weekly module removal from library
- use short synthetic session cookies
- cover playback source plugins
- parse named platform MediaSession playback states
- connect inspector only after native first-frame readiness
- observe locked playback through system MediaSession
- require secure keyguard during media-control acceptance
- use locked-screen hardware media keys on API 31
- dispatch MediaSession controls using shell identity
- establish playback position before checking cold restore
- attach playback acceptance to a fresh WebView process
- await silent restore independently from first-frame reveal
- select the current process WebView for each cold launch
- close inspected WebView context directly
- wait for library theme transitions before color assertions
- gate test APK on production browser rendering regressions
- serve fixture covers through an HTTP URL
- seed fixture through provider API
- measure real component rendering in Chromium
- align guards with isolated comments
- guard isolated comment columns
- guard rebuilt comment and return motion
- resolve playlist layout fixture from src
- guard compact playlist hero hierarchy
- keep comment composer visible
- guard poster share and hot comment layout
- lock playlist hero playback ownership
- preserve shared return coverage
- assert swipe-dismiss fallback helpers remain stable
- cover swipe-dismiss recovery path
- keep swipe dismiss regression coverage aligned
- cover swipe-down dismiss thresholds
- document shared cover reverse fallback
- cover reversible playlist surface navigation
- guard uniform player cover scaling
- guard sheet safe-area behavior
- lock single-tier island lyric metadata
- lock layered playlist back transition
- lock natural playlist return motion
- enforce splash-free immediate mount
- allow dedicated settings surface
- lock restrained mobile hierarchy
- cover unified action panel styling
- lock responsive player morph timing
- cover opaque playlist surface motion
- match record shape to playback state
- cover playlist record spin and reset
- extend shared cover DOM stub
- lock reference navigation motion
- cover Bluetooth and island lyric bridge
- update router cache mocks
- expire entries after their own creation time
- lock cursor-based completion policy
- cover independent pagination cursor
- cover cache freshness age
- cover overlay permission state transitions
- cover state reconcile cadence
- lock bounded loading policy
- lock buffering and playing state semantics
- make installer routing generic
- cover manual installer routing
- lock mobile PR desktop build routing
- cover resume transition cleanup
- Merge UI redesign and playback performance improvements into DEV
- Merge persistent desktop window chrome from UI into ui-performance
- ci: run existing UI browser regression on integration branch
- Merge UI and playback performance branches, preserving shared player surfaces and cache settings
- ci(ui): validate UI branch pushes without automatic packaging
- Merge DEV into main
- Merge pull request #35 from XuBuYuan17/feat/native-lyrics-engine
- Merge pull request #34 from XuBuYuan17/fix/windows-desktop-icon-alpha
- Merge Windows Bilibili audio proxy reliability fix into latest integration
- ci: exercise native audio proxy regression tests in Windows builds
- Merge icon pipeline audit into latest integration test branch (PRs #26, #31, #32)
- ci: expose icon audit failures without losing test installation artifacts
- ci: extract application and installer icons from real Windows and Android build outputs
- build: establish README icon as the sole generation source
- ui(library): enlarge desktop playlist cabinet covers and add a themed record display surface
- refine: keep desktop edge alignment within global CSS budget
- ui(desktop): enlarge source panel, add layered material and align shell to window edges
- ui(desktop): enlarge source panel, add layered material and align shell to window edges
- ui(desktop): enlarge source panel, add layered material and align shell to window edges
- ui(desktop): enlarge source panel, add layered material and align shell to window edges
- ux: only report success after source preparation acknowledgement
- types: validate native source transaction acknowledgements
- types: optional engine source preparation contract
- ux: avoid duplicate track metadata in desktop source popover
- ux: consolidate mobile player source menu entry while retaining lyric shortcut
- ux: open unified source selector from desktop and mobile player menus
- ux: open unified source selector from desktop and mobile player menus
- ux: inline lyric preview, persistent search controls and fixed apply footer
- ux: immediate source selection, compact candidates and fixed recording confirmation
- Merge DEV into feat/track-source-binding
- Merge pull request #30 from XuBuYuan17/DEV
- Merge pull request #29 from XuBuYuan17/chore/unify-workflows
- ci: remove superseded workflow entry after consolidation
- ci: remove superseded workflow entry after consolidation
- ci: consolidate version preparation and merged release tagging with job-level privileges
- ci: unify Windows Linux and Android packaging under Build Installers
- Merge pull request #27 from XuBuYuan17/DEV
- merge: consolidate multi-source development into main
- Merge DEV into multi-source branch
- WIP: LX 音乐源支持（协议、播放、设置页与测试）
- ci: build installers on DEV pushes too
- refine mobile discovery and player presentation
- refine(mobile): smooth cover transitions
- Merge remote-tracking branch 'origin/fix/mobile-cover-lyrics-jank-20261110' into DEV
- Merge branch 'codex/playlist-groups' into DEV
- ci(android): remove one-off damping comparison workflow after run started
- ci(android): one-off APK to compare damping and cover-to-lyrics reveal
- ci: remove one-off APK workflow after starting test build
- ci: one-off Android arm64 APK build for cover/lyrics performance verification
- ci(android): restore manual-only official APK workflow
- ci(android): use debug APK for temporary PR validation
- ci(android): trigger a one-off arm64 test APK build for mobile animation fix
- Merge branch 'codex/shared-settings': share categorized settings across layouts
- Merge pull request #18: shared pages and mobile player interactions
- Merge pull request #15 from XuBuYuan17/feat/playback-source-plugins
- ci: allow manual installers from feature branches
- Merge pull request #11 from XuBuYuan17/codex/android-arm64-release
- Merge pull request #9 from XuBuYuan17/fix/mobile-ui-polish
- ci(android): keep emulator root retry in one runner command
- ci(android): use the native WebView inspection connector for startup checks
- ci(android): enable emulator WebView inspection and bound startup log output
- ci(android): stop stale emulator log collectors and unblock bounded diagnostics
- ci(android): collect bounded startup diagnostics using the existing APK
- ci(android): inspect the verified APK across Android versions without rebuilding it
- ci: remove one-off library preview APK trigger
- ci(android): remove completed one-off cover-restore test build
- ci(android): remove completed one-off PR9 test build workflow
- ci(android): isolate requested PR9 test build and preserve manual-only APK policy
- ci(android): correct browser-check gate condition
- ci(android): remove temporary visible motion workflow
- ci(android): build visible motion test
- ci(android): remove temporary revised build workflow
- ci(android): build revised PR9 interaction test
- ci(android): remove temporary PR9 build workflow
- ci(android): build PR9 interaction fixes
- ci(android): remove temporary APK upload workflow
- ci(android): retry direct APK transfer
- ci(android): use fallback direct APK host
- ci(android): retry direct APK upload endpoint
- ci(android): upload direct PR9 test APK
- ci(android): publish direct PR9 test APK
- ci(android): remove temporary PR9 build workflow
- ci(android): build PR9 test APK
- ci(android): restore manual-only APK workflow
- ci(android): trigger PR test APK build
- revert(mobile): keep playlist playback ownership behavior
- ci(android): restore manual-only trigger
- ci(android): trigger one-off APK build
- ci(android): restore manual APK trigger
- ci(android): trigger latest APK after verified source checks
- ci(android): restore manual APK trigger
- ci(android): trigger latest remote APK build
- ci(android): restore manual-trigger invariant
- ci(android): restore manual APK trigger
- ci(android): run one-shot test APK build
- ci(android): allow one-shot branch APK trigger
- ci(android): restore manual APK trigger
- ci(android): trigger one test APK build
- ci: default to source checks only
- ci: make installer builds opt-in
- ci: skip desktop installers for mobile PR branches
- Merge pull request #4 from XuBuYuan17/codex/mobile-layout-issue-1
- Merge pull request #2 from XuBuYuan17/codex/mobile-layout-issue-1
- Add desktop titlebar and cache page snapshots
- Merge remote-tracking branch 'origin/main'
- ci: sign Android release APK
- ci: build Android arm64 APK only
- ci: add Android APK build

## [1.4.1] - 2026-08-19

### 修复

- 修复搜索结果分类栏文字被裁切，以及桌面悬浮播放栏过度胶囊化的问题。
- 修复 Windows 快捷设置显示“未知应用”和可执行文件路径、并重复出现两条媒体会话的问题；Windows 现统一使用绑定主窗口的原生 SMTC，并补齐 AUMID、封面和延迟注册。
- 修复原生 SMTC 在 Tauri 窗口创建前读取 HWND，导致 Windows Release 启动即以 `0xc0000409` 退出的问题。

### 变更

- 将全局圆角收敛为 `6/8/12/16/20px` 五档语义令牌，统一桌面、移动端、搜索、歌词、播放器和弹窗布局，并增加自动规范检查。
- 拆分全局 CSS，补充结构化 UI 设计与开发规范。
- 新增音乐服务 Provider 契约和网易云适配器，搜索、歌词、详情与播放源解析改用统一服务边界，为接入其他 API 服务预留能力。
- Tauri IPC 改为 provider-aware 请求，并收紧 API 主机白名单与生产 CSP。

### 内部

- 增加 Provider、适配器、架构边界和圆角规范测试；移除未直接使用的 Rust `tokio` 依赖。

## [1.4.0] - 2026-08-17

### 修复

- 修复生产版歌词页空白：`main.js` 布局 CSS 由变量路径动态 `import()` 改为静态导入。Vite 生产构建无法静态分析变量路径，`app-pc.css` 未被打包，`.ly-pc-player { display: contents }` 规则丢失导致左右栏垂直堆叠、歌词溢出视口
- 修复 Windows 本地打包失败（`os error 2`）：`tauri:build` 显式指定 `--target x86_64-pc-windows-gnu`（用户级 `.cargo/config.toml` 设置了 `build.target`，tauri CLI 默认去 `target/release/` 找不到 exe）；`bundle.targets` 改为 `["nsis"]` 跳过 MSI
- 修复移动端设置页「歌词背景模糊」「歌词文字模糊」关闭后开关仍显示"开"：`setBooleanSetting` 返回归一化字符串，而 `'false'` 是 truthy，移动端漏写 `=== 'true'`（PC 端已有，两份实现漂移）。需离开设置页再进入才显示正确
- 修复 PC 设置页 Cookie 检测的定时器在组件销毁后仍回写状态：改用与移动端一致的 `safeTimeout`
- 修复设置页版本号显示错误：PC 端写死 `1.3.0`、移动端写死 `0.1.0`（与真实版本差三个 minor），现均改为读 `package.json`

### 变更

- 界面主字体改为随包分发的 **HarmonyOS Sans SC**（Regular 400 / Medium 500 / Bold 700 三档）。此前字体栈里没有任何中文字体，89.6% 的中文界面文字全部落到栈末 `sans-serif` → 在中文 Windows 上被解析为微软雅黑（只有三档字重、hinting 为小字号优化、大字号发虚），是"廉价网页感"的主要来源
- 全局字重收敛到打包的 400/500/700 共 65 处：`600 → 500`（小字号 UI 文本，Medium 已足够醒目），`650~860 → 700`（标题类统一 Bold）。此前 `750/760/780/800/820/850` 六档在任何非可变字体上都会被舍入或合成假粗体。副作用是这几档间的细微层级消失，改由 font-size + color 承担
- 修复开屏到应用的字体跳变：`index.html` 的 body 字体栈原为 Apple 优先、`app.css` 为 Segoe 优先，两者从未对齐；现统一
- 大字号标题补齐光学字距收紧：14 处 `font-size >= 22px` 的标题此前 `letter-spacing: 0` 或未设置，字号越大越发散（`.home-listen-copy h1` 达 72px、`.music-discovery-header h1` 38px）。按项目既有梯度补负字距；`clamp()` 流体字号用 `em` 以便收紧量随字号缩放。歌词正文 `.ly-line-text` 的正字距是为长句可读性有意为之，白名单排除

- 设置页逻辑抽出为 `composables/useSettings.svelte.js`，PC 与移动端共用一份实现（两套模板保留，class 体系不同）。两边 `<script>` 从 174/177 行降至 10/11 行，消除了导致上述 bug 的重复
- 清理 `app.css` 中零引用的废弃样式：删除 187 条规则、7561 → 6229 行（-1332），构建产物 CSS 269.3 → 255.0 kB（gzip 43.2 → 40.9 kB）。主要是已废弃的 `home-taste-*` / `explore-card-*` / `ly-menu-*` / `ly-picker-*` / `mobile-mini-*` 等模块残留

### 内部

- `bootstrap.test.js` 改为守「布局 CSS 必须静态导入」，替换掉引用已删除的 `loadLayoutCss` 而失效的断言
- 新增 `settings-boolean.test.js`：锁定布尔设置项取值契约（`setBooleanSetting` 返回字符串，必须 `=== 'true'` 收敛）
- 新增 `scripts/find-dead-css.mjs` + `scripts/prune-dead-css.mjs`：扫描并删除无引用的 CSS 规则，配 `prune-dead-css.test.mjs` 自检（空死名单必须恒等）
- `run-tests.mjs` 现在也收集 `scripts/*.test.mjs`，此前构建工具的自检不会被执行
- 新增 `type-scale.test.js`：守住「大字号标题必须收紧字距」+「流体字号用 em 收紧」，防止回归
- 新增 `font-weight.test.js`：守住「字重只能是打包的 400/500/700」+「@font-face 与字体栈正确接入」+「index.html 与 app.css 字体栈一致」
- 新增 `scripts/converge-font-weight.mjs`（字重收敛，覆盖三个 CSS + 组件 `<style>`）与 `scripts/verify-font-integrity.ps1`（校验随包 ttf 与原始 zip 逐字节一致，满足许可证禁止修改的要求）
- 「关于」页新增字体声明区块（HarmonyOS Sans 许可证要求在软件内显著声明，勿删）
- 新增 `version-display.test.js`：守住「版本号必须读 package.json，模板里不得硬编码」

## [1.3.0] - 2026-07-22

### 新增

- 全局 Toast 通知系统：操作反馈、错误分类提示（网络/登录/超时/VIP）
- 键盘快捷键帮助面板：按 `?` 显示所有快捷键
- 播放队列"下一首播放"：将歌曲插入到当前播放之后
- 播放队列拖拽排序：HTML5 拖拽调整播放顺序
- 页面切换过渡动画：fade 150ms 平滑过渡

### 修复

- 修复 `_handleEnded` 定时器泄漏：destroy 后自动切歌导致状态冻结
- 修复 `restore()` 无 fallback：恢复会话时后台填充更多 URL
- 修复 `PlayerBar` 歌词 effect 竞态：快速切歌时歌词不加载
- 修复 `checkLoginStatus` 竞态：100ms 内重新登录被误清
- 修复 `MobileApp` $effect 状态循环依赖
- 修复 `PlaybackControls` 嵌套 $effect 重复注册
- 修复 `SongListActions` onBindRow 反复触发重渲染
- 修复移动端 UI 布局 15 项问题（头像定位、歌词溢出、空状态等）
- 删除 ~561 行死代码（旧移动端歌词页样式）

### 可访问性

- 全屏歌词页 focus-trap：焦点锁定在弹窗内
- 歌词区域 `aria-live="polite"`
- "跳到主要内容" skip-link

## [1.2.0] - 2026-07-21

### 修复

- 修复 Android CI patch 脚本 no-op 误判导致 APK 构建失败

## [1.1.0] - 2026-07-10

### 新增

- 桌面端单实例运行：再次启动时聚焦已有窗口，避免多开
- 桌面端窗口状态记忆：记住窗口大小与位置
- PC 全局键盘快捷键：播放/暂停、上一首/下一首、音量增减、静音、快进/快退
- 移动端启动前同步标记 `mobile-runtime`，消除样式闪烁（FOUC）

### 优化

- 重构响应式布局：按视口宽度判定 PC/移动，切换时联动侧栏收展
- 增强错误处理与 PC/移动端设置页、消息页交互

## [1.0.0] - 2026-07-10

### 新增

- 首个正式版本：网易云音乐第三方桌面/移动客户端
- 支持 Windows（NSIS）、Linux（deb·rpm）、Android（apk）与 Web 平台
- 登录、浏览与发现、播放、体验等核心功能
