//! 多音源抽象层：统一模型、Provider 契约、注册表调度与回退，以及各源的具体实现。
//!
//! 逐语义搬自 `src-tauri/src/sources/`（模块划分与公开门面一一对应）：[`types`]（统一
//! 模型与错误分类）、[`normalize`]（回退换源用的文本归一化）、[`provider`]（Provider
//! 契约）、[`registry`]（并发聚合搜索、单源故障隔离、灰歌回退换源）、[`contract`]
//! （跨端统一曲目键与默认注册入口）、[`netease`]（网易云 WEAPI 本地直连 Provider 与
//! 纯算法 [`netease::crypto`]）。
//!
//! 原模块不依赖 Tauri：`netease` 走的是 `reqwest` + `serde_json`，注册表只依赖 tokio
//! 的 timer 与 `futures-util::future::join_all`，所以整块都原样迁入；唯一新增的是
//! 同步 FFI 分发入口 [`zt_core_sources_invoke`]（方法表与协议见 [`ffi`] 模块注释）。
//!
//! 每个 Provider 都必须把请求走 Rust 侧 reqwest 直连，不引入中转服务或本地 HTTP 代理。
//! 已接入：`netease`（WEAPI 本地直连）。`qq` / `kuwo` / `bilibili` / `webdav` 后续按同一契约补。

pub mod contract;
pub mod netease;
pub mod normalize;
pub mod provider;
pub mod registry;
pub mod types;

mod ffi;

pub use contract::{default_registry, TrackKey, DEFAULT_SOURCE_VERSION};
pub use ffi::zt_core_sources_invoke;
pub use netease::{NeteaseAuth, NeteaseProvider};
pub use normalize::{normalize_artists, normalize_title, same_track, MAX_DURATION_DIFF_MS};
pub use provider::{BoxFuture, MusicSourceProvider};
pub use registry::{candidate_query, Registry, DEFAULT_SOURCE_BUDGET};
pub use types::{
    LyricPayload, MultiSearch, PlaylistPage, PlaylistRef, ProviderInfo, Quality, ResolvedStream,
    SearchPage, SearchQuery, SourceCapabilities, SourceError, SourceKind, SourceOutcome,
    SourceStatus, StreamInfo, StreamRequest, TrackMeta,
};
