//! 统一音源 Provider 契约。
//!
//! 这里刻意**不**引入 `async-trait`：对象安全的异步方法只需要一个 `BoxFuture` 别名，
//! 手写一行即可，不必为此多拉一个过程宏依赖。四个能力全部返回 `Result`，
//! 不支持的能力返回 `SourceError::Unsupported`，任何情况下都不允许 panic。

use std::future::Future;
use std::pin::Pin;

use crate::sources::types::{
    LyricPayload, PlaylistPage, PlaylistRef, SearchQuery, SourceError, SourceKind, StreamInfo, SearchPage,
};

pub type BoxFuture<'a, T> = Pin<Box<dyn Future<Output = T> + Send + 'a>>;

pub trait MusicSourceProvider: Send + Sync {
    /// 该 Provider 对应的音源，同时决定它处理哪些 `track_uid` 前缀。
    fn kind(&self) -> SourceKind;

    /// 未登录/未配置的源应当返回 false，注册表会整体跳过它而不是每次都超时。
    fn is_enabled(&self) -> bool {
        true
    }

    fn search(&self, query: SearchQuery) -> BoxFuture<'_, Result<SearchPage, SourceError>>;

    fn get_stream_url(&self, track_uid: &str, quality: &str) -> BoxFuture<'_, Result<StreamInfo, SourceError>>;

    fn get_lyrics(&self, track_uid: &str) -> BoxFuture<'_, Result<LyricPayload, SourceError>>;

    fn get_playlist(&self, playlist: PlaylistRef) -> BoxFuture<'_, Result<PlaylistPage, SourceError>>;
}
