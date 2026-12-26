//! 多音源抽象层（PR-B）：统一模型、Provider 契约、注册表调度与回退。
//!
//! 本模块目前**不含任何真实音源实现**——具体 Provider 从 PR-C 起逐个接入，
//! 每个源必须把请求走 Rust 侧 reqwest 直连，不引入中转服务或本地 HTTP 代理。

pub mod normalize;
pub mod provider;
pub mod registry;
pub mod types;

pub use normalize::{normalize_artists, normalize_title, same_track, MAX_DURATION_DIFF_MS};
pub use provider::{BoxFuture, MusicSourceProvider};
pub use registry::{candidate_query, Registry, DEFAULT_SOURCE_BUDGET};
pub use types::{
    LyricPayload, MultiSearch, PlaylistPage, PlaylistRef, Quality, ResolvedStream, SearchPage, SearchQuery, SourceError,
    SourceKind, SourceOutcome, SourceStatus, StreamInfo, StreamRequest, TrackMeta,
};
