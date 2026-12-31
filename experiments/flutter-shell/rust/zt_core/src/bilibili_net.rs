//! B 站模块的网络命令层：对照原 `src-tauri/src/bilibili.rs` 的 `bili_*` Tauri 命令。
//!
//! 纯逻辑（入参校验、地址 / 表单构造、响应映射、外链闸门）都在 [`crate::bilibili`]；
//! 这里只负责第三段——发请求与登录态生命周期，并接入 `zt_core_bili_invoke` 的同一张
//! 方法表（方法名与原 Tauri 命令同名，`bili_*` 前缀与纯逻辑方法不冲突）。
//!
//! # 会话
//!
//! 进程级 `Mutex<Session>` 持有 `generation` / 待扫码 `qrcode_key` / `cookie` / `name` /
//! `mid`，语义照搬原 `BiliState`：扫码流程靠 `generation` 与 `pending_key` 双校验防串号；
//! 每次登录 / 退出都推进 `generation`，在途请求回来后发现对不上就报「B 站账号已更改」。
//!
//! 扫码成功后会尽量把 `{ cookie, name, mid }` 写进键值偏好（key `bilibili.session`，复用
//! [`crate::db`] 的设备级 prefs），下次进程启动提交 `bili_session` 时恢复；库没打开或写失败
//! 时静默跳过，内存会话照常可用（与「读不到就当没登录，不报错」同口径）。注意 B 站 cookie
//! 是长期凭证，目前存在 SQLite 的 `prefs_json` 里，没有额外的文件权限位保护——与原实现
//! `0600` 的 `bilibili-session.json` 相比，落盘保护取决于宿主数据库文件的权限。
//!
//! # 与原始实现的差异
//!
//! - `bili_resolve` 把每条音轨注册进本机音频代理（[`crate::bili_audio`]）后返回
//!   `{ "bvid", "cid", "renditions": [{ "id", "bandwidth", "urls" }] }`，其中 `urls` 只有一条
//!   `http://127.0.0.1:<port>/audio/<token>`（CDN 镜像组留在代理内部，播放器不需要也不应该
//!   自己带 Referer 访问 CDN）；同一分辨率的几条音轨共用一个 `RenditionGroup`。与原实现的
//!   平铺 `{ "url", "urls" }` 相比外层保留了 zt_core 既有的 `bvid` / `cid` / `renditions` 结构。
//! - `bili_subtitles` 多了一个可选参数 `fetchBody`（默认 `true`，与原实现一样顺带抓正文；
//!   传 `false` 只返回轨道列表与已过滤的 `url`）。抓正文时只带视频页 `Referer` 一条头
//!   （原实现在默认 `Referer: https://www.bilibili.com/` 之上又追加了一条，reqwest 的
//!   `header()` 是 append 语义，会真的发两条）。
//! - 原实现里的 `playback_capture::Trace` / `log` 观测点未迁；错误话术与业务码判定逐字保留。
//!
//! # 协议
//!
//! 方法表与参数见 [`crate::bilibili`] 模块注释的「网络命令」分节。入参校验失败归
//! `bad_request`；网络错误、未登录、上游业务码非 0 等归 `bili_data`。同步阻塞在
//! [`crate::api::runtime`] 上（与 `api` / `webdav` 共用同一 runtime 与 client）。

use std::future::Future;
use std::sync::{Mutex, MutexGuard};

use reqwest::header::{COOKIE, REFERER, SET_COOKIE, USER_AGENT};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::api::{client, runtime, APP_USER_AGENT};
use crate::bilibili::{
    api_url_with_base, check_fav_owner, check_folder_title, check_search_query,
    check_subtitle_query, csrf_of, ensure_code_zero, extract_aid, extract_cid, fav_create_form,
    fav_deal_form, fav_delete_form, fav_edit_form, favorite_items_params, map_fav_info,
    map_fav_membership, map_favorite_folders, map_favorite_items, map_search, map_subtitle_cues,
    map_subtitles, map_view_detail, nav_logged_out, nav_profile, normalize_bvid, opt_bool, param,
    parse_nav_identity, parse_qr_generate, parse_qr_poll, parse_wbi_keys, pick_audio_renditions,
    playurl_params, req_ids, req_str, req_u64, valid_qr_key, video_referer, www_form_urlencode,
    InvokeError, Param, BILI_REFERER,
};

/// 生产接口基址（loopback 测试用 [`Net`] 换成 127.0.0.1 临时端口）。
const BILI_API_BASE: &str = "https://api.bilibili.com";
const PASSPORT_BASE: &str = "https://passport.bilibili.com";

const QR_GENERATE_PATH: &str = "/x/passport-login/web/qrcode/generate";
const QR_POLL_PATH: &str = "/x/passport-login/web/qrcode/poll";
const NAV_PATH: &str = "/x/web-interface/nav";
const CARD_PATH: &str = "/x/web-interface/card";
const RELATION_STAT_PATH: &str = "/x/relation/stat";
const SEARCH_PATH: &str = "/x/web-interface/wbi/search/type";
const SUBTITLE_LIST_PATH: &str = "/x/player/wbi/v2";
const VIEW_PATH: &str = "/x/web-interface/view";
const VIEW_DETAIL_PATH: &str = "/x/web-interface/view/detail";
const PLAYURL_PATH: &str = "/x/player/playurl";
const FAV_FOLDERS_PATH: &str = "/x/v3/fav/folder/created/list";
const FAV_ITEMS_PATH: &str = "/x/v3/fav/resource/list";
const FAV_CREATE_PATH: &str = "/x/v3/fav/folder/add";
const FAV_DELETE_PATH: &str = "/x/v3/fav/folder/del";
const FAV_INFO_PATH: &str = "/x/v3/fav/folder/info";
const FAV_EDIT_PATH: &str = "/x/v3/fav/folder/edit";
const FAV_LIST_ALL_PATH: &str = "/x/v3/fav/folder/created/list-all";
const FAV_DEAL_PATH: &str = "/x/v3/fav/resource/deal";

/// 设备级偏好里存会话 JSON 的键；值形如 `{"cookie":"…","name":"…","mid":123}`。
const SESSION_PREF_KEY: &str = "bilibili.session";

const JSON_LIMIT: usize = 1024 * 1024;
/// 视频元数据可能带很多分 P、简介与附带字段，读接口单独放宽到 16 MiB（与原实现一致）。
const VIDEO_JSON_LIMIT: usize = 16 * 1024 * 1024;

const RUNTIME_UNAVAILABLE: &str = "B 站服务暂不可用";

/// 一次登录尝试的完整状态（原 `BiliState` 的 `Session`）。
#[derive(Default)]
struct Session {
    generation: u64,
    pending_key: Option<String>,
    cookie: Option<String>,
    name: Option<String>,
    mid: Option<u64>,
}

static SESSION: Mutex<Session> = Mutex::new(Session {
    generation: 0,
    pending_key: None,
    cookie: None,
    name: None,
    mid: None,
});

#[derive(Serialize, Deserialize)]
struct StoredSession {
    cookie: String,
    name: Option<String>,
    mid: Option<u64>,
}

fn lock_session() -> Result<MutexGuard<'static, Session>, InvokeError> {
    SESSION
        .lock()
        .map_err(|_| InvokeError::data("B 站会话不可用"))
}

/// 登录成功后把会话写到偏好里；库没打开或序列化失败就跳过，不影响内存会话。
fn persist(cookie: &str, name: Option<&str>, mid: Option<u64>) {
    let Ok(bytes) = serde_json::to_string(&StoredSession {
        cookie: cookie.to_owned(),
        name: name.map(str::to_owned),
        mid,
    }) else {
        return;
    };
    crate::db::with_conn(|conn| {
        let _ = crate::db::prefs_set(conn, SESSION_PREF_KEY, &bytes);
    });
}

fn clear_persisted() {
    crate::db::with_conn(|conn| {
        let _ = crate::db::prefs_remove(conn, SESSION_PREF_KEY);
    });
}

/// 清空会话并推进 generation（原 `forget`）。
fn forget() -> Result<(), InvokeError> {
    {
        let mut session = lock_session()?;
        session.generation = session.generation.wrapping_add(1);
        session.pending_key = None;
        session.cookie = None;
        session.name = None;
        session.mid = None;
    }
    clear_persisted();
    Ok(())
}

/// 内存里没有会话时从偏好补一次；读不到就当没登录，不报错（原 `restore`）。
fn restore() -> Result<(), InvokeError> {
    let mut session = lock_session()?;
    if session.cookie.is_some() {
        return Ok(());
    }
    let stored =
        crate::db::with_conn(|conn| crate::db::prefs_get(conn, SESSION_PREF_KEY).ok().flatten())
            .flatten();
    let Some(stored) = stored else {
        return Ok(());
    };
    let Ok(stored) = serde_json::from_str::<StoredSession>(&stored) else {
        return Ok(());
    };
    if stored.cookie.trim().is_empty() {
        return Ok(());
    }
    session.cookie = Some(stored.cookie);
    session.name = stored.name;
    session.mid = stored.mid;
    Ok(())
}

fn require_cookie() -> Result<(String, u64), InvokeError> {
    restore()?;
    let session = lock_session()?;
    let cookie = session
        .cookie
        .clone()
        .ok_or_else(|| InvokeError::data("请先登录 B 站"))?;
    Ok((cookie, session.generation))
}

fn require_account() -> Result<(String, u64, u64), InvokeError> {
    restore()?;
    let session = lock_session()?;
    let cookie = session
        .cookie
        .clone()
        .ok_or_else(|| InvokeError::data("请先登录 B 站"))?;
    let mid = session
        .mid
        .ok_or_else(|| InvokeError::data("B 站账号信息不完整"))?;
    Ok((cookie, mid, session.generation))
}

/// 写接口的会话：要求已登录且 cookie 里有 `bili_jct`（原 `active_session`）。
fn active_session() -> Result<(String, String, u64), InvokeError> {
    restore()?;
    let session = lock_session()?;
    let cookie = session
        .cookie
        .clone()
        .ok_or_else(|| InvokeError::data("请先登录 B 站"))?;
    let csrf = csrf_of(&cookie)
        .ok_or_else(|| InvokeError::data("登录信息缺少操作凭证，请重新登录 B 站"))?;
    Ok((cookie, csrf, session.generation))
}

fn same_session(generation: u64) -> Result<(), InvokeError> {
    if lock_session()?.generation != generation {
        return Err(InvokeError::data("B 站账号已更改"));
    }
    Ok(())
}

/// 请求上下文。生产路径传 B 站线上基址；测试构造 loopback 基址 + `no_proxy` client。
#[derive(Clone)]
struct Net {
    client: reqwest::Client,
    api: String,
    passport: String,
}

impl Net {
    fn prod() -> Result<Self, InvokeError> {
        let client = client()
            .ok_or_else(|| InvokeError::data(RUNTIME_UNAVAILABLE))?
            .clone();
        Ok(Self {
            client,
            api: BILI_API_BASE.to_owned(),
            passport: PASSPORT_BASE.to_owned(),
        })
    }

    fn api_url(&self, endpoint: &str, params: &[Param]) -> Result<String, InvokeError> {
        api_url_with_base(&self.api, endpoint, params).map_err(InvokeError::bad)
    }

    fn passport_url(&self, path: &str) -> String {
        format!("{}{path}", self.passport)
    }

    fn signed_url(&self, path: &str, query: &str) -> String {
        format!("{}{path}?{query}", self.api)
    }

    fn get(&self, url: &str) -> reqwest::RequestBuilder {
        self.client
            .get(url)
            .header(USER_AGENT, APP_USER_AGENT)
            .header(REFERER, BILI_REFERER)
    }

    fn get_with_referer(&self, url: &str, referer: &str) -> reqwest::RequestBuilder {
        self.client
            .get(url)
            .header(USER_AGENT, APP_USER_AGENT)
            .header(REFERER, referer)
    }

    fn get_with_cookie(&self, url: &str, cookie: Option<&str>) -> reqwest::RequestBuilder {
        match cookie {
            Some(cookie) => self.get(url).header(COOKIE, cookie),
            None => self.get(url),
        }
    }

    /// 写接口只认表单 POST + Cookie，Referer 与 UA 必须和读接口一致（原 `post`）。
    fn post(&self, url: &str, cookie: &str) -> reqwest::RequestBuilder {
        self.client
            .post(url)
            .header(USER_AGENT, APP_USER_AGENT)
            .header(REFERER, BILI_REFERER)
            .header(COOKIE, cookie)
    }
}

fn block_on<T>(future: impl Future<Output = Result<T, InvokeError>>) -> Result<T, InvokeError> {
    let runtime = runtime().ok_or_else(|| InvokeError::data(RUNTIME_UNAVAILABLE))?;
    runtime.block_on(future)
}

async fn json_bounded(mut response: reqwest::Response, limit: usize) -> Result<Value, InvokeError> {
    if !response.status().is_success() {
        return Err(InvokeError::data(format!(
            "B 站请求失败: HTTP {}",
            response.status()
        )));
    }
    if response.content_length().unwrap_or(0) > limit as u64 {
        return Err(InvokeError::data("B 站响应过大"));
    }
    let mut bytes = Vec::new();
    while let Some(chunk) = response
        .chunk()
        .await
        .map_err(|_| InvokeError::data("读取 B 站响应失败"))?
    {
        if chunk.len() > limit.saturating_sub(bytes.len()) {
            return Err(InvokeError::data("B 站响应过大"));
        }
        bytes.extend_from_slice(&chunk);
    }
    serde_json::from_slice(&bytes).map_err(|_| InvokeError::data("B 站响应格式错误"))
}

async fn json(response: reqwest::Response) -> Result<Value, InvokeError> {
    json_bounded(response, JSON_LIMIT).await
}

// ---------------------------------------------------------------------------
// 命令实现
// ---------------------------------------------------------------------------

async fn op_qr_start(net: &Net) -> Result<Value, InvokeError> {
    let generation = {
        let mut session = lock_session()?;
        session.generation = session.generation.wrapping_add(1);
        session.pending_key = None;
        session.generation
    };
    let url = net.passport_url(QR_GENERATE_PATH);
    let data = json(
        net.get(&url)
            .send()
            .await
            .map_err(|_| InvokeError::data("获取 B 站二维码失败"))?,
    )
    .await?;
    let parsed = parse_qr_generate(&data).map_err(InvokeError::data)?;
    let qr_url = parsed["url"].as_str().unwrap_or_default().to_owned();
    let key = parsed["qrcodeKey"].as_str().unwrap_or_default().to_owned();
    let mut session = lock_session()?;
    if session.generation != generation {
        return Err(InvokeError::data("二维码请求已取消"));
    }
    session.pending_key = Some(key);
    Ok(json!({ "url": qr_url, "generation": generation }))
}

async fn op_qr_poll(net: &Net, generation: u64) -> Result<Value, InvokeError> {
    let key = {
        let session = lock_session()?;
        if session.generation != generation {
            return Err(InvokeError::data("二维码请求已取消"));
        }
        session
            .pending_key
            .clone()
            .ok_or_else(|| InvokeError::data("二维码已失效"))?
    };
    if !valid_qr_key(&key) {
        return Err(InvokeError::data("二维码标识无效"));
    }
    let url = format!(
        "{}{QR_POLL_PATH}?qrcode_key={}",
        net.passport,
        www_form_urlencode(&key)
    );
    let response = net
        .get(&url)
        .send()
        .await
        .map_err(|_| InvokeError::data("查询二维码失败"))?;
    let set_cookies: Vec<String> = response
        .headers()
        .get_all(SET_COOKIE)
        .iter()
        .filter_map(|value| value.to_str().ok())
        .map(str::to_owned)
        .collect();
    let refs: Vec<&str> = set_cookies.iter().map(String::as_str).collect();
    let data = json(response).await?;
    let parsed = parse_qr_poll(&data, &refs).map_err(InvokeError::data)?;
    let status = parsed["status"].as_str().unwrap_or_default().to_owned();
    if status != "success" {
        return Ok(json!({ "status": status, "name": Value::Null }));
    }
    let cookie = parsed["cookie"].as_str().unwrap_or_default().to_owned();
    let nav_url = net.api_url(NAV_PATH, &[])?;
    let nav = json(
        net.get_with_cookie(&nav_url, Some(&cookie))
            .send()
            .await
            .map_err(|_| InvokeError::data("验证 B 站账号失败"))?,
    )
    .await?;
    let identity = parse_nav_identity(&nav).map_err(InvokeError::data)?;
    let name = identity["name"].as_str().unwrap_or_default().to_owned();
    let mid = identity["mid"].as_u64().unwrap_or_default();
    {
        let mut session = lock_session()?;
        if session.generation != generation || session.pending_key.as_deref() != Some(key.as_str())
        {
            return Err(InvokeError::data("二维码请求已取消"));
        }
        session.cookie = Some(cookie.clone());
        session.name = Some(name.clone());
        session.mid = Some(mid);
        session.pending_key = None;
    }
    persist(&cookie, Some(&name), Some(mid));
    Ok(json!({ "status": status, "name": name }))
}

fn op_qr_cancel(generation: u64) -> Result<Value, InvokeError> {
    let mut session = lock_session()?;
    if session.generation == generation && session.pending_key.is_some() {
        session.generation = session.generation.wrapping_add(1);
        session.pending_key = None;
    }
    Ok(json!(true))
}

fn op_logout() -> Result<Value, InvokeError> {
    forget()?;
    Ok(json!(true))
}

async fn op_session(net: &Net) -> Result<Value, InvokeError> {
    restore()?;
    let (cookie, cached_name) = {
        let session = lock_session()?;
        (session.cookie.clone(), session.name.clone())
    };
    let Some(cookie) = cookie else {
        return Ok(json!({ "status": "logged_out", "name": Value::Null }));
    };
    let nav_url = net.api_url(NAV_PATH, &[])?;
    match net.get_with_cookie(&nav_url, Some(&cookie)).send().await {
        Ok(response) => {
            let nav = json(response).await.unwrap_or(Value::Null);
            if nav["data"]["isLogin"].as_bool() != Some(true) {
                forget()?;
                return Ok(json!({ "status": "logged_out", "name": Value::Null }));
            }
            let name = nav["data"]["uname"]
                .as_str()
                .filter(|name| !name.is_empty())
                .map(str::to_owned)
                .or(cached_name);
            Ok(json!({ "status": "success", "name": name }))
        }
        // 请求失败（断网 / B 站抖动）不当作掉登录：保留会话，下次再验
        Err(_) => Ok(json!({ "status": "success", "name": cached_name })),
    }
}

async fn op_profile(net: &Net) -> Result<Value, InvokeError> {
    restore()?;
    let (cookie, cached_name, cached_mid) = {
        let session = lock_session()?;
        (session.cookie.clone(), session.name.clone(), session.mid)
    };
    let empty = || {
        json!({
            "status": "logged_out",
            "mid": Value::Null,
            "name": Value::Null,
            "avatar": Value::Null,
            "sign": Value::Null,
            "level": Value::Null,
            "following": Value::Null,
            "follower": Value::Null,
        })
    };
    let Some(cookie) = cookie else {
        return Ok(empty());
    };
    let nav_url = net.api_url(NAV_PATH, &[])?;
    let nav = match net.get_with_cookie(&nav_url, Some(&cookie)).send().await {
        Ok(response) => json(response).await.unwrap_or(Value::Null),
        Err(_) => Value::Null,
    };
    if nav_logged_out(&nav) {
        forget()?;
        return Ok(empty());
    }
    let mut profile = nav_profile(&nav);
    // 原实现只要没判定掉登录，一律回 success（哪怕 nav 请求失败走的是缓存值）。
    profile["status"] = json!("success");
    if profile["mid"].is_null() {
        if let Some(mid) = cached_mid {
            profile["mid"] = json!(mid);
        }
    }
    if profile["name"].is_null() {
        if let Some(name) = cached_name {
            profile["name"] = json!(name);
        }
    }
    let mid = profile["mid"].as_u64();
    if profile["sign"].is_null() {
        if let Some(mid) = mid {
            let card_url = net.api_url(CARD_PATH, &[param("mid", mid)])?;
            if let Ok(response) = net.get_with_cookie(&card_url, Some(&cookie)).send().await {
                if let Ok(card) = json(response).await {
                    if card["code"].as_i64() == Some(0) {
                        if let Some(sign) = card["data"]["card"]["sign"]
                            .as_str()
                            .filter(|value| !value.is_empty())
                        {
                            profile["sign"] = json!(sign.chars().take(120).collect::<String>());
                        }
                    }
                }
            }
        }
    }
    let (following, follower) = if let Some(mid) = mid {
        let stat_url = net.api_url(RELATION_STAT_PATH, &[param("vmid", mid)])?;
        match net.get_with_cookie(&stat_url, Some(&cookie)).send().await {
            Ok(response) => match json(response).await {
                Ok(stat) if stat["code"].as_i64() == Some(0) => (
                    stat["data"]["following"].as_u64(),
                    stat["data"]["follower"].as_u64(),
                ),
                _ => (None, None),
            },
            Err(_) => (None, None),
        }
    } else {
        (None, None)
    };
    profile["following"] = json!(following);
    profile["follower"] = json!(follower);
    Ok(profile)
}

async fn op_wbi_keys(net: &Net) -> Result<Value, InvokeError> {
    let (cookie, generation) = require_cookie()?;
    let url = net.api_url(NAV_PATH, &[])?;
    let result = json(
        net.get_with_cookie(&url, Some(&cookie))
            .send()
            .await
            .map_err(|_| InvokeError::data("获取 B 站搜索信息失败"))?,
    )
    .await?;
    same_session(generation)?;
    parse_wbi_keys(&result).map_err(InvokeError::data)
}

async fn op_search(net: &Net, query: String) -> Result<Value, InvokeError> {
    let (cookie, generation) = require_cookie()?;
    let url = net.signed_url(SEARCH_PATH, &query);
    let data = json(
        net.get_with_cookie(&url, Some(&cookie))
            .send()
            .await
            .map_err(|_| InvokeError::data("B 站搜索请求失败"))?,
    )
    .await?;
    same_session(generation)?;
    map_search(&data)
        .map(Value::from)
        .map_err(InvokeError::data)
}

async fn op_favorites(net: &Net) -> Result<Value, InvokeError> {
    let (cookie, mid, generation) = require_account()?;
    // list-all 不返回封面，created/list 才有；分页拉到够数为止（最多 3 页 / 120 个）
    let mut list: Vec<Value> = Vec::new();
    for page in 1..=3u32 {
        let params = [param("up_mid", mid), param("pn", page), param("ps", 40)];
        let url = net.api_url(FAV_FOLDERS_PATH, &params)?;
        let data = json(
            net.get_with_cookie(&url, Some(&cookie))
                .send()
                .await
                .map_err(|_| InvokeError::data("获取 B 站收藏夹失败"))?,
        )
        .await?;
        same_session(generation)?;
        let mapped = map_favorite_folders(&data).map_err(InvokeError::data)?;
        let reached_end = mapped.len() < 40;
        list.extend(mapped);
        if reached_end {
            break;
        }
    }
    list.truncate(100);
    Ok(Value::Array(list))
}

async fn op_favorite_items(net: &Net, folder: u64, page: u32) -> Result<Value, InvokeError> {
    let params = favorite_items_params(folder, page).map_err(InvokeError::bad)?;
    let (cookie, generation) = require_cookie()?;
    let url = net.api_url(FAV_ITEMS_PATH, &params)?;
    let data = json(
        net.get_with_cookie(&url, Some(&cookie))
            .send()
            .await
            .map_err(|_| InvokeError::data("获取收藏夹内容失败"))?,
    )
    .await?;
    same_session(generation)?;
    map_favorite_items(&data).map_err(InvokeError::data)
}

async fn op_fav_create(net: &Net, title: String, privacy: bool) -> Result<Value, InvokeError> {
    let (cookie, _csrf, generation) = active_session()?;
    let fields = fav_create_form(&title, Some(privacy), &cookie).map_err(InvokeError::bad)?;
    let url = net.api_url(FAV_CREATE_PATH, &[])?;
    let data = json(
        net.post(&url, &cookie)
            .form(&fields)
            .send()
            .await
            .map_err(|_| InvokeError::data("新建收藏夹失败"))?,
    )
    .await?;
    same_session(generation)?;
    ensure_code_zero(&data, "新建收藏夹").map_err(InvokeError::data)?;
    Ok(json!({ "id": data["data"]["id"], "title": title }))
}

async fn op_fav_delete(net: &Net, folder: u64) -> Result<(), InvokeError> {
    let (cookie, _csrf, generation) = active_session()?;
    let fields = fav_delete_form(folder, &cookie).map_err(InvokeError::bad)?;
    let url = net.api_url(FAV_DELETE_PATH, &[])?;
    let data = json(
        net.post(&url, &cookie)
            .form(&fields)
            .send()
            .await
            .map_err(|_| InvokeError::data("删除收藏夹失败"))?,
    )
    .await?;
    same_session(generation)?;
    ensure_code_zero(&data, "删除收藏夹").map_err(InvokeError::data)?;
    Ok(())
}

/// 读取收藏夹当前资料并校验归属（原 `editable_folder_info`）。
async fn editable_folder_info(net: &Net, folder: u64) -> Result<(Value, String, u64), InvokeError> {
    if folder == 0 {
        return Err(InvokeError::bad("收藏夹参数无效"));
    }
    let (cookie, mid, generation) = require_account()?;
    let url = net.api_url(FAV_INFO_PATH, &[param("media_id", folder)])?;
    let result = json(
        net.get_with_cookie(&url, Some(&cookie))
            .send()
            .await
            .map_err(|_| InvokeError::data("读取收藏夹资料失败"))?,
    )
    .await?;
    same_session(generation)?;
    ensure_code_zero(&result, "读取收藏夹资料").map_err(InvokeError::data)?;
    let info = result["data"].clone();
    check_fav_owner(&info, mid, folder).map_err(InvokeError::data)?;
    Ok((info, cookie, generation))
}

async fn op_fav_info(net: &Net, folder: u64) -> Result<Value, InvokeError> {
    let (info, _cookie, _generation) = editable_folder_info(net, folder).await?;
    Ok(map_fav_info(&info, folder))
}

async fn op_fav_edit(
    net: &Net,
    folder: u64,
    title: String,
    intro: String,
    privacy: bool,
) -> Result<(), InvokeError> {
    let (info, cookie, generation) = editable_folder_info(net, folder).await?;
    let cover = info["cover"].as_str().unwrap_or_default();
    let fields =
        fav_edit_form(folder, &title, &intro, privacy, cover, &cookie).map_err(InvokeError::bad)?;
    let url = net.api_url(FAV_EDIT_PATH, &[])?;
    let data = json(
        net.post(&url, &cookie)
            .form(&fields)
            .send()
            .await
            .map_err(|_| InvokeError::data("编辑收藏夹失败"))?,
    )
    .await?;
    same_session(generation)?;
    ensure_code_zero(&data, "编辑收藏夹").map_err(InvokeError::data)?;
    Ok(())
}

async fn op_fav_membership(net: &Net, bvid: String) -> Result<Value, InvokeError> {
    let (cookie, mid, generation) = require_account()?;
    let view_url = net.api_url(VIEW_PATH, &[param("bvid", &bvid)])?;
    let response = net
        .get_with_cookie(&view_url, Some(&cookie))
        .send()
        .await
        .map_err(|_| InvokeError::data("获取视频信息失败"))?;
    let view = json_bounded(response, VIDEO_JSON_LIMIT).await?;
    same_session(generation)?;
    if view["code"].as_i64() != Some(0) {
        return Err(InvokeError::data("获取视频信息失败"));
    }
    let aid = extract_aid(&view).map_err(InvokeError::data)?;
    let params = [param("up_mid", mid), param("rid", aid), param("type", 2)];
    let url = net.api_url(FAV_LIST_ALL_PATH, &params)?;
    let data = json(
        net.get_with_cookie(&url, Some(&cookie))
            .send()
            .await
            .map_err(|_| InvokeError::data("读取视频收藏状态失败"))?,
    )
    .await?;
    same_session(generation)?;
    map_fav_membership(&data)
        .map(Value::from)
        .map_err(InvokeError::data)
}

async fn op_fav_deal(
    net: &Net,
    bvid: String,
    add: Vec<u64>,
    del: Vec<u64>,
) -> Result<(), InvokeError> {
    let (cookie, _csrf, generation) = active_session()?;
    let view_url = net.api_url(VIEW_PATH, &[param("bvid", &bvid)])?;
    let response = net
        .get_with_cookie(&view_url, Some(&cookie))
        .send()
        .await
        .map_err(|_| InvokeError::data("获取视频信息失败"))?;
    let view = json_bounded(response, VIDEO_JSON_LIMIT).await?;
    same_session(generation)?;
    ensure_code_zero(&view, "获取视频信息").map_err(InvokeError::data)?;
    let aid = extract_aid(&view).map_err(InvokeError::data)?;
    let fields = fav_deal_form(&bvid, aid, &add, &del, &cookie).map_err(InvokeError::bad)?;
    let url = net.api_url(FAV_DEAL_PATH, &[])?;
    let data = json(
        net.post(&url, &cookie)
            .form(&fields)
            .send()
            .await
            .map_err(|_| InvokeError::data("收藏操作失败"))?,
    )
    .await?;
    same_session(generation)?;
    ensure_code_zero(&data, "收藏操作").map_err(InvokeError::data)?;
    Ok(())
}

async fn op_view_detail(net: &Net, bvid: String) -> Result<Value, InvokeError> {
    restore()?;
    let (cookie, generation) = {
        let session = lock_session()?;
        (session.cookie.clone(), session.generation)
    };
    let url = net.api_url(VIEW_DETAIL_PATH, &[param("bvid", &bvid)])?;
    let response = net
        .get_with_cookie(&url, cookie.as_deref())
        .send()
        .await
        .map_err(|_| InvokeError::data("获取视频信息失败"))?;
    let detail = json_bounded(response, VIDEO_JSON_LIMIT).await?;
    same_session(generation)?;
    map_view_detail(&detail).map_err(InvokeError::data)
}

async fn op_resolve(net: &Net, bvid: String) -> Result<Value, InvokeError> {
    restore()?;
    let (cookie, generation) = {
        let session = lock_session()?;
        (session.cookie.clone(), session.generation)
    };
    let view_url = net.api_url(VIEW_PATH, &[param("bvid", &bvid)])?;
    let response = net
        .get_with_cookie(&view_url, cookie.as_deref())
        .send()
        .await
        .map_err(|_| InvokeError::data("获取视频信息失败"))?;
    let view = json_bounded(response, VIDEO_JSON_LIMIT).await?;
    same_session(generation)?;
    ensure_code_zero(&view, "获取视频信息").map_err(InvokeError::data)?;
    let cid = extract_cid(&view).map_err(InvokeError::data)?;
    let params = playurl_params(&bvid, cid).map_err(InvokeError::data)?;
    let play_url = net.api_url(PLAYURL_PATH, &params)?;
    let data = json(
        net.get_with_cookie(&play_url, cookie.as_deref())
            .send()
            .await
            .map_err(|_| InvokeError::data("获取播放地址失败"))?,
    )
    .await?;
    same_session(generation)?;
    let renditions = pick_audio_renditions(&data).map_err(InvokeError::data)?;
    if renditions.is_empty() {
        return Err(InvokeError::data("当前视频没有可用音频"));
    }
    let proxy = crate::bili_audio::global();
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|value| value.as_nanos())
        .unwrap_or_default();
    let group = format!("{bvid}-{cid}-{nanos:x}");
    // Each registered URL is one rendition. The frontend reloads the decoder
    // between renditions; a proxy range request never mixes encodings.
    let mut local = Vec::with_capacity(renditions.len());
    for item in &renditions {
        let urls: Vec<reqwest::Url> = item["urls"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(Value::as_str)
            .filter_map(crate::bilibili::bili_audio_url)
            .collect();
        if urls.is_empty() {
            continue;
        }
        let rendition = item["id"].as_i64().unwrap_or_default();
        let token = crate::bili_audio::make_token(&bvid, cid, nanos, local.len());
        let url = proxy
            .register_with_group(&group, token, urls, rendition)
            .map_err(|_| InvokeError::data("本机音频代理不可用"))?;
        local.push(json!({
            "id": rendition,
            "bandwidth": item["bandwidth"].as_i64().unwrap_or(0),
            "urls": [url],
        }));
        if local.len() >= crate::bilibili::MAX_RENDITIONS {
            break;
        }
    }
    if local.is_empty() {
        return Err(InvokeError::data("当前视频没有可用音频"));
    }
    Ok(json!({ "bvid": bvid, "cid": cid, "renditions": local }))
}

async fn op_subtitles(
    net: &Net,
    query: String,
    bvid: String,
    fetch_body: bool,
) -> Result<Value, InvokeError> {
    let (cookie, generation) = require_cookie()?;
    let url = net.signed_url(SUBTITLE_LIST_PATH, &query);
    let player = json(
        net.get_with_cookie(&url, Some(&cookie))
            .send()
            .await
            .map_err(|_| InvokeError::data("获取字幕列表失败"))?,
    )
    .await?;
    same_session(generation)?;
    let tracks = map_subtitles(&player).map_err(InvokeError::data)?;
    if !fetch_body {
        return Ok(Value::Array(tracks));
    }
    let referer = video_referer(&bvid).unwrap_or_else(|| BILI_REFERER.to_owned());
    let mut out = Vec::new();
    for track in tracks {
        let Some(subtitle_url) = track["url"].as_str() else {
            continue;
        };
        let Ok(response) = net.get_with_referer(subtitle_url, &referer).send().await else {
            continue;
        };
        let Ok(body) = json(response).await else {
            continue;
        };
        let cues = map_subtitle_cues(&body);
        if cues.is_empty() {
            continue;
        }
        let lan = track["lan"].as_str().unwrap_or_default();
        out.push(json!({
            "lan": lan,
            "lanDoc": track["lanDoc"].as_str().unwrap_or(lan),
            "ai": track["ai"].as_bool().unwrap_or(false),
            "lines": cues,
        }));
    }
    Ok(Value::Array(out))
}

// ---------------------------------------------------------------------------
// 分发
// ---------------------------------------------------------------------------

const NET_METHODS: &[&str] = &[
    "bili_qr_start",
    "bili_qr_poll",
    "bili_qr_cancel",
    "bili_session",
    "bili_profile",
    "bili_logout",
    "bili_wbi_keys",
    "bili_search",
    "bili_favorites",
    "bili_favorite_items",
    "bili_fav_create",
    "bili_fav_delete",
    "bili_fav_deal",
    "bili_fav_membership",
    "bili_fav_info",
    "bili_fav_edit",
    "bili_resolve",
    "bili_view_detail",
    "bili_subtitles",
];

fn bvid_arg(args: &Value, key: &str) -> Result<String, InvokeError> {
    let raw = req_str(args, key)?;
    normalize_bvid(raw)
        .map(str::to_owned)
        .ok_or_else(|| InvokeError::bad("视频标识无效"))
}

/// 生产分发入口：未知方法回 `None`，交给 [`crate::bilibili`] 的兜底报错。
pub(crate) fn dispatch(method: &str, args: &Value) -> Option<Result<Value, InvokeError>> {
    if !NET_METHODS.contains(&method) {
        return None;
    }
    let net = match Net::prod() {
        Ok(net) => net,
        Err(error) => return Some(Err(error)),
    };
    Some(dispatch_with(&net, method, args))
}

/// 参数校验在进 runtime 之前完成：坏入参不需要网络也能拿到 `bad_request`。
fn dispatch_with(net: &Net, method: &str, args: &Value) -> Result<Value, InvokeError> {
    match method {
        "bili_qr_start" => block_on(op_qr_start(net)),
        "bili_qr_poll" => block_on(op_qr_poll(net, req_u64(args, "generation")?)),
        "bili_qr_cancel" => op_qr_cancel(req_u64(args, "generation")?),
        "bili_session" => block_on(op_session(net)),
        "bili_profile" => block_on(op_profile(net)),
        "bili_logout" => op_logout(),
        "bili_wbi_keys" => block_on(op_wbi_keys(net)),
        "bili_search" => {
            let query = req_str(args, "query")?.to_owned();
            check_search_query(&query).map_err(InvokeError::bad)?;
            block_on(op_search(net, query))
        }
        "bili_favorites" => block_on(op_favorites(net)),
        "bili_favorite_items" => {
            let folder = req_u64(args, "folder")?;
            let page = req_u64(args, "page")?;
            if folder == 0 || !(1..=1000).contains(&page) {
                return Err(InvokeError::bad("收藏夹参数无效"));
            }
            block_on(op_favorite_items(net, folder, page as u32))
        }
        "bili_fav_create" => {
            let title = check_folder_title(req_str(args, "title")?).map_err(InvokeError::bad)?;
            let privacy = opt_bool(args, "privacy", false);
            block_on(op_fav_create(net, title, privacy))
        }
        "bili_fav_delete" => {
            let folder = req_u64(args, "folder")?;
            if folder == 0 {
                return Err(InvokeError::bad("收藏夹参数无效"));
            }
            block_on(op_fav_delete(net, folder)).map(|()| json!(true))
        }
        "bili_fav_deal" => {
            let bvid = bvid_arg(args, "bvid")?;
            let add = req_ids(args, "add")?;
            let del = req_ids(args, "del")?;
            if add.len() > 20 || del.len() > 20 {
                return Err(InvokeError::bad("单次最多变更 20 个加入和 20 个移出收藏夹"));
            }
            let add: Vec<u64> = add.into_iter().filter(|id| *id > 0).collect();
            let del: Vec<u64> = del.into_iter().filter(|id| *id > 0).collect();
            if add.is_empty() && del.is_empty() {
                return Err(InvokeError::bad("没有要变更的收藏夹"));
            }
            block_on(op_fav_deal(net, bvid, add, del)).map(|()| json!(true))
        }
        "bili_fav_membership" => block_on(op_fav_membership(net, bvid_arg(args, "bvid")?)),
        "bili_fav_info" => block_on(op_fav_info(net, req_u64(args, "folder")?)),
        "bili_fav_edit" => {
            let folder = req_u64(args, "folder")?;
            let title = check_folder_title(req_str(args, "title")?).map_err(InvokeError::bad)?;
            let intro = req_str(args, "intro").unwrap_or_default().to_owned();
            if intro.chars().count() > 200 {
                return Err(InvokeError::bad("简介最多 200 个字"));
            }
            let privacy = opt_bool(args, "privacy", false);
            block_on(op_fav_edit(net, folder, title, intro, privacy)).map(|()| json!(true))
        }
        "bili_resolve" => block_on(op_resolve(net, bvid_arg(args, "bvid")?)),
        "bili_view_detail" => block_on(op_view_detail(net, bvid_arg(args, "bvid")?)),
        "bili_subtitles" => {
            let query = req_str(args, "query")?.to_owned();
            let bvid = check_subtitle_query(&query).map_err(InvokeError::bad)?;
            let fetch_body = opt_bool(args, "fetchBody", true);
            block_on(op_subtitles(net, query, bvid, fetch_body))
        }
        other => Err(InvokeError::bad(format!("unknown method \"{other}\""))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::{c_char, CStr, CString};
    use std::io::{Read, Write};
    use std::net::{TcpListener, TcpStream};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::Arc;
    use std::thread::JoinHandle;
    use std::time::Duration;

    use crate::bilibili::{
        favorite_items_params, search_query, subtitle_query, BILI_API_HOST, SEARCH_URL,
        SUBTITLE_LIST_URL,
    };

    const TEST_COOKIE: &str = "SESSDATA=sess123; bili_jct=csrf456";
    const TEST_BVID: &str = "BV1xx411c7mD";
    /// 前端测试向量里的 WBI 密钥（与 bilibili.rs 测试同一组）。
    const MIXIN: &str = "ea1db124af3c7062474693fa704f4ff8";

    // ==== 串行与状态清理 ====
    //
    // 会话 `SESSION` 与全局 SQLite 连接都是进程级状态，cargo 的测试线程并行跑，
    // 所以走网络 / 会话的用例统一持 `crate::db::ffi_test_guard`（与 db / sync 的 ABI 用例互斥），
    // 进用例前关掉库、清空内存会话，避免上一条用例残留。

    struct NetGuard {
        _db: std::sync::MutexGuard<'static, ()>,
    }

    impl Drop for NetGuard {
        fn drop(&mut self) {
            *SESSION.lock().unwrap_or_else(|p| p.into_inner()) = Session::default();
            crate::bili_audio::global().stop();
        }
    }

    fn take_string(ptr: *mut c_char) -> String {
        assert!(!ptr.is_null());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        text
    }

    fn net_test_guard() -> NetGuard {
        let db = crate::db::ffi_test_guard();
        let closed = take_string(crate::db::zt_core_db_close());
        assert!(closed.contains("\"ok\":true"), "{closed}");
        *SESSION.lock().unwrap_or_else(|p| p.into_inner()) = Session::default();
        NetGuard { _db: db }
    }

    fn open_memory_db() {
        let path = CString::new(":memory:").unwrap();
        let reply = take_string(crate::db::zt_core_db_open(path.as_ptr()));
        assert!(reply.contains("\"ok\":true"), "{reply}");
    }

    fn seed_session(cookie: &str, name: &str, mid: u64) {
        let mut session = SESSION.lock().unwrap_or_else(|p| p.into_inner());
        session.generation = 1;
        session.pending_key = None;
        session.cookie = Some(cookie.to_owned());
        session.name = Some(name.to_owned());
        session.mid = Some(mid);
    }

    fn err_of(result: Result<Value, InvokeError>) -> (String, &'static str) {
        let error = result.expect_err("expected an error");
        (error.error, error.code)
    }

    fn ok(result: Result<Value, InvokeError>) -> Value {
        match result {
            Ok(value) => value,
            Err(error) => panic!("unexpected error [{}]: {}", error.code, error.error),
        }
    }

    // ==== 请求构造（不联网） ====

    fn offline_net() -> Net {
        Net {
            client: reqwest::Client::new(),
            api: BILI_API_BASE.to_owned(),
            passport: PASSPORT_BASE.to_owned(),
        }
    }

    fn form_body(fields: &[Param]) -> String {
        let request = reqwest::Client::new()
            .post("http://example.invalid/")
            .form(fields)
            .build()
            .unwrap();
        let bytes = request
            .body()
            .and_then(|body| body.as_bytes())
            .expect("form body is buffered");
        String::from_utf8(bytes.to_vec()).unwrap()
    }

    #[test]
    fn request_builders_carry_headers_and_form() {
        let net = offline_net();

        let nav = net.api_url(NAV_PATH, &[]).unwrap();
        assert_eq!(nav, "https://api.bilibili.com/x/web-interface/nav");
        let request = net.get(&nav).build().unwrap();
        assert_eq!(request.method(), reqwest::Method::GET);
        assert_eq!(request.url().as_str(), nav);
        assert_eq!(
            request.headers().get(USER_AGENT).unwrap().to_str().unwrap(),
            APP_USER_AGENT
        );
        assert_eq!(
            request.headers().get(REFERER).unwrap().to_str().unwrap(),
            BILI_REFERER
        );
        assert_eq!(request.headers().get_all(REFERER).iter().count(), 1);
        assert!(request.headers().get(COOKIE).is_none());

        let request = net
            .get_with_cookie(&nav, Some(TEST_COOKIE))
            .build()
            .unwrap();
        assert_eq!(
            request.headers().get(COOKIE).unwrap().to_str().unwrap(),
            TEST_COOKIE
        );

        // 字幕正文只带视频页 Referer 一条头（不再叠加默认 Referer）
        let request = net
            .get_with_referer(
                "https://i0.hdslb.com/bfs/subtitle/x.json",
                "https://www.bilibili.com/video/BV1xx411c7mD",
            )
            .build()
            .unwrap();
        let referers: Vec<&str> = request
            .headers()
            .get_all(REFERER)
            .iter()
            .map(|value| value.to_str().unwrap())
            .collect();
        assert_eq!(
            referers,
            vec!["https://www.bilibili.com/video/BV1xx411c7mD"]
        );
        assert!(request.headers().get(COOKIE).is_none());

        let fields = fav_create_form(" 新夹 ", Some(true), TEST_COOKIE).unwrap();
        let create_url = net.api_url(FAV_CREATE_PATH, &[]).unwrap();
        let request = net
            .post(&create_url, TEST_COOKIE)
            .form(&fields)
            .build()
            .unwrap();
        assert_eq!(request.method(), reqwest::Method::POST);
        assert_eq!(
            request.url().as_str(),
            "https://api.bilibili.com/x/v3/fav/folder/add"
        );
        assert_eq!(
            request.headers().get(USER_AGENT).unwrap().to_str().unwrap(),
            APP_USER_AGENT
        );
        assert_eq!(
            request.headers().get(REFERER).unwrap().to_str().unwrap(),
            BILI_REFERER
        );
        assert_eq!(
            request.headers().get(COOKIE).unwrap().to_str().unwrap(),
            TEST_COOKIE
        );
        assert_eq!(
            request
                .headers()
                .get(reqwest::header::CONTENT_TYPE)
                .unwrap()
                .to_str()
                .unwrap(),
            "application/x-www-form-urlencoded"
        );
        let body = String::from_utf8(
            request
                .body()
                .unwrap()
                .as_bytes()
                .expect("form body is buffered")
                .to_vec(),
        )
        .unwrap();
        assert_eq!(
            body,
            "title=%E6%96%B0%E5%A4%B9&intro=&cover=&privacy=1&csrf=csrf456"
        );
    }

    #[test]
    fn endpoint_builders_match_original_commands() {
        let net = offline_net();

        assert_eq!(
            net.passport_url(QR_GENERATE_PATH),
            "https://passport.bilibili.com/x/passport-login/web/qrcode/generate"
        );
        assert_eq!(
            format!(
                "{}{QR_POLL_PATH}?qrcode_key={}",
                net.passport,
                www_form_urlencode("key123")
            ),
            "https://passport.bilibili.com/x/passport-login/web/qrcode/poll?qrcode_key=key123"
        );

        let cases = [
            (NAV_PATH, vec![], "https://api.bilibili.com/x/web-interface/nav"),
            (
                CARD_PATH,
                vec![param("mid", 42)],
                "https://api.bilibili.com/x/web-interface/card?mid=42",
            ),
            (
                RELATION_STAT_PATH,
                vec![param("vmid", 42)],
                "https://api.bilibili.com/x/relation/stat?vmid=42",
            ),
            (
                FAV_FOLDERS_PATH,
                vec![param("up_mid", 42), param("pn", 1), param("ps", 40)],
                "https://api.bilibili.com/x/v3/fav/folder/created/list?up_mid=42&pn=1&ps=40",
            ),
            (
                FAV_ITEMS_PATH,
                favorite_items_params(7, 2).unwrap(),
                "https://api.bilibili.com/x/v3/fav/resource/list?media_id=7&pn=2&ps=40",
            ),
            (
                FAV_CREATE_PATH,
                vec![],
                "https://api.bilibili.com/x/v3/fav/folder/add",
            ),
            (
                FAV_DELETE_PATH,
                vec![],
                "https://api.bilibili.com/x/v3/fav/folder/del",
            ),
            (
                FAV_INFO_PATH,
                vec![param("media_id", 7)],
                "https://api.bilibili.com/x/v3/fav/folder/info?media_id=7",
            ),
            (
                FAV_EDIT_PATH,
                vec![],
                "https://api.bilibili.com/x/v3/fav/folder/edit",
            ),
            (
                FAV_LIST_ALL_PATH,
                vec![param("up_mid", 42), param("rid", 777), param("type", 2)],
                "https://api.bilibili.com/x/v3/fav/folder/created/list-all?up_mid=42&rid=777&type=2",
            ),
            (
                FAV_DEAL_PATH,
                vec![],
                "https://api.bilibili.com/x/v3/fav/resource/deal",
            ),
            (
                VIEW_PATH,
                vec![param("bvid", TEST_BVID)],
                "https://api.bilibili.com/x/web-interface/view?bvid=BV1xx411c7mD",
            ),
            (
                VIEW_DETAIL_PATH,
                vec![param("bvid", TEST_BVID)],
                "https://api.bilibili.com/x/web-interface/view/detail?bvid=BV1xx411c7mD",
            ),
            (
                PLAYURL_PATH,
                playurl_params(TEST_BVID, 123).unwrap(),
                "https://api.bilibili.com/x/player/playurl?bvid=BV1xx411c7mD&cid=123&fnval=16&fourk=1",
            ),
        ];
        for (path, params, expected) in cases {
            assert_eq!(net.api_url(path, &params).unwrap(), expected);
        }

        let search = search_query("晴天", MIXIN, 1702204169).unwrap();
        assert_eq!(
            net.signed_url(SEARCH_PATH, &search),
            format!("{SEARCH_URL}?{search}")
        );
        let subtitles = subtitle_query(TEST_BVID, 123, MIXIN, 1702204169).unwrap();
        assert_eq!(
            net.signed_url(SUBTITLE_LIST_PATH, &subtitles),
            format!("{SUBTITLE_LIST_URL}?{subtitles}")
        );
        // 生产基址与纯逻辑 api_url 拼出来的地址完全一致
        assert_eq!(
            net.api_url(VIEW_PATH, &[param("bvid", TEST_BVID)]).unwrap(),
            crate::bilibili::api_url(VIEW_PATH, &[param("bvid", TEST_BVID)]).unwrap()
        );
        assert_eq!(net.api, format!("https://{BILI_API_HOST}"));
    }

    #[test]
    fn bad_arguments_fail_before_network() {
        // 指向一个没人监听的端口：任何请求走出去都会变成传输错误（bili_data），
        // 而坏入参必须在进 runtime 前就被拦下（bad_request）。
        let net = Net {
            client: reqwest::Client::new(),
            api: "http://127.0.0.1:9".to_owned(),
            passport: "http://127.0.0.1:9".to_owned(),
        };
        let bad_cases: Vec<(&str, Value, &str)> = vec![
            ("bili_qr_poll", json!({}), "must be a non-negative integer"),
            (
                "bili_favorite_items",
                json!({"folder": 0, "page": 1}),
                "收藏夹参数无效",
            ),
            (
                "bili_favorite_items",
                json!({"folder": 7, "page": 0}),
                "收藏夹参数无效",
            ),
            (
                "bili_favorite_items",
                json!({"folder": 7, "page": 1001}),
                "收藏夹参数无效",
            ),
            (
                "bili_fav_create",
                json!({"title": "   "}),
                "收藏夹名称需为 1~20 个字",
            ),
            (
                "bili_fav_create",
                json!({"title": "一二三四五六七八九十一二三四五六七八九十一"}),
                "收藏夹名称需为 1~20 个字",
            ),
            ("bili_fav_delete", json!({"folder": 0}), "收藏夹参数无效"),
            ("bili_fav_info", json!({"folder": 0}), "收藏夹参数无效"),
            (
                "bili_fav_deal",
                json!({"bvid": "av1", "add": [1]}),
                "视频标识无效",
            ),
            (
                "bili_fav_deal",
                json!({"bvid": TEST_BVID, "add": vec![1u64; 21]}),
                "单次最多变更 20 个加入和 20 个移出收藏夹",
            ),
            (
                "bili_fav_deal",
                json!({"bvid": TEST_BVID, "add": [0], "del": []}),
                "没有要变更的收藏夹",
            ),
            (
                "bili_fav_membership",
                json!({"bvid": "bv1xx411c7md"}),
                "视频标识无效",
            ),
            (
                "bili_fav_edit",
                json!({"folder": 1, "title": "", "intro": "", "privacy": false}),
                "收藏夹名称需为 1~20 个字",
            ),
            (
                "bili_fav_edit",
                json!({"folder": 1, "title": "标题", "intro": "字".repeat(201), "privacy": false}),
                "简介最多 200 个字",
            ),
            ("bili_resolve", json!({"bvid": "BV1"}), "视频标识无效"),
            (
                "bili_view_detail",
                json!({"bvid": "BV1xx411c7m_"}),
                "视频标识无效",
            ),
            (
                "bili_search",
                json!({"query": "keyword=晴天"}),
                "搜索参数无效",
            ),
            (
                "bili_subtitles",
                json!({"query": "bvid=bad&cid=1&wts=1&w_rid=x"}),
                "视频标识无效",
            ),
            (
                "bili_subtitles",
                json!({"query": "only=one"}),
                "字幕参数无效",
            ),
        ];
        for (method, args, expected) in bad_cases {
            let (error, code) = err_of(dispatch_with(&net, method, &args));
            assert_eq!(code, "bad_request", "{method} {args}: {error}");
            assert!(
                error.contains(expected),
                "{method} {args}: expected {expected:?} in {error:?}"
            );
        }
        assert!(dispatch("bili_not_a_method", &json!({})).is_none());
        // 未登录的新会话（不碰 DB、不联网）
        let _guard = net_test_guard();
        let (error, code) = err_of(dispatch_with(&net, "bili_favorites", &json!({})));
        assert_eq!((error.as_str(), code), ("请先登录 B 站", "bili_data"));
    }

    // ==== loopback 最小 HTTP 服务器（与 webdav.rs 的 FakeServer 同一套 Windows 处理） ====

    struct FakeServer {
        base: String,
        requests: Arc<Mutex<Vec<(String, Vec<u8>)>>>,
        stop: Arc<AtomicBool>,
        thread: Option<JoinHandle<()>>,
    }

    impl FakeServer {
        fn start(responses: Vec<Vec<u8>>) -> FakeServer {
            let listener = TcpListener::bind("127.0.0.1:0").expect("loopback listener");
            let port = listener.local_addr().unwrap().port();
            listener.set_nonblocking(true).unwrap();
            let responses = Arc::new(Mutex::new(responses));
            let requests = Arc::new(Mutex::new(Vec::new()));
            let stop = Arc::new(AtomicBool::new(false));
            let (thread_stop, thread_responses, thread_requests) =
                (stop.clone(), responses, requests.clone());
            let thread = std::thread::spawn(move || {
                while !thread_stop.load(Ordering::Relaxed) {
                    match listener.accept() {
                        Ok((mut stream, _)) => {
                            // Windows：accept 出来的套接字继承监听的 non-blocking，不切回阻塞
                            // 第一次 read 就是 WSAEWOULDBLOCK，客户端会拿到半截响应。
                            let _ = stream.set_nonblocking(false);
                            let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
                            let _ = stream.set_write_timeout(Some(Duration::from_secs(10)));
                            let (head, body) = read_request(&mut stream);
                            thread_requests.lock().unwrap().push((head, body));
                            let response = {
                                let mut queue = thread_responses.lock().unwrap();
                                (!queue.is_empty()).then(|| queue.remove(0))
                            };
                            if let Some(response) = response {
                                let _ = stream.write_all(&response);
                                let _ = stream.flush();
                            }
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

        fn requests(&self) -> Vec<(String, Vec<u8>)> {
            self.requests.lock().unwrap().clone()
        }

        fn request_count(&self) -> usize {
            self.requests.lock().unwrap().len()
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

    fn read_request(stream: &mut TcpStream) -> (String, Vec<u8>) {
        let mut head: Vec<u8> = Vec::new();
        let mut byte = [0_u8; 1];
        while !head.ends_with(b"\r\n\r\n") {
            match stream.read(&mut byte) {
                Ok(0) | Err(_) => break,
                Ok(_) => head.push(byte[0]),
            }
        }
        let text = String::from_utf8_lossy(&head).to_string();
        let declared = text
            .lines()
            .find(|line| line.to_ascii_lowercase().starts_with("content-length:"))
            .and_then(|line| line.split_once(':'))
            .and_then(|(_, value)| value.trim().parse::<usize>().ok())
            .unwrap_or(0);
        let mut body = vec![0_u8; declared];
        if declared > 0 {
            let _ = stream.read_exact(&mut body);
        }
        (text, body)
    }

    fn http_response(status: &str, headers: &[(&str, &str)], body: &[u8]) -> Vec<u8> {
        let mut text = format!(
            "HTTP/1.1 {status}\r\nContent-Length: {}\r\nConnection: close\r\n",
            body.len()
        );
        for (key, value) in headers {
            text.push_str(&format!("{key}: {value}\r\n"));
        }
        text.push_str("\r\n");
        let mut bytes = text.into_bytes();
        bytes.extend_from_slice(body);
        bytes
    }

    fn json_response(body: &str) -> Vec<u8> {
        http_response(
            "200 OK",
            &[("Content-Type", "application/json")],
            body.as_bytes(),
        )
    }

    fn net_for(server: &FakeServer) -> Net {
        Net {
            client: reqwest::Client::builder()
                .no_proxy()
                .timeout(Duration::from_secs(5))
                .build()
                .unwrap(),
            api: server.base.clone(),
            passport: server.base.clone(),
        }
    }

    fn header(head: &str, name: &str) -> Option<String> {
        head.lines()
            .filter_map(|line| line.split_once(':'))
            .find(|(key, _)| key.trim().eq_ignore_ascii_case(name))
            .map(|(_, value)| value.trim().to_owned())
    }

    fn request_line(head: &str) -> &str {
        head.lines().next().unwrap_or_default()
    }

    fn request_body(request: &(String, Vec<u8>)) -> String {
        String::from_utf8(request.1.clone()).unwrap()
    }

    // ==== loopback 往返 ====

    #[test]
    fn qr_login_roundtrip_persists_session_over_loopback() {
        let _guard = net_test_guard();
        open_memory_db();
        let login_cookie = "SESSDATA=sess%2C1; bili_jct=jct999; DedeUserID=4242";
        let server = FakeServer::start(vec![
            json_response(
                r#"{"code":0,"data":{"url":"https://passport.bilibili.com/h5-app/passport/login/scan?navhide=1&qrcode_key=key123","qrcode_key":"key123"}}"#,
            ),
            http_response(
                "200 OK",
                &[
                    ("Content-Type", "application/json"),
                    (
                        "Set-Cookie",
                        "SESSDATA=sess%2C1; Path=/; Domain=.bilibili.com; HttpOnly",
                    ),
                    ("Set-Cookie", "bili_jct=jct999; Path=/"),
                    ("Set-Cookie", "DedeUserID=4242; Path=/"),
                ],
                br#"{"code":0,"data":{"code":0}}"#,
            ),
            json_response(r#"{"code":0,"data":{"isLogin":true,"uname":"测试用户","mid":4242}}"#),
            json_response(r#"{"code":0,"data":{"isLogin":true,"uname":"测试用户","mid":4242}}"#),
        ]);
        let net = net_for(&server);

        // 未登录：bili_session 不发请求
        assert_eq!(
            ok(dispatch_with(&net, "bili_session", &json!({}))),
            json!({"status": "logged_out", "name": null})
        );
        assert_eq!(server.request_count(), 0);

        let started = ok(dispatch_with(&net, "bili_qr_start", &json!({})));
        assert_eq!(
            started,
            json!({
                "url": "https://passport.bilibili.com/h5-app/passport/login/scan?navhide=1&qrcode_key=key123",
                "generation": 1,
            })
        );

        let polled = ok(dispatch_with(
            &net,
            "bili_qr_poll",
            &json!({"generation": 1}),
        ));
        assert_eq!(polled, json!({"status": "success", "name": "测试用户"}));

        let requests = server.requests();
        assert_eq!(requests.len(), 3, "generate + poll + nav");
        assert_eq!(
            request_line(&requests[0].0),
            "GET /x/passport-login/web/qrcode/generate HTTP/1.1"
        );
        assert_eq!(
            header(&requests[0].0, "user-agent").unwrap(),
            APP_USER_AGENT
        );
        assert_eq!(header(&requests[0].0, "referer").unwrap(), BILI_REFERER);
        assert!(header(&requests[0].0, "cookie").is_none());
        assert_eq!(
            request_line(&requests[1].0),
            "GET /x/passport-login/web/qrcode/poll?qrcode_key=key123 HTTP/1.1"
        );
        assert_eq!(
            request_line(&requests[2].0),
            "GET /x/web-interface/nav HTTP/1.1"
        );
        assert_eq!(header(&requests[2].0, "cookie").unwrap(), login_cookie);
        assert_eq!(header(&requests[2].0, "referer").unwrap(), BILI_REFERER);

        // 落盘：prefs 里有会话 JSON
        let stored = crate::db::with_conn(|conn| crate::db::prefs_get(conn, SESSION_PREF_KEY))
            .expect("db open")
            .expect("prefs read")
            .expect("session persisted");
        let stored: Value = serde_json::from_str(&stored).unwrap();
        assert_eq!(stored["cookie"], json!(login_cookie));
        assert_eq!(stored["name"], json!("测试用户"));
        assert_eq!(stored["mid"], json!(4242));

        // 模拟重启：只清内存，bili_session 从 prefs 恢复，用恢复的 cookie 验活
        *SESSION.lock().unwrap() = Session::default();
        let status = ok(dispatch_with(&net, "bili_session", &json!({})));
        assert_eq!(status, json!({"status": "success", "name": "测试用户"}));
        let requests = server.requests();
        assert_eq!(requests.len(), 4);
        assert_eq!(
            request_line(&requests[3].0),
            "GET /x/web-interface/nav HTTP/1.1"
        );
        assert_eq!(header(&requests[3].0, "cookie").unwrap(), login_cookie);

        // 退出：内存与 prefs 都清空，之后再问不会发请求
        assert_eq!(
            ok(dispatch_with(&net, "bili_logout", &json!({}))),
            json!(true)
        );
        assert!(
            crate::db::with_conn(|conn| crate::db::prefs_get(conn, SESSION_PREF_KEY))
                .expect("db open")
                .expect("prefs read")
                .is_none()
        );
        assert_eq!(
            ok(dispatch_with(&net, "bili_session", &json!({}))),
            json!({"status": "logged_out", "name": null})
        );
        assert_eq!(server.request_count(), 4);
    }

    #[test]
    fn qr_cancel_invalidates_pending_key_over_loopback() {
        let _guard = net_test_guard();
        let server = FakeServer::start(vec![json_response(
            r#"{"code":0,"data":{"url":"https://passport.bilibili.com/h5-app/passport/login/scan?qrcode_key=key123","qrcode_key":"key123"}}"#,
        )]);
        let net = net_for(&server);

        let started = ok(dispatch_with(&net, "bili_qr_start", &json!({})));
        let generation = started["generation"].as_u64().unwrap();
        assert_eq!(
            ok(dispatch_with(
                &net,
                "bili_qr_cancel",
                &json!({"generation": generation})
            )),
            json!(true)
        );

        let (error, code) = err_of(dispatch_with(
            &net,
            "bili_qr_poll",
            &json!({"generation": generation}),
        ));
        assert_eq!((error.as_str(), code), ("二维码请求已取消", "bili_data"));

        let next = generation + 1;
        let (error, code) = err_of(dispatch_with(
            &net,
            "bili_qr_poll",
            &json!({"generation": next}),
        ));
        assert_eq!((error.as_str(), code), ("二维码已失效", "bili_data"));
        assert_eq!(server.request_count(), 1, "两次轮询都应在发请求前失败");
    }

    #[test]
    fn profile_merges_nav_card_and_relation_over_loopback() {
        let _guard = net_test_guard();
        seed_session(TEST_COOKIE, "缓存昵称", 4242);
        let server = FakeServer::start(vec![
            json_response(
                r#"{"code":0,"data":{"isLogin":true,"uname":"新昵称","mid":4242,"face":"http://i0.hdslb.com/bfs/face/a.jpg","sign":"","level_info":{"current_level":5}}}"#,
            ),
            json_response(r#"{"code":0,"data":{"card":{"sign":"这是签名"}}}"#),
            json_response(r#"{"code":0,"data":{"following":12,"follower":34}}"#),
        ]);
        let net = net_for(&server);

        let profile = ok(dispatch_with(&net, "bili_profile", &json!({})));
        assert_eq!(
            profile,
            json!({
                "status": "success",
                "mid": 4242,
                "name": "新昵称",
                "avatar": "https://i0.hdslb.com/bfs/face/a.jpg",
                "sign": "这是签名",
                "level": 5,
                "following": 12,
                "follower": 34,
            })
        );

        let requests = server.requests();
        assert_eq!(requests.len(), 3);
        assert_eq!(
            request_line(&requests[0].0),
            "GET /x/web-interface/nav HTTP/1.1"
        );
        assert_eq!(
            request_line(&requests[1].0),
            "GET /x/web-interface/card?mid=4242 HTTP/1.1"
        );
        assert_eq!(
            request_line(&requests[2].0),
            "GET /x/relation/stat?vmid=4242 HTTP/1.1"
        );
        for (head, _) in &requests {
            assert_eq!(header(head, "cookie").unwrap(), TEST_COOKIE);
            assert_eq!(header(head, "referer").unwrap(), BILI_REFERER);
        }
    }

    #[test]
    fn session_logged_out_response_forgets_session() {
        let _guard = net_test_guard();
        seed_session(TEST_COOKIE, "缓存昵称", 4242);
        let server = FakeServer::start(vec![
            json_response(r#"{"code":-101,"data":{"isLogin":false}}"#),
            json_response(r#"{"code":-101,"data":{"isLogin":false}}"#),
        ]);
        let net = net_for(&server);

        assert_eq!(
            ok(dispatch_with(&net, "bili_session", &json!({}))),
            json!({"status": "logged_out", "name": null})
        );
        assert!(SESSION.lock().unwrap().cookie.is_none());

        // 会话已清：profile 直接回 logged_out，不再发请求
        let profile = ok(dispatch_with(&net, "bili_profile", &json!({})));
        assert_eq!(profile["status"], json!("logged_out"));
        assert_eq!(profile["mid"], Value::Null);
        assert_eq!(server.request_count(), 1);
    }

    #[test]
    fn session_keeps_cached_login_when_nav_is_unreachable() {
        let _guard = net_test_guard();
        seed_session(TEST_COOKIE, "缓存昵称", 4242);
        // 空脚本：服务器收下请求就直接断开，模拟断网 / B 站抖动
        let server = FakeServer::start(vec![]);
        let net = net_for(&server);

        assert_eq!(
            ok(dispatch_with(&net, "bili_session", &json!({}))),
            json!({"status": "success", "name": "缓存昵称"})
        );

        let profile = ok(dispatch_with(&net, "bili_profile", &json!({})));
        assert_eq!(profile["status"], json!("success"));
        assert_eq!(profile["mid"], json!(4242));
        assert_eq!(profile["name"], json!("缓存昵称"));
        assert_eq!(profile["sign"], Value::Null);
        assert_eq!(profile["following"], Value::Null);
        assert_eq!(server.request_count(), 4, "session 1 次 + profile 3 次");
        assert!(SESSION.lock().unwrap().cookie.is_some());
    }

    fn folders_page(start: u64, count: u64) -> Vec<u8> {
        let list: Vec<Value> = (start..start + count)
            .map(|id| {
                json!({
                    "id": id,
                    "title": format!("夹{id}"),
                    "media_count": id,
                    "cover": format!("https://i0.hdslb.com/{id}.jpg"),
                })
            })
            .collect();
        json_response(&json!({"code": 0, "data": {"list": list}}).to_string())
    }

    #[test]
    fn favorites_paginate_and_items_over_loopback() {
        let _guard = net_test_guard();
        seed_session(TEST_COOKIE, "测试用户", 4242);
        let server = FakeServer::start(vec![
            folders_page(1, 40),
            folders_page(41, 1),
            json_response(
                r#"{"code":0,"data":{"medias":[{"bvid":"BV1xx411c7mD","title":"视频","upper":{"name":"UP"},"duration":123,"cover":"https://i0.hdslb.com/c.jpg"}],"has_more":true,"info":{"media_count":9,"title":"夹","intro":"简介"}}}"#,
            ),
        ]);
        let net = net_for(&server);

        let folders = ok(dispatch_with(&net, "bili_favorites", &json!({})));
        let items = folders.as_array().unwrap();
        assert_eq!(items.len(), 41);
        assert_eq!(
            items[0],
            json!({"id": 1, "title": "夹1", "count": 1, "cover": "https://i0.hdslb.com/1.jpg"})
        );
        assert_eq!(items[40]["id"], json!(41));

        let page = ok(dispatch_with(
            &net,
            "bili_favorite_items",
            &json!({"folder": 17, "page": 2}),
        ));
        assert_eq!(
            page,
            json!({
                "items": [{"bvid": TEST_BVID, "title": "视频", "uploader": "UP", "duration": 123, "cover": "https://i0.hdslb.com/c.jpg"}],
                "hasMore": true,
                "count": 9,
                "title": "夹",
                "intro": "简介",
            })
        );

        let requests = server.requests();
        assert_eq!(requests.len(), 3);
        assert_eq!(
            request_line(&requests[0].0),
            "GET /x/v3/fav/folder/created/list?up_mid=4242&pn=1&ps=40 HTTP/1.1"
        );
        assert_eq!(
            request_line(&requests[1].0),
            "GET /x/v3/fav/folder/created/list?up_mid=4242&pn=2&ps=40 HTTP/1.1"
        );
        assert_eq!(
            request_line(&requests[2].0),
            "GET /x/v3/fav/resource/list?media_id=17&pn=2&ps=40 HTTP/1.1"
        );
        for (head, _) in &requests {
            assert_eq!(header(head, "cookie").unwrap(), TEST_COOKIE);
        }
    }

    #[test]
    fn fav_write_commands_post_forms_over_loopback() {
        let _guard = net_test_guard();
        seed_session(TEST_COOKIE, "测试用户", 4242);
        let folder_info = r#"{"code":0,"data":{"mid":4242,"id":7,"title":"旧夹","intro":"旧简介","attr":1,"cover":"https://i0.hdslb.com/cover.jpg"}}"#;
        let server = FakeServer::start(vec![
            json_response(r#"{"code":0,"data":{"id":99}}"#),
            json_response(r#"{"code":0}"#),
            json_response(folder_info),
            json_response(folder_info),
            json_response(r#"{"code":0}"#),
            json_response(r#"{"code":0,"data":{"aid":777}}"#),
            json_response(r#"{"code":0}"#),
            json_response(r#"{"code":0,"data":{"aid":777}}"#),
            json_response(
                r#"{"code":0,"data":{"count":2,"list":[{"id":7,"title":"旧夹","media_count":3,"fav_state":1},{"id":8,"title":"新夹","media_count":1,"fav_state":0}]}}"#,
            ),
        ]);
        let net = net_for(&server);

        // 新建：标题去空格、privacy → "1"
        let created = ok(dispatch_with(
            &net,
            "bili_fav_create",
            &json!({"title": " 新夹 ", "privacy": true}),
        ));
        assert_eq!(created, json!({"id": 99, "title": "新夹"}));

        // 删除
        assert_eq!(
            ok(dispatch_with(
                &net,
                "bili_fav_delete",
                &json!({"folder": 5})
            )),
            json!(true)
        );

        // 详情：归属校验通过后映射 attr 最低位
        let info = ok(dispatch_with(&net, "bili_fav_info", &json!({"folder": 7})));
        assert_eq!(
            info,
            json!({
                "id": 7,
                "title": "旧夹",
                "intro": "旧简介",
                "privacy": true,
                "cover": "https://i0.hdslb.com/cover.jpg",
            })
        );

        // 编辑：先读当前资料回填 cover，再 POST
        assert_eq!(
            ok(dispatch_with(
                &net,
                "bili_fav_edit",
                &json!({"folder": 7, "title": "新标题", "intro": "新简介", "privacy": false}),
            )),
            json!(true)
        );

        // 收藏 / 取消：先 view 拿 aid，再 deal
        assert_eq!(
            ok(dispatch_with(
                &net,
                "bili_fav_deal",
                &json!({"bvid": TEST_BVID, "add": [1, 2], "del": [3]}),
            )),
            json!(true)
        );

        // 归属：view 拿 aid → list-all
        let membership = ok(dispatch_with(
            &net,
            "bili_fav_membership",
            &json!({"bvid": TEST_BVID}),
        ));
        assert_eq!(
            membership,
            json!([
                {"id": 7, "title": "旧夹", "count": 3, "selected": true},
                {"id": 8, "title": "新夹", "count": 1, "selected": false},
            ])
        );

        let requests = server.requests();
        assert_eq!(requests.len(), 9);
        let targets: Vec<&str> = requests
            .iter()
            .map(|(head, _)| request_line(head))
            .collect();
        assert_eq!(
            targets,
            vec![
                "POST /x/v3/fav/folder/add HTTP/1.1",
                "POST /x/v3/fav/folder/del HTTP/1.1",
                "GET /x/v3/fav/folder/info?media_id=7 HTTP/1.1",
                "GET /x/v3/fav/folder/info?media_id=7 HTTP/1.1",
                "POST /x/v3/fav/folder/edit HTTP/1.1",
                "GET /x/web-interface/view?bvid=BV1xx411c7mD HTTP/1.1",
                "POST /x/v3/fav/resource/deal HTTP/1.1",
                "GET /x/web-interface/view?bvid=BV1xx411c7mD HTTP/1.1",
                "GET /x/v3/fav/folder/created/list-all?up_mid=4242&rid=777&type=2 HTTP/1.1",
            ]
        );
        for (head, _) in &requests {
            assert_eq!(header(head, "cookie").unwrap(), TEST_COOKIE);
            assert_eq!(header(head, "referer").unwrap(), BILI_REFERER);
            assert_eq!(header(head, "user-agent").unwrap(), APP_USER_AGENT);
        }

        // 三个写接口的表单体与纯逻辑表单构造逐字节一致
        let create_fields = fav_create_form("新夹", Some(true), TEST_COOKIE).unwrap();
        assert_eq!(request_body(&requests[0]), form_body(&create_fields));
        assert_eq!(
            request_body(&requests[1]),
            form_body(&fav_delete_form(5, TEST_COOKIE).unwrap())
        );
        assert_eq!(request_body(&requests[1]), "media_ids=5&csrf=csrf456");
        let edit_fields = fav_edit_form(
            7,
            "新标题",
            "新简介",
            false,
            "https://i0.hdslb.com/cover.jpg",
            TEST_COOKIE,
        )
        .unwrap();
        assert_eq!(request_body(&requests[4]), form_body(&edit_fields));
        let deal_fields = fav_deal_form(TEST_BVID, 777, &[1, 2], &[3], TEST_COOKIE).unwrap();
        assert_eq!(request_body(&requests[6]), form_body(&deal_fields));
        assert_eq!(
            request_body(&requests[6]),
            "rid=777&type=2&add_media_ids=1%2C2&del_media_ids=3&csrf=csrf456"
        );
        for index in [0usize, 1, 4, 6] {
            assert_eq!(
                header(&requests[index].0, "content-type").unwrap(),
                "application/x-www-form-urlencoded"
            );
        }
        assert!(requests[2].1.is_empty(), "读接口不带请求体");
    }

    #[test]
    fn search_view_resolve_and_subtitle_list_over_loopback() {
        let _guard = net_test_guard();
        seed_session(TEST_COOKIE, "测试用户", 4242);
        let server = FakeServer::start(vec![
            json_response(
                r#"{"code":0,"data":{"result":[{"bvid":"BV1xx411c7mD","title":"标题","author":"UP","duration":"3:14","pic":"http://i0.hdslb.com/p.jpg"}]}}"#,
            ),
            json_response(
                r#"{"code":0,"data":{"View":{"cid":123,"title":"标题","desc":"简介","duration":60,"videos":2,"pages":[{"part":"第一P"}]},"Tags":[{"tag_type":"bgm","tag_name":"发现《晴天》"}]}}"#,
            ),
            json_response(r#"{"code":0,"data":{"cid":123}}"#),
            json_response(
                r#"{"code":0,"data":{"dash":{"audio":[
                    {"id":30216,"bandwidth":64000,"codecs":"mp4a.40.2","baseUrl":"https://upos-sz-mirrorcos.bilivideo.com/b.m4s"},
                    {"id":30280,"bandwidth":192000,"codecs":"mp4a.40.2","baseUrl":"https://upos-sz-mirrorcos.bilivideo.com/a.m4s","backupUrl":["https://upos-sz-mirrorali.bilivideo.com/a.m4s","https://evil.example/a.m4s"]}
                ]}}}"#,
            ),
            json_response(
                r#"{"code":0,"data":{"subtitle":{"subtitles":[
                    {"lan":"zh-CN","lan_doc":"中文","type":1,"ai_type":0,"subtitle_url":"//i0.hdslb.com/bfs/subtitle/x.json"},
                    {"lan":"en-US","lan_doc":"English","type":0,"subtitle_url":"https://evil.example/x.json"}
                ]}}}"#,
            ),
        ]);
        let net = net_for(&server);

        // 搜索：签名 query 原样拼进 URL
        let query = search_query("晴天", MIXIN, 1702204169).unwrap();
        let results = ok(dispatch_with(&net, "bili_search", &json!({"query": query})));
        assert_eq!(
            results,
            json!([{
                "bvid": TEST_BVID,
                "title": "标题",
                "uploader": "UP",
                "duration": "3:14",
                "cover": "http://i0.hdslb.com/p.jpg",
            }])
        );

        // 视频详情
        let detail = ok(dispatch_with(
            &net,
            "bili_view_detail",
            &json!({"bvid": TEST_BVID}),
        ));
        assert_eq!(
            detail,
            json!({
                "cid": 123,
                "title": "标题",
                "part": "第一P",
                "desc": "简介",
                "duration": 60,
                "pages": 2,
                "bgm": "晴天",
            })
        );

        // 播放地址：view → playurl → 音轨按 AAC / 码率排序并过滤外链，再注册进本机代理
        let resolved = ok(dispatch_with(
            &net,
            "bili_resolve",
            &json!({"bvid": TEST_BVID}),
        ));
        assert_eq!(resolved["bvid"], json!(TEST_BVID));
        assert_eq!(resolved["cid"], json!(123));
        let renditions = resolved["renditions"].as_array().unwrap();
        assert_eq!(renditions.len(), 2);
        assert_eq!(renditions[0]["id"], json!(30280));
        assert_eq!(renditions[0]["bandwidth"], json!(192000));
        assert_eq!(renditions[1]["id"], json!(30216));
        assert_eq!(renditions[1]["bandwidth"], json!(64000));
        let port = crate::bili_audio::global()
            .local_port()
            .expect("resolve starts the local audio proxy");
        for (index, rendition) in renditions.iter().enumerate() {
            let urls = rendition["urls"].as_array().unwrap();
            assert_eq!(urls.len(), 1);
            let url = urls[0].as_str().unwrap();
            let prefix = format!("http://127.0.0.1:{port}/audio/{TEST_BVID}-123-");
            assert!(url.starts_with(&prefix), "{url}");
            assert!(url.ends_with(&format!("-{index}")), "{url}");
        }
        assert_eq!(crate::bili_audio::global().entries_count(), 2);
        assert_eq!(crate::bili_audio::global().groups_count(), 1);

        // 字幕列表（fetchBody:false 只列轨道，不碰 CDN）
        let sub_query = subtitle_query(TEST_BVID, 123, MIXIN, 1702204169).unwrap();
        let tracks = ok(dispatch_with(
            &net,
            "bili_subtitles",
            &json!({"query": sub_query, "fetchBody": false}),
        ));
        assert_eq!(
            tracks,
            json!([{
                "lan": "zh-CN",
                "lanDoc": "中文",
                "ai": true,
                "url": "https://i0.hdslb.com/bfs/subtitle/x.json",
            }])
        );

        let requests = server.requests();
        assert_eq!(requests.len(), 5);
        assert_eq!(
            request_line(&requests[0].0),
            format!("GET {SEARCH_PATH}?{query} HTTP/1.1")
        );
        assert_eq!(
            request_line(&requests[1].0),
            "GET /x/web-interface/view/detail?bvid=BV1xx411c7mD HTTP/1.1"
        );
        assert_eq!(
            request_line(&requests[2].0),
            "GET /x/web-interface/view?bvid=BV1xx411c7mD HTTP/1.1"
        );
        assert_eq!(
            request_line(&requests[3].0),
            "GET /x/player/playurl?bvid=BV1xx411c7mD&cid=123&fnval=16&fourk=1 HTTP/1.1"
        );
        assert_eq!(
            request_line(&requests[4].0),
            format!("GET {SUBTITLE_LIST_PATH}?{sub_query} HTTP/1.1")
        );
        for (head, _) in &requests {
            assert_eq!(header(head, "cookie").unwrap(), TEST_COOKIE);
            assert_eq!(header(head, "referer").unwrap(), BILI_REFERER);
        }
    }

    #[test]
    fn wbi_keys_fetch_over_loopback() {
        let _guard = net_test_guard();
        seed_session(TEST_COOKIE, "测试用户", 4242);
        let server = FakeServer::start(vec![json_response(
            r#"{"code":0,"data":{"wbi_img":{"img_url":"https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png","sub_url":"https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png"}}}"#,
        )]);
        let net = net_for(&server);
        let keys = ok(dispatch_with(&net, "bili_wbi_keys", &json!({})));
        assert_eq!(
            keys,
            json!({
                "image": "https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png",
                "sub": "https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png",
            })
        );
        let requests = server.requests();
        assert_eq!(requests.len(), 1);
        assert_eq!(
            request_line(&requests[0].0),
            "GET /x/web-interface/nav HTTP/1.1"
        );
        assert_eq!(header(&requests[0].0, "cookie").unwrap(), TEST_COOKIE);
    }

    #[test]
    fn upstream_business_errors_map_to_bili_data() {
        let _guard = net_test_guard();
        seed_session(TEST_COOKIE, "测试用户", 4242);
        let server = FakeServer::start(vec![
            json_response(r#"{"code":-400,"message":"bad search"}"#),
            json_response(
                r#"{"code":0,"data":{"mid":9999,"id":7,"title":"别人的","intro":"","attr":0,"cover":""}}"#,
            ),
            json_response(r#"{"code":-101}"#),
            http_response("500 Internal Server Error", &[], b""),
            http_response(
                "200 OK",
                &[("Content-Type", "application/json")],
                b"not json",
            ),
        ]);
        let net = net_for(&server);

        // 搜索业务码非 0 → 「B 站搜索失败：<code>」
        let query = search_query("晴天", MIXIN, 1702204169).unwrap();
        let (error, code) = err_of(dispatch_with(&net, "bili_search", &json!({"query": query})));
        assert_eq!((error.as_str(), code), ("B 站搜索失败：-400", "bili_data"));

        // 详情接口回了别人的收藏夹：归属校验拒绝
        let (error, code) = err_of(dispatch_with(&net, "bili_fav_info", &json!({"folder": 7})));
        assert_eq!(
            (error.as_str(), code),
            ("只能编辑自己的收藏夹", "bili_data")
        );

        // 写接口业务码非 0 → 带码话术
        let (error, code) = err_of(dispatch_with(
            &net,
            "bili_fav_delete",
            &json!({"folder": 5}),
        ));
        assert_eq!(
            (error.as_str(), code),
            ("删除收藏夹失败：-101", "bili_data")
        );

        // 传输层错误：非 2xx 与非法 JSON 各有话术
        let (error, code) = err_of(dispatch_with(
            &net,
            "bili_fav_delete",
            &json!({"folder": 5}),
        ));
        assert_eq!(
            (error.as_str(), code),
            ("B 站请求失败: HTTP 500 Internal Server Error", "bili_data")
        );
        let (error, code) = err_of(dispatch_with(
            &net,
            "bili_fav_delete",
            &json!({"folder": 5}),
        ));
        assert_eq!((error.as_str(), code), ("B 站响应格式错误", "bili_data"));
        assert_eq!(server.request_count(), 5);
    }

    #[test]
    fn ffi_entry_routes_network_methods() {
        let call = |request: &str| -> Value {
            let request = CString::new(request).unwrap();
            let ptr = crate::bilibili::zt_core_bili_invoke(request.as_ptr());
            serde_json::from_str(&take_string(ptr)).unwrap()
        };

        // 坏入参走完整 FFI 入口也应落在 bad_request，而不是「unknown method」
        let reply = call(r#"{"method":"bili_fav_create","args":{"title":" "}}"#);
        assert_eq!(
            reply,
            json!({
                "ok": false,
                "result": null,
                "error": "收藏夹名称需为 1~20 个字",
                "code": "bad_request",
            })
        );
        let reply = call(r#"{"method":"bili_favorite_items","args":{"folder":1,"page":0}}"#);
        assert_eq!(reply["code"], json!("bad_request"));
        assert_eq!(reply["error"], json!("收藏夹参数无效"));
        // 未知方法仍是原话术
        let reply = call(r#"{"method":"bvid_does_not_exist","args":{}}"#);
        assert_eq!(
            reply["error"],
            json!("unknown method \"bvid_does_not_exist\"")
        );
    }
}
