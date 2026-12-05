//! B 站音频本地代理。
//!
//! B 站音频 CDN 要求带 `Referer: https://www.bilibili.com/`，不带直接 403；而 WebView 的
//! `<audio src>` 无法自定义请求头，index.html 又是 `no-referrer`。所以把直链交给这里，
//! 由 Rust 转发（补 Referer + UA），前端只拿到一个本机地址。
//!
//! 走自定义协议而不是把整首歌读进内存：`<audio>` 会发 `Range`，这里原样转发，拖动进度条
//! 只拉需要的那一段。没有 `Range` 的请求按 [`MAX_CHUNK`] 截一段回 206，避免长视频一次性
//! 吃满内存，播放器会自己继续要下一段。

use std::collections::HashMap;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use tauri::http::{Request, Response, StatusCode};
use tauri::{Manager, Runtime, UriSchemeResponder};

pub const SCHEME: &str = "biliaudio";
/// 单次响应最多回 8 MiB，剩下的由播放器继续要
const MAX_CHUNK: u64 = 8 * 1024 * 1024;
const ENTRY_TTL: Duration = Duration::from_secs(2 * 60 * 60);
const MAX_ENTRIES: usize = 64;

struct Entry {
    url: String,
    expires: Instant,
}

pub struct AudioProxy {
    entries: Mutex<HashMap<String, Entry>>,
    client: reqwest::Client,
}

impl Default for AudioProxy {
    fn default() -> Self {
        // 与 api_request 的客户端不同：这里必须跟随 CDN 的 302，也不能设总超时（音频是长响应）
        let client = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::limited(5))
            .connect_timeout(Duration::from_secs(15))
            .build()
            .unwrap_or_else(|_| reqwest::Client::new());
        Self { entries: Mutex::new(HashMap::new()), client }
    }
}

impl AudioProxy {
    /// 记下一条直链，返回播放器可用的本机地址
    pub fn register(&self, token: String, url: String) -> String {
        if let Ok(mut entries) = self.entries.lock() {
            let now = Instant::now();
            entries.retain(|_, entry| entry.expires > now);
            if entries.len() >= MAX_ENTRIES {
                if let Some(oldest) = entries.iter().min_by_key(|(_, entry)| entry.expires).map(|(key, _)| key.clone()) {
                    entries.remove(&oldest);
                }
            }
            entries.insert(token.clone(), Entry { url, expires: now + ENTRY_TTL });
        }
        // Windows / Android 上 Tauri 把自定义协议映射成 http://<scheme>.localhost，
        // macOS / Linux 保持 <scheme>://localhost
        if cfg!(any(windows, target_os = "android")) {
            format!("http://{SCHEME}.localhost/audio/{token}")
        } else {
            format!("{SCHEME}://localhost/audio/{token}")
        }
    }

    fn lookup(&self, token: &str) -> Option<String> {
        let entries = self.entries.lock().ok()?;
        let entry = entries.get(token)?;
        (entry.expires > Instant::now()).then(|| entry.url.clone())
    }
}

fn failure(status: StatusCode, message: &str) -> Response<Vec<u8>> {
    Response::builder()
        .status(status)
        .header("content-type", "text/plain; charset=utf-8")
        .body(message.as_bytes().to_vec())
        .unwrap_or_else(|_| Response::new(Vec::new()))
}

/// 客户端要的区间；没有 `Range` 时从 0 开始，最长 [`MAX_CHUNK`]
fn wanted_range(value: Option<&str>) -> (u64, u64) {
    let start = value
        .and_then(|raw| raw.trim().strip_prefix("bytes="))
        .and_then(|spec| spec.split_once('-'))
        .and_then(|(start, _)| start.trim().parse::<u64>().ok())
        .unwrap_or(0);
    (start, start.saturating_add(MAX_CHUNK - 1))
}

/// CDN 常把 AAC 标成 application/octet-stream，媒体栈不会自己嗅探扩展名，这里兜成 audio/mp4
fn content_type_of(value: Option<&str>) -> String {
    match value {
        Some(value) if value.starts_with("audio/") || value.starts_with("video/") => value.to_owned(),
        _ => "audio/mp4".to_owned(),
    }
}

async fn serve(app: &tauri::AppHandle<impl Runtime>, request: Request<Vec<u8>>) -> Result<Response<Vec<u8>>, String> {
    let token = request.uri().path().rsplit('/').next().unwrap_or_default().to_owned();
    if token.is_empty() { return Err("音频标识缺失".into()); }
    let proxy = app.state::<AudioProxy>();
    let url = proxy.lookup(&token).ok_or("音频地址已失效，请重新播放".to_string())?;

    let range = request.headers().get("range").and_then(|value| value.to_str().ok());
    let (start, end) = wanted_range(range);
    // 始终带 Range：CDN 支持分段，这里顺带把单次响应限制在一段之内
    let upstream = proxy
        .client
        .get(&url)
        .header(reqwest::header::USER_AGENT, crate::APP_USER_AGENT)
        .header(reqwest::header::REFERER, "https://www.bilibili.com/")
        .header(reqwest::header::RANGE, format!("bytes={start}-{end}"))
        .send()
        .await
        .map_err(|error| format!("音频请求失败：{error}"))?;

    let status = upstream.status();
    let headers = upstream.headers().clone();
    let total = headers
        .get(reqwest::header::CONTENT_RANGE)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.rsplit('/').next().map(str::to_owned))
        .or_else(|| headers.get(reqwest::header::CONTENT_LENGTH).and_then(|value| value.to_str().ok()).map(str::to_owned));
    let content_type = content_type_of(headers.get(reqwest::header::CONTENT_TYPE).and_then(|value| value.to_str().ok()));
    let bytes = upstream.bytes().await.map_err(|error| format!("读取音频失败：{error}"))?;

    // 服务端没按 Range 返回（200 且整段超长）时自己截一段，避免一首长视频把内存吃满
    let partial = !bytes.is_empty() && (status == reqwest::StatusCode::PARTIAL_CONTENT || bytes.len() as u64 > MAX_CHUNK || start > 0);
    let body = if bytes.len() as u64 > MAX_CHUNK {
        bytes[..MAX_CHUNK as usize].to_vec()
    } else {
        bytes.to_vec()
    };
    let mut builder = Response::builder()
        .header("accept-ranges", "bytes")
        .header("cache-control", "no-store")
        .header("content-type", content_type)
        .header("content-length", body.len().to_string());
    if partial {
        let last = start + body.len().saturating_sub(1) as u64;
        builder = builder
            .status(StatusCode::PARTIAL_CONTENT)
            .header("content-range", format!("bytes {start}-{last}/{}", total.unwrap_or_else(|| "*".to_owned())));
    } else {
        builder = builder.status(StatusCode::from_u16(status.as_u16()).unwrap_or(StatusCode::BAD_GATEWAY));
    }
    builder.body(body).map_err(|error| format!("构造音频响应失败：{error}"))
}

/// 注册为自定义协议的处理函数；响应在异步运行时里完成，不阻塞 WebView 线程
pub fn respond(app: &tauri::AppHandle<impl Runtime + 'static>, request: Request<Vec<u8>>, responder: UriSchemeResponder) {
    let app = app.clone();
    tauri::async_runtime::spawn(async move {
        let response = match serve(&app, request).await {
            Ok(response) => response,
            Err(message) => failure(StatusCode::BAD_GATEWAY, &message),
        };
        responder.respond(response);
    });
}

#[cfg(test)]
mod tests {
    use super::{content_type_of, wanted_range};

    #[test]
    fn range_starts_where_the_client_asked() {
        assert_eq!(wanted_range(Some("bytes=1000-")), (1000, 1000 + 8 * 1024 * 1024 - 1));
        assert_eq!(wanted_range(Some("bytes=1000-1999")), (1000, 1000 + 8 * 1024 * 1024 - 1));
    }

    #[test]
    fn missing_or_broken_range_starts_at_zero() {
        assert_eq!(wanted_range(None).0, 0);
        assert_eq!(wanted_range(Some("items=5-")).0, 0);
        assert_eq!(wanted_range(Some("bytes=abc-")).0, 0);
    }

    #[test]
    fn octet_stream_becomes_audio() {
        assert_eq!(content_type_of(Some("application/octet-stream")), "audio/mp4");
        assert_eq!(content_type_of(None), "audio/mp4");
        assert_eq!(content_type_of(Some("audio/mp4")), "audio/mp4");
    }
}
