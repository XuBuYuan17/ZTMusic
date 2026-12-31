//! 网易云（NCM）音源 Provider：WEAPI 本地直连 + 统一模型映射。
//!
//! # 第三方来源
//! 加密链与接口形状取自 [RustMusic](https://github.com/LingyunStudio/RustMusic)
//! commit `94627ec362cae1f1912e72ccf9a597fad02f9da4` 的
//! `src-tauri/src/netease/{crypto,url,search,lyric,playlists}.rs`，
//! Copyright 2026 LingyunStudio，Apache License 2.0
//! （许可证全文见 `public/licenses/RustMusic-LICENSE.txt`，条目见 `THIRD_PARTY_NOTICES.md`）。
//!
//! 相对原作品的改动：
//! - 传输层由 `ureq` 同步请求改为哲听既有的 `reqwest` + `rustls` 异步客户端，
//!   全部本地直连 `music.163.com`，不经任何中转服务或本地 HTTP 代理；
//! - 错误类型从 `String` 收敛为 `SourceError`，供注册表判断能否换源；
//! - 去掉 EAPI、逐字歌词（YRC）、登录、榜单/搜索建议等分支，只留四个契约能力；
//! - 音质阶梯按哲听的 `QUALITY_ORDER`（lossless/exhigh/higher/standard）裁剪；
//! - 响应直接映射成 `TrackMeta`，不再对外导出网易原始字段名。
//!
//! 未实现的能力返回 `SourceError::Unsupported`，任何路径都不 panic。

pub mod crypto;

use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde_json::{json, Value};

use crate::db::{build_track_uid, parse_track_uid, TrackSource};
use crate::sources::provider::{BoxFuture, MusicSourceProvider};
use crate::sources::types::{
    LyricPayload, PlaylistPage, PlaylistRef, SearchPage, SearchQuery, SourceError, SourceKind,
    StreamInfo, TrackMeta,
};

const API_BASE: &str = "https://music.163.com";
/// weapi 按 PC 浏览器口径下发数据。哲听自己的 `APP_USER_AGENT` 带 `zheting/` 标识，
/// 走中转时无所谓，直连官方会被按未知客户端限流，所以这里单独一份。
const NCM_UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36";
const NCM_REFERER: &str = "https://music.163.com/";
/// 单次请求兜底超时。真正的调度预算在注册表那边（每源 4s），这里只防悬挂连接。
const NCM_TIMEOUT: Duration = Duration::from_secs(6);

/// 一次歌单详情最多带回的曲目数，避免大歌单把内存和 IPC 拖爆。
const PLAYLIST_PAGE_SIZE: usize = 1000;
/// `/weapi/v3/song/detail` 单次可提交的曲目数。
const SONG_DETAIL_BATCH: usize = 300;

/// MUSIC_U 凭证。PR-D 的本地账号服务通过 [`NeteaseProvider::auth`] 回填；
/// 在此之前 Provider 以匿名身份工作（搜索、歌词、标准档都可用）。
#[derive(Default)]
pub struct NeteaseAuth {
    music_u: Mutex<Option<String>>,
}

impl NeteaseAuth {
    /// 传入 `None` 或空白串表示登出。
    ///
    /// token 会拼进 `Cookie` 头，而 reqwest 对非法 header 值是**直接 panic**，
    /// 所以这里先把控制符、空格和 cookie 分隔符挡掉：这个入口的字符串来自
    /// 本地存储/上游响应，不能假设它干净。不合格的当作没有凭证。
    pub fn set_token(&self, token: Option<&str>) {
        *self
            .music_u
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner()) = token
            .map(str::trim)
            .filter(|t| Self::is_safe_value(t))
            .map(str::to_string);
    }

    /// 只放行 cookie 值里可能出现的字符（RFC 6265 的 cookie-value 排除了
    /// 控制符、空格、制表符、`" , ; \` 和 DEL）。分隔符一旦放过就是 header 注入，
    /// 控制符放过则是 reqwest panic。
    fn is_safe_value(token: &str) -> bool {
        !token.is_empty()
            && token.len() <= 512
            && token
                .bytes()
                .all(|b| (b >= 0x21 && b <= 0x7e) && !matches!(b, b'"' | b',' | b';' | b'\\'))
    }

    pub fn token(&self) -> Option<String> {
        self.music_u
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone()
    }

    /// 匿名也要带 `os=pc`，否则服务端按移动 Web 口径降级。
    fn cookie_header(&self) -> String {
        match self.token() {
            Some(token) => format!("os=pc; appver=2.10.13; MUSIC_U={token}"),
            None => "os=pc; appver=2.10.13".to_string(),
        }
    }
}

pub struct NeteaseProvider {
    http: reqwest::Client,
    auth: Arc<NeteaseAuth>,
}

impl NeteaseProvider {
    /// 复用调用方的客户端（哲听在 `run()` 里建的是 rustls 共享连接池）。
    pub fn new(http: reqwest::Client, auth: Arc<NeteaseAuth>) -> Self {
        NeteaseProvider { http, auth }
    }

    /// 登录后回填凭证用的句柄，不必重建 Provider。
    pub fn auth(&self) -> Arc<NeteaseAuth> {
        Arc::clone(&self.auth)
    }

    /// 两条链路共用同一组头。少任一项服务端都会按别的口径下发（漏 `os=pc` 掉到
    /// 移动 Web，漏 UA 直接被限流），所以不给人分别漏的机会。
    fn with_headers(&self, builder: reqwest::RequestBuilder) -> reqwest::RequestBuilder {
        builder
            .timeout(NCM_TIMEOUT)
            .header(reqwest::header::USER_AGENT, NCM_UA)
            .header(reqwest::header::REFERER, NCM_REFERER)
            .header(reqwest::header::COOKIE, self.auth.cookie_header())
    }

    /// WEAPI 加密 POST。业务码在 JSON body 里，这里只映射传输层与 HTTP 层错误。
    async fn weapi(&self, path: &str, payload: &Value) -> Result<Value, SourceError> {
        let body = crypto::weapi_body(&payload.to_string());
        let response = self
            .with_headers(self.http.post(format!("{API_BASE}{path}")))
            .header(
                reqwest::header::CONTENT_TYPE,
                "application/x-www-form-urlencoded",
            )
            .body(body)
            .send()
            .await
            .map_err(map_send_error)?;
        read_json(response).await
    }

    /// 少数只有 `/api/` 明文形态的接口（歌单全量 trackIds）。URL 由常量拼出，
    /// 唯一的外部输入是已经校验过的数字 id。
    async fn plain_get(&self, path_and_query: &str) -> Result<Value, SourceError> {
        let response = self
            .with_headers(self.http.get(format!("{API_BASE}{path_and_query}")))
            .send()
            .await
            .map_err(map_send_error)?;
        read_json(response).await
    }

    /// 校验 uid 属于网易云并取出数字 id。
    fn numeric_source_id(&self, track_uid: &str) -> Result<i64, SourceError> {
        let (source, raw) = parse_track_uid(track_uid)
            .ok_or_else(|| SourceError::Parse(format!("malformed track_uid: {track_uid}")))?;
        if source != TrackSource::Netease {
            return Err(SourceError::Unsupported("track belongs to another source"));
        }
        let id = raw
            .trim()
            .parse::<i64>()
            .map_err(|_| SourceError::Parse(format!("not a numeric track id: {raw}")))?;
        if id <= 0 {
            return Err(SourceError::Parse(format!("non-positive track id: {raw}")));
        }
        Ok(id)
    }

    /// 补齐封面。实测 `/weapi/search/get` 返回的是旧字段形状，`album` 里只有
    /// `picId`/`publishTime` 这类，**没有 `picUrl`**，所以搜索结果的封面必须再问一次
    /// v3 详情（那边是 `al.picUrl`）。这是纯增益请求：失败就维持无封面，
    /// 不能因为补图把整次搜索判死。
    ///
    /// 代价是搜索变成两次往返。条目数受 `limit ≤ 100` 限制，在 `SONG_DETAIL_BATCH`
    /// 之内，所以只会多一次请求。回退换源那条路径（`find_candidates`，limit=10）
    /// 其实用不到封面——真要省这一次往返，等 PR-E 的命令面定型后在 `SearchQuery`
    /// 上加个开关，而不是在这里按 limit 猜调用方意图。
    async fn attach_covers(&self, tracks: &mut [TrackMeta]) {
        let missing: Vec<i64> = tracks
            .iter()
            .filter(|t| t.cover_url.is_empty())
            .filter_map(|t| t.source_id.parse::<i64>().ok())
            .collect();
        if missing.is_empty() {
            return;
        }
        let ids_json = serde_json::to_string(&missing).unwrap_or_default();
        let c_json = serde_json::to_string(
            &missing
                .iter()
                .map(|id| json!({ "id": id }))
                .collect::<Vec<_>>(),
        )
        .unwrap_or_default();
        let Ok(resp) = self
            .weapi(
                "/weapi/v3/song/detail",
                &json!({ "c": c_json, "ids": ids_json, "csrf_token": "" }),
            )
            .await
        else {
            return;
        };
        apply_covers(tracks, &covers_from_detail(&resp));
    }
}

fn map_send_error(error: reqwest::Error) -> SourceError {
    if error.is_timeout() {
        SourceError::Timeout
    } else if error.is_connect() {
        SourceError::Network(format!("connect failed: {error}"))
    } else {
        SourceError::Network(error.to_string())
    }
}

async fn read_json(response: reqwest::Response) -> Result<Value, SourceError> {
    let status = response.status();
    if !status.is_success() {
        return Err(SourceError::HttpStatus(status.as_u16()));
    }
    let text = response.text().await.map_err(map_send_error)?;
    serde_json::from_str(&text).map_err(|error| {
        // 只带响应体开头一段：整页 HTML 塞进错误串会让日志和 IPC 都没法读
        let head: String = text.chars().take(180).collect();
        SourceError::Parse(format!("{error} | body: {head}"))
    })
}

fn business_code(resp: &Value) -> i64 {
    resp.get("code").and_then(Value::as_i64).unwrap_or(0)
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

impl MusicSourceProvider for NeteaseProvider {
    fn kind(&self) -> SourceKind {
        SourceKind::Netease
    }

    fn search(&self, query: SearchQuery) -> BoxFuture<'_, Result<SearchPage, SourceError>> {
        Box::pin(async move {
            let keyword = query.keyword.trim();
            if keyword.is_empty() {
                return Ok(SearchPage::default());
            }
            let payload = json!({
                "s": keyword, "type": 1, "offset": 0, "limit": query.limit.clamp(1, 100), "total": true
            });
            let resp = self.weapi("/weapi/search/get", &payload).await?;
            let code = business_code(&resp);
            if code != 200 {
                return Err(SourceError::Upstream(code, "search rejected".to_string()));
            }
            let songs = resp
                .pointer("/result/songs")
                .and_then(Value::as_array)
                .cloned()
                .unwrap_or_default();
            let mut tracks: Vec<TrackMeta> = songs.iter().filter_map(song_to_meta).collect();
            self.attach_covers(&mut tracks).await;
            Ok(SearchPage { tracks })
        })
    }

    fn get_stream_url(
        &self,
        track_uid: &str,
        quality: &str,
    ) -> BoxFuture<'_, Result<StreamInfo, SourceError>> {
        // 借用的参数不能进 future：返回的 BoxFuture 只跟 `&self` 绑生命周期，
        // 所以先转成 owned，否则编译期就报 `does not live long enough`。
        let uid = track_uid.to_string();
        let quality = quality.to_string();
        Box::pin(async move {
            let id = self.numeric_source_id(&uid)?;
            let levels = level_ladder(&quality);
            let mut best: Option<PickedStream> = None;
            for (index, &level) in levels.iter().enumerate() {
                let payload = json!({
                    "ids": format!("[{id}]"), "level": level, "encodeType": "flac", "csrf_token": ""
                });
                let resp = self
                    .weapi("/weapi/song/enhance/player/url/v1", &payload)
                    .await?;
                match business_code(&resp) {
                    // 301/302 是 cookie 失效，换音质救不回来，也不值得换源重试
                    301 | 302 => return Err(SourceError::AuthExpired),
                    200 => {}
                    // 个别档位被权益或风控拒绝：沿阶梯继续回落，不整链中止
                    _ => continue,
                }
                let Some(item) = resp.pointer("/data/0") else {
                    continue;
                };
                let Some(mut picked) = parse_stream_item(item, now_ms()) else {
                    continue;
                };
                if picked.quality.is_empty() {
                    picked.quality = level.to_string();
                }
                let delivered = level_rank(&picked.quality);
                // 服务端如实下发的档位不低于我要求的档位：这就是能拿到的最好结果
                if delivered >= level_rank(level) {
                    return Ok(picked.into_stream_info(&uid));
                }
                if best
                    .as_ref()
                    .map_or(true, |b| level_rank(&b.quality) < delivered)
                {
                    best = Some(picked);
                }
                // 阶梯里已经没有比当前更好的档就别再问，省一次往返
                if !levels[index + 1..]
                    .iter()
                    .any(|&next| level_rank(next) > delivered)
                {
                    break;
                }
            }
            best.map(|picked| picked.into_stream_info(&uid))
                .ok_or(SourceError::NoPlayableStream)
        })
    }

    fn get_lyrics(&self, track_uid: &str) -> BoxFuture<'_, Result<LyricPayload, SourceError>> {
        let uid = track_uid.to_string();
        Box::pin(async move {
            let id = self.numeric_source_id(&uid)?;
            let payload = json!({
                "id": id.to_string(), "tv": "-1", "lv": "-1", "rv": "-1", "kv": "-1", "csrf_token": ""
            });
            let resp = self.weapi("/weapi/song/lyric", &payload).await?;
            let code = business_code(&resp);
            if code != 200 {
                return Err(SourceError::Upstream(code, "lyric rejected".to_string()));
            }
            parse_lyric_response(&resp, &uid)
                .ok_or_else(|| SourceError::Parse("lyric response has no usable body".to_string()))
        })
    }

    /// 一次详情 + 每 300 首一批的补全，千首收藏约 4 次往返。
    /// 注册表默认给每源 4s 预算，大歌单会走到那一步——调用侧（PR-E 的命令面）
    /// 应该给歌单导入单独放宽预算，而不是在这里偷偷缩短。
    fn get_playlist(
        &self,
        playlist: PlaylistRef,
    ) -> BoxFuture<'_, Result<PlaylistPage, SourceError>> {
        Box::pin(async move {
            if playlist.source != SourceKind::Netease {
                return Err(SourceError::Unsupported("non-netease playlist"));
            }
            let pid = self.numeric_source_id(&playlist.playlist_id)?;
            // v6 明文详情给全量 trackIds（weapi v3 的 tracks 只有 10 条），再按 id 批量补详情
            let detail = self
                .plain_get(&format!(
                    "/api/v6/playlist/detail?id={pid}&n={PLAYLIST_PAGE_SIZE}&csrf_token="
                ))
                .await?;
            let code = business_code(&detail);
            if code != 200 {
                return Err(SourceError::Upstream(code, "playlist rejected".to_string()));
            }
            let name = detail
                .pointer("/playlist/name")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .trim()
                .to_string();
            let ids = playlist_track_ids(&detail);
            if ids.is_empty() {
                return Ok(PlaylistPage {
                    name,
                    tracks: Vec::new(),
                    has_more: false,
                });
            }
            let mut tracks: Vec<TrackMeta> = Vec::with_capacity(ids.len());
            for chunk in ids.chunks(SONG_DETAIL_BATCH) {
                let ids_json = serde_json::to_string(chunk).unwrap_or_default();
                let c_json = serde_json::to_string(
                    &chunk
                        .iter()
                        .map(|id| json!({ "id": id }))
                        .collect::<Vec<_>>(),
                )
                .unwrap_or_default();
                let payload = json!({ "c": c_json, "ids": ids_json, "csrf_token": "" });
                let resp = self.weapi("/weapi/v3/song/detail", &payload).await?;
                let songs = resp
                    .get("songs")
                    .and_then(Value::as_array)
                    .cloned()
                    .unwrap_or_default();
                tracks.extend(songs.iter().filter_map(song_to_meta));
            }
            let ordered = order_by_ids(&ids, tracks);
            Ok(PlaylistPage {
                name,
                has_more: ordered.len() >= PLAYLIST_PAGE_SIZE,
                tracks: ordered,
            })
        })
    }
}

/// 接口下发的一条可用流。
struct PickedStream {
    url: String,
    quality: String,
    format: String,
    expires_at_ms: i64,
}

impl PickedStream {
    fn into_stream_info(self, track_uid: &str) -> StreamInfo {
        StreamInfo {
            track_uid: track_uid.to_string(),
            url: self.url,
            // 这里记的是服务端如实下发的档位，可能低于请求档位
            quality: self.quality,
            format: self.format,
            headers: vec![("Referer".to_string(), NCM_REFERER.to_string())],
            expires_at_ms: self.expires_at_ms,
        }
    }
}

/// `data[0]` → 可用流；url 为空或 null 表示该档不可用。
///  ponytail: 接口还给了 `br`/`size`，但 `StreamInfo` 目前没有码率字段，
/// 等音质徽标改走 Provider 链路时再一起加，不在这里造没人读的结构。
fn parse_stream_item(item: &Value, at_ms: i64) -> Option<PickedStream> {
    let raw = item
        .get("url")
        .and_then(Value::as_str)
        .filter(|u| !u.is_empty())?;
    // 实测接口下发的是 `http://m701.music.126.net/...`，同一 CDN 也支持 https
    // （HEAD 回 200 `audio/mpeg`）。移动端 WebView 的源是 `https://tauri.localhost`，
    // http 媒体会被当混合内容拦掉，所以一律升级。
    let url = match raw.strip_prefix("http://") {
        Some(rest) => format!("https://{rest}"),
        None => raw.to_string(),
    };
    // 扩展名要从 url 推，必须先算再移动进结构体：结构体字段初始化是按顺序求值的，
    // 写成 `url, ... format_from_url(&url)` 是「移动后再借用」。
    let format = format_from_url(&url);
    Some(PickedStream {
        url,
        quality: item
            .get("level")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
        format,
        expires_at_ms: expiry_ms(
            item.get("expireTime").and_then(Value::as_i64).unwrap_or(0),
            at_ms,
        ),
    })
}

/// 取直链最后一个点号后的扩展名（接口就是这个形状）。只接受 1..=5 位字母数字，
/// 异常路径退回 `mp3`，免得把查询串或目录名当成容器格式交给播放器。
fn format_from_url(url: &str) -> String {
    url.split('?')
        .next()
        .unwrap_or_default()
        .rsplit('/')
        .next()
        .and_then(|seg| seg.rsplit_once('.'))
        .map(|(_, ext)| ext.to_ascii_lowercase())
        .filter(|ext| {
            (1..=5).contains(&ext.len()) && ext.bytes().all(|b| b.is_ascii_alphanumeric())
        })
        .unwrap_or_else(|| "mp3".to_string())
}

/// `expireTime` 的历史口径不统一（有的版本给秒、有的给毫秒），按量级判别并封顶。
/// 拿不准时宁可短：提前换直链只是多一次请求，报长了会在播放中途 403。
fn expiry_ms(raw: i64, at_ms: i64) -> i64 {
    const MAX_LIFETIME_MS: i64 = 15 * 60 * 1000;
    if raw <= 0 {
        // 0 = 未知，交给上层按「不过期」处理（与 types.rs 的约定一致）
        return 0;
    }
    let as_ms = if raw >= 100_000 {
        raw
    } else {
        raw.saturating_mul(1000)
    };
    at_ms.saturating_add(as_ms.min(MAX_LIFETIME_MS))
}

/// 档位排序。哲听只暴露四档，但黑胶权益下服务端可能下发更高的 level，
/// 所以高阶也要能参与比较，否则 best 判定会退化成 0 分。
fn level_rank(level: &str) -> i32 {
    match level {
        "jymaster" => 80,
        "sky" => 70,
        "jyeffect" => 60,
        "hires" => 50,
        "lossless" => 40,
        "exhigh" | "high" => 30,
        "higher" => 20,
        "standard" => 10,
        _ => 0,
    }
}

/// 请求档位 → 实际要依次尝试的 level 阶梯。
///
/// 匿名也照请求档位问。参考实现里「匿名必然被降到 standard，所以只问 standard」
/// 这条与实测不符：匿名要 lossless，服务端会如实降级并回 `exhigh` + `br=320000`，
/// 也就是白省一次往返却把音质压到 128k。降级由阶梯本身处理。
fn level_ladder(quality: &str) -> &'static [&'static str] {
    // 链路里会出现 `standard+unblock` 这类派生值，取 `+` 前的基档
    let base = quality.split('+').next().unwrap_or(quality);
    match base {
        "standard" => STANDARD_ONLY,
        "higher" => HIGHER_LADDER,
        // 哲听没有无损以上的设置项，hires/jymaster 之类一律按无损上限处理
        "lossless" | "hires" | "jymaster" | "sky" | "jyeffect" => LOSSLESS_LADDER,
        // exhigh / high / 未知档位
        _ => EXHIGH_LADDER,
    }
}

const STANDARD_ONLY: &[&str] = &["standard"];
const HIGHER_LADDER: &[&str] = &["higher", "standard"];
const EXHIGH_LADDER: &[&str] = &["exhigh", "higher", "standard"];
const LOSSLESS_LADDER: &[&str] = &["lossless", "exhigh", "higher", "standard"];

/// 网易原始曲目对象 → 统一模型。同时吃新版（`ar`/`al`/`dt`）与旧版
/// （`artists`/`album`/`duration`）两种字段形状；缺 id 或标题的条目丢弃，不让整页失败。
fn song_to_meta(song: &Value) -> Option<TrackMeta> {
    // cloudsearch 会把曲目包一层 `song`，普通搜索是平铺的
    let inner = song.get("song").filter(|s| s.is_object()).unwrap_or(song);
    let id = inner
        .get("id")
        .and_then(Value::as_i64)
        .filter(|id| *id > 0)?;
    let title = inner
        .get("name")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|t| !t.is_empty())?
        .to_string();
    // 新版是 `al`，旧版是 `album`；`null` 占位要跳过，否则拿不到旧版字段
    let album = ["al", "album"]
        .iter()
        .find_map(|key| inner.get(*key).filter(|v| !v.is_null()))
        .cloned()
        .unwrap_or(Value::Null);
    let artists = ["ar", "artists"]
        .iter()
        .filter_map(|key| inner.get(*key).and_then(Value::as_array))
        .find_map(|list| {
            let names = list
                .iter()
                .filter_map(|a| a.get("name").and_then(Value::as_str))
                .map(str::trim)
                .filter(|name| !name.is_empty())
                .map(str::to_string)
                .collect::<Vec<_>>();
            (!names.is_empty()).then_some(names)
        })
        .unwrap_or_default();
    let duration_ms = ["dt", "duration"]
        .iter()
        .find_map(|key| inner.get(*key).and_then(Value::as_i64))
        .filter(|ms| *ms > 0)
        .unwrap_or(0);
    Some(TrackMeta {
        track_uid: build_track_uid(TrackSource::Netease, &id.to_string()),
        source: SourceKind::Netease,
        source_id: id.to_string(),
        title,
        artists,
        album: album
            .get("name")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .trim()
            .to_string(),
        duration_ms,
        cover_url: album
            .get("picUrl")
            .and_then(Value::as_str)
            .unwrap_or_default()
            .to_string(),
    })
}

/// v3 详情响应里的 `(id, al.picUrl)` 对。缺图或形状不对的条目跳过。
fn covers_from_detail(resp: &Value) -> Vec<(i64, String)> {
    resp.get("songs")
        .and_then(Value::as_array)
        .map(|list| {
            list.iter()
                .filter_map(|song| {
                    let id = song.get("id").and_then(Value::as_i64)?;
                    let pic = song
                        .pointer("/al/picUrl")
                        .and_then(Value::as_str)
                        .filter(|p| !p.is_empty())?;
                    Some((id, pic.to_string()))
                })
                .collect()
        })
        .unwrap_or_default()
}

/// 只填还空着的封面，已有的不覆盖（详情接口偶发下发空串）。
fn apply_covers(tracks: &mut [TrackMeta], covers: &[(i64, String)]) {
    for track in tracks.iter_mut().filter(|t| t.cover_url.is_empty()) {
        let Ok(id) = track.source_id.parse::<i64>() else {
            continue;
        };
        if let Some((_, pic)) = covers.iter().find(|(cid, _)| *cid == id) {
            track.cover_url = pic.clone();
        }
    }
}

/// 歌词响应 → `LyricPayload`。`tlyric` 只有含时间标签时才算译文：
/// 网易在没翻译时常返回空串或只有 `[ti:]` 头，留着会让前端误判有译文。
fn parse_lyric_response(resp: &Value, track_uid: &str) -> Option<LyricPayload> {
    let lrc = resp
        .pointer("/lrc/lyric")
        .and_then(Value::as_str)
        .map(str::to_string)
        .filter(|s| !s.trim().is_empty())?;
    let translation = resp
        .pointer("/tlyric/lyric")
        .and_then(Value::as_str)
        .map(str::to_string)
        .filter(|s| s.contains('['));
    Some(LyricPayload {
        track_uid: track_uid.to_string(),
        lrc,
        translation,
        source_kind: SourceKind::Netease.as_str().to_string(),
    })
}

/// 取曲目 id（保序、去重、丢弃非正数）。没有 `trackIds` 的旧响应退回 `tracks[].id`。
fn playlist_track_ids(detail: &Value) -> Vec<i64> {
    let mut ids = Vec::new();
    for path in ["/playlist/trackIds", "/playlist/tracks"] {
        if let Some(list) = detail.pointer(path).and_then(Value::as_array) {
            let found: Vec<i64> = list
                .iter()
                .filter_map(|item| item.get("id").and_then(Value::as_i64))
                .collect();
            // trackIds 存在但为空（空歌单除外时也常见于权限受限）要继续试旧字段，
            // 不能在这里就 break，否则整页拿不到曲目
            if !found.is_empty() {
                ids = found;
                break;
            }
        }
    }
    let mut seen = std::collections::HashSet::new();
    ids.into_iter()
        .filter(|id| *id > 0 && seen.insert(*id))
        .collect()
}

/// 按 `trackIds` 顺序重排补到的详情；详情里缺条目的 id 跳过（下架或无版权）。
fn order_by_ids(ids: &[i64], tracks: Vec<TrackMeta>) -> Vec<TrackMeta> {
    let mut pool: std::collections::HashMap<i64, TrackMeta> = tracks
        .into_iter()
        .filter_map(|track| track.source_id.parse::<i64>().ok().map(|id| (id, track)))
        .collect();
    ids.iter().filter_map(|id| pool.remove(id)).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn provider() -> NeteaseProvider {
        NeteaseProvider::new(reqwest::Client::new(), Arc::new(NeteaseAuth::default()))
    }

    #[test]
    fn auth_cookie_omits_token_when_anonymous() {
        let auth = NeteaseAuth::default();
        assert_eq!(auth.cookie_header(), "os=pc; appver=2.10.13");
        auth.set_token(Some("  "));
        assert!(auth.token().is_none(), "空白串不能算已登录");
        auth.set_token(Some("token-abc"));
        assert_eq!(
            auth.cookie_header(),
            "os=pc; appver=2.10.13; MUSIC_U=token-abc"
        );
        auth.set_token(None);
        assert_eq!(auth.cookie_header(), "os=pc; appver=2.10.13");
    }

    #[test]
    fn hostile_tokens_are_dropped_not_forwarded() {
        let auth = NeteaseAuth::default();
        let oversized_bad = "a".repeat(513);
        let oversized_good = "k".repeat(512);
        // 控制符会让 reqwest 在 header 构造处 panic，分隔符会造成 cookie 注入
        for bad in [
            "abc\r\nX-Injected: 1",
            "abc def",
            "abc;MUSIC_V=1",
            "abc,def",
            "abc\"def",
            "abc\\def",
            "非法中文",
            oversized_bad.as_str(),
        ] {
            auth.set_token(Some(bad));
            assert_eq!(auth.token(), None, "不合格 token 必须当成无凭证：{bad:?}");
            assert_eq!(auth.cookie_header(), "os=pc; appver=2.10.13");
        }
        // 正常形态（base64 / url-safe base64，可能带 = 和 - _ . ~ % +）要留着
        for good in [
            "token-abc",
            "QXJtbQ==",
            "a_b.c~d%2Be/f",
            oversized_good.as_str(),
        ] {
            auth.set_token(Some(good));
            assert_eq!(
                auth.token().as_deref(),
                Some(good),
                "合法 token 不该被误杀：{good:?}"
            );
        }
    }

    #[test]
    fn uid_must_belong_to_netease_and_be_numeric() {
        let p = provider();
        assert_eq!(p.numeric_source_id("ncm:194380").unwrap(), 194380);
        assert_eq!(
            p.numeric_source_id("ncm: 194380").unwrap(),
            194380,
            "id 两侧空白可容忍"
        );
        assert!(
            matches!(
                p.numeric_source_id(" ncm:194380"),
                Err(SourceError::Parse(_))
            ),
            "源前缀两侧空白不当合法 uid"
        );
        assert!(matches!(
            p.numeric_source_id("qq:194380"),
            Err(SourceError::Unsupported(_))
        ));
        assert!(matches!(
            p.numeric_source_id("ncm:abc"),
            Err(SourceError::Parse(_))
        ));
        assert!(matches!(
            p.numeric_source_id("ncm:-3"),
            Err(SourceError::Parse(_))
        ));
        assert!(matches!(
            p.numeric_source_id("ncm:0"),
            Err(SourceError::Parse(_))
        ));
        assert!(matches!(
            p.numeric_source_id("ncm:"),
            Err(SourceError::Parse(_))
        ));
        assert!(matches!(
            p.numeric_source_id("garbage"),
            Err(SourceError::Parse(_))
        ));
    }

    #[test]
    fn ladder_follows_requested_quality() {
        let names = |q: &str| level_ladder(q).to_vec();
        assert_eq!(
            names("lossless"),
            vec!["lossless", "exhigh", "higher", "standard"]
        );
        assert_eq!(names("exhigh"), vec!["exhigh", "higher", "standard"]);
        assert_eq!(names("high"), vec!["exhigh", "higher", "standard"]);
        assert_eq!(names("higher"), vec!["higher", "standard"]);
        assert_eq!(names("standard"), vec!["standard"]);
        // 派生档位取基档
        assert_eq!(names("standard+unblock"), vec!["standard"]);
        // 未暴露的高阶按无损上限处理，未知档位退回极高：阶梯不能为空
        assert_eq!(
            names("jymaster"),
            vec!["lossless", "exhigh", "higher", "standard"]
        );
        assert_eq!(names(""), vec!["exhigh", "higher", "standard"]);
    }

    #[test]
    fn ranks_order_tiers_including_unexposed_ones() {
        assert!(level_rank("jymaster") > level_rank("lossless"));
        assert!(level_rank("lossless") > level_rank("exhigh"));
        assert!(level_rank("exhigh") > level_rank("higher"));
        assert!(level_rank("higher") > level_rank("standard"));
        assert_eq!(level_rank("high"), level_rank("exhigh"));
        assert_eq!(level_rank("nonsense"), 0);
    }

    #[test]
    fn stream_item_maps_quality_and_expiry() {
        let item = json!({
            "url": "https://m801.music.126.net/ym01/xxx.mp3?sign=1",
            "br": 320000, "level": "exhigh", "size": 9600000, "expireTime": 600000
        });
        let picked = parse_stream_item(&item, 1_700_000_000_000).expect("url present");
        assert_eq!(picked.quality, "exhigh");
        assert_eq!(picked.format, "mp3");
        assert_eq!(picked.expires_at_ms, 1_700_000_600_000);

        let info = picked.into_stream_info("ncm:194380");
        assert_eq!(info.track_uid, "ncm:194380");
        assert_eq!(
            info.headers,
            vec![("Referer".to_string(), NCM_REFERER.to_string())]
        );
    }

    #[test]
    fn stream_item_without_url_is_unusable() {
        assert!(parse_stream_item(&json!({ "url": null, "code": 404 }), 0).is_none());
        assert!(parse_stream_item(&json!({ "url": "", "code": 404 }), 0).is_none());
        // 老响应没有 level：留空串，由调用方回填请求档位
        let no_level =
            parse_stream_item(&json!({ "url": "https://x/a.flac" }), 0).expect("url present");
        assert_eq!(
            (no_level.quality.as_str(), no_level.format.as_str()),
            ("", "flac")
        );
    }

    #[test]
    fn stream_url_is_upgraded_to_https() {
        // 实测下发 http://，CDN 同样支持 https；移动端 https 源下 http 媒体是混合内容
        let http = parse_stream_item(
            &json!({ "url": "http://m701.music.126.net/2026/a/b.mp3?ae=1" }),
            0,
        )
        .expect("url present");
        assert_eq!(http.url, "https://m701.music.126.net/2026/a/b.mp3?ae=1");
        assert_eq!(http.format, "mp3");
        let https =
            parse_stream_item(&json!({ "url": "https://h/a.flac" }), 0).expect("url present");
        assert_eq!(https.url, "https://h/a.flac");
    }

    #[test]
    fn real_search_shape_needs_cover_enrichment() {
        // 2026-12-20 匿名实测 `/weapi/search/get` 首条的原始形状（字段名照抄，值脱敏）：
        // 走的是 artists/album/duration 旧字段，且 album 里没有 picUrl。
        let raw = json!({
            "album": { "publishTime": 1222704000000i64, "size": 11, "artist": { "name": "周杰伦" },
                       "copyrightId": 685, "name": "叶惠美", "id": 32307044, "picId": 1099511662057650i64,
                       "mark": 0, "status": 1 },
            "fee": 1, "duration": 255000, "rtype": 0, "ftype": 0,
            "artists": [{ "name": "周杰伦" }], "copyrightId": 685, "mvid": 0,
            "name": "晴天", "alias": [], "id": 2668397359i64, "mark": 0, "status": 0
        });
        let meta = song_to_meta(&raw).expect("legacy shape maps");
        assert_eq!(meta.track_uid, "ncm:2668397359");
        assert_eq!(meta.title, "晴天");
        assert_eq!(meta.duration_ms, 255000);
        assert_eq!(meta.album, "叶惠美");
        assert_eq!(meta.cover_url, "", "旧形状拿不到封面，靠 attach_covers 补");
    }

    #[test]
    fn cover_enrichment_only_fills_gaps() {
        let mut tracks = vec![
            TrackMeta {
                track_uid: "ncm:1".into(),
                source_id: "1".into(),
                cover_url: String::new(),
                ..Default::default()
            },
            TrackMeta {
                track_uid: "ncm:2".into(),
                source_id: "2".into(),
                cover_url: "keep".into(),
                ..Default::default()
            },
            TrackMeta {
                track_uid: "ncm:3".into(),
                source_id: "3".into(),
                cover_url: String::new(),
                ..Default::default()
            },
        ];
        let resp = json!({ "songs": [
            { "id": 1, "al": { "picUrl": "https://p/1.jpg" } },
            { "id": 2, "al": { "picUrl": "https://p/2.jpg" } },
            { "id": 3, "al": { "picUrl": "" } },
            { "id": 4, "al": { "picUrl": "https://p/4.jpg" } }
        ]});
        let covers = covers_from_detail(&resp);
        assert_eq!(covers.len(), 3, "空 picUrl 不该进补图表");
        apply_covers(&mut tracks, &covers);
        assert_eq!(tracks[0].cover_url, "https://p/1.jpg");
        assert_eq!(tracks[1].cover_url, "keep", "已有封面不被详情接口的值覆盖");
        assert_eq!(tracks[2].cover_url, "", "接口没给就留空");
        assert_eq!(covers_from_detail(&json!({})).len(), 0);
        assert_eq!(covers_from_detail(&Value::Null).len(), 0);
    }

    #[test]
    fn format_from_url_falls_back_to_mp3() {
        assert_eq!(format_from_url("https://h/a/b/song.FLAC"), "flac");
        assert_eq!(format_from_url("https://h/a/song.m4a?aeiaua=1"), "m4a");
        assert_eq!(format_from_url("https://h/no-extension"), "mp3");
        assert_eq!(format_from_url("https://h/weird.toolongext"), "mp3");
        // 扩展名取最后一个点号之后；异常形状（纯数字段）交给播放器嗅探，但这里仍按字母数字判定
        assert_eq!(format_from_url("https://h/1.2.3"), "3");
        assert_eq!(format_from_url(""), "mp3");
    }

    #[test]
    fn expiry_is_capped_and_scale_aware() {
        let at = 1_700_000_000_000i64;
        assert_eq!(expiry_ms(0, at), 0);
        assert_eq!(expiry_ms(-1, at), 0);
        // 毫秒口径：600000ms = 10min
        assert_eq!(expiry_ms(600_000, at) - at, 600_000);
        // 秒口径：1200s = 20min，被 15min 封顶
        assert_eq!(expiry_ms(1_200, at) - at, 15 * 60 * 1000);
        // 荒谬的长有效期同样封顶
        assert_eq!(expiry_ms(86_400_000, at) - at, 15 * 60 * 1000);
        assert_eq!(
            expiry_ms(i64::MAX, at),
            at + 15 * 60 * 1000,
            "不能因为溢出翻成负数"
        );
    }

    #[test]
    fn song_maps_both_field_shapes() {
        let modern = json!({
            "id": 194380, "name": " 夜曲 ",
            "ar": [{ "name": "周杰伦" }, { "name": " " }, { "name": "费玉清" }],
            "al": { "name": "十一月的萧邦", "picUrl": "https://p/1.jpg" },
            "dt": 225000, "fee": 1
        });
        let meta = song_to_meta(&modern).expect("mapped");
        assert_eq!(meta.track_uid, "ncm:194380");
        assert_eq!(meta.source_id, "194380");
        assert_eq!(meta.source, SourceKind::Netease);
        assert_eq!(meta.title, "夜曲", "首尾空白要去掉");
        assert_eq!(
            meta.artists,
            vec!["周杰伦".to_string(), "费玉清".to_string()],
            "空艺人名要丢掉"
        );
        assert_eq!(
            (
                meta.album.as_str(),
                meta.duration_ms,
                meta.cover_url.as_str()
            ),
            ("十一月的萧邦", 225000, "https://p/1.jpg")
        );

        let legacy = json!({
            "id": 1, "name": "t", "artists": [{ "name": "A" }],
            "album": { "name": " Ald ", "picUrl": "p" }, "duration": 1000
        });
        let meta = song_to_meta(&legacy).expect("legacy mapped");
        assert_eq!(meta.artists, vec!["A".to_string()]);
        assert_eq!(
            (
                meta.album.as_str(),
                meta.duration_ms,
                meta.cover_url.as_str()
            ),
            ("Ald", 1000, "p")
        );

        // cloudsearch 的嵌套形状
        let nested =
            song_to_meta(&json!({ "song": { "id": 7, "name": "n" } })).expect("nested mapped");
        assert_eq!(nested.track_uid, "ncm:7");

        assert!(song_to_meta(&json!({ "name": "no id" })).is_none());
        assert!(song_to_meta(&json!({ "id": 0, "name": "zero id" })).is_none());
        assert!(
            song_to_meta(&json!({ "id": 5 })).is_none(),
            "没标题的条目不该进列表"
        );
        assert!(song_to_meta(&json!({ "id": 5, "name": "   " })).is_none());
        // 缺时长/封面/艺人不能导致整条被丢
        let sparse = song_to_meta(&json!({ "id": 6, "name": "x" })).expect("sparse mapped");
        assert_eq!(
            (
                sparse.duration_ms,
                sparse.cover_url.as_str(),
                sparse.album.as_str(),
                sparse.artists.len()
            ),
            (0, "", "", 0)
        );
    }

    #[test]
    fn lyric_requires_timed_body() {
        let uid = "ncm:194380";
        let payload = parse_lyric_response(
            &json!({ "lrc": { "lyric": "[00:00.27]词\n" }, "tlyric": { "lyric": "" } }),
            uid,
        )
        .expect("lrc present");
        assert_eq!(payload.track_uid, uid);
        assert_eq!(payload.source_kind, "ncm");
        assert!(payload.translation.is_none(), "空译文不能当成有翻译");

        let with_trans = parse_lyric_response(
            &json!({ "lrc": { "lyric": "[00:01.00]line" }, "tlyric": { "lyric": "[00:01.00]line en" } }),
            uid,
        )
        .expect("lrc present");
        assert_eq!(with_trans.translation.as_deref(), Some("[00:01.00]line en"));

        assert!(parse_lyric_response(&json!({ "lrc": { "lyric": "   " } }), uid).is_none());
        assert!(parse_lyric_response(&json!({}), uid).is_none());
    }

    #[test]
    fn track_ids_prefer_trackids_then_tracks_and_dedup() {
        let detail = json!({
            "playlist": {
                "name": "My Liked",
                "trackIds": [{ "id": 3 }, { "id": 1 }, { "id": 3 }, { "id": 0 }, { "id": -2 }, { "id": 2 }],
                "tracks": [{ "id": 9 }]
            }
        });
        assert_eq!(playlist_track_ids(&detail), vec![3, 1, 2]);
        assert_eq!(
            detail.pointer("/playlist/name").and_then(Value::as_str),
            Some("My Liked")
        );

        let legacy = json!({ "playlist": { "tracks": [{ "id": 5 }, { "id": 6 }, { "id": 5 }] } });
        assert_eq!(playlist_track_ids(&legacy), vec![5, 6]);
        // trackIds 空数组不能短路掉旧字段回退
        assert_eq!(
            playlist_track_ids(&json!({ "playlist": { "trackIds": [], "tracks": [{ "id": 8 }] } })),
            vec![8]
        );
        assert_eq!(
            playlist_track_ids(&json!({ "playlist": { "trackIds": [], "tracks": [] } })),
            Vec::<i64>::new()
        );
        assert_eq!(playlist_track_ids(&Value::Null), Vec::<i64>::new());
    }

    #[test]
    fn playlist_tracks_follow_id_order() {
        let meta = |id: i64| TrackMeta {
            track_uid: format!("ncm:{id}"),
            source: SourceKind::Netease,
            source_id: id.to_string(),
            title: format!("t{id}"),
            ..Default::default()
        };
        let ordered = order_by_ids(&[3, 1, 2, 99], vec![meta(1), meta(2), meta(3)]);
        let got: Vec<&str> = ordered.iter().map(|t| t.source_id.as_str()).collect();
        assert_eq!(got, vec!["3", "1", "2"], "顺序以歌单为准，详情缺条目就跳过");
        assert_eq!(order_by_ids(&[1], Vec::new()).len(), 0);
    }

    #[test]
    fn detail_batches_cover_the_whole_page() {
        let ids: Vec<i64> = (1..=PLAYLIST_PAGE_SIZE as i64).collect();
        let batches: Vec<usize> = ids.chunks(SONG_DETAIL_BATCH).map(<[i64]>::len).collect();
        assert_eq!(batches, vec![300, 300, 300, 100]);
        assert_eq!(
            batches.iter().sum::<usize>(),
            PLAYLIST_PAGE_SIZE,
            "分批必须覆盖全部曲目"
        );
    }

    #[test]
    fn provider_reports_kind_enabled_and_all_capabilities() {
        let p = provider();
        assert_eq!(p.kind(), SourceKind::Netease);
        assert!(p.is_enabled());
        assert_eq!(
            p.capabilities(),
            crate::sources::types::SourceCapabilities::all()
        );
        // auth() 返回同一份凭证句柄
        p.auth().set_token(Some("tok"));
        assert_eq!(p.auth().token().as_deref(), Some("tok"));
    }
}
