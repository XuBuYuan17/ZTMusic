//! 多音源统一模型。
//!
//! 设计约束：
//! - 唯一键一律用 `track_uid`（`{source}:{source_id}`），跨源混排和回退换源都靠它。
//! - 能力不支持必须返回明确的 `SourceError::Unsupported`，**不允许 panic**。
//! - 跨边界（invoke / 落库 JSON）的字段一律 camelCase，与仓库既有的 DTO 命名一致；
//!   Rust 侧仍用 snake_case 字段名。
//! - 不引入服务端框架，Provider 只是纯请求/解析层。

use serde::{Deserialize, Serialize};

/// 音源标识。与 `db::TrackSource` 的字符串前缀保持一致，避免两套命名。
/// 序列化名**必须**与 `as_str()`（即 `track_uid` 的前缀）一致，所以逐变体写
/// `rename` 而不是 `rename_all`：`rename_all = "lowercase"` 会把 `Netease` 发成
/// `netease`、`Bilibili` 发成 `bilibili`，与 `ncm` / `bili` 对不上——真机取证时
/// 前端按 `ncm` 传参直接被 `unknown variant` 拒掉，就是这么发现的。
#[derive(Clone, Copy, PartialEq, Eq, Debug, Default, Serialize, Deserialize)]
pub enum SourceKind {
    /// `TrackMeta` 派生了 Default，需要一个明确的零值档；网易云是本项目的主源。
    #[default]
    #[serde(rename = "ncm")]
    Netease,
    #[serde(rename = "qq")]
    Qq,
    #[serde(rename = "kuwo")]
    Kuwo,
    #[serde(rename = "bili")]
    Bilibili,
    #[serde(rename = "local")]
    Local,
    #[serde(rename = "webdav")]
    WebDav,
}

impl SourceKind {
    pub fn as_str(self) -> &'static str {
        match self {
            SourceKind::Netease => "ncm",
            SourceKind::Qq => "qq",
            SourceKind::Kuwo => "kuwo",
            SourceKind::Bilibili => "bili",
            SourceKind::Local => "local",
            SourceKind::WebDav => "webdav",
        }
    }

    pub fn from_prefix(prefix: &str) -> Option<SourceKind> {
        match prefix {
            "ncm" => Some(SourceKind::Netease),
            "qq" => Some(SourceKind::Qq),
            "kuwo" => Some(SourceKind::Kuwo),
            "bili" => Some(SourceKind::Bilibili),
            "local" => Some(SourceKind::Local),
            "webdav" => Some(SourceKind::WebDav),
            _ => None,
        }
    }
}

/// 音质档位。用字符串而非枚举，因为各源档位名不稳定且会新增。
pub type Quality = String;

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TrackMeta {
    pub track_uid: String,
    pub source: SourceKind,
    pub source_id: String,
    pub title: String,
    /// 已按字典序归一，跨源比较时不受艺人书写顺序影响。
    pub artists: Vec<String>,
    pub album: String,
    pub duration_ms: i64,
    pub cover_url: String,
}

impl TrackMeta {
    /// 回退匹配用的键：归一化标题 + 归一化艺人集合。时长单独比差值。
    pub fn match_key(&self) -> String {
        let artists = crate::sources::normalize::normalize_artists(&self.artists);
        format!(
            "{}\u{1}{}",
            crate::sources::normalize::normalize_title(&self.title),
            artists
        )
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StreamInfo {
    pub track_uid: String,
    pub url: String,
    pub quality: Quality,
    pub format: String,
    /// 部分源要求带 Referer/Cookie 才能直连；键值原样透传给前端播放器。
    #[serde(default)]
    pub headers: Vec<(String, String)>,
    /// 绝对过期时间（unix 毫秒）。0 表示未知/不过期。
    pub expires_at_ms: i64,
}

/// 纯行级 LRC。哲听的弹簧引擎只吃行级时间戳，不做逐字。
#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LyricPayload {
    pub track_uid: String,
    pub lrc: String,
    pub translation: Option<String>,
    /// 来源标识，供上层记录到 lyric_match_prefs。
    pub source_kind: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchQuery {
    pub keyword: String,
    pub limit: u32,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct SearchPage {
    pub tracks: Vec<TrackMeta>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlaylistRef {
    pub source: SourceKind,
    pub playlist_id: String,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct PlaylistPage {
    pub name: String,
    pub tracks: Vec<TrackMeta>,
    /// 是否还有后续分页（Provider 自行决定是否需要继续拉）。
    pub has_more: bool,
}

/// 取流请求。`track_uid` 决定去哪个源，`allow_switch` 决定是否允许回退换源。
#[derive(Clone, Debug)]
pub struct StreamRequest {
    pub track: TrackMeta,
    pub quality: Quality,
    pub allow_switch: bool,
}

/// 注册表里单个音源的当前状态。
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SourceStatus {
    pub kind: SourceKind,
    pub enabled: bool,
}

/// Provider 声明的能力面：四个契约方法各占一位。`false` 表示该源对该能力
/// 明确不可用（方法会返回 `SourceError::Unsupported`），上层可据此提前过滤，
/// 不必等一次注定失败的调用。
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SourceCapabilities {
    pub search: bool,
    pub stream: bool,
    pub lyrics: bool,
    pub playlist: bool,
}

impl SourceCapabilities {
    pub const fn all() -> Self {
        SourceCapabilities {
            search: true,
            stream: true,
            lyrics: true,
            playlist: true,
        }
    }

    pub const fn none() -> Self {
        SourceCapabilities {
            search: false,
            stream: false,
            lyrics: false,
            playlist: false,
        }
    }
}

impl Default for SourceCapabilities {
    fn default() -> Self {
        Self::all()
    }
}

/// 注册表里单个音源的能力与启用状态（`list_providers` 的返回元素，是
/// [`SourceStatus`] 的超集）。`kind` 序列化名即音源 id（`ncm` / `qq` / ...）。
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ProviderInfo {
    pub kind: SourceKind,
    pub enabled: bool,
    pub capabilities: SourceCapabilities,
}

/// 聚合搜索中单个音源的结果：成功带条目，失败带明确错误，两者互斥。
#[derive(Clone, Debug, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SourceOutcome {
    pub kind: SourceKind,
    pub tracks: Vec<TrackMeta>,
    pub error: Option<SourceError>,
}

#[derive(Clone, Debug, Default, serde::Serialize)]
pub struct MultiSearch {
    pub outcomes: Vec<SourceOutcome>,
}

impl MultiSearch {
    pub fn succeeded(&self) -> usize {
        self.outcomes.iter().filter(|o| o.error.is_none()).count()
    }

    pub fn total_tracks(&self) -> usize {
        self.outcomes.iter().map(|o| o.tracks.len()).sum()
    }
}

/// 回退换源成功时，`actual_source` 会与请求源不同，前端据此提示。
#[derive(Clone, Debug, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ResolvedStream {
    pub stream: StreamInfo,
    pub requested_source: SourceKind,
    pub actual_source: SourceKind,
    pub switched: bool,
}

/// 明确的错误分类：调用方可以据此决定重试、换源还是直接提示用户。
/// 带 `Serialize` 是因为聚合搜索要把"这一源失败的原因"原样交给前端区分展示。
#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize)]
pub enum SourceError {
    /// 该源不支持这个能力（例如本地库没有搜索）。
    Unsupported(&'static str),
    /// 单源请求超过注册表给定的预算。
    Timeout,
    /// 网络或 TLS 层失败。
    Network(String),
    /// 上游返回了非 2xx。
    HttpStatus(u16),
    /// 需要登录/凭证已失效。
    AuthExpired,
    /// HTTP 200 但上游业务码不是成功（`code` 原样带上，`message` 供日志与提示）。
    /// 与 `HttpStatus` 区分开：后者是链路问题，重试可能好；这里是服务端明确说不行。
    Upstream(i64, String),
    /// 版权或地区限制导致无源可播。
    NoPlayableStream,
    /// 响应结构变了，解析失败。
    Parse(String),
    /// 本地存储层失败（写偏好、建库等）。换源修不好，也不该被当成上游问题重试。
    Storage(String),
    /// 所有候选都试过仍拿不到流。
    Exhausted,
}

impl std::fmt::Display for SourceError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            SourceError::Unsupported(cap) => write!(f, "source does not support {cap}"),
            SourceError::Timeout => write!(f, "source timed out"),
            SourceError::Network(e) => write!(f, "network error: {e}"),
            SourceError::HttpStatus(c) => write!(f, "unexpected status: {c}"),
            SourceError::Upstream(c, m) => write!(f, "upstream code {c}: {m}"),
            SourceError::AuthExpired => write!(f, "credential expired"),
            SourceError::NoPlayableStream => write!(f, "no playable stream"),
            SourceError::Parse(e) => write!(f, "parse error: {e}"),
            SourceError::Storage(e) => write!(f, "local storage error: {e}"),
            SourceError::Exhausted => write!(f, "all sources exhausted"),
        }
    }
}

impl SourceError {
    /// 是否值得换源重试。认证失效和参数错误换源也没用。
    pub fn is_switchable(&self) -> bool {
        matches!(
            self,
            SourceError::Timeout
                | SourceError::NoPlayableStream
                // 「这一源明确说不行」正是要换源的信号；`AuthExpired` 不同，
                // 它坏在我们的凭证上，换源也一样拿不到。
                | SourceError::Upstream(..)
                | SourceError::HttpStatus(403)
                | SourceError::HttpStatus(404)
                | SourceError::HttpStatus(429)
                | SourceError::HttpStatus(500..=599)
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn prefixes_match_db_track_uid_vocabulary() {
        // 两套枚举若各写各的前缀，混排歌单会在运行期对不上。
        // 这里逐个确认 db 侧也能识别同一个前缀（而不是写个自反式断言糊过去）。
        for kind in [
            SourceKind::Netease,
            SourceKind::Qq,
            SourceKind::Kuwo,
            SourceKind::Bilibili,
            SourceKind::Local,
            SourceKind::WebDav,
        ] {
            assert!(
                crate::db::TrackSource::from_prefix(kind.as_str()).is_some(),
                "db does not recognise source prefix {:?}",
                kind.as_str()
            );
            assert_eq!(SourceKind::from_prefix(kind.as_str()), Some(kind));
        }
        assert_eq!(SourceKind::from_prefix("tidal"), None);
    }

    /// 同一套源标识只能有一份拼写。`as_str` 决定 `track_uid` 前缀，serde 决定
    /// 跨边界 JSON 里写什么；两者一旦分叉，调用方就得记两套名字。
    #[test]
    fn serde_names_are_the_same_strings_as_uid_prefixes() {
        for kind in [
            SourceKind::Netease,
            SourceKind::Qq,
            SourceKind::Kuwo,
            SourceKind::Bilibili,
            SourceKind::Local,
            SourceKind::WebDav,
        ] {
            let json = serde_json::to_value(kind).expect("serializable");
            assert_eq!(
                json.as_str(),
                Some(kind.as_str()),
                "serde name drifted for {kind:?}"
            );
            assert_eq!(
                serde_json::from_value::<SourceKind>(json).expect("deserializable"),
                kind
            );
        }
    }

    #[test]
    fn only_recoverable_errors_allow_switching() {
        assert!(SourceError::Timeout.is_switchable());
        assert!(SourceError::NoPlayableStream.is_switchable());
        assert!(SourceError::HttpStatus(403).is_switchable());
        assert!(
            SourceError::Upstream(404, "no copyright".into()).is_switchable(),
            "换源可能正好有这首歌"
        );
        assert!(
            !SourceError::AuthExpired.is_switchable(),
            "switching cannot fix a dead credential"
        );
        assert!(!SourceError::Unsupported("search").is_switchable());
        assert!(
            !SourceError::Storage("pref write failed".into()).is_switchable(),
            "本地库写坏换源也没用"
        );
        assert!(
            !SourceError::HttpStatus(400).is_switchable(),
            "a malformed request fails on every source"
        );
    }

    #[test]
    fn capabilities_serialize_camel_case_and_provider_info_shape() {
        let info = ProviderInfo {
            kind: SourceKind::Netease,
            enabled: true,
            capabilities: SourceCapabilities::all(),
        };
        assert_eq!(
            serde_json::to_value(&info).unwrap(),
            serde_json::json!({
                "kind": "ncm",
                "enabled": true,
                "capabilities": { "search": true, "stream": true, "lyrics": true, "playlist": true }
            })
        );
        assert_eq!(
            serde_json::to_value(SourceCapabilities::none()).unwrap(),
            serde_json::json!({ "search": false, "stream": false, "lyrics": false, "playlist": false })
        );
        assert_eq!(SourceCapabilities::default(), SourceCapabilities::all());
    }

    #[test]
    fn track_meta_match_key_joins_normalized_title_and_artists() {
        let meta = TrackMeta {
            track_uid: "ncm:1".into(),
            source: SourceKind::Netease,
            source_id: "1".into(),
            title: "稻香 (Live)".into(),
            artists: vec!["周杰伦".into(), "费玉清".into()],
            ..Default::default()
        };
        // 艺人按归一后字典序拼接，顺序与书写顺序无关
        assert_eq!(meta.match_key(), "稻香\u{1}周杰伦\u{1}费玉清");
        let reordered = TrackMeta {
            artists: vec!["费玉清".into(), "周杰伦".into()],
            ..meta
        };
        assert_eq!(reordered.match_key(), "稻香\u{1}周杰伦\u{1}费玉清");
    }
}
