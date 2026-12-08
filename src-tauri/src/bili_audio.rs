//! Bilibili audio proxy for the desktop WebView. Only server-supplied HTTPS CDN
//! URLs are registered; no cookies or signed URLs are exposed to logs or the UI.
use std::collections::HashMap;
use std::error::Error as _;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use tauri::http::{Request, Response, StatusCode};
use tauri::{Manager, Runtime, UriSchemeResponder};

pub const SCHEME: &str = "biliaudio";
const MAX_CHUNK: u64 = 8 * 1024 * 1024;
const ENTRY_TTL: Duration = Duration::from_secs(2 * 60 * 60);
const MAX_ENTRIES: usize = 64;
pub(crate) const MAX_MIRRORS: usize = 6;
const HEALTH_TTL: Duration = Duration::from_secs(600);
const MAX_HEALTH_HOSTS: usize = 128;
// Same CDN media-request profile as the existing Android Media3 implementation.
// Keep APP_USER_AGENT for the app's other APIs.
const MEDIA_USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";

/// A terminal CDN denial applies to all renditions from this resolution.
/// No credentials or URL are stored in this gate.
#[derive(Clone, Default)]
pub(crate) struct RenditionGroup(Arc<Mutex<Option<(StatusCode, &'static str)>>>);

impl RenditionGroup {
    fn denial(&self) -> Option<ProxyError> {
        self.0.lock().ok().and_then(|value| *value).map(|(status, reason)| ProxyError::new(status, reason, false))
    }
    fn deny(&self, error: &ProxyError) {
        if let Ok(mut value) = self.0.lock() { *value = Some((error.status, error.reason)); }
    }
}

#[derive(Clone)]
struct Entry {
    rendition: i64,
    group: RenditionGroup,
    urls: Vec<reqwest::Url>,
    preferred: usize,
    expires: Instant,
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
        self.hosts.retain(|_, h| now.saturating_duration_since(h.updated) < HEALTH_TTL);
        if self.hosts.len() >= MAX_HEALTH_HOSTS && !self.hosts.contains_key(host) {
            if let Some(old) = self.hosts.iter().min_by_key(|(_, h)| h.updated).map(|(k, _)| k.clone()) {
                self.hosts.remove(&old);
            }
        }
        let health = self.hosts.entry(host.to_owned()).or_insert(HostHealth {
            updated: now, failures: 0, successes: 0, ms_per_mib: None, cooldown: None,
        });
        health.updated = now;
        if let Some((bytes, millis)) = success {
            health.failures = 0;
            health.successes = health.successes.saturating_add(1);
            health.cooldown = None;
            // Avoid using tiny metadata/range reads to estimate throughput.
            if bytes >= 64 * 1024 {
                let cost = millis.saturating_mul(1024 * 1024).checked_div(bytes).unwrap_or(0).clamp(1, 120_000);
                health.ms_per_mib = Some(health.ms_per_mib.map_or(cost, |old| (old * 3 + cost) / 4));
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
            let h = self.hosts.get(host).filter(|h| now.saturating_duration_since(h.updated) < HEALTH_TTL);
            let cooling = h.and_then(|h| h.cooldown).is_some_and(|until| until > now);
            let failures = h.map_or(0, |h| h.failures);
            let known_good = h.is_some_and(|h| h.successes > 0 && h.failures == 0);
            (cooling, failures, !known_good, i != preferred, h.and_then(|h| h.ms_per_mib).unwrap_or(u64::MAX), i)
        });
        // Preserve a healthy preferred mirror for subsequent ranges, but try
        // other hosts before repeatedly hitting the same failed family of URLs.
        let mut seen = std::collections::HashSet::new();
        let mut first = Vec::new();
        let mut repeated = Vec::new();
        for i in order {
            if seen.insert(urls[i].host_str().unwrap_or_default()) { first.push(i); }
            else { repeated.push(i); }
        }
        first.extend(repeated);
        first
    }
}

pub struct AudioProxy {
    entries: Mutex<HashMap<String, Entry>>,
    health: Mutex<CdnHealth>,
    client: reqwest::Client,
    tls_backend: &'static str,
}

fn media_client_builder() -> reqwest::ClientBuilder {
    reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::custom(|attempt| {
                if attempt.previous().len() >= 5 {
                    crate::playback_capture::Trace::begin().event("bili.redirect.denied", || serde_json::json!({"reason":"hop-limit","hops":attempt.previous().len()}));
                    attempt.error("audio redirect limit")
                } else if crate::bilibili::bili_audio_url(attempt.url().as_str()).is_none() {
                    let target = attempt.url();
                    let host = target.host_str().unwrap_or_default();
                    let official = host == "bilivideo.com" || host.ends_with(".bilivideo.com") || host == "bilivideo.cn" || host.ends_with(".bilivideo.cn");
                    // Do not export untrusted hostnames, paths, queries or usernames.
                    crate::playback_capture::Trace::begin().event("bili.redirect.denied", || serde_json::json!({"reason":"target-policy","https":target.scheme()=="https","officialHost":official,"port":target.port(),"hops":attempt.previous().len()}));
                    attempt.error("untrusted audio redirect")
                } else {
                    attempt.follow()
                }
            }))
            .connect_timeout(Duration::from_secs(10))
            .timeout(Duration::from_secs(30))
            .min_tls_version(reqwest::tls::Version::TLS_1_2)
}

fn media_client() -> (reqwest::Client, &'static str) {
    // Windows curl/SChannel can negotiate with CDN endpoints that request
    // TLS 1.2 renegotiation. Rustls intentionally does not implement it.
    // Restrict this compatibility change to the media transport; keep
    // certificate/hostname verification and the redirect allowlist intact.
    #[cfg(target_os = "windows")]
    {
        match media_client_builder().use_native_tls().http1_only().build() {
            Ok(client) => return (client, "schannel-http1"),
            Err(_) => log::warn!("[bili-audio] native TLS client initialization failed; using rustls"),
        }
    }
    let client = media_client_builder().use_rustls_tls().build()
        .expect("build restricted Bilibili media client");
    (client, "rustls")
}

impl Default for AudioProxy {
    fn default() -> Self {
        let (client, tls_backend) = media_client();
        Self { entries: Mutex::new(HashMap::new()), health: Mutex::new(CdnHealth::default()), client, tls_backend }
    }
}

impl AudioProxy {
    /// All URLs must belong to the same rendition, so a seek never mixes encodings.
    pub(crate) fn register(&self, token: String, urls: Vec<reqwest::Url>, rendition: i64, group: RenditionGroup) -> String {
        if let Ok(mut entries) = self.entries.lock() {
            let now = Instant::now();
            entries.retain(|_, entry| entry.expires > now);
            if entries.len() >= MAX_ENTRIES {
                if let Some(oldest) = entries.iter().min_by_key(|(_, entry)| entry.expires).map(|(key, _)| key.clone()) {
                    entries.remove(&oldest);
                }
            }
            entries.insert(token.clone(), Entry { urls, rendition, group, preferred: 0, expires: now + ENTRY_TTL });
        }
        if cfg!(any(windows, target_os = "android")) {
            format!("http://{SCHEME}.localhost/audio/{token}")
        } else {
            format!("{SCHEME}://localhost/audio/{token}")
        }
    }

    fn lookup(&self, token: &str) -> Option<Entry> {
        let entries = self.entries.lock().ok()?;
        let entry = entries.get(token)?;
        (entry.expires > Instant::now()).then(|| entry.clone())
    }

    fn remember_mirror(&self, token: &str, index: usize) {
        if let Ok(mut entries) = self.entries.lock() {
            if let Some(entry) = entries.get_mut(token) {
                entry.preferred = index;
            }
        }
    }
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
            let spec = value.trim().strip_prefix("bytes=").ok_or("unsupported range unit")?;
            let (start, end) = spec.split_once('-').ok_or("invalid byte range")?;
            // WebView requests absolute ranges. Reject suffix/multipart/malformed requests
            // rather than silently returning the beginning of a different range.
            let start = start.parse::<u64>().map_err(|_| "unsupported range start")?;
            let end = if end.is_empty() { u64::MAX } else { end.parse::<u64>().map_err(|_| "invalid range end")? };
            if end < start { return Err("range end before start"); }
            (start, end)
        }
    };
    Ok(ByteRange { start, end: requested_end.min(start.saturating_add(MAX_CHUNK - 1)) })
}

fn parse_content_range(value: &str, wanted: ByteRange) -> Option<(u64, u64)> {
    let (span, total) = value.strip_prefix("bytes ")?.split_once('/')?;
    let (first, last) = span.split_once('-')?;
    let (first, last, total) = (first.parse::<u64>().ok()?, last.parse::<u64>().ok()?, total.parse::<u64>().ok()?);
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
    os_code: Option<i32>,
    io_kind: Option<std::io::ErrorKind>,
}

impl ProxyError {
    fn new(status: StatusCode, reason: &'static str, retryable: bool) -> Self {
        Self { status, reason, retryable, total: None, os_code: None, io_kind: None }
    }

    fn upstream(status: StatusCode, total: Option<u64>) -> Self {
        // Access denial is not a transport failure: surface it instead of attempting
        // to bypass a server's authorization decision.
        let retryable = status.is_server_error() || matches!(status.as_u16(), 404 | 408 | 410);
        Self { status, reason: "CDN rejected audio request", retryable, total, os_code: None, io_kind: None }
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
        let mut io_kind = None;
        let mut os_code = None;
        while let Some(source) = cause {
            let detail = source.to_string().to_ascii_lowercase();
            cert |= detail.contains("certificate") || detail.contains("cert validation")
                || detail.contains("unknown issuer");
            renegotiation |= detail.contains("renegotiat");
            tls |= detail.contains("tls") || detail.contains("ssl")
                || detail.contains("schannel") || detail.contains("handshake");
            dns |= detail.contains("dns") || detail.contains("name resolution")
                || detail.contains("failed to lookup address");
            if let Some(io) = source.downcast_ref::<std::io::Error>() {
                io_kind = Some(io.kind());
                if let Some(code) = io.raw_os_error() { os_code = Some(code); }
            }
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
        log::warn!("[bili-audio] transport reason={reason} connect={} timeout={} redirect={} io_kind={io_kind:?} os_code={os_code:?}",
            error.is_connect(), error.is_timeout(), error.is_redirect());
        Self { os_code, io_kind, ..Self::new(StatusCode::BAD_GATEWAY, reason, retryable) }
    }

    fn response(self) -> Response<Vec<u8>> {
        let body = self.reason.as_bytes().to_vec();
        let mut builder = Response::builder()
            .status(self.status)
            .header("cache-control", "no-store")
            .header("content-type", "text/plain; charset=utf-8")
            .header("content-length", body.len().to_string());
        if self.status == StatusCode::RANGE_NOT_SATISFIABLE {
            if let Some(total) = self.total {
                builder = builder.header("content-range", format!("bytes */{total}"));
            }
        }
        builder.body(body).unwrap_or_else(|_| Response::new(Vec::new()))
    }
}

fn media_response(body: Vec<u8>, content_type: &str, range: Option<(u64, u64, u64)>) -> Result<Response<Vec<u8>>, ProxyError> {
    let mut builder = Response::builder()
        .header("accept-ranges", "bytes")
        .header("cache-control", "no-store")
        .header("content-type", content_type)
        .header("content-length", body.len().to_string());
    if let Some((start, last, total)) = range {
        builder = builder.status(StatusCode::PARTIAL_CONTENT)
            .header("content-range", format!("bytes {start}-{last}/{total}"));
    }
    builder.body(body).map_err(|_| ProxyError::bad_response("invalid media response"))
}

/// Read only the required bytes. A 206 must have exactly its declared size;
/// a 200 may supply a prefix only when the full object length is known.
async fn read_bounded(response: &mut reqwest::Response, limit: u64, prefix: bool) -> Result<Vec<u8>, ProxyError> {
    let mut body = Vec::with_capacity(response.content_length().unwrap_or(0).min(limit) as usize);
    while let Some(chunk) = response.chunk().await.map_err(ProxyError::transport)? {
        let left = limit as usize - body.len();
        if chunk.len() > left && !prefix { return Err(ProxyError::bad_response("CDN returned too many bytes")); }
        body.extend_from_slice(&chunk[..chunk.len().min(left)]);
        if prefix && body.len() == limit as usize { break; }
    }
    Ok(body)
}

async fn fetch_audio(
    client: &reqwest::Client, url: &reqwest::Url, wanted: ByteRange, explicit_range: bool,
) -> Result<Response<Vec<u8>>, ProxyError> {
    let mut upstream = client.get(url.clone())
        .header(reqwest::header::USER_AGENT, MEDIA_USER_AGENT)
        .header(reqwest::header::REFERER, "https://www.bilibili.com/")
        .header(reqwest::header::RANGE, format!("bytes={}-{}", wanted.start, wanted.end))
        .send().await
        .map_err(ProxyError::transport)?;
    let status = StatusCode::from_u16(upstream.status().as_u16()).unwrap_or(StatusCode::BAD_GATEWAY);
    let header_range = upstream.headers().get(reqwest::header::CONTENT_RANGE).and_then(|v| v.to_str().ok());
    if !status.is_success() {
        let total = header_range.and_then(|s| s.strip_prefix("bytes */")).and_then(|s| s.parse().ok());
        return Err(ProxyError::upstream(status, total));
    }
    let content_type = content_type_of(upstream.headers().get(reqwest::header::CONTENT_TYPE).and_then(|v| v.to_str().ok()))
        .ok_or_else(|| ProxyError::bad_response("CDN returned non-media content"))?.to_owned();
    let length = upstream.content_length();
    if status == StatusCode::PARTIAL_CONTENT {
        let (last, total) = header_range.and_then(|s| parse_content_range(s, wanted))
            .ok_or_else(|| ProxyError::bad_response("invalid upstream Content-Range"))?;
        let expected = last - wanted.start + 1;
        if length.is_some_and(|n| n != expected) {
            return Err(ProxyError::bad_response("upstream range length mismatch"));
        }
        let body = read_bounded(&mut upstream, expected, false).await?;
        if body.len() as u64 != expected { return Err(ProxyError::bad_response("truncated upstream range")); }
        return media_response(body, &content_type, Some((wanted.start, last, total)));
    }
    if status != StatusCode::OK || wanted.start != 0 {
        // Never label bytes from offset zero as a nonzero requested offset.
        return Err(ProxyError::bad_response("CDN did not honor requested byte range"));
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
    media_response(body, &content_type, range)
}

async fn serve(app: &tauri::AppHandle<impl Runtime>, request: Request<Vec<u8>>, trace: crate::playback_capture::Trace) -> Result<Response<Vec<u8>>, ProxyError> {
    if request.method() != tauri::http::Method::GET {
        return Err(ProxyError::new(StatusCode::METHOD_NOT_ALLOWED, "unsupported audio request method", false));
    }
    let token = request.uri().path().strip_prefix("/audio/").unwrap_or_default();
    let safe_bvid = crate::playback_capture::valid_bvid(token.split('-').next().unwrap_or_default());
    trace.event("bili.proxy.request", || serde_json::json!({"bvid":safe_bvid,"hasRange":request.headers().contains_key("range")}));
    let proxy = app.state::<AudioProxy>();
    let entry = proxy.lookup(token).ok_or_else(|| ProxyError::new(StatusCode::GONE, "audio address expired; replay the track", false))?;
    if let Some(error) = entry.group.denial() { return Err(error); }
    trace.event("bili.proxy.rendition", || serde_json::json!({"bvid":safe_bvid,"rendition":entry.rendition}));
    let track = token.split('-').take(2).collect::<Vec<_>>().join("-");
    let range_header = request.headers().get("range");
    let range = range_header.map(|v| v.to_str().map_err(|_| ProxyError::new(StatusCode::RANGE_NOT_SATISFIABLE, "invalid range header", false))).transpose()?;
    let wanted = wanted_range(range).map_err(|_| ProxyError::new(StatusCode::RANGE_NOT_SATISFIABLE, "unsupported or invalid byte range", false))?;
    let mut last_error = ProxyError::bad_response("no usable CDN audio address");
    let order = proxy.health.lock().map(|health| health.order(&entry.urls, entry.preferred, Instant::now()))
        .unwrap_or_else(|_| (0..entry.urls.len().min(MAX_MIRRORS)).collect());
    trace.event("bili.cdn.schedule", || serde_json::json!({"bvid":safe_bvid,"rendition":entry.rendition,"hosts":order.iter().filter_map(|&i|entry.urls[i].host_str()).collect::<Vec<_>>() }));
    for index in order {
        if let Some(error) = entry.group.denial() { return Err(error); }
        let url = &entry.urls[index];
        let host = url.host_str().unwrap_or("unknown");
        let started = Instant::now();
        match fetch_audio(&proxy.client, url, wanted, range.is_some()).await {
            Ok(response) => {
                trace.event("bili.cdn.response", || serde_json::json!({"bvid":safe_bvid,"host":host,"mirror":index,"tls":proxy.tls_backend,"start":wanted.start,"end":wanted.end,"status":response.status().as_u16(),"bytes":response.body().len(),"contentRange":response.headers().get("content-range").and_then(|v|v.to_str().ok()),"durationMs":started.elapsed().as_millis() as u64}));
                if let Ok(mut health) = proxy.health.lock() {
                    health.record(host, Instant::now(), Some((response.body().len() as u64, started.elapsed().as_millis() as u64)));
                }
                proxy.remember_mirror(token, index);
                log::info!("[bili-audio] track={track} host={host} mirror={index} tls={} range={}-{} status={} bytes={}",
                    proxy.tls_backend, wanted.start, wanted.end, response.status().as_u16(), response.body().len());
                return Ok(response);
            }
            Err(error) => {
                trace.event("bili.cdn.failure", || serde_json::json!({"bvid":safe_bvid,"host":host,"mirror":index,"tls":proxy.tls_backend,"start":wanted.start,"end":wanted.end,"status":error.status.as_u16(),"reason":error.reason,"retryable":error.retryable,"osCode":error.os_code,"ioKind":error.io_kind.map(|k|format!("{k:?}")),"durationMs":started.elapsed().as_millis() as u64}));
                log::warn!("[bili-audio] track={track} host={host} mirror={index} tls={} range={}-{} status={} reason={}",
                    proxy.tls_backend, wanted.start, wanted.end, error.status.as_u16(), error.reason);
                if !error.retryable {
                    // A different rendition must not circumvent access denials or TLS security errors.
                    // Invalid ranges are local to this request, not a group-wide denial.
                    if matches!(error.status.as_u16(), 401 | 403 | 451) || error.reason == "CDN TLS certificate error" || error.reason == "CDN request configuration failed" {
                        entry.group.deny(&error);
                    }
                    return Err(error);
                }
                // Only transient transport failures affect the host score.
                // Access denials and range/content errors can be track-specific.
                if matches!(error.reason, "CDN redirect failed or denied" | "CDN network timeout" | "CDN TLS renegotiation failed" | "CDN DNS lookup failed" | "CDN TLS handshake or transport failed" | "CDN connection failed" | "CDN response body failed" | "CDN HTTP transport failed") {
                    if let Ok(mut health) = proxy.health.lock() { health.record(host, Instant::now(), None); }
                }
                last_error = error;
            }
        }
    }
    Err(last_error)
}

pub fn respond(app: &tauri::AppHandle<impl Runtime + 'static>, request: Request<Vec<u8>>, responder: UriSchemeResponder) {
    let app = app.clone();
    let trace = crate::playback_capture::Trace::begin();
    tauri::async_runtime::spawn(async move {
        let response = match serve(&app, request, trace).await {
            Ok(response) => response,
            Err(error) => {
                trace.event("bili.proxy.failure", || serde_json::json!({"status":error.status.as_u16(),"reason":error.reason}));
                error.response()
            },
        };
        responder.respond(response);
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn absolute_ranges_respect_end_and_cap() {
        assert_eq!(wanted_range(None).unwrap(), ByteRange { start: 0, end: MAX_CHUNK - 1 });
        assert_eq!(wanted_range(Some("bytes=1000-")).unwrap(), ByteRange { start: 1000, end: 1000 + MAX_CHUNK - 1 });
        assert_eq!(wanted_range(Some("bytes=1000-1999")).unwrap(), ByteRange { start: 1000, end: 1999 });
        for value in ["items=5-", "bytes=abc-", "bytes=-500", "bytes=5-4", "bytes=0-10,20-30"] {
            assert!(wanted_range(Some(value)).is_err(), "{value}");
        }
    }

    #[test]
    fn content_range_requires_matching_offset_and_real_total() {
        let wanted = ByteRange { start: 100, end: 199 };
        assert_eq!(parse_content_range("bytes 100-149/150", wanted), Some((149, 150)));
        for value in ["bytes 0-99/150", "bytes 100-200/300", "bytes 100-99/150", "bytes 100-149/149", "bytes 100-149/*"] {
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
        ].into_iter().map(|url| reqwest::Url::parse(url).unwrap()).collect();
        assert_eq!(health.order(&urls,0,now),vec![0,2,3,1]);
        health.record("a.bilivideo.com",now,None);
        health.record("b.bilivideo.com",now,Some((1024*1024,100)));
        assert_eq!(health.order(&urls,0,now),vec![2,3,0,1]);
        health.record("a.bilivideo.com",now,Some((1024*1024,80)));
        assert_eq!(health.order(&urls,0,now)[0],0);
        assert_eq!(health.order(&urls,0,now+HEALTH_TTL),vec![0,2,3,1]);
    }

    #[test]
    fn authorization_denial_is_shared_only_within_one_resolution() {
        let group = RenditionGroup::default();
        let next = group.clone();
        assert!(next.denial().is_none());
        group.deny(&ProxyError::upstream(StatusCode::FORBIDDEN,None));
        assert_eq!(next.denial().unwrap().status,StatusCode::FORBIDDEN);
        assert!(RenditionGroup::default().denial().is_none());
    }

    #[test]
    fn forbidden_is_plain_error_never_partial_audio() {
        let error = ProxyError::upstream(StatusCode::FORBIDDEN, None);
        assert!(!error.retryable);
        let response = error.response();
        assert_eq!(response.status(), StatusCode::FORBIDDEN);
        assert_eq!(response.headers()["content-type"], "text/plain; charset=utf-8");
        assert!(!response.headers().contains_key("content-range"));
        assert!(ProxyError::upstream(StatusCode::BAD_GATEWAY, None).retryable);
    }

    // Loopback HTTP only: regression tests do not depend on Bilibili or user credentials.
    fn mock_response(raw: &'static str, requested: &'static str) -> (reqwest::Url, std::thread::JoinHandle<()>) {
        use std::io::{Read, Write};
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let address = listener.local_addr().unwrap();
        let thread = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            stream.set_read_timeout(Some(Duration::from_secs(5))).unwrap();
            let mut request = Vec::new();
            let mut byte = [0u8; 1];
            while !request.ends_with(b"\r\n\r\n") {
                assert!(request.len() < 16384);
                assert_eq!(stream.read(&mut byte).unwrap(), 1);
                request.push(byte[0]);
            }
            let request = String::from_utf8(request).unwrap().to_ascii_lowercase();
            assert!(request.contains(&format!("range: {requested}")));
            assert!(request.contains(&format!("user-agent: {}", MEDIA_USER_AGENT.to_ascii_lowercase())));
            assert!(request.contains("referer: https://www.bilibili.com/"));
            assert!(!request.contains("cookie:"));
            stream.write_all(raw.as_bytes()).unwrap();
        });
        (reqwest::Url::parse(&format!("http://{address}/audio")).unwrap(), thread)
    }

    #[test]
    fn blocked_redirect_remains_blocked_but_can_try_an_independent_mirror() {
        tauri::async_runtime::block_on(async {
            let client = reqwest::Client::builder().use_rustls_tls().no_proxy()
                .redirect(reqwest::redirect::Policy::custom(|attempt| attempt.error("test redirect denied")))
                .timeout(Duration::from_secs(5)).build().unwrap();
            let (url, thread) = mock_response("HTTP/1.1 302 Found\r\nLocation: https://example.invalid/audio?signature=secret\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", "bytes=2-3");
            let error = fetch_audio(&client, &url, ByteRange { start: 2, end: 3 }, true).await.unwrap_err();
            thread.join().unwrap();
            assert!(error.retryable);
            assert_eq!(error.reason, "CDN redirect failed or denied");
            let response = error.response();
            assert_eq!(response.status(), StatusCode::BAD_GATEWAY);
            assert!(!String::from_utf8_lossy(response.body()).contains("secret"));
        });
    }

    #[test]
    fn upstream_http_regression() {
        tauri::async_runtime::block_on(async {
            let client = reqwest::Client::builder().use_rustls_tls().no_proxy().timeout(Duration::from_secs(5)).build().unwrap();
            let wanted = ByteRange { start: 2, end: 3 };
            let (url, thread) = mock_response("HTTP/1.1 206 Partial Content\r\nContent-Type: audio/mp4\r\nContent-Range: bytes 2-3/4\r\nContent-Length: 2\r\nConnection: close\r\n\r\ncd", "bytes=2-3");
            let response = fetch_audio(&client, &url, wanted, true).await.unwrap();
            thread.join().unwrap();
            assert_eq!(response.status(), StatusCode::PARTIAL_CONTENT);
            assert_eq!(response.body().as_slice(), b"cd");
            let (url, thread) = mock_response("HTTP/1.1 403 Forbidden\r\nContent-Type: text/html\r\nContent-Length: 6\r\nConnection: close\r\n\r\ndenied", "bytes=2-3");
            let error = fetch_audio(&client, &url, wanted, true).await.unwrap_err();
            thread.join().unwrap();
            assert_eq!(error.status, StatusCode::FORBIDDEN);
            let (url, thread) = mock_response("HTTP/1.1 200 OK\r\nContent-Type: audio/mp4\r\nContent-Length: 4\r\nConnection: close\r\n\r\nabcd", "bytes=2-3");
            let error = fetch_audio(&client, &url, wanted, true).await.unwrap_err();
            thread.join().unwrap();
            assert_eq!(error.status, StatusCode::BAD_GATEWAY);
        });
    }

    #[test]
    fn content_types_and_range_responses_are_consistent() {
        assert_eq!(content_type_of(Some("application/octet-stream")), Some("audio/mp4"));
        assert_eq!(content_type_of(Some("text/html")), None);
        assert_eq!(content_type_of(Some("application/json")), None);
        let response = media_response(vec![1, 2], "audio/mp4", Some((3, 4, 5))).unwrap();
        assert_eq!(response.status(), StatusCode::PARTIAL_CONTENT);
        assert_eq!(response.headers()["content-range"], "bytes 3-4/5");
        assert_eq!(response.headers()["content-length"], "2");
    }
}
