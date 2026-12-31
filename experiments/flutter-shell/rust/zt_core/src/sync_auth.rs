//! ZT 同步账户（PocketBase `users` 集合）的登录与注册 C ABI。
//!
//! 端点与字段严格对齐服务端实现：
//! - 登录：`POST {base}/api/collections/users/auth-with-password`，body
//!   `{identity, password}`，响应 `{token, record: {id, email, name, ...}}`
//!   （`pb_migrations/1797900004_self_registration.js` 把 `authRule` 钉成 `""`，
//!   未验证邮箱也能拿到 token）。
//! - 注册：**没有独立的注册端点**，走通用记录接口
//!   `POST {base}/api/collections/users/records`，body
//!   `{email, password, passwordConfirm, inviteCode, syncEnabled, name?}`
//!   （`pb_migrations/1797900004` 的 `createRule = ""` 允许匿名建号，
//!   `passwordConfirm` 必填；`pb_hooks/main.pb.js` 的 `onRecordCreate` 校验并占用
//!   一次性邀请码 `inviteCode`，无效时 `throw new ApiError(400, "邀请码无效")` 等；
//!   `syncEnabled` 来自 `1797900001_users_sync_fields.js`）。注册成功返回记录本体，
//!   不返回 token。
//!
//! 两个导出都只做请求并返回结果，**不**写 Rust 侧的同步会话；会话由 Dart 侧在登录
//! 成功（或注册返回 token）后调用 `zt_core_sync_set_session` 设置。
//!
//! # C ABI 协议
//!
//! 入参 UTF-8 C 字符串 JSON，返回新分配的 JSON C 字符串，用完交给
//! [`crate::zt_core_string_free`] 释放。
//! ```json
//! // zt_core_sync_login(request_json)
//! { "base": "https://sync.xubuyuan.top", "email": "a@b.com", "password": "pw" }
//! → { "ok": true, "token": "pb_...", "record": { "id": "abc", "email": "a@b.com", "name": "..." } }
//! // zt_core_sync_register(request_json)
//! { "base": "https://sync.xubuyuan.top", "email": "a@b.com", "password": "pw",
//!   "inviteCode": "ABCD-1234", "name": "可选" }
//! → { "ok": true, "record": { "id": "abc", "email": "a@b.com" } }
//!   （响应里若意外带 token 会原样附在顶层）
//! // 失败（两个接口同形）
//! { "ok": false, "error": "给人看的文本", "code": "bad_request" }
//! ```
//! `base` 缺省或空串用 [`crate::sync::DEFAULT_SYNC_BASE`]。`code` 给 Dart 做分支：
//! `bad_request`（入参/URL 不合法，或 PocketBase 400 类校验错误）、`auth`（登录凭据
//! 错误 / 401 / 403）、`remote`（网络、5xx、限流与响应解析失败）、`internal`（panic 兜底）。
//!
//! 阻塞语义与 [`crate::api`]、[`crate::sync`] 相同：同步 `block_on`，单请求上限 15s，
//! Dart 侧放到 worker isolate。

use std::ffi::c_char;

use serde::de::DeserializeOwned;
use serde::Deserialize;
use serde_json::{json, Value};

use crate::api::{client, into_c_string, runtime};
use crate::db::c_text;
use crate::sync::DEFAULT_SYNC_BASE;

/// 登录路径（PocketBase 标准密码认证）。
const LOGIN_PATH: &str = "api/collections/users/auth-with-password";
/// 注册路径（通用记录创建；邀请码由服务端钩子校验）。
const REGISTER_PATH: &str = "api/collections/users/records";

const FALLBACK_JSON: &str = r#"{"ok":false,"error":"zt_core internal error","code":"internal"}"#;

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LoginRequest {
    #[serde(default)]
    pub base: Option<String>,
    pub email: String,
    pub password: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RegisterRequest {
    #[serde(default)]
    pub base: Option<String>,
    pub email: String,
    pub password: String,
    #[serde(alias = "invite_code")]
    pub invite_code: String,
    #[serde(default)]
    pub name: Option<String>,
}

/// 失败分类：`error` 给人看，`code` 给 Dart 分支。
#[derive(Debug, PartialEq, Eq)]
pub struct Failure {
    pub error: String,
    pub code: &'static str,
}

impl Failure {
    fn new(error: impl Into<String>, code: &'static str) -> Self {
        Failure {
            error: error.into(),
            code,
        }
    }

    fn bad_request(error: impl Into<String>) -> Self {
        Failure::new(error, "bad_request")
    }

    fn remote(error: impl Into<String>) -> Self {
        Failure::new(error, "remote")
    }

    fn auth(error: impl Into<String>) -> Self {
        Failure::new(error, "auth")
    }
}

fn fail_reply(failure: Failure) -> String {
    json!({ "ok": false, "error": failure.error, "code": failure.code }).to_string()
}

// ---------------------------------------------------------------------------
// 纯函数：URL、请求体、错误映射、响应解析（可单测）
// ---------------------------------------------------------------------------

/// 规范化同步服务基址：缺省/空白用默认地址，去掉结尾斜杠，必须是带 host 的 http(s) URL。
pub fn normalize_base(base: Option<&str>) -> Result<String, Failure> {
    let raw = base.unwrap_or_default().trim();
    let raw = if raw.is_empty() {
        DEFAULT_SYNC_BASE
    } else {
        raw
    };
    let trimmed = raw.trim_end_matches('/');
    let url = reqwest::Url::parse(trimmed)
        .map_err(|error| Failure::bad_request(format!("同步服务器地址无效：{error}")))?;
    match url.scheme() {
        "http" | "https" => {}
        other => {
            return Err(Failure::bad_request(format!(
                "同步服务器地址必须使用 http 或 https：{other}"
            )))
        }
    }
    if url.host_str().is_none() {
        return Err(Failure::bad_request("同步服务器地址缺少主机名"));
    }
    if url.query().is_some() || url.fragment().is_some() {
        return Err(Failure::bad_request("同步服务器地址不能带查询参数或锚点"));
    }
    Ok(trimmed.to_string())
}

fn endpoint_url(base: &str, path: &str) -> Result<reqwest::Url, Failure> {
    reqwest::Url::parse(&format!("{base}/{path}"))
        .map_err(|error| Failure::bad_request(format!("同步服务器地址无效：{error}")))
}

/// 登录请求体：PocketBase 的字段名是 `identity`（不是 `identify`）。
pub fn login_body(email: &str, password: &str) -> Value {
    json!({ "identity": email, "password": password })
}

/// 注册请求体：`passwordConfirm` 必填（缺了 400），`inviteCode` 是真字段（钩子读它），
/// `syncEnabled` 与旧版 Tauri 客户端一致地开成 true；`name` 为空时不发。
pub fn register_body(email: &str, password: &str, invite_code: &str, name: Option<&str>) -> Value {
    let mut body = json!({
        "email": email,
        "password": password,
        "passwordConfirm": password,
        "inviteCode": invite_code,
        "syncEnabled": true,
    });
    if let Some(name) = name.map(str::trim).filter(|name| !name.is_empty()) {
        body["name"] = json!(name);
    }
    body
}

fn is_cjk(c: char) -> bool {
    ('\u{4e00}'..='\u{9fff}').contains(&c)
}

/// PocketBase 字段校验码 → 中文话术（与旧版 `src/lib/services/zt-account.ts` 对齐）。
fn field_code_text(field: &str, code: &str) -> Option<&'static str> {
    match code {
        "validation_invalid_credentials" => Some("邮箱或密码不正确"),
        "validation_not_unique" if field == "inviteCode" => Some("邀请码已被使用"),
        "validation_not_unique" => Some("该邮箱已注册"),
        "validation_invalid_email" => Some("邮箱格式不正确"),
        "validation_min_text_constraint" if field == "password" => Some("密码至少 8 位"),
        "validation_min_text_constraint" => Some("输入内容过短"),
        "validation_required" if field == "inviteCode" => Some("请输入邀请码"),
        "validation_required" => Some("请填写必填项"),
        _ => None,
    }
}

fn known_message(message: &str) -> Option<&'static str> {
    match message {
        "Failed to authenticate." => Some("邮箱或密码不正确"),
        "Too many requests." => Some("操作过于频繁，请稍后再试"),
        "The requested resource wasn't found." => Some("ZT 账户服务不存在该接口"),
        _ => None,
    }
}

fn classify(status: u16, invalid_credentials: bool) -> &'static str {
    if invalid_credentials || status == 401 || status == 403 {
        return "auth";
    }
    if (400..500).contains(&status) && status != 408 && status != 429 {
        return "bad_request";
    }
    "remote"
}

/// PocketBase 非 2xx 响应 → 人话 + 稳定错误码。
///
/// 错误体形如 `{status, message, data: {field: {code, message}}}`；钩子抛出的
/// `ApiError(400, "邀请码无效")` 只落在顶层 `message` 且是中文，原样透传。
pub fn map_http_error(status: u16, body: &str) -> Failure {
    let parsed: Option<Value> = serde_json::from_str(body).ok();
    let pb_message = parsed
        .as_ref()
        .and_then(|value| value.get("message"))
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let invalid_credentials = pb_message == "Failed to authenticate.";

    if let Some(data) = parsed
        .as_ref()
        .and_then(|value| value.get("data"))
        .and_then(Value::as_object)
    {
        for (field, entry) in data {
            let Some(code) = entry.get("code").and_then(Value::as_str) else {
                continue;
            };
            if code == "validation_invalid_credentials" {
                return Failure::auth("邮箱或密码不正确");
            }
            if let Some(text) = field_code_text(field, code) {
                return Failure::new(text, classify(status, invalid_credentials));
            }
            if let Some(message) = entry.get("message").and_then(Value::as_str) {
                let message = message.trim().trim_end_matches('.');
                if !message.is_empty() {
                    return Failure::new(message, classify(status, invalid_credentials));
                }
            }
        }
    }

    if let Some(text) = known_message(pb_message) {
        return Failure::new(text, classify(status, invalid_credentials));
    }
    if pb_message.chars().any(is_cjk) {
        return Failure::new(
            pb_message.trim_end_matches('.'),
            classify(status, invalid_credentials),
        );
    }
    if status == 401 || status == 403 {
        return Failure::auth("ZT 账户登录已失效，请重新登录");
    }
    Failure::new(
        format!("ZT 账户请求失败（{status}）"),
        classify(status, false),
    )
}

/// 只保留 UI 需要的账号字段：`id`、`email`，`name` 非空时才带。
fn record_summary(record: &Value) -> Option<Value> {
    let id = record
        .get("id")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|id| !id.is_empty())?;
    let email = record
        .get("email")
        .and_then(Value::as_str)
        .unwrap_or_default();
    let name = record
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    let mut summary = json!({ "id": id, "email": email });
    if !name.is_empty() {
        summary["name"] = json!(name);
    }
    Some(summary)
}

pub fn parse_login_response(body: &Value) -> Result<Value, Failure> {
    let token = body
        .get("token")
        .and_then(Value::as_str)
        .map(str::trim)
        .unwrap_or_default();
    if token.is_empty() {
        return Err(Failure::remote("ZT 账户登录失败：未返回会话"));
    }
    let record = body
        .get("record")
        .and_then(record_summary)
        .ok_or_else(|| Failure::remote("ZT 账户登录失败：服务端响应缺少账号信息"))?;
    Ok(json!({ "ok": true, "token": token, "record": record }))
}

/// 注册响应：标准 records create 返回记录本体，也兼容包一层 `{record: {...}}`；
/// 若响应带 token 则一并回传（当前服务端不返回，留给将来可能出现的变化）。
pub fn parse_register_response(body: &Value) -> Result<Value, Failure> {
    let record_value = if body.get("id").is_some() {
        body
    } else {
        body.get("record").unwrap_or(body)
    };
    let record = record_summary(record_value)
        .ok_or_else(|| Failure::remote("ZT 账户注册失败：服务端响应缺少账号信息"))?;
    let mut reply = json!({ "ok": true, "record": record });
    if let Some(token) = body
        .get("token")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|token| !token.is_empty())
    {
        reply["token"] = json!(token);
    }
    Ok(reply)
}

// ---------------------------------------------------------------------------
// 网络
// ---------------------------------------------------------------------------

async fn post_json(
    client: &reqwest::Client,
    url: reqwest::Url,
    body: &Value,
) -> Result<Value, Failure> {
    let response = client
        .post(url)
        .json(body)
        .send()
        .await
        .map_err(|error| Failure::remote(format!("无法连接 ZT 同步服务：{error}")))?;
    let status = response.status();
    let text = response.text().await.unwrap_or_default();
    if status.is_success() {
        return serde_json::from_str(&text)
            .map_err(|error| Failure::remote(format!("ZT 同步响应解析失败：{error}")));
    }
    Err(map_http_error(status.as_u16(), &text))
}

/// 与 api / sync 共用同一个 runtime 与 client（15s 超时、rustls、无 cookie jar）。
fn post_global(url: reqwest::Url, body: &Value) -> Result<Value, Failure> {
    let (Some(runtime), Some(client)) = (runtime(), client()) else {
        return Err(Failure::remote(
            "ZT 同步运行时不可用：tokio 或 http client 起不来",
        ));
    };
    runtime.block_on(post_json(client, url, body))
}

fn do_login(request: LoginRequest) -> String {
    let email = request.email.trim();
    if email.is_empty() {
        return fail_reply(Failure::bad_request("请输入邮箱"));
    }
    if request.password.is_empty() {
        return fail_reply(Failure::bad_request("请输入密码"));
    }
    let base = match normalize_base(request.base.as_deref()) {
        Ok(base) => base,
        Err(failure) => return fail_reply(failure),
    };
    let url = match endpoint_url(&base, LOGIN_PATH) {
        Ok(url) => url,
        Err(failure) => return fail_reply(failure),
    };
    let body = login_body(email, &request.password);
    match post_global(url, &body).and_then(|value| parse_login_response(&value)) {
        Ok(reply) => reply.to_string(),
        Err(failure) => fail_reply(failure),
    }
}

fn do_register(request: RegisterRequest) -> String {
    let email = request.email.trim();
    let invite_code = request.invite_code.trim();
    if email.is_empty() {
        return fail_reply(Failure::bad_request("请输入邮箱"));
    }
    if request.password.is_empty() {
        return fail_reply(Failure::bad_request("请输入密码"));
    }
    if request.password.chars().count() < 8 {
        return fail_reply(Failure::bad_request("密码至少 8 位"));
    }
    if invite_code.is_empty() {
        return fail_reply(Failure::bad_request("请输入邀请码"));
    }
    let base = match normalize_base(request.base.as_deref()) {
        Ok(base) => base,
        Err(failure) => return fail_reply(failure),
    };
    let url = match endpoint_url(&base, REGISTER_PATH) {
        Ok(url) => url,
        Err(failure) => return fail_reply(failure),
    };
    let body = register_body(
        email,
        &request.password,
        invite_code,
        request.name.as_deref(),
    );
    match post_global(url, &body).and_then(|value| parse_register_response(&value)) {
        Ok(reply) => reply.to_string(),
        Err(failure) => fail_reply(failure),
    }
}

// ---------------------------------------------------------------------------
// C ABI
// ---------------------------------------------------------------------------

fn guarded(build: impl FnOnce() -> String) -> *mut c_char {
    let text = match std::panic::catch_unwind(std::panic::AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => FALLBACK_JSON.to_string(),
    };
    into_c_string(text)
}

fn parse_request<T: DeserializeOwned>(request_json: *const c_char) -> Result<T, Failure> {
    let raw = c_text(request_json, "request_json").map_err(Failure::bad_request)?;
    serde_json::from_str(raw)
        .map_err(|error| Failure::bad_request(format!("request_json is not valid JSON: {error}")))
}

/// 登录 ZT 账户。成功只回 token 与账号信息，不写同步会话。
#[no_mangle]
pub extern "C" fn zt_core_sync_login(request_json: *const c_char) -> *mut c_char {
    guarded(|| match parse_request::<LoginRequest>(request_json) {
        Ok(request) => do_login(request),
        Err(failure) => fail_reply(failure),
    })
}

/// 用一次性邀请码注册 ZT 账户。成功只回账号信息（若响应带 token 才附上），不写同步会话。
#[no_mangle]
pub extern "C" fn zt_core_sync_register(request_json: *const c_char) -> *mut c_char {
    guarded(|| match parse_request::<RegisterRequest>(request_json) {
        Ok(request) => do_register(request),
        Err(failure) => fail_reply(failure),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::{CStr, CString};
    use std::io::{Read, Write};
    use std::net::{TcpListener, TcpStream};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use std::thread::JoinHandle;
    use std::time::Duration;

    fn c(text: &str) -> CString {
        CString::new(text).unwrap()
    }

    fn reply(ptr: *mut c_char) -> Value {
        assert!(!ptr.is_null(), "导出函数永远要回一个可解析的 JSON 串");
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        serde_json::from_str(&text)
            .unwrap_or_else(|error| panic!("ffi reply is not json ({error}): {text}"))
    }

    // ---- 纯函数 -------------------------------------------------------------

    #[test]
    fn normalize_base_defaults_and_validates() {
        assert_eq!(normalize_base(None).unwrap(), DEFAULT_SYNC_BASE);
        assert_eq!(normalize_base(Some("  ")).unwrap(), DEFAULT_SYNC_BASE);
        assert_eq!(
            normalize_base(Some(" https://sync.test/// ")).unwrap(),
            "https://sync.test"
        );
        assert!(normalize_base(Some("http://127.0.0.1:8080")).is_ok());

        for bad in [
            "sync.test",
            "ftp://sync.test",
            "https://sync.test?x=1",
            "https://sync.test/#frag",
        ] {
            let failure = normalize_base(Some(bad)).unwrap_err();
            assert_eq!(failure.code, "bad_request", "{bad}: {failure:?}");
        }
    }

    #[test]
    fn endpoint_urls_match_pocketbase_routes() {
        assert_eq!(
            endpoint_url("https://sync.test", LOGIN_PATH)
                .unwrap()
                .as_str(),
            "https://sync.test/api/collections/users/auth-with-password"
        );
        assert_eq!(
            endpoint_url("https://sync.test", REGISTER_PATH)
                .unwrap()
                .as_str(),
            "https://sync.test/api/collections/users/records"
        );
    }

    #[test]
    fn login_body_uses_identity_field() {
        assert_eq!(
            login_body("a@b.com", "secret123"),
            json!({ "identity": "a@b.com", "password": "secret123" })
        );
    }

    #[test]
    fn register_body_matches_pb_hook_and_users_collection() {
        assert_eq!(
            register_body("a@b.com", "secret123", "ABCD-1234", None),
            json!({
                "email": "a@b.com",
                "password": "secret123",
                "passwordConfirm": "secret123",
                "inviteCode": "ABCD-1234",
                "syncEnabled": true,
            }),
            "passwordConfirm 必填（缺了 400）、inviteCode 是钩子读的字段、syncEnabled 与旧客户端一致"
        );
        assert_eq!(
            register_body("a@b.com", "secret123", "ABCD-1234", Some("  小明  "))["name"],
            json!("小明")
        );
        assert!(
            register_body("a@b.com", "secret123", "ABCD-1234", Some("   "))
                .get("name")
                .is_none(),
            "空白 name 不发这个键"
        );
    }

    #[test]
    fn http_errors_map_to_stable_codes_and_chinese_text() {
        // 钩子抛的 ApiError(400, "邀请码无效") 只落在顶层 message
        for (message, code) in [
            ("缺少邀请码", "bad_request"),
            ("邀请码无效", "bad_request"),
            ("邀请码已被使用", "bad_request"),
        ] {
            let body = json!({ "status": 400, "message": message, "data": {} }).to_string();
            let failure = map_http_error(400, &body);
            assert_eq!(failure.error, message);
            assert_eq!(failure.code, code, "{message}");
        }

        let bad_login = json!({
            "status": 400,
            "message": "Failed to authenticate.",
            "data": { "identity": { "code": "validation_invalid_credentials", "message": "Failed to authenticate." } }
        })
        .to_string();
        let failure = map_http_error(400, &bad_login);
        assert_eq!(failure.error, "邮箱或密码不正确");
        assert_eq!(failure.code, "auth");

        let duplicate_email = json!({
            "status": 400,
            "message": "Failed to create record.",
            "data": { "email": { "code": "validation_not_unique", "message": "The value must be unique." } }
        })
        .to_string();
        let failure = map_http_error(400, &duplicate_email);
        assert_eq!(failure.error, "该邮箱已注册");
        assert_eq!(failure.code, "bad_request");

        let duplicate_invite = json!({
            "status": 400,
            "message": "Failed to create record.",
            "data": { "inviteCode": { "code": "validation_not_unique", "message": "The value must be unique." } }
        })
        .to_string();
        let failure = map_http_error(400, &duplicate_invite);
        assert_eq!(failure.error, "邀请码已被使用");
        assert_eq!(failure.code, "bad_request");

        let short_password = json!({
            "status": 400,
            "message": "Failed to create record.",
            "data": { "password": { "code": "validation_min_text_constraint", "message": "Must be at least 8 characters." } }
        })
        .to_string();
        assert_eq!(map_http_error(400, &short_password).error, "密码至少 8 位");

        let limited = json!({ "status": 429, "message": "Too many requests." }).to_string();
        let failure = map_http_error(429, &limited);
        assert_eq!(failure.error, "操作过于频繁，请稍后再试");
        assert_eq!(failure.code, "remote");

        let failure = map_http_error(500, "<html>boom</html>");
        assert_eq!(failure.error, "ZT 账户请求失败（500）");
        assert_eq!(failure.code, "remote");

        let failure = map_http_error(403, "");
        assert_eq!(failure.error, "ZT 账户登录已失效，请重新登录");
        assert_eq!(failure.code, "auth");

        // 未知校验码：取字段 message（去掉末尾句点）
        let unknown = json!({
            "status": 400,
            "message": "Failed to create record.",
            "data": { "email": { "code": "validation_something_new", "message": "Bad value." } }
        })
        .to_string();
        let failure = map_http_error(400, &unknown);
        assert_eq!(failure.error, "Bad value");
        assert_eq!(failure.code, "bad_request");
    }

    #[test]
    fn login_response_requires_token_and_record() {
        let ok = parse_login_response(&json!({
            "token": "pb_tok",
            "record": { "id": "u1", "email": "a@b.com", "name": "小明", "verified": false }
        }))
        .unwrap();
        assert_eq!(
            ok,
            json!({
                "ok": true,
                "token": "pb_tok",
                "record": { "id": "u1", "email": "a@b.com", "name": "小明" }
            }),
            "只保留 id/email/name，不把 verified 等内部字段透给 Dart"
        );

        let unnamed = parse_login_response(&json!({
            "token": "pb_tok",
            "record": { "id": "u1", "email": "a@b.com", "name": "" }
        }))
        .unwrap();
        assert!(unnamed["record"].get("name").is_none());

        assert_eq!(
            parse_login_response(&json!({ "record": { "id": "u1", "email": "a@b.com" } }))
                .unwrap_err(),
            Failure::remote("ZT 账户登录失败：未返回会话")
        );
        assert_eq!(
            parse_login_response(&json!({ "token": "t" })).unwrap_err(),
            Failure::remote("ZT 账户登录失败：服务端响应缺少账号信息")
        );
    }

    #[test]
    fn register_response_accepts_flat_record_and_optional_token() {
        let flat = parse_register_response(&json!({
            "id": "u2",
            "collectionId": "_pb_users_auth_",
            "email": "new@b.com",
            "inviteCode": "ABCD-1234"
        }))
        .unwrap();
        assert_eq!(
            flat,
            json!({ "ok": true, "record": { "id": "u2", "email": "new@b.com" } }),
            "标准 records create 返回记录本体，且不带 token"
        );

        let with_token = parse_register_response(&json!({
            "token": "tok",
            "record": { "id": "u2", "email": "new@b.com", "name": "新人" }
        }))
        .unwrap();
        assert_eq!(with_token["token"], json!("tok"));
        assert_eq!(with_token["record"]["name"], json!("新人"));

        assert_eq!(
            parse_register_response(&json!({ "email": "new@b.com" })).unwrap_err(),
            Failure::remote("ZT 账户注册失败：服务端响应缺少账号信息")
        );
    }

    // ---- FFI 入参校验（建运行时之前返回，不碰网络） ------------------------

    #[test]
    fn ffi_rejects_bad_requests_without_network() {
        assert_eq!(
            reply(zt_core_sync_login(std::ptr::null()))["code"],
            json!("bad_request")
        );
        assert_eq!(
            reply(zt_core_sync_register(std::ptr::null()))["code"],
            json!("bad_request")
        );
        assert_eq!(
            reply(zt_core_sync_login(c("not json").as_ptr()))["code"],
            json!("bad_request")
        );
        assert_eq!(
            reply(zt_core_sync_login(c(r#"{"email":"a@b.com"}"#).as_ptr()))["code"],
            json!("bad_request"),
            "缺 password"
        );
        let bad_base = reply(zt_core_sync_login(
            c(r#"{"email":"a@b.com","password":"x","base":"sync.test"}"#).as_ptr(),
        ));
        assert_eq!(bad_base["code"], json!("bad_request"), "{bad_base}");
        assert!(
            bad_base["error"]
                .as_str()
                .unwrap()
                .starts_with("同步服务器地址无效"),
            "{bad_base}"
        );
        assert_eq!(
            reply(zt_core_sync_login(
                c(r#"{"email":" ","password":"x"}"#).as_ptr()
            ))["error"],
            json!("请输入邮箱")
        );

        let missing_invite = reply(zt_core_sync_register(
            c(r#"{"email":"a@b.com","password":"secret123"}"#).as_ptr(),
        ));
        assert_eq!(missing_invite["code"], json!("bad_request"));
        assert!(
            missing_invite["error"]
                .as_str()
                .unwrap()
                .contains("inviteCode"),
            "{missing_invite}"
        );

        let short_password = reply(zt_core_sync_register(
            c(r#"{"email":"a@b.com","password":"short","inviteCode":"ABCD-1234"}"#).as_ptr(),
        ));
        assert_eq!(
            short_password,
            json!({ "ok": false, "error": "密码至少 8 位", "code": "bad_request" })
        );
        assert_eq!(
            reply(zt_core_sync_register(
                c(r#"{"email":"a@b.com","password":"secret123","inviteCode":"  ","base":"ftp://x"}"#).as_ptr(),
            ))["error"],
            json!("请输入邀请码")
        );
    }

    // ---- loopback：POST 的路径/请求体与错误响应解析 -------------------------

    struct FakeServer {
        base: String,
        requests: Arc<std::sync::Mutex<Vec<(String, String)>>>,
        stop: Arc<AtomicBool>,
        thread: Option<JoinHandle<()>>,
    }

    impl FakeServer {
        fn start(responses: Vec<String>) -> Self {
            let listener = TcpListener::bind("127.0.0.1:0").expect("loopback listener");
            let port = listener.local_addr().unwrap().port();
            listener.set_nonblocking(true).unwrap();
            let queue = Arc::new(std::sync::Mutex::new(responses));
            let requests = Arc::new(std::sync::Mutex::new(Vec::new()));
            let stop = Arc::new(AtomicBool::new(false));
            let (thread_stop, thread_queue, thread_requests) =
                (stop.clone(), queue, requests.clone());
            let thread = std::thread::spawn(move || {
                while !thread_stop.load(Ordering::Relaxed) {
                    match listener.accept() {
                        Ok((mut stream, _)) => {
                            // Windows：accept 出的套接字继承非阻塞，必须切回阻塞再读写。
                            let _ = stream.set_nonblocking(false);
                            let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
                            let _ = stream.set_write_timeout(Some(Duration::from_secs(10)));
                            read_and_reply(&mut stream, &thread_queue, &thread_requests);
                        }
                        Err(_) => std::thread::sleep(Duration::from_millis(2)),
                    }
                }
            });
            FakeServer {
                base: format!("http://127.0.0.1:{port}"),
                requests,
                stop,
                thread: Some(thread),
            }
        }

        fn requests(&self) -> Vec<(String, String)> {
            self.requests.lock().unwrap().clone()
        }
    }

    impl Drop for FakeServer {
        fn drop(&mut self) {
            self.stop.store(true, Ordering::Relaxed);
            if let Some(thread) = self.thread.take() {
                let _ = thread.join();
            }
        }
    }

    fn read_and_reply(
        stream: &mut TcpStream,
        queue: &std::sync::Mutex<Vec<String>>,
        requests: &std::sync::Mutex<Vec<(String, String)>>,
    ) {
        let mut buffer = Vec::new();
        let mut chunk = [0_u8; 1024];
        let header_end;
        loop {
            match stream.read(&mut chunk) {
                Ok(0) | Err(_) => return,
                Ok(n) => buffer.extend_from_slice(&chunk[..n]),
            }
            if let Some(pos) = buffer.windows(4).position(|w| w == b"\r\n\r\n") {
                header_end = pos + 4;
                break;
            }
            if buffer.len() > 64 * 1024 {
                return;
            }
        }
        let head = String::from_utf8_lossy(&buffer[..header_end]).to_string();
        let content_length = head
            .lines()
            .find_map(|line| {
                let (name, value) = line.split_once(':')?;
                if name.eq_ignore_ascii_case("content-length") {
                    value.trim().parse::<usize>().ok()
                } else {
                    None
                }
            })
            .unwrap_or(0);
        while buffer.len() < header_end + content_length {
            match stream.read(&mut chunk) {
                Ok(0) | Err(_) => break,
                Ok(n) => buffer.extend_from_slice(&chunk[..n]),
            }
        }
        let body = String::from_utf8_lossy(&buffer[header_end..]).to_string();
        requests.lock().unwrap().push((head, body));

        let reply = queue.lock().unwrap().remove(0);
        let _ = stream.write_all(reply.as_bytes());
        let _ = stream.flush();
    }

    fn http_response(status: &str, body: &str) -> String {
        format!(
            "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
            body.len()
        )
    }

    fn test_client() -> reqwest::Client {
        reqwest::Client::builder()
            .use_rustls_tls()
            .no_proxy()
            .timeout(Duration::from_secs(5))
            .build()
            .expect("test client")
    }

    #[test]
    fn loopback_login_posts_identity_and_password() {
        let server = FakeServer::start(vec![http_response(
            "200 OK",
            &json!({
                "token": "pb_tok",
                "record": { "id": "u1", "email": "a@b.com", "name": "小明" }
            })
            .to_string(),
        )]);
        let base = normalize_base(Some(&server.base)).unwrap();
        let url = endpoint_url(&base, LOGIN_PATH).unwrap();
        let body = login_body("a@b.com", "secret123");
        let runtime = runtime().expect("tokio runtime");
        let reply = runtime
            .block_on(post_json(&test_client(), url, &body))
            .and_then(|value| parse_login_response(&value))
            .expect("login reply");
        assert_eq!(
            reply,
            json!({
                "ok": true,
                "token": "pb_tok",
                "record": { "id": "u1", "email": "a@b.com", "name": "小明" }
            })
        );

        let requests = server.requests();
        assert_eq!(requests.len(), 1);
        let (head, sent) = &requests[0];
        assert!(
            head.starts_with("POST /api/collections/users/auth-with-password HTTP/1.1"),
            "{head}"
        );
        let sent: Value = serde_json::from_str(sent).unwrap();
        assert_eq!(
            sent,
            json!({ "identity": "a@b.com", "password": "secret123" })
        );
    }

    #[test]
    fn loopback_register_posts_invite_code_and_maps_hook_error() {
        let server = FakeServer::start(vec![
            http_response(
                "200 OK",
                &json!({ "id": "u2", "email": "new@b.com", "inviteCode": "ABCD-1234" }).to_string(),
            ),
            http_response(
                "400 Bad Request",
                &json!({ "status": 400, "message": "邀请码已被使用", "data": {} }).to_string(),
            ),
        ]);
        let base = normalize_base(Some(&server.base)).unwrap();
        let url = endpoint_url(&base, REGISTER_PATH).unwrap();
        let body = register_body("new@b.com", "secret123", "ABCD-1234", None);
        let runtime = runtime().expect("tokio runtime");
        let client = test_client();

        let created = runtime
            .block_on(post_json(&client, url.clone(), &body))
            .and_then(|value| parse_register_response(&value))
            .expect("register reply");
        assert_eq!(
            created,
            json!({ "ok": true, "record": { "id": "u2", "email": "new@b.com" } })
        );

        let failure = runtime
            .block_on(post_json(&client, url, &body))
            .unwrap_err();
        assert_eq!(failure.error, "邀请码已被使用");
        assert_eq!(failure.code, "bad_request");

        let requests = server.requests();
        assert_eq!(requests.len(), 2);
        let (head, sent) = &requests[0];
        assert!(
            head.starts_with("POST /api/collections/users/records HTTP/1.1"),
            "{head}"
        );
        let sent: Value = serde_json::from_str(sent).unwrap();
        assert_eq!(
            sent,
            json!({
                "email": "new@b.com",
                "password": "secret123",
                "passwordConfirm": "secret123",
                "inviteCode": "ABCD-1234",
                "syncEnabled": true,
            })
        );
    }
}
