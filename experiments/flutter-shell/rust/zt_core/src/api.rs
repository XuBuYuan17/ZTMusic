//! 网易云 API 代理，从 `src-tauri/src/api.rs` 的 `api_request` 命令搬迁而来。
//!
//! 与 Tauri 版只差外层协议：命令入参改成一段 C 字符串 JSON，返回值改成
//! `{ ok, status, headers, body, cookie, error }`。URL 拼接、query 拼装、POST 表单、
//! cookie 进出、provider 策略与 SSRF 校验逐条对齐原实现。
//!
//! # C ABI 协议
//!
//! 入参（UTF-8 C 字符串，调用方构造，返回指针用 `zt_core_string_free` 释放）：
//! ```json
//! {
//!   "provider": "netease",              // 可缺省，等价 "netease"；其他值报错
//!   "base": "https://music.163.com",    // 与 endpoint 拼接后必须命中白名单
//!   "endpoint": "/api/v3/search",
//!   "method": "GET",                    // "GET" | "POST"，大小写不敏感
//!   "params": { "id": 123 },            // query 参数，GET/POST 都拼；null 项跳过
//!   "body":   { "ids": "[123]" },       // 仅 POST 用作文单字段；缺省视为 {}
//!   "cookie": "MUSIC_U=...; os=pc",     // 空串或 null 视为未登录
//!   "allowErrorBody": false             // 非 2xx 是否仍算 ok（蛇形别名同样接受）
//! }
//! ```
//! 出参：
//! ```json
//! {
//!   "ok": true, "status": 200,
//!   "headers": { "content-type": "application/json" },  // 仅拿到响应时存在
//!   "body": "{...}",                                     // 原始响应文本，交给 Dart 侧解析
//!   "cookie": "MUSIC_U=...; NMTID=...",                  // 合并后的 Set-Cookie，无响应时为 null
//!   "error": null
//! }
//! ```
//!
//! 两条刻意与原实现不同的地方，见 `client()` 与「非 JSON 兜底」处的注释。

use std::ffi::{c_char, CStr, CString};
use std::panic::AssertUnwindSafe;
use std::sync::OnceLock;
use std::time::Duration;

use reqwest::header::{HeaderMap, HeaderValue, CONTENT_TYPE, COOKIE, USER_AGENT};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};

/// 允许代理的目标 API Host 白名单（精确匹配），防止 SSRF。
/// 与 `src-tauri/src/api.rs` 同名常量保持一致，`lib.rs` 的 `zt_core_host_allowed` 共用这里。
pub(crate) const NETEASE_ALLOWED_HOSTS: &[&str] = &[
    "music.xubuyuan.top",
    "music.163.com",
    "interface.music.163.com",
    "interface3.music.163.com",
];

/// 与 `src-tauri/src/lib.rs` 的 `API_TIMEOUT_SECS` 一致。
const API_TIMEOUT_SECS: u64 = 15;

/// API 响应体上限。正常 JSON 响应几十 KB 量级，这里只挡「白名单主机返回异常大 body」。
/// 与原版一样只看 Content-Length，分块传输挡不住；真要封顶得改成流式累加。
const MAX_API_BODY_BYTES: u64 = 16 * 1024 * 1024;

/// 错误信息里内联的响应体截断长度，避免整段 body 挤进一条报错。
const MAX_ERROR_BODY_CHARS: usize = 512;

/// 与 `src-tauri/src/lib.rs` 的 `APP_USER_AGENT` 同格式。
/// 版本号取的是本 crate 的 `CARGO_PKG_VERSION`，不是宿主 App 的版本，服务端只用它做
/// 「是不是哲听」的粗判，不影响接口行为；需要真实版本号时由 Dart 侧覆盖该头之前先议。
/// `pub(crate)`：webdav 模块共用同一份 UA，避免两处漂移。
pub(crate) const APP_USER_AGENT: &str = concat!(
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) zheting/",
    env!("CARGO_PKG_VERSION"),
    " Chrome/120.0.0.0 Safari/537.36"
);

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct ApiRequest {
    pub(crate) provider: Option<String>,
    pub(crate) base: String,
    pub(crate) endpoint: String,
    #[serde(default)]
    pub(crate) params: Value,
    pub(crate) method: String,
    #[serde(default)]
    pub(crate) body: Option<Value>,
    #[serde(default)]
    pub(crate) cookie: Option<String>,
    #[serde(default, alias = "allow_error_body")]
    pub(crate) allow_error_body: Option<bool>,
}

#[derive(Debug, Serialize)]
pub(crate) struct ApiResponse {
    pub(crate) ok: bool,
    pub(crate) status: u16,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub(crate) headers: Option<Value>,
    pub(crate) body: String,
    pub(crate) cookie: Option<String>,
    pub(crate) error: Option<String>,
}

struct ProviderPolicy {
    allowed_hosts: &'static [&'static str],
    referer: Option<&'static str>,
}

fn provider_policy(provider: Option<&str>) -> Result<ProviderPolicy, String> {
    match provider.unwrap_or("netease") {
        "netease" => Ok(ProviderPolicy {
            allowed_hosts: NETEASE_ALLOWED_HOSTS,
            referer: Some("https://music.163.com/"),
        }),
        provider => Err(format!("Unsupported API provider: {provider}")),
    }
}

fn is_allowed_host(policy: &ProviderPolicy, host: &str) -> bool {
    policy.allowed_hosts.iter().any(|allowed| host == *allowed)
}

/// SSRF 校验。两处都写成「拒绝」而非「有则查」：
/// - 取不到 host 直接拒绝——写成 `if let Some(host)` 会让任何解析异常变成放行；
/// - 端口也算 origin 的一部分，`host_str()` 不含端口，只比 host 会放行
///   `music.xubuyuan.top:8443` 这类同主机异端口的地址。
fn validate_api_url(policy: &ProviderPolicy, url: &reqwest::Url) -> Result<(), String> {
    let host = url
        .host_str()
        .ok_or_else(|| format!("API url has no host: {url}"))?;
    if !is_allowed_host(policy, host) {
        return Err(format!("API host not allowed: {host}"));
    }
    if url.port().is_some() {
        return Err(format!("API url must not specify a port: {url}"));
    }
    Ok(())
}

fn build_api_url(base: &str, endpoint: &str) -> Result<reqwest::Url, String> {
    let base = base.trim_end_matches('/');
    let endpoint = endpoint.trim_start_matches('/');
    let url = reqwest::Url::parse(&format!("{base}/{endpoint}"))
        .map_err(|error| format!("Invalid API url: {error}"))?;

    match url.scheme() {
        "http" | "https" => Ok(url),
        scheme => Err(format!("Unsupported API url scheme: {scheme}")),
    }
}

fn value_to_string(value: &Value) -> String {
    match value {
        Value::String(s) => s.clone(),
        Value::Bool(b) => b.to_string(),
        Value::Number(n) => n.to_string(),
        _ => value.to_string(),
    }
}

/// params 全部拼进 query；cookie 只在 GET 时额外拼一份。
/// 注意 `params` 不是对象（null 等）时整段跳过，连 cookie 都不拼——原实现就是这个形状，
/// 调用方要带 cookie 进 query 必须给一个对象（哪怕是 `{}`）。
fn append_query_pairs(url: &mut reqwest::Url, params: &Value, cookie: Option<&str>) {
    if let Some(map) = params.as_object() {
        let mut pairs = url.query_pairs_mut();
        for (key, value) in map {
            if value.is_null() {
                continue;
            }
            pairs.append_pair(key, &value_to_string(value));
        }
        if let Some(cookie) = cookie.filter(|cookie| !cookie.is_empty()) {
            pairs.append_pair("cookie", cookie);
        }
    }
}

fn value_to_form_pairs(body: &Value, cookie: Option<&str>) -> Vec<(String, String)> {
    let mut pairs = Vec::new();
    let body_has_cookie = body
        .as_object()
        .is_some_and(|map| map.contains_key("cookie"));
    if let Some(map) = body.as_object() {
        for (key, value) in map {
            if value.is_null() {
                continue;
            }
            pairs.push((key.clone(), value_to_string(value)));
        }
    }
    // body 里已经带了 cookie 就不要再追加：否则表单会出现两个同名字段，且两处的值不同
    // （调用方传的是原始 cookie，这里是补过 os=pc 的），服务端取哪个不确定。
    if !body_has_cookie {
        if let Some(cookie) = cookie.filter(|cookie| !cookie.is_empty()) {
            pairs.push(("cookie".to_string(), cookie.to_string()));
        }
    }
    pairs
}

fn collect_set_cookie(headers: &HeaderMap) -> String {
    headers
        .get_all(reqwest::header::SET_COOKIE)
        .iter()
        .filter_map(|value| value.to_str().ok())
        .filter_map(|value| value.split(';').next())
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .collect::<Vec<_>>()
        .join("; ")
}

/// 响应头摊平成 `{ name: "v1, v2" }`。同名多头的值按出现顺序用 `, ` 连接（HTTP 语义等价），
/// 非 ASCII 字节按 lossy 解码——头字段只用于排查，不值得为它失败整次请求。
/// Set-Cookie 的完整列表在 `cookie` 字段里，这里只是原样保留一份。
/// 键的顺序由 serde_json 的 Map 决定（字典序），不是响应头的出现顺序。
fn headers_to_json(headers: &HeaderMap) -> Value {
    let mut entries: Vec<(String, String)> = Vec::new();
    for (name, value) in headers {
        let key = name.as_str().to_string();
        let text = String::from_utf8_lossy(value.as_bytes()).into_owned();
        match entries.iter_mut().find(|(existing, _)| *existing == key) {
            Some(slot) => {
                slot.1.push_str(", ");
                slot.1.push_str(&text);
            }
            None => entries.push((key, text)),
        }
    }
    Value::Object(
        entries
            .into_iter()
            .map(|(key, value)| (key, Value::String(value)))
            .collect::<Map<_, _>>(),
    )
}

/// 报错时内联的响应体截断，含多字节字符时按字符切，不能切在 UTF-8 中间。
fn truncate_for_error(text: &str) -> String {
    if text.chars().count() <= MAX_ERROR_BODY_CHARS {
        return text.to_string();
    }
    let head: String = text.chars().take(MAX_ERROR_BODY_CHARS).collect();
    format!("{head}… (truncated)")
}

/// 全局 tokio 运行时。FFI 函数是同步的，只能在这里 `block_on` 驱动 reqwest。
/// 首次调用时惰性建，之后所有请求共用；建不起来（线程数受限等）时所有请求返回错误。
/// `pub(crate)`：webdav 模块也在 FFI 里跑异步请求，共用这一个 runtime（原版同一条线程模型）。
pub(crate) fn runtime() -> Option<&'static tokio::runtime::Runtime> {
    static RUNTIME: OnceLock<Option<tokio::runtime::Runtime>> = OnceLock::new();
    RUNTIME
        .get_or_init(|| {
            tokio::runtime::Builder::new_multi_thread()
                .worker_threads(2)
                .thread_name("zt-core-api")
                .enable_all()
                .build()
                .ok()
        })
        .as_ref()
}

/// 全局 HTTP 客户端，与 `src-tauri/src/lib.rs` 的 `http_client` 同源（显式锁 rustls，
/// 避免 feature 合并后默认 TLS 后端漂移）。
///
/// 刻意**不**开 `cookie_store`：原实现的 `state.client` 也没有 cookie jar，登录态的唯一
/// 来源是入参 cookie，清理动作由上层会话负责。开了 jar 会让 Rust 侧留一份副本，
/// 退出登录后被自动重放、多账号之间串号，且和手写的 `Cookie` 头叠加。
/// `cookies` feature 仍留着，将来要做无状态外的缓存时不用再改依赖。
///
/// `pub(crate)`：webdav 模块共用这一个 client（原版两个 webdav 命令拿的也是同一份
/// `state.client`），15s 的默认超时对 PROPFIND 同样合适，大文件下载按请求覆盖成 600s。
pub(crate) fn client() -> Option<&'static reqwest::Client> {
    static CLIENT: OnceLock<Option<reqwest::Client>> = OnceLock::new();
    CLIENT
        .get_or_init(|| {
            reqwest::Client::builder()
                .use_rustls_tls()
                .cookie_store(false)
                .timeout(Duration::from_secs(API_TIMEOUT_SECS))
                .build()
                .ok()
        })
        .as_ref()
}

fn error_response(message: &str) -> ApiResponse {
    ApiResponse {
        ok: false,
        status: 0,
        headers: None,
        body: String::new(),
        cookie: None,
        error: Some(message.to_string()),
    }
}

fn execute(request: ApiRequest) -> ApiResponse {
    let ApiRequest {
        provider,
        base,
        endpoint,
        params,
        method,
        body,
        cookie,
        allow_error_body,
    } = request;
    let cookie = cookie.as_deref();

    let policy = match provider_policy(provider.as_deref()) {
        Ok(policy) => policy,
        Err(error) => return error_response(&error),
    };
    let mut url = match build_api_url(&base, &endpoint) {
        Ok(url) => url,
        Err(error) => return error_response(&error),
    };
    // SSRF 防护：仅允许白名单内的 Host
    if let Err(error) = validate_api_url(&policy, &url) {
        return error_response(&error);
    }

    let method = method.to_uppercase();
    let is_post = match method.as_str() {
        "GET" => {
            append_query_pairs(&mut url, &params, cookie);
            false
        }
        "POST" => {
            // params 也要拼进 query，与浏览器路径（client.ts 的 request()）对齐：两边共用同一份
            // 调用代码，任何一侧少拼都会让 POST 的 query 参数在某个运行时静默消失。
            // 传 None 不重复附 cookie——POST 的 cookie 走表单字段，再加一份只是把登录态多泄一个地方。
            append_query_pairs(&mut url, &params, None);
            true
        }
        other => return error_response(&format!("Unsupported API method: {other}")),
    };

    let (Some(runtime), Some(client)) = (runtime(), client()) else {
        return error_response("API runtime unavailable: failed to start tokio or http client");
    };

    let mut builder = if is_post {
        client.post(url)
    } else {
        client.get(url)
    };

    builder = builder.header(USER_AGENT, APP_USER_AGENT);
    if let Some(referer) = policy.referer {
        builder = builder.header("Referer", referer);
    }

    if let Some(cookie) = cookie.filter(|cookie| !cookie.is_empty()) {
        let value = match HeaderValue::from_str(cookie) {
            Ok(value) => value,
            Err(error) => return error_response(&format!("Invalid cookie: {error}")),
        };
        builder = builder.header(COOKIE, value);
    }

    if is_post {
        let form_body = value_to_form_pairs(&body.unwrap_or_else(|| json!({})), cookie);
        builder = builder
            .header(CONTENT_TYPE, "application/x-www-form-urlencoded")
            .form(&form_body);
    }

    let outcome = runtime.block_on(async move {
        let response = builder
            .send()
            .await
            .map_err(|error| format!("API request failed: {error}"))?;
        let status = response.status();
        let set_cookie = collect_set_cookie(response.headers());
        let headers = headers_to_json(response.headers());
        if let Some(len) = response.content_length() {
            if len > MAX_API_BODY_BYTES {
                return Err(format!("API response too large: {len} bytes"));
            }
        }
        // 与原版的关键差异：这里回原始文本，JSON 解析（以及「200 + 非 JSON 不能当成功」
        // 的 code:-1 兜底，见 client.ts:181-185 与 api.rs 的 fallback_body）交给 Dart 侧。
        // C ABI 只能回字符串，Rust 侧解析再序列化一遍纯属白跑一趟。
        let text = response
            .text()
            .await
            .map_err(|error| format!("API response read failed: {error}"))?;
        Ok::<_, String>((status, headers, set_cookie, text))
    });

    let (status, headers, set_cookie, text) = match outcome {
        Ok(value) => value,
        Err(error) => return error_response(&error),
    };

    let allowed = allow_error_body.unwrap_or(false);
    let ok = status.is_success() || allowed;
    let error = if ok {
        None
    } else {
        // 保留 `API error: {status}` 前缀：前端 isAuthError 靠它识别 301/302 掉登录
        let mut message = format!("API error: {status}");
        if !text.is_empty() {
            message.push(' ');
            message.push_str(&truncate_for_error(&text));
        }
        Some(message)
    };

    ApiResponse {
        ok,
        status: status.as_u16(),
        headers: Some(headers),
        body: text,
        cookie: Some(set_cookie),
        error,
    }
}

/// 连兜底 JSON 都拼不出来时的最后一级返回，必须是合法 JSON 且不含 NUL。
const FALLBACK_JSON: &str =
    r#"{"ok":false,"status":0,"body":"","cookie":null,"error":"zt_core internal error"}"#;

fn to_json(response: ApiResponse) -> String {
    // ApiResponse 的字段全是可序列化的，正常情况下不会走到兜底分支。
    serde_json::to_string(&response).unwrap_or_else(|_| FALLBACK_JSON.to_string())
}

/// 把 String 变成调用方负责释放的 C 字符串。
/// JSON 里的 NUL 早被 serde 转义成 `\\u0000`，`retain` 只是万一手工拼串时的兜底。
/// `pub(crate)`：db 模块的 `zt_core_db_*` 复用同一个出口，保证释放协议只有一处定义。
pub(crate) fn into_c_string(mut text: String) -> *mut c_char {
    if text.contains('\0') {
        text.retain(|c| c != '\0');
    }
    CString::new(text)
        .map(CString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}

/// 网易云 API 代理。入参是一段 UTF-8 JSON（见模块注释的协议），返回同样新分配的 JSON
/// C 字符串，用完后必须交给 `zt_core_string_free`。
///
/// 阻塞语义：函数会在当前线程上等完整次请求（上限 `API_TIMEOUT_SECS`）。Dart 侧别在
/// UI isolate 上直接调，放到 worker isolate / `Isolate.run` 里，否则界面会卡住。
/// 任何错误（含 panic）都不会穿过 FFI：统一以 `{"ok":false,...}` 返回。
#[no_mangle]
pub extern "C" fn zt_core_api_request(request_json: *const c_char) -> *mut c_char {
    let outcome = std::panic::catch_unwind(AssertUnwindSafe(|| {
        if request_json.is_null() {
            return to_json(error_response("request_json is a null pointer"));
        }
        // SAFETY: 调用方保证传入以 NUL 结尾的合法 C 字符串，且在本函数返回前保持有效。
        let raw = match unsafe { CStr::from_ptr(request_json) }.to_str() {
            Ok(raw) => raw,
            Err(_) => return to_json(error_response("request_json is not valid UTF-8")),
        };
        match serde_json::from_str::<ApiRequest>(raw) {
            Ok(request) => to_json(execute(request)),
            Err(error) => to_json(error_response(&format!("Invalid request JSON: {error}"))),
        }
    }));

    let text = match outcome {
        Ok(text) => text,
        // panic 被吞掉只发生在实现出 bug 时；原地 panic 外溢会直接带走宿主进程。
        Err(_) => to_json(error_response("panicked in zt_core_api_request")),
    };
    into_c_string(text)
}

#[cfg(test)]
mod tests {
    use super::*;
    use reqwest::header::SET_COOKIE;

    fn url(raw: &str) -> reqwest::Url {
        reqwest::Url::parse(raw).expect("test url")
    }

    fn parse_request(raw: &str) -> ApiRequest {
        serde_json::from_str(raw).expect("test request parses")
    }

    #[test]
    fn provider_policy_defaults_to_netease_and_rejects_unknown_providers() {
        let policy = provider_policy(None).expect("default provider policy");
        assert!(is_allowed_host(&policy, "music.xubuyuan.top"));
        assert!(is_allowed_host(&policy, "interface3.music.163.com"));
        // 后缀匹配会被 `attacker-music.163.com` 绕过，必须精确相等
        assert!(!is_allowed_host(&policy, "attacker-music.163.com"));
        assert!(!is_allowed_host(&policy, "music.163.com.evil.cn"));
        assert_eq!(policy.referer, Some("https://music.163.com/"));
        assert!(provider_policy(Some("qq")).is_err());
    }

    #[test]
    fn validate_api_url_rejects_non_whitelisted_hosts_and_any_port() {
        let policy = provider_policy(None).expect("default provider policy");

        assert!(validate_api_url(&policy, &url("https://music.xubuyuan.top/a")).is_ok());
        // 默认端口不算显式端口（url crate 会归一化掉）
        assert!(validate_api_url(&policy, &url("https://music.xubuyuan.top:443/a")).is_ok());
        assert!(validate_api_url(&policy, &url("http://music.163.com/a")).is_ok());

        assert!(validate_api_url(&policy, &url("https://music.xubuyuan.top:8443/a")).is_err());
        assert!(validate_api_url(&policy, &url("https://evil.com/a")).is_err());
        assert!(validate_api_url(&policy, &url("https://music.163.com.evil.com/a")).is_err());
        assert!(validate_api_url(&policy, &url("https://music.xubuyuan.top@evil.com/a")).is_err());
        // 拿不到 host 必须是拒绝而不是放行
        let no_host = url("data:text/plain,hello");
        assert_eq!(
            validate_api_url(&policy, &no_host).unwrap_err(),
            format!("API url has no host: {no_host}")
        );
    }

    #[test]
    fn build_api_url_joins_base_and_endpoint_and_requires_http() {
        assert_eq!(
            build_api_url("https://music.xubuyuan.top/", "/api/v3/search")
                .unwrap()
                .as_str(),
            "https://music.xubuyuan.top/api/v3/search"
        );
        assert_eq!(
            build_api_url("https://music.xubuyuan.top", "api/v3/search")
                .unwrap()
                .as_str(),
            "https://music.xubuyuan.top/api/v3/search"
        );
        assert_eq!(
            build_api_url("http://music.163.com", "/api/x")
                .unwrap()
                .scheme(),
            "http"
        );
        assert!(build_api_url("ftp://music.163.com", "/api/x").is_err());
        assert!(build_api_url("music.163.com", "/api/x").is_err());
    }

    /// 摊平成解码后的 (key, value) 列表，比对时不用猜 form-urlencoded 的转义细节。
    fn query_pairs(url: &reqwest::Url) -> Vec<(String, String)> {
        url.query_pairs()
            .map(|(key, value)| (key.into_owned(), value.into_owned()))
            .collect()
    }

    #[test]
    fn append_query_pairs_skips_nulls_and_stringifies_scalars() {
        let mut target = url("https://music.163.com/api/x");
        let params = json!({
            "id": 123,
            "flag": true,
            "ua": "v1",
            "skip": null,
            "nested": { "a": 1 }
        });
        append_query_pairs(&mut target, &params, Some("MUSIC_U=x; os=pc"));
        assert_eq!(
            query_pairs(&target),
            vec![
                ("flag".to_string(), "true".to_string()),
                ("id".to_string(), "123".to_string()),
                ("nested".to_string(), r#"{"a":1}"#.to_string()),
                ("ua".to_string(), "v1".to_string()),
                ("cookie".to_string(), "MUSIC_U=x; os=pc".to_string()),
            ],
            "null 项跳过，标量转字符串，对象回 JSON，cookie 追加在最后"
        );
    }

    #[test]
    fn append_query_pairs_touches_nothing_when_params_is_not_an_object() {
        // 原实现的形状：params 非对象时连 cookie 都不拼，别在迁移时"顺手修好"
        let mut target = url("https://music.163.com/api/x");
        append_query_pairs(&mut target, &Value::Null, Some("MUSIC_U=x"));
        assert_eq!(target.as_str(), "https://music.163.com/api/x");

        // 空对象 + 空 cookie 仍会进分支，`query_pairs_mut()` 会挂一个光秃秃的 `?`——
        // 原实现如此，服务端不在意，这里只断言没多出任何键值对。
        append_query_pairs(&mut target, &json!({}), Some(""));
        assert_eq!(query_pairs(&target), Vec::<(String, String)>::new());
    }

    #[test]
    fn post_keeps_params_in_query_but_leaves_cookie_to_the_form() {
        let request = parse_request(
            r#"{"base":"https://music.xubuyuan.top","endpoint":"/w/xx","method":"POST",
                "params":{"ts":1},"body":{"id":7},"cookie":"MUSIC_U=x"}"#,
        );
        let mut target = url("https://music.xubuyuan.top/w/xx");
        // execute 里 POST 走这条分支：cookie 传 None
        append_query_pairs(&mut target, &request.params, None);
        assert_eq!(target.as_str(), "https://music.xubuyuan.top/w/xx?ts=1");
        assert_eq!(
            value_to_form_pairs(&request.body.unwrap(), request.cookie.as_deref()),
            vec![
                ("id".to_string(), "7".to_string()),
                ("cookie".to_string(), "MUSIC_U=x".to_string()),
            ]
        );
    }

    #[test]
    fn value_to_form_pairs_keeps_a_single_cookie_field() {
        let body = json!({ "cookie": "MUSIC_U=raw", "timestamp": 1 });
        let pairs = value_to_form_pairs(&body, Some("MUSIC_U=raw; os=pc"));
        assert_eq!(
            pairs.iter().filter(|(key, _)| key == "cookie").count(),
            1,
            "body 已带 cookie 时不能再追加一份"
        );
        assert_eq!(
            pairs,
            vec![
                ("cookie".to_string(), "MUSIC_U=raw".to_string()),
                ("timestamp".to_string(), "1".to_string()),
            ]
        );

        assert_eq!(
            value_to_form_pairs(&json!({ "skip": null, "ok": false }), None),
            vec![("ok".to_string(), "false".to_string())]
        );
        // body 不是对象（null 等）时只剩 cookie
        assert_eq!(
            value_to_form_pairs(&Value::Null, Some("a=b")),
            vec![("cookie".to_string(), "a=b".to_string())]
        );
        assert_eq!(
            value_to_form_pairs(&json!({}), Some("")),
            Vec::<(String, String)>::new()
        );
    }

    #[test]
    fn collect_set_cookie_keeps_all_cookie_pairs() {
        let mut headers = HeaderMap::new();
        headers.append(
            SET_COOKIE,
            HeaderValue::from_static("MUSIC_U=token; Path=/; HttpOnly"),
        );
        headers.append(
            SET_COOKIE,
            HeaderValue::from_static("__csrf=csrf; Max-Age=3600; SameSite=Lax"),
        );
        headers.append(SET_COOKIE, HeaderValue::from_static("NMTID=nmt"));

        assert_eq!(
            collect_set_cookie(&headers),
            "MUSIC_U=token; __csrf=csrf; NMTID=nmt"
        );
    }

    #[test]
    fn collect_set_cookie_ignores_empty_and_invalid_values() {
        let mut headers = HeaderMap::new();
        headers.append(SET_COOKIE, HeaderValue::from_static(" ; Path=/"));
        headers.append(SET_COOKIE, HeaderValue::from_bytes(&[0xff]).unwrap());

        assert_eq!(collect_set_cookie(&headers), "");
    }

    #[test]
    fn headers_to_json_joins_repeated_names() {
        let mut headers = HeaderMap::new();
        headers.insert(
            reqwest::header::CONTENT_TYPE,
            HeaderValue::from_static("application/json"),
        );
        headers.append(SET_COOKIE, HeaderValue::from_static("a=1"));
        headers.append(SET_COOKIE, HeaderValue::from_static("b=2"));

        let value = headers_to_json(&headers);
        assert_eq!(value["content-type"], json!("application/json"));
        assert_eq!(value["set-cookie"], json!("a=1, b=2"));
    }

    #[test]
    fn truncate_for_error_caps_long_bodies() {
        let short = r#"{"code":301,"msg":"need login"}"#;
        assert_eq!(truncate_for_error(short), short);

        // 含多字节字符时按字符截断，不能切在 UTF-8 中间
        let long = "长".repeat(4096);
        let truncated = truncate_for_error(&long);
        assert!(truncated.ends_with("… (truncated)"));
        assert!(truncated.chars().count() < MAX_ERROR_BODY_CHARS + 20);
    }

    #[test]
    fn request_json_round_trips_the_c_abi_protocol() {
        let raw = r#"{
            "provider": "netease",
            "base": "https://music.xubuyuan.top",
            "endpoint": "/api/cloudsearch/pc",
            "method": "POST",
            "params": { "keywords": "周杰伦", "limit": 30 },
            "body": { "os": "pc" },
            "cookie": "MUSIC_U=x",
            "allowErrorBody": true
        }"#;
        let request = parse_request(raw);
        assert_eq!(request.provider.as_deref(), Some("netease"));
        assert_eq!(request.method, "POST");
        assert_eq!(request.params["limit"], json!(30));
        assert_eq!(request.body.as_ref().unwrap()["os"], json!("pc"));
        assert_eq!(request.cookie.as_deref(), Some("MUSIC_U=x"));
        assert_eq!(request.allow_error_body, Some(true));

        // 缺省项：params/body/cookie/allowErrorBody 都可省略
        let minimal =
            parse_request(r#"{"base":"https://music.163.com","endpoint":"/api/x","method":"GET"}"#);
        assert!(minimal.provider.is_none());
        assert_eq!(minimal.params, Value::Null);
        assert!(minimal.body.is_none());
        assert!(minimal.cookie.is_none());
        assert!(minimal.allow_error_body.is_none());

        // 蛇形别名同样接受，免得 Dart 侧写错一个键就静默丢掉开关
        assert_eq!(
            parse_request(r#"{"base":"b","endpoint":"/e","method":"GET","allow_error_body":true}"#)
                .allow_error_body,
            Some(true)
        );

        // 缺 base / method 是硬错误，不能默认成空串
        assert!(serde_json::from_str::<ApiRequest>(r#"{"base":"b"}"#).is_err());
    }

    #[test]
    fn response_json_matches_the_documented_shape() {
        let ok = ApiResponse {
            ok: true,
            status: 200,
            headers: Some(json!({ "content-type": "application/json" })),
            body: "{\"code\":0}".to_string(),
            cookie: Some("MUSIC_U=x".to_string()),
            error: None,
        };
        let value: Value = serde_json::from_str(&to_json(ok)).expect("ok response is json");
        assert_eq!(
            value,
            json!({
                "ok": true,
                "status": 200,
                "headers": { "content-type": "application/json" },
                "body": "{\"code\":0}",
                "cookie": "MUSIC_U=x",
                "error": null
            })
        );

        // 没拿到响应时 headers 整个省略，status 归 0
        let failed: Value = serde_json::from_str(&to_json(error_response("boom"))).unwrap();
        assert_eq!(
            failed,
            json!({ "ok": false, "status": 0, "body": "", "cookie": null, "error": "boom" })
        );
        assert!(failed.get("headers").is_none());
    }

    /// 走一遍真实导出函数，断言回包是可解析的失败 JSON。
    fn expect_ffi_error(request_json: *const c_char, needle: &str) {
        let ptr = zt_core_api_request(request_json);
        assert!(!ptr.is_null());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);

        let value: Value = serde_json::from_str(&text).expect("ffi reply is json");
        assert_eq!(value["ok"], json!(false), "{text}");
        assert_eq!(value["status"], json!(0), "{text}");
        assert_eq!(value["body"], json!(""), "{text}");
        assert_eq!(value["cookie"], Value::Null, "{text}");
        assert!(
            value["headers"].is_null(),
            "没拿到响应时不该有 headers：{text}"
        );
        assert!(
            value["error"].as_str().is_some_and(|e| e.contains(needle)),
            "expected {needle:?} in {text}"
        );
    }

    #[test]
    fn ffi_entry_point_never_panics_and_always_returns_json() {
        // 这些用例都在建运行时之前返回，所以不碰网络、不占端口、CI 上稳定
        expect_ffi_error(std::ptr::null(), "request_json is a null pointer");

        // CString 必须活到调用返回，不能图省事写成 `CString::new(..).unwrap().as_ptr()`
        let bad_json = CString::new("not json").unwrap();
        expect_ffi_error(bad_json.as_ptr(), "Invalid request JSON");

        let cases = [
            (
                r#"{"provider":"qq","base":"https://music.163.com","endpoint":"/x","method":"GET"}"#,
                "Unsupported API provider: qq",
            ),
            (
                r#"{"base":"https://evil.com","endpoint":"/x","method":"GET"}"#,
                "API host not allowed: evil.com",
            ),
            (
                r#"{"base":"https://music.xubuyuan.top.evil.com","endpoint":"/x","method":"GET"}"#,
                "API host not allowed: music.xubuyuan.top.evil.com",
            ),
            (
                r#"{"base":"file:///etc/passwd","endpoint":"x","method":"GET"}"#,
                "Unsupported API url scheme: file",
            ),
            (
                r#"{"base":"https://music.163.com","endpoint":"/x","method":"DELETE"}"#,
                "Unsupported API method: DELETE",
            ),
            (
                r#"{"base":"https://music.163.com:8443","endpoint":"/x","method":"GET"}"#,
                "API url must not specify a port",
            ),
        ];
        for (raw, needle) in cases {
            let request = CString::new(raw).unwrap();
            expect_ffi_error(request.as_ptr(), needle);
        }
    }
}
