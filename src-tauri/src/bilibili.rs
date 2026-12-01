use std::sync::Mutex;
use reqwest::header::{COOKIE, REFERER, SET_COOKIE, USER_AGENT};
use serde::Serialize;
use serde_json::Value;
use tauri::State;
use crate::{AppState, APP_USER_AGENT};

#[derive(Default)]
pub struct BiliState(Mutex<Session>);

#[derive(Default)]
struct Session {
    generation: u64,
    pending_key: Option<String>,
    cookie: Option<String>,
    name: Option<String>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct QrStart { url: String, generation: u64 }

#[derive(Serialize)]
pub struct BiliStatus { status: &'static str, name: Option<String> }

async fn json(mut response: reqwest::Response) -> Result<Value, String> {
    if !response.status().is_success() { return Err(format!("B 站请求失败: HTTP {}", response.status())); }
    if response.content_length().unwrap_or(0) > 1024 * 1024 { return Err("B 站响应过大".into()); }
    let mut bytes = Vec::new();
    while let Some(chunk) = response.chunk().await.map_err(|_| "读取 B 站响应失败")? {
        if bytes.len() + chunk.len() > 1024 * 1024 { return Err("B 站响应过大".into()); }
        bytes.extend_from_slice(&chunk);
    }
    serde_json::from_slice(&bytes).map_err(|_| "B 站响应格式错误".into())
}

fn request(client: &reqwest::Client, url: &str) -> reqwest::RequestBuilder {
    client.get(url).header(USER_AGENT, APP_USER_AGENT).header(REFERER, "https://www.bilibili.com/")
}

#[tauri::command]
pub async fn bili_qr_start(state: State<'_, AppState>, bili: State<'_, BiliState>) -> Result<QrStart, String> {
    let generation = {
        let mut session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        session.generation = session.generation.wrapping_add(1);
        session.pending_key = None;
        session.generation
    };
    let data = json(request(&state.client, "https://passport.bilibili.com/x/passport-login/web/qrcode/generate").send().await.map_err(|_| "获取 B 站二维码失败")?).await?;
    if data["code"].as_i64() != Some(0) { return Err("获取 B 站二维码失败".into()); }
    let url = data["data"]["url"].as_str().ok_or("二维码数据不完整")?;
    let parsed = reqwest::Url::parse(url).map_err(|_| "二维码地址无效")?;
    if parsed.scheme() != "https" || !matches!(parsed.host_str(), Some("passport.bilibili.com" | "account.bilibili.com")) || parsed.port().is_some() || !parsed.username().is_empty() || parsed.password().is_some() { return Err("二维码地址无效".into()); }
    let key = data["data"]["qrcode_key"].as_str().filter(|key| !key.is_empty() && key.len() <= 256 && key.chars().all(|c| c.is_ascii_alphanumeric())).ok_or("二维码标识无效")?;
    let mut session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
    if session.generation != generation { return Err("二维码请求已取消".into()); }
    session.pending_key = Some(key.to_owned());
    Ok(QrStart { url: url.to_owned(), generation })
}

#[tauri::command]
pub async fn bili_qr_poll(state: State<'_, AppState>, bili: State<'_, BiliState>, generation: u64) -> Result<BiliStatus, String> {
    let key = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        if session.generation != generation { return Err("二维码请求已取消".into()); }
        session.pending_key.clone().ok_or("二维码已失效")?
    };
    let response = request(&state.client, "https://passport.bilibili.com/x/passport-login/web/qrcode/poll").query(&[("qrcode_key", &key)]).send().await.map_err(|_| "查询二维码失败")?;
    let cookie = response.headers().get_all(SET_COOKIE).iter().filter_map(|v| v.to_str().ok()).filter_map(|v| v.split(';').next()).filter(|v| !v.is_empty()).collect::<Vec<_>>().join("; ");
    let data = json(response).await?;
    if data["code"].as_i64() != Some(0) { return Err("查询二维码失败".into()); }
    let status = match data["data"]["code"].as_i64() {
        Some(86101) => "waiting", Some(86090) => "scanned", Some(86038) => "expired", Some(0) => "success", _ => return Err("未知二维码状态".into()),
    };
    if status != "success" { return Ok(BiliStatus { status, name: None }); }
    if !cookie.split(';').any(|part| part.trim().starts_with("SESSDATA=")) { return Err("登录响应缺少会话信息".into()); }
    let nav = json(request(&state.client, "https://api.bilibili.com/x/web-interface/nav").header(COOKIE, &cookie).send().await.map_err(|_| "验证 B 站账号失败")?).await?;
    if nav["code"].as_i64() != Some(0) || nav["data"]["isLogin"].as_bool() != Some(true) { return Err("B 站账号验证失败".into()); }
    let name = nav["data"]["uname"].as_str().filter(|name| !name.is_empty()).ok_or("B 站账号信息不完整")?.to_owned();
    let mut session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
    if session.generation != generation || session.pending_key.as_deref() != Some(key.as_str()) { return Err("二维码请求已取消".into()); }
    session.cookie = Some(cookie);
    session.name = Some(name.clone());
    session.pending_key = None;
    Ok(BiliStatus { status, name: Some(name) })
}

#[tauri::command]
pub fn bili_session(bili: State<'_, BiliState>) -> Result<BiliStatus, String> {
    let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
    Ok(BiliStatus { status: if session.cookie.is_some() { "success" } else { "logged_out" }, name: session.name.clone() })
}

#[tauri::command]
pub fn bili_qr_cancel(bili: State<'_, BiliState>, generation: u64) -> Result<(), String> {
    let mut session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
    if session.generation == generation && session.pending_key.is_some() {
        session.generation = session.generation.wrapping_add(1);
        session.pending_key = None;
    }
    Ok(())
}

#[tauri::command]
pub fn bili_logout(bili: State<'_, BiliState>) -> Result<(), String> {
    let mut session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
    session.generation = session.generation.wrapping_add(1);
    session.pending_key = None;
    session.cookie = None;
    session.name = None;
    Ok(())
}
