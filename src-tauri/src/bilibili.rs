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
    mid: Option<u64>,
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
    let mid = nav["data"]["mid"].as_u64().filter(|id| *id > 0).ok_or("B 站账号信息不完整")?;
    let mut session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
    if session.generation != generation || session.pending_key.as_deref() != Some(key.as_str()) { return Err("二维码请求已取消".into()); }
    session.cookie = Some(cookie);
    session.name = Some(name.clone());
    session.mid = Some(mid);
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
    session.mid = None;
    Ok(())
}

#[tauri::command]
pub async fn bili_favorites(state: State<'_, AppState>, bili: State<'_, BiliState>) -> Result<Value, String> {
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
pub async fn bili_favorite_items(state: State<'_, AppState>, bili: State<'_, BiliState>, folder: u64, page: u32) -> Result<Value, String> {
    if folder == 0 || !(1..=1000).contains(&page) { return Err("收藏夹参数无效".into()); }
    let (cookie, generation) = { let session = bili.0.lock().map_err(|_| "B 站会话不可用")?; (session.cookie.clone().ok_or("请先登录 B 站")?, session.generation) };
    let data = json(request(&state.client, "https://api.bilibili.com/x/v3/fav/resource/list").header(COOKIE, cookie).query(&[("media_id", folder.to_string()), ("pn", page.to_string()), ("ps", "40".to_string())]).send().await.map_err(|_| "获取收藏夹内容失败")?).await?;
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    if data["code"].as_i64() != Some(0) { return Err(format!("获取收藏夹内容失败：{}", data["code"].as_i64().unwrap_or(-1))); }
    let items = data["data"]["medias"].as_array().map(|items| items.iter().take(40).map(|item| serde_json::json!({ "bvid": item["bvid"], "title": item["title"], "uploader": item["upper"]["name"], "duration": item["duration"], "cover": item["cover"] })).collect::<Vec<_>>()).unwrap_or_default();
    Ok(serde_json::json!({ "items": items, "hasMore": data["data"]["has_more"].as_bool().unwrap_or(false) }))
}

#[tauri::command]
pub async fn bili_wbi_keys(state: State<'_, AppState>, bili: State<'_, BiliState>) -> Result<Value, String> {
    let (cookie, generation) = { let session = bili.0.lock().map_err(|_| "B 站会话不可用")?; (session.cookie.clone().ok_or("请先登录 B 站")?, session.generation) };
    let result = json(request(&state.client, "https://api.bilibili.com/x/web-interface/nav").header(COOKIE, cookie).send().await.map_err(|_| "获取 B 站搜索信息失败")?).await?;
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    let image = result["data"]["wbi_img"]["img_url"].as_str().ok_or("缺少搜索参数")?;
    let sub = result["data"]["wbi_img"]["sub_url"].as_str().ok_or("缺少搜索参数")?;
    Ok(serde_json::json!({ "image": image, "sub": sub }))
}

#[tauri::command]
pub async fn bili_search(state: State<'_, AppState>, bili: State<'_, BiliState>, query: String) -> Result<Value, String> {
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

/// 校验 B 站音频直链：只放行 https + 官方 CDN 域名（CDN 会 302 到 akamai / mcdn，由播放器跟随）
fn bili_audio_url(value: &str) -> Option<reqwest::Url> {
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
    state: State<'_, AppState>,
    bili: State<'_, BiliState>,
    proxy: State<'_, crate::bili_audio::AudioProxy>,
    bvid: String,
) -> Result<Value, String> {
    let bytes = bvid.as_bytes();
    if bytes.len() != 12 || !bvid.starts_with("BV") || !bytes[2..].iter().all(u8::is_ascii_alphanumeric) { return Err("视频标识无效".into()); }
    let (cookie, generation) = {
        let session = bili.0.lock().map_err(|_| "B 站会话不可用")?;
        (session.cookie.clone(), session.generation)
    };
    let mut view_request = request(&state.client, "https://api.bilibili.com/x/web-interface/view").query(&[("bvid", bvid.as_str())]);
    if let Some(cookie) = cookie.as_deref() { view_request = view_request.header(COOKIE, cookie); }
    let view = json(view_request.send().await.map_err(|_| "获取视频信息失败")?).await?;
    if bili.0.lock().map_err(|_| "B 站会话不可用")?.generation != generation { return Err("B 站账号已更改".into()); }
    if view["code"].as_i64() != Some(0) { return Err(format!("获取视频信息失败：{}", view["code"].as_i64().unwrap_or(-1))); }
    let cid = view["data"]["cid"].as_u64().filter(|cid| *cid > 0).ok_or("视频信息不完整")?;
    let cid_text = cid.to_string();
    let mut play_request = request(&state.client, "https://api.bilibili.com/x/player/playurl")
        .query(&[("bvid", bvid.as_str()), ("cid", cid_text.as_str()), ("fnval", "16"), ("fourk", "1")]);
    if let Some(cookie) = cookie.as_deref() { play_request = play_request.header(COOKIE, cookie); }
    let data = json(play_request.send().await.map_err(|_| "获取播放地址失败")?).await?;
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
    for item in &ordered {
        let base = item.get("baseUrl").and_then(Value::as_str).or_else(|| item.get("base_url").and_then(Value::as_str));
        let backups = item.get("backupUrl").and_then(Value::as_array).or_else(|| item.get("backup_url").and_then(Value::as_array));
        let candidates = base.into_iter().chain(backups.into_iter().flat_map(|list| list.iter().filter_map(Value::as_str)));
        for candidate in candidates {
            if let Some(url) = bili_audio_url(candidate) {
                let nanos = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|value| value.as_nanos()).unwrap_or_default();
                let token = format!("{bvid}-{cid}-{nanos:x}");
                let local = proxy.register(token, url.to_string());
                return Ok(serde_json::json!({ "url": local }));
            }
        }
    }
    Err("当前视频没有可用音频".into())
}

