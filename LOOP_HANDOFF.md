# LOOP_HANDOFF — ZTmusic 自动化迭代交接摘要

- 基线：`b37247a`（DEV）
- 完成时间：2026-12-27
- 队列：PR-1 → PR-2 → PR-3 → PR-4 → PR-6 → PR-5（全部完成并合入 `DEV`）
- 最终 `DEV` 合并提交：`6701800`（PR #100）

## 各 PR 结果

| PR | 内容 | PR / 合并提交 | 验收 |
| --- | --- | --- | --- |
| PR-1 | TLS 收口：`http_client()`/`http_client_builder()` 显式 rustls；`sync.rs` 改用统一客户端；`Cargo.toml` 注释说明 Windows `bili_audio` Schannel 回退 | #95 / `82da575` | 本地 `pnpm check` 0 errors、`pnpm test` 229/229；CI `Source checks` + `cargo test (windows-x64)`（含 `cargo check`）通过；Windows 目标 native-tls 无新增，Linux 目标无 native-tls |
| PR-2 | 签名播放直链仅内存 LRU（200 条），不落 SQLite/IndexedDB/localStorage；启动清历史 `song_urls` 与 `play_history` 的 `remote_url/webdav_base_url/webdav_username`；新增历史不写敏感字段；登出清缓存 | #96 / `6e7b77f` | `cache.test.ts`、`persistence.test.ts` 退出码 0；`pnpm test` 229/229；CI Source checks 通过 |
| PR-3 | schema v4：`favorites`/`playlist_tracks` 显式 `source_kind`+`source_version`（回填 + 触发器），`lyric_match_prefs` 补 `source_version`；`ZtPlayerPlugin` native-audio LRU（128 文件/256MB）+ 过期 `.part` 清理；`android-engine` 缓存键改 `source:id` 哈希 | #97 / `ebecaa4` | 本地 Node SQLite 验证迁移/触发/隔离；Rust 新增单测经 CI `cargo test (windows-x64)` 通过；`pnpm test` 229/229 |
| PR-4 | 探针 debug 门控：`playback_capture.rs` 仅 debug/dev-channel 采集，发布返回 disabled 空快照；`frame-diagnostics.ts` 仅 DEV 或 `localStorage.debug_diagnostics='true'` 采集；Kotlin `PlaybackDiagnostics.enabled()` 统一门控；`outbox.rs` 过时注释更新 | #98 / `4a8c1df` | `frame-diagnostics.test.ts` 退出码 0；`pnpm test` 229/229；CI Source checks + cargo test 通过 |
| PR-6 | Android 清单声明 `POST_NOTIFICATIONS`；`PlaybackService` 改 `exported=false`；`MainActivity` Android 13+ 运行时申请通知权限；`docs/guides/android.md` 增加真机复核清单 | #99 / `12fbd44` | `android-native.test.mjs`、`android-startup.test.mjs`、`pnpm test` 229/229；云端 Android debug 构建成功（首次 Maven 429，重跑通过） |
| PR-5 | 跨端统一音源契约：Rust `sources/contract.rs`（`TrackKey`、`StreamInfo::track_key()`、复用 `SourceError`、`default_registry()`）；前端 `lib/music/contract.ts` + `contract.test.ts`；`docs/design/music-provider-contract.md` 含 Kotlin `StreamResolver.kt` 收口边界与迁移清单 | #100 / `6701800` | `contract.test.ts` 退出码 0；`pnpm test` 230/230；`pnpm build` 通过；CI Source checks + cargo test 通过 |

## 本轮未改动 / 后续事项

1. **未重新构建并安装双端安装包**：本轮 PR-1..PR-5 只完成代码与 CI 验证。PR-6 仅验证了 Android debug 构建；如需发版/安装包，需要重新触发 `Build Installers` 并做真机回归（见下）。
2. **真机复核清单**：`docs/guides/android.md` 的「通知权限与媒体服务边界（PR-6 真机复核清单）」需在 Android 13+ 真机执行（权限弹窗、通知媒体控制、拒绝权限后播放、`dumpsys package` 确认 `exported=false`、后台/蓝牙/悬浮歌词回归）。
3. **后续迁移（非本轮）**：
   - 将 `bilibili.rs`/`bili_audio.rs` 与前端 bilibili 取流逐步收进 `MusicSourceProvider` 契约
   - Android `StreamResolver.kt` 按 `docs/design/music-provider-contract.md` 对齐 `StreamInfo` 字段语义，不新增第二套解析规则
   - 新源接入统一走 Rust `sources::default_registry` 与前端 `PROVIDER_SOURCE_KIND`
4. **已知环境限制**：本地无 MSVC 链接器（Git Bash `link.exe` 冲突），Rust 编译/测试均由 CI `cargo test (windows-x64)` 验证；Kotlin/Manifest 编译由云端 Android debug 构建验证。
5. **CI 波动**：Android 云端构建偶发 Maven/Robolectric 依赖下载 429/超时，失败后重跑即可，不是代码问题。

## 架构红线遵守情况

- 未新增外部依赖、未引入 QuickJS/rquickjs/WASM 热更源、未新增外部中转服务
- Rust 普通网络客户端统一显式 rustls；Windows 仅保留 `bili_audio` Schannel 回退并注释说明
- 所有提交均带 `[LOOP] PR-X` 前缀，范围限定在对应 PR 文件与测试
