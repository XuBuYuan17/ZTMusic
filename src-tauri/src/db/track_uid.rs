//! 跨音源唯一键 `track_uid = "{source}:{source_id}"` 的编解码。
//!
//! 这是混排歌单、收藏和回退换源的地基，所以解析规则必须明确：
//! **只按第一个冒号切分**，其余部分原样保留——`webdav` 的 id 本身可能是含冒号的 URL。

use rusqlite::types::FromSqlError;
use rusqlite::FromSql;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum TrackSource {
    Netease,
    Qq,
    Kuwo,
    Bilibili,
    Local,
    WebDav,
}

impl TrackSource {
    pub fn as_str(self) -> &'static str {
        match self {
            TrackSource::Netease => "ncm",
            TrackSource::Qq => "qq",
            TrackSource::Kuwo => "kuwo",
            TrackSource::Bilibili => "bili",
            TrackSource::Local => "local",
            TrackSource::WebDav => "webdav",
        }
    }

    pub fn from_prefix(prefix: &str) -> Option<TrackSource> {
        match prefix {
            "ncm" => Some(TrackSource::Netease),
            "qq" => Some(TrackSource::Qq),
            "kuwo" => Some(TrackSource::Kuwo),
            "bili" => Some(TrackSource::Bilibili),
            "local" => Some(TrackSource::Local),
            "webdav" => Some(TrackSource::WebDav),
            _ => None,
        }
    }
}

pub fn build_track_uid(source: TrackSource, source_id: &str) -> String {
    format!("{}:{}", source.as_str(), source_id)
}

/// 解析失败（无冒号、未知源、空 id）返回 `None`，由调用方决定是报错还是丢弃。
pub fn parse_track_uid(uid: &str) -> Option<(TrackSource, &str)> {
    let (prefix, source_id) = uid.split_once(':')?;
    if source_id.is_empty() {
        return None;
    }
    Some((TrackSource::from_prefix(prefix)?, source_id))
}

/// 供 TEXT 列直接 `get::<_, TrackSource>` 使用；未知前缀按协议错误处理。
impl FromSql for TrackSource {
    fn column_result(value: rusqlite::types::ValueRef<'_>) -> Result<Self, FromSqlError> {
        let text = value.as_str()?;
        TrackSource::from_prefix(text).ok_or_else(|| FromSqlError::InvalidType)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trips_every_source() {
        for source in [
            TrackSource::Netease,
            TrackSource::Qq,
            TrackSource::Kuwo,
            TrackSource::Bilibili,
            TrackSource::Local,
            TrackSource::WebDav,
        ] {
            let uid = build_track_uid(source, "abc-123");
            assert_eq!(parse_track_uid(&uid), Some((source, "abc-123")));
        }
    }

    #[test]
    fn keeps_later_colons_in_the_id() {
        // webdav 的 id 可能是含端口的 URL，只能按第一个冒号切
        let uid = build_track_uid(TrackSource::WebDav, "https://host:8443/d/song.mp3");
        assert_eq!(
            parse_track_uid(&uid),
            Some((TrackSource::WebDav, "https://host:8443/d/song.mp3"))
        );
    }

    #[test]
    fn bili_ids_survive_unchanged() {
        let uid = build_track_uid(TrackSource::Bilibili, "BV1xx411c7mD");
        assert_eq!(parse_track_uid(&uid), Some((TrackSource::Bilibili, "BV1xx411c7mD")));
    }

    #[test]
    fn rejects_malformed_input() {
        assert_eq!(parse_track_uid("no-colon-here"), None, "missing separator");
        assert_eq!(parse_track_uid("ncm:"), None, "empty source id");
        assert_eq!(parse_track_uid(":123"), None, "empty source");
        assert_eq!(parse_track_uid("tidal:123"), None, "unknown source prefix");
        assert_eq!(parse_track_uid(""), None, "empty uid");
    }

    #[test]
    fn prefixes_are_unique() {
        let mut all: Vec<&str> = [
            TrackSource::Netease,
            TrackSource::Qq,
            TrackSource::Kuwo,
            TrackSource::Bilibili,
            TrackSource::Local,
            TrackSource::WebDav,
        ]
        .iter()
        .map(|s| s.as_str())
        .collect();
        let before = all.len();
        all.sort_unstable();
        all.dedup();
        assert_eq!(all.len(), before, "two sources must not share a prefix");
    }
}
