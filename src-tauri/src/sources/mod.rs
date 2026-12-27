//! 多音源抽象层：统一模型、Provider 契约、注册表调度与回退，以及各源的具体实现。
//!
//! 每个 Provider 都必须把请求走 Rust 侧 reqwest 直连，不引入中转服务或本地 HTTP 代理。
//! 已接入：`netease`（WEAPI 本地直连）。`qq` / `kuwo` / `bilibili` / `webdav` 后续按同一契约补。

pub mod contract;
pub mod netease;
pub mod normalize;
pub mod provider;
pub mod registry;
pub mod types;

pub use normalize::{normalize_artists, normalize_title, same_track, MAX_DURATION_DIFF_MS};
pub use contract::{default_registry, TrackKey, DEFAULT_SOURCE_VERSION};
pub use provider::{BoxFuture, MusicSourceProvider};
pub use netease::{NeteaseAuth, NeteaseProvider};
pub use registry::{candidate_query, Registry, DEFAULT_SOURCE_BUDGET};
pub use types::{
    LyricPayload, MultiSearch, PlaylistPage, PlaylistRef, Quality, ResolvedStream, SearchPage, SearchQuery, SourceError,
    SourceKind, SourceOutcome, SourceStatus, StreamInfo, StreamRequest, TrackMeta,
};
