# 跨端统一音源契约（PR-5）

本文件冻结 Rust `sources/`、前端 `lib/music/` 与 Android `StreamResolver.kt` 之间共享的最小字段语义，供后续逐源迁移；不改变现有四份取流实现的运行行为。

## 1. 契约类型

- **TrackKey**（Rust `src-tauri/src/sources/contract.rs`，前端 `src/lib/music/contract.ts`）
  - JSON：`{ "source": "ncm" | "qq" | "kuwo" | "bili" | "local" | "webdav", "sourceId": string, "sourceVersion": number }`
  - `sourceVersion` 缺省为 1，对应数据库迁移 v4 的 `source_version` 列；用于将来来源接口升级时隔离缓存与快照
  - 与 `track_uid = "{source}:{sourceId}"` 同构，解析只按第一个冒号切分（WebDAV id 可含冒号）
  - Rust：`TrackKey::parse` / `from_parts` / `track_uid()`；未知源返回 `SourceError::Unsupported("unknown source")`，格式错误返回 `SourceError::Parse`
  - 前端：`parseTrackKey` / `formatTrackKey` / `trackKeyOfStream`
- **StreamInfo**（Rust `sources/types.rs`，前端 `contract.ts` 同名镜像）
  - 字段：`trackUid`, `url`, `quality`, `format`, `headers: [name, value][]`, `expiresAtMs`
  - 前端既有 `PlayStream`（`level` / `cacheable` / `loudnessAttenuationDb`）在迁移时映射：`level → quality`，补充 `format` / `expiresAtMs`；`headers` 仅交给播放器，不落盘、不进同步
  - Rust `StreamInfo::track_key()` 返回归一化后的 `TrackKey`
- **SourceError**（Rust `sources/types.rs`，前端 `contract.ts` 按 serde 外部标签形状解析）
  - 错误码：`unsupported` / `timeout` / `network` / `http_status` / `auth_expired` / `upstream` / `no_playable_stream` / `parse` / `storage` / `exhausted`
  - `retryable` 与 Rust `SourceError::is_switchable()` 同义：仅 `timeout`、`no_playable_stream`、`upstream`、`http_status` 403/404/429/5xx 可换源重试
  - 前端 `parseSourceError(value)` 兼容 Rust 序列化形状（单元变体字符串、newtype `{Variant: payload}`、元组 `{Upstream: [code, message]}`）

## 2. 基础注册

- Rust：`sources::default_registry(http, auth)` 集中注册已接入 Provider（当前为 `netease`），`lib.rs` 启动时调用；后续 `qq`/`kuwo`/`bili`/`webdav` 在此追加，不散落到命令层
- 前端：`musicProviders` 注册 `netease` / `bilibili`；`PROVIDER_SOURCE_KIND` 显式映射 provider id → 契约 sourceKind（`netease → ncm`、`bilibili → bili`），`sourceKindForProvider()` 供适配层使用
- Android：`ztmusic://` 的 track 路径继续使用既有 `source:id` 语义；`native-audio` 缓存键已改为 `source:id` 的 SHA-256（PR-3）

## 3. 迁移清单与 Kotlin `StreamResolver.kt` 收口边界

四份取流解析保留现状，按以下边界逐步收口（每个源单独 PR，不改公共路径）：

| 实现 | 位置 | 目标角色 | 迁移方向 |
| --- | --- | --- | --- |
| Rust `sources/netease` | `src-tauri/src/sources/netease/mod.rs` | 桌面/统一取流主力 | 已实现契约，继续作为 `default_registry` 的 Provider |
| Rust `bilibili.rs` + `bili_audio.rs` | `src-tauri/src/bilibili.rs`、`bili_audio.rs` | 桌面 B 站 + `biliaudio:` 代理 | 解析逻辑收进 `MusicSourceProvider` 实现；`bili_audio` 只负责 Range 代理与镜像 |
| 前端 `providers/bilibili.ts` | `src/lib/music/providers/bilibili.ts` | 前端能力门面 | 保持 search 适配；取流结果映射到 `StreamInfo` |
| Android `StreamResolver.kt` | `plugins/tauri-plugin-zt-player/android/src/main/java/StreamResolver.kt` | **仅 Android Media3 直连解析** | 保留 Kotlin 直连（不经 Rust IPC/回环代理）；响应字段按 `StreamInfo` 语义对齐：`trackUid/source/url/quality/headers/expiresAtMs`；不再新增第二套解析规则，跨源绑定解析继续限定在当前数据源适配层 |
| 前端 LX 自定义音源 | `src/lib/player/lx-web-runtime.ts` | 用户脚本沙箱（独立路径） | 不纳入本次契约迁移；其输出仍按 `PlayStream` 走既有解析链 |

迁移完成判据（后续 PR 用）：同一源在桌面与 Android 得到一致的 `TrackKey`/`StreamInfo`/`SourceError` 语义；`headers` 与签名 URL 仅内存/请求级使用，不落盘。
