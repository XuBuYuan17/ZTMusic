//! B 站音频本机代理：从 `src-tauri/src/bili_audio.rs` 搬迁。
//!
//! 原实现是 Tauri 的异步自定义协议 `biliaudio://localhost/audio/<token>`；Flutter 侧没有
//! 自定义协议处理器，这里改成真实的 loopback HTTP 监听：`http://127.0.0.1:<port>/audio/<token>`。
//! 业务语义逐条保留：只有经 [`crate::bilibili::bili_audio_url`] 校验过的官方 HTTPS CDN 地址
//! 能被注册；一条音轨的多个镜像共用一个 token，按主机健康度排序、失败切换；同一分辨率下
//! 几条音轨（不同编码）共用一个 [`RenditionGroup`] 终止性拒绝闸门；转发时固定带媒体 UA 与
//! B 站 Referer、按 Range 只读需要的字节（单次上限 [`MAX_CHUNK`]），绝不向调用方泄露签名 URL。
//!
//! # 与原始实现的差异
//!
//! - 传输层：原 Tauri 用 `tauri::http` 的 `Request`/`Response` 与 URI scheme 回调；这里用
//!   `std::net::TcpListener` + 每连接一个线程 + 共享 [`crate::api::runtime`] 上的 reqwest。
//!   连接支持 GET 与 HEAD（HEAD 与 GET 走同一套上游校验，只省掉响应体）。
//! - TLS：原实现在 Windows 上优先尝试 `native-tls`（Schannel）回退，rustls 兜底；本 crate
//!   只启用了 `rustls-tls`，因此媒体 client 固定 rustls，`tls` 字段报 `"rustls"`。
//! - 观测点：原实现的 `playback_capture::Trace` 与 `log` 日志未迁；[`ProxyError`] 里原用于
//!   trace 的 `os_code` / `io_kind` 也随之下线，错误分类与对外话术不变。
//! - 入口：原 `register` 由 `bili_resolve` 直接调用并向宿主返回代理地址；这里提供
//!   [`AudioProxy`] 的 Rust API（[`crate::bilibili_net`] 的 `bili_resolve` 走这条，把音轨
//!   地址换成代理 URL）以及独立的 C ABI（见下）。
//!
//! # C ABI 协议
//!
//! 所有导出沿用「JSON 进 / JSON 出 + `catch_unwind`」约定，返回的新 C 字符串交给
//! [`crate::zt_core_string_free`] 释放：
//! ```json
//! { "ok": true, "result": <返回值> }
//! { "ok": false, "result": null, "error": "给人看的文本", "code": "bad_request" | "internal" }
//! ```
//! 导出函数：
//!
//! - [`zt_core_bili_audio_register`]：入参
//!   `{ "urls": ["https://…"], "rendition": 30280, "bvid": "BV…", "cid": 123, "group": "…", "token": "…", "index": 0 }`
//!   （`urls` 必填；非法 / 非官方地址被静默过滤，去重并最多留 [`MAX_MIRRORS`] 条；其余可选，
//!   `group` 相同则共享拒绝闸门，`token` 缺省按 `{bvid}-{cid}-{nanos:x}-{index}` 生成）。
//!   返回 `{ "url": "http://127.0.0.1:<port>/audio/<token>", "token", "group", "mirrors", "port" }`。
//!   首次注册会自动在 `127.0.0.1:0` 启动监听。
//! - [`zt_core_bili_audio_unregister`]：入参 `{ "token": "…" }` / `{ "tokens": ["…"] }` /
//!   `{ "group": "…" }` 至少一项，返回 `{ "removed": n }`。
//! - [`zt_core_bili_audio_start`]：入参 `{ "port": 0 }`（可指定端口），返回 `{ "running": true, "port": n }`；
//!   已在运行时直接返回当前端口。
//! - [`zt_core_bili_audio_stop`]：停止监听并清空注册表，返回 `true`。
//! - [`zt_core_bili_audio_status`]：入参 `{}`，返回
//!   `{ "running", "port", "entries", "groups", "tls" }`。
//!
//! 代理请求本身不是 FFI 调用，而是宿主（WebView `<audio>` 或 Dart 侧 HTTP 客户端）直接访问
//! 返回的 `http://127.0.0.1:<port>/audio/<token>`：支持 `Range: bytes=<start>-<end>` 与开放区间
//! `bytes=<start>-`；单次响应最多 [`MAX_CHUNK`] 字节；token 过期或不存在回 410，非法区间回 416，
//! 镜像全部失败回对应的上游错误 / 502（`text/plain` + `no-store`，不会把半截音频当成功）。

use std::collections::{HashMap, HashSet};
use std::error::Error as _;
use std::ffi::c_char;
use std::io::{Read, Write};
use std::net::{Ipv4Addr, TcpListener, TcpStream};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock, Weak};
use std::time::{Duration, Instant};

use reqwest::StatusCode;
use serde_json::{json, Value};

use crate::api::into_c_string;
use crate::bilibili::bili_audio_url;

const MAX_CHUNK: u64 = 8 * 1024 * 1024;
const ENTRY_TTL: Duration = Duration::from_secs(2 * 60 * 60);
const MAX_ENTRIES: usize = 64;
pub const MAX_MIRRORS: usize = 6;
const HEALTH_TTL: Duration = Duration::from_secs(600);
const MAX_HEALTH_HOSTS: usize = 128;
/// 请求头读取上限：代理请求只有 GET/HEAD，正常不到 1 KiB。
const MAX_HEAD: usize = 16 * 1024;
const AUDIO_PATH_PREFIX: &str = "/audio/";
// Same CDN media-request profile as the existing Android Media3 implementation.
// Keep APP_USER_AGENT for the app's other APIs.
const MEDIA_USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
const MEDIA_TIMEOUT: Duration = Duration::from_secs(30);
const READ_TIMEOUT: Duration = Duration::from_secs(10);
const WRITE_TIMEOUT: Duration = Duration::from_secs(30);

/// A terminal CDN denial applies to all renditions from this resolution.
/// No credentials or URL are stored in this gate.
#[derive(Clone, Default)]
pub struct RenditionGroup(Arc<Mutex<Option<(StatusCode, &'static str)>>>);

impl RenditionGroup {
    fn denial(&self) -> Option<ProxyError> {
        self.0
            .lock()
            .ok()
            .and_then(|value| *value)
            .map(|(status, reason)| ProxyError::new(status, reason, false))
    }
    fn deny(&self, error: &ProxyError) {
        if let Ok(mut value) = self.0.lock() {
            *value = Some((error.status, error.reason));
        }
    }
}

#[derive(Clone)]
struct Entry {
    rendition: i64,
    group_id: String,
    group: RenditionGroup,
    urls: Vec<reqwest::Url>,
    preferred: usize,
    expires: Instant,
}

struct Registry {
    entries: HashMap<String, Entry>,
    groups: HashMap<String, RenditionGroup>,
}

impl Default for Registry {
    fn default() -> Self {
        Self {
            entries: HashMap::new(),
            groups: HashMap::new(),
        }
    }
}

#[derive(Clone, Copy)]
struct HostHealth {
    updated: Instant,
    failures: u8,
    successes: u32,
    // Transfer cost normalized by bytes, not an RTT measurement.
    ms_per_mib: Option<u64>,
    cooldown: Option<Instant>,
}

#[derive(Default)]
struct CdnHealth {
    hosts: HashMap<String, HostHealth>,
}

impl CdnHealth {
    fn record(&mut self, host: &str, now: Instant, success: Option<(u64, u64)>) {
        self.hosts
            .retain(|_, h| now.saturating_duration_since(h.updated) < HEALTH_TTL);
        if self.hosts.len() >= MAX_HEALTH_HOSTS && !self.hosts.contains_key(host) {
            if let Some(old) = self
                .hosts
                .iter()
                .min_by_key(|(_, h)| h.updated)
                .map(|(k, _)| k.clone())
            {
                self.hosts.remove(&old);
            }
        }
        let health = self.hosts.entry(host.to_owned()).or_insert(HostHealth {
            updated: now,
            failures: 0,
            successes: 0,
            ms_per_mib: None,
            cooldown: None,
        });
        health.updated = now;
        if let Some((bytes, millis)) = success {
            health.failures = 0;
            health.successes = health.successes.saturating_add(1);
            health.cooldown = None;
            // Avoid using tiny metadata/range reads to estimate throughput.
            if bytes >= 64 * 1024 {
                let cost = millis
                    .saturating_mul(1024 * 1024)
                    .checked_div(bytes)
                    .unwrap_or(0)
                    .clamp(1, 120_000);
                health.ms_per_mib =
                    Some(health.ms_per_mib.map_or(cost, |old| (old * 3 + cost) / 4));
            }
        } else {
            health.failures = health.failures.saturating_add(1).min(5);
            health.cooldown = Some(now + Duration::from_secs(10 * u64::from(health.failures)));
        }
    }

    // Keep every API-issued candidate. Cooling is a soft priority, not a ban.
    fn order(&self, urls: &[reqwest::Url], preferred: usize, now: Instant) -> Vec<usize> {
        let mut order: Vec<usize> = (0..urls.len().min(MAX_MIRRORS)).collect();
        order.sort_by_key(|&i| {
            let host = urls[i].host_str().unwrap_or_default();
            let h = self
                .hosts
                .get(host)
                .filter(|h| now.saturating_duration_since(h.updated) < HEALTH_TTL);
            let cooling = h.and_then(|h| h.cooldown).is_some_and(|until| until > now);
            let failures = h.map_or(0, |h| h.failures);
            let known_good = h.is_some_and(|h| h.successes > 0 && h.failures == 0);
            (
                cooling,
                failures,
                !known_good,
                i != preferred,
                h.and_then(|h| h.ms_per_mib).unwrap_or(u64::MAX),
                i,
            )
        });
        // Preserve a healthy preferred mirror for subsequent ranges, but try
        // other hosts before repeatedly hitting the same failed family of URLs.
        let mut seen = HashSet::new();
        let mut first = Vec::new();
        let mut repeated = Vec::new();
        for i in order {
            if seen.insert(urls[i].host_str().unwrap_or_default()) {
                first.push(i);
            } else {
                repeated.push(i);
            }
        }
        first.extend(repeated);
        first
    }
}

struct ServerHandle {
    port: u16,
    stop: Arc<AtomicBool>,
    accept: Option<std::thread::JoinHandle<()>>,
    workers: Arc<Mutex<Vec<std::thread::JoinHandle<()>>>>,
}

struct Inner {
    registry: Mutex<Registry>,
    health: Mutex<CdnHealth>,
    client: reqwest::Client,
    tls_backend: &'static str,
    server: Mutex<Option<ServerHandle>>,
}

/// 本机音频代理。克隆共享同一份注册表、健康度与监听句柄（内部是 `Arc<Inner>`）。
#[derive(Clone)]
pub struct AudioProxy {
    inner: Arc<Inner>,
}

fn media_client_builder() -> reqwest::ClientBuilder {
    reqwest::Client::builder()
        .redirect(reqwest::redirect::Policy::custom(|attempt| {
            if attempt.previous().len() >= 5 {
                attempt.error("audio redirect limit")
            } else if bili_audio_url(attempt.url().as_str()).is_none() {
                attempt.error("untrusted audio redirect")
            } else {
                attempt.follow()
            }
        }))
        .connect_timeout(CONNECT_TIMEOUT)
        .timeout(MEDIA_TIMEOUT)
        .min_tls_version(reqwest::tls::Version::TLS_1_2)
}

fn media_client() -> (reqwest::Client, &'static str) {
    // 原实现在 Windows 上优先 native-tls（Schannel）以兼容 CDN 的 TLS 1.2 重协商；
    // 本 crate 只启用了 rustls，见模块注释「与原始实现的差异」。
    let client = media_client_builder()
        .use_rustls_tls()
        .build()
        .expect("build restricted Bilibili media client");
    (client, "rustls")
}

static GLOBAL: OnceLock<AudioProxy> = OnceLock::new();

/// 进程级单例：`bili_resolve` 与 `zt_core_bili_audio_*` 共用。
pub fn global() -> &'static AudioProxy {
    GLOBAL.get_or_init(AudioProxy::new)
}

impl Default for AudioProxy {
    fn default() -> Self {
        Self::new()
    }
}

impl AudioProxy {
    pub fn new() -> Self {
        let (client, tls_backend) = media_client();
        Self::with_client(client, tls_backend)
    }

    fn with_client(client: reqwest::Client, tls_backend: &'static str) -> Self {
        Self {
            inner: Arc::new(Inner {
                registry: Mutex::new(Registry::default()),
                health: Mutex::new(CdnHealth::default()),
                client,
                tls_backend,
                server: Mutex::new(None),
            }),
        }
    }

    /// 启动 loopback 监听；`port == 0` 让系统挑临时端口。已在运行时返回当前端口。
    pub fn start(&self, port: u16) -> Result<u16, String> {
        let mut server = self
            .inner
            .server
            .lock()
            .map_err(|_| "音频代理状态不可用".to_owned())?;
        if let Some(handle) = server.as_ref() {
            return Ok(handle.port);
        }
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, port))
            .map_err(|error| format!("音频代理监听 127.0.0.1:{port} 失败：{error}"))?;
        let local = listener
            .local_addr()
            .map_err(|error| format!("读取音频代理监听地址失败：{error}"))?;
        listener
            .set_nonblocking(true)
            .map_err(|error| format!("设置音频代理监听为非阻塞失败：{error}"))?;
        let stop = Arc::new(AtomicBool::new(false));
        let workers = Arc::new(Mutex::new(Vec::new()));
        let weak = Arc::downgrade(&self.inner);
        let thread_stop = stop.clone();
        let thread_workers = workers.clone();
        let accept = std::thread::spawn(move || {
            accept_loop(listener, weak, thread_stop, thread_workers);
        });
        *server = Some(ServerHandle {
            port: local.port(),
            stop,
            accept: Some(accept),
            workers,
        });
        Ok(local.port())
    }

    /// 停止监听并清空注册表。accept 线程被 join；已接入的连接线程不阻塞等待（各自带读写超时）。
    pub fn stop(&self) {
        let handle = self
            .inner
            .server
            .lock()
            .ok()
            .and_then(|mut server| server.take());
        if let Some(mut handle) = handle {
            handle.stop.store(true, Ordering::Relaxed);
            if let Some(accept) = handle.accept.take() {
                let _ = accept.join();
            }
            let workers = std::mem::take(
                &mut *handle
                    .workers
                    .lock()
                    .unwrap_or_else(|poisoned| poisoned.into_inner()),
            );
            drop(workers);
        }
        self.clear();
    }

    /// 当前监听端口；没启动时为 `None`。
    pub fn local_port(&self) -> Option<u16> {
        self.inner
            .server
            .lock()
            .ok()
            .and_then(|server| server.as_ref().map(|handle| handle.port))
    }

    pub fn tls_backend(&self) -> &'static str {
        self.inner.tls_backend
    }

    pub fn entries_count(&self) -> usize {
        self.inner
            .registry
            .lock()
            .map(|registry| registry.entries.len())
            .unwrap_or(0)
    }

    pub fn groups_count(&self) -> usize {
        self.inner
            .registry
            .lock()
            .map(|registry| registry.groups.len())
            .unwrap_or(0)
    }

    /// 按 token 查一条未过期的注册项（过期项视为不存在）。
    pub fn lookup(&self, token: &str) -> Option<EntryView> {
        let entry = self.lookup_entry(token)?;
        Some(EntryView {
            rendition: entry.rendition,
            urls: entry.urls.len(),
            preferred: entry.preferred,
        })
    }

    fn ensure_started(&self) -> Result<u16, String> {
        if let Some(port) = self.local_port() {
            return Ok(port);
        }
        self.start(0)
    }

    /// 注册一条音轨：`urls` 必须是已经过 [`bili_audio_url`] 校验的同一渲染的镜像列表。
    /// 返回 `http://127.0.0.1:<port>/audio/<token>`。首次调用会自动在临时端口启动监听。
    pub fn register_with_group(
        &self,
        group_id: &str,
        token: String,
        urls: Vec<reqwest::Url>,
        rendition: i64,
    ) -> Result<String, String> {
        if urls.is_empty() {
            return Err("no usable CDN audio address".to_owned());
        }
        if !safe_id(group_id) {
            return Err("invalid audio rendition group".to_owned());
        }
        if !safe_id(&token) {
            return Err("invalid audio token".to_owned());
        }
        let port = self.ensure_started()?;
        let mut registry = self
            .inner
            .registry
            .lock()
            .map_err(|_| "音频代理注册表不可用".to_owned())?;
        let now = Instant::now();
        registry.entries.retain(|_, entry| entry.expires > now);
        if registry.entries.len() >= MAX_ENTRIES {
            if let Some(oldest) = registry
                .entries
                .iter()
                .min_by_key(|(_, entry)| entry.expires)
                .map(|(key, _)| key.clone())
            {
                registry.entries.remove(&oldest);
            }
        }
        let live: HashSet<String> = registry
            .entries
            .values()
            .map(|entry| entry.group_id.clone())
            .collect();
        registry.groups.retain(|id, _| live.contains(id));
        let group = registry
            .groups
            .entry(group_id.to_owned())
            .or_default()
            .clone();
        registry.entries.insert(
            token.clone(),
            Entry {
                rendition,
                group_id: group_id.to_owned(),
                group,
                urls,
                preferred: 0,
                expires: now + ENTRY_TTL,
            },
        );
        Ok(format!("http://127.0.0.1:{port}{AUDIO_PATH_PREFIX}{token}"))
    }

    fn lookup_entry(&self, token: &str) -> Option<Entry> {
        let registry = self.inner.registry.lock().ok()?;
        let entry = registry.entries.get(token)?;
        (entry.expires > Instant::now()).then(|| entry.clone())
    }

    fn remember_mirror(&self, token: &str, index: usize) {
        if let Ok(mut registry) = self.inner.registry.lock() {
            if let Some(entry) = registry.entries.get_mut(token) {
                entry.preferred = index;
            }
        }
    }

    /// 删除单个 token；返回是否真的删掉了。
    pub fn unregister_token(&self, token: &str) -> bool {
        let Ok(mut registry) = self.inner.registry.lock() else {
            return false;
        };
        let Some(entry) = registry.entries.remove(token) else {
            return false;
        };
        if !registry
            .entries
            .values()
            .any(|other| other.group_id == entry.group_id)
        {
            registry.groups.remove(&entry.group_id);
        }
        true
    }

    /// 删除同一分辨率的所有音轨并丢弃共享拒绝闸门；返回删掉的条数。
    pub fn unregister_group(&self, group_id: &str) -> usize {
        let Ok(mut registry) = self.inner.registry.lock() else {
            return 0;
        };
        let before = registry.entries.len();
        registry
            .entries
            .retain(|_, entry| entry.group_id != group_id);
        registry.groups.remove(group_id);
        before - registry.entries.len()
    }

    /// 清空所有注册项与组。
    pub fn clear(&self) {
        if let Ok(mut registry) = self.inner.registry.lock() {
            registry.entries.clear();
            registry.groups.clear();
        }
    }

    fn serve(&self, request: &IncomingRequest) -> HttpResult {
        if request.method != "GET" && request.method != "HEAD" {
            return ProxyError::new(
                StatusCode::METHOD_NOT_ALLOWED,
                "unsupported audio request method",
                false,
            )
            .response();
        }
        let token = request
            .path
            .strip_prefix(AUDIO_PATH_PREFIX)
            .unwrap_or_default();
        let Some(entry) = self.lookup_entry(token) else {
            return ProxyError::new(
                StatusCode::GONE,
                "audio address expired; replay the track",
                false,
            )
            .response();
        };
        if let Some(error) = entry.group.denial() {
            return error.response();
        }
        let range = match &request.range {
            Some(raw) => match std::str::from_utf8(raw) {
                Ok(text) => Some(text),
                Err(_) => {
                    return ProxyError::new(
                        StatusCode::RANGE_NOT_SATISFIABLE,
                        "invalid range header",
                        false,
                    )
                    .response()
                }
            },
            None => None,
        };
        let wanted = match wanted_range(range) {
            Ok(wanted) => wanted,
            Err(_) => {
                return ProxyError::new(
                    StatusCode::RANGE_NOT_SATISFIABLE,
                    "unsupported or invalid byte range",
                    false,
                )
                .response()
            }
        };
        let mut last_error = ProxyError::bad_response("no usable CDN audio address");
        let order = self
            .inner
            .health
            .lock()
            .map(|health| health.order(&entry.urls, entry.preferred, Instant::now()))
            .unwrap_or_else(|_| (0..entry.urls.len().min(MAX_MIRRORS)).collect());
        for index in order {
            if let Some(error) = entry.group.denial() {
                return error.response();
            }
            let url = &entry.urls[index];
            let host = url.host_str().unwrap_or("unknown");
            let started = Instant::now();
            let fetched = match crate::api::runtime() {
                Some(runtime) => runtime.block_on(fetch_audio(
                    &self.inner.client,
                    url,
                    wanted,
                    range.is_some(),
                )),
                None => Err(ProxyError::new(
                    StatusCode::BAD_GATEWAY,
                    "CDN HTTP transport failed",
                    true,
                )),
            };
            match fetched {
                Ok(response) => {
                    if let Ok(mut health) = self.inner.health.lock() {
                        health.record(
                            host,
                            Instant::now(),
                            Some((
                                response.body.len() as u64,
                                started.elapsed().as_millis() as u64,
                            )),
                        );
                    }
                    self.remember_mirror(token, index);
                    return response;
                }
                Err(error) => {
                    if !error.retryable {
                        // A different rendition must not circumvent access denials or TLS security errors.
                        // Invalid ranges are local to this request, not a group-wide denial.
                        if matches!(error.status.as_u16(), 401 | 403 | 451)
                            || error.reason == "CDN TLS certificate error"
                            || error.reason == "CDN request configuration failed"
                        {
                            entry.group.deny(&error);
                        }
                        return error.response();
                    }
                    // Only transient transport failures affect the host score.
                    // Access denials and range/content errors can be track-specific.
                    if matches!(
                        error.reason,
                        "CDN redirect failed or denied"
                            | "CDN network timeout"
                            | "CDN TLS renegotiation failed"
                            | "CDN DNS lookup failed"
                            | "CDN TLS handshake or transport failed"
                            | "CDN connection failed"
                            | "CDN response body failed"
                            | "CDN HTTP transport failed"
                    ) {
                        if let Ok(mut health) = self.inner.health.lock() {
                            health.record(host, Instant::now(), None);
                        }
                    }
                    last_error = error;
                }
            }
        }
        last_error.response()
    }
}

/// 对外可见的注册项快照（不包含 CDN 签名地址，避免经 FFI 泄露）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct EntryView {
    pub rendition: i64,
    pub urls: usize,
    pub preferred: usize,
}

/// 生成与原 `bili_resolve` 同形状的 token：`{bvid}-{cid}-{nanos:x}-{index}`。
pub fn make_token(bvid: &str, cid: u64, nanos: u128, index: usize) -> String {
    format!("{}-{cid}-{nanos:x}-{index}", sanitize_part(bvid, "audio"))
}

fn sanitize_part(value: &str, fallback: &str) -> String {
    let cleaned: String = value
        .chars()
        .filter(|ch| ch.is_ascii_alphanumeric() || matches!(ch, '-' | '_'))
        .collect();
    if cleaned.is_empty() {
        fallback.to_owned()
    } else {
        cleaned
    }
}

/// URL 路径与 JSON 协议里的 id 只允许 `[A-Za-z0-9._-]`，长度 1~128。
fn safe_id(value: &str) -> bool {
    !value.is_empty()
        && value.len() <= 128
        && value
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_' | b'.'))
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct ByteRange {
    start: u64,
    end: u64,
}

fn wanted_range(value: Option<&str>) -> Result<ByteRange, &'static str> {
    let (start, requested_end) = match value {
        None => (0, u64::MAX),
        Some(value) => {
            let spec = value
                .trim()
                .strip_prefix("bytes=")
                .ok_or("unsupported range unit")?;
            let (start, end) = spec.split_once('-').ok_or("invalid byte range")?;
            // WebView requests absolute ranges. Reject suffix/multipart/malformed requests
            // rather than silently returning the beginning of a different range.
            let start = start
                .parse::<u64>()
                .map_err(|_| "unsupported range start")?;
            let end = if end.is_empty() {
                u64::MAX
            } else {
                end.parse::<u64>().map_err(|_| "invalid range end")?
            };
            if end < start {
                return Err("range end before start");
            }
            (start, end)
        }
    };
    Ok(ByteRange {
        start,
        end: requested_end.min(start.saturating_add(MAX_CHUNK - 1)),
    })
}

fn parse_content_range(value: &str, wanted: ByteRange) -> Option<(u64, u64)> {
    let (span, total) = value.strip_prefix("bytes ")?.split_once('/')?;
    let (first, last) = span.split_once('-')?;
    let (first, last, total) = (
        first.parse::<u64>().ok()?,
        last.parse::<u64>().ok()?,
        total.parse::<u64>().ok()?,
    );
    if first != wanted.start || last < first || last > wanted.end || total <= last {
        return None;
    }
    Some((last, total))
}

fn content_type_of(value: Option<&str>) -> Option<&str> {
    match value.map(|v| v.split(';').next().unwrap_or_default().trim()) {
        Some(value) if value.starts_with("audio/") || value.starts_with("video/") => Some(value),
        Some("application/octet-stream") | None => Some("audio/mp4"),
        _ => None,
    }
}

#[derive(Debug)]
struct ProxyError {
    status: StatusCode,
    reason: &'static str,
    retryable: bool,
    total: Option<u64>,
}

impl ProxyError {
    fn new(status: StatusCode, reason: &'static str, retryable: bool) -> Self {
        Self {
            status,
            reason,
            retryable,
            total: None,
        }
    }

    fn upstream(status: StatusCode, total: Option<u64>) -> Self {
        // Access denial is not a transport failure: surface it instead of attempting
        // to bypass a server's authorization decision.
        let retryable = status.is_server_error() || matches!(status.as_u16(), 404 | 408 | 410);
        Self {
            status,
            reason: "CDN rejected audio request",
            retryable,
            total,
        }
    }

    fn bad_response(reason: &'static str) -> Self {
        Self::new(StatusCode::BAD_GATEWAY, reason, true)
    }

    fn transport(error: reqwest::Error) -> Self {
        // Never print a reqwest error or its source chain: signed query
        // parameters can be present even in nested transport errors.
        let mut cause = error.source();
        let mut tls = false;
        let mut cert = false;
        let mut renegotiation = false;
        let mut dns = false;
        while let Some(source) = cause {
            let detail = source.to_string().to_ascii_lowercase();
            cert |= detail.contains("certificate")
                || detail.contains("cert validation")
                || detail.contains("unknown issuer");
            renegotiation |= detail.contains("renegotiat");
            tls |= detail.contains("tls")
                || detail.contains("ssl")
                || detail.contains("schannel")
                || detail.contains("handshake");
            dns |= detail.contains("dns")
                || detail.contains("name resolution")
                || detail.contains("failed to lookup address");
            cause = source.source();
        }
        let (reason, retryable) = if error.is_redirect() {
            // The redirect itself was blocked. Try only the independently supplied,
            // already allowlisted mirrors for this same rendition; never follow the denied URL.
            ("CDN redirect failed or denied", true)
        } else if error.is_builder() {
            ("CDN request configuration failed", false)
        } else if cert {
            ("CDN TLS certificate error", false)
        } else if error.is_timeout() {
            ("CDN network timeout", true)
        } else if renegotiation {
            ("CDN TLS renegotiation failed", true)
        } else if dns {
            ("CDN DNS lookup failed", true)
        } else if tls {
            ("CDN TLS handshake or transport failed", true)
        } else if error.is_connect() {
            ("CDN connection failed", true)
        } else if error.is_body() || error.is_decode() {
            ("CDN response body failed", true)
        } else {
            ("CDN HTTP transport failed", true)
        };
        Self::new(StatusCode::BAD_GATEWAY, reason, retryable)
    }

    fn response(self) -> HttpResult {
        let body = self.reason.as_bytes().to_vec();
        let content_range = if self.status == StatusCode::RANGE_NOT_SATISFIABLE {
            self.total.map(|total| format!("bytes */{total}"))
        } else {
            None
        };
        HttpResult {
            status: self.status.as_u16(),
            content_type: "text/plain; charset=utf-8".to_owned(),
            content_range,
            accept_ranges: false,
            body,
        }
    }
}

/// 代理返回给本机客户端的 HTTP 响应（尚未序列化）。
#[derive(Debug, Clone, PartialEq, Eq)]
struct HttpResult {
    status: u16,
    content_type: String,
    content_range: Option<String>,
    accept_ranges: bool,
    body: Vec<u8>,
}

fn media_response(body: Vec<u8>, content_type: &str, range: Option<(u64, u64, u64)>) -> HttpResult {
    let content_range = range.map(|(start, last, total)| format!("bytes {start}-{last}/{total}"));
    HttpResult {
        status: if range.is_some() { 206 } else { 200 },
        content_type: content_type.to_owned(),
        content_range,
        accept_ranges: true,
        body,
    }
}

/// Read only the required bytes. A 206 must have exactly its declared size;
/// a 200 may supply a prefix only when the full object length is known.
async fn read_bounded(
    response: &mut reqwest::Response,
    limit: u64,
    prefix: bool,
) -> Result<Vec<u8>, ProxyError> {
    let mut body = Vec::with_capacity(response.content_length().unwrap_or(0).min(limit) as usize);
    while let Some(chunk) = response.chunk().await.map_err(ProxyError::transport)? {
        let left = limit as usize - body.len();
        if chunk.len() > left && !prefix {
            return Err(ProxyError::bad_response("CDN returned too many bytes"));
        }
        body.extend_from_slice(&chunk[..chunk.len().min(left)]);
        if prefix && body.len() == limit as usize {
            break;
        }
    }
    Ok(body)
}

async fn fetch_audio(
    client: &reqwest::Client,
    url: &reqwest::Url,
    wanted: ByteRange,
    explicit_range: bool,
) -> Result<HttpResult, ProxyError> {
    let mut upstream = client
        .get(url.clone())
        .header(reqwest::header::USER_AGENT, MEDIA_USER_AGENT)
        .header(reqwest::header::REFERER, "https://www.bilibili.com/")
        .header(
            reqwest::header::RANGE,
            format!("bytes={}-{}", wanted.start, wanted.end),
        )
        .send()
        .await
        .map_err(ProxyError::transport)?;
    let status =
        StatusCode::from_u16(upstream.status().as_u16()).unwrap_or(StatusCode::BAD_GATEWAY);
    let header_range = upstream
        .headers()
        .get(reqwest::header::CONTENT_RANGE)
        .and_then(|value| value.to_str().ok())
        .map(str::to_owned);
    if !status.is_success() {
        let total = header_range
            .as_deref()
            .and_then(|s| s.strip_prefix("bytes */"))
            .and_then(|s| s.parse().ok());
        return Err(ProxyError::upstream(status, total));
    }
    let content_type = content_type_of(
        upstream
            .headers()
            .get(reqwest::header::CONTENT_TYPE)
            .and_then(|value| value.to_str().ok()),
    )
    .ok_or_else(|| ProxyError::bad_response("CDN returned non-media content"))?
    .to_owned();
    let length = upstream.content_length();
    if status == StatusCode::PARTIAL_CONTENT {
        let (last, total) = header_range
            .as_deref()
            .and_then(|s| parse_content_range(s, wanted))
            .ok_or_else(|| ProxyError::bad_response("invalid upstream Content-Range"))?;
        let expected = last - wanted.start + 1;
        if length.is_some_and(|n| n != expected) {
            return Err(ProxyError::bad_response("upstream range length mismatch"));
        }
        let body = read_bounded(&mut upstream, expected, false).await?;
        if body.len() as u64 != expected {
            return Err(ProxyError::bad_response("truncated upstream range"));
        }
        return Ok(media_response(
            body,
            &content_type,
            Some((wanted.start, last, total)),
        ));
    }
    if status != StatusCode::OK || wanted.start != 0 {
        // Never label bytes from offset zero as a nonzero requested offset.
        return Err(ProxyError::bad_response(
            "CDN did not honor requested byte range",
        ));
    }
    let cap = wanted.end.saturating_add(1).min(MAX_CHUNK);
    let prefix = length.is_some_and(|n| n > cap);
    let body = read_bounded(&mut upstream, cap, prefix).await?;
    let actual = body.len() as u64;
    let total = length.unwrap_or(actual);
    if actual == 0 || actual != total.min(cap) {
        return Err(ProxyError::bad_response("incomplete upstream audio"));
    }
    let range = (explicit_range || prefix).then_some((0, actual - 1, total));
    Ok(media_response(body, &content_type, range))
}

// ---------------------------------------------------------------------------
// loopback HTTP 监听
// ---------------------------------------------------------------------------

fn accept_loop(
    listener: TcpListener,
    inner: Weak<Inner>,
    stop: Arc<AtomicBool>,
    workers: Arc<Mutex<Vec<std::thread::JoinHandle<()>>>>,
) {
    while !stop.load(Ordering::Relaxed) {
        let Some(upgraded) = inner.upgrade() else {
            break;
        };
        match listener.accept() {
            Ok((stream, _)) => {
                let mut handles = workers.lock().unwrap_or_else(|p| p.into_inner());
                handles.retain(|handle| !handle.is_finished());
                handles.push(std::thread::spawn(move || {
                    handle_connection(stream, upgraded);
                }));
            }
            // 监听套接字是 non-blocking 的，没活干就报错，这是常态；其它瞬时错误也继续转，
            // 只有退出标志（或 AudioProxy 全部释放）能把这个线程收掉。
            Err(_) => {
                drop(upgraded);
                std::thread::sleep(Duration::from_millis(2));
            }
        }
    }
}

fn handle_connection(mut stream: TcpStream, inner: Arc<Inner>) {
    // Windows 的坑：accept 出来的套接字会继承监听套接字的非阻塞模式，
    // 不切回阻塞的话第一次 read 就是 WSAEWOULDBLOCK。
    let _ = stream.set_nonblocking(false);
    let _ = stream.set_read_timeout(Some(READ_TIMEOUT));
    let _ = stream.set_write_timeout(Some(WRITE_TIMEOUT));
    let Some(head) = read_head(&mut stream) else {
        return;
    };
    let Some(request) = parse_request(&head) else {
        let bad = ProxyError::new(StatusCode::BAD_REQUEST, "malformed audio request", false);
        write_response(&mut stream, &bad.response(), false);
        return;
    };
    let head_only = request.method == "HEAD";
    let proxy = AudioProxy { inner };
    let response = proxy.serve(&request);
    write_response(&mut stream, &response, head_only);
}

fn read_head(stream: &mut TcpStream) -> Option<Vec<u8>> {
    let mut head = Vec::with_capacity(1024);
    let mut chunk = [0_u8; 1024];
    loop {
        if head.windows(4).any(|window| window == b"\r\n\r\n") {
            return Some(head);
        }
        if head.len() >= MAX_HEAD {
            return None;
        }
        let read = stream.read(&mut chunk).ok()?;
        if read == 0 {
            return None;
        }
        head.extend_from_slice(&chunk[..read]);
        if head.len() > MAX_HEAD {
            return None;
        }
    }
}

#[derive(Debug)]
struct IncomingRequest {
    method: String,
    path: String,
    range: Option<Vec<u8>>,
}

fn trim_ascii(mut bytes: &[u8]) -> &[u8] {
    while let Some((first, rest)) = bytes.split_first() {
        if first.is_ascii_whitespace() {
            bytes = rest;
        } else {
            break;
        }
    }
    while let Some((last, rest)) = bytes.split_last() {
        if last.is_ascii_whitespace() {
            bytes = rest;
        } else {
            break;
        }
    }
    bytes
}

fn parse_request(head: &[u8]) -> Option<IncomingRequest> {
    let mut lines = head
        .split(|&byte| byte == b'\n')
        .map(|line| line.strip_suffix(b"\r").unwrap_or(line));
    let request_line = lines.next()?;
    let mut parts = request_line.split(|&byte| byte == b' ');
    let method = std::str::from_utf8(parts.next()?).ok()?.to_owned();
    let target = std::str::from_utf8(parts.next()?).ok()?;
    parts.next()?;
    let path = target
        .split(['?', '#'])
        .next()
        .unwrap_or_default()
        .to_owned();
    let mut range = None;
    for line in lines {
        if line.is_empty() {
            break;
        }
        let Some(colon) = line.iter().position(|&byte| byte == b':') else {
            continue;
        };
        let name = &line[..colon];
        if name.eq_ignore_ascii_case(b"range") && range.is_none() {
            range = Some(trim_ascii(&line[colon + 1..]).to_vec());
        }
    }
    Some(IncomingRequest {
        method,
        path,
        range,
    })
}

fn status_reason(status: u16) -> &'static str {
    match status {
        200 => "OK",
        206 => "Partial Content",
        400 => "Bad Request",
        401 => "Unauthorized",
        403 => "Forbidden",
        404 => "Not Found",
        405 => "Method Not Allowed",
        408 => "Request Timeout",
        410 => "Gone",
        416 => "Range Not Satisfiable",
        429 => "Too Many Requests",
        451 => "Unavailable For Legal Reasons",
        500 => "Internal Server Error",
        502 => "Bad Gateway",
        503 => "Service Unavailable",
        504 => "Gateway Timeout",
        _ => "Unknown",
    }
}

fn write_response(stream: &mut TcpStream, response: &HttpResult, head_only: bool) {
    let mut head = format!(
        "HTTP/1.1 {} {}\r\n",
        response.status,
        status_reason(response.status)
    );
    head.push_str("cache-control: no-store\r\n");
    if response.accept_ranges {
        head.push_str("accept-ranges: bytes\r\n");
    }
    if let Some(range) = &response.content_range {
        head.push_str(&format!("content-range: {range}\r\n"));
    }
    head.push_str(&format!("content-type: {}\r\n", response.content_type));
    head.push_str(&format!("content-length: {}\r\n", response.body.len()));
    head.push_str("connection: close\r\n\r\n");
    let _ = stream.write_all(head.as_bytes());
    if !head_only {
        let _ = stream.write_all(&response.body);
    }
    let _ = stream.flush();
}

// ---------------------------------------------------------------------------
// C ABI
// ---------------------------------------------------------------------------

const FALLBACK_JSON: &str =
    r#"{"ok":false,"result":null,"error":"zt_core internal error","code":"internal"}"#;

struct AudioError {
    error: String,
    code: &'static str,
}

impl AudioError {
    fn bad(error: impl Into<String>) -> Self {
        Self {
            error: error.into(),
            code: "bad_request",
        }
    }

    fn internal(error: impl Into<String>) -> Self {
        Self {
            error: error.into(),
            code: "internal",
        }
    }
}

fn ok_reply(result: Value) -> String {
    json!({ "ok": true, "result": result }).to_string()
}

fn fail_reply(error: impl Into<String>, code: &'static str) -> String {
    json!({ "ok": false, "result": Value::Null, "error": error.into(), "code": code }).to_string()
}

/// 包住一个 FFI 调用：panic 不外溢，兜底也是合法 JSON。
fn guarded(build: impl FnOnce() -> String) -> *mut c_char {
    let text = match std::panic::catch_unwind(std::panic::AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => FALLBACK_JSON.to_owned(),
    };
    into_c_string(text)
}

fn request_args(request_json: *const c_char) -> Result<Value, String> {
    let raw = crate::db::c_text(request_json, "request_json")?;
    let parsed: Value = serde_json::from_str(raw)
        .map_err(|error| format!("request_json is not valid JSON: {error}"))?;
    match parsed {
        Value::Object(_) => Ok(parsed),
        Value::Null => Ok(json!({})),
        _ => Err("request_json must be a JSON object".to_owned()),
    }
}

fn optional_str<'a>(args: &'a Value, key: &str) -> Result<Option<&'a str>, AudioError> {
    match args.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::String(value)) => Ok(Some(value)),
        Some(_) => Err(AudioError::bad(format!("\"{key}\" must be a string"))),
    }
}

fn optional_u64(args: &Value, key: &str) -> Result<Option<u64>, AudioError> {
    match args.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(value) => value
            .as_u64()
            .map(Some)
            .ok_or_else(|| AudioError::bad(format!("\"{key}\" must be a non-negative integer"))),
    }
}

fn optional_i64(args: &Value, key: &str) -> Result<Option<i64>, AudioError> {
    match args.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(value) => value
            .as_i64()
            .map(Some)
            .ok_or_else(|| AudioError::bad(format!("\"{key}\" must be an integer"))),
    }
}

/// 过滤 / 去重 / 封顶 CDN 镜像地址（与 `bili_resolve` 注册前的口径一致）。
fn accepted_mirrors(raw_urls: &[Value]) -> Result<Vec<reqwest::Url>, AudioError> {
    let mut urls: Vec<reqwest::Url> = Vec::new();
    for item in raw_urls {
        let text = item
            .as_str()
            .ok_or_else(|| AudioError::bad("\"urls\" must be an array of strings"))?;
        if let Some(url) = bili_audio_url(text) {
            if !urls.contains(&url) {
                urls.push(url);
            }
            if urls.len() == MAX_MIRRORS {
                break;
            }
        }
    }
    if urls.is_empty() {
        return Err(AudioError::bad("urls 中没有可用的 B 站音频地址"));
    }
    Ok(urls)
}

fn register_from_args(args: &Value) -> Result<Value, AudioError> {
    let raw_urls = args
        .get("urls")
        .and_then(Value::as_array)
        .ok_or_else(|| AudioError::bad("\"urls\" must be an array of strings"))?;
    let urls = accepted_mirrors(raw_urls)?;
    let rendition = optional_i64(args, "rendition")?.unwrap_or(0);
    let cid = optional_u64(args, "cid")?.unwrap_or(0);
    let index = optional_u64(args, "index")?.unwrap_or(0) as usize;
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|value| value.as_nanos())
        .unwrap_or_default();
    let bvid = optional_str(args, "bvid")?.unwrap_or("audio");
    let token = match optional_str(args, "token")? {
        Some(token) => token.to_owned(),
        None => make_token(bvid, cid, nanos, index),
    };
    if !safe_id(&token) {
        return Err(AudioError::bad("invalid audio token"));
    }
    let group = match optional_str(args, "group")? {
        Some(group) => group.to_owned(),
        None => {
            let generated = format!("{}-{cid}-{nanos:x}", sanitize_part(bvid, "audio"));
            if safe_id(&generated) {
                generated
            } else {
                format!("group-{nanos:x}")
            }
        }
    };
    if !safe_id(&group) {
        return Err(AudioError::bad("invalid audio rendition group"));
    }
    let mirrors = urls.len();
    let proxy = global();
    let url = proxy
        .register_with_group(&group, token.clone(), urls, rendition)
        .map_err(AudioError::internal)?;
    Ok(json!({
        "url": url,
        "token": token,
        "group": group,
        "mirrors": mirrors,
        "port": proxy.local_port(),
    }))
}

/// 注册一条音轨的镜像组，返回本机代理地址。协议见模块注释。
#[no_mangle]
pub extern "C" fn zt_core_bili_audio_register(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        let args = match request_args(request_json) {
            Ok(args) => args,
            Err(error) => return fail_reply(error, "bad_request"),
        };
        match register_from_args(&args) {
            Ok(result) => ok_reply(result),
            Err(failure) => fail_reply(failure.error, failure.code),
        }
    })
}

fn unregister_from_args(args: &Value) -> Result<Value, AudioError> {
    let proxy = global();
    let mut removed = 0_usize;
    let mut any = false;
    if let Some(token) = optional_str(args, "token")? {
        any = true;
        if proxy.unregister_token(token) {
            removed += 1;
        }
    }
    match args.get("tokens") {
        None | Some(Value::Null) => {}
        Some(Value::Array(items)) => {
            any = true;
            for item in items {
                let Some(token) = item.as_str() else {
                    return Err(AudioError::bad("\"tokens\" must be an array of strings"));
                };
                if proxy.unregister_token(token) {
                    removed += 1;
                }
            }
        }
        Some(_) => return Err(AudioError::bad("\"tokens\" must be an array of strings")),
    }
    if let Some(group) = optional_str(args, "group")? {
        any = true;
        removed += proxy.unregister_group(group);
    }
    if !any {
        return Err(AudioError::bad(
            "request must carry \"token\", \"tokens\" or \"group\"",
        ));
    }
    Ok(json!({ "removed": removed }))
}

/// 注销音轨注册项（按 token / tokens / group）。协议见模块注释。
#[no_mangle]
pub extern "C" fn zt_core_bili_audio_unregister(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        let args = match request_args(request_json) {
            Ok(args) => args,
            Err(error) => return fail_reply(error, "bad_request"),
        };
        match unregister_from_args(&args) {
            Ok(result) => ok_reply(result),
            Err(failure) => fail_reply(failure.error, failure.code),
        }
    })
}

/// 启动（或复用）loopback 监听。入参 `{ "port": 0 }`，返回 `{ "running": true, "port": n }`。
#[no_mangle]
pub extern "C" fn zt_core_bili_audio_start(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        let args = match request_args(request_json) {
            Ok(args) => args,
            Err(error) => return fail_reply(error, "bad_request"),
        };
        let port = match optional_u64(&args, "port") {
            Ok(Some(port)) if port <= u64::from(u16::MAX) => port as u16,
            Ok(Some(_)) => {
                return fail_reply("\"port\" must be between 0 and 65535", "bad_request")
            }
            Ok(None) => 0,
            Err(error) => return fail_reply(error.error, error.code),
        };
        match global().start(port) {
            Ok(port) => ok_reply(json!({ "running": true, "port": port })),
            Err(error) => fail_reply(error, "internal"),
        }
    })
}

/// 停止监听并清空注册表。
#[no_mangle]
pub extern "C" fn zt_core_bili_audio_stop(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        if let Err(error) = request_args(request_json) {
            return fail_reply(error, "bad_request");
        }
        global().stop();
        ok_reply(json!(true))
    })
}

/// 查询监听与注册表状态。
#[no_mangle]
pub extern "C" fn zt_core_bili_audio_status(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        if let Err(error) = request_args(request_json) {
            return fail_reply(error, "bad_request");
        }
        let proxy = global();
        let port = proxy.local_port();
        ok_reply(json!({
            "running": port.is_some(),
            "port": port,
            "entries": proxy.entries_count(),
            "groups": proxy.groups_count(),
            "tls": proxy.tls_backend(),
        }))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::{CStr, CString};
    use std::net::SocketAddr;
    use std::sync::atomic::AtomicBool;
    use std::thread::JoinHandle;

    // ==== 纯逻辑 ====

    #[test]
    fn absolute_ranges_respect_end_and_cap() {
        assert_eq!(
            wanted_range(None).unwrap(),
            ByteRange {
                start: 0,
                end: MAX_CHUNK - 1
            }
        );
        assert_eq!(
            wanted_range(Some("bytes=1000-")).unwrap(),
            ByteRange {
                start: 1000,
                end: 1000 + MAX_CHUNK - 1
            }
        );
        assert_eq!(
            wanted_range(Some("bytes=1000-1999")).unwrap(),
            ByteRange {
                start: 1000,
                end: 1999
            }
        );
        for value in [
            "items=5-",
            "bytes=abc-",
            "bytes=-500",
            "bytes=5-4",
            "bytes=0-10,20-30",
        ] {
            assert!(wanted_range(Some(value)).is_err(), "{value}");
        }
    }

    #[test]
    fn content_range_requires_matching_offset_and_real_total() {
        let wanted = ByteRange {
            start: 100,
            end: 199,
        };
        assert_eq!(
            parse_content_range("bytes 100-149/150", wanted),
            Some((149, 150))
        );
        for value in [
            "bytes 0-99/150",
            "bytes 100-200/300",
            "bytes 100-99/150",
            "bytes 100-149/149",
            "bytes 100-149/*",
        ] {
            assert_eq!(parse_content_range(value, wanted), None, "{value}");
        }
    }

    #[test]
    fn health_orders_distinct_hosts_and_recovers_without_discarding_candidates() {
        let mut health = CdnHealth::default();
        let now = Instant::now();
        let urls: Vec<_> = [
            "https://a.bilivideo.com/audio?x=1",
            "https://a.bilivideo.com/audio?x=2",
            "https://b.bilivideo.com/audio",
            "https://c.bilivideo.com/audio",
        ]
        .into_iter()
        .map(|url| reqwest::Url::parse(url).unwrap())
        .collect();
        assert_eq!(health.order(&urls, 0, now), vec![0, 2, 3, 1]);
        health.record("a.bilivideo.com", now, None);
        health.record("b.bilivideo.com", now, Some((1024 * 1024, 100)));
        assert_eq!(health.order(&urls, 0, now), vec![2, 3, 0, 1]);
        health.record("a.bilivideo.com", now, Some((1024 * 1024, 80)));
        assert_eq!(health.order(&urls, 0, now)[0], 0);
        assert_eq!(health.order(&urls, 0, now + HEALTH_TTL), vec![0, 2, 3, 1]);
    }

    #[test]
    fn authorization_denial_is_shared_only_within_one_resolution() {
        let group = RenditionGroup::default();
        let next = group.clone();
        assert!(next.denial().is_none());
        group.deny(&ProxyError::upstream(StatusCode::FORBIDDEN, None));
        assert_eq!(next.denial().unwrap().status, StatusCode::FORBIDDEN);
        assert!(RenditionGroup::default().denial().is_none());
    }

    #[test]
    fn forbidden_is_plain_error_never_partial_audio() {
        let error = ProxyError::upstream(StatusCode::FORBIDDEN, None);
        assert!(!error.retryable);
        let response = error.response();
        assert_eq!(response.status, 403);
        assert_eq!(response.content_type, "text/plain; charset=utf-8");
        assert!(response.content_range.is_none());
        assert!(!response.accept_ranges);
        assert!(ProxyError::upstream(StatusCode::BAD_GATEWAY, None).retryable);
        let full = ProxyError {
            total: Some(10),
            ..ProxyError::upstream(StatusCode::RANGE_NOT_SATISFIABLE, Some(10))
        };
        assert_eq!(full.response().content_range.as_deref(), Some("bytes */10"));
    }

    #[test]
    fn content_types_and_range_responses_are_consistent() {
        assert_eq!(
            content_type_of(Some("application/octet-stream")),
            Some("audio/mp4")
        );
        assert_eq!(content_type_of(None), Some("audio/mp4"));
        assert_eq!(content_type_of(Some("text/html")), None);
        assert_eq!(content_type_of(Some("application/json")), None);
        let response = media_response(vec![1, 2], "audio/mp4", Some((3, 4, 5)));
        assert_eq!(response.status, 206);
        assert_eq!(response.content_range.as_deref(), Some("bytes 3-4/5"));
        assert_eq!(response.body.len(), 2);
        assert!(response.accept_ranges);
        let full = media_response(vec![1, 2], "audio/mp4", None);
        assert_eq!(full.status, 200);
        assert!(full.content_range.is_none());
    }

    #[test]
    fn request_parsing_reads_method_path_and_range_case_insensitively() {
        let head =
            b"GET /audio/tok-1?x=1 HTTP/1.1\r\nHost: 127.0.0.1\r\nRANGE:  bytes=2-5 \r\n\r\n";
        let request = parse_request(head).unwrap();
        assert_eq!(request.method, "GET");
        assert_eq!(request.path, "/audio/tok-1");
        assert_eq!(request.range.as_deref(), Some(&b"bytes=2-5"[..]));
        let head = b"HEAD /audio/tok-2 HTTP/1.1\r\n\r\n";
        let request = parse_request(head).unwrap();
        assert_eq!(request.method, "HEAD");
        assert_eq!(request.path, "/audio/tok-2");
        assert!(request.range.is_none());
        assert!(parse_request(b"garbage").is_none());
    }

    // ==== loopback fake CDN ====

    struct FakeCdn {
        address: SocketAddr,
        requests: Arc<Mutex<Vec<String>>>,
        stop: Arc<AtomicBool>,
        thread: Option<JoinHandle<()>>,
    }

    impl FakeCdn {
        fn start(responses: Vec<Vec<u8>>) -> Self {
            let listener = TcpListener::bind("127.0.0.1:0").expect("loopback listener");
            let address = listener.local_addr().unwrap();
            listener.set_nonblocking(true).unwrap();
            let queue = Arc::new(Mutex::new(responses));
            let requests = Arc::new(Mutex::new(Vec::new()));
            let stop = Arc::new(AtomicBool::new(false));
            let (thread_stop, thread_requests) = (stop.clone(), requests.clone());
            let thread = std::thread::spawn(move || {
                while !thread_stop.load(Ordering::Relaxed) {
                    match listener.accept() {
                        Ok((mut stream, _)) => {
                            // Windows: accept 出的套接字继承非阻塞模式，必须切回阻塞。
                            let _ = stream.set_nonblocking(false);
                            let _ = stream.set_read_timeout(Some(Duration::from_secs(5)));
                            let mut head = Vec::new();
                            let mut byte = [0_u8; 1];
                            while !head.ends_with(b"\r\n\r\n") {
                                match stream.read(&mut byte) {
                                    Ok(0) | Err(_) => break,
                                    Ok(_) => head.push(byte[0]),
                                }
                                if head.len() >= MAX_HEAD {
                                    break;
                                }
                            }
                            thread_requests
                                .lock()
                                .unwrap()
                                .push(String::from_utf8_lossy(&head).to_string());
                            let response = {
                                let mut queue = queue.lock().unwrap();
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
            Self {
                address,
                requests,
                stop,
                thread: Some(thread),
            }
        }

        fn url(&self, path: &str) -> reqwest::Url {
            reqwest::Url::parse(&format!("http://{}{path}", self.address)).unwrap()
        }

        fn requests(&self) -> Vec<String> {
            self.requests.lock().unwrap().clone()
        }
    }

    impl Drop for FakeCdn {
        fn drop(&mut self) {
            self.stop.store(true, Ordering::Relaxed);
            if let Some(thread) = self.thread.take() {
                let _ = thread.join();
            }
        }
    }

    fn cdn_response(status: &str, headers: &[(&str, &str)], body: &[u8]) -> Vec<u8> {
        let mut out = format!("HTTP/1.1 {status}\r\n");
        for (name, value) in headers {
            out.push_str(&format!("{name}: {value}\r\n"));
        }
        out.push_str(&format!(
            "Content-Length: {}\r\nConnection: close\r\n\r\n",
            body.len()
        ));
        let mut bytes = out.into_bytes();
        bytes.extend_from_slice(body);
        bytes
    }

    fn test_client() -> reqwest::Client {
        media_client_builder()
            .use_rustls_tls()
            .no_proxy()
            .timeout(Duration::from_secs(5))
            .build()
            .unwrap()
    }

    fn test_proxy() -> AudioProxy {
        AudioProxy::with_client(test_client(), "rustls-test")
    }

    fn http_client() -> reqwest::Client {
        reqwest::Client::builder()
            .no_proxy()
            .timeout(Duration::from_secs(5))
            .build()
            .unwrap()
    }

    // 原版 mock_response：一次性 loopback 上游，校验 Range/UA/Referer 且不带 Cookie。
    fn mock_response(raw: &'static str, requested: &'static str) -> (reqwest::Url, JoinHandle<()>) {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let thread = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            stream
                .set_read_timeout(Some(Duration::from_secs(5)))
                .unwrap();
            let mut request = Vec::new();
            let mut byte = [0_u8; 1];
            while !request.ends_with(b"\r\n\r\n") {
                assert!(request.len() < 16384);
                assert_eq!(stream.read(&mut byte).unwrap(), 1);
                request.push(byte[0]);
            }
            let request = String::from_utf8(request).unwrap().to_ascii_lowercase();
            assert!(request.contains(&format!("range: {requested}")));
            assert!(request.contains(&format!(
                "user-agent: {}",
                MEDIA_USER_AGENT.to_ascii_lowercase()
            )));
            assert!(request.contains("referer: https://www.bilibili.com/"));
            assert!(!request.contains("cookie:"));
            stream.write_all(raw.as_bytes()).unwrap();
        });
        (
            reqwest::Url::parse(&format!("http://{address}/audio")).unwrap(),
            thread,
        )
    }

    fn block_on<F: std::future::Future>(future: F) -> F::Output {
        crate::api::runtime()
            .expect("shared tokio runtime")
            .block_on(future)
    }

    // ==== 上游抓取（对照原 bili_audio 测试） ====

    #[test]
    fn blocked_redirect_remains_blocked_but_can_try_an_independent_mirror() {
        let client = test_client();
        let (url, thread) = mock_response(
            "HTTP/1.1 302 Found\r\nLocation: https://example.invalid/audio?signature=secret\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            "bytes=2-3",
        );
        let error = block_on(fetch_audio(
            &client,
            &url,
            ByteRange { start: 2, end: 3 },
            true,
        ))
        .unwrap_err();
        thread.join().unwrap();
        assert!(error.retryable);
        assert_eq!(error.reason, "CDN redirect failed or denied");
        let response = error.response();
        assert_eq!(response.status, 502);
        assert!(!String::from_utf8_lossy(&response.body).contains("secret"));
    }

    #[test]
    fn upstream_http_regression() {
        let client = test_client();
        let wanted = ByteRange { start: 2, end: 3 };
        let (url, thread) = mock_response(
            "HTTP/1.1 206 Partial Content\r\nContent-Type: audio/mp4\r\nContent-Range: bytes 2-3/4\r\nContent-Length: 2\r\nConnection: close\r\n\r\ncd",
            "bytes=2-3",
        );
        let response = block_on(fetch_audio(&client, &url, wanted, true)).unwrap();
        thread.join().unwrap();
        assert_eq!(response.status, 206);
        assert_eq!(response.body.as_slice(), b"cd");
        assert_eq!(response.content_range.as_deref(), Some("bytes 2-3/4"));

        let (url, thread) = mock_response(
            "HTTP/1.1 403 Forbidden\r\nContent-Type: text/html\r\nContent-Length: 6\r\nConnection: close\r\n\r\ndenied",
            "bytes=2-3",
        );
        let error = block_on(fetch_audio(&client, &url, wanted, true)).unwrap_err();
        thread.join().unwrap();
        assert_eq!(error.status, 403);
        assert!(!error.retryable);

        let (url, thread) = mock_response(
            "HTTP/1.1 200 OK\r\nContent-Type: audio/mp4\r\nContent-Length: 4\r\nConnection: close\r\n\r\nabcd",
            "bytes=2-3",
        );
        let error = block_on(fetch_audio(&client, &url, wanted, true)).unwrap_err();
        thread.join().unwrap();
        assert_eq!(error.status, 502);

        // 未显式要 Range 时，200 整对象作为 200 返回；显式 Range 时 200 前缀改标 206。
        let (url, thread) = mock_response(
            "HTTP/1.1 200 OK\r\nContent-Type: audio/mp4\r\nContent-Length: 4\r\nConnection: close\r\n\r\nabcd",
            "bytes=0-8388607",
        );
        let response = block_on(fetch_audio(
            &client,
            &url,
            wanted_range(None).unwrap(),
            false,
        ))
        .unwrap();
        thread.join().unwrap();
        assert_eq!(response.status, 200);
        assert_eq!(response.body.as_slice(), b"abcd");
        assert!(response.content_range.is_none());
    }

    // ==== 注册表 / token / 过期清理 ====

    #[test]
    fn tokens_are_path_safe_and_match_the_original_shape() {
        assert_eq!(
            make_token("BV1xx411c7mD", 123, 0xab, 2),
            "BV1xx411c7mD-123-ab-2"
        );
        assert_eq!(make_token("BV/..", 1, 0, 0), "BV-1-0-0");
        assert_eq!(make_token("", 0, 1, 0), "audio-0-1-0");
        assert!(safe_id("BV1xx411c7mD-123-ab-0"));
        assert!(!safe_id(""));
        assert!(!safe_id("../etc"));
        assert!(!safe_id("a/b"));
        assert!(!safe_id(&"a".repeat(129)));
    }

    #[test]
    fn registry_caps_entries_cleans_expired_tokens_and_shares_groups() {
        let proxy = test_proxy();
        let url = reqwest::Url::parse("https://upos-sz-mirrorcos.bilivideo.com/a.m4s").unwrap();
        let first = proxy
            .register_with_group("g1", "tok-a".into(), vec![url.clone()], 30280)
            .unwrap();
        assert!(first.starts_with("http://127.0.0.1:"));
        assert!(first.ends_with("/audio/tok-a"));
        let port = proxy.local_port().unwrap();
        assert_eq!(first, format!("http://127.0.0.1:{port}/audio/tok-a"));
        assert_eq!(proxy.entries_count(), 1);
        assert_eq!(proxy.groups_count(), 1);

        proxy
            .register_with_group("g1", "tok-b".into(), vec![url.clone()], 30216)
            .unwrap();
        assert_eq!(proxy.entries_count(), 2);
        assert_eq!(proxy.groups_count(), 1);
        assert_eq!(
            proxy.lookup("tok-a"),
            Some(EntryView {
                rendition: 30280,
                urls: 1,
                preferred: 0
            })
        );

        // 同组共享拒绝闸门：一条音轨被 403 拒绝，另一条立即得到同一个错误。
        let entry = proxy.lookup_entry("tok-a").unwrap();
        entry
            .group
            .deny(&ProxyError::upstream(StatusCode::FORBIDDEN, None));
        let other = proxy.lookup_entry("tok-b").unwrap();
        assert_eq!(other.group.denial().unwrap().status, StatusCode::FORBIDDEN);

        // 手动塞一条过期项：lookup 视作不存在，下一次注册时被 retain 清掉。
        let expired = Entry {
            rendition: 0,
            group_id: "gone".into(),
            group: RenditionGroup::default(),
            urls: vec![url.clone()],
            preferred: 0,
            expires: Instant::now()
                .checked_sub(Duration::from_secs(1))
                .unwrap_or_else(Instant::now),
        };
        proxy
            .inner
            .registry
            .lock()
            .unwrap()
            .entries
            .insert("tok-old".into(), expired);
        assert!(proxy.lookup("tok-old").is_none());
        assert_eq!(proxy.entries_count(), 3);
        proxy
            .register_with_group("g2", "tok-c".into(), vec![url.clone()], 64)
            .unwrap();
        assert_eq!(proxy.entries_count(), 3);
        assert!(!proxy
            .inner
            .registry
            .lock()
            .unwrap()
            .entries
            .contains_key("tok-old"));

        // 按 token 注销；同组最后一条删掉时组也清掉。
        assert!(proxy.unregister_token("tok-a"));
        assert!(!proxy.unregister_token("tok-a"));
        assert_eq!(proxy.unregister_group("g1"), 1);
        assert_eq!(proxy.entries_count(), 1);
        assert_eq!(proxy.groups_count(), 1);

        // 上限 MAX_ENTRIES：再注册超过上限后只保留最近的一批。
        for index in 0..70 {
            proxy
                .register_with_group("bulk", format!("bulk-{index}"), vec![url.clone()], 1)
                .unwrap();
        }
        assert_eq!(proxy.entries_count(), MAX_ENTRIES);
        assert!(proxy.lookup("bulk-69").is_some());
        assert!(proxy.lookup("bulk-0").is_none());
        assert_eq!(proxy.unregister_group("bulk"), MAX_ENTRIES);
        assert_eq!(proxy.entries_count(), 0);
        assert_eq!(proxy.groups_count(), 0);

        // 非法 token / 空 urls 被拒绝。
        assert!(proxy
            .register_with_group("g", "../bug".into(), vec![url.clone()], 0)
            .is_err());
        assert!(proxy
            .register_with_group("g", "tok".into(), Vec::new(), 0)
            .is_err());
        proxy.stop();
        assert!(proxy.local_port().is_none());
    }

    // ==== loopback 端到端 ====

    #[test]
    fn proxy_forwards_range_requests_with_media_headers() {
        let body = b"0123456789abcdef";
        let cdn = FakeCdn::start(vec![cdn_response(
            "206 Partial Content",
            &[
                ("Content-Type", "audio/mp4"),
                ("Content-Range", "bytes 2-5/16"),
            ],
            b"2345",
        )]);
        let proxy = test_proxy();
        let port = proxy.start(0).unwrap();
        let token = "BV1xx411c7mD-123-ab-0".to_owned();
        let url = proxy
            .register_with_group("g1", token.clone(), vec![cdn.url("/audio.m4s")], 30280)
            .unwrap();
        assert_eq!(url, format!("http://127.0.0.1:{port}/audio/{token}"));

        let client = http_client();
        let response =
            block_on(async { client.get(&url).header("range", "bytes=2-5").send().await }).unwrap();
        assert_eq!(response.status(), 206);
        assert_eq!(response.headers()["content-type"], "audio/mp4");
        assert_eq!(response.headers()["content-range"], "bytes 2-5/16");
        assert_eq!(response.headers()["accept-ranges"], "bytes");
        assert_eq!(response.headers()["cache-control"], "no-store");
        assert_eq!(response.headers()["content-length"], "4");
        let got = block_on(response.bytes()).unwrap();
        assert_eq!(got.as_ref(), &body[2..6]);

        let requests = cdn.requests();
        assert_eq!(requests.len(), 1);
        let head = requests[0].to_ascii_lowercase();
        assert!(head.starts_with("get /audio.m4s http/1.1\r\n"), "{head}");
        assert!(head.contains("range: bytes=2-5\r\n"), "{head}");
        assert!(
            head.contains(&format!(
                "user-agent: {}\r\n",
                MEDIA_USER_AGENT.to_ascii_lowercase()
            )),
            "{head}"
        );
        assert!(
            head.contains("referer: https://www.bilibili.com/\r\n"),
            "{head}"
        );
        assert!(!head.contains("cookie:"), "{head}");

        proxy.stop();
        assert!(proxy.local_port().is_none());
        let after = block_on(async { client.get(&url).send().await });
        assert!(after.is_err(), "stopped proxy must not accept connections");
    }

    #[test]
    fn proxy_handles_head_method_without_a_body() {
        let cdn = FakeCdn::start(vec![cdn_response(
            "206 Partial Content",
            &[
                ("Content-Type", "audio/mp4"),
                ("Content-Range", "bytes 0-3/16"),
            ],
            b"0123",
        )]);
        let proxy = test_proxy();
        proxy.start(0).unwrap();
        let url = proxy
            .register_with_group("g1", "tok-head".into(), vec![cdn.url("/audio.m4s")], 30280)
            .unwrap();
        let client = http_client();
        let response =
            block_on(async { client.head(&url).header("range", "bytes=0-3").send().await })
                .unwrap();
        assert_eq!(response.status(), 206);
        assert_eq!(response.headers()["content-range"], "bytes 0-3/16");
        assert_eq!(response.headers()["content-length"], "4");
        assert_eq!(response.headers()["accept-ranges"], "bytes");
        let got = block_on(response.bytes()).unwrap();
        assert!(got.is_empty());
        proxy.stop();
    }

    #[test]
    fn proxy_switches_mirror_after_transport_failure() {
        let broken = FakeCdn::start(vec![
            b"HTTP/1.1 200 OK\r\nContent-Type: audio/mp4\r\nContent-Length: 10\r\nConnection: close\r\n\r\nab".to_vec(),
        ]);
        let healthy = FakeCdn::start(vec![cdn_response(
            "206 Partial Content",
            &[
                ("Content-Type", "audio/mp4"),
                ("Content-Range", "bytes 0-3/16"),
            ],
            b"0123",
        )]);
        let proxy = test_proxy();
        proxy.start(0).unwrap();
        let url = proxy
            .register_with_group(
                "g1",
                "tok-switch".into(),
                vec![broken.url("/first.m4s"), healthy.url("/second.m4s")],
                30280,
            )
            .unwrap();
        let client = http_client();
        let response =
            block_on(async { client.get(&url).header("range", "bytes=0-3").send().await }).unwrap();
        assert_eq!(response.status(), 206);
        assert_eq!(response.headers()["content-range"], "bytes 0-3/16");
        assert_eq!(block_on(response.bytes()).unwrap().as_ref(), b"0123");
        assert_eq!(broken.requests().len(), 1);
        assert_eq!(healthy.requests().len(), 1);
        // 失败后的镜像被记住，后续 Range 优先打它（即使两个 URL 在测试里同 host）。
        assert_eq!(proxy.lookup("tok-switch").unwrap().preferred, 1);
        proxy.stop();
    }

    #[test]
    fn proxy_surfaces_cdn_denial_and_shares_it_within_group() {
        let cdn = FakeCdn::start(vec![
            cdn_response("403 Forbidden", &[("Content-Type", "text/html")], b"denied"),
            cdn_response(
                "206 Partial Content",
                &[
                    ("Content-Type", "audio/mp4"),
                    ("Content-Range", "bytes 0-1/16"),
                ],
                b"01",
            ),
        ]);
        let proxy = test_proxy();
        proxy.start(0).unwrap();
        let urls = vec![cdn.url("/audio.m4s")];
        let first = proxy
            .register_with_group("g1", "tok-1".into(), urls.clone(), 30280)
            .unwrap();
        let second = proxy
            .register_with_group("g1", "tok-2".into(), urls, 30216)
            .unwrap();
        let client = http_client();
        let response =
            block_on(async { client.get(&first).header("range", "bytes=0-1").send().await })
                .unwrap();
        assert_eq!(response.status(), 403);
        assert_eq!(
            response.headers()["content-type"],
            "text/plain; charset=utf-8"
        );
        assert!(response.headers().get("content-range").is_none());
        assert_eq!(
            block_on(response.text()).unwrap(),
            "CDN rejected audio request"
        );
        // 同分辨率另一条音轨直接拿到同一个拒绝，不再打扰 CDN。
        let other = block_on(async {
            client
                .get(&second)
                .header("range", "bytes=0-1")
                .send()
                .await
        })
        .unwrap();
        assert_eq!(other.status(), 403);
        assert_eq!(
            block_on(other.text()).unwrap(),
            "CDN rejected audio request"
        );
        assert_eq!(cdn.requests().len(), 1);
        proxy.stop();
    }

    #[test]
    fn proxy_rejects_bad_requests_and_unknown_tokens() {
        let body = b"0123456789abcdef";
        let cdn = FakeCdn::start(vec![cdn_response(
            "206 Partial Content",
            &[
                ("Content-Type", "audio/mp4"),
                ("Content-Range", "bytes 0-15/16"),
            ],
            body,
        )]);
        let proxy = test_proxy();
        let port = proxy.start(0).unwrap();
        let url = proxy
            .register_with_group("g1", "tok-ok".into(), vec![cdn.url("/a.m4s")], 1)
            .unwrap();
        let client = http_client();

        let invalid =
            block_on(async { client.get(&url).header("range", "bytes=abc-").send().await })
                .unwrap();
        assert_eq!(invalid.status(), 416);
        assert!(invalid.headers().get("content-range").is_none());
        assert_eq!(
            block_on(invalid.text()).unwrap(),
            "unsupported or invalid byte range"
        );

        let unknown = block_on(async {
            client
                .get(format!("http://127.0.0.1:{port}/audio/missing"))
                .send()
                .await
        })
        .unwrap();
        assert_eq!(unknown.status(), 410);
        assert_eq!(
            block_on(unknown.text()).unwrap(),
            "audio address expired; replay the track"
        );

        let post = block_on(async { client.post(&url).send().await }).unwrap();
        assert_eq!(post.status(), 405);
        assert_eq!(
            block_on(post.text()).unwrap(),
            "unsupported audio request method"
        );

        // 以上错误都没打扰上游；正常整段请求（无 Range）代理也会向上游要 `bytes=0-…`，
        // CDN 回 206 就原样转 206（与原实现一致）。
        assert!(cdn.requests().is_empty());
        let full = block_on(async { client.get(&url).send().await }).unwrap();
        assert_eq!(full.status(), 206);
        assert_eq!(full.headers()["content-range"], "bytes 0-15/16");
        assert_eq!(full.headers()["content-length"], "16");
        assert_eq!(block_on(full.bytes()).unwrap().as_ref(), body);
        proxy.stop();
    }

    // ==== C ABI ====

    fn take_string(ptr: *mut c_char) -> String {
        assert!(!ptr.is_null());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        text
    }

    fn call_ffi(function: extern "C" fn(*const c_char) -> *mut c_char, request: &str) -> Value {
        let request = CString::new(request).unwrap();
        let reply = take_string(function(request.as_ptr()));
        serde_json::from_str(&reply).expect("FFI reply is valid JSON")
    }

    struct AudioGuard {
        _db: std::sync::MutexGuard<'static, ()>,
    }

    impl Drop for AudioGuard {
        fn drop(&mut self) {
            let request = CString::new("{}").unwrap();
            let _ = take_string(zt_core_bili_audio_stop(request.as_ptr()));
        }
    }

    fn audio_test_guard() -> AudioGuard {
        let db = crate::db::ffi_test_guard();
        let request = CString::new("{}").unwrap();
        let _ = take_string(zt_core_bili_audio_stop(request.as_ptr()));
        AudioGuard { _db: db }
    }

    #[test]
    fn audio_abi_registers_unregisters_and_reports_status() {
        let _guard = audio_test_guard();
        let registered = call_ffi(
            zt_core_bili_audio_register,
            r#"{"urls":["https://upos-sz-mirrorcos.bilivideo.com/a.m4s","https://upos-sz-mirrorali.bilivideo.com/a.m4s","https://evil.example/a.m4s","https://upos-sz-mirrorcos.bilivideo.com/a.m4s"],"rendition":30280,"bvid":"BV1xx411c7mD","cid":123,"group":"g1"}"#,
        );
        assert_eq!(registered["ok"], json!(true), "{registered}");
        let result = &registered["result"];
        let url = result["url"].as_str().unwrap();
        let token = result["token"].as_str().unwrap();
        assert!(url.starts_with("http://127.0.0.1:"), "{url}");
        assert!(url.ends_with(&format!("/audio/{token}")), "{url}");
        assert!(token.starts_with("BV1xx411c7mD-123-"), "{token}");
        assert_eq!(result["mirrors"], json!(2));
        assert_eq!(result["group"], json!("g1"));
        let port = result["port"].as_u64().unwrap();
        assert!(url.starts_with(&format!("http://127.0.0.1:{port}/audio/")));

        let second = call_ffi(
            zt_core_bili_audio_register,
            r#"{"urls":["https://upos-sz-mirrorcos.bilivideo.com/b.m4s"],"rendition":30216,"token":"tok-b","group":"g1"}"#,
        );
        assert_eq!(second["ok"], json!(true), "{second}");
        assert_eq!(
            second["result"]["url"],
            json!(format!("http://127.0.0.1:{port}/audio/tok-b"))
        );

        let status = call_ffi(zt_core_bili_audio_status, "{}");
        assert_eq!(status["ok"], json!(true));
        assert_eq!(status["result"]["running"], json!(true));
        assert_eq!(status["result"]["port"], json!(port));
        assert_eq!(status["result"]["entries"], json!(2));
        assert_eq!(status["result"]["groups"], json!(1));
        assert_eq!(status["result"]["tls"], json!("rustls"));

        let removed = call_ffi(
            zt_core_bili_audio_unregister,
            &json!({ "token": token }).to_string(),
        );
        assert_eq!(removed["ok"], json!(true));
        assert_eq!(removed["result"]["removed"], json!(1));
        assert_eq!(
            call_ffi(zt_core_bili_audio_status, "{}")["result"]["entries"],
            json!(1)
        );

        let removed = call_ffi(
            zt_core_bili_audio_unregister,
            r#"{"tokens":["tok-b","missing"],"group":"g1"}"#,
        );
        assert_eq!(removed["result"]["removed"], json!(1));
        assert_eq!(
            call_ffi(zt_core_bili_audio_status, "{}")["result"]["entries"],
            json!(0)
        );
        assert_eq!(
            call_ffi(zt_core_bili_audio_status, "{}")["result"]["groups"],
            json!(0)
        );

        let stopped = call_ffi(zt_core_bili_audio_stop, "{}");
        assert_eq!(stopped["result"], json!(true));
        let status = call_ffi(zt_core_bili_audio_status, "{}");
        assert_eq!(status["result"]["running"], json!(false));
        assert_eq!(status["result"]["port"], Value::Null);
    }

    #[test]
    fn audio_abi_rejects_degenerate_inputs_as_json() {
        let _guard = audio_test_guard();
        let bad_urls = call_ffi(
            zt_core_bili_audio_register,
            r#"{"urls":["https://evil.example/a.m4s","http://upos-sz-mirrorcos.bilivideo.com/a.m4s"]}"#,
        );
        assert_eq!(bad_urls["ok"], json!(false));
        assert_eq!(bad_urls["code"], json!("bad_request"));
        assert!(call_ffi(zt_core_bili_audio_register, "not json")["ok"] == json!(false));
        let null = take_string(zt_core_bili_audio_register(std::ptr::null()));
        assert!(null.contains("\"ok\":false"), "{null}");
        let bad_token = call_ffi(
            zt_core_bili_audio_register,
            r#"{"urls":["https://upos-sz-mirrorcos.bilivideo.com/a.m4s"],"token":"../x"}"#,
        );
        assert_eq!(bad_token["code"], json!("bad_request"));
        let missing = call_ffi(zt_core_bili_audio_unregister, "{}");
        assert_eq!(missing["code"], json!("bad_request"));
        let bad_port = call_ffi(zt_core_bili_audio_start, r#"{"port":70000}"#);
        assert_eq!(bad_port["code"], json!("bad_request"));
        let started = call_ffi(zt_core_bili_audio_start, r#"{"port":0}"#);
        assert_eq!(started["ok"], json!(true));
        assert!(started["result"]["port"].as_u64().unwrap() > 0);
    }
}
