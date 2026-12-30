//! WebDAV 曲库扫描与音频缓存，从 `src-tauri/src/webdav.rs` 的两个命令搬迁而来。
//!
//! PROPFIND 解析、origin 校验、扩展名白名单、缓存文件名与 LRU 清理逐条照搬原实现，
//! 连 `DefaultHasher` 生成的 `webdav:{:016x}` 曲目 id 与 `{hash}.{ext}` 缓存名都保持一致
//! ——Tauri 版落下的缓存文件、以及已持久化的曲目 id，在实验壳里仍然对得上。
//!
//! 与 Tauri 版的差异只有三处，都在最外层：
//!
//! 1. 命令入参改成一段 C 字符串 JSON，回包统一是 `{ "ok": …, "error": … }` 信封；
//! 2. 缓存目录不再取自 `app.path().app_cache_dir()`，改由调用方在 `cacheDir` 里给
//!    （Dart 侧用 path_provider 取），Rust 仍在其下建 `webdav-audio` 子目录；
//! 3. 下载进度事件 `webdav-audio-progress` 没有迁过来：C ABI 是一次性同步返回，没有事件
//!    通道。回包里的 `cached` / `size` 只能替代「下没下过 / 多大」，要进度条得再加一个
//!    回调式导出（原版是 250ms / 1MB 节流后 emit）。
//!
//! # C ABI 协议
//!
//! 两个导出都收一段 UTF-8 JSON（字段名 camelCase，与原命令入参同名），返回新分配的 JSON
//! C 字符串，用完交给 [`crate::zt_core_string_free`] 释放。
//! ```json
//! // zt_core_webdav_list_audio：baseUrl / cacheDir 用不到，给了也忽略
//! { "url": "https://dav.example.com/music/", "username": "u", "password": "p" }
//! // → 成功（tracks 上限 500 条，字段与原 WebDavTrack 一致）
//! { "ok": true,
//!   "tracks": [ { "id": "webdav:0f1e2d3c4b5a6978", "name": "夜曲.flac",
//!                 "url": "https://dav.example.com/music/%E5%A4%9C%E6%9B%B2.flac",
//!                 "fileSize": 123, "mime": "audio/flac",
//!                 "lastModified": "Mon, 01 Dec 2025 10:00:00 GMT" } ],
//!   "error": null }
//! // → 失败
//! { "ok": false, "tracks": [], "error": "WebDAV scan failed: 401 Unauthorized" }
//!
//! // zt_core_webdav_cache_audio：baseUrl 必填（就是扫描时那个 url），cacheDir 必填
//! { "url": "<曲目的 url>", "baseUrl": "https://dav.example.com/music/",
//!   "username": "u", "password": "p", "cacheDir": "C:/Users/me/AppData/Local/zt" }
//! // → 成功（path/mime 与原 WebDavCachedAudio 一致，cached/size 是本次新增）
//! { "ok": true, "path": "C:/Users/me/AppData/Local/zt/webdav-audio/0f1e….flac",
//!   "mime": "audio/flac", "cached": false, "size": 123, "error": null }
//! // → 失败
//! { "ok": false, "path": null, "mime": null, "cached": false, "size": 0, "error": "…" }
//! ```
//!
//! 失败时字段也全在（`tracks` 是空数组、`path`/`mime` 是 null），Dart 侧只走一条取值路径。
//! 空指针、非法 UTF-8、非法 JSON、URL/origin 校验失败、文件系统错误、网络错误与内部 panic
//! 都不外溢，一律是 `{"ok":false,…}`。
//!
//! 阻塞语义：`list_audio` 受共享 client 的 15s 超时约束，`cache_audio` 单次下载上限是
//! `WEBDAV_DOWNLOAD_TIMEOUT_SECS`（600s）。两者都在调用线程上 `block_on`，Dart 侧务必放进
//! worker isolate（`Isolate.run`）里调，别在 UI isolate 上直接调。

use std::collections::hash_map::DefaultHasher;
use std::ffi::{c_char, CStr};
use std::fs::{self, OpenOptions};
use std::hash::{Hash, Hasher};
use std::io::Write;
use std::panic::AssertUnwindSafe;
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use reqwest::header::{CONTENT_LENGTH, CONTENT_TYPE, USER_AGENT};
use reqwest::{Method, RequestBuilder, Url};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::api::{client, into_c_string, runtime, APP_USER_AGENT};

const PROPFIND_BODY: &str = r#"<?xml version="1.0" encoding="utf-8" ?>
<D:propfind xmlns:D="DAV:">
  <D:prop>
    <D:displayname/>
    <D:getcontentlength/>
    <D:getlastmodified/>
    <D:getcontenttype/>
    <D:resourcetype/>
  </D:prop>
</D:propfind>"#;

const AUDIO_EXTENSIONS: &[&str] = &["aac", "flac", "m4a", "mp3", "oga", "ogg", "opus", "wav"];
const MAX_TRACKS: usize = 500;
const MAX_AUDIO_BYTES: u64 = 1024 * 1024 * 1024;
const MAX_CACHE_BYTES: u64 = 3 * 1024 * 1024 * 1024;
// PROPFIND 响应是整份读进内存的，超大目录会把内存顶爆。8 MB 约合 8 万条曲目，远超 MAX_TRACKS。
const MAX_PROPFIND_BYTES: u64 = 8 * 1024 * 1024;
// 下载中途被杀会留下 .part 临时文件，它们不参与配额、只能按时间清。
// 下载超时是 600s，一小时内不动，避免删掉正在写的文件。
const STALE_PART_AGE: Duration = Duration::from_secs(3600);
// 音频下载的按请求总超时：共享 client 的 15s 是给 API 信号的，大文件必须放宽（覆盖 body 读取全程）
const WEBDAV_DOWNLOAD_TIMEOUT_SECS: u64 = 600;

/// 缓存子目录名，与原版 `app_cache_dir().join("webdav-audio")` 一致。
///
/// 一定要挂在调用方给的 `cacheDir` 下面而不是直接用它：[`prune_cache`] 会按 LRU 删掉目录里
/// 超配额的文件，指到别人也在写的目录上等于替别人删东西。
const CACHE_DIR_NAME: &str = "webdav-audio";

/// runtime / client 建不起来时给调用方的话术，与 [`crate::api`] 同措辞。
const RUNTIME_UNAVAILABLE: &str =
    "WebDAV runtime unavailable: failed to start tokio or http client";

/// 原 `WebDavRequest` 的 JSON 形态（camelCase），多一个 `cacheDir` 顶替 Tauri 的
/// `app_cache_dir()`。蛇形别名一并接受，免得 Dart 侧写错一个键就静默丢掉字段。
#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WebDavRequest {
    /// list 时是要扫描的目录，cache 时是曲目文件地址。
    pub url: String,
    /// 仅 cache 用：扫描时的目录地址，用来把下载钉死在同一个 origin。
    #[serde(default, alias = "base_url")]
    pub base_url: Option<String>,
    #[serde(default)]
    pub username: Option<String>,
    #[serde(default)]
    pub password: Option<String>,
    /// 仅 cache 用：宿主给的缓存根目录（Dart 侧 path_provider）。
    #[serde(default, alias = "cache_dir")]
    pub cache_dir: Option<String>,
}

/// 原 `WebDavTrack`，字段与序列化形状（camelCase）不变。
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WebDavTrack {
    pub id: String,
    pub name: String,
    pub url: String,
    pub file_size: u64,
    pub mime: String,
    pub last_modified: String,
}

/// 原 `WebDavCachedAudio`（`path` / `mime`）加上两个新增字段：`cached` 表示这次是命中缓存
/// 还是真下了一遍，`size` 是文件字节数——进度事件没迁过来，这两个是留给界面的最小信息。
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WebDavCachedAudio {
    pub path: String,
    pub mime: String,
    pub cached: bool,
    pub size: u64,
}

/// PROPFIND 扫描一层目录，返回音频条目（上限 [`MAX_TRACKS`]）。
///
/// 校验顺序与原版一致：先 URL 合法性/scheme，再发请求，再按 Content-Length 与分块累加
/// 双重封顶读响应体。
pub fn list_audio(request: &WebDavRequest) -> Result<Vec<WebDavTrack>, String> {
    let base_url = validate_webdav_url(&request.url)?;
    let (Some(runtime), Some(client)) = (runtime(), client()) else {
        return Err(RUNTIME_UNAVAILABLE.to_string());
    };
    let builder = propfind_request(client, &base_url, request)?;

    runtime.block_on(async move {
        let mut response = builder
            .send()
            .await
            .map_err(|error| format!("WebDAV request failed: {error}"))?;
        let status = response.status();
        if !status.is_success() {
            return Err(format!("WebDAV scan failed: {status}"));
        }
        if response
            .headers()
            .get(CONTENT_LENGTH)
            .and_then(|value| value.to_str().ok())
            .and_then(|value| value.parse::<u64>().ok())
            .is_some_and(|length| length > MAX_PROPFIND_BYTES)
        {
            return Err(listing_too_large());
        }
        // 不用 response.text()：它没有大小上限。分块累加并封顶，
        // 也顺便避免按块做 UTF-8 转换把多字节字符切断。
        let mut bytes: Vec<u8> = Vec::new();
        while let Some(chunk) = response
            .chunk()
            .await
            .map_err(|error| format!("WebDAV response read failed: {error}"))?
        {
            if bytes.len() as u64 + chunk.len() as u64 > MAX_PROPFIND_BYTES {
                return Err(listing_too_large());
            }
            bytes.extend_from_slice(&chunk);
        }
        let xml = String::from_utf8_lossy(&bytes);
        Ok(parse_webdav_tracks(&xml, &base_url))
    })
}

/// 把一首曲目下载到本地缓存并返回路径；命中缓存时直接复用（并刷新 mtime）。
///
/// 三道 origin 校验缺一不可：`baseUrl` 必填 → 曲目 url 与 baseUrl 同 origin → 跟完重定向后
/// 再比一次，避免服务端把带着 Basic 凭据的请求引到别的机器上。
pub fn cache_audio(request: &WebDavRequest) -> Result<WebDavCachedAudio, String> {
    let base = request
        .base_url
        .as_deref()
        .ok_or_else(|| "WebDAV base URL is required; please rescan the library".to_string())?;
    let url = validate_download_url(&request.url, base)?;
    let base_origin = validate_webdav_url(base)?.origin();
    let cache_dir = cache_root(request)?;
    fs::create_dir_all(&cache_dir)
        .map_err(|error| format!("Cannot create WebDAV cache: {error}"))?;

    let extension = extension_from_url(&url);
    let cache_key = cache_file_name(url.as_str(), extension);
    let path = cache_dir.join(&cache_key);
    if let Some(size) = cached_size(&path) {
        touch_cache_file(&path);
        let _ = prune_cache(&cache_dir, MAX_CACHE_BYTES, Some(&path));
        return Ok(WebDavCachedAudio {
            path: path.to_string_lossy().to_string(),
            mime: mime_from_extension(extension).to_string(),
            cached: true,
            size,
        });
    }
    // 0 字节的残留（上次写失败/被杀）要清掉，否则 rename 时撞上它
    if path.exists() {
        let _ = fs::remove_file(&path);
    }

    let (Some(runtime), Some(client)) = (runtime(), client()) else {
        return Err(RUNTIME_UNAVAILABLE.to_string());
    };
    let builder = download_request(client, &url, request);
    // async 块里要用 cache_dir 拼临时文件、用 target 做 rename，外面还要留着原值收尾
    let temp_dir = cache_dir.clone();
    let target = path.clone();
    let key = cache_key.clone();

    let (mime, size) = runtime.block_on(async move {
        let mut response = builder
            .send()
            .await
            .map_err(|error| format!("WebDAV audio request failed: {error}"))?;
        if response.url().origin() != base_origin {
            return Err("WebDAV audio redirect changed the configured origin".to_string());
        }
        let status = response.status();
        if !status.is_success() {
            return Err(format!("WebDAV audio request failed: {status}"));
        }

        let content_length = response
            .headers()
            .get(CONTENT_LENGTH)
            .and_then(|value| value.to_str().ok())
            .and_then(|value| value.parse::<u64>().ok())
            .unwrap_or(0);
        if content_length > MAX_AUDIO_BYTES {
            return Err("WebDAV audio is larger than 1 GB".to_string());
        }

        let mime = response
            .headers()
            .get(CONTENT_TYPE)
            .and_then(|value| value.to_str().ok())
            .unwrap_or("audio/mpeg")
            .split(';')
            .next()
            .unwrap_or("audio/mpeg")
            .to_string();
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_nanos();
        let temp_path = temp_dir.join(format!("{key}.{nonce}.part"));
        let mut file = OpenOptions::new()
            .create_new(true)
            .write(true)
            .open(&temp_path)
            .map_err(|error| format!("Cannot create WebDAV cache file: {error}"))?;

        // 原版在这里按 250ms / 1MB 节流 emit 进度事件；C ABI 没有事件通道，见模块注释。
        let written: Result<u64, String> = async {
            let mut downloaded = 0_u64;
            while let Some(chunk) = response
                .chunk()
                .await
                .map_err(|error| format!("WebDAV audio download failed: {error}"))?
            {
                downloaded = downloaded
                    .checked_add(chunk.len() as u64)
                    .ok_or_else(|| "WebDAV audio is too large".to_string())?;
                if downloaded > MAX_AUDIO_BYTES {
                    return Err("WebDAV audio is larger than 1 GB".to_string());
                }
                file.write_all(&chunk)
                    .map_err(|error| format!("Cannot write WebDAV cache: {error}"))?;
            }
            if downloaded == 0 {
                return Err("WebDAV audio response is empty".to_string());
            }
            file.sync_all()
                .map_err(|error| format!("Cannot flush WebDAV cache: {error}"))?;
            Ok(downloaded)
        }
        .await;
        drop(file);
        let size = match written {
            Ok(size) => size,
            Err(error) => {
                let _ = fs::remove_file(&temp_path);
                return Err(error);
            }
        };

        if let Err(error) = fs::rename(&temp_path, &target) {
            // 并发下载同一首时 rename 会撞上别人已经写好的文件：目标非空就认它，
            // 只清掉自己那份临时文件。
            if target.metadata().is_ok_and(|metadata| metadata.len() > 0) {
                let _ = fs::remove_file(&temp_path);
            } else {
                let _ = fs::remove_file(&temp_path);
                return Err(format!("Cannot finalize WebDAV cache: {error}"));
            }
        }
        Ok((mime, size))
    })?;

    touch_cache_file(&path);
    let _ = prune_cache(&cache_dir, MAX_CACHE_BYTES, Some(&path));

    Ok(WebDavCachedAudio {
        path: path.to_string_lossy().to_string(),
        mime,
        cached: false,
        size,
    })
}

fn validate_download_url(remote: &str, base: &str) -> Result<Url, String> {
    let remote_url = validate_webdav_url(remote)?;
    let base_url = validate_webdav_url(base)?;
    if remote_url.origin() != base_url.origin() {
        return Err("WebDAV audio origin does not match the configured server".to_string());
    }
    Ok(remote_url)
}

/// 只收 http/https：`file://` 会被拿去读本地文件，`ftp://` 之类 reqwest 也不支持。
fn validate_webdav_url(raw: &str) -> Result<Url, String> {
    let url = Url::parse(raw.trim()).map_err(|error| format!("Invalid WebDAV url: {error}"))?;
    match url.scheme() {
        "http" | "https" => Ok(url),
        scheme => Err(format!("Unsupported WebDAV scheme: {scheme}")),
    }
}

fn cache_root(request: &WebDavRequest) -> Result<PathBuf, String> {
    let dir = request
        .cache_dir
        .as_deref()
        .map(str::trim)
        .filter(|dir| !dir.is_empty())
        .ok_or_else(|| {
            "WebDAV cacheDir is required; pass the host app cache directory".to_string()
        })?;
    Ok(PathBuf::from(dir).join(CACHE_DIR_NAME))
}

fn listing_too_large() -> String {
    format!(
        "WebDAV listing is larger than {} MB; try a narrower folder",
        MAX_PROPFIND_BYTES / 1024 / 1024
    )
}

/// 用户名非空才挂 Basic 认证（原版 `.filter(|value| !value.is_empty())` 的语义）：
/// 匿名服务器上多发一个 `Authorization` 头，部分服务端会直接 401。
fn apply_auth(builder: RequestBuilder, request: &WebDavRequest) -> RequestBuilder {
    match request
        .username
        .as_deref()
        .filter(|value| !value.is_empty())
    {
        Some(username) => builder.basic_auth(username, request.password.as_deref()),
        None => builder,
    }
}

/// PROPFIND 请求的完整形状（方法 / Depth / Content-Type / UA / 认证），拆出来是为了单测
/// 能断言头而不必发请求。
fn propfind_request(
    client: &reqwest::Client,
    base_url: &Url,
    request: &WebDavRequest,
) -> Result<RequestBuilder, String> {
    let method = Method::from_bytes(b"PROPFIND").map_err(|error| error.to_string())?;
    Ok(apply_auth(
        client
            .request(method, base_url.clone())
            .header(USER_AGENT, APP_USER_AGENT)
            .header("Depth", "1")
            .header(CONTENT_TYPE, "application/xml; charset=utf-8")
            .body(PROPFIND_BODY),
        request,
    ))
}

/// 下载请求：在共享 client 的 15s 之上按请求放宽到 600s（覆盖整个 body 读取过程）。
fn download_request(
    client: &reqwest::Client,
    url: &Url,
    request: &WebDavRequest,
) -> RequestBuilder {
    apply_auth(
        client
            .get(url.clone())
            .timeout(Duration::from_secs(WEBDAV_DOWNLOAD_TIMEOUT_SECS))
            .header(USER_AGENT, APP_USER_AGENT),
        request,
    )
}

/// 命中缓存的判据与原版一致：普通文件且非空（0 字节多半是上次写失败的残留）。
fn cached_size(path: &Path) -> Option<u64> {
    let metadata = path.metadata().ok()?;
    if metadata.is_file() && metadata.len() > 0 {
        Some(metadata.len())
    } else {
        None
    }
}

fn touch_cache_file(path: &Path) {
    if let Ok(file) = OpenOptions::new().write(true).open(path) {
        let _ = file.set_modified(SystemTime::now());
    }
}

/// 按 mtime 从旧到新删到配额以内；`protected` 是刚写好的那个文件，不能删自己。
fn prune_cache(cache_dir: &Path, max_bytes: u64, protected: Option<&Path>) -> Result<(), String> {
    let now = SystemTime::now();
    let mut entries: Vec<(PathBuf, u64, SystemTime)> = fs::read_dir(cache_dir)
        .map_err(|error| format!("Cannot read WebDAV cache: {error}"))?
        .filter_map(Result::ok)
        .filter_map(|entry| {
            let path = entry.path();
            let metadata = entry.metadata().ok()?;
            if !metadata.is_file() {
                return None;
            }
            let modified = metadata.modified().unwrap_or(UNIX_EPOCH);
            if path.extension().and_then(|value| value.to_str()) == Some("part") {
                // .part 是下载中途留下的临时文件，不计入配额，只能按时间清掉，
                // 否则进程被杀一次就永久堆一份。
                if now.duration_since(modified).unwrap_or_default() > STALE_PART_AGE {
                    let _ = fs::remove_file(&path);
                }
                return None;
            }
            Some((path, metadata.len(), modified))
        })
        .collect();
    let mut total = entries.iter().map(|(_, size, _)| size).sum::<u64>();
    entries.sort_by_key(|(_, _, modified)| *modified);
    for (path, size, _) in entries {
        if total <= max_bytes {
            break;
        }
        if protected.is_some_and(|value| value == path.as_path()) {
            continue;
        }
        if fs::remove_file(&path).is_ok() {
            total = total.saturating_sub(size);
        }
    }
    Ok(())
}

// ==== PROPFIND XML 解析（手写扫描，与原版逐字一致）====

pub fn parse_webdav_tracks(xml: &str, base_url: &Url) -> Vec<WebDavTrack> {
    split_response_blocks(xml)
        .into_iter()
        .filter_map(|block| track_from_block(block, base_url))
        .take(MAX_TRACKS)
        .collect()
}

/// 找结束标签 `</xxx:response>` 里那个 `>` 的位置（相对 `tail`）。
///
/// 不能写死 `</d:response>`：命名空间前缀由服务端决定（`</ns0:response>` 同样合法），
/// 闭合标签的 `>` 前也允许空白。写死会让第一个不匹配的块直接 break 掉整份列表，
/// 表现为「扫出来的曲目凭空少一截」而且不报错。
/// `rest` 紧跟 `<` 或 `</` 之后，判断元素名是不是 `response`。
/// 前缀由服务端决定（`d:` / `ns0:` / `dav:` 都合法），不能写死。
fn is_response_name(rest: &str) -> bool {
    let name_end = match rest.find(|c: char| c == '>' || c == '/' || c.is_whitespace()) {
        Some(index) => index,
        None => return false,
    };
    let name = &rest[..name_end];
    name == "response" || name.ends_with(":response")
}

fn find_response_close(tail: &str) -> Option<usize> {
    let mut search = 0;
    while let Some(relative) = tail[search..].find("</") {
        let at = search + relative;
        if is_response_name(&tail[at + 2..]) {
            return tail[at..].find('>').map(|gt| at + gt);
        }
        search = at + 2;
    }
    None
}

/// 切出每个 `<x:response>…</x:response>` 块。
///
/// 用小写副本找标签位置、再拿位置去切原文：`to_ascii_lowercase` 只动 ASCII 字节，
/// 长度不变，所以两套下标是对齐的（多字节字符不受影响）。
fn split_response_blocks(xml: &str) -> Vec<&str> {
    let lower = xml.to_ascii_lowercase();
    let mut blocks = Vec::new();
    let mut start = 0;
    while let Some(relative) = lower[start..].find('<') {
        let open = start + relative;
        let tail = &lower[open..];
        if !is_response_name(&tail[1..]) {
            start = open + 1;
            continue;
        }
        match find_response_close(tail) {
            Some(close) => {
                let end = open + close + 1;
                blocks.push(&xml[open..end]);
                start = end;
            }
            None => break,
        }
    }
    blocks
}

fn track_from_block(block: &str, base_url: &Url) -> Option<WebDavTrack> {
    let href = tag_value(block, "href")?;
    let url = base_url.join(&decode_xml(&href)).ok()?;
    // href 可以是绝对 URL，此时 Url::join 会整体替换 base。必须把 origin 钉死：
    // 否则被攻陷的 server 只需回一个 <href>http://内网地址/x.mp3</href>，
    // 该地址就会被持久化成曲目，之后 cache_audio 会带着用户的 Basic 凭据去抓它。
    if url.origin() != base_url.origin() {
        return None;
    }
    if url.as_str().trim_end_matches('/') == base_url.as_str().trim_end_matches('/') {
        return None;
    }
    if url.path().ends_with('/') || !is_audio_url(&url) {
        return None;
    }

    let display = tag_value(block, "displayname")
        .map(|value| decode_xml(&value))
        .filter(|value| !value.trim().is_empty())
        .unwrap_or_else(|| file_name_from_url(&url));
    let size = tag_value(block, "getcontentlength")
        .and_then(|value| value.trim().parse::<u64>().ok())
        .unwrap_or(0);
    let mime = tag_value(block, "getcontenttype").unwrap_or_default();
    let last_modified = tag_value(block, "getlastmodified").unwrap_or_default();

    Some(WebDavTrack {
        id: format!("webdav:{:016x}", hash_text(url.as_str())),
        name: display,
        url: url.to_string(),
        file_size: size,
        mime,
        last_modified,
    })
}

/// 取 `<*:local_name>` 的文本。前缀不确定，所以按 `:name>` 找、再退回 `<name>`；
/// 值一律按原文（未解码）返回，实体解码交给调用方按需做。
fn tag_value(block: &str, local_name: &str) -> Option<String> {
    let lower = block.to_ascii_lowercase();
    let needle = format!(":{local_name}>");
    let fallback = format!("<{local_name}>");
    let start = lower
        .find(&needle)
        .map(|pos| pos + needle.len())
        .or_else(|| lower.find(&fallback).map(|pos| pos + fallback.len()))?;
    let end_tag = "</";
    let end = lower[start..].find(end_tag).map(|pos| start + pos)?;
    Some(block[start..end].trim().to_string())
}

fn is_audio_url(url: &Url) -> bool {
    AUDIO_EXTENSIONS.iter().any(|ext| {
        url.path()
            .to_ascii_lowercase()
            .ends_with(&format!(".{ext}"))
    })
}

fn file_name_from_url(url: &Url) -> String {
    url.path_segments()
        .and_then(|segments| segments.last())
        .map(percent_decode)
        .filter(|name| !name.is_empty())
        .unwrap_or_else(|| "WebDAV 音乐".to_string())
}

fn extension_from_url(url: &Url) -> &str {
    AUDIO_EXTENSIONS
        .iter()
        .copied()
        .find(|ext| {
            url.path()
                .to_ascii_lowercase()
                .ends_with(&format!(".{ext}"))
        })
        .unwrap_or("mp3")
}

fn mime_from_extension(extension: &str) -> &str {
    match extension {
        "aac" => "audio/aac",
        "flac" => "audio/flac",
        "m4a" => "audio/mp4",
        "oga" | "ogg" | "opus" => "audio/ogg",
        "wav" => "audio/wav",
        _ => "audio/mpeg",
    }
}

fn cache_file_name(input: &str, ext: &str) -> String {
    format!("{:016x}.{ext}", hash_text(input))
}

/// 曲目 id 与缓存文件名共用这个哈希。`DefaultHasher` 不保证跨 Rust 版本稳定，
/// 原版就是这个取舍（缓存名变了顶多重新下一次），迁移时保持不变以免两边对不上。
fn hash_text(input: &str) -> u64 {
    let mut hasher = DefaultHasher::new();
    input.hash(&mut hasher);
    hasher.finish()
}

fn decode_xml(input: &str) -> String {
    input
        .replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&apos;", "'")
}

/// 手写百分号解码：只为把 href 里的文件名还原成能显示的样子，
/// 非法转义（`%zz`、结尾的 `%4`）原样保留而不是报错。
fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        if bytes[index] == b'%' && index + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[index + 1..index + 3]) {
                if let Ok(value) = u8::from_str_radix(hex, 16) {
                    out.push(value);
                    index += 3;
                    continue;
                }
            }
        }
        out.push(bytes[index]);
        index += 1;
    }
    String::from_utf8_lossy(&out).to_string()
}

// ==== C ABI ====

/// 连兜底 JSON 都拼不出来时的最后一级返回，必须是合法 JSON 且不含 NUL。
const LIST_FALLBACK_JSON: &str = r#"{"ok":false,"tracks":[],"error":"zt_core internal error"}"#;
const CACHE_FALLBACK_JSON: &str = r#"{"ok":false,"path":null,"mime":null,"cached":false,"size":0,"error":"zt_core internal error"}"#;

fn list_ok(tracks: &[WebDavTrack]) -> String {
    json!({ "ok": true, "tracks": tracks, "error": Value::Null }).to_string()
}

fn list_error(message: &str) -> String {
    json!({ "ok": false, "tracks": [], "error": message }).to_string()
}

fn cache_ok(audio: &WebDavCachedAudio) -> String {
    json!({
        "ok": true,
        "path": audio.path,
        "mime": audio.mime,
        "cached": audio.cached,
        "size": audio.size,
        "error": Value::Null,
    })
    .to_string()
}

fn cache_error(message: &str) -> String {
    json!({
        "ok": false,
        "path": Value::Null,
        "mime": Value::Null,
        "cached": false,
        "size": 0,
        "error": message,
    })
    .to_string()
}

/// `Ok(&str)` 或一段错误文本（空指针 / 非法 UTF-8）。
fn request_text<'a>(ptr: *const c_char) -> Result<&'a str, String> {
    if ptr.is_null() {
        return Err("request_json is a null pointer".to_string());
    }
    // SAFETY: 调用方保证传入以 NUL 结尾的合法 C 字符串，且在本函数返回前保持有效。
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map_err(|_| "request_json is not valid UTF-8".to_string())
}

/// 包住一个 FFI 调用：内部错误转 JSON，panic 兜住不外溢（外溢会直接带走宿主进程）。
fn guarded(build: impl FnOnce() -> String, fallback: &str) -> *mut c_char {
    let text = match std::panic::catch_unwind(AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => fallback.to_string(),
    };
    into_c_string(text)
}

/// 解析入参 JSON 后跑 `build`，两个导出共用同一段兜底逻辑。
fn with_request(
    request_json: *const c_char,
    fail: fn(&str) -> String,
    build: impl FnOnce(&WebDavRequest) -> String,
) -> String {
    let raw = match request_text(request_json) {
        Ok(raw) => raw,
        Err(error) => return fail(&error),
    };
    match serde_json::from_str::<WebDavRequest>(raw) {
        Ok(request) => build(&request),
        Err(error) => fail(&format!("Invalid request JSON: {error}")),
    }
}

/// WebDAV 目录扫描。入参/出参见模块注释的协议，返回的 C 字符串用完必须交给
/// [`crate::zt_core_string_free`]。当前线程会一直等到 PROPFIND 结束（上限 15s）。
#[no_mangle]
pub extern "C" fn zt_core_webdav_list_audio(request_json: *const c_char) -> *mut c_char {
    guarded(
        || {
            with_request(request_json, list_error, |request| {
                match list_audio(request) {
                    Ok(tracks) => list_ok(&tracks),
                    Err(error) => list_error(&error),
                }
            })
        },
        LIST_FALLBACK_JSON,
    )
}

/// WebDAV 音频下载/命中缓存。当前线程会一直等到下载结束（上限 600s），Dart 侧务必放到
/// worker isolate 里调。返回的 C 字符串用完必须交给 [`crate::zt_core_string_free`]。
#[no_mangle]
pub extern "C" fn zt_core_webdav_cache_audio(request_json: *const c_char) -> *mut c_char {
    guarded(
        || {
            with_request(request_json, cache_error, |request| {
                match cache_audio(request) {
                    Ok(audio) => cache_ok(&audio),
                    Err(error) => cache_error(&error),
                }
            })
        },
        CACHE_FALLBACK_JSON,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use reqwest::header::AUTHORIZATION;
    use std::ffi::CString;

    fn url(raw: &str) -> Url {
        Url::parse(raw).expect("test url")
    }

    /// 扫描用的基准目录（带尾斜杠，前端存下来的就是这个形状）。
    fn base() -> Url {
        url("https://dav.example.com/music/")
    }

    fn parse(raw: &str) -> WebDavRequest {
        serde_json::from_str(raw).expect("test request parses")
    }

    fn c(text: &str) -> CString {
        CString::new(text).unwrap()
    }

    fn temp_dir(tag: &str) -> PathBuf {
        let nonce = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = std::env::temp_dir().join(format!(
            "zt-core-webdav-{tag}-{}-{nonce}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    /// 解析一条 JSON 回包并释放指针。
    fn reply(ptr: *mut c_char) -> Value {
        assert!(!ptr.is_null(), "导出函数永远要回一个可解析的 JSON 串");
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        serde_json::from_str(&text)
            .unwrap_or_else(|error| panic!("ffi reply is not json ({error}): {text}"))
    }

    // ==== XML 解析 ====

    #[test]
    fn parses_audio_files_from_namespaced_propfind() {
        let xml = r#"
          <D:multistatus xmlns:D="DAV:">
            <D:response><D:href>/music/</D:href></D:response>
            <D:response>
              <D:href>/music/%E6%B5%8B%E8%AF%95.mp3</D:href>
              <D:propstat><D:prop>
                <D:displayname>测试.mp3</D:displayname>
                <D:getcontentlength>42</D:getcontentlength>
                <D:getcontenttype>audio/mpeg</D:getcontenttype>
              </D:prop></D:propstat>
            </D:response>
            <D:response><D:href>/music/readme.txt</D:href></D:response>
          </D:multistatus>
        "#;

        let tracks = parse_webdav_tracks(xml, &base());
        assert_eq!(tracks.len(), 1);
        assert_eq!(tracks[0].name, "测试.mp3");
        assert_eq!(tracks[0].file_size, 42);
        assert_eq!(tracks[0].mime, "audio/mpeg");
    }

    #[test]
    fn splits_response_blocks_with_other_namespace_prefixes_and_spacing() {
        // 服务端可能用别的前缀，也可能在闭合标签的 `>` 前留空白；写死 `</d:response>`
        // 会让第一个不匹配的块 break 掉整份列表，曲目凭空少一截
        let xml = r#"
          <ns0:multistatus xmlns:ns0="DAV:">
            <ns0:response><ns0:href>/music/a.mp3</ns0:href></ns0:response >
            <ns0:response><ns0:href>/music/b.mp3</ns0:href></ns0:response>
            <response><href>/music/c.mp3</href></response>
          </ns0:multistatus>
        "#;

        let tracks = parse_webdav_tracks(xml, &base());
        assert_eq!(
            tracks.iter().map(|t| t.name.as_str()).collect::<Vec<_>>(),
            vec!["a.mp3", "b.mp3", "c.mp3"]
        );
    }

    #[test]
    fn keeps_every_documented_field_of_a_track() {
        let xml = r#"<D:multistatus><D:response>
              <D:href>/music/%E5%A4%9C%E6%9B%B2.flac</D:href>
              <D:propstat><D:prop>
                <D:getcontentlength> 4096 </D:getcontentlength>
                <D:getcontenttype>audio/flac</D:getcontenttype>
                <D:getlastmodified>Mon, 01 Dec 2025 10:00:00 GMT</D:getlastmodified>
              </D:prop></D:propstat>
            </D:response></D:multistatus>"#;

        let tracks = parse_webdav_tracks(xml, &base());
        assert_eq!(tracks.len(), 1);
        let track = &tracks[0];
        // displayname 缺失时退回按 href 反解文件名（百分号要解码）
        assert_eq!(track.name, "夜曲.flac");
        assert_eq!(
            track.url,
            "https://dav.example.com/music/%E5%A4%9C%E6%9B%B2.flac"
        );
        assert_eq!(track.file_size, 4096, "长度两侧空白要 trim 掉再 parse");
        assert_eq!(track.mime, "audio/flac");
        assert_eq!(track.last_modified, "Mon, 01 Dec 2025 10:00:00 GMT");
        // id 形状必须与原版一致：Tauri 版持久化过的曲目 id 要能对上
        assert_eq!(
            track.id,
            format!("webdav:{:016x}", hash_text(track.url.as_str()))
        );
        assert!(track.id.starts_with("webdav:"));
        assert_eq!(track.id.len(), "webdav:".len() + 16);
    }

    #[test]
    fn missing_or_garbage_properties_degrade_to_defaults() {
        let xml = r#"<D:multistatus>
            <D:response><D:href>/music/a.mp3</D:href>
              <D:propstat><D:prop>
                <D:displayname>   </D:displayname>
                <D:getcontentlength>not-a-number</D:getcontentlength>
              </D:prop></D:propstat>
            </D:response>
            <D:response><D:href>/music/b.mp3</D:href></D:response>
          </D:multistatus>"#;

        let tracks = parse_webdav_tracks(xml, &base());
        assert_eq!(tracks.len(), 2);
        // 空白 displayname 不算数，退回文件名；长度解析失败归 0；mime/lastModified 给空串
        assert_eq!(tracks[0].name, "a.mp3");
        assert_eq!(tracks[0].file_size, 0);
        assert_eq!(tracks[0].mime, "");
        assert_eq!(tracks[0].last_modified, "");
        // 完全没有 propstat 的块也要能出一条曲目
        assert_eq!(tracks[1].name, "b.mp3");
        assert_eq!(tracks[1].file_size, 0);
    }

    #[test]
    fn decodes_xml_entities_in_href_and_displayname() {
        let xml = r#"<D:multistatus><D:response>
              <D:href>/music/a&amp;b.mp3</D:href>
              <D:propstat><D:prop>
                <D:displayname>&lt;现场&gt; &quot;安可&quot; &apos;版&apos;</D:displayname>
              </D:prop></D:propstat>
            </D:response></D:multistatus>"#;

        let tracks = parse_webdav_tracks(xml, &base());
        assert_eq!(tracks.len(), 1, "&amp; 要先解码再 join，否则路径里留着实体");
        assert_eq!(tracks[0].url, "https://dav.example.com/music/a&b.mp3");
        assert_eq!(tracks[0].name, "<现场> \"安可\" '版'");
        assert_eq!(
            decode_xml("a&amp;b&lt;c&gt;d&quot;e&apos;f"),
            "a&b<c>d\"e'f"
        );
    }

    #[test]
    fn empty_and_malformed_listings_yield_no_tracks() {
        let base = base();
        for xml in [
            "",
            "   \n\t ",
            "<D:multistatus></D:multistatus>",
            "<D:multistatus><D:propstat><D:href>/music/a.mp3</D:href></D:propstat></D:multistatus>",
            // 有 response 开始标签但没有闭合：整份丢掉，不许 panic
            "<D:multistatus><D:response><D:href>/music/a.mp3</D:href>",
            // 尖括号乱飞
            "<<>>></D:response><<D:response>",
            // 不是 XML
            "HTTP/1.1 207 Multi-Status\r\n\r\n",
        ] {
            assert!(
                parse_webdav_tracks(xml, &base).is_empty(),
                "这份输入不该解析出曲目：{xml:?}"
            );
        }
    }

    #[test]
    fn a_self_closed_response_merges_into_the_next_block() {
        // `<D:response/>` 会被当成块的开始、一路吃到下一个 `</…:response>`，于是它与紧随其后
        // 的那条并成一个块。块里只有后者的 href，所以曲目一条不丢（自闭合元素本身是空的）。
        // 原实现如此，这里钉住现状：改动切块逻辑时这条会红。
        let xml = r#"<D:multistatus>
            <D:response/>
            <D:response><D:href>/music/a.mp3</D:href></D:response>
            <D:response><D:href>/music/b.mp3</D:href></D:response>
            <D:response/>
          </D:multistatus>"#;

        let tracks = parse_webdav_tracks(xml, &base());
        assert_eq!(
            tracks.iter().map(|t| t.name.as_str()).collect::<Vec<_>>(),
            vec!["a.mp3", "b.mp3"],
            "{tracks:?}"
        );
    }

    #[test]
    fn caps_the_listing_at_max_tracks() {
        let mut xml = String::from("<D:multistatus>");
        for index in 0..MAX_TRACKS + 5 {
            xml.push_str(&format!(
                "<D:response><D:href>/music/song{index}.mp3</D:href></D:response>"
            ));
        }
        xml.push_str("</D:multistatus>");

        let tracks = parse_webdav_tracks(&xml, &base());
        assert_eq!(tracks.len(), MAX_TRACKS, "8MB 之内也要按条数封顶");
        assert_eq!(tracks[0].name, "song0.mp3");
        assert_eq!(
            tracks.last().unwrap().name,
            format!("song{}.mp3", MAX_TRACKS - 1)
        );
    }

    #[test]
    fn filters_non_audio_directories_and_the_collection_itself() {
        let base = base();
        let xml = r#"<D:multistatus>
            <D:response><D:href>/music/</D:href></D:response>
            <D:response><D:href>/music/sub/</D:href></D:response>
            <D:response><D:href>/music/cover.jpg</D:href></D:response>
            <D:response><D:href>/music/notes.txt</D:href></D:response>
            <D:response><D:href>/music/noext</D:href></D:response>
            <D:response><D:href>/music/.mp3</D:href></D:response>
            <D:response><D:href>/music/ok.MP3</D:href></D:response>
            <D:response><D:href>/music/ok2.FlAC</D:href></D:response>
            <D:response><D:href>/music/with-query.ogg?token=1</D:href></D:response>
          </D:multistatus>"#;

        let tracks = parse_webdav_tracks(xml, &base);
        assert_eq!(
            tracks.iter().map(|t| t.name.as_str()).collect::<Vec<_>>(),
            // `.mp3`（只有扩展名、没有主名）也算音频：原实现只看后缀，前端
            // `isSupportedWebDavAudio` 的 `\.([a-z0-9]+)$` 同样会放过它，两边一致
            vec![".mp3", "ok.MP3", "ok2.FlAC", "with-query.ogg"],
            "目录与非音频扩展名要滤掉；大小写与 query 串要能过"
        );
        // 白名单照原文，一个不多一个不少
        assert_eq!(
            AUDIO_EXTENSIONS,
            &["aac", "flac", "m4a", "mp3", "oga", "ogg", "opus", "wav"]
        );
        assert!(is_audio_url(&url("https://x/a.opus")));
        assert!(!is_audio_url(&url("https://x/a.m4b")));
        assert!(!is_audio_url(&url("https://x/a.mp3/")));
    }

    #[test]
    fn rejects_hrefs_pointing_outside_the_base_origin() {
        let xml = r#"
          <D:multistatus xmlns:D="DAV:">
            <D:response><D:href>http://169.254.169.254/latest/meta-data.mp3</D:href></D:response>
            <D:response><D:href>http://127.0.0.1:8080/secret.mp3</D:href></D:response>
            <D:response><D:href>https://dav.example.com:8443/music/other.mp3</D:href></D:response>
            <D:response><D:href>http://dav.example.com/music/downgraded.mp3</D:href></D:response>
            <D:response><D:href>/music/legit.mp3</D:href></D:response>
          </D:multistatus>
        "#;

        let tracks = parse_webdav_tracks(xml, &base());
        assert_eq!(tracks.len(), 1, "只有同 origin 的 href 能通过");
        assert_eq!(tracks[0].url, "https://dav.example.com/music/legit.mp3");
    }

    #[test]
    fn decodes_percent_file_names() {
        let track_url = url("https://dav.example.com/music/%E5%A4%9C%E6%9B%B2.flac");
        assert_eq!(file_name_from_url(&track_url), "夜曲.flac");
        // 非法转义原样留着，不报错
        assert_eq!(percent_decode("100%zz%4"), "100%zz%4");
        assert_eq!(percent_decode("a%20b"), "a b");
        // 根路径没有文件名时给个能显示的兜底
        assert_eq!(
            file_name_from_url(&url("https://dav.example.com/")),
            "WebDAV 音乐"
        );
    }

    // ==== URL 规范化与拼接 ====

    #[test]
    fn validate_webdav_url_accepts_http_and_https_only() {
        assert_eq!(
            validate_webdav_url("  https://dav.example.com/music/  ")
                .unwrap()
                .as_str(),
            "https://dav.example.com/music/",
            "首尾空白要 trim（前端输入框常带空格）"
        );
        assert!(validate_webdav_url("http://dav.example.com/music/").is_ok());

        assert_eq!(
            validate_webdav_url("ftp://dav.example.com/music/").unwrap_err(),
            "Unsupported WebDAV scheme: ftp"
        );
        assert_eq!(
            validate_webdav_url("file:///C:/music/a.mp3").unwrap_err(),
            "Unsupported WebDAV scheme: file"
        );
        assert!(validate_webdav_url("dav.example.com/music/")
            .unwrap_err()
            .starts_with("Invalid WebDAV url:"));
        assert!(validate_webdav_url("").is_err());
    }

    #[test]
    fn validates_origin_again_before_download() {
        assert!(validate_download_url(
            "https://dav.example.com/music/song.flac",
            "https://dav.example.com/music/"
        )
        .is_ok());
        assert!(validate_download_url(
            "http://127.0.0.1/private/song.flac",
            "https://dav.example.com/music/"
        )
        .is_err());
        // 端口与 scheme 都算 origin 的一部分
        assert!(validate_download_url(
            "https://dav.example.com:8443/music/song.flac",
            "https://dav.example.com/music/"
        )
        .is_err());
        assert_eq!(
            validate_download_url("https://evil.com/a.flac", "https://dav.example.com/music/")
                .unwrap_err(),
            "WebDAV audio origin does not match the configured server"
        );
    }

    #[test]
    fn href_joining_follows_url_join_rules() {
        let base = base();
        // 相对 href：base 带尾斜杠时按目录解析
        assert_eq!(
            base.join("a.mp3").unwrap().as_str(),
            "https://dav.example.com/music/a.mp3"
        );
        // 绝对路径 href
        assert_eq!(
            base.join("/music/b.mp3").unwrap().as_str(),
            "https://dav.example.com/music/b.mp3"
        );
        // 同 origin 的绝对 href 会整体替换 base，但 origin 校验放行
        assert_eq!(
            base.join("https://dav.example.com/other/c.mp3")
                .unwrap()
                .as_str(),
            "https://dav.example.com/other/c.mp3"
        );

        // 坑：base 不带尾斜杠时，相对 href 会吃掉最后一段路径。原实现如此（Url::join 语义），
        // 所以 baseUrl 必须由调用方存成带尾斜杠的形式（前端 normalizeWebDavUrl 就是这么做的）。
        let no_slash = url("https://dav.example.com/music");
        assert_eq!(
            no_slash.join("a.mp3").unwrap().as_str(),
            "https://dav.example.com/a.mp3"
        );
    }

    // ==== 扩展名 / mime / 缓存名 ====

    #[test]
    fn extension_and_mime_mapping_match_the_original() {
        for (raw, ext) in [
            ("https://x/a.aac", "aac"),
            ("https://x/a.flac", "flac"),
            ("https://x/a.m4a", "m4a"),
            ("https://x/a.mp3", "mp3"),
            ("https://x/a.oga", "oga"),
            ("https://x/a.ogg", "ogg"),
            ("https://x/a.opus", "opus"),
            ("https://x/a.wav", "wav"),
            ("https://x/a.WAV", "wav"),
        ] {
            assert_eq!(extension_from_url(&url(raw)), ext, "{raw}");
        }
        // 不在白名单里的一律当 mp3（原版兜底）
        assert_eq!(extension_from_url(&url("https://x/a.m4b")), "mp3");
        assert_eq!(extension_from_url(&url("https://x/noext")), "mp3");

        assert_eq!(mime_from_extension("aac"), "audio/aac");
        assert_eq!(mime_from_extension("flac"), "audio/flac");
        assert_eq!(mime_from_extension("m4a"), "audio/mp4");
        assert_eq!(mime_from_extension("oga"), "audio/ogg");
        assert_eq!(mime_from_extension("ogg"), "audio/ogg");
        assert_eq!(mime_from_extension("opus"), "audio/ogg");
        assert_eq!(mime_from_extension("wav"), "audio/wav");
        assert_eq!(mime_from_extension("mp3"), "audio/mpeg");
        assert_eq!(mime_from_extension("whatever"), "audio/mpeg");
    }

    #[test]
    fn cache_file_name_is_deterministic_and_scoped_by_extension() {
        let target = "https://dav.example.com/music/%E5%A4%9C%E6%9B%B2.flac";
        let name = cache_file_name(target, "flac");
        assert_eq!(
            name,
            cache_file_name(target, "flac"),
            "同一个 url 必须落到同一个文件"
        );
        assert!(name.ends_with(".flac"));
        assert_eq!(name.len(), 16 + ".flac".len());
        let (stem, ext) = name.split_once('.').unwrap();
        assert_eq!(ext, "flac");
        assert_eq!(stem.len(), 16, "{name}");
        assert!(
            stem.chars().all(|c| c.is_ascii_hexdigit()),
            "文件名主干只能是 16 位十六进制（不含路径分隔符，才能直接当文件名用）：{name}"
        );
        assert_ne!(
            name,
            cache_file_name("https://dav.example.com/music/other.flac", "flac")
        );
        // 与 Tauri 版的缓存名同源，旧缓存能被认出来
        assert_eq!(name, format!("{:016x}.flac", hash_text(target)));
    }

    // ==== 入参反序列化与认证 ====

    #[test]
    fn request_json_accepts_camel_and_snake_keys() {
        let request = parse(
            r#"{"url":"https://dav.example.com/music/a.flac","baseUrl":"https://dav.example.com/music/",
                "username":"user","password":"pass","cacheDir":"C:/tmp/zt"}"#,
        );
        assert_eq!(request.url, "https://dav.example.com/music/a.flac");
        assert_eq!(
            request.base_url.as_deref(),
            Some("https://dav.example.com/music/")
        );
        assert_eq!(request.username.as_deref(), Some("user"));
        assert_eq!(request.password.as_deref(), Some("pass"));
        assert_eq!(request.cache_dir.as_deref(), Some("C:/tmp/zt"));

        // 蛇形别名同样接受（api.rs 的 allow_error_body 是这个规矩）
        let snake =
            parse(r#"{"url":"https://x/a.mp3","base_url":"https://x/","cache_dir":"/tmp/zt"}"#);
        assert_eq!(snake.base_url.as_deref(), Some("https://x/"));
        assert_eq!(snake.cache_dir.as_deref(), Some("/tmp/zt"));

        // 只有 url 是硬要求，其余缺省成 None
        let minimal = parse(r#"{"url":"https://x/"}"#);
        assert!(minimal.base_url.is_none());
        assert!(minimal.username.is_none());
        assert!(minimal.password.is_none());
        assert!(minimal.cache_dir.is_none());
        // 缺 url 不能默认成空串
        assert!(serde_json::from_str::<WebDavRequest>(r#"{"baseUrl":"https://x/"}"#).is_err());
        // 多出来的键忽略：前端可能顺手把 webdavUsername 之类一起塞进来
        assert_eq!(parse(r#"{"url":"https://x/","extra":1}"#).url, "https://x/");
    }

    #[test]
    fn cache_root_stays_inside_its_own_subdirectory() {
        let request = parse(r#"{"url":"https://x/a.mp3","cacheDir":"C:/tmp/zt"}"#);
        assert_eq!(
            cache_root(&request).unwrap(),
            PathBuf::from("C:/tmp/zt").join(CACHE_DIR_NAME)
        );
        // 蛇形别名与首尾空白同样认
        let snake = parse(r#"{"url":"https://x/a.mp3","cache_dir":"  /tmp/zt  "}"#);
        assert_eq!(
            cache_root(&snake).unwrap(),
            PathBuf::from("/tmp/zt").join(CACHE_DIR_NAME)
        );

        for raw in [
            r#"{"url":"https://x/a.mp3"}"#,
            r#"{"url":"https://x/a.mp3","cacheDir":""}"#,
            r#"{"url":"https://x/a.mp3","cacheDir":"   "}"#,
            r#"{"url":"https://x/a.mp3","cacheDir":null}"#,
        ] {
            let error = cache_root(&parse(raw)).unwrap_err();
            assert!(error.contains("cacheDir is required"), "{raw} → {error}");
        }
    }

    /// 认证头是真发出去的头，用 `RequestBuilder::build()` 断言，不必联网。
    #[test]
    fn basic_auth_header_is_only_attached_for_a_non_empty_username() {
        let client = reqwest::Client::new();
        let target = url("https://dav.example.com/music/a.flac");

        let with_credentials = parse(r#"{"url":"https://x/","username":"user","password":"pass"}"#);
        let built = apply_auth(client.get(target.clone()), &with_credentials)
            .build()
            .unwrap();
        assert_eq!(
            built
                .headers()
                .get(AUTHORIZATION)
                .unwrap()
                .to_str()
                .unwrap(),
            "Basic dXNlcjpwYXNz"
        );

        // 只有用户名没有密码：`user:` 也要照发（部分服务器允许空密码）
        let no_password = parse(r#"{"url":"https://x/","username":"user"}"#);
        let built = apply_auth(client.get(target.clone()), &no_password)
            .build()
            .unwrap();
        assert_eq!(
            built
                .headers()
                .get(AUTHORIZATION)
                .unwrap()
                .to_str()
                .unwrap(),
            "Basic dXNlcjo="
        );

        // 空用户名 = 匿名；密码再非空也不发头，否则匿名服务器会 401
        for raw in [
            r#"{"url":"https://x/","username":"","password":"pass"}"#,
            r#"{"url":"https://x/","password":"pass"}"#,
            r#"{"url":"https://x/"}"#,
        ] {
            let request = parse(raw);
            let built = apply_auth(client.get(target.clone()), &request)
                .build()
                .unwrap();
            assert!(
                built.headers().get(AUTHORIZATION).is_none(),
                "{raw} 不该带 Authorization"
            );
        }

        // 非 ASCII 凭据也要能编进头里（HeaderValue 只拒非法字节）
        let unicode = parse(r#"{"url":"https://x/","username":"用户","password":"密码"}"#);
        let built = apply_auth(client.get(target), &unicode).build().unwrap();
        assert!(built.headers().get(AUTHORIZATION).is_some());
    }

    #[test]
    fn propfind_request_carries_the_dav_headers() {
        let client = reqwest::Client::new();
        let request =
            parse(r#"{"url":"https://dav.example.com/music/","username":"u","password":"p"}"#);
        let built = propfind_request(&client, &base(), &request)
            .unwrap()
            .build()
            .unwrap();

        assert_eq!(built.method().as_str(), "PROPFIND");
        assert_eq!(built.url().as_str(), "https://dav.example.com/music/");
        assert_eq!(built.headers().get("Depth").unwrap(), "1");
        assert_eq!(
            built.headers().get(CONTENT_TYPE).unwrap(),
            "application/xml; charset=utf-8"
        );
        assert!(built.headers().get(AUTHORIZATION).is_some());
        assert!(
            built
                .headers()
                .get(USER_AGENT)
                .unwrap()
                .to_str()
                .unwrap()
                .contains("zheting/"),
            "UA 必须与 api 模块共用同一份"
        );
        // 请求体里要真的问这几个属性，少一个解析出来就是空字段
        for property in [
            "displayname",
            "getcontentlength",
            "getlastmodified",
            "getcontenttype",
            "resourcetype",
        ] {
            assert!(
                PROPFIND_BODY.contains(&format!("<D:{property}/>")),
                "{property}"
            );
        }
    }

    #[test]
    fn download_request_relaxes_the_shared_timeout() {
        let client = reqwest::Client::builder()
            .timeout(Duration::from_secs(15))
            .build()
            .unwrap();
        let request = parse(r#"{"url":"https://dav.example.com/music/a.flac"}"#);
        let built = download_request(
            &client,
            &url("https://dav.example.com/music/a.flac"),
            &request,
        )
        .build()
        .unwrap();

        assert_eq!(built.method(), &Method::GET);
        assert_eq!(
            built.timeout(),
            Some(&Duration::from_secs(WEBDAV_DOWNLOAD_TIMEOUT_SECS))
        );
        assert_eq!(built.headers().get(USER_AGENT).unwrap(), APP_USER_AGENT);
        assert!(built.headers().get(AUTHORIZATION).is_none());
    }

    // ==== 缓存目录清理 ====

    fn set_mtime(path: &Path, at: SystemTime) {
        OpenOptions::new()
            .write(true)
            .open(path)
            .unwrap()
            .set_modified(at)
            .unwrap();
    }

    #[test]
    fn prunes_oldest_cache_files_first() {
        let dir = temp_dir("prune");
        let old = dir.join("old.flac");
        let recent = dir.join("recent.flac");
        fs::write(&old, [0_u8; 3]).unwrap();
        fs::write(&recent, [0_u8; 3]).unwrap();
        set_mtime(&old, UNIX_EPOCH + Duration::from_secs(1));
        set_mtime(&recent, UNIX_EPOCH + Duration::from_secs(2));

        prune_cache(&dir, 3, Some(&recent)).unwrap();

        assert!(!old.exists(), "超配额时先删最旧的");
        assert!(recent.exists(), "protected 的文件不能删");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn prune_keeps_everything_under_the_quota() {
        let dir = temp_dir("prune-under-quota");
        let first = dir.join("a.flac");
        let second = dir.join("b.flac");
        fs::write(&first, [0_u8; 10]).unwrap();
        fs::write(&second, [0_u8; 10]).unwrap();
        set_mtime(&first, UNIX_EPOCH + Duration::from_secs(1));
        set_mtime(&second, UNIX_EPOCH + Duration::from_secs(2));

        prune_cache(&dir, MAX_CACHE_BYTES, None).unwrap();

        assert!(first.exists() && second.exists(), "没超配额一个都不该删");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn stale_part_files_are_cleaned_but_fresh_ones_are_left_alone() {
        let dir = temp_dir("part");
        let stale = dir.join("a.123.part");
        let fresh = dir.join("b.456.part");
        let track = dir.join("c.flac");
        fs::write(&stale, [0_u8; 1024]).unwrap();
        fs::write(&fresh, [0_u8; 1024]).unwrap();
        fs::write(&track, [0_u8; 1]).unwrap();
        set_mtime(
            &stale,
            SystemTime::now() - STALE_PART_AGE - Duration::from_secs(60),
        );
        set_mtime(&track, UNIX_EPOCH + Duration::from_secs(1));

        // 配额给足，只看「.part 按时间清」这一件事（配额口径由下一条用例覆盖）
        prune_cache(&dir, MAX_CACHE_BYTES, None).unwrap();

        assert!(!stale.exists(), "超过一小时的 .part 要清掉");
        assert!(
            fresh.exists(),
            "刚写的 .part 不能动，它可能正被另一个下载写着"
        );
        assert!(track.exists(), "没超配额时真曲目一个都不删");
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn part_files_do_not_count_toward_the_quota() {
        let dir = temp_dir("part-quota");
        let part = dir.join("a.1.part");
        let track = dir.join("b.flac");
        fs::write(&part, [0_u8; 4096]).unwrap();
        fs::write(&track, [0_u8; 1]).unwrap();
        set_mtime(&track, UNIX_EPOCH + Duration::from_secs(1));

        prune_cache(&dir, 1, None).unwrap();

        assert!(track.exists(), "4KB 的 .part 不该把真曲目挤出配额");
        assert!(part.exists());
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn prune_reports_an_unreadable_cache_dir() {
        let missing = temp_dir("prune-missing").join("nope");
        let error = prune_cache(&missing, MAX_CACHE_BYTES, None).unwrap_err();
        assert!(error.starts_with("Cannot read WebDAV cache:"), "{error}");
        let _ = fs::remove_dir_all(missing.parent().unwrap());
    }

    #[test]
    fn touch_cache_file_refreshes_mtime() {
        let dir = temp_dir("touch");
        let path = dir.join("a.flac");
        fs::write(&path, [0_u8; 1]).unwrap();
        set_mtime(&path, UNIX_EPOCH + Duration::from_secs(1));
        let before = path.metadata().unwrap().modified().unwrap();

        touch_cache_file(&path);

        let after = path.metadata().unwrap().modified().unwrap();
        assert!(
            after > before,
            "命中缓存要把 mtime 顶到现在，否则 LRU 会先删掉常听的歌"
        );
        assert!(path.exists());
        // 不存在的文件不许 panic
        touch_cache_file(&dir.join("missing.flac"));
        assert_eq!(cached_size(&dir.join("missing.flac")), None);
        fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn cached_size_ignores_directories_and_empty_files() {
        let dir = temp_dir("cached-size");
        let empty = dir.join("empty.flac");
        let filled = dir.join("filled.flac");
        fs::write(&empty, []).unwrap();
        fs::write(&filled, [1_u8, 2, 3]).unwrap();
        fs::create_dir_all(dir.join("sub.flac")).unwrap();

        assert_eq!(
            cached_size(&empty),
            None,
            "0 字节是上次写失败的残留，要重下"
        );
        assert_eq!(cached_size(&filled), Some(3));
        assert_eq!(cached_size(&dir.join("sub.flac")), None, "目录不算命中");
        fs::remove_dir_all(dir).unwrap();
    }

    // ==== C ABI 兜底（全部不联网）====

    /// 断言 list 的失败回包形状：`tracks` 必须是空数组而不是缺失。
    fn expect_list_error(request_json: *const c_char, needle: &str) {
        let value = reply(zt_core_webdav_list_audio(request_json));
        assert_eq!(value["ok"], json!(false), "{value}");
        assert_eq!(value["tracks"], json!([]), "{value}");
        assert_eq!(value["error"], json!(needle), "{value}");
    }

    /// 断言 cache 的失败回包形状：path/mime 为 null、cached=false、size=0。
    fn expect_cache_error(request_json: *const c_char, needle: &str) {
        let value = reply(zt_core_webdav_cache_audio(request_json));
        assert_eq!(value["ok"], json!(false), "{value}");
        assert_eq!(value["path"], Value::Null, "{value}");
        assert_eq!(value["mime"], Value::Null, "{value}");
        assert_eq!(value["cached"], json!(false), "{value}");
        assert_eq!(value["size"], json!(0), "{value}");
        assert_eq!(value["error"], json!(needle), "{value}");
    }

    #[test]
    fn list_entry_point_never_panics_and_always_returns_json() {
        // 这些用例都在建 runtime / 发请求之前返回，所以不碰网络、CI 上稳定
        expect_list_error(std::ptr::null(), "request_json is a null pointer");

        let bad_utf8 = CString::new(b"bad\xff\xfe".to_vec()).unwrap();
        expect_list_error(bad_utf8.as_ptr(), "request_json is not valid UTF-8");

        let not_json = c("not json");
        let value = reply(zt_core_webdav_list_audio(not_json.as_ptr()));
        assert_eq!(value["ok"], json!(false));
        assert!(
            value["error"]
                .as_str()
                .unwrap()
                .starts_with("Invalid request JSON:"),
            "{value}"
        );

        let no_url = c(r#"{"username":"u"}"#);
        let value = reply(zt_core_webdav_list_audio(no_url.as_ptr()));
        assert!(
            value["error"]
                .as_str()
                .unwrap()
                .starts_with("Invalid request JSON:"),
            "{value}"
        );

        expect_list_error(
            c(r#"{"url":"ftp://dav.example.com/music/"}"#).as_ptr(),
            "Unsupported WebDAV scheme: ftp",
        );
        expect_list_error(
            c(r#"{"url":"file:///C:/music/a.mp3"}"#).as_ptr(),
            "Unsupported WebDAV scheme: file",
        );
        // url crate 把「没有 scheme 的相对地址」和空串都归到同一条错误上
        expect_list_error(
            c(r#"{"url":"dav.example.com/music/"}"#).as_ptr(),
            "Invalid WebDAV url: relative URL without a base",
        );
        expect_list_error(
            c(r#"{"url":""}"#).as_ptr(),
            "Invalid WebDAV url: relative URL without a base",
        );
    }

    #[test]
    fn cache_entry_point_validates_everything_before_any_request() {
        expect_cache_error(std::ptr::null(), "request_json is a null pointer");

        let bad_utf8 = CString::new(b"bad\xff\xfe".to_vec()).unwrap();
        expect_cache_error(bad_utf8.as_ptr(), "request_json is not valid UTF-8");

        let not_json = c("not json");
        let value = reply(zt_core_webdav_cache_audio(not_json.as_ptr()));
        assert!(
            value["error"]
                .as_str()
                .unwrap()
                .starts_with("Invalid request JSON:"),
            "{value}"
        );

        // baseUrl 缺失：前端忘了存 baseUrl 时的原话术
        expect_cache_error(
            c(r#"{"url":"https://dav.example.com/music/a.flac","cacheDir":"/tmp/zt"}"#).as_ptr(),
            "WebDAV base URL is required; please rescan the library",
        );
        // origin 不一致（含端口/降级）
        expect_cache_error(
            c(r#"{"url":"http://127.0.0.1/a.flac","baseUrl":"https://dav.example.com/music/","cacheDir":"/tmp/zt"}"#).as_ptr(),
            "WebDAV audio origin does not match the configured server",
        );
        expect_cache_error(
            c(r#"{"url":"https://dav.example.com:8443/music/a.flac","baseUrl":"https://dav.example.com/music/","cacheDir":"/tmp/zt"}"#).as_ptr(),
            "WebDAV audio origin does not match the configured server",
        );
        // scheme 校验在 origin 之前
        expect_cache_error(
            c(r#"{"url":"file:///C:/music/a.flac","baseUrl":"file:///C:/music/","cacheDir":"/tmp/zt"}"#).as_ptr(),
            "Unsupported WebDAV scheme: file",
        );
        // cacheDir 缺失 / 空白
        expect_cache_error(
            c(r#"{"url":"https://dav.example.com/music/a.flac","baseUrl":"https://dav.example.com/music/"}"#).as_ptr(),
            "WebDAV cacheDir is required; pass the host app cache directory",
        );
        expect_cache_error(
            c(r#"{"url":"https://dav.example.com/music/a.flac","baseUrl":"https://dav.example.com/music/","cacheDir":"  "}"#).as_ptr(),
            "WebDAV cacheDir is required; pass the host app cache directory",
        );
    }

    #[test]
    fn cache_entry_point_reports_an_unusable_cache_dir() {
        let dir = temp_dir("bad-cache-dir");
        // cacheDir 指到一个已存在的普通文件上：create_dir_all 必然失败，且不会发请求
        let blocker = dir.join("not-a-dir.txt");
        fs::write(&blocker, b"blocked").unwrap();
        let request = c(&json!({
            "url": "https://dav.example.com/music/a.flac",
            "baseUrl": "https://dav.example.com/music/",
            "cacheDir": blocker.to_string_lossy().to_string(),
        })
        .to_string());

        let value = reply(zt_core_webdav_cache_audio(request.as_ptr()));
        assert_eq!(value["ok"], json!(false), "{value}");
        assert!(
            value["error"]
                .as_str()
                .unwrap()
                .starts_with("Cannot create WebDAV cache:"),
            "{value}"
        );
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn cache_entry_point_serves_a_warm_hit_without_touching_the_network() {
        let dir = temp_dir("cache-hit");
        let target = url("https://dav.example.com/music/%E5%A4%9C%E6%9B%B2.flac");
        let key = cache_file_name(target.as_str(), extension_from_url(&target));
        let audio_dir = dir.join(CACHE_DIR_NAME);
        fs::create_dir_all(&audio_dir).unwrap();
        fs::write(audio_dir.join(&key), b"fake-flac-bytes").unwrap();
        let stale_part = audio_dir.join(format!("{key}.1.part"));
        fs::write(&stale_part, [0_u8; 64]).unwrap();
        set_mtime(
            &stale_part,
            SystemTime::now() - STALE_PART_AGE - Duration::from_secs(60),
        );

        let request = c(&json!({
            "url": target.as_str(),
            "baseUrl": "https://dav.example.com/music/",
            "username": "user",
            "password": "pass",
            "cacheDir": dir.to_string_lossy().to_string(),
        })
        .to_string());

        // 命中缓存的分支在发请求之前就返回了，所以这条断言同时证明整条路径不联网
        let value = reply(zt_core_webdav_cache_audio(request.as_ptr()));
        assert_eq!(value["ok"], json!(true), "{value}");
        assert_eq!(value["cached"], json!(true), "{value}");
        assert_eq!(
            value["mime"],
            json!("audio/flac"),
            "命中时 mime 按扩展名推，不看响应头"
        );
        assert_eq!(value["size"], json!(15), "{value}");
        assert_eq!(value["error"], Value::Null, "{value}");
        let returned = Path::new(value["path"].as_str().unwrap()).to_path_buf();
        assert_eq!(returned, audio_dir.join(&key), "{value}");
        assert!(returned.is_file(), "{value}");
        assert!(!stale_part.exists(), "顺手清掉一小时前留下的 .part");

        // 第二次调用同样命中，且文件内容没被动过
        let again = reply(zt_core_webdav_cache_audio(request.as_ptr()));
        assert_eq!(again["cached"], json!(true), "{again}");
        assert_eq!(fs::read(audio_dir.join(&key)).unwrap(), b"fake-flac-bytes");
        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn reply_envelopes_match_the_documented_shape() {
        let tracks = vec![WebDavTrack {
            id: "webdav:0f1e2d3c4b5a6978".to_string(),
            name: "夜曲.flac".to_string(),
            url: "https://dav.example.com/music/a.flac".to_string(),
            file_size: 4096,
            mime: "audio/flac".to_string(),
            last_modified: "Mon, 01 Dec 2025 10:00:00 GMT".to_string(),
        }];
        let value: Value = serde_json::from_str(&list_ok(&tracks)).unwrap();
        assert_eq!(
            value,
            json!({
                "ok": true,
                "tracks": [{
                    "id": "webdav:0f1e2d3c4b5a6978",
                    "name": "夜曲.flac",
                    "url": "https://dav.example.com/music/a.flac",
                    "fileSize": 4096,
                    "mime": "audio/flac",
                    "lastModified": "Mon, 01 Dec 2025 10:00:00 GMT"
                }],
                "error": null
            }),
            "曲目字段必须是原版的 camelCase 形状"
        );

        let audio = WebDavCachedAudio {
            path: "C:/tmp/zt/webdav-audio/0f1e.flac".to_string(),
            mime: "audio/flac".to_string(),
            cached: false,
            size: 4096,
        };
        assert_eq!(
            serde_json::from_str::<Value>(&cache_ok(&audio)).unwrap(),
            json!({
                "ok": true,
                "path": "C:/tmp/zt/webdav-audio/0f1e.flac",
                "mime": "audio/flac",
                "cached": false,
                "size": 4096,
                "error": null
            })
        );

        // 兜底串本身也必须是合法 JSON，且与正常失败回包同键
        for fallback in [LIST_FALLBACK_JSON, CACHE_FALLBACK_JSON] {
            let value: Value = serde_json::from_str(fallback).expect("fallback is json");
            assert_eq!(value["ok"], json!(false), "{fallback}");
            assert!(value["error"].as_str().is_some(), "{fallback}");
        }
        let list_keys = serde_json::from_str::<Value>(&list_error("x")).unwrap();
        assert_eq!(
            list_keys.as_object().unwrap().keys().collect::<Vec<_>>(),
            serde_json::from_str::<Value>(LIST_FALLBACK_JSON)
                .unwrap()
                .as_object()
                .unwrap()
                .keys()
                .collect::<Vec<_>>()
        );
        let cache_keys = serde_json::from_str::<Value>(&cache_error("x")).unwrap();
        assert_eq!(
            cache_keys.as_object().unwrap().keys().collect::<Vec<_>>(),
            serde_json::from_str::<Value>(CACHE_FALLBACK_JSON)
                .unwrap()
                .as_object()
                .unwrap()
                .keys()
                .collect::<Vec<_>>()
        );
    }

    // ==== 网络接线 ====
    //
    // 上面的用例都在建 runtime / 发请求之前返回（与 api.rs 同样的自律），所以 reqwest 那半边
    // 只靠这些用例验：只连 127.0.0.1 的临时端口，不碰外网、不需要任何 WebDAV 服务器。

    use std::io::Read;
    use std::net::{TcpListener, TcpStream};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Mutex};
    use std::thread::JoinHandle;

    /// 只监听 loopback 临时端口的最小 HTTP 服务器：按预置顺序给每个连接回一份响应，
    /// 同时记下收到的请求头与请求体。统一带 `Connection: close`，否则 reqwest 会把连接
    /// 放回池子，同一连接上的第二个请求不再走 accept，脚本就对不上了。
    struct FakeServer {
        port: u16,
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
                            // Windows 的坑：accept 出来的套接字会继承监听套接字的非阻塞模式，
                            // 不切回阻塞的话第一次 read 就是 WSAEWOULDBLOCK，会被误当成连接断开，
                            // 客户端于是拿到半截响应（hyper: connection was not ready）。
                            let _ = stream.set_nonblocking(false);
                            // 客户端提前断开时读要能超时，不然线程挂着、进程退不出
                            let _ = stream.set_read_timeout(Some(Duration::from_secs(10)));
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
                        // 监听套接字是 non-blocking 的，没活干就报错，这是常态；
                        // 其它瞬时错误（Windows 上 accept 竞态会给 NotConnected 之类）也继续转，
                        // 只有退出标志能把这个线程收掉。
                        Err(_) => std::thread::sleep(Duration::from_millis(2)),
                    }
                }
            });
            FakeServer {
                port,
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

        fn single_request(&self) -> (String, Vec<u8>) {
            let requests = self.requests();
            assert_eq!(requests.len(), 1, "服务器只该收到一个请求");
            requests.into_iter().next().unwrap()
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

    /// 读掉一段请求：头部到 `\r\n\r\n`，再按 Content-Length 读 body（PROPFIND 要验请求体）。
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

    fn http_response(
        status: &str,
        headers: &[(&str, &str)],
        body: &[u8],
        declared_len: Option<u64>,
    ) -> Vec<u8> {
        let mut head = format!("HTTP/1.1 {status}\r\nConnection: close\r\n");
        for (name, value) in headers {
            head.push_str(&format!("{name}: {value}\r\n"));
        }
        head.push_str(&format!(
            "Content-Length: {}\r\n\r\n",
            declared_len.unwrap_or(body.len() as u64)
        ));
        let mut bytes = head.into_bytes();
        bytes.extend_from_slice(body);
        bytes
    }

    /// 分块传输的响应：没有 Content-Length 可查，只能靠边读边累加的那道上限拦住。
    fn chunked_response(status: &str, headers: &[(&str, &str)], body: &[u8]) -> Vec<u8> {
        let mut head =
            format!("HTTP/1.1 {status}\r\nConnection: close\r\nTransfer-Encoding: chunked\r\n");
        for (name, value) in headers {
            head.push_str(&format!("{name}: {value}\r\n"));
        }
        head.push_str("\r\n");
        let mut bytes = head.into_bytes();
        for chunk in body.chunks(64 * 1024) {
            bytes.extend_from_slice(format!("{:x}\r\n", chunk.len()).as_bytes());
            bytes.extend_from_slice(chunk);
            bytes.extend_from_slice(b"\r\n");
        }
        bytes.extend_from_slice(b"0\r\n\r\n");
        bytes
    }

    fn list_xml() -> String {
        r#"<?xml version="1.0"?><D:multistatus xmlns:D="DAV:">
            <D:response><D:href>/music/</D:href></D:response>
            <D:response><D:href>/music/sub/</D:href></D:response>
            <D:response><D:href>/music/notes.txt</D:href></D:response>
            <D:response><D:href>/music/%E5%A4%9C%E6%9B%B2.flac</D:href>
              <D:propstat><D:prop>
                <D:displayname>夜曲.flac</D:displayname>
                <D:getcontentlength>4096</D:getcontentlength>
                <D:getcontenttype>audio/flac</D:getcontenttype>
                <D:getlastmodified>Mon, 01 Dec 2025 10:00:00 GMT</D:getlastmodified>
              </D:prop></D:propstat>
            </D:response>
          </D:multistatus>"#
            .to_string()
    }

    #[test]
    fn propfind_round_trip_over_loopback() {
        let server = FakeServer::start(vec![http_response(
            "200 OK",
            &[("Content-Type", "application/xml;charset=utf-8")],
            list_xml().as_bytes(),
            None,
        )]);
        let request = parse(
            &json!({
                "url": format!("{}/music/", server.base),
                "username": "u",
                "password": "p",
            })
            .to_string(),
        );

        let tracks = list_audio(&request).expect("PROPFIND over loopback");
        assert_eq!(
            tracks.iter().map(|t| t.name.as_str()).collect::<Vec<_>>(),
            vec!["夜曲.flac"],
            "集合自身、子目录与非音频扩展名都不该出现在结果里"
        );
        assert_eq!(tracks[0].file_size, 4096);
        assert_eq!(
            tracks[0].url,
            format!("{}/music/%E5%A4%9C%E6%9B%B2.flac", server.base)
        );

        let (head, body) = server.single_request();
        assert!(
            head.starts_with("PROPFIND /music/ HTTP/1.1"),
            "方法与路径：{head}"
        );
        let lower = head.to_ascii_lowercase();
        assert!(
            lower.contains("depth: 1"),
            "缺 Depth 服务器只会回集合自己：{head}"
        );
        assert!(
            lower.contains("content-type: application/xml; charset=utf-8"),
            "{head}"
        );
        assert!(
            lower.contains("authorization: basic dtpw"),
            "Basic(u:p) 要真的挂上：{head}"
        );
        assert!(
            lower.contains("user-agent: ") && lower.contains("zheting/"),
            "{head}"
        );
        let body = String::from_utf8_lossy(&body).to_string();
        assert!(
            body.contains("<D:propfind"),
            "请求体得是那段 PROPFIND XML：{body}"
        );
        for property in [
            "displayname",
            "getcontentlength",
            "getlastmodified",
            "getcontenttype",
        ] {
            assert!(body.contains(property), "{body}");
        }
    }

    #[test]
    fn propfind_without_credentials_sends_no_authorization() {
        let server = FakeServer::start(vec![http_response(
            "200 OK",
            &[("Content-Type", "application/xml")],
            list_xml().as_bytes(),
            None,
        )]);
        let request =
            parse(&json!({"url": format!("{}/music/", server.base), "username": ""}).to_string());

        assert_eq!(list_audio(&request).unwrap().len(), 1);
        let (head, _) = server.single_request();
        assert!(
            !head.to_ascii_lowercase().contains("authorization:"),
            "匿名服务器不该收到凭据：{head}"
        );
    }

    #[test]
    fn propfind_failure_shapes_are_reported() {
        // 非 2xx：状态码原样回给上层（401 是「密码错了」的唯一线索）
        let denied = FakeServer::start(vec![http_response("401 Unauthorized", &[], b"", None)]);
        let request = parse(&json!({"url": format!("{}/music/", denied.base)}).to_string());
        assert_eq!(
            list_audio(&request).unwrap_err(),
            "WebDAV scan failed: 401 Unauthorized"
        );

        // 声明超大：看 Content-Length 就该断掉，不必把 9MB 读进内存
        let huge = FakeServer::start(vec![http_response(
            "200 OK",
            &[("Content-Type", "application/xml")],
            b"",
            Some(MAX_PROPFIND_BYTES + 1),
        )]);
        let request = parse(&json!({"url": format!("{}/music/", huge.base)}).to_string());
        assert_eq!(list_audio(&request).unwrap_err(), listing_too_large());
        assert_eq!(huge.request_count(), 1);

        // 没有 Content-Length（分块）：靠累加封顶
        let padding = vec![b' '; MAX_PROPFIND_BYTES as usize + 1024];
        let streamed = FakeServer::start(vec![chunked_response(
            "200 OK",
            &[("Content-Type", "application/xml")],
            &padding,
        )]);
        let request = parse(&json!({"url": format!("{}/music/", streamed.base)}).to_string());
        assert_eq!(list_audio(&request).unwrap_err(), listing_too_large());
    }

    #[test]
    fn cache_audio_downloads_then_serves_from_disk() {
        let payload = b"fake-flac-bytes-for-the-test".to_vec();
        let server = FakeServer::start(vec![http_response(
            "200 OK",
            // 带参数的 Content-Type 要切掉 `;` 之后再回给上层
            &[("Content-Type", "audio/flac; charset=binary")],
            &payload,
            None,
        )]);
        let dir = temp_dir("net-cache");
        let request = json!({
            "url": format!("{}/music/%E5%A4%9C%E6%9B%B2.flac", server.base),
            "baseUrl": format!("{}/music/", server.base),
            "username": "u",
            "password": "p",
            "cacheDir": dir.to_string_lossy().to_string(),
        });
        let request = parse(&request.to_string());

        let first = cache_audio(&request).expect("download over loopback");
        assert!(!first.cached);
        assert_eq!(first.mime, "audio/flac");
        assert_eq!(first.size, payload.len() as u64);
        let file = Path::new(&first.path);
        assert_eq!(fs::read(file).unwrap(), payload, "落盘内容要和响应体一致");
        assert_eq!(
            file.parent().unwrap().file_name().unwrap(),
            CACHE_DIR_NAME,
            "必须落在自己的子目录里"
        );
        let track_url = format!("{}/music/%E5%A4%9C%E6%9B%B2.flac", server.base);
        assert_eq!(
            file.file_name().unwrap().to_str().unwrap(),
            cache_file_name(url(track_url.as_str()).as_str(), "flac"),
            "缓存名要由曲目 url 哈希推出，和 Tauri 版同一个算法"
        );
        assert_eq!(
            fs::read_dir(file.parent().unwrap()).unwrap().count(),
            1,
            "下完不能留 .part"
        );

        let (head, _) = server.single_request();
        assert!(
            head.starts_with("GET /music/%E5%A4%9C%E6%9B%B2.flac HTTP/1.1"),
            "{head}"
        );
        assert!(
            head.to_ascii_lowercase()
                .contains("authorization: basic dtpw"),
            "{head}"
        );

        // 第二次直接命中缓存：不再发请求，路径与 mime 都不变（mime 这次由扩展名推）
        let second = cache_audio(&request).expect("cache hit");
        assert!(second.cached);
        assert_eq!(second.path, first.path);
        assert_eq!(second.mime, "audio/flac");
        assert_eq!(second.size, payload.len() as u64);
        assert_eq!(server.request_count(), 1, "命中缓存不该再连服务器");

        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn cache_audio_reports_bodily_errors_without_leaving_files() {
        let dir = temp_dir("net-errors");
        let cache_dir = dir.join(CACHE_DIR_NAME);
        let cases: Vec<(&str, Vec<u8>, &str)> = vec![
            (
                "empty",
                http_response("200 OK", &[("Content-Type", "audio/mpeg")], b"", None),
                "WebDAV audio response is empty",
            ),
            (
                "oversized",
                http_response(
                    "200 OK",
                    &[("Content-Type", "audio/mpeg")],
                    b"",
                    Some(MAX_AUDIO_BYTES + 1),
                ),
                "WebDAV audio is larger than 1 GB",
            ),
            (
                "not found",
                http_response("404 Not Found", &[], b"nope", None),
                "WebDAV audio request failed: 404 Not Found",
            ),
        ];

        for (tag, response, expected) in cases {
            let server = FakeServer::start(vec![response]);
            let request = parse(
                &json!({
                    "url": format!("{}/music/{}.mp3", server.base, tag),
                    "baseUrl": format!("{}/music/", server.base),
                    "cacheDir": dir.to_string_lossy().to_string(),
                })
                .to_string(),
            );

            assert_eq!(cache_audio(&request).unwrap_err(), expected, "{tag}");
            // 失败路径要干净：既没有成品文件，也没有 .part 残留
            let left = fs::read_dir(&cache_dir)
                .map(|entries| entries.count())
                .unwrap_or(0);
            assert_eq!(left, 0, "{tag} 之后缓存目录该是空的");
        }

        fs::remove_dir_all(&dir).unwrap();
    }

    #[test]
    fn a_redirect_to_another_origin_is_refused_before_writing() {
        // 曲目挂在端口 A，服务器把它 302 到端口 B —— 端口也是 origin 的一部分，
        // 不拦住就等于让服务端决定「用户的 Basic 凭据要发给谁」。
        let file_server = FakeServer::start(vec![http_response(
            "200 OK",
            &[("Content-Type", "audio/flac")],
            b"flac-bytes",
            None,
        )]);
        let location = format!("http://127.0.0.1:{}/other.flac", file_server.port);
        let redirect_server = FakeServer::start(vec![http_response(
            "302 Found",
            &[("Location", &location)],
            b"",
            None,
        )]);
        let dir = temp_dir("net-redirect");
        let request = parse(
            &json!({
                "url": format!("{}/music/a.flac", redirect_server.base),
                "baseUrl": format!("{}/music/", redirect_server.base),
                "username": "u",
                "password": "p",
                "cacheDir": dir.to_string_lossy().to_string(),
            })
            .to_string(),
        );

        assert_eq!(
            cache_audio(&request).unwrap_err(),
            "WebDAV audio redirect changed the configured origin"
        );
        assert_eq!(redirect_server.request_count(), 1);
        assert_eq!(
            fs::read_dir(dir.join(CACHE_DIR_NAME))
                .map(|entries| entries.count())
                .unwrap_or(0),
            0,
            "跟到别的 origin 时一个字都不该落盘"
        );
        fs::remove_dir_all(&dir).unwrap();
    }
}
