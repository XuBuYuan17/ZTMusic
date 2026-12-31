//! 跨端统一音源契约（Rust / 前端 / Android 共用的字段语义）。
//!
//! 本模块是契约层而非新实现：`TrackKey` 统一 `{source}:{source_id}` 的解析与版本号，
//! `StreamInfo` / `SourceError` 复用 `types.rs` 的既有定义（所以不会破坏现有 Provider），
//! 只补充统一注册入口与跨端一致的序列化形状。前端镜像见 `src/lib/music/contract.ts`。

use std::sync::Arc;

use serde::{Deserialize, Serialize};

use crate::sources::types::{SourceError, SourceKind, StreamInfo};
use crate::sources::{NeteaseAuth, NeteaseProvider, Registry};

pub const DEFAULT_SOURCE_VERSION: u32 = 1;

/// 跨端曲目键：与 `track_uid` 同构（`{source}:{source_id}`），额外显式携带源版本。
/// 解析只按第一个冒号切分，`webdav` 等含冒号的 id 原样保留。
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrackKey {
    pub source: SourceKind,
    pub source_id: String,
    #[serde(default = "default_source_version")]
    pub source_version: u32,
}

fn default_source_version() -> u32 {
    DEFAULT_SOURCE_VERSION
}

impl TrackKey {
    pub fn from_parts(source: SourceKind, source_id: &str) -> Result<Self, SourceError> {
        if source_id.is_empty() {
            return Err(SourceError::Parse("empty source id".into()));
        }
        Ok(TrackKey {
            source,
            source_id: source_id.to_string(),
            source_version: DEFAULT_SOURCE_VERSION,
        })
    }

    pub fn parse(track_uid: &str) -> Result<Self, SourceError> {
        let (prefix, source_id) = track_uid
            .split_once(':')
            .ok_or_else(|| SourceError::Parse("missing source separator".into()))?;
        let source =
            SourceKind::from_prefix(prefix).ok_or(SourceError::Unsupported("unknown source"))?;
        Self::from_parts(source, source_id)
    }

    pub fn track_uid(&self) -> String {
        format!("{}:{}", self.source.as_str(), self.source_id)
    }
}

impl std::fmt::Display for TrackKey {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}:{}", self.source.as_str(), self.source_id)
    }
}

impl StreamInfo {
    /// 取流结果自带的 `track_uid` 归一成统一曲目键。
    pub fn track_key(&self) -> Result<TrackKey, SourceError> {
        TrackKey::parse(&self.track_uid)
    }
}

/// 基础注册入口：集中注册已接入的 Rust 侧 Provider；新增源只在这里或调用方追加。
/// 目前只有网易云直连 Provider（`qq` / `kuwo` / `bili` / `webdav` 待按同一契约接入）。
pub fn default_registry(http: reqwest::Client, auth: Arc<NeteaseAuth>) -> Registry {
    Registry::new(vec![Arc::new(NeteaseProvider::new(http, auth))])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn track_key_round_trips_and_keeps_colons() {
        let key = TrackKey::parse("webdav:https://host:8443/a.mp3").unwrap();
        assert_eq!(key.source, SourceKind::WebDav);
        assert_eq!(key.source_id, "https://host:8443/a.mp3");
        assert_eq!(key.source_version, DEFAULT_SOURCE_VERSION);
        assert_eq!(key.track_uid(), "webdav:https://host:8443/a.mp3");
        assert_eq!(key.to_string(), "webdav:https://host:8443/a.mp3");
        let round = TrackKey::parse(&key.track_uid()).unwrap();
        assert_eq!(round, key);
    }

    #[test]
    fn track_key_rejects_malformed_and_unknown_sources() {
        assert!(matches!(
            TrackKey::parse("nocolon"),
            Err(SourceError::Parse(_))
        ));
        assert!(matches!(
            TrackKey::parse("ncm:"),
            Err(SourceError::Parse(_))
        ));
        assert!(matches!(
            TrackKey::parse("tidal:1"),
            Err(SourceError::Unsupported("unknown source"))
        ));
        assert!(matches!(
            TrackKey::from_parts(SourceKind::Local, ""),
            Err(SourceError::Parse(_))
        ));
    }

    #[test]
    fn track_key_json_shape_matches_frontend_contract() {
        let key = TrackKey::parse("ncm:186016").unwrap();
        let json = serde_json::to_value(&key).unwrap();
        assert_eq!(
            json,
            serde_json::json!({"source": "ncm", "sourceId": "186016", "sourceVersion": 1})
        );
        let parsed: TrackKey =
            serde_json::from_value(serde_json::json!({"source": "bili", "sourceId": "BV1abc"}))
                .unwrap();
        assert_eq!(
            parsed.source_version, DEFAULT_SOURCE_VERSION,
            "missing sourceVersion defaults to 1"
        );
    }

    #[test]
    fn stream_info_exposes_track_key() {
        let stream = StreamInfo {
            track_uid: "qq:003ah1aS0yU1WT".into(),
            url: "https://cdn.example/audio.m4a".into(),
            quality: "exhigh".into(),
            format: "m4a".into(),
            headers: vec![("Referer".into(), "https://y.qq.com/".into())],
            expires_at_ms: 0,
        };
        assert_eq!(stream.track_key().unwrap().track_uid(), "qq:003ah1aS0yU1WT");
        assert!(stream.track_key().unwrap().source == SourceKind::Qq);
    }

    #[test]
    fn default_registry_registers_builtin_provider() {
        let registry = default_registry(reqwest::Client::new(), Arc::new(NeteaseAuth::default()));
        let statuses = registry.status();
        assert_eq!(statuses.len(), 1);
        assert_eq!(statuses[0].kind, SourceKind::Netease);
        assert!(statuses[0].enabled);
    }
}
