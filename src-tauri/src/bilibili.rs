use std::path::{Path, PathBuf};
use std::sync::Mutex;
use reqwest::header::{COOKIE, REFERER, SET_COOKIE, USER_AGENT};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use tauri::{AppHandle, Manager, State};
use crate::{AppState, APP_USER_AGENT};

#[derive(Default)]
pub struct BiliState(Mutex<Session>);

#[derive(Default)]
struct Session {
    generation: u64,
    pending_key: Option<String>,
    cookie: Option<String>,
    name: Option<String>,
    mid: Option<u64>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct QrStart { url: String, generation: u64 }

#[derive(Serialize)]
pub struct BiliStatus { status: &'static str, name: Option<String> }

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BiliProfile {
    status: &'static str,
    mid: Option<u64>,
    name: Option<String>,
    avatar: Option<String>,
    sign: Option<String>,
    level: Option<u64>,
    following: Option<u64>,
    follower: Option<u64>,
}

/// 落盘用的最小结构。B 站 cookie 是长期凭证，只存本机自己的应用数据目录
#[derive(Serialize, Deserialize)]
struct StoredSession { cookie: String, name: Option<String>, mid: Option<u64> }

const SESSION_FILE: &str = "bilibili-session.json";

fn session_file(app: &AppHandle) -> Option<PathBuf> {
    app.path().app_data_dir().ok().map(|dir| dir.join(SESSION_FILE))
}

fn write_private(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    std::fs::write(path, bytes)?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600));
    }
    Ok(())
}

/// 登录成功后把会话写到磁盘，重启应用不必重新扫码
fn persist(app: &AppHandle, session: &Session) {
    let Some(path) = session_file(app) else { return };
    let Some(cookie) = session.cookie.clone() else { return };
    if let Some(parent) = path.parent() { let _ = std::fs::create_dir_all(parent); }
    let stored = StoredSession { cookie, name: session.name.clone(), mid: session.mid };
    if let Ok(bytes) = serde_json::to_vec(&stored) { let _ = write_private(&path, &bytes); }
}

fn forget(app: &AppHandle, bili: &BiliState) {
    if let Ok(mut session) = bili.0.lock() {
        session.generation = session.generation.wrapping_add(1);
        session.pending_key = None;
        session.cookie = None;
        session.name = None;
        session.mid = None;
    }
    if let Some(path) = session_file(app) { let _ = std::fs::remove_file(path); }
}

/// 内存里没有会话时从磁盘补一次；读不到就当没登录，不报错
fn restore(app: &AppHandle, bili: &BiliState) -> Result<(), String> {
    let mut session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
    if session.cookie.is_some() { return Ok(()); }
    let Some(path) = session_file(app) else { return Ok(()) };
    let Ok(bytes) = std::fs::read(path) else { return Ok(()) };
    let Ok(stored) = serde_json::from_slice::<StoredSession>(&bytes) else { return Ok(()) };
    if stored.cookie.trim().is_empty() { return Ok(()); }
    session.cookie = Some(stored.cookie);
    session.name = stored.name;
    session.mid = stored.mid;
    Ok(())
}

const JSON_LIMIT: usize = 1024 * 1024;
// Video metadata may contain many pages, descriptions and auxiliary fields.
// Keep the larger cap scoped to read-only video metadata endpoints.
const VIDEO_JSON_LIMIT: usize = 16 * 1024 * 1024;

async fn json(response: reqwest::Response) -> Result<Value, String> {
    json_bounded(response, JSON_LIMIT).await
}

async fn json_bounded(mut response: reqwest::Response, limit: usize) -> Result<Value, String> {
    if !response.status().is_success() { return Err(format!("B 站请求失败: HTTP {}", response.status())); }
    if response.content_length().unwrap_or(0) > limit as u64 { return Err("B 站响应过大".into()); }
    let mut bytes = Vec::new();
    while let Some(chunk) = response.chunk().await.map_err(|_| "读取 B 站响应失败")? {
        if chunk.len() > limit.saturating_sub(bytes.len()) { return Err("B 站响应过大".into()); }
        bytes.extend_from_slice(&chunk);
    }
    serde_json::from_slice(&bytes).map_err(|_| "B 站响应格式错误".into())
}

fn request(client: &reqwest::Client, url: &str) -> reqwest::RequestBuilder {
    client.get(url).header(USER_AGENT, APP_USER_AGENT).header(REFERER, "https://www.bilibili.com/")
}

fn safe_bili_image(value: Option<&str>) -> Option<String> {
    let raw = value?.trim().replace("http://", "https://");
    let url = reqwest::Url::parse(&raw).ok()?;
    let host = url.host_str()?;
    (url.scheme() == "https" && url.port().is_none() && url.username().is_empty() && url.password().is_none()
        && (host == "hdslb.com" || host.ends_with(".hdslb.com") || host == "bilibili.com" || host.ends_with(".bilibili.com")))
        .then(|| url.to_string())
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
pub async fn bili_qr_poll(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>, generation: u64) -> Result<BiliStatus, String> {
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
    let mid = nav["data"]["mid"].as_u64().filter(|id| *id > 0).ok_or("B 站账号信息不完整")?;
    let mut session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
    if session.generation != generation || session.pending_key.as_deref() != Some(key.as_str()) { return Err("二维码请求已取消".into()); }
    session.cookie = Some(cookie);
    session.name = Some(name.clone());
    session.mid = Some(mid);
    session.pending_key = None;
    persist(&app, &session);
    Ok(BiliStatus { status, name: Some(name) })
}

#[tauri::command]
pub async fn bili_session(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>) -> Result<BiliStatus, String> {
    restore(&app, &bili)?;
    let (cookie, cached_name) = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        (session.cookie.clone(), session.name.clone())
    };
    let Some(cookie) = cookie else { return Ok(BiliStatus { status: "logged_out", name: None }) };
    match request(&state.client, "https://api.bilibili.com/x/web-interface/nav").header(COOKIE, &cookie).send().await {
        Ok(response) => {
            let nav = json(response).await.unwrap_or(Value::Null);
            if nav["data"]["isLogin"].as_bool() != Some(true) {
                forget(&app, &bili);
                return Ok(BiliStatus { status: "logged_out", name: None });
            }
            let name = nav["data"]["uname"].as_str().filter(|name| !name.is_empty()).map(str::to_owned).or(cached_name);
            Ok(BiliStatus { status: "success", name })
        }
        // 请求失败（断网 / B 站抖动）不当作掉登录：保留会话，下次再验
        Err(_) => Ok(BiliStatus { status: "success", name: cached_name }),
    }
}

#[tauri::command]
pub async fn bili_profile(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>) -> Result<BiliProfile, String> {
    restore(&app, &bili)?;
    let (cookie, cached_name, cached_mid) = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        (session.cookie.clone(), session.name.clone(), session.mid)
    };
    let empty = || BiliProfile { status: "logged_out", mid: None, name: None, avatar: None, sign: None, level: None, following: None, follower: None };
    let Some(cookie) = cookie else { return Ok(empty()) };
    let nav = match request(&state.client, "https://api.bilibili.com/x/web-interface/nav").header(COOKIE, &cookie).send().await {
        Ok(response) => json(response).await.unwrap_or(Value::Null),
        Err(_) => Value::Null,
    };
    if nav["code"].as_i64() == Some(-101) || nav["data"]["isLogin"].as_bool() == Some(false) {
        forget(&app, &bili);
        return Ok(empty());
    }
    let data = &nav["data"];
    let mid = data["mid"].as_u64().filter(|id| *id > 0).or(cached_mid);
    let name = data["uname"].as_str().filter(|name| !name.is_empty()).map(str::to_owned).or(cached_name);
    let avatar = safe_bili_image(data["face"].as_str());
    let mut sign = data["sign"].as_str().filter(|value| !value.is_empty()).map(|value| value.chars().take(120).collect::<String>());
    if sign.is_none() {
        if let Some(mid) = mid {
            if let Ok(response) = request(&state.client, "https://api.bilibili.com/x/web-interface/card").header(COOKIE, &cookie).query(&[("mid", mid.to_string())]).send().await {
                if let Ok(card) = json(response).await {
                    if card["code"].as_i64() == Some(0) {
                        sign = card["data"]["card"]["sign"].as_str().filter(|value| !value.is_empty()).map(|value| value.chars().take(120).collect::<String>());
                    }
                }
            }
        }
    }
    let level = data["level_info"]["current_level"].as_u64();
    let (following, follower) = if let Some(mid) = mid {
        match request(&state.client, "https://api.bilibili.com/x/relation/stat").header(COOKIE, &cookie).query(&[("vmid", mid.to_string())]).send().await {
            Ok(response) => match json(response).await {
                Ok(stat) if stat["code"].as_i64() == Some(0) => (stat["data"]["following"].as_u64(), stat["data"]["follower"].as_u64()),
                _ => (None, None),
            },
            Err(_) => (None, None),
        }
    } else { (None, None) };
    Ok(BiliProfile { status: "success", mid, name, avatar, sign, level, following, follower })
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
pub fn bili_logout(app: AppHandle, bili: State<'_, BiliState>) -> Result<(), String> {
    forget(&app, &bili);
    Ok(())
}

#[tauri::command]
pub async fn bili_favorites(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>) -> Result<Value, String> {
    restore(&app, &bili)?;
    let (cookie, mid, generation) = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        (session.cookie.clone().ok_or("请先登录 B 站")?, session.mid.ok_or("B 站账号信息不完整")?, session.generation)
    };
    // list-all 不返回封面，created/list 才有；分页拉到够数为止（最多 3 页 / 120 个）
    let mut list = Vec::new();
    for page in 1..=3u32 {
        let data = json(request(&state.client, "https://api.bilibili.com/x/v3/fav/folder/created/list").header(COOKIE, &cookie).query(&[("up_mid", mid.to_string()), ("pn", page.to_string()), ("ps", "40".to_string())]).send().await.map_err(|_| "获取 B 站收藏夹失败")?).await?;
        if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
        if data["code"].as_i64() != Some(0) { return Err(format!("获取收藏夹失败：{}", data["code"].as_i64().unwrap_or(-1))); }
        let page_items = data["data"]["list"].as_array().cloned().unwrap_or_default();
        let reached_end = page_items.len() < 40;
        list.extend(page_items);
        if reached_end { break; }
    }
    Ok(Value::Array(list.iter().take(100).map(|item| serde_json::json!({ "id": item["id"], "title": item["title"], "count": item["media_count"], "cover": item["cover"] })).collect()))
}

#[tauri::command]
pub async fn bili_favorite_items(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>, folder: u64, page: u32) -> Result<Value, String> {
    restore(&app, &bili)?;
    if folder == 0 || !(1..=1000).contains(&page) { return Err("收藏夹参数无效".into()); }
    let (cookie, generation) = { let session = bili.0.lock().map_err(|_| "B 站会话不可用")?; (session.cookie.clone().ok_or("请先登录 B 站")?, session.generation) };
    let data = json(request(&state.client, "https://api.bilibili.com/x/v3/fav/resource/list").header(COOKIE, cookie).query(&[("media_id", folder.to_string()), ("pn", page.to_string()), ("ps", "40".to_string())]).send().await.map_err(|_| "获取收藏夹内容失败")?).await?;
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    if data["code"].as_i64() != Some(0) { return Err(format!("获取收藏夹内容失败：{}", data["code"].as_i64().unwrap_or(-1))); }
    let items = data["data"]["medias"].as_array().map(|items| items.iter().take(40).map(|item| serde_json::json!({ "bvid": item["bvid"], "title": item["title"], "uploader": item["upper"]["name"], "duration": item["duration"], "cover": item["cover"] })).collect::<Vec<_>>()).unwrap_or_default();
    Ok(serde_json::json!({ "items": items, "hasMore": data["data"]["has_more"].as_bool().unwrap_or(false), "count": data["data"]["info"]["media_count"].as_u64(), "title": data["data"]["info"]["title"].as_str(), "intro": data["data"]["info"]["intro"].as_str() }))
}

#[tauri::command]
pub async fn bili_wbi_keys(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>) -> Result<Value, String> {
    restore(&app, &bili)?;
    let (cookie, generation) = { let session = bili.0.lock().map_err(|_| "B 站会话不可用")?; (session.cookie.clone().ok_or("请先登录 B 站")?, session.generation) };
    let result = json(request(&state.client, "https://api.bilibili.com/x/web-interface/nav").header(COOKIE, cookie).send().await.map_err(|_| "获取 B 站搜索信息失败")?).await?;
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    let image = result["data"]["wbi_img"]["img_url"].as_str().ok_or("缺少搜索参数")?;
    let sub = result["data"]["wbi_img"]["sub_url"].as_str().ok_or("缺少搜索参数")?;
    Ok(serde_json::json!({ "image": image, "sub": sub }))
}

#[tauri::command]
pub async fn bili_search(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>, query: String) -> Result<Value, String> {
    restore(&app, &bili)?;
    if query.len() > 2048 || query.chars().any(|c| !(c.is_ascii_alphanumeric() || "-_.~%=&".contains(c))) { return Err("搜索参数无效".into()); }
    let (cookie, generation) = { let session = bili.0.lock().map_err(|_| "B 站会话不可用")?; (session.cookie.clone().ok_or("请先登录 B 站")?, session.generation) };
    let mut url = reqwest::Url::parse("https://api.bilibili.com/x/web-interface/wbi/search/type").map_err(|_| "搜索地址无效")?;
    url.set_query(Some(&query));
    let pairs: Vec<(String, String)> = url.query_pairs().map(|(key, value)| (key.into_owned(), value.into_owned())).collect();
    if pairs.len() != 5 || ["keyword", "page", "search_type", "wts", "w_rid"].iter().any(|name| pairs.iter().filter(|(key, _)| key.as_str() == *name).count() != 1) ||
        !pairs.iter().any(|(key, value)| key == "search_type" && value == "video") || !pairs.iter().any(|(key, value)| key == "page" && value == "1") {
        return Err("搜索参数无效".into());
    }
    let data = json(state.client.get(url).header(USER_AGENT, APP_USER_AGENT).header(REFERER, "https://www.bilibili.com/").header(COOKIE, cookie).send().await.map_err(|_| "B 站搜索请求失败")?).await?;
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    if data["code"].as_i64() != Some(0) { return Err(format!("B 站搜索失败：{}", data["code"].as_i64().unwrap_or(-1))); }
    let items = data["data"]["result"].as_array().ok_or("B 站搜索响应不完整")?;
    Ok(Value::Array(items.iter().take(20).map(|item| serde_json::json!({
        "bvid": item["bvid"], "title": item["title"], "uploader": item["author"], "duration": item["duration"], "cover": item["pic"]
    })).collect()))
}

/// BGM 标签：`tag_type == "bgm"` 的 `tag_name`，形如「发现《晴天》」
fn bgm_tag(tags: &Value) -> String {
    let Some(list) = tags.as_array() else { return String::new() };
    let Some(name) = list.iter().find(|tag| tag["tag_type"].as_str() == Some("bgm")).and_then(|tag| tag["tag_name"].as_str()) else { return String::new() };
    let trimmed = name.trim().strip_prefix("发现").unwrap_or(name.trim());
    trimmed.trim_start_matches('《').trim_end_matches('》').trim().chars().take(120).collect()
}

fn bvid_of(value: &str) -> Result<&str, String> {
    let bytes = value.as_bytes();
    if bytes.len() == 12 && value.starts_with("BV") && bytes[2..].iter().all(u8::is_ascii_alphanumeric) { Ok(value) } else { Err("视频标识无效".into()) }
}

/// 歌词匹配用的视频信息：BGM 标签 + 分 P 标题 + 简介 + cid（字幕接口要用）
#[tauri::command]
pub async fn bili_view_detail(
    app: AppHandle,
    state: State<'_, AppState>,
    bili: State<'_, BiliState>,
    bvid: String,
) -> Result<Value, String> {
    let bvid = bvid_of(&bvid)?;
    restore(&app, &bili)?;
    let (cookie, generation) = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        (session.cookie.clone(), session.generation)
    };
    let mut view_request = request(&state.client, "https://api.bilibili.com/x/web-interface/view/detail").query(&[("bvid", bvid)]);
    if let Some(cookie) = cookie.as_deref() { view_request = view_request.header(COOKIE, cookie); }
    let detail = json_bounded(view_request.send().await.map_err(|_| "获取视频信息失败")?, VIDEO_JSON_LIMIT).await?;
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    if detail["code"].as_i64() != Some(0) { return Err(format!("获取视频信息失败：{}", detail["code"].as_i64().unwrap_or(-1))); }
    let view = &detail["data"]["View"];
    let pages = view["pages"].as_array().cloned().unwrap_or_default();
    let part = pages.first().and_then(|page| page["part"].as_str()).unwrap_or_else(|| view["title"].as_str().unwrap_or_default()).to_string();
    Ok(serde_json::json!({
        "cid": view["cid"].as_u64().unwrap_or(0),
        "title": view["title"].as_str().unwrap_or_default(),
        "part": part,
        "desc": view["desc"].as_str().unwrap_or_default(),
        "duration": view["duration"].as_u64().unwrap_or(0),
        "pages": view["videos"].as_u64().unwrap_or(pages.len() as u64).max(1),
        "bgm": bgm_tag(&detail["data"]["Tags"]),
    }))
}

/// 字幕只放行 B 站自家 CDN，`//` 开头补协议
fn bili_subtitle_url(value: &str) -> Option<String> {
    let raw = value.trim();
    if raw.is_empty() { return None; }
    let normalized = match raw.strip_prefix("//") {
        Some(rest) => format!("https://{rest}"),
        None => raw.replacen("http://", "https://", 1),
    };
    let url = reqwest::Url::parse(&normalized).ok()?;
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() { return None; }
    let host = url.host_str()?;
    if !(host == "hdslb.com" || host.ends_with(".hdslb.com")) { return None; }
    Some(url.to_string())
}

/// 字幕正文：`{body:[{from,to,content}]}`，from/to 单位是秒，需要带视频 Referer 防盗链
#[tauri::command]
pub async fn bili_subtitles(
    app: AppHandle,
    state: State<'_, AppState>,
    bili: State<'_, BiliState>,
    query: String,
) -> Result<Value, String> {
    if query.is_empty() || query.len() > 2048 || !query.bytes().all(|byte| byte.is_ascii_alphanumeric() || b"-_.~%=&".contains(&byte)) { return Err("字幕参数无效".into()); }
    let mut names: Vec<&str> = query.split('&').map(|pair| pair.split('=').next().unwrap_or_default()).collect();
    names.sort_unstable();
    if names != ["bvid", "cid", "w_rid", "wts"] { return Err("字幕参数无效".into()); }
    let bvid = query.split('&').filter_map(|pair| pair.strip_prefix("bvid=")).next().unwrap_or_default();
    let bvid = bvid_of(bvid)?.to_string();
    restore(&app, &bili)?;
    let (cookie, generation) = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        (session.cookie.clone().ok_or("请先登录 B 站")?, session.generation)
    };
    let url = format!("https://api.bilibili.com/x/player/wbi/v2?{query}");
    let player = json(request(&state.client, &url).header(COOKIE, cookie).send().await.map_err(|_| "获取字幕列表失败")?).await?;
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    if player["code"].as_i64() != Some(0) { return Err(format!("获取字幕列表失败：{}", player["code"].as_i64().unwrap_or(-1))); }
    let tracks = player["data"]["subtitle"]["subtitles"].as_array().cloned().unwrap_or_default();
    let mut out = Vec::new();
    for track in tracks.iter().take(8) {
        let Some(raw) = track["subtitle_url"].as_str() else { continue };
        let Some(subtitle) = bili_subtitle_url(raw) else { continue };
        let referer = format!("https://www.bilibili.com/video/{bvid}");
        let Ok(response) = request(&state.client, &subtitle).header(REFERER, referer).send().await else { continue };
        let Ok(body) = json(response).await else { continue };
        let cues: Vec<Value> = body["body"]
            .as_array()
            .map(|list| list.iter()
                .filter(|cue| cue["content"].is_string() && cue["from"].is_number() && cue["to"].is_number())
                .take(2000)
                .cloned()
                .collect())
            .unwrap_or_default();
        if cues.is_empty() { continue; }
        let lan = track["lan"].as_str().unwrap_or_default();
        let ai = track["type"].as_i64() == Some(1) || track["ai_type"].as_i64() == Some(1) || lan.starts_with("ai-");
        out.push(serde_json::json!({
            "lan": lan,
            "lanDoc": track["lan_doc"].as_str().unwrap_or(lan),
            "ai": ai,
            "lines": cues,
        }));
    }
    Ok(Value::Array(out))
}

/// 校验 B 站音频直链：只放行 https + 官方 CDN 域名（CDN 会 302 到 akamai / mcdn，由播放器跟随）
pub(crate) fn bili_audio_url(value: &str) -> Option<reqwest::Url> {
    let url = reqwest::Url::parse(value).ok()?;
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() { return None; }
    let host = url.host_str()?;
    let official = host == "bilivideo.com" || host.ends_with(".bilivideo.com") || host == "bilivideo.cn" || host.ends_with(".bilivideo.cn");
    if !official { return None; }
    match url.port() {
        None => Some(url),
        Some(4483) if host.ends_with(".mcdn.bilivideo.cn") => Some(url),
        Some(_) => None,
    }
}

/// 取一条可播放的音频地址：先 /view 拿 cid，再 /playurl 挑 AAC（WebView 只能解 mp4a）。
/// 返回本机代理地址——CDN 要求带 Referer，WebView 的 <audio> 给不了，由 bili_audio 转发。
#[tauri::command]
pub async fn bili_resolve(
    app: AppHandle,
    state: State<'_, AppState>,
    bili: State<'_, BiliState>,
    proxy: State<'_, crate::bili_audio::AudioProxy>,
    bvid: String,
) -> Result<Value, String> {
    let trace = crate::playback_capture::Trace::begin();
    let safe_bvid = crate::playback_capture::valid_bvid(&bvid);
    trace.event("bili.resolve.start", || serde_json::json!({"bvid":safe_bvid}));
    let result: Result<Value,String> = async {
    if safe_bvid.is_none() { return Err("视频标识无效".into()); }
    restore(&app, &bili)?;
    let (cookie, generation) = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        (session.cookie.clone(), session.generation)
    };
    let mut view_request = request(&state.client, "https://api.bilibili.com/x/web-interface/view").query(&[("bvid", bvid.as_str())]);
    if let Some(cookie) = cookie.as_deref() { view_request = view_request.header(COOKIE, cookie); }
    let response = view_request.send().await.map_err(|e| {
        trace.event("bili.view.transport", || serde_json::json!({"bvid":safe_bvid,"timeout":e.is_timeout(),"connect":e.is_connect()}));
        "获取视频信息失败"
    })?;
    trace.event("bili.view.http", || serde_json::json!({"bvid":safe_bvid,"status":response.status().as_u16(),"contentLength":response.content_length(),"limitBytes":VIDEO_JSON_LIMIT}));
    let view = json_bounded(response, VIDEO_JSON_LIMIT).await?;
    trace.event("bili.view.result", || serde_json::json!({"bvid":safe_bvid,"code":view["code"].as_i64(),"cid":view["data"]["cid"].as_u64()}));
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    if view["code"].as_i64() != Some(0) { return Err(format!("获取视频信息失败：{}", view["code"].as_i64().unwrap_or(-1))); }
    let cid = view["data"]["cid"].as_u64().filter(|cid| *cid > 0).ok_or("视频信息不完整")?;
    let cid_text = cid.to_string();
    let mut play_request = request(&state.client, "https://api.bilibili.com/x/player/playurl")
        .query(&[("bvid", bvid.as_str()), ("cid", cid_text.as_str()), ("fnval", "16"), ("fourk", "1")]);
    if let Some(cookie) = cookie.as_deref() { play_request = play_request.header(COOKIE, cookie); }
    let response = play_request.send().await.map_err(|e| {
        trace.event("bili.playurl.transport", || serde_json::json!({"bvid":safe_bvid,"cid":cid,"timeout":e.is_timeout(),"connect":e.is_connect()}));
        "获取播放地址失败"
    })?;
    trace.event("bili.playurl.http", || serde_json::json!({"bvid":safe_bvid,"cid":cid,"status":response.status().as_u16()}));
    let data = json(response).await?;
    trace.event("bili.playurl.result", || serde_json::json!({
        "bvid":safe_bvid,"cid":cid,"code":data["code"].as_i64(),
        "dashAudio":data["data"]["dash"]["audio"].as_array().map(|a|a.len()),
        "progressive":data["data"]["durl"].as_array().map(|a|a.len()),
        "dashVideo":data["data"]["dash"]["video"].as_array().map(|a|a.len())
    }));
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    if data["code"].as_i64() != Some(0) { return Err(format!("获取播放地址失败：{}", data["code"].as_i64().unwrap_or(-1))); }
    let audio: Vec<Value> = data["data"]["dash"]["audio"].as_array().cloned().unwrap_or_default();
    // WebView 只能解 AAC，优先码率最高的 mp4a；实在没有才退回其它音轨
    let aac: Vec<Value> = audio
        .iter()
        .filter(|item| {
            let codecs = item.get("codecs").and_then(Value::as_str).unwrap_or_default().to_ascii_lowercase();
            matches!(item.get("id").and_then(Value::as_i64), Some(30216 | 30232 | 30280)) || codecs.contains("mp4a")
        })
        .cloned()
        .collect();
    let mut ordered = if aac.is_empty() { audio } else { aac };
    ordered.sort_by_key(|item| std::cmp::Reverse(item.get("bandwidth").and_then(Value::as_i64).unwrap_or(0)));
    let mut local_urls = Vec::new();
    let group = crate::bili_audio::RenditionGroup::default();
    let nanos = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|value| value.as_nanos()).unwrap_or_default();
    // Each registered URL is one rendition. The frontend reloads the decoder
    // between renditions; a proxy range request never mixes encodings.
    for item in &ordered {
        let base = item.get("baseUrl").and_then(Value::as_str).or_else(|| item.get("base_url").and_then(Value::as_str));
        let backups = item.get("backupUrl").and_then(Value::as_array).or_else(|| item.get("backup_url").and_then(Value::as_array));
        let candidates = base.into_iter().chain(backups.into_iter().flat_map(|list| list.iter().filter_map(Value::as_str)));
        let mut urls = Vec::new();
        for url in candidates.filter_map(bili_audio_url) {
            if !urls.contains(&url) { urls.push(url); }
            if urls.len() == crate::bili_audio::MAX_MIRRORS { break; }
        }
        trace.event("bili.rendition", || serde_json::json!({
            "bvid":safe_bvid,"cid":cid,"id":item["id"].as_i64(),"bandwidth":item["bandwidth"].as_i64(),
            "hasBase":base.is_some(),"backups":backups.map(|a|a.len()).unwrap_or(0),"acceptedMirrors":urls.len()
        }));
        if !urls.is_empty() {
            let rendition = item.get("id").and_then(Value::as_i64).unwrap_or_default();
            let token = format!("{bvid}-{cid}-{nanos:x}-{}", local_urls.len());
            log::info!("[bili-audio] resolve bvid={bvid} cid={cid} rendition={rendition} mirrors={}", urls.len());
            local_urls.push(proxy.register(token, urls, rendition, group.clone()));
            if local_urls.len() >= 3 { break; }
        }
    }
    if let Some(first) = local_urls.first() {
        trace.event("bili.resolve.candidates", || serde_json::json!({"bvid":safe_bvid,"cid":cid,"renditions":local_urls.len()}));
        Ok(serde_json::json!({"url":first,"urls":local_urls}))
    } else {
        Err("当前视频没有可用音频".into())
    }
    }.await;
    // Every failure above is a local constant or a formatted numeric HTTP/API code.
    trace.event("bili.resolve.end", || serde_json::json!({"bvid":safe_bvid,"ok":result.is_ok(),"reason":result.as_ref().err()}));
    result
}


/// B 站写接口的 csrf 就是登录 cookie 里的 bili_jct
fn csrf_of(cookie: &str) -> Option<String> {
    cookie
        .split(';')
        .filter_map(|part| part.trim().strip_prefix("bili_jct="))
        .find(|value| !value.is_empty() && value.len() <= 64 && value.chars().all(|c| c.is_ascii_alphanumeric()))
        .map(str::to_owned)
}

/// 写接口只认表单 POST + Cookie，Referer 与 UA 必须和读接口一致
fn post(client: &reqwest::Client, url: &str, cookie: &str) -> reqwest::RequestBuilder {
    client.post(url).header(USER_AGENT, APP_USER_AGENT).header(REFERER, "https://www.bilibili.com/").header(COOKIE, cookie)
}

fn active_session(app: &AppHandle, bili: &State<'_, BiliState>) -> Result<(String, String, u64), String> {
    restore(app, bili)?;
    let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
    let cookie = session.cookie.clone().ok_or("请先登录 B 站")?;
    let csrf = csrf_of(&cookie).ok_or("登录信息缺少操作凭证，请重新登录 B 站")?;
    Ok((cookie, csrf, session.generation))
}

fn same_session(bili: &State<'_, BiliState>, generation: u64) -> Result<(), String> {
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    Ok(())
}

#[tauri::command]
pub async fn bili_fav_create(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>, title: String, privacy: Option<bool>) -> Result<Value, String> {
    let title = title.trim().to_owned();
    if title.is_empty() || title.chars().count() > 20 || title.chars().any(char::is_control) { return Err("收藏夹名称需为 1~20 个字".into()); }
    let (cookie, csrf, generation) = active_session(&app, &bili)?;
    let privacy = if privacy.unwrap_or(false) { "1" } else { "0" };
    let form = [("title", title.as_str()), ("intro", ""), ("cover", ""), ("privacy", privacy), ("csrf", csrf.as_str())];
    let data = json(post(&state.client, "https://api.bilibili.com/x/v3/fav/folder/add", &cookie).form(&form).send().await.map_err(|_| "新建收藏夹失败")?).await?;
    same_session(&bili, generation)?;
    if data["code"].as_i64() != Some(0) { return Err(format!("新建收藏夹失败：{}", data["code"].as_i64().unwrap_or(-1))); }
    Ok(serde_json::json!({ "id": data["data"]["id"], "title": title }))
}

#[tauri::command]
pub async fn bili_fav_delete(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>, folder: u64) -> Result<(), String> {
    if folder == 0 { return Err("收藏夹参数无效".into()); }
    let (cookie, csrf, generation) = active_session(&app, &bili)?;
    let media_ids = folder.to_string();
    let form = [("media_ids", media_ids.as_str()), ("csrf", csrf.as_str())];
    let data = json(post(&state.client, "https://api.bilibili.com/x/v3/fav/folder/del", &cookie).form(&form).send().await.map_err(|_| "删除收藏夹失败")?).await?;
    same_session(&bili, generation)?;
    if data["code"].as_i64() != Some(0) { return Err(format!("删除收藏夹失败：{}", data["code"].as_i64().unwrap_or(-1))); }
    Ok(())
}

// Editing reads the owner's current metadata rather than overwriting unknown fields.
async fn editable_folder_info(app: &AppHandle, state: &AppState, bili: &State<'_, BiliState>, folder: u64) -> Result<(Value, String, u64), String> {
    if folder == 0 { return Err("收藏夹参数无效".into()); }
    restore(app, bili)?;
    let (cookie, mid, generation) = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        (session.cookie.clone().ok_or("请先登录 B 站")?, session.mid.ok_or("B 站账号信息不完整")?, session.generation)
    };
    let result = json(request(&state.client, "https://api.bilibili.com/x/v3/fav/folder/info").header(COOKIE, &cookie).query(&[("media_id", folder)]).send().await.map_err(|_| "读取收藏夹资料失败")?).await?;
    same_session(bili, generation)?;
    if result["code"].as_i64() != Some(0) { return Err(format!("读取收藏夹资料失败：{}", result["code"].as_i64().unwrap_or(-1))); }
    let info = &result["data"];
    if info["mid"].as_u64() != Some(mid) || info["id"].as_u64() != Some(folder) { return Err("只能编辑自己的收藏夹".into()); }
    if info["title"].as_str().is_none() || info["intro"].as_str().is_none() || info["attr"].as_u64().is_none() || info["cover"].as_str().is_none() { return Err("收藏夹资料不完整，请重试".into()); }
    Ok((info.clone(), cookie, generation))
}

#[tauri::command]
pub async fn bili_fav_info(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>, folder: u64) -> Result<Value, String> {
    let (info, _, _) = editable_folder_info(&app, &state, &bili, folder).await?;
    Ok(serde_json::json!({"id":folder,"title":info["title"],"intro":info["intro"],"privacy":info["attr"].as_u64().unwrap_or(0)&1==1,"cover":info["cover"]}))
}

#[tauri::command]
pub async fn bili_fav_edit(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>, folder: u64, title: String, intro: String, privacy: bool) -> Result<(), String> {
    let title = title.trim().to_owned();
    if title.is_empty() || title.chars().count() > 20 || title.chars().any(char::is_control) { return Err("收藏夹名称需为 1~20 个字".into()); }
    if intro.chars().count() > 200 { return Err("简介最多 200 个字".into()); }
    let (info, cookie, generation) = editable_folder_info(&app, &state, &bili, folder).await?;
    let csrf = csrf_of(&cookie).ok_or("登录信息缺少操作凭证，请重新登录 B 站")?;
    let media_id = folder.to_string();
    let cover = info["cover"].as_str().unwrap_or("");
    let privacy = if privacy { "1" } else { "0" };
    let form = [("media_id", media_id.as_str()), ("title", title.as_str()), ("intro", intro.as_str()), ("privacy", privacy), ("cover", cover), ("csrf", csrf.as_str())];
    let data = json(post(&state.client, "https://api.bilibili.com/x/v3/fav/folder/edit", &cookie).form(&form).send().await.map_err(|_| "编辑收藏夹失败")?).await?;
    same_session(&bili, generation)?;
    if data["code"].as_i64() != Some(0) { return Err(format!("编辑收藏夹失败：{}", data["code"].as_i64().unwrap_or(-1))); }
    Ok(())
}

/// 读取当前视频在自己创建的收藏夹中的实际归属。
#[tauri::command]
pub async fn bili_fav_membership(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>, bvid: String) -> Result<Value, String> {
    let bytes = bvid.as_bytes();
    if bytes.len() != 12 || !bvid.starts_with("BV") || !bytes[2..].iter().all(u8::is_ascii_alphanumeric) { return Err("视频标识无效".into()); }
    restore(&app, &bili)?;
    let (cookie, mid, generation) = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        (session.cookie.clone().ok_or("请先登录 B 站")?, session.mid.ok_or("B 站账号信息不完整")?, session.generation)
    };
    let view = json_bounded(request(&state.client, "https://api.bilibili.com/x/web-interface/view").header(COOKIE, &cookie).query(&[("bvid", bvid.as_str())]).send().await.map_err(|_| "获取视频信息失败")?, VIDEO_JSON_LIMIT).await?;
    same_session(&bili, generation)?;
    if view["code"].as_i64() != Some(0) { return Err("获取视频信息失败".into()); }
    let aid = view["data"]["aid"].as_u64().filter(|aid| *aid > 0).ok_or("视频信息不完整")?;
    let data = json(request(&state.client, "https://api.bilibili.com/x/v3/fav/folder/created/list-all").header(COOKIE, cookie).query(&[("up_mid", mid), ("rid", aid), ("type", 2)]).send().await.map_err(|_| "读取视频收藏状态失败")?).await?;
    same_session(&bili, generation)?;
    if data["code"].as_i64() != Some(0) { return Err(format!("读取视频收藏状态失败：{}", data["code"].as_i64().unwrap_or(-1))); }
    let list = &data["data"]["list"];
    if list.is_null() && data["data"]["count"].as_u64() == Some(0) { return Ok(serde_json::json!([])); }
    let list = list.as_array().ok_or("收藏夹状态数据不完整")?;
    if list.iter().any(|item| !matches!(item["fav_state"].as_u64(), Some(0 | 1))) { return Err("收藏状态不完整，请重试".into()); }
    Ok(Value::Array(list.iter().map(|item| serde_json::json!({"id":item["id"],"title":item["title"],"count":item["media_count"],"selected":item["fav_state"].as_u64()==Some(1)})).collect()))
}

/// 收藏 / 取消收藏 / 移动都是同一个接口：给 add 就是加入，给 del 就是移出，两个都给就是移动
#[tauri::command]
pub async fn bili_fav_deal(app: AppHandle, state: State<'_, AppState>, bili: State<'_, BiliState>, bvid: String, add: Vec<u64>, del: Vec<u64>) -> Result<(), String> {
    let bytes = bvid.as_bytes();
    if bytes.len() != 12 || !bvid.starts_with("BV") || !bytes[2..].iter().all(u8::is_ascii_alphanumeric) { return Err("视频标识无效".into()); }
    if add.len() > 20 || del.len() > 20 { return Err("单次最多变更 20 个加入和 20 个移出收藏夹".into()); }
    let add: Vec<u64> = add.into_iter().filter(|id| *id > 0).collect();
    let del: Vec<u64> = del.into_iter().filter(|id| *id > 0).collect();
    if add.is_empty() && del.is_empty() { return Err("没有要变更的收藏夹".into()); }
    let add_ids = add.iter().map(u64::to_string).collect::<Vec<_>>().join(",");
    let del_ids = del.iter().map(u64::to_string).collect::<Vec<_>>().join(",");
    let (cookie, csrf, generation) = active_session(&app, &bili)?;
    let view = json_bounded(request(&state.client, "https://api.bilibili.com/x/web-interface/view").header(COOKIE, &cookie).query(&[("bvid", bvid.as_str())]).send().await.map_err(|_| "获取视频信息失败")?, VIDEO_JSON_LIMIT).await?;
    same_session(&bili, generation)?;
    if view["code"].as_i64() != Some(0) { return Err(format!("获取视频信息失败：{}", view["code"].as_i64().unwrap_or(-1))); }
    let aid = view["data"]["aid"].as_u64().filter(|aid| *aid > 0).ok_or("视频信息不完整")?.to_string();
    let form = [("rid", aid.as_str()), ("type", "2"), ("add_media_ids", add_ids.as_str()), ("del_media_ids", del_ids.as_str()), ("csrf", csrf.as_str())];
    let data = json(post(&state.client, "https://api.bilibili.com/x/v3/fav/resource/deal", &cookie).form(&form).send().await.map_err(|_| "收藏操作失败")?).await?;
    same_session(&bili, generation)?;
    if data["code"].as_i64() != Some(0) { return Err(format!("收藏操作失败：{}", data["code"].as_i64().unwrap_or(-1))); }
    Ok(())
}

#[cfg(test)]
mod response_limit_tests {
    use super::*;
    use std::io::{Read, Write};
    use std::time::Duration;

    // Local HTTP only: exercise the actual bounded reader with and without a declared length.
    fn serve_json(body: Vec<u8>, chunked: bool) -> (String, std::thread::JoinHandle<()>) {
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let thread = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            stream.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
            stream.set_write_timeout(Some(Duration::from_secs(5))).unwrap();
            let mut head = Vec::new();
            let mut byte = [0u8; 1];
            while !head.ends_with(b"\r\n\r\n") {
                assert!(head.len() < 16384);
                assert_eq!(stream.read(&mut byte).unwrap(), 1);
                head.push(byte[0]);
            }
            if chunked {
                let _ = write!(stream, "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n{:x}\r\n", body.len());
                let _ = stream.write_all(&body);
                let _ = stream.write_all(b"\r\n0\r\n\r\n");
            } else {
                let _ = write!(stream, "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", body.len());
                let _ = stream.write_all(&body);
            }
        });
        (format!("http://{addr}/view"), thread)
    }

    #[test]
    fn video_metadata_over_one_mib_is_accepted_without_removing_caps() {
        tauri::async_runtime::block_on(async {
            let client = reqwest::Client::builder().no_proxy().timeout(Duration::from_secs(5)).build().unwrap();
            let mut body = br#"{"code":0,"data":{"cid":123,"description":""#.to_vec();
            body.extend(std::iter::repeat_n(b'x', JSON_LIMIT + 1));
            body.extend_from_slice(br#""}}"#);
            for chunked in [false, true] {
                let (url, thread) = serve_json(body.clone(), chunked);
                let result = json(client.get(url).send().await.unwrap()).await;
                thread.join().unwrap();
                assert_eq!(result.unwrap_err(), "B 站响应过大");
                let (url, thread) = serve_json(body.clone(), chunked);
                let value = json_bounded(client.get(url).send().await.unwrap(), VIDEO_JSON_LIMIT).await.unwrap();
                thread.join().unwrap();
                assert_eq!(value["data"]["cid"].as_u64(), Some(123));
            }
        });
    }
}
