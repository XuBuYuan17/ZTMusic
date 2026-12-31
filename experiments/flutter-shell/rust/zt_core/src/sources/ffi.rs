//! 多音源模块的 C ABI 分发入口 [`zt_core_sources_invoke`]。
//!
//! 沿用仓库既有的"JSON 进 / JSON 出"协议（同 [`crate::api::zt_core_api_request`]、
//! [`crate::db::zt_core_db_invoke`]、[`crate::bilibili::zt_core_bili_invoke`]）：Dart 侧只需要
//! 一个 typedef，参数按名传递，加方法不再动 ABI。
//!
//! # 协议
//!
//! 入参一段 UTF-8 JSON：
//! ```json
//! { "method": "normalize_track", "args": { "track": { "title": "稻香 (Live)", "artists": ["周杰伦"] } } }
//! ```
//! - `method` 必填，字符串；`args` 可缺省（等价 `{}`），必须是 JSON 对象。
//! - 参数名按 camelCase 写，同时接受等价的 snake_case（`trackUid` / `track_uid` 都行）。
//!
//! 出参一律是新分配的 JSON C 字符串，用完交给 [`crate::zt_core_string_free`]：
//! ```json
//! { "ok": true, "result": <方法的返回值> }
//! { "ok": false, "result": null, "error": "给人看的文本", "code": "bad_request" }
//! ```
//! `code` 是给 Dart 做分支的稳定标识，不要解析 `error` 文本。除了 `bad_request`
//! （入参不合法 / 未知方法）、`not_found`（音源前缀合法但未注册）、`internal`（panic
//! 兜底），其余来自 [`SourceError`] 的分类：`unsupported` / `timeout` / `network` /
//! `http_status` / `auth_expired` / `upstream` / `no_playable_stream` / `parse` /
//! `storage` / `exhausted`。
//!
//! # 方法表
//!
//! | method | args | result |
//! | --- | --- | --- |
//! | `list_providers` | — | 注册表里各音源的 `{ kind, enabled, capabilities }` 数组（按注册顺序） |
//! | `provider_caps` | `kind`*（或 `id`） | 单个音源的 `{ kind, enabled, capabilities }` |
//! | `default_provider` | — | 默认音源（注册顺序第一个已启用）的 `{ kind, enabled, capabilities }`，没有则 `null` |
//! | `normalize_track` | `track` 或直接给 `title`* / `artists` / `durationMs` | `{ title, artists, artistsKey, matchKey }` |
//! | `same_track` | `a`* / `b`*（各为一个 track 对象） | `true` / `false` |
//! | `parse_track_key` | `trackUid`* | `{ source, sourceId, sourceVersion }` |
//! | `netease_encrypt` | `payload`*（字符串或 JSON 对象）、`secret`（缺省随机） | `{ params, encSecKey, body }` |
//!
//! 星号是必填。几个方法的细节：
//! - track 对象：`{ "title": "...", "artists": ["..."], "durationMs": 0 }`；`title` 必填，
//!   其余可缺省。`normalize_track` 里的 `artists` 是归一化并排序后的艺人数组，
//!   `artistsKey` 是它们用 `\u0001` 拼起来的串，`matchKey` 等价于
//!   [`crate::sources::TrackMeta::match_key`]（`归一化标题 + \u0001 + artistsKey`）。
//! - `netease_encrypt` 的 `secret` 若提供必须是恰好 16 字节的字符串（与
//!   [`crate::sources::netease::crypto::weapi_encrypt`] 的测试向量一致）；`params` 已完成
//!   表单转义，`body` 即 `params=<params>&encSecKey=<encSecKey>`。
//! - `parse_track_key` 失败时 `code` 为 `parse`（缺冒号 / 空 id）或 `unsupported`
//!   （未知源前缀）。
//!
//! 阻塞语义：这些都是纯计算或只读注册表，不发起网络请求，微秒级，可在 UI isolate 直接调。

use std::ffi::c_char;
use std::panic::AssertUnwindSafe;
use std::sync::{Arc, OnceLock};

use serde::Deserialize;
use serde_json::{json, Map, Value};

use crate::api::into_c_string;
use crate::db::c_text;
use crate::sources::contract::{default_registry, TrackKey};
use crate::sources::netease::crypto;
use crate::sources::netease::NeteaseAuth;
use crate::sources::normalize::{normalize_artists, normalize_title, same_track, TrackMetaLike};
use crate::sources::registry::Registry;
use crate::sources::types::{ProviderInfo, SourceError, SourceKind};

/// 连兜底 JSON 都拼不出来时的最后一级返回，必须是合法 JSON 且不含 NUL。
const FALLBACK_JSON: &str =
    r#"{"ok":false,"result":null,"error":"zt_core internal error","code":"internal"}"#;

/// 进程级默认注册表：与 `default_registry` 同一份注册内容，HTTP 客户端复用
/// [`crate::api::client`]（建不起来时退回独立 client，只读方法也不会联网）。
fn shared_registry() -> &'static Registry {
    static REGISTRY: OnceLock<Registry> = OnceLock::new();
    REGISTRY.get_or_init(|| {
        let http = crate::api::client()
            .cloned()
            .unwrap_or_else(reqwest::Client::new);
        default_registry(http, Arc::new(NeteaseAuth::default()))
    })
}

struct InvokeError {
    code: &'static str,
    error: String,
}

impl InvokeError {
    fn bad(error: impl Into<String>) -> Self {
        Self {
            code: "bad_request",
            error: error.into(),
        }
    }

    fn not_found(error: impl Into<String>) -> Self {
        Self {
            code: "not_found",
            error: error.into(),
        }
    }

    fn source(error: SourceError) -> Self {
        let code = source_error_code(&error);
        Self {
            code,
            error: error.to_string(),
        }
    }
}

/// [`SourceError`] → 稳定的 FFI 错误码。
fn source_error_code(error: &SourceError) -> &'static str {
    match error {
        SourceError::Unsupported(_) => "unsupported",
        SourceError::Timeout => "timeout",
        SourceError::Network(_) => "network",
        SourceError::HttpStatus(_) => "http_status",
        SourceError::AuthExpired => "auth_expired",
        SourceError::Upstream(..) => "upstream",
        SourceError::NoPlayableStream => "no_playable_stream",
        SourceError::Parse(_) => "parse",
        SourceError::Storage(_) => "storage",
        SourceError::Exhausted => "exhausted",
    }
}

fn ok_reply(result: Value) -> String {
    json!({ "ok": true, "result": result }).to_string()
}

fn fail_reply(error: impl Into<String>, code: &'static str) -> String {
    json!({ "ok": false, "result": Value::Null, "error": error.into(), "code": code }).to_string()
}

fn reply(outcome: Result<Value, InvokeError>) -> String {
    match outcome {
        Ok(result) => ok_reply(result),
        Err(failure) => fail_reply(failure.error, failure.code),
    }
}

/// 包住一个 FFI 调用：panic 不外溢，兜底也是合法 JSON。
fn guarded(build: impl FnOnce() -> String) -> *mut c_char {
    let text = match std::panic::catch_unwind(AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => FALLBACK_JSON.to_string(),
    };
    into_c_string(text)
}

/// `camelCase` → `snake_case`，让参数两种拼写都认（与 [`crate::db`] 同口径）。
fn to_snake(key: &str) -> String {
    let mut out = String::with_capacity(key.len() + 4);
    for ch in key.chars() {
        if ch.is_ascii_uppercase() {
            if !out.is_empty() {
                out.push('_');
            }
            out.push(ch.to_ascii_lowercase());
        } else {
            out.push(ch);
        }
    }
    out
}

fn lookup<'a>(args: &'a Value, key: &str) -> Option<&'a Value> {
    args.get(key).or_else(|| args.get(to_snake(key).as_str()))
}

/// 显式 `null` 与缺省同等对待，方便 Dart 直接传 `{ "durationMs": null }`。
fn present(value: Option<&Value>) -> Option<&Value> {
    value.filter(|value| !value.is_null())
}

fn req_str<'a>(args: &'a Value, key: &str) -> Result<&'a str, InvokeError> {
    present(lookup(args, key))
        .and_then(Value::as_str)
        .ok_or_else(|| InvokeError::bad(format!("\"{key}\" must be a string")))
}

/// `normalize_track` / `same_track` 的入参形态：`TrackMeta` 的匹配相关子集，
/// 多带的字段（`trackUid` / `album` / `coverUrl` 等）serde 默认忽略。
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct TrackLikeInput {
    title: String,
    #[serde(default)]
    artists: Vec<String>,
    #[serde(default, alias = "duration_ms")]
    duration_ms: i64,
}

fn parse_track_like(value: &Value, what: &str) -> Result<TrackLikeInput, InvokeError> {
    serde_json::from_value(value.clone())
        .map_err(|error| InvokeError::bad(format!("{what} is not a valid track object: {error}")))
}

fn dispatch(method: &str, args: &Value) -> Result<Value, InvokeError> {
    match method {
        "list_providers" => Ok(json!(shared_registry().capabilities())),

        "provider_caps" => {
            let raw = present(lookup(args, "kind"))
                .or_else(|| present(lookup(args, "id")))
                .and_then(Value::as_str)
                .ok_or_else(|| InvokeError::bad("\"kind\" must be a source id string"))?;
            let kind = SourceKind::from_prefix(raw)
                .ok_or_else(|| InvokeError::bad(format!("unknown source \"{raw}\"")))?;
            let info = shared_registry()
                .capabilities()
                .into_iter()
                .find(|info| info.kind == kind)
                .ok_or_else(|| {
                    InvokeError::not_found(format!(
                        "source \"{}\" is not registered",
                        kind.as_str()
                    ))
                })?;
            Ok(json!(info))
        }

        "default_provider" => {
            let value = match shared_registry().default_provider() {
                Some(provider) => json!(ProviderInfo {
                    kind: provider.kind(),
                    enabled: provider.is_enabled(),
                    capabilities: provider.capabilities(),
                }),
                None => Value::Null,
            };
            Ok(value)
        }

        "normalize_track" => {
            let source = match args.get("track") {
                Some(Value::Object(_)) => &args["track"],
                Some(Value::Null) | None => args,
                Some(_) => return Err(InvokeError::bad("\"track\" must be a JSON object")),
            };
            let input = parse_track_like(source, "track")?;
            let title = normalize_title(&input.title);
            let artists_key = normalize_artists(&input.artists);
            let artists: Vec<&str> = artists_key
                .split('\u{1}')
                .filter(|artist| !artist.is_empty())
                .collect();
            let match_key = format!("{title}\u{1}{artists_key}");
            Ok(json!({
                "title": title,
                "artists": artists,
                "artistsKey": artists_key,
                "matchKey": match_key,
            }))
        }

        "same_track" => {
            let a = present(args.get("a"))
                .ok_or_else(|| InvokeError::bad("\"a\" must be a track object"))?;
            let b = present(args.get("b"))
                .ok_or_else(|| InvokeError::bad("\"b\" must be a track object"))?;
            let a = parse_track_like(a, "a")?;
            let b = parse_track_like(b, "b")?;
            let a_like = TrackMetaLike {
                title: &a.title,
                artists: &a.artists,
                duration_ms: a.duration_ms,
            };
            let b_like = TrackMetaLike {
                title: &b.title,
                artists: &b.artists,
                duration_ms: b.duration_ms,
            };
            Ok(json!(same_track(&a_like, &b_like)))
        }

        "parse_track_key" => {
            let track_uid = req_str(args, "trackUid")?;
            let key = TrackKey::parse(track_uid).map_err(InvokeError::source)?;
            Ok(json!(key))
        }

        "netease_encrypt" => {
            let payload = match present(lookup(args, "payload")) {
                Some(Value::String(text)) => text.clone(),
                Some(value @ (Value::Object(_) | Value::Array(_))) => value.to_string(),
                _ => {
                    return Err(InvokeError::bad(
                        "\"payload\" must be a string or JSON object",
                    ))
                }
            };
            let secret = match present(lookup(args, "secret")) {
                None => crypto::random_secret(),
                Some(Value::String(text)) => <[u8; 16]>::try_from(text.as_bytes())
                    .map_err(|_| InvokeError::bad("\"secret\" must be exactly 16 bytes"))?,
                Some(_) => return Err(InvokeError::bad("\"secret\" must be a string")),
            };
            let (params, enc_sec_key) = crypto::weapi_encrypt(&payload, &secret);
            let body = format!("params={params}&encSecKey={enc_sec_key}");
            Ok(json!({
                "params": params,
                "encSecKey": enc_sec_key,
                "body": body,
            }))
        }

        other => Err(InvokeError::bad(format!("unknown method \"{other}\""))),
    }
}

/// 多音源模块的统一入口。入参/出参协议见模块注释；空指针、非法 UTF-8、非法 JSON、
/// 未知方法、内部 panic 都不外溢，统一以 `{"ok":false,...}` 返回。
#[no_mangle]
pub extern "C" fn zt_core_sources_invoke(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        let raw = match c_text(request_json, "request_json") {
            Ok(raw) => raw,
            Err(error) => return fail_reply(error, "bad_request"),
        };
        let parsed: Value = match serde_json::from_str(raw) {
            Ok(parsed) => parsed,
            Err(error) => {
                return fail_reply(
                    format!("request_json is not valid JSON: {error}"),
                    "bad_request",
                )
            }
        };
        let Some(method) = parsed.get("method").and_then(Value::as_str) else {
            return fail_reply("request_json must carry a string \"method\"", "bad_request");
        };
        let args = match parsed.get("args") {
            None | Some(Value::Null) => Value::Object(Map::new()),
            Some(Value::Object(map)) => Value::Object(map.clone()),
            Some(_) => return fail_reply("\"args\" must be a JSON object", "bad_request"),
        };
        reply(dispatch(method, &args))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::{CStr, CString};

    fn take_string(ptr: *mut c_char) -> String {
        assert!(!ptr.is_null(), "FFI reply must never be null");
        let text = unsafe { CStr::from_ptr(ptr) }
            .to_str()
            .expect("reply is utf-8")
            .to_owned();
        crate::zt_core_string_free(ptr);
        text
    }

    /// 走完整 C ABI 入口，顺带验证返回串可被 `zt_core_string_free` 释放。
    fn call(request: &str) -> Value {
        let c = CString::new(request).expect("test request has no NUL");
        let ptr = zt_core_sources_invoke(c.as_ptr());
        serde_json::from_str(&take_string(ptr)).expect("reply is JSON")
    }

    #[test]
    fn list_providers_reports_builtin_netease() {
        let reply = call(r#"{"method":"list_providers"}"#);
        assert_eq!(reply["ok"], json!(true));
        assert_eq!(
            reply["result"],
            json!([{
                "kind": "ncm",
                "enabled": true,
                "capabilities": { "search": true, "stream": true, "lyrics": true, "playlist": true }
            }])
        );
    }

    #[test]
    fn provider_caps_looks_up_by_kind_or_id() {
        let expected = json!({
            "ok": true,
            "result": {
                "kind": "ncm",
                "enabled": true,
                "capabilities": { "search": true, "stream": true, "lyrics": true, "playlist": true }
            }
        });
        assert_eq!(
            call(r#"{"method":"provider_caps","args":{"kind":"ncm"}}"#),
            expected
        );
        assert_eq!(
            call(r#"{"method":"provider_caps","args":{"id":"ncm"}}"#),
            expected
        );

        let unregistered = call(r#"{"method":"provider_caps","args":{"kind":"qq"}}"#);
        assert_eq!(unregistered["ok"], json!(false));
        assert_eq!(unregistered["code"], json!("not_found"));
        assert_eq!(unregistered["result"], Value::Null);

        let unknown = call(r#"{"method":"provider_caps","args":{"kind":"tidal"}}"#);
        assert_eq!(unknown["code"], json!("bad_request"));
        assert_eq!(
            call(r#"{"method":"provider_caps","args":{}}"#)["code"],
            json!("bad_request")
        );
    }

    #[test]
    fn default_provider_is_the_first_enabled_source() {
        let reply = call(r#"{"method":"default_provider"}"#);
        assert_eq!(reply["ok"], json!(true));
        assert_eq!(reply["result"]["kind"], json!("ncm"));
        assert_eq!(reply["result"]["enabled"], json!(true));
    }

    #[test]
    fn normalize_track_accepts_nested_or_plain_track_and_full_meta() {
        let expected = json!({
            "title": "稻香",
            "artists": ["周杰伦", "费玉清"],
            "artistsKey": "周杰伦\u{1}费玉清",
            "matchKey": "稻香\u{1}周杰伦\u{1}费玉清",
        });
        // 嵌套在 track 里，camelCase durationMs
        let nested = call(
            r#"{"method":"normalize_track","args":{"track":{"title":"稻香 (Live)","artists":["费玉清","周杰伦"],"durationMs":200000}}}"#,
        );
        assert_eq!(nested["ok"], json!(true));
        assert_eq!(nested["result"], expected);

        // 完整 TrackMeta 形状多带的字段被忽略
        let full = call(
            r#"{"method":"normalize_track","args":{"track":{"trackUid":"ncm:1","source":"ncm","sourceId":"1","title":"《稻香》【DJ版】","artists":["周杰伦","费玉清"],"album":"","durationMs":1,"coverUrl":""}}}"#,
        );
        assert_eq!(full["result"], expected);

        // 直接把 track 字段放在 args 顶层也认（snake_case duration_ms 也可）
        let plain = call(
            r#"{"method":"normalize_track","args":{"title":"稻香","artists":["周杰伦","费玉清"],"duration_ms":200000}}"#,
        );
        assert_eq!(plain["result"], expected);

        let missing_title = call(r#"{"method":"normalize_track","args":{"artists":["周杰伦"]}}"#);
        assert_eq!(missing_title["code"], json!("bad_request"));
        let bad_track = call(r#"{"method":"normalize_track","args":{"track":"稻香"}}"#);
        assert_eq!(bad_track["code"], json!("bad_request"));
    }

    #[test]
    fn same_track_checks_title_artists_and_duration_window() {
        let within = call(
            r#"{"method":"same_track","args":{"a":{"title":"稻香","artists":["周杰伦"],"durationMs":200000},"b":{"title":"稻香 (Live)","artists":["周杰伦"],"durationMs":203000}}}"#,
        );
        assert_eq!(within["result"], json!(true));

        let beyond = call(
            r#"{"method":"same_track","args":{"a":{"title":"稻香","artists":["周杰伦"],"durationMs":200000},"b":{"title":"稻香","artists":["周杰伦"],"durationMs":203001}}}"#,
        );
        assert_eq!(beyond["result"], json!(false));

        let other_artist = call(
            r#"{"method":"same_track","args":{"a":{"title":"翻唱","artists":["甲"],"durationMs":100},"b":{"title":"翻唱","artists":["乙"],"durationMs":100}}}"#,
        );
        assert_eq!(other_artist["result"], json!(false));

        let missing = call(r#"{"method":"same_track","args":{"a":{"title":"x"}}}"#);
        assert_eq!(missing["code"], json!("bad_request"));
    }

    #[test]
    fn parse_track_key_round_trips_and_maps_source_errors() {
        let reply = call(r#"{"method":"parse_track_key","args":{"trackUid":"ncm:186016"}}"#);
        assert_eq!(
            reply,
            json!({
                "ok": true,
                "result": { "source": "ncm", "sourceId": "186016", "sourceVersion": 1 }
            })
        );
        // snake_case 参数名同样接受
        let snake = call(
            r#"{"method":"parse_track_key","args":{"track_uid":"webdav:https://h:8443/a.mp3"}}"#,
        );
        assert_eq!(snake["result"]["source"], json!("webdav"));
        assert_eq!(snake["result"]["sourceId"], json!("https://h:8443/a.mp3"));

        let no_colon = call(r#"{"method":"parse_track_key","args":{"trackUid":"nocolon"}}"#);
        assert_eq!(no_colon["ok"], json!(false));
        assert_eq!(no_colon["code"], json!("parse"));
        assert_eq!(
            no_colon["error"],
            json!("parse error: missing source separator")
        );

        let unknown = call(r#"{"method":"parse_track_key","args":{"trackUid":"tidal:1"}}"#);
        assert_eq!(unknown["code"], json!("unsupported"));
        assert_eq!(
            unknown["error"],
            json!("source does not support unknown source")
        );

        let bad_arg = call(r#"{"method":"parse_track_key","args":{"trackUid":123}}"#);
        assert_eq!(bad_arg["code"], json!("bad_request"));
    }

    #[test]
    fn netease_encrypt_matches_reference_vector() {
        const SECOND_B64: &str = "CJ9nwh9vGhBcbkvf1NtSIMqjerruTAC4Tse48xq099w=";
        const ENCKEY: &str = "BC05A756CB87B1A2674EFDA9E90A27D641DCBBE2E6B7BE3B61193E47315C298183D409578AC80502BD441D82BF1611D6D9238BCAF64794D096417B726373FDD8CF4A9E9D31D198D6D785FFA3D0A2E8C621B4D6C019FABE0CA6F3A815D9F2A4875A0BCAB968F331F394566E1162603ED1DD002AA89B47FD8DCBC77D2C6976EFED";
        let expected_body = format!(
            "params={}&encSecKey={ENCKEY}",
            SECOND_B64
                .replace('+', "%2B")
                .replace('/', "%2F")
                .replace('=', "%3D")
        );
        let reply = call(
            r#"{"method":"netease_encrypt","args":{"payload":"{}","secret":"1234567890abcdef"}}"#,
        );
        assert_eq!(reply["ok"], json!(true));
        assert_eq!(reply["result"]["encSecKey"], json!(ENCKEY));
        assert_eq!(reply["result"]["body"], json!(expected_body));

        // payload 也可以是 JSON 对象，效果等价于它的紧凑 JSON 字符串
        let from_object = call(
            r#"{"method":"netease_encrypt","args":{"payload":{},"secret":"1234567890abcdef"}}"#,
        );
        assert_eq!(from_object["result"], reply["result"]);

        let bad_secret =
            call(r#"{"method":"netease_encrypt","args":{"payload":"{}","secret":"tooshort"}}"#);
        assert_eq!(bad_secret["code"], json!("bad_request"));
        let missing = call(r#"{"method":"netease_encrypt","args":{"secret":"1234567890abcdef"}}"#);
        assert_eq!(missing["code"], json!("bad_request"));
    }

    #[test]
    fn netease_encrypt_without_secret_uses_random_salt() {
        let first = call(r#"{"method":"netease_encrypt","args":{"payload":{"s":"夜曲"}}}"#);
        let second = call(r#"{"method":"netease_encrypt","args":{"payload":{"s":"夜曲"}}}"#);
        assert_eq!(first["ok"], json!(true));
        let key = first["result"]["encSecKey"].as_str().unwrap();
        assert_eq!(key.len(), 256);
        assert!(key
            .chars()
            .all(|c| c.is_ascii_hexdigit() && !c.is_ascii_lowercase()));
        let body = first["result"]["body"].as_str().unwrap();
        assert!(body.starts_with("params="));
        assert!(body.contains("&encSecKey="));
        assert_ne!(first["result"], second["result"], "每次应生成新的随机 salt");
    }

    #[test]
    fn protocol_rejects_malformed_requests() {
        assert_eq!(
            serde_json::from_str::<Value>(&take_string(zt_core_sources_invoke(std::ptr::null())))
                .unwrap()["code"],
            json!("bad_request")
        );
        let bad_utf8 = [0xffu8, 0xfe, 0x00];
        let reply: Value = serde_json::from_str(&take_string(zt_core_sources_invoke(
            bad_utf8.as_ptr() as *const c_char,
        )))
        .unwrap();
        assert_eq!(reply["code"], json!("bad_request"));
        assert_eq!(call("not json")["code"], json!("bad_request"));
        assert_eq!(call(r#"{"args":{}}"#)["code"], json!("bad_request"));
        assert_eq!(
            call(r#"{"method":"list_providers","args":[]}"#)["code"],
            json!("bad_request")
        );
        let unknown = call(r#"{"method":"does_not_exist","args":{}}"#);
        assert_eq!(unknown["code"], json!("bad_request"));
        assert_eq!(unknown["error"], json!("unknown method \"does_not_exist\""));
    }

    #[test]
    fn source_error_codes_are_stable() {
        let cases: &[(SourceError, &str)] = &[
            (SourceError::Unsupported("search"), "unsupported"),
            (SourceError::Timeout, "timeout"),
            (SourceError::Network("x".into()), "network"),
            (SourceError::HttpStatus(403), "http_status"),
            (SourceError::AuthExpired, "auth_expired"),
            (SourceError::Upstream(400, "bad".into()), "upstream"),
            (SourceError::NoPlayableStream, "no_playable_stream"),
            (SourceError::Parse("x".into()), "parse"),
            (SourceError::Storage("x".into()), "storage"),
            (SourceError::Exhausted, "exhausted"),
        ];
        for (error, code) in cases {
            assert_eq!(source_error_code(error), *code);
            let mapped = InvokeError::source(error.clone());
            assert_eq!(mapped.code, *code);
            assert_eq!(mapped.error, error.to_string());
        }
    }
}
