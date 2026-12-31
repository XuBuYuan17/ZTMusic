//! B 站模块的纯逻辑：WBI 签名、BV 号 / 视频链接解析、接口地址与表单构造、响应映射；
//! 以及经 [`crate::bilibili_net`] 接进同一张方法表的网络命令（`bili_*`）。
//!
//! 从 `src-tauri/src/bilibili.rs` 搬迁。原命令的「校验入参 → 拼地址 → 发请求 → 映射响应」
//! 四段里，第一、二、四段都在这里，本模块不接任何线，也不持有会话；第三段（发请求、cookie
//! 与登录态生命周期）在 [`crate::bilibili_net`]，通过 `zt_core_bili_invoke` 的 `bili_*`
//! 方法调用（见下方方法表末尾的「网络命令」分节）。
//!
//! 签名口径的权威来源是原仓库前端 `src/lib/player/bilibili-search.ts`
//! （WBI 排列表与测试向量取自 Jmiao11/bili-music，MIT），本模块逐语义复刻：
//! `w_rid = md5(排序后的 query + mixinKey)`，值先去掉 `!'()*` 再按 `encodeURIComponent` 转义。
//!
//! # C ABI 协议
//!
//! 主入口 [`zt_core_bili_invoke`] 沿用 [`crate::db`] 的「JSON 进 / JSON 出 + 方法表」协议：
//! ```json
//! { "method": "wbi_sign", "args": { "image": "…", "sub": "…", "params": { "keyword": "晴天" }, "wts": 1702204169 } }
//! ```
//! 出参一律是新分配的 C 字符串，用完交给 [`crate::zt_core_string_free`]：
//! ```json
//! { "ok": true, "result": <方法返回值> }
//! { "ok": false, "result": null, "error": "给人看的文本", "code": "bad_request" }
//! ```
//! `code` 只有两个取值：`bad_request`（入参不合法 / JSON 非法 / 方法名未知）、
//! `bili_data`（上游响应结构不符合预期，含 B 站 `code != 0`）。错误文本沿用原实现的中文话术，
//! 可以直接展示；分支请按 `code` 判断，不要解析文本。
//!
//! 另有两条直连导出 [`zt_core_bili_wbi_sign`] 与 [`zt_core_bili_parse_bvid`]：签名是搜索与
//! 字幕都要走的热路径，链接解析收的是裸 C 字符串（用户粘贴的原文）而不是 JSON。
//!
//! # 方法表
//!
//! | method | args | result |
//! | --- | --- | --- |
//! | `wbi_mixin` | `image`*, `sub`* | `{ "mixinKey": "…" }` |
//! | `wbi_sign` | `params`*，且 `mixinKey` 与（`image`+`sub`）二选一，`wts` | `{ "query": "…", "wRid": "…", "mixinKey": "…" }` |
//! | `search_query` | `keyword`*，同上取 mixin，`wts` | `{ "query": "…" }` |
//! | `subtitle_query` | `bvid`*, `cid`*，同上取 mixin，`wts` | `{ "query": "…" }` |
//! | `check_search_query` | `query`* | `true`（不合法时 `ok:false`） |
//! | `check_subtitle_query` | `query`* | `{ "bvid": "…" }` |
//! | `parse_video` | `input`* | `{ "kind": "video"/"short"/"none", "bvid", "page", "reason" }` |
//! | `api_url` | `endpoint`*, `params` | `{ "url": "…" }` |
//! | `playurl_url` | `bvid`*, `cid`* | `{ "url": "…" }` |
//! | `fav_items_url` | `folder`*, `page`* | `{ "url": "…" }` |
//! | `qr_poll_url` | `qrcodeKey`* | `{ "url": "…" }` |
//! | `sanitize_url` | `kind`*（`image`/`subtitle`/`audio`），`url`* | `{ "url": "…" 或 null }` |
//! | `video_referer` | `bvid`* | `{ "url": "…" }` |
//! | `csrf` | `cookie`* | `{ "csrf": "…" 或 null }` |
//! | `qr_generate_parse` | `json`* | `{ "url": "…", "qrcodeKey": "…" }` |
//! | `qr_poll_parse` | `json`*, `setCookies` | `{ "status": "…", "name": null, "cookie": "…" 或 null }` |
//! | `nav_identity` | `nav`* | `{ "name": "…", "mid": 123 }` |
//! | `nav_profile` | `nav`* | 个人资料对象或 `null`（未登录） |
//! | `wbi_keys` | `json`* | `{ "image": "…", "sub": "…" }` |
//! | `map_search` | `json`* | 搜索结果数组 |
//! | `map_favorites` | `json`* | 收藏夹数组 |
//! | `map_favorite_items` | `json`* | `{ "items", "hasMore", "count", "title", "intro" }` |
//! | `map_view_detail` | `json`* | `{ "cid", "title", "part", "desc", "duration", "pages", "bgm" }` |
//! | `map_subtitles` | `json`* | 字幕轨道数组（`url` 已过滤） |
//! | `map_subtitle_cues` | `json`* | 字幕行数组 |
//! | `map_fav_membership` | `json`* | `{ "id", "title", "count", "selected" }` 数组 |
//! | `map_fav_info` | `info`*, `folder`* | `{ "id", "title", "intro", "privacy", "cover" }` |
//! | `check_fav_owner` | `info`*, `mid`*, `folder`* | `true` |
//! | `extract_cid` | `json`* | `{ "cid": 123 }` |
//! | `extract_aid` | `json`* | `{ "aid": 123 }` |
//! | `pick_audio_renditions` | `json`* | `{ "id", "bandwidth", "urls": [ … ] }` 数组 |
//! | `form_fav_create` | `title`*, `privacy`, `cookie`* | 表单对象 |
//! | `form_fav_edit` | `folder`*, `title`*, `intro`*, `privacy`*, `cover`, `cookie`* | 表单对象 |
//! | `form_fav_delete` | `folder`*, `cookie`* | 表单对象 |
//! | `form_fav_deal` | `bvid`*, `aid`*, `add`, `del`, `cookie`* | 表单对象 |
//!
//! 表单类方法把字段返回成 JSON 对象（`{"title":"…","csrf":"…"}`），POST 时按
//! `application/x-www-form-urlencoded` 提交即可，字段顺序不影响结果。
//!
//! # 网络命令（[`crate::bilibili_net`]）
//!
//! 以下方法名与原 Tauri 的 `bili_*` 命令一一对应，走真实网络（同步阻塞在共享 tokio
//! runtime 上，与 [`crate::api`] 同一条线程模型），参数校验失败归 `bad_request`，
//! 网络 / 会话 / 上游响应失败归 `bili_data`。返回 `()` 的命令回 `true`。
//!
//! | method | args | result |
//! | --- | --- | --- |
//! | `bili_qr_start` | — | `{ "url", "generation" }` |
//! | `bili_qr_poll` | `generation`* | `{ "status", "name" }` |
//! | `bili_qr_cancel` | `generation`* | `true` |
//! | `bili_session` | — | `{ "status", "name" }` |
//! | `bili_profile` | — | `{ "status", "mid", "name", "avatar", "sign", "level", "following", "follower" }` |
//! | `bili_logout` | — | `true` |
//! | `bili_wbi_keys` | — | `{ "image", "sub" }` |
//! | `bili_search` | `query`* | 搜索结果数组（最多 20 条） |
//! | `bili_favorites` | — | 收藏夹数组（最多 100 个） |
//! | `bili_favorite_items` | `folder`*, `page`* | `{ "items", "hasMore", "count", "title", "intro" }` |
//! | `bili_fav_create` | `title`*, `privacy` | `{ "id", "title" }` |
//! | `bili_fav_delete` | `folder`* | `true` |
//! | `bili_fav_deal` | `bvid`*, `add`, `del` | `true` |
//! | `bili_fav_membership` | `bvid`* | 收藏夹归属数组 |
//! | `bili_fav_info` | `folder`* | `{ "id", "title", "intro", "privacy", "cover" }` |
//! | `bili_fav_edit` | `folder`*, `title`*, `intro`*, `privacy`* | `true` |
//! | `bili_resolve` | `bvid`* | `{ "bvid", "cid", "renditions": [ … ] }`（每条音轨的 `urls` 为本机代理地址） |
//! | `bili_view_detail` | `bvid`* | `{ "cid", "title", "part", "desc", "duration", "pages", "bgm" }` |
//! | `bili_subtitles` | `query`*, `fetchBody` | 字幕轨道数组（抓正文时每条带 `lines`） |

use std::collections::BTreeMap;
use std::ffi::c_char;
use std::panic::AssertUnwindSafe;
use std::time::{SystemTime, UNIX_EPOCH};

// 依赖写的是 `md-5`，但 crate 内的 lib name 是 `md5`。
use md5::{Digest as _, Md5};
use serde_json::{json, Map, Value};

use crate::api::into_c_string;
use crate::db::c_text;

/// 与 `src-tauri/src/bilibili.rs` 的 `request()` 一致的 Referer。
pub const BILI_REFERER: &str = "https://www.bilibili.com/";
/// B 站开放接口固定主机，[`api_url`] 只认它，杜绝拼出外部地址。
pub const BILI_API_HOST: &str = "api.bilibili.com";
pub const QR_GENERATE_URL: &str =
    "https://passport.bilibili.com/x/passport-login/web/qrcode/generate";
pub const QR_POLL_URL: &str = "https://passport.bilibili.com/x/passport-login/web/qrcode/poll";
pub const NAV_URL: &str = "https://api.bilibili.com/x/web-interface/nav";
pub const SEARCH_URL: &str = "https://api.bilibili.com/x/web-interface/wbi/search/type";
pub const SUBTITLE_LIST_URL: &str = "https://api.bilibili.com/x/player/wbi/v2";
pub const VIEW_URL: &str = "https://api.bilibili.com/x/web-interface/view";

/// 与原 `bili_audio::MAX_MIRRORS` 一致：一条音轨最多留几个镜像地址。
pub const MAX_MIRRORS: usize = 6;
/// 原 `bili_resolve` 最多注册 3 条音轨（播放器逐条重载解码器，镜像之间不混编码）。
pub const MAX_RENDITIONS: usize = 3;

/// WBI 混排表。逐项照抄 `src/lib/player/bilibili-search.ts` 的 `MIXIN`，
/// 参与混排的只有前 32 项，所以表尾几项抄错也不会影响结果——正因如此更要照抄而不是"修正"。
const MIXIN_KEY_ENC_TAB: [usize; 64] = [
    46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35, 27, 43, 5, 49, 33, 9, 42, 19, 29,
    28, 14, 39, 12, 38, 41, 13, 37, 48, 7, 16, 24, 55, 40, 61, 26, 17, 0, 1, 60, 51, 30, 4, 22, 25,
    54, 21, 56, 59, 6, 63, 57, 62, 11, 36, 20, 34, 44, 52,
];

// ---------------------------------------------------------------------------
// BV 号与视频链接
// ---------------------------------------------------------------------------

/// BV 号规则（原 `bvid_of` / `valid_bvid` / 前端 `BVID` 三处同一条）：全长 12 字节、
/// `BV` 前缀、其余全是 ASCII 字母数字。前缀必须大写：B 站 ID 是大小写敏感的 base58，
/// 小写 `bv…` 不是合法 ID，放过去只会在网络层换回一句「视频不存在」。
pub fn normalize_bvid(value: &str) -> Option<&str> {
    let bytes = value.as_bytes();
    (bytes.len() == 12
        && value.starts_with("BV")
        && bytes[2..].iter().all(u8::is_ascii_alphanumeric))
    .then_some(value)
}

pub fn is_bvid(value: &str) -> bool {
    normalize_bvid(value).is_some()
}

/// 搜索框 / 剪贴板里的一段文本识别成什么。
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum VideoTarget {
    /// 拿到了 BV 号与分 P 序号（没填或填得离谱时 `page` 记 1）。
    Video { bvid: String, page: u64 },
    /// `b23.tv` 短链：不联网解不出 BV 号，交给上层提示用户展开。
    ShortLink,
    /// 不是 B 站链接（原实现返回 `null`，当普通关键词处理）。
    None,
}

/// 分 P 上限。B 站没有公开硬上限，这里取一个够宽又能挡住 `p=999999999` 的值。
const MAX_PAGE: u64 = 100_000;

/// 把用户输入识别成 B 站视频，对应前端 `parseMusicLink` 与 `bilibiliInput` 的 B 站分支。
///
/// 只认：裸 BV 号、`[http(s)://][www.|m.]bilibili.com/video/BVxxxxxxxxxx[?p=N]`、
/// `b23.tv/xxxx`（判为短链）。协议与主机名大小写无关，`BV` 前缀必须大写。
///
/// 两处刻意比原正则严：`/video/` 后那串必须**整段**是合法 BV 号（原 `/i` 版本会把小写
/// `bv…` 或更长的尾巴前 12 位当 ID 返回，下游只会多跑一次注定失败的请求）；
/// `bilibili.com.evil.cn`、`evil-bilibili.com` 这类仿冒主机一律不认。
pub fn parse_video_input(text: &str) -> VideoTarget {
    let value = text.trim();
    if value.is_empty() {
        return VideoTarget::None;
    }
    if let Some(bvid) = normalize_bvid(value) {
        return VideoTarget::Video {
            bvid: bvid.to_owned(),
            page: 1,
        };
    }

    // 小写副本只用来匹配协议与主机名：ASCII 小写改写不改变字节长度与偏移，
    // 所以 BV 段仍按原串的字节切片取，大小写原样保留。
    let lower = value.to_ascii_lowercase();
    let scheme_len = if lower.starts_with("https://") {
        8
    } else if lower.starts_with("http://") {
        7
    } else {
        0
    };
    let after_scheme = &lower[scheme_len..];

    if let Some(tail) = after_scheme.strip_prefix("b23.tv/") {
        let head: usize = tail.bytes().take_while(u8::is_ascii_alphanumeric).count();
        return if head > 0 {
            VideoTarget::ShortLink
        } else {
            VideoTarget::None
        };
    }

    let hostless = after_scheme
        .strip_prefix("www.")
        .or_else(|| after_scheme.strip_prefix("m."))
        .unwrap_or(after_scheme);
    let path = match hostless.strip_prefix("bilibili.com/") {
        Some(path) => path,
        None => return VideoTarget::None,
    };
    // 前缀匹配会吃掉 `bilibili.com.evil.cn` 的主机名，靠"接下来必须紧跟 video/"再判一次：
    // 仿冒主机后面跟的是自己的路径，原正则里的固定 `/video/` 起的是同一个作用。
    let id_start = scheme_len + (after_scheme.len() - path.len()) + "video/".len();
    if !path.starts_with("video/") || id_start > value.len() {
        return VideoTarget::None;
    }

    let id_region = &lower[id_start..];
    let run_len = id_region
        .bytes()
        .take_while(u8::is_ascii_alphanumeric)
        .count();
    // 整段比对：`BV1xx411c7m`（短）和 `BV1xx411c7mDxyz`（长）都不算命中。
    if run_len != 12 {
        return VideoTarget::None;
    }
    let Some(bvid) = normalize_bvid(&value[id_start..id_start + run_len]) else {
        return VideoTarget::None;
    };
    VideoTarget::Video {
        bvid: bvid.to_owned(),
        page: parse_page_param(&id_region[run_len..]),
    }
}

/// 从 `/video/BVxxx` 之后剩下的部分里取分 P：`?p=N`（`#` 之后的内容算 fragment，不看）。
/// 缺省、非数字、0、越界都按 1，与原实现「不填就是第一 P」一致。
fn parse_page_param(rest: &str) -> u64 {
    let fragment_cut = rest.find('#').unwrap_or(rest.len());
    let Some(query_start) = rest[..fragment_cut].find('?') else {
        return 1;
    };
    let query = &rest[query_start + 1..fragment_cut];
    for pair in query.split('&') {
        let Some(raw) = pair.strip_prefix("p=") else {
            continue;
        };
        if raw.is_empty() || !raw.bytes().all(|byte| byte.is_ascii_digit()) {
            continue;
        }
        if let Ok(page) = raw.parse::<u64>() {
            if (1..=MAX_PAGE).contains(&page) {
                return page;
            }
        }
    }
    1
}

// ---------------------------------------------------------------------------
// 转义与 md5
// ---------------------------------------------------------------------------

/// JS `encodeURIComponent` 的等价实现：字母数字与 `-_.!~*'()` 原样，其余按 UTF-8 字节转 `%XX`。
/// 空格是 `%20`（不是 `+`），这与 [`www_form_urlencode`] 不同，两条路径不能混用。
pub fn encode_uri_component(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for ch in value.chars() {
        match ch {
            'A'..='Z'
            | 'a'..='z'
            | '0'..='9'
            | '-'
            | '_'
            | '.'
            | '!'
            | '~'
            | '*'
            | '\''
            | '('
            | ')' => out.push(ch),
            other => {
                let mut buffer = [0u8; 4];
                for byte in other.encode_utf8(&mut buffer).as_bytes() {
                    out.push_str(&format!("%{byte:02X}"));
                }
            }
        }
    }
    out
}

/// `application/x-www-form-urlencoded` 的口径，与 reqwest `.query()` 内部用的
/// `form_urlencoded` 一致：字母数字与 `*-._` 原样，空格变 `+`，其余按 UTF-8 字节转 `%XX`
/// （注意 `~` 在这里是要转义的，与 WBI 那套相反）。
pub fn www_form_urlencode(value: &str) -> String {
    let mut out = String::with_capacity(value.len());
    for ch in value.chars() {
        match ch {
            'A'..='Z' | 'a'..='z' | '0'..='9' | '-' | '_' | '.' | '*' => out.push(ch),
            ' ' => out.push('+'),
            other => {
                let mut buffer = [0u8; 4];
                for byte in other.encode_utf8(&mut buffer).as_bytes() {
                    out.push_str(&format!("%{byte:02X}"));
                }
            }
        }
    }
    out
}

/// 拼 query 串，用 [`www_form_urlencode`]（reqwest `.query()` 同款）。
fn form_pairs(pairs: &[(String, String)]) -> String {
    pairs
        .iter()
        .map(|(key, value)| format!("{}={}", www_form_urlencode(key), www_form_urlencode(value)))
        .collect::<Vec<_>>()
        .join("&")
}

/// WBI 的 `w_rid` 摘要，与前端 `lxCrypto('md5', …)` 的十六进制小写输出同形。
fn md5_hex(input: &str) -> String {
    Md5::digest(input.as_bytes())
        .iter()
        .fold(String::with_capacity(32), |mut out, byte| {
            use std::fmt::Write as _;
            let _ = write!(out, "{byte:02x}");
            out
        })
}

fn epoch_seconds() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|elapsed| elapsed.as_secs() as i64)
        .unwrap_or_default()
}

// ---------------------------------------------------------------------------
// WBI 签名
// ---------------------------------------------------------------------------

/// 从 `wbi_img.img_url` / `sub_url` 取密钥名：只认 https + `i0.hdslb.com`，取路径最后一段去扩展名。
/// 原实现只查 protocol/hostname，这里额外要求不带端口与 userinfo，跟本 crate 其它 URL 闸门
/// （[`crate::api`] 的 SSRF 校验、[`safe_bili_image`]）同口径。
fn wbi_key_name(url: &str) -> Result<String, String> {
    let parsed = reqwest::Url::parse(url).map_err(|_| "B 站搜索参数无效".to_string())?;
    if parsed.scheme() != "https"
        || parsed.host_str() != Some("i0.hdslb.com")
        || parsed.port().is_some()
        || !parsed.username().is_empty()
        || parsed.password().is_some()
    {
        return Err("B 站搜索参数无效".into());
    }
    let last = parsed.path().rsplit('/').next().unwrap_or_default();
    Ok(last.split('.').next().unwrap_or_default().to_owned())
}

/// `mixinKey`：两段密钥名拼成 64 位十六进制串，按 [`MIXIN_KEY_ENC_TAB`] 前 32 项取字符。
pub fn wbi_mixin_key(image_url: &str, sub_url: &str) -> Result<String, String> {
    let raw = format!("{}{}", wbi_key_name(image_url)?, wbi_key_name(sub_url)?);
    if raw.len() != 64 || !raw.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        return Err("B 站搜索参数无效".into());
    }
    // raw 是纯 ASCII 十六进制，所以按字节下标等价于 JS 的 `raw[index]`；表内下标最大 63，安全。
    Ok(MIXIN_KEY_ENC_TAB
        .iter()
        .take(32)
        .map(|&index| raw.as_bytes()[index] as char)
        .collect())
}

/// 复用的 mixinKey 至少要过这条：32 位字母数字。原实现直接拼调用方给的串，
/// 这里挡掉空串与控制字符，免得把脏字符写进 query。
fn checked_mixin_key(key: &str) -> Result<String, String> {
    (key.len() == 32 && key.bytes().all(|byte: u8| byte.is_ascii_alphanumeric()))
        .then(|| key.to_owned())
        .ok_or_else(|| "B 站搜索参数无效".to_string())
}

/// WBI 签名核心，逐语义照抄前端 `signWbi`：
/// 1. `params` 加一个 `wts`（同名会被时间戳覆盖）；
/// 2. 按 key 升序拼 `k=v&…`，值先去掉 `!'()*` 再做 `encodeURIComponent`；
/// 3. `w_rid = md5(query + mixinKey)`，追加在末尾（不参与摘要之外的排序）。
///
/// 排序按 UTF-8 字节序（`BTreeMap`），JS 的 `sort()` 按 UTF-16 码元序，两者只对非 ASCII
/// key 可能分歧；这里出现的 key 全是 ASCII 固定名，结果一致。
pub fn sign_wbi(params: &[(String, String)], mixin_key: &str, wts: i64) -> String {
    let mut merged: BTreeMap<String, String> = params.iter().cloned().collect();
    merged.insert("wts".to_owned(), wts.to_string());
    let query = merged
        .iter()
        .map(|(key, value)| {
            let cleaned: String = value
                .chars()
                .filter(|c| !matches!(c, '!' | '\'' | '(' | ')' | '*'))
                .collect();
            format!(
                "{}={}",
                encode_uri_component(key),
                encode_uri_component(&cleaned)
            )
        })
        .collect::<Vec<_>>()
        .join("&");
    let digest = md5_hex(&format!("{query}{mixin_key}"));
    format!("{query}&w_rid={digest}")
}

/// 签名并拆出 `w_rid`，给 FFI 用：`query` 是可以直接发给 B 站的完整串，`wRid` 单列出来
/// 方便 Dart 只取摘要。
fn sign_wbi_parts(params: &[Param], mixin_key: &str, wts: i64) -> Value {
    let signed = sign_wbi(params, mixin_key, wts);
    let w_rid = signed
        .split_once("&w_rid=")
        .map(|(_, digest)| digest.to_owned())
        .unwrap_or_default();
    json!({ "query": signed, "wRid": w_rid, "mixinKey": mixin_key })
}

/// 搜索用的整条 query。关键词校验沿用前端 `searchBilibili`：去空格后 1~100 个字符。
/// （前端按 UTF-16 计数，emoji 算 2；这里按字符计，更贴「100 个字」的产品口径。）
pub fn search_query(keyword: &str, mixin_key: &str, wts: i64) -> Result<String, String> {
    let text = keyword.trim();
    let count = text.chars().count();
    if count == 0 || count > 100 {
        return Err("搜索内容须为 1 至 100 个字符".into());
    }
    let params = vec![
        ("keyword".to_owned(), text.to_owned()),
        ("page".to_owned(), "1".to_owned()),
        ("search_type".to_owned(), "video".to_owned()),
    ];
    Ok(sign_wbi(&params, mixin_key, wts))
}

/// 字幕列表（`x/player/wbi/v2`）用的整条 query。
pub fn subtitle_query(bvid: &str, cid: u64, mixin_key: &str, wts: i64) -> Result<String, String> {
    let bvid = normalize_bvid(bvid).ok_or("视频标识无效")?;
    if cid == 0 {
        return Err("视频信息不完整".into());
    }
    let params = vec![
        ("bvid".to_owned(), bvid.to_owned()),
        ("cid".to_owned(), cid.to_string()),
    ];
    Ok(sign_wbi(&params, mixin_key, wts))
}

// ---------------------------------------------------------------------------
// 上游 query 的入参闸门（原 bili_search / bili_subtitles 的前半段）
// ---------------------------------------------------------------------------

/// query 只允许这些字节，长度上限 2048：与 `bili_subtitles` 的字节判定同源。
fn valid_signed_query(query: &str) -> bool {
    !query.is_empty()
        && query.len() <= 2048
        && query
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || b"-_.~%=&".contains(&byte))
}

/// 校验搜索 query。原 `bili_search` 是「拼好 URL → 重新解析 query → 要求五个键各出现一次」，
/// 这里保持同一套判据：签名串由 Dart 侧送来，Rust 侧仍然不信任它。
pub fn check_search_query(query: &str) -> Result<(), String> {
    if query.len() > 2048
        || query
            .bytes()
            .any(|byte| !(byte.is_ascii_alphanumeric() || b"-_.~%=&".contains(&byte)))
    {
        return Err("搜索参数无效".into());
    }
    let mut url = reqwest::Url::parse(SEARCH_URL).map_err(|_| "搜索地址无效".to_string())?;
    url.set_query(Some(query));
    let pairs: Vec<(String, String)> = url
        .query_pairs()
        .map(|(k, v)| (k.into_owned(), v.into_owned()))
        .collect();
    let names = ["keyword", "page", "search_type", "wts", "w_rid"];
    if pairs.len() != names.len()
        || names
            .iter()
            .any(|name| pairs.iter().filter(|(key, _)| key == name).count() != 1)
        || !pairs
            .iter()
            .any(|(key, value)| key == "search_type" && value == "video")
        || !pairs
            .iter()
            .any(|(key, value)| key == "page" && value == "1")
    {
        return Err("搜索参数无效".into());
    }
    Ok(())
}

/// 校验字幕 query 并取回其中的 BV 号（原 `bili_subtitles` 的前半段）。
pub fn check_subtitle_query(query: &str) -> Result<String, String> {
    if !valid_signed_query(query) {
        return Err("字幕参数无效".into());
    }
    let mut names: Vec<&str> = query
        .split('&')
        .map(|pair| pair.split('=').next().unwrap_or_default())
        .collect();
    names.sort_unstable();
    if names != ["bvid", "cid", "w_rid", "wts"] {
        return Err("字幕参数无效".into());
    }
    let bvid = query
        .split('&')
        .find_map(|pair| pair.strip_prefix("bvid="))
        .unwrap_or_default();
    normalize_bvid(bvid)
        .map(str::to_owned)
        .ok_or("视频标识无效".into())
}

// ---------------------------------------------------------------------------
// 接口地址构造
// ---------------------------------------------------------------------------

/// 一个 query 参数对。
pub type Param = (String, String);

/// 表单/query 字段：数字与布尔按 `Display` 转字面量，省掉调用方手写 `to_string`。
pub(crate) fn param(key: &str, value: impl std::fmt::Display) -> Param {
    (key.to_owned(), value.to_string())
}

/// 接口路径必须是 `/x/…` 形态：不带协议、不带 `//`（防被解析成协议相对地址）、
/// 不带 `?`/`#`（会被 `Url::parse` 吃掉，静默丢掉后面拼的参数）。
fn valid_endpoint(endpoint: &str) -> bool {
    endpoint.starts_with('/')
        && !endpoint.starts_with("//")
        && !endpoint.contains('?')
        && !endpoint.contains('#')
        && endpoint.bytes().all(|byte| byte.is_ascii_graphic())
}

/// 在以 `base` 为主机的地址上拼接口路径与 query。生产路径的 `base` 固定为
/// `https://api.bilibili.com`（见 [`api_url`]）；拆出来是让网络层能用 loopback 基址跑
/// 测试，同时共享同一套路径校验与 `form_pairs` 转义。
pub(crate) fn api_url_with_base(
    base: &str,
    endpoint: &str,
    params: &[Param],
) -> Result<String, String> {
    if !valid_endpoint(endpoint) {
        return Err("接口路径无效".into());
    }
    let mut url = reqwest::Url::parse(&format!("{base}{endpoint}"))
        .map_err(|_| "接口地址无效".to_string())?;
    if !params.is_empty() {
        url.set_query(Some(&form_pairs(params)));
    }
    Ok(url.to_string())
}

/// 用固定主机拼一条 B 站接口地址。`params` 用 reqwest `.query()` 的同款转义。
pub fn api_url(endpoint: &str, params: &[Param]) -> Result<String, String> {
    let url = reqwest::Url::parse(&api_url_with_base(
        &format!("https://{BILI_API_HOST}"),
        endpoint,
        params,
    )?)
    .map_err(|_| "接口地址无效".to_string())?;
    // 兜底再确认一次主机：常量拼接本该永远成立，写出问题就是实现 bug，不能让脏地址出门。
    if url.host_str() != Some(BILI_API_HOST) || url.port().is_some() {
        return Err("接口地址无效".into());
    }
    Ok(url.to_string())
}

/// `/x/player/playurl`：`fnval=16`（要 DASH）与 `fourk=1` 是原实现写死的。
pub fn playurl_params(bvid: &str, cid: u64) -> Result<Vec<Param>, String> {
    let bvid = normalize_bvid(bvid).ok_or("视频标识无效")?;
    if cid == 0 {
        return Err("视频信息不完整".into());
    }
    Ok(vec![
        param("bvid", bvid),
        param("cid", cid),
        param("fnval", 16),
        param("fourk", 1),
    ])
}

/// `/x/v3/fav/resource/list`：`folder` 非 0、`page` 落在 1~1000，与原命令同一判据。
pub fn favorite_items_params(folder: u64, page: u32) -> Result<Vec<Param>, String> {
    if folder == 0 || !(1..=1000).contains(&page) {
        return Err("收藏夹参数无效".into());
    }
    Ok(vec![
        param("media_id", folder),
        param("pn", page),
        param("ps", 40),
    ])
}

/// 二维码轮询地址。`qrcode_key` 先过 [`valid_qr_key`] 再拼，避免把任意串塞进 passport 域名。
pub fn qr_poll_url(qrcode_key: &str) -> Result<String, String> {
    if !valid_qr_key(qrcode_key) {
        return Err("二维码标识无效".into());
    }
    Ok(format!(
        "{QR_POLL_URL}?qrcode_key={}",
        www_form_urlencode(qrcode_key)
    ))
}

/// 视频页地址，同时用作字幕正文的 Referer 与「复制链接」的目标。
pub fn video_referer(bvid: &str) -> Option<String> {
    normalize_bvid(bvid).map(|bvid| format!("{BILI_REFERER}video/{bvid}"))
}

// ---------------------------------------------------------------------------
// 外链闸门（逐语义照抄原实现）
// ---------------------------------------------------------------------------

/// 头像/封面只放行 B 站自家图床，`http://` 就地升级成 https。
pub fn safe_bili_image(value: &str) -> Option<String> {
    let raw = value.trim().replace("http://", "https://");
    let url = reqwest::Url::parse(&raw).ok()?;
    let host = url.host_str()?;
    (url.scheme() == "https"
        && url.port().is_none()
        && url.username().is_empty()
        && url.password().is_none()
        && (host == "hdslb.com"
            || host.ends_with(".hdslb.com")
            || host == "bilibili.com"
            || host.ends_with(".bilibili.com")))
    .then(|| url.to_string())
}

/// 字幕正文只放行 `hdslb.com`，`//` 开头补协议，`http://` 升级 https。
pub fn bili_subtitle_url(value: &str) -> Option<String> {
    let raw = value.trim();
    if raw.is_empty() {
        return None;
    }
    let normalized = match raw.strip_prefix("//") {
        Some(rest) => format!("https://{rest}"),
        None => raw.replacen("http://", "https://", 1),
    };
    let url = reqwest::Url::parse(&normalized).ok()?;
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() {
        return None;
    }
    let host = url.host_str()?;
    if !(host == "hdslb.com" || host.ends_with(".hdslb.com")) {
        return None;
    }
    Some(url.to_string())
}

/// B 站音频直链：只放行 https + 官方 CDN。CDN 会 302 到 akamai / mcdn，由播放器跟随，
/// 所以这里只校验入口地址。`4483` 端口只有 `.mcdn.bilivideo.cn` 才放行（原版同样特例）。
pub fn bili_audio_url(value: &str) -> Option<reqwest::Url> {
    let url = reqwest::Url::parse(value).ok()?;
    if url.scheme() != "https" || !url.username().is_empty() || url.password().is_some() {
        return None;
    }
    let host = url.host_str()?;
    let official = host == "bilivideo.com"
        || host.ends_with(".bilivideo.com")
        || host == "bilivideo.cn"
        || host.ends_with(".bilivideo.cn");
    if !official {
        return None;
    }
    match url.port() {
        None => Some(url),
        Some(4483) if host.ends_with(".mcdn.bilivideo.cn") => Some(url),
        Some(_) => None,
    }
}

// ---------------------------------------------------------------------------
// 登录态里的纯逻辑
// ---------------------------------------------------------------------------

/// 写接口的 csrf 就是登录 cookie 里的 `bili_jct`（原实现逐字照搬）。
pub fn csrf_of(cookie: &str) -> Option<String> {
    cookie
        .split(';')
        .filter_map(|part| part.trim().strip_prefix("bili_jct="))
        .find(|value| {
            !value.is_empty()
                && value.len() <= 64
                && value.chars().all(|c| c.is_ascii_alphanumeric())
        })
        .map(str::to_owned)
}

/// 把若干 `Set-Cookie` 头压成一条 `Cookie` 头：只留每个 cookie 的第一个属性。
/// 原 `bili_qr_poll` 是在响应头上做的，逻辑与传输无关，所以搬到这里。
pub fn merge_set_cookie(values: &[&str]) -> String {
    values
        .iter()
        .filter_map(|value| value.split(';').next())
        .filter(|value| !value.is_empty())
        .collect::<Vec<_>>()
        .join("; ")
}

/// 登录成功的判据之一：合并后的 cookie 里必须有 `SESSDATA=`。
pub fn cookie_has_sessdata(cookie: &str) -> bool {
    cookie
        .split(';')
        .any(|part| part.trim().starts_with("SESSDATA="))
}

/// 二维码地址只认 passport / account 两个主机，且必须是裸 https。
fn valid_qr_url(url: &str) -> bool {
    match reqwest::Url::parse(url) {
        Ok(parsed) => {
            parsed.scheme() == "https"
                && matches!(
                    parsed.host_str(),
                    Some("passport.bilibili.com") | Some("account.bilibili.com")
                )
                && parsed.port().is_none()
                && parsed.username().is_empty()
                && parsed.password().is_none()
        }
        Err(_) => false,
    }
}

/// 二维码标识：非空、≤256、纯字母数字。原实现用它拼轮询地址，所以卡得死。
pub(crate) fn valid_qr_key(key: &str) -> bool {
    !key.is_empty() && key.len() <= 256 && key.chars().all(|c| c.is_ascii_alphanumeric())
}

/// 轮询返回的业务码 → 前端状态字。未知码不当成功处理（原实现直接报错）。
pub fn qr_poll_status(code: i64) -> Option<&'static str> {
    match code {
        86101 => Some("waiting"),
        86090 => Some("scanned"),
        86038 => Some("expired"),
        0 => Some("success"),
        _ => None,
    }
}

/// `/passport-login/web/qrcode/generate` 的响应 → `{ url, qrcodeKey }`。
pub fn parse_qr_generate(data: &Value) -> Result<Value, String> {
    if data["code"].as_i64() != Some(0) {
        return Err("获取 B 站二维码失败".into());
    }
    let url = data["data"]["url"].as_str().ok_or("二维码数据不完整")?;
    if !valid_qr_url(url) {
        return Err("二维码地址无效".into());
    }
    let key = data["data"]["qrcode_key"]
        .as_str()
        .ok_or("二维码标识无效")?;
    if !valid_qr_key(key) {
        return Err("二维码标识无效".into());
    }
    Ok(json!({ "url": url, "qrcodeKey": key }))
}

/// `/passport-login/web/qrcode/poll` 的响应 + 原始 `Set-Cookie` 头 → 状态。
///
/// `name` 永远为空：昵称要再打一次 `/x/web-interface/nav` 才有，那一步归网络层，
/// 成功后把 cookie 交给 [`parse_nav_identity`] 换名字与 mid。
/// 状态为 `success` 时校验 cookie 里有 `SESSDATA=`，否则报「登录响应缺少会话信息」。
pub fn parse_qr_poll(data: &Value, set_cookies: &[&str]) -> Result<Value, String> {
    if data["code"].as_i64() != Some(0) {
        return Err("查询二维码失败".into());
    }
    let status =
        qr_poll_status(data["data"]["code"].as_i64().unwrap_or(-1)).ok_or("未知二维码状态")?;
    let cookie = merge_set_cookie(set_cookies);
    if status != "success" {
        return Ok(json!({ "status": status, "name": Value::Null, "cookie": Value::Null }));
    }
    if !cookie_has_sessdata(&cookie) {
        return Err("登录响应缺少会话信息".into());
    }
    Ok(json!({ "status": status, "name": Value::Null, "cookie": cookie }))
}

/// 未登录判据：`code == -101` 或 `data.isLogin == false`（原 `bili_profile`）。
pub fn nav_logged_out(nav: &Value) -> bool {
    nav["code"].as_i64() == Some(-101) || nav["data"]["isLogin"].as_bool() == Some(false)
}

/// 扫码成功后拿账号身份：`isLogin` 必须为真，昵称非空，mid 为正数。
pub fn parse_nav_identity(nav: &Value) -> Result<Value, String> {
    if nav["code"].as_i64() != Some(0) || nav["data"]["isLogin"].as_bool() != Some(true) {
        return Err("B 站账号验证失败".into());
    }
    let name = nav["data"]["uname"]
        .as_str()
        .filter(|name| !name.is_empty())
        .ok_or("B 站账号信息不完整")?;
    let mid = nav["data"]["mid"]
        .as_u64()
        .filter(|id| *id > 0)
        .ok_or("B 站账号信息不完整")?;
    Ok(json!({ "name": name, "mid": mid }))
}

/// `nav` 里的个人资料。原 `bili_profile` 还额外打两个接口补 `sign` 兜底与关注数
/// （`/x/web-interface/card`、`/x/relation/stat`），那两项留 `null` 给网络层补。
/// 返回 `null` 表示未登录（原实现的 `logged_out` 分支）。
pub fn nav_profile(nav: &Value) -> Value {
    if nav_logged_out(nav) {
        return Value::Null;
    }
    let data = &nav["data"];
    let mid = data["mid"].as_u64().filter(|id| *id > 0);
    let name = data["uname"].as_str().filter(|name| !name.is_empty());
    json!({
        "status": if data["isLogin"].as_bool() == Some(true) { "success" } else { "logged_out" },
        "mid": mid,
        "name": name,
        "avatar": data["face"].as_str().and_then(safe_bili_image),
        // 签名只留 120 字，与原实现一致：B 站偶尔回一大段带换行的文本，展示用不上。
        "sign": data["sign"].as_str().filter(|value| !value.is_empty()).map(|value| value.chars().take(120).collect::<String>()),
        "level": data["level_info"]["current_level"].as_u64(),
        "following": Value::Null,
        "follower": Value::Null,
    })
}

/// `nav` 里的 WBI 密钥地址（原 `bili_wbi_keys`）。
pub fn parse_wbi_keys(data: &Value) -> Result<Value, String> {
    let image = data["data"]["wbi_img"]["img_url"]
        .as_str()
        .ok_or("缺少搜索参数")?;
    let sub = data["data"]["wbi_img"]["sub_url"]
        .as_str()
        .ok_or("缺少搜索参数")?;
    Ok(json!({ "image": image, "sub": sub }))
}

// ---------------------------------------------------------------------------
// 响应映射
// ---------------------------------------------------------------------------

/// B 站业务码闸门：`code != 0` 拼出「<动作>失败：<code>」，缺 code 按 -1。
/// 原命令里七八处都是这一句话，抽成一个函数避免话术漂移。
pub fn ensure_code_zero(data: &Value, action: &str) -> Result<(), String> {
    match data["code"].as_i64() {
        Some(0) => Ok(()),
        other => Err(format!("{action}失败：{}", other.unwrap_or(-1))),
    }
}

/// 搜索结果映射（原 `bili_search` 尾部，最多 20 条）。
pub fn map_search(data: &Value) -> Result<Vec<Value>, String> {
    ensure_code_zero(data, "B 站搜索")?;
    let items = data["data"]["result"]
        .as_array()
        .ok_or("B 站搜索响应不完整")?;
    Ok(items
        .iter()
        .take(20)
        .map(|item| {
            json!({
                "bvid": item["bvid"], "title": item["title"], "uploader": item["author"],
                "duration": item["duration"], "cover": item["pic"],
            })
        })
        .collect())
}

/// 收藏夹列表映射（原 `bili_favorites` 尾部）。原实现分 3 页累加后再截 100，
/// 分页循环属于网络层，这里保留 100 的封顶：单页传进来截不到，累加数组才起作用。
pub fn map_favorite_folders(data: &Value) -> Result<Vec<Value>, String> {
    ensure_code_zero(data, "获取收藏夹")?;
    let list = data["data"]["list"].as_array().cloned().unwrap_or_default();
    Ok(list
        .iter()
        .take(100)
        .map(|item| json!({ "id": item["id"], "title": item["title"], "count": item["media_count"], "cover": item["cover"] }))
        .collect())
}

/// 收藏夹内容映射（原 `bili_favorite_items` 尾部）。
pub fn map_favorite_items(data: &Value) -> Result<Value, String> {
    ensure_code_zero(data, "获取收藏夹内容")?;
    let items = data["data"]["medias"]
        .as_array()
        .map(|items| {
            items
                .iter()
                .take(40)
                .map(|item| {
                    json!({
                        "bvid": item["bvid"], "title": item["title"], "uploader": item["upper"]["name"],
                        "duration": item["duration"], "cover": item["cover"],
                    })
                })
                .collect::<Vec<_>>()
        })
        .unwrap_or_default();
    Ok(json!({
        "items": items,
        "hasMore": data["data"]["has_more"].as_bool().unwrap_or(false),
        "count": data["data"]["info"]["media_count"].as_u64(),
        "title": data["data"]["info"]["title"].as_str(),
        "intro": data["data"]["info"]["intro"].as_str(),
    }))
}

/// BGM 标签：`tag_type == "bgm"` 的 `tag_name`，形如「发现《晴天》」（原实现逐字照搬）。
pub fn bgm_tag(tags: &Value) -> String {
    let Some(list) = tags.as_array() else {
        return String::new();
    };
    let Some(name) = list
        .iter()
        .find(|tag| tag["tag_type"].as_str() == Some("bgm"))
        .and_then(|tag| tag["tag_name"].as_str())
    else {
        return String::new();
    };
    let trimmed = name.trim().strip_prefix("发现").unwrap_or(name.trim());
    trimmed
        .trim_start_matches('《')
        .trim_end_matches('》')
        .trim()
        .chars()
        .take(120)
        .collect()
}

/// `view/detail` 的映射（原 `bili_view_detail`）：歌词匹配要用的 BGM、分 P 标题、简介、cid。
pub fn map_view_detail(detail: &Value) -> Result<Value, String> {
    ensure_code_zero(detail, "获取视频信息")?;
    let view = &detail["data"]["View"];
    let pages = view["pages"].as_array().cloned().unwrap_or_default();
    let part = pages
        .first()
        .and_then(|page| page["part"].as_str())
        .unwrap_or_else(|| view["title"].as_str().unwrap_or_default())
        .to_string();
    Ok(json!({
        "cid": view["cid"].as_u64().unwrap_or(0),
        "title": view["title"].as_str().unwrap_or_default(),
        "part": part,
        "desc": view["desc"].as_str().unwrap_or_default(),
        "duration": view["duration"].as_u64().unwrap_or(0),
        "pages": view["videos"].as_u64().unwrap_or(pages.len() as u64).max(1),
        "bgm": bgm_tag(&detail["data"]["Tags"]),
    }))
}

/// `view` 里的 cid（播放地址与字幕接口都要用）。
pub fn extract_cid(view: &Value) -> Result<u64, String> {
    view["data"]["cid"]
        .as_u64()
        .filter(|cid| *cid > 0)
        .ok_or_else(|| "视频信息不完整".to_string())
}

/// `view` 里的 aid（收藏写接口的 `rid` 用 aid，不是 bvid）。
pub fn extract_aid(view: &Value) -> Result<u64, String> {
    view["data"]["aid"]
        .as_u64()
        .filter(|aid| *aid > 0)
        .ok_or_else(|| "视频信息不完整".to_string())
}

/// 字幕轨道列表（原 `bili_subtitles` 拿列表的那一段）。`url` 已经过 [`bili_subtitle_url`]，
/// 不合法的轨道整条丢掉。字幕正文要带 Referer 再打一次 CDN，那一步留在网络层，
/// 拿回正文后用 [`map_subtitle_cues`] 映射。
pub fn map_subtitles(data: &Value) -> Result<Vec<Value>, String> {
    ensure_code_zero(data, "获取字幕列表")?;
    let tracks = data["data"]["subtitle"]["subtitles"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    let mut out = Vec::new();
    for track in tracks.iter().take(8) {
        let Some(raw) = track["subtitle_url"].as_str() else {
            continue;
        };
        let Some(url) = bili_subtitle_url(raw) else {
            continue;
        };
        let lan = track["lan"].as_str().unwrap_or_default();
        let ai = track["type"].as_i64() == Some(1)
            || track["ai_type"].as_i64() == Some(1)
            || lan.starts_with("ai-");
        out.push(json!({ "lan": lan, "lanDoc": track["lan_doc"].as_str().unwrap_or(lan), "ai": ai, "url": url }));
    }
    Ok(out)
}

/// 字幕正文 `{body:[{from,to,content}]}`：只留三个字段都齐的行，最多 2000 行。
pub fn map_subtitle_cues(body: &Value) -> Vec<Value> {
    body["body"]
        .as_array()
        .map(|list| {
            list.iter()
                .filter(|cue| {
                    cue["content"].is_string() && cue["from"].is_number() && cue["to"].is_number()
                })
                .take(2000)
                .cloned()
                .collect()
        })
        .unwrap_or_default()
}

/// 收藏夹归属（原 `bili_fav_membership` 尾部）：`fav_state` 只认 0/1，出现别的值当作数据不全。
pub fn map_fav_membership(data: &Value) -> Result<Vec<Value>, String> {
    ensure_code_zero(data, "读取视频收藏状态")?;
    let list = &data["data"]["list"];
    if list.is_null() && data["data"]["count"].as_u64() == Some(0) {
        return Ok(Vec::new());
    }
    let list = list.as_array().ok_or("收藏夹状态数据不完整")?;
    if list
        .iter()
        .any(|item| !matches!(item["fav_state"].as_u64(), Some(0 | 1)))
    {
        return Err("收藏状态不完整，请重试".into());
    }
    Ok(list
        .iter()
        .map(|item| json!({ "id": item["id"], "title": item["title"], "count": item["media_count"], "selected": item["fav_state"].as_u64() == Some(1) }))
        .collect())
}

/// 只能编辑自己创建且资料齐全的收藏夹（原 `editable_folder_info` 的两道判据）。
pub fn check_fav_owner(info: &Value, mid: u64, folder: u64) -> Result<(), String> {
    if folder == 0 {
        return Err("收藏夹参数无效".into());
    }
    if info["mid"].as_u64() != Some(mid) || info["id"].as_u64() != Some(folder) {
        return Err("只能编辑自己的收藏夹".into());
    }
    if info["title"].as_str().is_none()
        || info["intro"].as_str().is_none()
        || info["attr"].as_u64().is_none()
        || info["cover"].as_str().is_none()
    {
        return Err("收藏夹资料不完整，请重试".into());
    }
    Ok(())
}

/// 收藏夹资料 → 编辑弹窗用的结构，`privacy` 取 `attr` 的最低位。
pub fn map_fav_info(info: &Value, folder: u64) -> Value {
    json!({
        "id": folder,
        "title": info["title"],
        "intro": info["intro"],
        "privacy": info["attr"].as_u64().unwrap_or(0) & 1 == 1,
        "cover": info["cover"],
    })
}

/// 挑音轨：WebView 只能解 AAC，优先码率最高的 `mp4a`，实在没有才退回其它音轨；
/// 每条音轨的地址走 [`bili_audio_url`] 去重封顶，最多 [`MAX_RENDITIONS`] 条。
/// 原实现还会把地址注册进本机音频代理换成 127.0.0.1 的代理地址，那部分留在网络层。
pub fn pick_audio_renditions(data: &Value) -> Result<Vec<Value>, String> {
    ensure_code_zero(data, "获取播放地址")?;
    let audio = data["data"]["dash"]["audio"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    let aac: Vec<Value> = audio
        .iter()
        .filter(|item| {
            let codecs = item
                .get("codecs")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .to_ascii_lowercase();
            matches!(
                item.get("id").and_then(Value::as_i64),
                Some(30216 | 30232 | 30280)
            ) || codecs.contains("mp4a")
        })
        .cloned()
        .collect();
    let mut ordered = if aac.is_empty() { audio } else { aac };
    ordered.sort_by_key(|item| {
        std::cmp::Reverse(item.get("bandwidth").and_then(Value::as_i64).unwrap_or(0))
    });
    Ok(ordered
        .iter()
        .filter_map(|item| {
            let base = item
                .get("baseUrl")
                .and_then(Value::as_str)
                .or_else(|| item.get("base_url").and_then(Value::as_str));
            let backups = item
                .get("backupUrl")
                .and_then(Value::as_array)
                .or_else(|| item.get("backup_url").and_then(Value::as_array));
            let mut urls: Vec<String> = Vec::new();
            for url in base
                .into_iter()
                .chain(
                    backups
                        .into_iter()
                        .flat_map(|list| list.iter().filter_map(Value::as_str)),
                )
                .filter_map(bili_audio_url)
            {
                let text = url.to_string();
                if !urls.contains(&text) {
                    urls.push(text);
                }
                if urls.len() == MAX_MIRRORS {
                    break;
                }
            }
            if urls.is_empty() {
                return None;
            }
            Some(json!({
                "id": item.get("id").and_then(Value::as_i64).unwrap_or_default(),
                "bandwidth": item.get("bandwidth").and_then(Value::as_i64).unwrap_or(0),
                "urls": urls,
            }))
        })
        .take(MAX_RENDITIONS)
        .collect())
}

// ---------------------------------------------------------------------------
// 写接口表单构造
// ---------------------------------------------------------------------------

/// 收藏夹名称：去掉首尾空格后 1~20 个字，且不含控制字符。
pub(crate) fn check_folder_title(title: &str) -> Result<String, String> {
    let title = title.trim().to_owned();
    if title.is_empty() || title.chars().count() > 20 || title.chars().any(char::is_control) {
        return Err("收藏夹名称需为 1~20 个字".into());
    }
    Ok(title)
}

/// 写接口都要 csrf，取不到就要求重新登录（原 `active_session` 的话术）。
fn csrf_or_retry(cookie: &str) -> Result<String, String> {
    csrf_of(cookie).ok_or("登录信息缺少操作凭证，请重新登录 B 站".into())
}

/// 新建收藏夹的表单（原 `bili_fav_create`）。
pub fn fav_create_form(
    title: &str,
    privacy: Option<bool>,
    cookie: &str,
) -> Result<Vec<Param>, String> {
    let title = check_folder_title(title)?;
    let csrf = csrf_or_retry(cookie)?;
    Ok(vec![
        param("title", title),
        param("intro", ""),
        param("cover", ""),
        param("privacy", if privacy.unwrap_or(false) { "1" } else { "0" }),
        param("csrf", csrf),
    ])
}

/// 编辑收藏夹的表单（原 `bili_fav_edit`）。`cover` 由调用方从 `folder/info` 回填，
/// 原实现刻意带上当前封面而不是留空，避免把封面清掉。
pub fn fav_edit_form(
    folder: u64,
    title: &str,
    intro: &str,
    privacy: bool,
    cover: &str,
    cookie: &str,
) -> Result<Vec<Param>, String> {
    if folder == 0 {
        return Err("收藏夹参数无效".into());
    }
    let title = check_folder_title(title)?;
    if intro.chars().count() > 200 {
        return Err("简介最多 200 个字".into());
    }
    let csrf = csrf_or_retry(cookie)?;
    Ok(vec![
        param("media_id", folder),
        param("title", title),
        param("intro", intro),
        param("privacy", if privacy { "1" } else { "0" }),
        param("cover", cover),
        param("csrf", csrf),
    ])
}

/// 删除收藏夹的表单（原 `bili_fav_delete`）：`media_ids` 是逗号分隔列表，这里只删一个。
pub fn fav_delete_form(folder: u64, cookie: &str) -> Result<Vec<Param>, String> {
    if folder == 0 {
        return Err("收藏夹参数无效".into());
    }
    let csrf = csrf_or_retry(cookie)?;
    Ok(vec![param("media_ids", folder), param("csrf", csrf)])
}

/// 收藏 / 取消收藏 / 移动共用 `fav/resource/deal`：`add` 空就是纯移出，`del` 空就是纯加入。
/// `aid` 由调用方先打 `view` 拿（见 [`extract_aid`]），这里不联网。
pub fn fav_deal_form(
    bvid: &str,
    aid: u64,
    add: &[u64],
    del: &[u64],
    cookie: &str,
) -> Result<Vec<Param>, String> {
    normalize_bvid(bvid).ok_or("视频标识无效")?;
    if add.len() > 20 || del.len() > 20 {
        return Err("单次最多变更 20 个加入和 20 个移出收藏夹".into());
    }
    let add_ids: Vec<u64> = add.iter().copied().filter(|id| *id > 0).collect();
    let del_ids: Vec<u64> = del.iter().copied().filter(|id| *id > 0).collect();
    if add_ids.is_empty() && del_ids.is_empty() {
        return Err("没有要变更的收藏夹".into());
    }
    if aid == 0 {
        return Err("视频信息不完整".into());
    }
    let csrf = csrf_or_retry(cookie)?;
    let join = |ids: &[u64]| ids.iter().map(u64::to_string).collect::<Vec<_>>().join(",");
    Ok(vec![
        param("rid", aid),
        param("type", 2),
        param("add_media_ids", join(&add_ids)),
        param("del_media_ids", join(&del_ids)),
        param("csrf", csrf),
    ])
}

// ---------------------------------------------------------------------------
// C ABI
// ---------------------------------------------------------------------------

/// 连兜底 JSON 都拼不出来时的最后一级返回，必须是合法 JSON 且不含 NUL。
const FALLBACK_JSON: &str =
    r#"{"ok":false,"result":null,"error":"zt_core internal error","code":"internal"}"#;

#[derive(Debug)]
pub(crate) struct InvokeError {
    pub(crate) error: String,
    pub(crate) code: &'static str,
}

impl InvokeError {
    /// 入参不合法：调用方改参数就能解决。
    pub(crate) fn bad(error: impl Into<String>) -> Self {
        Self {
            error: error.into(),
            code: "bad_request",
        }
    }
    /// 上游响应不符合预期：调用方改参数没用，得重试或换接口。
    pub(crate) fn data(error: impl Into<String>) -> Self {
        Self {
            error: error.into(),
            code: "bili_data",
        }
    }
}

fn ok_reply(result: Value) -> String {
    json!({ "ok": true, "result": result }).to_string()
}

fn fail_reply(error: impl Into<String>, code: &'static str) -> String {
    json!({ "ok": false, "result": Value::Null, "error": error.into(), "code": code }).to_string()
}

/// 把 `Result<Value, InvokeError>` 直接写成回复串；`stage` 决定纯函数报错算哪一类。
fn reply(outcome: Result<Value, InvokeError>) -> String {
    match outcome {
        Ok(result) => ok_reply(result),
        Err(failure) => fail_reply(failure.error, failure.code),
    }
}

/// 包住一个 FFI 调用：panic 不外溢，兜底也是合法 JSON。
fn guarded(build: impl FnOnce() -> String) -> *mut c_char {
    let text = match std::panic::catch_unwind(AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => FALLBACK_JSON.to_string(),
    };
    into_c_string(text)
}

/// `camelCase` → `camel_case`，让 `w_rid` 之外的参数两种拼写都认（与 [`crate::db`] 同口径）。
fn to_snake(key: &str) -> String {
    let mut out = String::with_capacity(key.len() + 4);
    for ch in key.chars() {
        if ch.is_ascii_uppercase() {
            if !out.is_empty() {
                out.push('_');
            }
            out.push(ch.to_ascii_lowercase());
        } else {
            out.push(ch);
        }
    }
    out
}

fn lookup<'a>(args: &'a Value, key: &str) -> Option<&'a Value> {
    args.get(key).or_else(|| args.get(to_snake(key).as_str()))
}

/// 显式 `null` 与缺省同等对待，方便 Dart 直接传 `{ "wts": null }`。
fn present<'a>(value: Option<&'a Value>) -> Option<&'a Value> {
    value.filter(|value| !value.is_null())
}

pub(crate) fn req_str<'a>(args: &'a Value, key: &str) -> Result<&'a str, InvokeError> {
    present(lookup(args, key))
        .and_then(Value::as_str)
        .ok_or_else(|| InvokeError::bad(format!("\"{key}\" must be a string")))
}

fn opt_str<'a>(args: &'a Value, key: &str) -> Option<&'a str> {
    present(lookup(args, key)).and_then(Value::as_str)
}

pub(crate) fn req_u64(args: &Value, key: &str) -> Result<u64, InvokeError> {
    present(lookup(args, key))
        .and_then(Value::as_u64)
        .ok_or_else(|| InvokeError::bad(format!("\"{key}\" must be a non-negative integer")))
}

fn req_i64(args: &Value, key: &str) -> Result<i64, InvokeError> {
    present(lookup(args, key))
        .and_then(Value::as_i64)
        .ok_or_else(|| InvokeError::bad(format!("\"{key}\" must be an integer")))
}

/// 需要 `wts` 的方法：缺省或 `null` 时取系统时钟（epoch 秒）。
fn wts_arg(args: &Value) -> i64 {
    present(lookup(args, "wts"))
        .and_then(Value::as_i64)
        .unwrap_or_else(epoch_seconds)
}

pub(crate) fn opt_bool(args: &Value, key: &str, default: bool) -> bool {
    present(lookup(args, key))
        .and_then(Value::as_bool)
        .unwrap_or(default)
}

fn req_json<'a>(args: &'a Value, key: &str) -> Result<&'a Value, InvokeError> {
    present(lookup(args, key))
        .ok_or_else(|| InvokeError::bad(format!("\"{key}\" must be a JSON value")))
}

pub(crate) fn req_ids(args: &Value, key: &str) -> Result<Vec<u64>, InvokeError> {
    match present(lookup(args, key)) {
        None => Ok(Vec::new()),
        Some(Value::Array(items)) => items
            .iter()
            .map(|item| {
                item.as_u64()
                    .ok_or_else(|| InvokeError::bad(format!("\"{key}\" items must be integers")))
            })
            .collect(),
        Some(_) => Err(InvokeError::bad(format!(
            "\"{key}\" must be an array of integers"
        ))),
    }
}

fn str_list(args: &Value, key: &str) -> Result<Vec<String>, InvokeError> {
    match present(lookup(args, key)) {
        None => Ok(Vec::new()),
        Some(Value::Array(items)) => items
            .iter()
            .map(|item| {
                item.as_str()
                    .map(str::to_owned)
                    .ok_or_else(|| InvokeError::bad(format!("\"{key}\" items must be strings")))
            })
            .collect(),
        Some(_) => Err(InvokeError::bad(format!(
            "\"{key}\" must be an array of strings"
        ))),
    }
}

/// JSON 标量 → 签名用的字符串。数字与布尔取字面量，`null` 取空串（与 JS 的隐式转换近似）；
/// 对象/数组取 JSON 文本，但正常调用方不会传这种值。
fn scalar_text(value: &Value) -> String {
    match value {
        Value::String(text) => text.clone(),
        Value::Number(number) => number.to_string(),
        Value::Bool(flag) => flag.to_string(),
        Value::Null => String::new(),
        other => other.to_string(),
    }
}

fn params_pairs(value: &Value) -> Result<Vec<Param>, InvokeError> {
    let map = value
        .as_object()
        .ok_or_else(|| InvokeError::bad("\"params\" must be a JSON object"))?;
    Ok(map
        .iter()
        .map(|(key, value)| (key.clone(), scalar_text(value)))
        .collect())
}

/// 表单 → JSON 对象。字段顺序不影响 form-urlencoded 的语义，用对象更好给 Dart 拼。
fn form_json(fields: Vec<Param>) -> Value {
    let mut map = Map::with_capacity(fields.len());
    for (key, value) in fields {
        map.insert(key, Value::String(value));
    }
    Value::Object(map)
}

/// mixinKey 的两种来法：直接给（缓存复用）或给 `image` + `sub` 现场算。
fn resolve_mixin(args: &Value) -> Result<String, InvokeError> {
    if let Some(key) = opt_str(args, "mixinKey") {
        return checked_mixin_key(key).map_err(InvokeError::bad);
    }
    let image = req_str(args, "image")?;
    let sub = req_str(args, "sub")?;
    wbi_mixin_key(image, sub).map_err(InvokeError::bad)
}

fn video_target_json(target: VideoTarget) -> Value {
    match target {
        VideoTarget::Video { bvid, page } => json!({ "kind": "video", "bvid": bvid, "page": page }),
        VideoTarget::ShortLink => json!({
            "kind": "short",
            "reason": "短链接请展开为完整视频链接，或直接填写 BV 号",
        }),
        VideoTarget::None => json!({ "kind": "none" }),
    }
}

fn dispatch(method: &str, args: &Value) -> Result<Value, InvokeError> {
    match method {
        "wbi_mixin" => {
            let image = req_str(args, "image")?;
            let sub = req_str(args, "sub")?;
            wbi_mixin_key(image, sub)
                .map(|mixin_key| json!({ "mixinKey": mixin_key }))
                .map_err(InvokeError::bad)
        }
        "wbi_sign" => {
            let mixin = resolve_mixin(args)?;
            let params = params_pairs(req_json(args, "params")?)?;
            Ok(sign_wbi_parts(&params, &mixin, wts_arg(args)))
        }
        "search_query" => {
            let mixin = resolve_mixin(args)?;
            search_query(req_str(args, "keyword")?, &mixin, wts_arg(args))
                .map(|query| json!({ "query": query }))
                .map_err(InvokeError::bad)
        }
        "subtitle_query" => {
            let mixin = resolve_mixin(args)?;
            subtitle_query(
                req_str(args, "bvid")?,
                req_u64(args, "cid")?,
                &mixin,
                wts_arg(args),
            )
            .map(|query| json!({ "query": query }))
            .map_err(InvokeError::bad)
        }
        "check_search_query" => check_search_query(req_str(args, "query")?)
            .map(|()| json!(true))
            .map_err(InvokeError::bad),
        "check_subtitle_query" => check_subtitle_query(req_str(args, "query")?)
            .map(|bvid| json!({ "bvid": bvid }))
            .map_err(InvokeError::bad),
        "parse_video" => Ok(video_target_json(parse_video_input(req_str(
            args, "input",
        )?))),
        "api_url" => {
            let endpoint = req_str(args, "endpoint")?;
            let params = match present(lookup(args, "params")) {
                None => Vec::new(),
                Some(Value::Object(map)) => map
                    .iter()
                    .map(|(key, value)| (key.clone(), scalar_text(value)))
                    .collect(),
                Some(_) => return Err(InvokeError::bad("\"params\" must be a JSON object")),
            };
            api_url(endpoint, &params)
                .map(|url| json!({ "url": url }))
                .map_err(InvokeError::bad)
        }
        "playurl_url" => {
            let params = playurl_params(req_str(args, "bvid")?, req_u64(args, "cid")?)
                .map_err(InvokeError::bad)?;
            api_url("/x/player/playurl", &params)
                .map(|url| json!({ "url": url }))
                .map_err(InvokeError::bad)
        }
        "fav_items_url" => {
            let page = req_i64(args, "page")?;
            if !(1..=i64::from(u32::MAX)).contains(&page) {
                return Err(InvokeError::bad("\"page\" is out of range"));
            }
            let params = favorite_items_params(req_u64(args, "folder")?, page as u32)
                .map_err(InvokeError::bad)?;
            api_url("/x/v3/fav/resource/list", &params)
                .map(|url| json!({ "url": url }))
                .map_err(InvokeError::bad)
        }
        "qr_poll_url" => qr_poll_url(req_str(args, "qrcodeKey")?)
            .map(|url| json!({ "url": url }))
            .map_err(InvokeError::bad),
        "sanitize_url" => {
            let kind = req_str(args, "kind")?;
            let url = req_str(args, "url")?;
            let accepted = match kind {
                "image" => safe_bili_image(url),
                "subtitle" => bili_subtitle_url(url),
                "audio" => bili_audio_url(url).map(|url| url.to_string()),
                other => return Err(InvokeError::bad(format!("unknown URL kind \"{other}\""))),
            };
            Ok(json!({ "url": accepted }))
        }
        "video_referer" => Ok(json!({ "url": video_referer(req_str(args, "bvid")?) })),
        "csrf" => Ok(json!({ "csrf": csrf_of(req_str(args, "cookie")?) })),
        "qr_generate_parse" => {
            parse_qr_generate(req_json(args, "json")?).map_err(InvokeError::data)
        }
        "qr_poll_parse" => {
            let data = req_json(args, "json")?;
            let cookies = str_list(args, "setCookies")?;
            let refs: Vec<&str> = cookies.iter().map(String::as_str).collect();
            parse_qr_poll(data, &refs).map_err(InvokeError::data)
        }
        "nav_identity" => parse_nav_identity(req_json(args, "nav")?).map_err(InvokeError::data),
        "nav_profile" => Ok(nav_profile(req_json(args, "nav")?)),
        "wbi_keys" => parse_wbi_keys(req_json(args, "json")?).map_err(InvokeError::data),
        "map_search" => map_search(req_json(args, "json")?)
            .map(Value::from)
            .map_err(InvokeError::data),
        "map_favorites" => map_favorite_folders(req_json(args, "json")?)
            .map(Value::from)
            .map_err(InvokeError::data),
        "map_favorite_items" => {
            map_favorite_items(req_json(args, "json")?).map_err(InvokeError::data)
        }
        "map_view_detail" => map_view_detail(req_json(args, "json")?).map_err(InvokeError::data),
        "map_subtitles" => map_subtitles(req_json(args, "json")?)
            .map(Value::from)
            .map_err(InvokeError::data),
        "map_subtitle_cues" => Ok(Value::from(map_subtitle_cues(req_json(args, "json")?))),
        "map_fav_membership" => map_fav_membership(req_json(args, "json")?)
            .map(Value::from)
            .map_err(InvokeError::data),
        "map_fav_info" => Ok(map_fav_info(
            req_json(args, "info")?,
            req_u64(args, "folder")?,
        )),
        "check_fav_owner" => check_fav_owner(
            req_json(args, "info")?,
            req_u64(args, "mid")?,
            req_u64(args, "folder")?,
        )
        .map(|()| json!(true))
        .map_err(InvokeError::data),
        "extract_cid" => extract_cid(req_json(args, "json")?)
            .map(|cid| json!({ "cid": cid }))
            .map_err(InvokeError::data),
        "extract_aid" => extract_aid(req_json(args, "json")?)
            .map(|aid| json!({ "aid": aid }))
            .map_err(InvokeError::data),
        "pick_audio_renditions" => pick_audio_renditions(req_json(args, "json")?)
            .map(Value::from)
            .map_err(InvokeError::data),
        "form_fav_create" => {
            let fields = fav_create_form(
                req_str(args, "title")?,
                present(lookup(args, "privacy")).map(|v| v.as_bool().unwrap_or(false)),
                req_str(args, "cookie")?,
            )
            .map_err(InvokeError::bad)?;
            Ok(form_json(fields))
        }
        "form_fav_edit" => {
            let fields = fav_edit_form(
                req_u64(args, "folder")?,
                req_str(args, "title")?,
                req_str(args, "intro").unwrap_or(""),
                opt_bool(args, "privacy", false),
                opt_str(args, "cover").unwrap_or_default(),
                req_str(args, "cookie")?,
            )
            .map_err(InvokeError::bad)?;
            Ok(form_json(fields))
        }
        "form_fav_delete" => {
            let fields = fav_delete_form(req_u64(args, "folder")?, req_str(args, "cookie")?)
                .map_err(InvokeError::bad)?;
            Ok(form_json(fields))
        }
        "form_fav_deal" => {
            let fields = fav_deal_form(
                req_str(args, "bvid")?,
                req_u64(args, "aid")?,
                &req_ids(args, "add")?,
                &req_ids(args, "del")?,
                req_str(args, "cookie")?,
            )
            .map_err(InvokeError::bad)?;
            Ok(form_json(fields))
        }
        other => crate::bilibili_net::dispatch(other, args)
            .unwrap_or_else(|| Err(InvokeError::bad(format!("unknown method \"{other}\"")))),
    }
}

/// B 站纯逻辑的统一入口。入参/出参协议见模块注释；空指针、非法 UTF-8、非法 JSON、
/// 未知方法、内部 panic 都不外溢，统一以 `{"ok":false,...}` 返回。
#[no_mangle]
pub extern "C" fn zt_core_bili_invoke(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        let raw = match c_text(request_json, "request_json") {
            Ok(raw) => raw,
            Err(error) => return fail_reply(error, "bad_request"),
        };
        let parsed: Value = match serde_json::from_str(raw) {
            Ok(parsed) => parsed,
            Err(error) => {
                return fail_reply(
                    format!("request_json is not valid JSON: {error}"),
                    "bad_request",
                )
            }
        };
        let Some(method) = parsed.get("method").and_then(Value::as_str) else {
            return fail_reply("request_json must carry a string \"method\"", "bad_request");
        };
        let args = match parsed.get("args") {
            None | Some(Value::Null) => Value::Object(Map::new()),
            Some(Value::Object(map)) => Value::Object(map.clone()),
            Some(_) => return fail_reply("\"args\" must be a JSON object", "bad_request"),
        };
        reply(dispatch(method, &args))
    })
}

/// WBI 签名（热路径直连导出）。入参 JSON：
/// ```json
/// { "mixinKey": "…"(可选，与 image+sub 二选一), "image": "…", "sub": "…",
///   "params": { "keyword": "晴天" }, "wts": 1702204169 }
/// ```
/// `wts` 缺省取系统时钟。返回与方法表里的 `wbi_sign` 同形：
/// `{ "ok": true, "result": { "query", "wRid", "mixinKey" } }`。
#[no_mangle]
pub extern "C" fn zt_core_bili_wbi_sign(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        let raw = match c_text(request_json, "request_json") {
            Ok(raw) => raw,
            Err(error) => return fail_reply(error, "bad_request"),
        };
        let parsed: Value = match serde_json::from_str(raw) {
            Ok(parsed) => parsed,
            Err(error) => {
                return fail_reply(
                    format!("request_json is not valid JSON: {error}"),
                    "bad_request",
                )
            }
        };
        let args = match parsed {
            Value::Object(map) => Value::Object(map),
            _ => return fail_reply("request_json must be a JSON object", "bad_request"),
        };
        reply(dispatch("wbi_sign", &args))
    })
}

/// 把用户粘贴的文本解析成 BV 号。入参是裸 C 字符串（不是 JSON），返回：
/// ```json
/// { "ok": true, "result": { "kind": "video", "bvid": "BV…", "page": 2 } }
/// { "ok": true, "result": { "kind": "short", "reason": "短链接请展开为完整视频链接，或直接填写 BV 号" } }
/// { "ok": true, "result": { "kind": "none" } }
/// ```
#[no_mangle]
pub extern "C" fn zt_core_bili_parse_bvid(input: *const c_char) -> *mut c_char {
    guarded(|| match c_text(input, "input") {
        Ok(text) => ok_reply(video_target_json(parse_video_input(text))),
        Err(error) => fail_reply(error, "bad_request"),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::{CStr, CString};

    /// 前端测试向量里的这组密钥（`src/lib/player/bilibili-search.test.ts`）。
    const IMAGE: &str = "https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png";
    const SUB: &str = "https://i0.hdslb.com/bfs/wbi/4932caff0ff746eab6f01bf08b70ac45.png";
    const MIXIN: &str = "ea1db124af3c7062474693fa704f4ff8";

    fn params(pairs: &[(&str, &str)]) -> Vec<Param> {
        pairs
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    /// 走一遍真实导出：分配 → 读取 → 交给 `zt_core_string_free`，顺带覆盖释放协议。
    fn invoke(method: &str, args: Value) -> Value {
        let request = CString::new(json!({ "method": method, "args": args }).to_string()).unwrap();
        let ptr = zt_core_bili_invoke(request.as_ptr());
        assert!(!ptr.is_null());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        serde_json::from_str(&text).expect("invoke returns valid JSON")
    }

    fn invoke_ok(method: &str, args: Value) -> Value {
        let reply = invoke(method, args);
        assert_eq!(reply["ok"], json!(true), "{method} failed: {reply}");
        reply["result"].clone()
    }

    fn invoke_code(method: &str, args: Value) -> (String, String) {
        let reply = invoke(method, args);
        assert_eq!(
            reply["ok"],
            json!(false),
            "{method} unexpectedly succeeded: {reply}"
        );
        (
            reply["error"].as_str().unwrap_or_default().to_owned(),
            reply["code"].as_str().unwrap_or_default().to_owned(),
        )
    }

    // -- BV 号 --

    #[test]
    fn bvid_rule_matches_original_impl() {
        assert_eq!(normalize_bvid("BV12jSUBzE6D"), Some("BV12jSUBzE6D"));
        assert_eq!(normalize_bvid("BV1xx411c7mD"), Some("BV1xx411c7mD"));
        assert_eq!(normalize_bvid("BV1"), None);
        assert_eq!(normalize_bvid("BV1xx411c7mDx"), None); // 13 字节
        assert_eq!(normalize_bvid("av114514"), None);
        assert_eq!(normalize_bvid("BV1xx411c7m_"), None); // 下划线不是 base58
        assert_eq!(normalize_bvid("bv1xx411c7md"), None); // 前缀必须大写
        assert_eq!(normalize_bvid("BV1xx411c7m中"), None); // 多字节撑破 12 字节判定
        assert!(is_bvid("BV12jSUBzE6D"));
    }

    #[test]
    fn bare_bvid_and_padded_text_parse() {
        assert_eq!(
            parse_video_input("BV1xx411c7mD"),
            VideoTarget::Video {
                bvid: "BV1xx411c7mD".into(),
                page: 1
            }
        );
        assert_eq!(
            parse_video_input("  BV1xx411c7mD \n"),
            VideoTarget::Video {
                bvid: "BV1xx411c7mD".into(),
                page: 1
            }
        );
        assert_eq!(parse_video_input(""), VideoTarget::None);
        assert_eq!(parse_video_input("   "), VideoTarget::None);
        assert_eq!(parse_video_input("晴天"), VideoTarget::None);
    }

    #[test]
    fn video_links_parse_across_hosts_and_schemes() {
        for link in [
            "https://www.bilibili.com/video/BV1xx411c7mD",
            "http://www.bilibili.com/video/BV1xx411c7mD",
            "https://m.bilibili.com/video/BV1xx411c7mD",
            "bilibili.com/video/BV1xx411c7mD",
            "WWW.BILIBILI.COM/video/BV1xx411c7mD",
            "https://www.bilibili.com/video/BV1xx411c7mD?p=3&share_source=copy_web",
            "https://www.bilibili.com/video/BV1xx411c7mD?spm_id_from=333.788&vd_source=abc&p=3",
        ] {
            assert_eq!(
                parse_video_input(link),
                VideoTarget::Video {
                    bvid: "BV1xx411c7mD".into(),
                    page: if link.contains("p=3") { 3 } else { 1 }
                },
                "{link}"
            );
        }
    }

    #[test]
    fn video_link_page_bounds() {
        let page_of = |link: &str| match parse_video_input(link) {
            VideoTarget::Video { page, .. } => page,
            other => panic!("expected video, got {other:?}"),
        };
        assert_eq!(page_of("bilibili.com/video/BV1xx411c7mD?p=12"), 12);
        assert_eq!(page_of("bilibili.com/video/BV1xx411c7mD?p=0"), 1);
        assert_eq!(page_of("bilibili.com/video/BV1xx411c7mD?p="), 1);
        assert_eq!(page_of("bilibili.com/video/BV1xx411c7mD?p=-2"), 1);
        assert_eq!(page_of("bilibili.com/video/BV1xx411c7mD?p=999999999999"), 1);
        // `#` 之后是 fragment，不能当 query 用
        assert_eq!(page_of("bilibili.com/video/BV1xx411c7mD#frag?p=7"), 1);
        assert_eq!(page_of("bilibili.com/video/BV1xx411c7mD?spm=1#frag&p=7"), 1);
    }

    #[test]
    fn video_link_rejects_lookalikes_and_partial_ids() {
        for link in [
            "https://evil-bilibili.com/video/BV1xx411c7mD",
            "https://bilibili.com.evil.cn/video/BV1xx411c7mD",
            "https://www.bilibili.com/video/BV1xx411c7m",
            "https://www.bilibili.com/video/BV1xx411c7mDxyz",
            "https://www.bilibili.com/blackboard/video/BV1xx411c7mD",
            "https://www.bilibili.com/video/bv1xx411c7md",
            "https://bilibili.com/",
            "//bilibili.com/video/BV1xx411c7mD",
        ] {
            assert_eq!(parse_video_input(link), VideoTarget::None, "{link}");
        }
    }

    #[test]
    fn short_links_are_reported_not_resolved() {
        assert_eq!(
            parse_video_input("https://b23.tv/abc123"),
            VideoTarget::ShortLink
        );
        assert_eq!(parse_video_input("b23.tv/abc123"), VideoTarget::ShortLink);
        assert_eq!(parse_video_input("https://b23.tv/"), VideoTarget::None);
        assert_eq!(
            parse_video_input("https://b23.tv/-.html"),
            VideoTarget::None
        );
        // 短链的 reason 是给用户看的话术，与前端 parseMusicLink 保持一致
        let target = video_target_json(VideoTarget::ShortLink);
        assert_eq!(
            target["reason"],
            json!("短链接请展开为完整视频链接，或直接填写 BV 号")
        );
    }

    // -- 转义 --

    #[test]
    fn encode_uri_component_matches_javascript() {
        assert_eq!(encode_uri_component("abc-_.!~*'()"), "abc-_.!~*'()");
        assert_eq!(encode_uri_component("a b"), "a%20b"); // 空格是 %20，不是 +
        assert_eq!(
            encode_uri_component("晴天 test!"),
            "%E6%99%B4%E5%A4%A9%20test!"
        );
        assert_eq!(encode_uri_component("50%"), "50%25");
        assert_eq!(encode_uri_component("🎵"), "%F0%9F%8E%B5"); // 4 字节 UTF-8
        assert_eq!(encode_uri_component("a/b?c=d&e"), "a%2Fb%3Fc%3Dd%26e");
    }

    #[test]
    fn www_form_urlencode_matches_reqwest_query() {
        assert_eq!(www_form_urlencode("abc-._*"), "abc-._*");
        assert_eq!(www_form_urlencode("a b"), "a+b");
        assert_eq!(www_form_urlencode("a~b"), "a%7Eb"); // WBI 那套不转 ~，这套转
        assert_eq!(www_form_urlencode("BV1xx411c7mD"), "BV1xx411c7mD");
    }

    #[test]
    fn md5_matches_reference_vectors() {
        assert_eq!(md5_hex(""), "d41d8cd98f00b204e9800998ecf8427e");
        assert_eq!(md5_hex("abc"), "900150983cd24fb0d6963f7d28e17f72");
        assert_eq!(
            md5_hex("The quick brown fox jumps over the lazy dog"),
            "9e107d9d372bb6826bd81d3542a419d6"
        );
    }

    // -- WBI --

    #[test]
    fn mixin_key_matches_frontend_vector() {
        assert_eq!(wbi_mixin_key(IMAGE, SUB).as_deref(), Ok(MIXIN));
    }

    #[test]
    fn mixin_key_rejects_foreign_key_sources() {
        assert_eq!(
            wbi_mixin_key("https://attacker.example/a.png", SUB),
            Err("B 站搜索参数无效".into())
        );
        assert_eq!(
            wbi_mixin_key(
                "http://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png",
                SUB
            )
            .unwrap_err(),
            "B 站搜索参数无效"
        );
        // 前端只查 hostname，端口版会放过；这里跟本 crate 其它闸门一样拒掉
        assert!(wbi_mixin_key(
            "https://i0.hdslb.com:8443/bfs/wbi/7cd084941338484aae1ad9425b84077c.png",
            SUB
        )
        .is_err());
        assert!(wbi_mixin_key(
            "https://i0.hdslb.com/bfs/wbi/not-hex-1338484aae1ad9425b84077c.png",
            SUB
        )
        .is_err());
        assert!(wbi_mixin_key("https://i0.hdslb.com", SUB).is_err());
        // 带查询串与片段的路径仍能取出密钥名
        assert_eq!(
            wbi_mixin_key(
                "https://i0.hdslb.com/bfs/wbi/7cd084941338484aae1ad9425b84077c.png?auth_key=1#x",
                SUB
            )
            .as_deref(),
            Ok(MIXIN)
        );
    }

    #[test]
    fn sign_wbi_matches_frontend_vector() {
        let signed = sign_wbi(
            &params(&[("foo", "114"), ("bar", "514"), ("zab", "1919810")]),
            MIXIN,
            1702204169,
        );
        assert_eq!(
            signed,
            "bar=514&foo=114&wts=1702204169&zab=1919810&w_rid=8f6f2b5b3d485fe1886cec6a0be8c5d4"
        );
    }

    #[test]
    fn sign_wbi_encodes_and_strips_unsafe_chars() {
        let signed = sign_wbi(&params(&[("keyword", "晴天 test!")]), MIXIN, 1);
        let (query, digest) = signed.split_once("&w_rid=").unwrap();
        assert_eq!(query, "keyword=%E6%99%B4%E5%A4%A9%20test&wts=1");
        assert_eq!(digest.len(), 32);
        assert!(digest.bytes().all(|byte| byte.is_ascii_hexdigit()));
        assert!(!signed.contains('!'));
    }

    #[test]
    fn sign_wbi_sorts_keys_and_overrides_caller_wts() {
        // 调用方塞了 wts 也要被时间戳覆盖，且 key 按字典序（`zab` 排 `keyword` 后面）
        let signed = sign_wbi(
            &params(&[("zab", "1"), ("wts", "1919"), ("keyword", "a")]),
            MIXIN,
            7,
        );
        assert_eq!(
            signed.split_once("&w_rid=").unwrap().0,
            "keyword=a&wts=7&zab=1"
        );
    }

    #[test]
    fn checked_mixin_key_blocks_junk() {
        assert_eq!(checked_mixin_key(MIXIN).as_deref(), Ok(MIXIN));
        assert!(checked_mixin_key("").is_err());
        assert!(checked_mixin_key(&"a".repeat(31)).is_err());
        assert!(checked_mixin_key(&"a".repeat(33)).is_err());
        assert!(checked_mixin_key(&format!("{}\n", "a".repeat(31))).is_err());
    }

    // -- query 构造与闸门 --

    #[test]
    fn search_query_round_trips_through_its_guard() {
        let query = search_query("晴天", MIXIN, 1702204169).unwrap();
        assert!(query.contains("search_type=video"));
        assert!(query.contains("page=1"));
        assert!(query.contains("keyword=%E6%99%B4%E5%A4%A9"));
        check_search_query(&query).expect("self-built query must pass the guard");
    }

    #[test]
    fn search_query_bounds_keyword() {
        assert_eq!(
            search_query("  ", MIXIN, 1).unwrap_err(),
            "搜索内容须为 1 至 100 个字符"
        );
        let long = "歌".repeat(101);
        assert_eq!(
            search_query(&long, MIXIN, 1).unwrap_err(),
            "搜索内容须为 1 至 100 个字符"
        );
        assert!(search_query(&"歌".repeat(100), MIXIN, 1).is_ok());
        // 首尾空格会被去掉，中间保留（转义成 %20）
        let query = search_query("  a b  ", MIXIN, 1).unwrap();
        assert!(
            query.starts_with("keyword=a%20b&page=1&search_type=video&wts=1&"),
            "{query}"
        );
    }

    #[test]
    fn search_query_guard_rejects_tampered_queries() {
        let good = search_query("晴天", MIXIN, 1).unwrap();
        let stripped = good.replacen("w_rid=", "w_rid=", 1);
        check_search_query(&stripped).unwrap();
        // 少一个键
        assert!(check_search_query("keyword=a&page=1&search_type=video&wts=1").is_err());
        // 重复键
        assert!(
            check_search_query("keyword=a&keyword=b&page=1&search_type=video&wts=1&w_rid=abc")
                .is_err()
        );
        // 固定的两个值不能改
        assert!(check_search_query("keyword=a&page=2&search_type=video&wts=1&w_rid=abc").is_err());
        assert!(
            check_search_query("keyword=a&page=1&search_type=bilibili&wts=1&w_rid=abc").is_err()
        );
        // 多余键、非法字节、超长
        assert!(
            check_search_query("keyword=a&page=1&search_type=video&wts=1&w_rid=abc&evil=1")
                .is_err()
        );
        assert!(
            check_search_query("keyword=a;b&page=1&search_type=video&wts=1&w_rid=abc").is_err()
        );
        assert!(check_search_query(&format!(
            "keyword={}&page=1&search_type=video&wts=1&w_rid=abc",
            "a".repeat(2100)
        ))
        .is_err());
        assert!(check_search_query("").is_err());
    }

    #[test]
    fn subtitle_query_round_trips_through_its_guard() {
        let query = subtitle_query("BV12jSUBzE6D", 114514, MIXIN, 1702204169).unwrap();
        assert_eq!(check_subtitle_query(&query).as_deref(), Ok("BV12jSUBzE6D"));

        assert_eq!(
            check_subtitle_query("bvid=BV12jSUBzE6D&cid=1&wts=1").unwrap_err(),
            "字幕参数无效"
        );
        // 顺序无所谓，四个键齐了就算合法
        assert_eq!(
            check_subtitle_query("w_rid=abc&wts=1&cid=1&bvid=BV12jSUBzE6D").as_deref(),
            Ok("BV12jSUBzE6D")
        );
        assert!(
            check_subtitle_query("bvid=BV12jSUBzE6D&bvid=BV12jSUBzE6D&cid=1&wts=1&w_rid=abc")
                .is_err()
        );
        assert!(check_subtitle_query("bvid=bv12jsubze6d&cid=1&wts=1&w_rid=abc").is_err());
        assert!(check_subtitle_query("").is_err());
        assert_eq!(
            subtitle_query("BV1", 1, MIXIN, 1).unwrap_err(),
            "视频标识无效"
        );
        assert_eq!(
            subtitle_query("BV12jSUBzE6D", 0, MIXIN, 1).unwrap_err(),
            "视频信息不完整"
        );
    }

    // -- 地址构造 --

    #[test]
    fn api_url_pins_the_api_host() {
        assert_eq!(
            api_url(
                "/x/web-interface/view",
                &params(&[("bvid", "BV12jSUBzE6D")])
                    .into_iter()
                    .map(|(k, v)| (k, v))
                    .collect::<Vec<_>>()
            )
            .as_deref(),
            Ok("https://api.bilibili.com/x/web-interface/view?bvid=BV12jSUBzE6D")
        );
        assert_eq!(
            api_url("https://evil.cn/x", &[]).unwrap_err(),
            "接口路径无效"
        );
        assert_eq!(api_url("//evil.cn/x", &[]).unwrap_err(), "接口路径无效");
        assert_eq!(
            api_url("x/web-interface/view", &[]).unwrap_err(),
            "接口路径无效"
        );
        // `?` 与 `#` 会吞掉后面拼的参数，直接拒
        assert!(api_url("/x/view?a=1", &[]).is_err());
        assert!(api_url("/x/view#frag", &[]).is_err());
    }

    #[test]
    fn api_url_encodes_like_reqwest_query() {
        let url = api_url(
            "/x/s",
            &[param("q", "a b"), param("t", "1+1"), param("k", "a~b")],
        )
        .unwrap();
        assert_eq!(url, "https://api.bilibili.com/x/s?q=a+b&t=1%2B1&k=a%7Eb");
    }

    #[test]
    fn playurl_and_favorites_params_match_original_commands() {
        assert_eq!(
            playurl_params("BV12jSUBzE6D", 42).unwrap(),
            params(&[
                ("bvid", "BV12jSUBzE6D"),
                ("cid", "42"),
                ("fnval", "16"),
                ("fourk", "1")
            ])
        );
        assert!(playurl_params("BV1", 1).is_err());
        assert!(playurl_params("BV12jSUBzE6D", 0).is_err());
        assert_eq!(
            favorite_items_params(7, 3).unwrap(),
            params(&[("media_id", "7"), ("pn", "3"), ("ps", "40")])
        );
        assert_eq!(favorite_items_params(0, 1).unwrap_err(), "收藏夹参数无效");
        assert_eq!(favorite_items_params(7, 0).unwrap_err(), "收藏夹参数无效");
        assert_eq!(
            favorite_items_params(7, 1001).unwrap_err(),
            "收藏夹参数无效"
        );
    }

    #[test]
    fn qr_poll_url_requires_a_clean_key() {
        assert_eq!(
            qr_poll_url("abc123").as_deref(),
            Ok("https://passport.bilibili.com/x/passport-login/web/qrcode/poll?qrcode_key=abc123")
        );
        assert!(qr_poll_url("").is_err());
        assert!(qr_poll_url("a b").is_err());
        assert!(qr_poll_url("a=b").is_err());
        assert!(qr_poll_url(&"k".repeat(257)).is_err());
        assert!(qr_poll_url(&"k".repeat(256)).is_ok());
    }

    #[test]
    fn video_referer_requires_valid_bvid() {
        assert_eq!(
            video_referer("BV12jSUBzE6D").as_deref(),
            Some("https://www.bilibili.com/video/BV12jSUBzE6D")
        );
        assert_eq!(video_referer("BV1"), None);
    }

    // -- 外链闸门 --

    #[test]
    fn image_urls_only_from_own_cdn() {
        assert_eq!(
            safe_bili_image("https://i0.hdslb.com/bfs/face/a.jpg").as_deref(),
            Some("https://i0.hdslb.com/bfs/face/a.jpg")
        );
        assert_eq!(
            safe_bili_image("http://i0.hdslb.com/bfs/face/a.jpg").as_deref(),
            Some("https://i0.hdslb.com/bfs/face/a.jpg")
        );
        assert_eq!(
            safe_bili_image("https://www.bilibili.com/logo.png").as_deref(),
            Some("https://www.bilibili.com/logo.png")
        );
        assert_eq!(safe_bili_image("https://i0.hdslb.com:8443/a.jpg"), None);
        assert_eq!(safe_bili_image("https://hdslb.com.evil.cn/a.jpg"), None);
        assert_eq!(safe_bili_image("https://user@i0.hdslb.com/a.jpg"), None);
        assert_eq!(safe_bili_image("https://attacker.example/a.jpg"), None);
        assert_eq!(safe_bili_image(""), None);
    }

    #[test]
    fn subtitle_urls_get_scheme_and_host_check() {
        assert_eq!(
            bili_subtitle_url("//aisubtitle.hdslb.com/a.json").as_deref(),
            Some("https://aisubtitle.hdslb.com/a.json")
        );
        assert_eq!(
            bili_subtitle_url("http://aisubtitle.hdslb.com/a.json").as_deref(),
            Some("https://aisubtitle.hdslb.com/a.json")
        );
        assert_eq!(
            bili_subtitle_url("https://aisubtitle.hdslb.com/a.json?auth_key=1").as_deref(),
            Some("https://aisubtitle.hdslb.com/a.json?auth_key=1")
        );
        assert_eq!(bili_subtitle_url("  "), None);
        assert_eq!(bili_subtitle_url("https://hdslb.com.evil.cn/a.json"), None);
        assert_eq!(
            bili_subtitle_url(
                "https://i0.hdslb.com/a.json"
                    .replace("https", "ftp")
                    .as_str()
            ),
            None
        );
        assert_eq!(
            bili_subtitle_url("https://user@aisubtitle.hdslb.com/a.json"),
            None
        );
    }

    #[test]
    fn audio_urls_follow_the_mcdn_port_exception() {
        assert!(
            bili_audio_url("https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/01/audio.m4s")
                .is_some()
        );
        assert!(bili_audio_url("https://m.bilivideo.cn/a.m4s").is_some());
        // 4483 只对 mcdn 放行
        assert!(bili_audio_url("https://x.mcdn.bilivideo.cn:4483/a.m4s").is_some());
        assert_eq!(bili_audio_url("https://x.bilivideo.com:4483/a.m4s"), None);
        assert_eq!(bili_audio_url("https://x.bilivideo.com:8080/a.m4s"), None);
        assert_eq!(
            bili_audio_url("http://upos-sz-mirrorcos.bilivideo.com/a.m4s"),
            None
        );
        assert_eq!(bili_audio_url("https://bilivideo.com.evil.cn/a.m4s"), None);
        assert_eq!(bili_audio_url("not a url"), None);
    }

    // -- 登录态纯逻辑 --

    #[test]
    fn csrf_extraction_is_strict() {
        assert_eq!(
            csrf_of("SESSDATA=x; bili_jct=abcdef123456; DedeUserID=1").as_deref(),
            Some("abcdef123456")
        );
        assert_eq!(
            csrf_of("  bili_jct=abc  ; SESSDATA=x").as_deref(),
            Some("abc")
        );
        assert_eq!(csrf_of("SESSDATA=x"), None);
        assert_eq!(csrf_of("bili_jct=; SESSDATA=x"), None);
        assert_eq!(csrf_of("bili_jct=has space"), None);
        assert_eq!(csrf_of(&format!("bili_jct={}", "a".repeat(65))), None);
        assert_eq!(
            csrf_of(&format!("bili_jct={}", "a".repeat(64))).as_deref(),
            Some(&"a".repeat(64)[..])
        );
        // 只取第一个可用值
        assert_eq!(
            csrf_of("bili_jct=first; bili_jct=second").as_deref(),
            Some("first")
        );
    }

    #[test]
    fn set_cookie_merge_and_sessdata_probe() {
        assert_eq!(
            merge_set_cookie(&["SESSDATA=abc; Path=/; HttpOnly", "bili_jct=def; Path=/", ""]),
            "SESSDATA=abc; bili_jct=def"
        );
        assert_eq!(merge_set_cookie(&[]), "");
        assert!(cookie_has_sessdata("SESSDATA=abc; bili_jct=def"));
        assert!(cookie_has_sessdata("  SESSDATA=abc"));
        assert!(!cookie_has_sessdata("SESSDATA2=abc"));
        assert!(!cookie_has_sessdata(""));
    }

    #[test]
    fn qr_status_codes_map_to_frontend_states() {
        assert_eq!(qr_poll_status(86101), Some("waiting"));
        assert_eq!(qr_poll_status(86090), Some("scanned"));
        assert_eq!(qr_poll_status(86038), Some("expired"));
        assert_eq!(qr_poll_status(0), Some("success"));
        assert_eq!(qr_poll_status(-101), None);
    }

    #[test]
    fn qr_generate_response_is_validated() {
        let ok = json!({"code":0,"data":{"url":"https://passport.bilibili.com/x/passport-login/web/qrcode?qr_id=1","qrcode_key":"abc123"}});
        assert_eq!(
            parse_qr_generate(&ok).unwrap()["qrcodeKey"],
            json!("abc123")
        );
        assert_eq!(
            parse_qr_generate(&json!({"code":-101})).unwrap_err(),
            "获取 B 站二维码失败"
        );
        assert_eq!(
            parse_qr_generate(&json!({"code":0,"data":{}})).unwrap_err(),
            "二维码数据不完整"
        );
        assert_eq!(
            parse_qr_generate(
                &json!({"code":0,"data":{"url":"http://passport.bilibili.com/x","qrcode_key":"a"}})
            )
            .unwrap_err(),
            "二维码地址无效"
        );
        assert_eq!(
            parse_qr_generate(
                &json!({"code":0,"data":{"url":"https://evil.cn/","qrcode_key":"a"}})
            )
            .unwrap_err(),
            "二维码地址无效"
        );
        assert_eq!(
            parse_qr_generate(&json!({"code":0,"data":{"url":"https://account.bilibili.com/x","qrcode_key":"a;b"}})).unwrap_err(),
            "二维码标识无效"
        );
        assert_eq!(
            parse_qr_generate(
                &json!({"code":0,"data":{"url":"https://passport.bilibili.com/x","qrcode_key":""}})
            )
            .unwrap_err(),
            "二维码标识无效"
        );
    }

    #[test]
    fn qr_poll_response_requires_sessdata_only_on_success() {
        let waiting = json!({"code":0,"data":{"code":86101}});
        assert_eq!(
            parse_qr_poll(&waiting, &[]).unwrap()["status"],
            json!("waiting")
        );
        let scanned = json!({"code":0,"data":{"code":86090}});
        assert_eq!(
            parse_qr_poll(&scanned, &["SESSDATA=x; Path=/"]).unwrap()["cookie"],
            Value::Null
        );
        let success = json!({"code":0,"data":{"code":0}});
        assert_eq!(
            parse_qr_poll(&success, &["SESSDATA=x; Path=/", "bili_jct=y; Path=/"]).unwrap()
                ["cookie"],
            json!("SESSDATA=x; bili_jct=y")
        );
        assert_eq!(
            parse_qr_poll(&success, &["DedeUserID=1; Path=/"]).unwrap_err(),
            "登录响应缺少会话信息"
        );
        assert_eq!(
            parse_qr_poll(&json!({"code":-101}), &[]).unwrap_err(),
            "查询二维码失败"
        );
        assert_eq!(
            parse_qr_poll(&json!({"code":0,"data":{"code":1919810}}), &[]).unwrap_err(),
            "未知二维码状态"
        );
    }

    #[test]
    fn nav_identity_and_profile() {
        let good = json!({"code":0,"data":{"isLogin":true,"uname":"阿听","mid":114}});
        assert_eq!(
            parse_nav_identity(&good).unwrap(),
            json!({"name":"阿听","mid":114})
        );
        assert_eq!(
            parse_nav_identity(&json!({"code":-101})).unwrap_err(),
            "B 站账号验证失败"
        );
        assert_eq!(
            parse_nav_identity(&json!({"code":0,"data":{"isLogin":false}})).unwrap_err(),
            "B 站账号验证失败"
        );
        assert_eq!(
            parse_nav_identity(&json!({"code":0,"data":{"isLogin":true,"uname":"","mid":1}}))
                .unwrap_err(),
            "B 站账号信息不完整"
        );
        assert_eq!(
            parse_nav_identity(&json!({"code":0,"data":{"isLogin":true,"uname":"x","mid":0}}))
                .unwrap_err(),
            "B 站账号信息不完整"
        );

        assert!(nav_logged_out(&json!({"code":-101})));
        assert!(nav_logged_out(&json!({"code":0,"data":{"isLogin":false}})));
        assert!(!nav_logged_out(&good));
        assert_eq!(nav_profile(&json!({"code":-101})), Value::Null);

        let profile = nav_profile(&json!({
            "code": 0,
            "data": {
                "isLogin": true, "mid": 114, "uname": "阿听", "face": "http://i0.hdslb.com/bfs/face/a.jpg",
                "sign": "唱", "level_info": {"current_level": 6}
            }
        }));
        assert_eq!(profile["status"], json!("success"));
        assert_eq!(
            profile["avatar"],
            json!("https://i0.hdslb.com/bfs/face/a.jpg")
        );
        assert_eq!(profile["level"], json!(6));
        assert_eq!(profile["following"], Value::Null); // 关注数要再打一个接口，留给网络层

        // 签名截到 120 字
        let long = nav_profile(&json!({"code":0,"data":{"isLogin":true,"sign":"字".repeat(200)}}));
        assert_eq!(long["sign"].as_str().unwrap().chars().count(), 120);
        assert_eq!(
            nav_profile(&json!({"code":0,"data":{"isLogin":true}}))["sign"],
            Value::Null
        );
    }

    #[test]
    fn wbi_keys_come_from_nav() {
        let nav = json!({"data":{"wbi_img":{"img_url":IMAGE,"sub_url":SUB}}});
        let keys = parse_wbi_keys(&nav).unwrap();
        assert_eq!(keys["image"], json!(IMAGE));
        assert_eq!(
            parse_wbi_keys(&json!({"data":{}})).unwrap_err(),
            "缺少搜索参数"
        );
        assert!(wbi_mixin_key(
            keys["image"].as_str().unwrap(),
            keys["sub"].as_str().unwrap()
        )
        .is_ok());
    }

    // -- 响应映射 --

    #[test]
    fn code_gate_formats_upstream_codes() {
        assert!(ensure_code_zero(&json!({"code":0}), "B 站搜索").is_ok());
        assert_eq!(
            ensure_code_zero(&json!({"code":-509}), "B 站搜索").unwrap_err(),
            "B 站搜索失败：-509"
        );
        assert_eq!(
            ensure_code_zero(&json!({}), "获取收藏夹").unwrap_err(),
            "获取收藏夹失败：-1"
        );
    }

    #[test]
    fn search_results_are_trimmed() {
        let items: Vec<Value> = (0..25).map(|i| json!({"bvid":format!("BV{i:010}"),"title":"歌","author":"UP","duration":180,"pic":"https://i0.hdslb.com/a.jpg"})).collect();
        let mapped = map_search(&json!({"code":0,"data":{"result":items}})).unwrap();
        assert_eq!(mapped.len(), 20);
        assert_eq!(
            mapped[0],
            json!({"bvid":"BV0000000000","title":"歌","uploader":"UP","duration":180,"cover":"https://i0.hdslb.com/a.jpg"})
        );
        assert_eq!(
            map_search(&json!({"code":0,"data":{}})).unwrap_err(),
            "B 站搜索响应不完整"
        );
        assert_eq!(
            map_search(&json!({"code":-509})).unwrap_err(),
            "B 站搜索失败：-509"
        );
    }

    #[test]
    fn favorite_folder_and_item_mapping() {
        let folders: Vec<Value> = (0..120)
            .map(|i| json!({"id":i,"title":format!("藏{i}"),"media_count":3,"cover":"c"}))
            .collect();
        let mapped = map_favorite_folders(&json!({"code":0,"data":{"list":folders}})).unwrap();
        assert_eq!(mapped.len(), 100);
        assert_eq!(
            mapped[0],
            json!({"id":0,"title":"藏0","count":3,"cover":"c"})
        );
        assert!(map_favorite_folders(&json!({"code":0,"data":{}}))
            .unwrap()
            .is_empty());
        assert_eq!(
            map_favorite_folders(&json!({"code":-1})).unwrap_err(),
            "获取收藏夹失败：-1"
        );

        let items: Vec<Value> = (0..45).map(|i| json!({"bvid":format!("BV{i:010}"),"title":"歌","upper":{"name":"UP"},"duration":1,"cover":"c"})).collect();
        let detail = json!({"code":0,"data":{"medias":items,"has_more":true,"info":{"media_count":45,"title":"我的","intro":"简介"}}});
        let mapped = map_favorite_items(&detail).unwrap();
        assert_eq!(mapped["items"].as_array().unwrap().len(), 40);
        assert_eq!(mapped["items"][0]["uploader"], json!("UP"));
        assert_eq!(mapped["hasMore"], json!(true));
        assert_eq!(mapped["count"], json!(45));
        assert_eq!(mapped["title"], json!("我的"));
        assert_eq!(
            map_favorite_items(&json!({"code":0,"data":{}})).unwrap()["items"],
            json!([])
        );
        assert_eq!(
            map_favorite_items(&json!({"code":3})).unwrap_err(),
            "获取收藏夹内容失败：3"
        );
    }

    #[test]
    fn view_detail_mapping_covers_parts_and_pages() {
        let detail = json!({
            "code": 0,
            "data": {
                "View": {"cid":114,"title":"歌名","desc":"简介","duration":200,"videos":3,
                         "pages":[{"part":"P1"},{"part":"P2"}]},
                "Tags": [{"tag_type":"music"},{"tag_type":"bgm","tag_name":"发现《晴天》"}]
            }
        });
        let mapped = map_view_detail(&detail).unwrap();
        assert_eq!(mapped["cid"], json!(114));
        assert_eq!(mapped["part"], json!("P1"));
        assert_eq!(mapped["pages"], json!(3));
        assert_eq!(mapped["bgm"], json!("晴天"));

        // 没有分 P 时 part 退回标题，pages 至少为 1
        let single =
            map_view_detail(&json!({"code":0,"data":{"View":{"cid":0,"title":"标题"}}})).unwrap();
        assert_eq!(single["part"], json!("标题"));
        assert_eq!(single["pages"], json!(1));
        assert_eq!(single["bgm"], json!(""));
        // videos 优先（原实现如此），pages 数组只在 videos 缺失时兜底，结果至少为 1
        let mismatch =
            map_view_detail(&json!({"code":0,"data":{"View":{"videos":1,"pages":[{},{},{}]}}}))
                .unwrap();
        assert_eq!(mismatch["pages"], json!(1));
        assert_eq!(
            map_view_detail(&json!({"code":-404})).unwrap_err(),
            "获取视频信息失败：-404"
        );
    }

    #[test]
    fn bgm_tag_strips_the_discovery_prefix() {
        assert_eq!(
            bgm_tag(&json!([{"tag_type": "bgm", "tag_name": "发现《晴天》"}])),
            "晴天"
        );
        assert_eq!(
            bgm_tag(&json!([{"tag_type": "bgm", "tag_name": "发现 晴天 "}])),
            "晴天"
        );
        assert_eq!(
            bgm_tag(
                &json!([{"tag_type": "music", "tag_name": "流行"}, {"tag_type": "bgm", "tag_name": "《一路有你》"}])
            ),
            "一路有你"
        );
        assert_eq!(bgm_tag(&json!([{"tag_type": "music"}])), "");
        assert_eq!(bgm_tag(&json!({"not": "an array"})), "");
        assert_eq!(bgm_tag(&Value::Null), "");
        let long = bgm_tag(
            &json!([{"tag_type": "bgm", "tag_name": format!("发现《{}》", "歌".repeat(200))}]),
        );
        assert_eq!(long.chars().count(), 120);
    }

    #[test]
    fn subtitle_tracks_are_filtered_and_capped() {
        let mut tracks: Vec<Value> = (0..12).map(|i| json!({"subtitle_url": format!("//aisubtitle.hdslb.com/{i}.json"), "lan": format!("ai-{i}")})).collect();
        tracks.insert(
            0,
            json!({"subtitle_url": "https://evil.cn/x.json", "lan": "en"}),
        );
        tracks.insert(1, json!({"lan": "ja"}));
        let mapped =
            map_subtitles(&json!({"code":0,"data":{"subtitle":{"subtitles":tracks}}})).unwrap();
        // take(8) 数的是原始轨道，被丢掉的非法地址也占名额：8 条里只剩 6 条
        assert_eq!(mapped.len(), 6);

        let mixed = map_subtitles(&json!({"code":0,"data":{"subtitle":{"subtitles":[
            {"subtitle_url":"//aisubtitle.hdslb.com/a.json","lan":"ai-zh","type":1},
            {"subtitle_url":"//aisubtitle.hdslb.com/b.json","lan":"zh-CN","lan_doc":"中文人工","ai_type":0},
            {"subtitle_url":"//aisubtitle.hdslb.com/c.json","lan":"ai-en"},
        ]}}})).unwrap();
        assert_eq!(mixed[0]["ai"], json!(true));
        assert_eq!(mixed[1]["ai"], json!(false));
        assert_eq!(mixed[1]["lanDoc"], json!("中文人工"));
        assert_eq!(mixed[2]["ai"], json!(true)); // lan 前缀 ai- 也算 AI 字幕
        assert_eq!(mixed[2]["lanDoc"], json!("ai-en")); // lan_doc 缺失时退回 lan
        assert_eq!(
            mixed[0]["url"],
            json!("https://aisubtitle.hdslb.com/a.json")
        );
        assert!(map_subtitles(&json!({"code":0,"data":{}}))
            .unwrap()
            .is_empty());
        assert_eq!(
            map_subtitles(&json!({"code":-403})).unwrap_err(),
            "获取字幕列表失败：-403"
        );
    }

    #[test]
    fn subtitle_cues_need_all_three_fields() {
        let cues = map_subtitle_cues(&json!({"body":[
            {"content":"第一句","from":0.0,"to":1.5},
            {"content":123,"from":0,"to":1},
            {"from":0,"to":1},
            {"content":"没有时间轴"},
        ]}));
        assert_eq!(cues.len(), 1);
        assert_eq!(cues[0]["content"], json!("第一句"));
        assert!(map_subtitle_cues(&json!({})).is_empty());
        assert_eq!(map_subtitle_cues(&json!({"body":[null]})).len(), 0);
        let many = json!({"body": (0..2002).map(|_| json!({"content":"行","from":0,"to":1})).collect::<Vec<_>>()});
        assert_eq!(map_subtitle_cues(&many).len(), 2000);
    }

    #[test]
    fn fav_membership_state_is_validated() {
        assert_eq!(
            map_fav_membership(&json!({"code":0,"data":{"list":null,"count":0}})).unwrap(),
            Vec::<Value>::new()
        );
        let mapped = map_fav_membership(&json!({"code":0,"data":{"list":[
            {"id":1,"title":"默认","media_count":9,"fav_state":1},
            {"id":2,"title":"其他","media_count":0,"fav_state":0},
        ]}}))
        .unwrap();
        assert_eq!(
            mapped[0],
            json!({"id":1,"title":"默认","count":9,"selected":true})
        );
        assert_eq!(mapped[1]["selected"], json!(false));
        assert_eq!(
            map_fav_membership(&json!({"code":0,"data":{"list":[{"id":1,"fav_state":2}]}}))
                .unwrap_err(),
            "收藏状态不完整，请重试"
        );
        assert_eq!(
            map_fav_membership(&json!({"code":0,"data":{}})).unwrap_err(),
            "收藏夹状态数据不完整"
        );
        assert_eq!(
            map_fav_membership(&json!({"code":-1})).unwrap_err(),
            "读取视频收藏状态失败：-1"
        );
    }

    #[test]
    fn folder_ownership_and_info_shape() {
        let info = json!({"mid":114,"id":7,"title":"我的","intro":"简介","attr":1,"cover":"https://i0.hdslb.com/c.jpg"});
        check_fav_owner(&info, 114, 7).expect("own folder is editable");
        let shape = map_fav_info(&info, 7);
        assert_eq!(
            shape,
            json!({"id":7,"title":"我的","intro":"简介","privacy":true,"cover":"https://i0.hdslb.com/c.jpg"})
        );
        assert_eq!(map_fav_info(&json!({"attr":0}), 7)["privacy"], json!(false));
        assert_eq!(map_fav_info(&json!({}), 7)["privacy"], json!(false));
        assert_eq!(map_fav_info(&json!({}), 7)["title"], Value::Null);

        assert_eq!(
            check_fav_owner(&info, 115, 7).unwrap_err(),
            "只能编辑自己的收藏夹"
        );
        assert_eq!(
            check_fav_owner(&info, 114, 8).unwrap_err(),
            "只能编辑自己的收藏夹"
        );
        assert_eq!(
            check_fav_owner(&info, 114, 0).unwrap_err(),
            "收藏夹参数无效"
        );
        assert_eq!(
            check_fav_owner(&json!({"mid":114,"id":7,"title":"t","intro":"i"}), 114, 7)
                .unwrap_err(),
            "收藏夹资料不完整，请重试"
        );
    }

    #[test]
    fn cid_and_aid_need_positive_values() {
        assert_eq!(
            extract_cid(&json!({"code":0,"data":{"cid":114}})).unwrap(),
            114
        );
        assert_eq!(
            extract_cid(&json!({"data":{"cid":0}})).unwrap_err(),
            "视频信息不完整"
        );
        assert_eq!(extract_cid(&json!({})).unwrap_err(), "视频信息不完整");
        assert_eq!(extract_aid(&json!({"data":{"aid":514}})).unwrap(), 514);
        assert_eq!(
            extract_aid(&json!({"data":{"aid":-1}})).unwrap_err(),
            "视频信息不完整"
        );
    }

    // -- 音轨挑选 --

    #[test]
    fn audio_renditions_prefer_aac_and_sort_by_bandwidth() {
        let data = json!({"code":0,"data":{"dash":{"audio":[
            {"id":30280,"bandwidth":320,"codecs":"mp4a.40.2","baseUrl":"https://a.bilivideo.com/a.m4s",
             "backupUrl":["https://b.bilivideo.com/b.m4s","https://a.bilivideo.com/a.m4s","https://evil.cn/x.m4s"]},
            {"id":30216,"bandwidth":640,"codecs":"mp4a.40.2","base_url":"https://c.bilivideo.com/c.m4s"},
            {"id":30250,"bandwidth":9999,"codecs":"ec-3","baseUrl":"https://d.bilivideo.com/d.m4s"},
        ]}}});
        let picked = pick_audio_renditions(&data).unwrap();
        // ec-3 不是 WebView 能解的，整条不参与排序
        assert_eq!(picked.len(), 2);
        assert_eq!(picked[0]["id"], json!(30216));
        assert_eq!(picked[1]["id"], json!(30280));
        // 重复地址与非法域名都进不来
        assert_eq!(
            picked[1]["urls"],
            json!([
                "https://a.bilivideo.com/a.m4s",
                "https://b.bilivideo.com/b.m4s"
            ])
        );
    }

    #[test]
    fn audio_renditions_fallback_and_caps() {
        // 没有 AAC 时退回全部音轨，仍按带宽降序
        let no_aac = json!({"code":0,"data":{"dash":{"audio":[
            {"id":30250,"bandwidth":10,"codecs":"ec-3","baseUrl":"https://a.bilivideo.com/a.m4s"},
            {"id":30251,"bandwidth":20,"codecs":"ac-4","baseUrl":"https://b.bilivideo.com/b.m4s"},
        ]}}});
        let picked = pick_audio_renditions(&no_aac).unwrap();
        assert_eq!(
            picked
                .iter()
                .map(|item| item["id"].clone())
                .collect::<Vec<_>>(),
            vec![json!(30251), json!(30250)]
        );

        let many = json!({"code":0,"data":{"dash":{"audio": (0..5).map(|i| json!({
            "id": 30280, "bandwidth": i, "codecs": "mp4a",
            "baseUrl": format!("https://m{i}.bilivideo.com/a.m4s"),
            "backupUrl": (0..8).map(|j| format!("https://m{i}.bilivideo.com/{j}.m4s")).collect::<Vec<_>>(),
        })).collect::<Vec<_>>()}}});
        let picked = pick_audio_renditions(&many).unwrap();
        assert_eq!(picked.len(), MAX_RENDITIONS);
        assert_eq!(picked[0]["urls"].as_array().unwrap().len(), MAX_MIRRORS);

        // 地址全不合法的音轨不占名额
        let junk = json!({"code":0,"data":{"dash":{"audio":[
            {"id":30280,"codecs":"mp4a","baseUrl":"http://a.bilivideo.com/a.m4s"},
            {"id":30280,"codecs":"mp4a","baseUrl":"https://a.bilivideo.com/ok.m4s"},
        ]}}});
        let picked = pick_audio_renditions(&junk).unwrap();
        assert_eq!(picked.len(), 1);
        assert_eq!(
            pick_audio_renditions(&json!({"code":-404})).unwrap_err(),
            "获取播放地址失败：-404"
        );
        assert!(pick_audio_renditions(&json!({"code":0,"data":{}}))
            .unwrap()
            .is_empty());
    }

    // -- 写接口表单 --

    const COOKIE: &str = "SESSDATA=abc; bili_jct=jct123; DedeUserID=114";

    #[test]
    fn fav_create_form_validates_title_and_csrf() {
        let form = fav_create_form("  我的歌单  ", None, COOKIE).unwrap();
        assert_eq!(
            form,
            params(&[
                ("title", "我的歌单"),
                ("intro", ""),
                ("cover", ""),
                ("privacy", "0"),
                ("csrf", "jct123")
            ])
        );
        assert_eq!(
            fav_create_form("歌", Some(true), COOKIE).unwrap()[3],
            param("privacy", "1")
        );
        assert_eq!(
            fav_create_form("", None, COOKIE).unwrap_err(),
            "收藏夹名称需为 1~20 个字"
        );
        assert_eq!(
            fav_create_form("   ", None, COOKIE).unwrap_err(),
            "收藏夹名称需为 1~20 个字"
        );
        assert_eq!(
            fav_create_form(&"歌".repeat(21), None, COOKIE).unwrap_err(),
            "收藏夹名称需为 1~20 个字"
        );
        assert_eq!(
            fav_create_form("名字\n带换行", None, COOKIE).unwrap_err(),
            "收藏夹名称需为 1~20 个字"
        );
        assert_eq!(
            fav_create_form(&"歌".repeat(20), None, COOKIE)
                .unwrap()
                .len(),
            5
        );
        assert_eq!(
            fav_create_form("歌", None, "SESSDATA=abc").unwrap_err(),
            "登录信息缺少操作凭证，请重新登录 B 站"
        );
    }

    #[test]
    fn fav_edit_and_delete_forms() {
        let form = fav_edit_form(
            7,
            "改名",
            "简介",
            true,
            "https://i0.hdslb.com/c.jpg",
            COOKIE,
        )
        .unwrap();
        assert_eq!(form[0], param("media_id", "7"));
        assert_eq!(form[4], param("cover", "https://i0.hdslb.com/c.jpg"));
        assert_eq!(form[5], param("csrf", "jct123"));
        assert_eq!(
            fav_edit_form(0, "改名", "", false, "", COOKIE).unwrap_err(),
            "收藏夹参数无效"
        );
        assert_eq!(
            fav_edit_form(7, "", "", false, "", COOKIE).unwrap_err(),
            "收藏夹名称需为 1~20 个字"
        );
        assert_eq!(
            fav_edit_form(7, "改名", &"介".repeat(201), false, "", COOKIE).unwrap_err(),
            "简介最多 200 个字"
        );
        assert!(fav_edit_form(7, "改名", &"介".repeat(200), false, "", COOKIE).is_ok());

        assert_eq!(
            fav_delete_form(7, COOKIE).unwrap(),
            params(&[("media_ids", "7"), ("csrf", "jct123")])
        );
        assert_eq!(fav_delete_form(0, COOKIE).unwrap_err(), "收藏夹参数无效");
        assert!(fav_delete_form(7, "SESSDATA=abc").is_err());
    }

    #[test]
    fn fav_deal_form_joins_ids_and_needs_aid() {
        let form = fav_deal_form("BV12jSUBzE6D", 514, &[3, 0, 1], &[2], COOKIE).unwrap();
        assert_eq!(
            form,
            params(&[
                ("rid", "514"),
                ("type", "2"),
                ("add_media_ids", "3,1"),
                ("del_media_ids", "2"),
                ("csrf", "jct123")
            ])
        );
        // 只加入 / 只移出都合法，另一侧是空串
        assert_eq!(
            fav_deal_form("BV12jSUBzE6D", 514, &[1], &[], COOKIE).unwrap()[3],
            param("del_media_ids", "")
        );
        assert_eq!(
            fav_deal_form("BV1", 514, &[1], &[], COOKIE).unwrap_err(),
            "视频标识无效"
        );
        assert_eq!(
            fav_deal_form("BV12jSUBzE6D", 514, &[0], &[0], COOKIE).unwrap_err(),
            "没有要变更的收藏夹"
        );
        assert_eq!(
            fav_deal_form("BV12jSUBzE6D", 514, &[], &[], COOKIE).unwrap_err(),
            "没有要变更的收藏夹"
        );
        assert_eq!(
            fav_deal_form("BV12jSUBzE6D", 0, &[1], &[], COOKIE).unwrap_err(),
            "视频信息不完整"
        );
        assert_eq!(
            fav_deal_form(
                "BV12jSUBzE6D",
                514,
                &(1..=21).collect::<Vec<u64>>(),
                &[],
                COOKIE
            )
            .unwrap_err(),
            "单次最多变更 20 个加入和 20 个移出收藏夹"
        );
        let capped = fav_deal_form(
            "BV12jSUBzE6D",
            514,
            &(1..=20).collect::<Vec<u64>>(),
            &[],
            COOKIE,
        )
        .unwrap();
        assert_eq!(
            capped[2],
            param(
                "add_media_ids",
                (1..=20u64)
                    .map(|id| id.to_string())
                    .collect::<Vec<_>>()
                    .join(",")
            )
        );
    }

    // -- C ABI --

    #[test]
    fn ffi_round_trips_the_hot_paths() {
        assert_eq!(
            invoke_ok("parse_video", json!({"input": " https://b23.tv/abc "})),
            video_target_json(VideoTarget::ShortLink)
        );
        assert_eq!(
            invoke_ok(
                "parse_video",
                json!({"input": "bilibili.com/video/BV1xx411c7mD?p=4"})
            )["page"],
            json!(4)
        );

        let signed = invoke_ok(
            "wbi_sign",
            json!({"image": IMAGE, "sub": SUB, "params": {"foo": "114", "bar": "514", "zab": "1919810"}, "wts": 1702204169}),
        );
        assert_eq!(
            signed["query"],
            json!(
                "bar=514&foo=114&wts=1702204169&zab=1919810&w_rid=8f6f2b5b3d485fe1886cec6a0be8c5d4"
            )
        );
        assert_eq!(signed["mixinKey"], json!(MIXIN));
        assert_eq!(signed["wRid"], json!("8f6f2b5b3d485fe1886cec6a0be8c5d4"));

        // 已有 mixinKey 时不必再给密钥地址；数字与布尔会被转成字面量
        let reuse = invoke_ok(
            "wbi_sign",
            json!({"mixinKey": MIXIN, "params": {"a": 1, "b": true, "c": null}, "wts": 5}),
        );
        assert_eq!(
            reuse["query"]
                .as_str()
                .unwrap()
                .split_once("&w_rid=")
                .unwrap()
                .0,
            "a=1&b=true&c=&wts=5"
        );

        assert_eq!(
            invoke_ok("wbi_mixin", json!({"image": IMAGE, "sub": SUB}))["mixinKey"],
            json!(MIXIN)
        );
        assert_eq!(
            invoke_ok(
                "search_query",
                json!({"keyword": "晴天", "image": IMAGE, "sub": SUB, "wts": 1})
            )["query"]
                .as_str()
                .map(|query| check_search_query(query).is_ok()),
            Some(true)
        );
        assert_eq!(
            invoke_ok("csrf", json!({"cookie": COOKIE}))["csrf"],
            json!("jct123")
        );
        assert_eq!(
            invoke_ok(
                "sanitize_url",
                json!({"kind": "audio", "url": "https://a.bilivideo.com/a.m4s"})
            )["url"],
            json!("https://a.bilivideo.com/a.m4s")
        );
        assert_eq!(
            invoke_ok(
                "sanitize_url",
                json!({"kind": "audio", "url": "https://evil.cn/a.m4s"})
            )["url"],
            Value::Null
        );
        assert_eq!(
            invoke_ok("form_fav_delete", json!({"folder": 7, "cookie": COOKIE})),
            form_json(fav_delete_form(7, COOKIE).unwrap())
        );
        // snake_case 拼写同样认，与 db 层的容错口径一致
        assert_eq!(
            invoke_ok("qr_poll_url", json!({"qrcode_key": "abc123"}))["url"],
            json!(
                "https://passport.bilibili.com/x/passport-login/web/qrcode/poll?qrcode_key=abc123"
            )
        );
    }

    #[test]
    fn ffi_splits_bad_input_from_upstream_data() {
        assert_eq!(invoke_code("nope", json!({})).1, "bad_request");
        assert_eq!(
            invoke_code(
                "wbi_sign",
                json!({"image": "https://evil.cn/a.png", "sub": SUB, "params": {}})
            )
            .1,
            "bad_request"
        );
        assert_eq!(
            invoke_code("wbi_sign", json!({"mixinKey": MIXIN})).1,
            "bad_request"
        );
        assert_eq!(
            invoke_code("parse_video", json!({"input": 12})).1,
            "bad_request"
        );
        assert_eq!(
            invoke_code(
                "sanitize_url",
                json!({"kind": "video", "url": "https://a.bilivideo.com/a.m4s"})
            )
            .1,
            "bad_request"
        );
        assert_eq!(
            invoke_code(
                "form_fav_create",
                json!({"title": "歌", "cookie": "SESSDATA=x"})
            )
            .1,
            "bad_request"
        );
        // 上游结构问题不是调用方的错
        assert_eq!(
            invoke_code("map_search", json!({"json": {"code": -509}})).1,
            "bili_data"
        );
        assert_eq!(
            invoke_code("extract_cid", json!({"json": {}})).1,
            "bili_data"
        );
        assert_eq!(invoke_code("nav_profile", json!({})).1, "bad_request");
    }

    #[test]
    fn ffi_never_leaves_the_c_abi_broken() {
        // 空指针、非法 UTF-8、非法 JSON、args 不是对象：都要回一句合法 JSON。
        // CString 必须先落到局部变量：探针要活过整个循环，`.as_ptr()` 挂在临时值上会悬垂。
        let probes = [
            CString::new("{ not json").unwrap(),
            CString::new("[1,2]").unwrap(),
            CString::new(r#"{"method":"csrf","args":"x"}"#).unwrap(),
            CString::new(r#"{"args":{}}"#).unwrap(),
        ];
        let needles = [
            "not valid JSON",
            "must carry a string",
            "\"args\" must be a JSON object",
            "must carry a string",
        ];
        let mut cases: Vec<(*const c_char, &str)> = vec![(std::ptr::null(), "null pointer")];
        cases.extend(
            probes
                .iter()
                .zip(needles.iter())
                .map(|(probe, needle)| (probe.as_ptr(), *needle)),
        );
        for (probe, needle) in cases {
            let ptr = zt_core_bili_invoke(probe);
            assert!(!ptr.is_null());
            let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
            crate::zt_core_string_free(ptr);
            let parsed: Value = serde_json::from_str(&text).expect("always valid JSON");
            assert_eq!(parsed["ok"], json!(false), "{text}");
            assert_eq!(parsed["code"], json!("bad_request"), "{text}");
            assert!(
                parsed["error"].as_str().unwrap().contains(needle),
                "{text} 应包含 {needle}"
            );
        }

        let request = CString::new(
            json!({"image": IMAGE, "sub": SUB, "params": {"keyword": "晴天"}, "wts": 1})
                .to_string(),
        )
        .unwrap();
        let ptr = zt_core_bili_wbi_sign(request.as_ptr());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        let parsed: Value = serde_json::from_str(&text).unwrap();
        assert_eq!(parsed["ok"], json!(true), "{parsed}");
        assert!(parsed["result"]["query"]
            .as_str()
            .unwrap()
            .starts_with("keyword=%E6%99%B4%E5%A4%A9&wts=1&"));

        // wbi_sign 收的是对象本体，不是 {method,args}
        let wrong = CString::new("[1]").unwrap();
        let ptr = zt_core_bili_wbi_sign(wrong.as_ptr());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        assert!(text.contains("must be a JSON object"), "{text}");

        let raw = CString::new("BV1xx411c7mD").unwrap();
        let ptr = zt_core_bili_parse_bvid(raw.as_ptr());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        let parsed: Value = serde_json::from_str(&text).unwrap();
        assert_eq!(
            parsed["result"],
            video_target_json(parse_video_input("BV1xx411c7mD"))
        );
        let ptr = zt_core_bili_parse_bvid(std::ptr::null());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        assert_eq!(
            serde_json::from_str::<Value>(&text).unwrap()["code"],
            json!("bad_request")
        );
    }

    #[test]
    fn wts_defaults_to_the_system_clock() {
        let before = epoch_seconds();
        let signed = invoke_ok("wbi_sign", json!({"mixinKey": MIXIN, "params": {"a": "b"}}));
        let query = signed["query"].as_str().unwrap().to_owned();
        let wts: i64 = query
            .split('&')
            .find_map(|pair| pair.strip_prefix("wts="))
            .and_then(|value| value.parse().ok())
            .expect("query carries wts");
        assert!((before..=epoch_seconds() + 1).contains(&wts), "wts={wts}");
    }
}
