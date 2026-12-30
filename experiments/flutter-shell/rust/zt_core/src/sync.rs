//! 阶段 2 的运输层：把本地 SQLite 的收藏、歌单、歌单曲目、逐曲歌词绑定同步到 ZT PocketBase。
//!
//! 搬自 `src-tauri/src/sync.rs`。协议不变式与原仓库一致（见 `infra/hk-pocketbase/README.md`
//! 与 `tests/dual-device.mjs`）：
//! - 增量游标用服务端 `updated`，游标存本机 `sync_state`
//! - 删除只写墓碑（`deletedAt`），远端只有墓碑时复活那一行而不是新插
//! - 未发送 outbox 的键优先于远端，pull 不覆盖它们
//! - 歌词绑定的手动指定压过另一台设备的自动命中
//! - filter 一律整段交给 reqwest query 编码，不手工转义
//!
//! # 与 Tauri 版的差异
//!
//! 只有外层形状不同，SQL、字段映射、错误话术逐条对齐原实现：
//!
//! 1. **`Db` → 全局连接**。原版从 `tauri::State` 拿 `Db`，这里走 [`crate::db`] 的进程级
//!    连接。原版每次查库都 `{ let conn = db.conn(); … }` 短暂持锁，网络请求期间不占连接；
//!    这里用 [`Lease`] 抽象同一条规则（真实现是 `GlobalLease`，测试是同一根内存连接），
//!    所以一次 flush 不会把 UI isolate 的 `zt_core_db_*` 调用堵在网络超时上。
//! 2. **async → sync + `Transport`**。原版 `sync_now` 是 `async fn`，由 Tauri 的运行时驱动；
//!    C ABI 是同步的，网络统一在 [`HttpTransport`] 里 `block_on`（与 [`crate::api`]、
//!    [`crate::webdav`] 同一个 runtime 与 client）。传输抽成 [`Transport`] trait 之后，
//!    push/pull 的状态机可以用假实现离线测，CI 不碰网络。
//! 3. **时间戳可注入**。原版的 `now_ms()` 写死在函数里，这里的 `sent_at` 与
//!    `SyncSummary::last_sync_at` 由调用方给（FFI 缺省取系统时钟），测试才能断言确定的值。
//!    `apply_remote_*` 落库时的 `updated_at` 仍取系统时钟，与原版一致。
//! 4. **`sync_set_session` 的 email 副作用没搬**。原命令还顺手把同邮箱的本地曲库账号设成
//!    当前会话，那是 `LocalState` 的会话胶水；实验壳里没有 Rust 侧的"当前账号"，Dart 侧
//!    用 `zt_core_db_invoke` 的 `account_list` 自己挑，再把 `userId` 传进来。
//!
//! # C ABI 协议
//!
//! 入参 UTF-8 C 字符串，返回新分配的 JSON C 字符串，用完交给 [`crate::zt_core_string_free`]。
//! ```json
//! // zt_core_sync_set_session(request_json)
//! { "base": "https://sync.xubuyuan.top", "token": "pb_...", "userId": "abc" }
//! → { "ok": true, "active": true }
//!   token / userId 缺任一（或为空串）就清空会话，回 active:false，不算错误（与原版一致）。
//!   base 缺省或空串用 DEFAULT_SYNC_BASE。
//! // zt_core_sync_clear_session() → { "ok": true }
//! // zt_core_sync_status(user_id: i64)      不访问网络
//! → { "ok": true, "active": true, "pending": 2, "lastSyncAt": 1735600000000 }
//! // zt_core_sync_flush(request_json)      推 outbox 再按集合增量拉取
//! { "userId": 1, "limit": 200, "pull": true, "nowMs": 0 }
//! → { "ok": true, "result": { "pushed": 3, "pulled": 1, "pending": 0, "lastSyncAt": 1735600000000 } }
//! { "ok": false, "result": null, "error": "给人看的文本", "code": "no_session" }
//! ```
//! `code` 是给 Dart 做分支的稳定标识，不要解析 `error` 文本：`bad_request`（入参不合法 /
//! 非法 JSON）、`db_closed`（还没 `zt_core_db_open`）、`db`（SQLite 报错）、
//! `no_session`（还没 `zt_core_sync_set_session`）、`remote`（网络 / PocketBase 报错，含登录失效）。
//!
//! 阻塞语义与 [`crate::api`] 相同：`zt_core_sync_flush` 在当前线程上跑完整轮同步，Dart 侧
//! 必须放到 worker isolate，别在 UI isolate 上调。会话里的 token 只存在内存，不落盘。

use std::ffi::c_char;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

use rusqlite::{params, Connection};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::api::{client, runtime};
use crate::db::{self, get_lyric_pref, set_lyric_pref, OutboxEntry};

/// 与 `src-tauri/src/sync.rs` 的 `DEFAULT_SYNC_BASE` 一致。
pub const DEFAULT_SYNC_BASE: &str = "https://sync.xubuyuan.top";

/// 一轮 flush 最多处理多少条 outbox（原版 `peek_pending(&conn, user, 200)`）。
const DEFAULT_PUSH_BATCH: i64 = 200;
/// FFI 允许的 limit 上下界，挡住"Dart 侧传 0 / 传一百万"。
const MAX_PUSH_BATCH: i64 = 1000;

/// 增量拉取的分页大小与页数上限（原版 200 / 50）。
const PULL_PAGE_SIZE: u32 = 200;
const PULL_MAX_PAGES: u32 = 50;
/// push 前查"活行还是墓碑"时用的 perPage（原版 5）。
const LOOKUP_PAGE_SIZE: u32 = 5;

/// 首次同步时的起始游标：PocketBase 的 `updated` 从建库起就大于它。
const EPOCH_CURSOR: &str = "1970-01-01 00:00:00.000Z";

/// 参与同步的集合，顺序即 pull 顺序：歌单要先于歌单曲目落地，否则条目找不到本地歌单。
/// 原版 `pull_collection` 的调用顺序同样是 favorites → playlists → playlist_tracks →
/// lyric_match_prefs。
const SYNCED_ENTITIES: [&str; 4] = [
    "favorites",
    "playlists",
    "playlist_tracks",
    "lyric_match_prefs",
];

/// 全局连接还没打开时的话术。
const DB_UNAVAILABLE: &str = "database is not open, call zt_core_db_open first";

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

// ---------------------------------------------------------------------------
// 纯函数：日期、转义、URL、请求体
// ---------------------------------------------------------------------------

/// 毫秒时间戳 → PocketBase date 文本（UTC，无时区后缀）。`<= 0` 回空串，
/// 服务端把空串当"未设置"，比塞一个 1970 年的假时间好。
pub fn pb_date(ms: i64) -> String {
    if ms <= 0 {
        return String::new();
    }
    let secs = ms / 1000;
    let days = secs / 86_400;
    let rem = secs % 86_400;
    let (h, m, s) = (rem / 3600, (rem % 3600) / 60, rem % 60);
    let (y, mo, d) = civil_from_days(days);
    format!(
        "{y:04}-{mo:02}-{d:02} {h:02}:{m:02}:{s:02}.{:03}",
        ms % 1000
    )
}

/// Howard Hinnant 的 days_from_civil 逆运算，纯整数、无闰表。
fn civil_from_days(z: i64) -> (i64, i64, i64) {
    let z = z + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = mp + if mp < 10 { 3 } else { -9 };
    (y + if m <= 2 { 1 } else { 0 }, m, d)
}

/// PocketBase filter 里的字符串转义。filter 的**结构**由这里拼，值里的引号与反斜杠
/// 靠这个函数挡；整段 filter 的 URL 编码交给 [`list_url`]（reqwest query 编码），
/// 不要在这里做百分号转义，否则会被编码两次。
pub fn pb_escape(value: &str) -> String {
    value.replace('\\', "\\\\").replace('\'', "\\'")
}

fn text(value: Option<&Value>) -> String {
    value
        .and_then(Value::as_str)
        .unwrap_or_default()
        .to_string()
}

/// `track_uid` 的前缀就是音源标识（`ncm:123` → `ncm`），远端按它做同源去重与展示。
fn source_kind(track_uid: &str) -> String {
    track_uid.split(':').next().unwrap_or_default().to_string()
}

fn is_deleted(item: &Value) -> bool {
    !text(item.get("deletedAt")).is_empty()
}

/// 集合根 URL（`/api/collections/{collection}/records`），带 id 时是单条记录 URL。
pub fn collection_url(
    base: &str,
    collection: &str,
    id: Option<&str>,
) -> Result<reqwest::Url, String> {
    let base = base.trim_end_matches('/');
    let path = match id {
        Some(id) => format!("{base}/api/collections/{collection}/records/{id}"),
        None => format!("{base}/api/collections/{collection}/records"),
    };
    reqwest::Url::parse(&path).map_err(|e| e.to_string())
}

/// 列表 URL：filter 整段交给 `query_pairs_mut` 编码（原版注释里的那条不变式），
/// `sort=updated` 让分页与游标推进有稳定顺序。
pub fn list_url(
    base: &str,
    collection: &str,
    filter: &str,
    page: u32,
    per_page: u32,
) -> Result<reqwest::Url, String> {
    let mut url = collection_url(base, collection, None)?;
    {
        let mut query = url.query_pairs_mut();
        query.append_pair("filter", filter);
        query.append_pair("sort", "updated");
        query.append_pair("page", &page.to_string());
        query.append_pair("perPage", &per_page.to_string());
    }
    Ok(url)
}

/// push 前"查活行还是墓碑"的挑法：优先没被删的那条，全是墓碑就用第一条——
/// 复活走 PATCH 那一行，不新插（否则 `(user, trackUid)` 唯一键会撞）。
fn pick_remote_id(items: &[Value]) -> String {
    items
        .iter()
        .find(|row| !is_deleted(row))
        .or_else(|| items.first())
        .map(|row| text(row.get("id")))
        .unwrap_or_default()
}

/// 新建时补上归属人。PocketBase 的规则是 `user = @request.auth.id`，缺这个字段服务端会拒。
fn with_user(body: &mut Value, session: &SyncSession) {
    body["user"] = json!(session.user_id);
}

// ---------------------------------------------------------------------------
// 会话
// ---------------------------------------------------------------------------

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SyncSession {
    pub base: String,
    pub token: String,
    pub user_id: String,
}

impl SyncSession {
    /// 与原版 `LocalState::set_sync_session` 同一条规则：token / user_id 任一为空就
    /// 回 `None`（调用方据此清空会话），base 空则用默认地址。
    pub fn new(base: &str, token: &str, user_id: &str) -> Option<Self> {
        if token.is_empty() || user_id.is_empty() {
            return None;
        }
        let base = if base.trim().is_empty() {
            DEFAULT_SYNC_BASE.to_string()
        } else {
            base.trim().trim_end_matches('/').to_string()
        };
        Some(SyncSession {
            base,
            token: token.to_string(),
            user_id: user_id.to_string(),
        })
    }
}

/// 会话只活在内存：token 是登录凭据，落盘就等于把账号交出去。
static SESSION: Mutex<Option<SyncSession>> = Mutex::new(None);

fn session_slot() -> std::sync::MutexGuard<'static, Option<SyncSession>> {
    SESSION
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn current_session() -> Option<SyncSession> {
    session_slot().clone()
}

fn set_session(session: Option<SyncSession>) -> bool {
    let active = session.is_some();
    *session_slot() = session;
    active
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SyncSummary {
    pub pushed: usize,
    pub pulled: usize,
    pub pending: i64,
    pub last_sync_at: i64,
}

// ---------------------------------------------------------------------------
// 本地读取：与原版同名同 SQL
// ---------------------------------------------------------------------------

struct LocalFavorite {
    track_uid: String,
    title: String,
    artist: String,
    album: String,
    duration_ms: i64,
    cover_url: String,
    added_at: i64,
    updated_at: i64,
    deleted_at: Option<i64>,
}

fn load_favorite(conn: &Connection, user: i64, row: i64) -> Option<LocalFavorite> {
    conn.query_row(
        "SELECT track_uid, title, artist, album, duration_ms, cover_url, added_at, updated_at, deleted_at
         FROM favorites WHERE id = ?1 AND user_id = ?2",
        params![row, user],
        |r| {
            Ok(LocalFavorite {
                track_uid: r.get(0)?,
                title: r.get(1)?,
                artist: r.get(2)?,
                album: r.get(3)?,
                duration_ms: r.get(4)?,
                cover_url: r.get(5)?,
                added_at: r.get(6)?,
                updated_at: r.get(7)?,
                deleted_at: r.get(8)?,
            })
        },
    )
    .ok()
}

struct LocalPlaylist {
    id: i64,
    name: String,
    note: String,
    cover_url: String,
    updated_at: i64,
    deleted_at: Option<i64>,
    remote_id: String,
}

fn load_playlist(conn: &Connection, user: i64, row: i64) -> Option<LocalPlaylist> {
    conn.query_row(
        "SELECT id, name, note, cover_url, updated_at, deleted_at, remote_id FROM playlists WHERE id = ?1 AND user_id = ?2",
        params![row, user],
        |r| {
            Ok(LocalPlaylist {
                id: r.get(0)?,
                name: r.get(1)?,
                note: r.get(2)?,
                cover_url: r.get(3)?,
                updated_at: r.get(4)?,
                deleted_at: r.get(5)?,
                remote_id: r.get(6)?,
            })
        },
    )
    .ok()
}

struct LocalTrack {
    position: i64,
    meta: Value,
    added_at: i64,
    updated_at: i64,
    deleted_at: Option<i64>,
}

/// 原版把这段查询内联在 `push_playlist_track` 里，抽出来只为能被请求体构造复用。
fn load_playlist_track(conn: &Connection, playlist_id: i64, track_uid: &str) -> Option<LocalTrack> {
    conn.query_row(
        "SELECT position, meta_json, added_at, updated_at, deleted_at FROM playlist_tracks WHERE playlist_id = ?1 AND track_uid = ?2",
        params![playlist_id, track_uid],
        |r| {
            let raw: String = r.get(1)?;
            Ok(LocalTrack {
                position: r.get(0)?,
                meta: serde_json::from_str(&raw).unwrap_or_else(|_| json!({})),
                added_at: r.get(2)?,
                updated_at: r.get(3)?,
                deleted_at: r.get(4)?,
            })
        },
    )
    .ok()
}

/// 原版回 `Result<(), String>`，这里回 `rusqlite::Result`：交给 [`Ctx::db`] 统一分类成
/// `db` 错误码，比在每一层手写 `map_err(|e| e.to_string())` 少一次丢失来源的机会。
fn set_playlist_remote_id(conn: &Connection, id: i64, remote_id: &str) -> rusqlite::Result<()> {
    conn.execute(
        "UPDATE playlists SET remote_id = ?2 WHERE id = ?1",
        params![id, remote_id],
    )?;
    Ok(())
}

fn playlist_remote_id(conn: &Connection, user: i64, row: i64) -> String {
    load_playlist(conn, user, row)
        .map(|playlist| playlist.remote_id)
        .unwrap_or_default()
}

fn pending_contains(conn: &Connection, user: i64, entity: &str, field: &str, wanted: &str) -> bool {
    let mut stmt = match conn.prepare(
        "SELECT payload FROM sync_outbox WHERE user_id = ?1 AND entity = ?2 AND sent_at IS NULL",
    ) {
        Ok(stmt) => stmt,
        Err(_) => return false,
    };
    let rows = match stmt.query_map(params![user, entity], |r| r.get::<_, String>(0)) {
        Ok(rows) => rows,
        Err(_) => return false,
    };
    for row in rows.flatten() {
        let payload: Value = serde_json::from_str(&row).unwrap_or(Value::Null);
        if payload.get(field).and_then(Value::as_str) == Some(wanted) {
            return true;
        }
    }
    false
}

// ---------------------------------------------------------------------------
// pull：把一条远端记录合并进本地
// ---------------------------------------------------------------------------

/// 应用一条远端收藏；返回是否产生了本地变化。
fn apply_remote_favorite(conn: &Connection, user: i64, item: &Value) -> bool {
    let track_uid = text(item.get("trackUid"));
    if track_uid.is_empty() || pending_contains(conn, user, "favorites", "trackUid", &track_uid) {
        return false;
    }
    let now = now_ms();
    if is_deleted(item) {
        let changed = conn
            .execute(
                "UPDATE favorites SET deleted_at = ?3, updated_at = ?3 WHERE user_id = ?1 AND track_uid = ?2 AND deleted_at IS NULL",
                params![user, track_uid, now],
            )
            .unwrap_or(0);
        return changed > 0;
    }
    let duration = item.get("durationMs").and_then(Value::as_i64).unwrap_or(0);
    let result = conn.execute(
        "INSERT INTO favorites (user_id, track_uid, title, artist, album, duration_ms, cover_url, added_at, updated_at, deleted_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8, NULL)
         ON CONFLICT (user_id, track_uid) DO UPDATE SET
           title = excluded.title, artist = excluded.artist, album = excluded.album,
           duration_ms = excluded.duration_ms, cover_url = excluded.cover_url,
           updated_at = excluded.updated_at, deleted_at = NULL",
        params![
            user,
            track_uid,
            text(item.get("title")),
            text(item.get("artist")),
            text(item.get("album")),
            duration,
            text(item.get("coverUrl")),
            now
        ],
    );
    result.is_ok()
}

fn apply_remote_playlist(conn: &Connection, user: i64, item: &Value) -> bool {
    let kind = text(item.get("kind"));
    if !kind.is_empty() && kind != "user" {
        return false;
    }
    let remote_id = text(item.get("id"));
    if remote_id.is_empty() {
        return false;
    }
    let name = text(item.get("name"));
    if name.is_empty() {
        return false;
    }
    let now = now_ms();
    let existing: Option<i64> = conn
        .query_row(
            "SELECT id FROM playlists WHERE user_id = ?1 AND remote_id = ?2",
            params![user, remote_id],
            |r| r.get(0),
        )
        .ok();
    if is_deleted(item) {
        let Some(id) = existing else { return false };
        let changed = conn
            .execute(
                "UPDATE playlists SET deleted_at = ?3, updated_at = ?3 WHERE id = ?1 AND user_id = ?2 AND deleted_at IS NULL",
                params![id, user, now],
            )
            .unwrap_or(0);
        return changed > 0;
    }
    if let Some(id) = existing {
        return conn
            .execute(
                "UPDATE playlists SET name = ?3, note = ?4, cover_url = ?5, updated_at = ?6, deleted_at = NULL WHERE id = ?1 AND user_id = ?2",
                params![id, user, name, text(item.get("note")), text(item.get("coverUrl")), now],
            )
            .is_ok();
    }
    // 之前没有 remote_id 的本地同名歌单接上远端身份，避免重复插入。
    let legacy: Option<i64> = conn
        .query_row(
            "SELECT id FROM playlists WHERE user_id = ?1 AND name = ?2 AND remote_id = '' AND deleted_at IS NULL",
            params![user, name],
            |r| r.get(0),
        )
        .ok();
    if let Some(id) = legacy {
        let _ = conn.execute(
            "UPDATE playlists SET remote_id = ?3, note = ?4, cover_url = ?5, updated_at = ?6, deleted_at = NULL WHERE id = ?1 AND user_id = ?2",
            params![id, user, remote_id, text(item.get("note")), text(item.get("coverUrl")), now],
        );
        return true;
    }
    conn.execute(
        "INSERT INTO playlists (user_id, name, note, cover_url, created_at, updated_at, deleted_at, remote_id)
         VALUES (?1, ?2, ?3, ?4, ?5, ?5, NULL, ?6)",
        params![
            user,
            name,
            text(item.get("note")),
            text(item.get("coverUrl")),
            now,
            remote_id
        ],
    )
    .is_ok()
}

fn apply_remote_playlist_track(conn: &Connection, user: i64, item: &Value) -> bool {
    let remote_playlist = text(item.get("playlist"));
    let track_uid = text(item.get("trackUid"));
    if remote_playlist.is_empty() || track_uid.is_empty() {
        return false;
    }
    let local_playlist: Option<i64> = conn
        .query_row(
            "SELECT id FROM playlists WHERE user_id = ?1 AND remote_id = ?2",
            params![user, remote_playlist],
            |r| r.get(0),
        )
        .ok();
    let Some(playlist_id) = local_playlist else {
        return false;
    };
    if pending_contains(conn, user, "playlist_tracks", "trackUid", &track_uid) {
        return false;
    }
    let now = now_ms();
    if is_deleted(item) {
        let changed = conn
            .execute(
                "UPDATE playlist_tracks SET deleted_at = ?3, updated_at = ?3 WHERE playlist_id = ?1 AND track_uid = ?2 AND deleted_at IS NULL",
                params![playlist_id, track_uid, now],
            )
            .unwrap_or(0);
        return changed > 0;
    }
    let position = item.get("position").and_then(Value::as_i64).unwrap_or(0);
    let meta = item.get("meta").cloned().unwrap_or_else(|| json!({}));
    let meta_json = serde_json::to_string(&meta).unwrap_or_else(|_| "{}".into());
    conn.execute(
        "INSERT INTO playlist_tracks (playlist_id, track_uid, position, meta_json, added_at, updated_at, deleted_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?5, NULL)
         ON CONFLICT (playlist_id, track_uid) DO UPDATE SET
           position = excluded.position, meta_json = excluded.meta_json,
           updated_at = excluded.updated_at, deleted_at = NULL",
        params![playlist_id, track_uid, position, meta_json, now],
    )
    .is_ok()
}

/// 应用一条远端歌词绑定；手动绑定不被另一台设备的自动命中覆盖。
fn apply_remote_lyric_pref(conn: &Connection, user: i64, item: &Value) -> bool {
    let track_uid = text(item.get("trackUid"));
    if track_uid.is_empty()
        || pending_contains(conn, user, "lyric_match_prefs", "trackUid", &track_uid)
    {
        return false;
    }
    let now = now_ms();
    if is_deleted(item) {
        let changed = conn
            .execute(
                "UPDATE lyric_match_prefs SET source_kind = '', binding_id = '', offset_ms = 0, is_manual = 0, updated_at = ?3
                 WHERE user_id = ?1 AND track_uid = ?2 AND binding_id != ''",
                params![user, track_uid, now],
            )
            .unwrap_or(0);
        return changed > 0;
    }
    let local = get_lyric_pref(conn, user, &track_uid).ok().flatten();
    let is_manual = item
        .get("isManual")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    if local.as_ref().is_some_and(|pref| pref.is_manual) && !is_manual {
        return false;
    }
    let offset = item
        .get("offsetMs")
        .and_then(Value::as_i64)
        .unwrap_or(0)
        .clamp(-600_000, 600_000);
    set_lyric_pref(
        conn,
        user,
        &track_uid,
        &text(item.get("sourceKind")),
        &text(item.get("bindingId")),
        offset,
        is_manual,
        now,
    )
    .is_ok()
}

fn load_cursor(conn: &Connection, user: i64, entity: &str) -> String {
    conn.query_row(
        "SELECT cursor FROM sync_state WHERE user_id = ?1 AND entity = ?2",
        params![user, entity],
        |r| r.get(0),
    )
    .unwrap_or_default()
}

fn save_cursor(conn: &Connection, user: i64, entity: &str, cursor: &str) -> rusqlite::Result<()> {
    conn.execute(
        "INSERT INTO sync_state (user_id, entity, cursor, last_sync_at) VALUES (?1, ?2, ?3, ?4)
         ON CONFLICT (user_id, entity) DO UPDATE SET cursor = excluded.cursor, last_sync_at = excluded.last_sync_at",
        params![user, entity, cursor, now_ms()],
    )?;
    Ok(())
}

/// 当前账号未同步条数与最近同步时间（不访问网络）。
pub fn local_status(conn: &Connection, user: i64) -> Result<(i64, i64), String> {
    let pending = db::pending_count(conn, user).map_err(|e| e.to_string())?;
    let last: i64 = conn
        .query_row(
            "SELECT COALESCE(MAX(last_sync_at), 0) FROM sync_state WHERE user_id = ?1",
            params![user],
            |r| r.get(0),
        )
        .unwrap_or(0);
    Ok((pending, last))
}

// ---------------------------------------------------------------------------
// 请求体构造（纯函数，可单测）
// ---------------------------------------------------------------------------

/// 收藏的 PocketBase 字段映射。`coverUrl` 空串就不发这个键——服务端的 url 校验会拒空串，
/// 而 PATCH 不带键等于保持原值，这正是想要的行为。
fn favorite_body(local: &LocalFavorite) -> Value {
    let mut body = json!({
        "trackUid": local.track_uid,
        "sourceKind": source_kind(&local.track_uid),
        "title": local.title,
        "artist": local.artist,
        "album": local.album,
        "durationMs": local.duration_ms.max(0),
        "originAdded": pb_date(local.added_at),
        "originUpdated": pb_date(local.updated_at),
        "deletedAt": local.deleted_at.map(pb_date).unwrap_or_default(),
    });
    if !local.cover_url.is_empty() {
        body["coverUrl"] = json!(local.cover_url);
    }
    body
}

fn playlist_body(local: &LocalPlaylist) -> Value {
    let mut body = json!({
        "name": local.name,
        "kind": "user",
        "note": local.note,
        "originUpdated": pb_date(local.updated_at),
        "deletedAt": local.deleted_at.map(pb_date).unwrap_or_default(),
    });
    if !local.cover_url.is_empty() {
        body["coverUrl"] = json!(local.cover_url);
    }
    body
}

fn playlist_track_body(remote_playlist: &str, track_uid: &str, local: &LocalTrack) -> Value {
    json!({
        "playlist": remote_playlist,
        "trackUid": track_uid,
        "sourceKind": source_kind(track_uid),
        "position": local.position,
        "meta": local.meta,
        "originAdded": pb_date(local.added_at),
        "originUpdated": pb_date(local.updated_at),
        "deletedAt": local.deleted_at.map(pb_date).unwrap_or_default(),
    })
}

/// 歌词绑定的请求体。`offsetMs` 夹到 ±10 分钟：偏移是给人调的，超出这个量级一定是脏数据，
/// 与其让服务端校验拒掉整条推送，不如夹住（原版同一条 `clamp`）。
fn lyric_pref_body(track_uid: &str, local: &db::LyricPref) -> Value {
    json!({
        "trackUid": track_uid,
        "sourceKind": local.source_kind,
        "bindingId": local.binding_id,
        "offsetMs": local.offset_ms.clamp(-600_000, 600_000),
        "isManual": local.is_manual,
        "originUpdated": pb_date(local.updated_at),
        "deletedAt": "",
    })
}

// ---------------------------------------------------------------------------
// 连接与传输抽象
// ---------------------------------------------------------------------------

/// 借一根连接跑一次短操作，用完立刻还。
///
/// 为什么不用 `&dyn`：`with` 要在闭包里返回任意类型，带泛型方法的 trait 不是对象安全的。
/// 两个实现——真跑的 [`GlobalLease`]，测试里的 `Borrowed`（直接给同一根内存连接）。
pub(crate) trait Lease {
    fn with<T>(&self, build: impl FnOnce(&Connection) -> T) -> Option<T>;
}

/// [`crate::db`] 的进程级全局连接。
pub(crate) struct GlobalLease;

impl Lease for GlobalLease {
    fn with<T>(&self, build: impl FnOnce(&Connection) -> T) -> Option<T> {
        db::with_conn(build)
    }
}

/// PocketBase 传输层。抽出来的唯一目的是让 push/pull 的状态机能离线测：
/// 真实现 [`HttpTransport`] 打网络，测试用假实现记录请求并回 canned JSON。
///
/// 刻意做成同步 trait：C ABI 本来就是同步的，异步只留在 [`HttpTransport`] 内部的
/// `block_on`（与 [`crate::api`]、[`crate::webdav`] 同一个 runtime）。
pub(crate) trait Transport {
    fn list(
        &self,
        session: &SyncSession,
        collection: &str,
        filter: &str,
        page: u32,
        per_page: u32,
    ) -> Result<Vec<Value>, String>;
    fn create(&self, session: &SyncSession, collection: &str, body: Value)
        -> Result<Value, String>;
    fn patch(
        &self,
        session: &SyncSession,
        collection: &str,
        id: &str,
        body: Value,
    ) -> Result<Value, String>;
}

/// 真传输：reqwest（rustls）+ 原始 token，复用 [`crate::api`] 的全局 client 与 runtime。
pub(crate) struct HttpTransport;

impl Transport for HttpTransport {
    fn list(
        &self,
        session: &SyncSession,
        collection: &str,
        filter: &str,
        page: u32,
        per_page: u32,
    ) -> Result<Vec<Value>, String> {
        let url = list_url(&session.base, collection, filter, page, per_page)?;
        let value = request(reqwest::Method::GET, url, &session.token, None)?;
        Ok(value
            .get("items")
            .and_then(Value::as_array)
            .cloned()
            .unwrap_or_default())
    }

    fn create(
        &self,
        session: &SyncSession,
        collection: &str,
        body: Value,
    ) -> Result<Value, String> {
        let url = collection_url(&session.base, collection, None)?;
        request(reqwest::Method::POST, url, &session.token, Some(body))
    }

    fn patch(
        &self,
        session: &SyncSession,
        collection: &str,
        id: &str,
        body: Value,
    ) -> Result<Value, String> {
        let url = collection_url(&session.base, collection, Some(id))?;
        request(reqwest::Method::PATCH, url, &session.token, Some(body))
    }
}

/// 一次 PocketBase 请求。错误话术与原版 `pb_request` 逐字一致：前端按"登录已失效"这句
/// 提示重新登录，改文案等于改行为。
///
/// 不设 `User-Agent`：原版 `http_client()` 是个裸 builder（没有任何默认头），
/// PocketBase 也不看 UA；这里跟着 [`crate::api`] 的 client 走，同样不带。
fn request(
    method: reqwest::Method,
    url: reqwest::Url,
    token: &str,
    body: Option<Value>,
) -> Result<Value, String> {
    // 与 api / webdav 同一个 runtime 与 client：15s 超时、rustls、无 cookie jar。
    let (Some(runtime), Some(client)) = (runtime(), client()) else {
        return Err("ZT 同步运行时不可用：tokio 或 http client 起不来".into());
    };
    runtime.block_on(async move { pb_request(client, method, url, token, body).await })
}

async fn pb_request(
    client: &reqwest::Client,
    method: reqwest::Method,
    url: reqwest::Url,
    token: &str,
    body: Option<Value>,
) -> Result<Value, String> {
    let mut request = client.request(method, url).header("Authorization", token);
    if let Some(body) = body {
        request = request.json(&body);
    }
    let response = request
        .send()
        .await
        .map_err(|e| format!("无法连接 ZT 同步服务：{e}"))?;
    let status = response.status();
    let text = response.text().await.unwrap_or_default();
    if status == reqwest::StatusCode::UNAUTHORIZED || status == reqwest::StatusCode::FORBIDDEN {
        return Err("ZT 账户登录已失效，请重新登录".into());
    }
    if !status.is_success() {
        return Err(format!(
            "ZT 同步请求失败（{}）：{}",
            status.as_u16(),
            text.chars().take(160).collect::<String>()
        ));
    }
    serde_json::from_str(&text).map_err(|e| format!("ZT 同步响应解析失败：{e}"))
}

// ---------------------------------------------------------------------------
// 一轮同步：push outbox → 按集合 pull
// ---------------------------------------------------------------------------

/// 一次同步的失败。`code` 是给 Dart 的稳定分支标识（与 [`crate::db::ffi`] 的口径一致），
/// `error` 是给人看的文本。分三类：`db_closed` / `db` 是本地库的问题，`remote` 是网络或
/// PocketBase 的问题（含登录失效），`no_session` 由 FFI 层在进同步之前给出。
#[derive(Debug)]
struct SyncError {
    code: &'static str,
    error: String,
}

impl SyncError {
    fn remote(message: impl Into<String>) -> Self {
        SyncError {
            code: "remote",
            error: message.into(),
        }
    }

    fn db(message: impl Into<String>) -> Self {
        SyncError {
            code: "db",
            error: message.into(),
        }
    }

    fn db_closed() -> Self {
        SyncError {
            code: "db_closed",
            error: DB_UNAVAILABLE.to_string(),
        }
    }
}

/// 一次同步的上下文。`user` 是本地 `local_users.id`（不是 PocketBase 的 record id），
/// `session.user_id` 才是远端归属人。
struct Ctx<L: Lease, T: Transport> {
    lease: L,
    pb: T,
    session: SyncSession,
    user: i64,
}

impl<L: Lease, T: Transport> Ctx<L, T> {
    /// 借连接跑一次会失败的库操作。连接不可用 → `db_closed`，SQLite 报错 → `db`。
    fn db<R>(
        &self,
        build: impl FnOnce(&Connection) -> rusqlite::Result<R>,
    ) -> Result<R, SyncError> {
        match self.lease.with(|conn| build(conn)) {
            None => Err(SyncError::db_closed()),
            Some(Err(error)) => Err(SyncError::db(error.to_string())),
            Some(Ok(value)) => Ok(value),
        }
    }

    /// 同上，但闭包不会失败（原版用 `.ok()` / `.unwrap_or(0)` 吞掉的那类查询）。
    fn db_value<R>(&self, build: impl FnOnce(&Connection) -> R) -> Result<R, SyncError> {
        self.lease.with(build).ok_or_else(SyncError::db_closed)
    }

    fn list(
        &self,
        collection: &str,
        filter: &str,
        page: u32,
        per_page: u32,
    ) -> Result<Vec<Value>, SyncError> {
        self.pb
            .list(&self.session, collection, filter, page, per_page)
            .map_err(SyncError::remote)
    }

    /// 新建一律补上归属人（PocketBase 的规则是 `user = @request.auth.id`，缺这个字段服务端会拒）。
    fn create(&self, collection: &str, body: Value) -> Result<Value, SyncError> {
        let mut body = body;
        with_user(&mut body, &self.session);
        self.pb
            .create(&self.session, collection, body)
            .map_err(SyncError::remote)
    }

    fn patch(&self, collection: &str, id: &str, body: Value) -> Result<Value, SyncError> {
        self.pb
            .patch(&self.session, collection, id, body)
            .map_err(SyncError::remote)
    }

    /// outbox 的一条 → 一次远端写入。未知 entity 是 no-op（与原版一致），
    /// 调用方照样把它标成已发送，免得一条脏数据把队列堵死。
    fn push_entry(&self, entry: &OutboxEntry) -> Result<(), SyncError> {
        match entry.entity.as_str() {
            "favorites" => self.push_favorite(entry.entity_id),
            "playlists" => self.push_playlist(entry.entity_id),
            "playlist_tracks" => self.push_playlist_track(&entry.payload),
            "lyric_match_prefs" => self.push_lyric_pref(&entry.payload, &entry.op),
            _ => Ok(()),
        }
    }

    fn push_favorite(&self, row_id: i64) -> Result<(), SyncError> {
        let Some(local) = self.db_value(|conn| load_favorite(conn, self.user, row_id))? else {
            return Ok(());
        };
        let filter = format!("(trackUid='{}')", pb_escape(&local.track_uid));
        let existing = self.list("favorites", &filter, 1, LOOKUP_PAGE_SIZE)?;
        let id = pick_remote_id(&existing);
        let deleted = local.deleted_at.is_some();
        let body = favorite_body(&local);
        if !id.is_empty() {
            self.patch("favorites", &id, body)?;
        } else if !deleted {
            self.create("favorites", body)?;
        }
        Ok(())
    }

    fn push_playlist(&self, row_id: i64) -> Result<(), SyncError> {
        let Some(local) = self.db_value(|conn| load_playlist(conn, self.user, row_id))? else {
            return Ok(());
        };
        let body = playlist_body(&local);
        let mut remote_id = local.remote_id.clone();
        if remote_id.is_empty() {
            let filter = format!("(name='{}' && kind='user')", pb_escape(&local.name));
            let existing = self.list("playlists", &filter, 1, LOOKUP_PAGE_SIZE)?;
            remote_id = pick_remote_id(&existing);
        }
        if !remote_id.is_empty() {
            self.patch("playlists", &remote_id, body)?;
            if local.remote_id != remote_id {
                self.db(|conn| set_playlist_remote_id(conn, local.id, &remote_id))?;
            }
        } else if local.deleted_at.is_none() {
            let created = self.create("playlists", body)?;
            let id = text(created.get("id"));
            if !id.is_empty() {
                self.db(|conn| set_playlist_remote_id(conn, local.id, &id))?;
            }
        }
        Ok(())
    }

    fn push_playlist_track(&self, payload: &str) -> Result<(), SyncError> {
        let parsed: Value = serde_json::from_str(payload).unwrap_or(Value::Null);
        let Some(playlist_id) = parsed.get("playlistId").and_then(Value::as_i64) else {
            return Ok(());
        };
        let track_uid = text(parsed.get("trackUid"));
        if track_uid.is_empty() {
            return Ok(());
        }
        let mut remote_playlist =
            self.db_value(|conn| playlist_remote_id(conn, self.user, playlist_id))?;
        if remote_playlist.is_empty() {
            // 曲目要挂在远端歌单下，所以先把歌单推上去（会回写 remote_id）。
            self.push_playlist(playlist_id)?;
            remote_playlist =
                self.db_value(|conn| playlist_remote_id(conn, self.user, playlist_id))?;
        }
        if remote_playlist.is_empty() {
            return Err(SyncError::remote("歌单尚未同步到远端"));
        }
        let Some(local) =
            self.db_value(|conn| load_playlist_track(conn, playlist_id, &track_uid))?
        else {
            return Ok(());
        };
        let filter = format!(
            "(playlist='{}' && trackUid='{}')",
            pb_escape(&remote_playlist),
            pb_escape(&track_uid)
        );
        let existing = self.list("playlist_tracks", &filter, 1, LOOKUP_PAGE_SIZE)?;
        let id = pick_remote_id(&existing);
        let deleted = local.deleted_at.is_some();
        let body = playlist_track_body(&remote_playlist, &track_uid, &local);
        if !id.is_empty() {
            self.patch("playlist_tracks", &id, body)?;
        } else if !deleted {
            self.create("playlist_tracks", body)?;
        }
        Ok(())
    }

    fn push_lyric_pref(&self, payload: &str, op: &str) -> Result<(), SyncError> {
        let parsed: Value = serde_json::from_str(payload).unwrap_or(Value::Null);
        let track_uid = text(parsed.get("trackUid"));
        if track_uid.is_empty() {
            return Ok(());
        }
        let filter = format!("(trackUid='{}')", pb_escape(&track_uid));
        let existing = self.list("lyric_match_prefs", &filter, 1, LOOKUP_PAGE_SIZE)?;
        let alive = existing.iter().find(|row| !is_deleted(row));
        let local = self.db(|conn| get_lyric_pref(conn, self.user, &track_uid))?;
        let local_active = local
            .as_ref()
            .is_some_and(|pref| !pref.binding_id.is_empty());
        if op == "delete" || !local_active {
            // 本地解绑或本来就没有绑定：远端留一条墓碑，另一台设备据此清掉自己的绑定。
            if let Some(row) = alive {
                let id = text(row.get("id"));
                if !id.is_empty() {
                    self.patch(
                        "lyric_match_prefs",
                        &id,
                        json!({ "deletedAt": pb_date(now_ms()) }),
                    )?;
                }
            }
            return Ok(());
        }
        let local = local.expect("local_active checked above");
        if let Some(row) = alive {
            let remote_manual = row
                .get("isManual")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            if remote_manual && !local.is_manual {
                // 手动绑定压过自动命中：不推送本地自动行，改为采纳远端。
                let offset = row
                    .get("offsetMs")
                    .and_then(Value::as_i64)
                    .unwrap_or(0)
                    .clamp(-600_000, 600_000);
                self.db(|conn| {
                    set_lyric_pref(
                        conn,
                        self.user,
                        &track_uid,
                        &text(row.get("sourceKind")),
                        &text(row.get("bindingId")),
                        offset,
                        true,
                        now_ms(),
                    )
                })?;
                return Ok(());
            }
        }
        let body = lyric_pref_body(&track_uid, &local);
        if let Some(row) = alive.or_else(|| existing.first()) {
            let id = text(row.get("id"));
            self.patch("lyric_match_prefs", &id, body)?;
        } else {
            self.create("lyric_match_prefs", body)?;
        }
        Ok(())
    }

    /// 按集合增量拉取，返回真正落到本地的条数。
    fn pull_collection(&self, entity: &str) -> Result<usize, SyncError> {
        let cursor = self.db_value(|conn| {
            let saved = load_cursor(conn, self.user, entity);
            if saved.is_empty() {
                EPOCH_CURSOR.to_string()
            } else {
                saved
            }
        })?;
        let mut latest = cursor.clone();
        let mut pulled = 0usize;
        let mut page = 1u32;
        loop {
            let filter = format!("(updated>'{}')", pb_escape(&cursor));
            let items = self.list(entity, &filter, page, PULL_PAGE_SIZE)?;
            let count = items.len();
            if count == 0 {
                break;
            }
            for item in &items {
                let updated = text(item.get("updated"));
                if !updated.is_empty() && updated.as_str() > latest.as_str() {
                    latest = updated;
                }
            }
            // 一页一次借连接：网络往返期间不占着全局锁。
            pulled += self.db_value(|conn| {
                items
                    .iter()
                    .filter(|item| match entity {
                        "favorites" => apply_remote_favorite(conn, self.user, item),
                        "playlists" => apply_remote_playlist(conn, self.user, item),
                        "playlist_tracks" => apply_remote_playlist_track(conn, self.user, item),
                        "lyric_match_prefs" => apply_remote_lyric_pref(conn, self.user, item),
                        _ => false,
                    })
                    .count()
            })?;
            if count < PULL_PAGE_SIZE as usize {
                break;
            }
            page += 1;
            if page > PULL_MAX_PAGES {
                break;
            }
        }
        if latest != cursor || cursor.is_empty() {
            self.db(|conn| save_cursor(conn, self.user, entity, &latest))?;
        }
        Ok(pulled)
    }
}

/// 推完 outbox 后按集合增量拉取。`stamp` 是写进 `sent_at` 与 `last_sync_at` 的时间戳，
/// `pull` 为 false 时只推不拉（Dart 侧可以拿它做"仅上传"）。
fn sync_all<L: Lease, T: Transport>(
    lease: L,
    pb: T,
    session: SyncSession,
    user: i64,
    limit: i64,
    stamp: i64,
    pull: bool,
) -> Result<SyncSummary, SyncError> {
    let ctx = Ctx {
        lease,
        pb,
        session,
        user,
    };
    let entries = ctx.db(|conn| db::peek_pending(conn, ctx.user, limit))?;
    let mut pushed = 0usize;
    for entry in &entries {
        ctx.push_entry(entry)?;
        ctx.db(|conn| db::mark_sent(conn, entry.id, stamp))?;
        pushed += 1;
    }
    let mut pulled = 0usize;
    if pull {
        for entity in SYNCED_ENTITIES {
            pulled += ctx.pull_collection(entity)?;
        }
    }
    let pending = ctx.db(|conn| db::pending_count(conn, ctx.user))?;
    Ok(SyncSummary {
        pushed,
        pulled,
        pending,
        last_sync_at: stamp,
    })
}

/// 走全局连接与真网络的一轮同步，给 FFI 用。
fn sync_now(user: i64, limit: i64, stamp: i64, pull: bool) -> Result<SyncSummary, SyncError> {
    let Some(session) = current_session() else {
        return Err(SyncError {
            code: "no_session",
            error: "ZT account session is not configured".to_string(),
        });
    };
    sync_all(
        GlobalLease,
        HttpTransport,
        session,
        user,
        limit,
        stamp,
        pull,
    )
}

// ---------------------------------------------------------------------------
// C ABI
// ---------------------------------------------------------------------------

const FALLBACK_JSON: &str =
    r#"{"ok":false,"result":null,"error":"zt_core internal error","code":"internal"}"#;

fn ok_reply(result: Value) -> String {
    json!({ "ok": true, "result": result }).to_string()
}

fn fail_reply(error: String, code: &str) -> String {
    json!({ "ok": false, "result": Value::Null, "error": error, "code": code }).to_string()
}

fn guarded_sync(build: impl FnOnce() -> String) -> *mut c_char {
    let text = match std::panic::catch_unwind(std::panic::AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => FALLBACK_JSON.to_string(),
    };
    crate::api::into_c_string(text)
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct SetSessionRequest {
    #[serde(default)]
    base: Option<String>,
    #[serde(default)]
    token: Option<String>,
    #[serde(default, alias = "user_id")]
    user_id: Option<String>,
}

/// 登录 ZT 账户后把会话交给 Rust 侧同步（仅内存保存，不落盘）。
///
/// token / userId 任一缺失或为空串就清空会话并回 `active:false`——退出登录走的也是这条路，
/// 不是错误。返回的 JSON 里不含 token。
#[no_mangle]
pub extern "C" fn zt_core_sync_set_session(request_json: *const c_char) -> *mut c_char {
    guarded_sync(|| {
        let raw = match db::c_text(request_json, "request_json") {
            Ok(raw) => raw,
            Err(error) => return fail_reply(error, "bad_request"),
        };
        let parsed: SetSessionRequest = match serde_json::from_str(raw) {
            Ok(parsed) => parsed,
            Err(error) => {
                return fail_reply(
                    format!("request_json is not valid JSON: {error}"),
                    "bad_request",
                )
            }
        };
        let session = SyncSession::new(
            parsed.base.as_deref().unwrap_or_default(),
            parsed.token.as_deref().unwrap_or_default(),
            parsed.user_id.as_deref().unwrap_or_default(),
        );
        let active = set_session(session);
        json!({ "ok": true, "active": active }).to_string()
    })
}

/// 清掉内存里的会话（退出登录）。幂等。
#[no_mangle]
pub extern "C" fn zt_core_sync_clear_session() -> *mut c_char {
    guarded_sync(|| {
        set_session(None);
        json!({ "ok": true }).to_string()
    })
}

/// 待同步条数与最近同步时间，不访问网络。`pending` 直接数 outbox（与 `outbox_pending_count`
/// 同一个口径），`active` 告诉 Dart 侧要不要显示"未登录 ZT 账户"。
#[no_mangle]
pub extern "C" fn zt_core_sync_status(user_id: i64) -> *mut c_char {
    guarded_sync(|| {
        let active = current_session().is_some();
        let status = db::with_conn(|conn| local_status(conn, user_id));
        match status {
            None => json!({
                "ok": false,
                "active": active,
                "pending": 0,
                "lastSyncAt": 0,
                "error": DB_UNAVAILABLE,
            })
            .to_string(),
            Some(Err(error)) => json!({
                "ok": false,
                "active": active,
                "pending": 0,
                "lastSyncAt": 0,
                "error": error,
            })
            .to_string(),
            Some(Ok((pending, last_sync_at))) => {
                json!({ "ok": true, "active": active, "pending": pending, "lastSyncAt": last_sync_at })
                    .to_string()
            }
        }
    })
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct FlushRequest {
    #[serde(alias = "user_id")]
    user_id: i64,
    #[serde(default)]
    limit: Option<i64>,
    #[serde(default)]
    pull: Option<bool>,
    #[serde(default, alias = "now_ms")]
    now_ms: Option<i64>,
}

/// 跑一轮同步：按 `peek_pending` 顺序推 outbox，再按集合增量拉取。
///
/// 与 [`crate::api::zt_core_api_request`] 一样会阻塞当前线程直到整轮结束（上限每个请求
/// 15s），Dart 侧务必放 worker isolate。任何一条推送失败都会中断本轮并把错误回给调用方，
/// 已成功的条目已经出队、失败的仍留在 outbox 里等下次重试（与原版一致）。
#[no_mangle]
pub extern "C" fn zt_core_sync_flush(request_json: *const c_char) -> *mut c_char {
    guarded_sync(|| {
        let raw = match db::c_text(request_json, "request_json") {
            Ok(raw) => raw,
            Err(error) => return fail_reply(error, "bad_request"),
        };
        let parsed: FlushRequest = match serde_json::from_str(raw) {
            Ok(parsed) => parsed,
            Err(error) => {
                return fail_reply(
                    format!("request_json is not valid JSON: {error}"),
                    "bad_request",
                )
            }
        };
        let limit = parsed
            .limit
            .unwrap_or(DEFAULT_PUSH_BATCH)
            .clamp(1, MAX_PUSH_BATCH);
        let stamp = parsed.now_ms.unwrap_or_else(now_ms);
        let pull = parsed.pull.unwrap_or(true);
        match sync_now(parsed.user_id, limit, stamp, pull) {
            Ok(summary) => match serde_json::to_value(&summary) {
                Ok(result) => ok_reply(result),
                Err(error) => fail_reply(error.to_string(), "internal"),
            },
            Err(failure) => fail_reply(failure.error, failure.code),
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::VecDeque;
    use std::ffi::{CStr, CString};
    use std::sync::Arc;

    // ---- 假传输：记下每一次请求 + 回 canned JSON，全程不碰网络 --------------

    struct ListReply {
        collection: String,
        page: u32,
        items: Vec<Value>,
    }

    #[derive(Default)]
    struct FakeInner {
        log: Mutex<Vec<String>>,
        lists: Mutex<Vec<ListReply>>,
        /// create / patch 的响应，按调用顺序弹出；耗尽时回 `{"id":"r<n>"}`。
        writes: Mutex<VecDeque<Value>>,
        /// 置位后所有请求都失败，用来验"失败不出队"。
        fail: Mutex<Option<String>>,
    }

    /// `Clone` + `Arc`：把假传输交给 `sync_all` 之后，用例还要读它记下的请求。
    #[derive(Clone, Default)]
    struct FakePb(Arc<FakeInner>);

    impl FakePb {
        fn on_list(&self, collection: &str, page: u32, items: Vec<Value>) -> Self {
            self.0.lists.lock().unwrap().push(ListReply {
                collection: collection.to_string(),
                page,
                items,
            });
            self.clone()
        }

        fn on_write(&self, value: Value) -> Self {
            self.0.writes.lock().unwrap().push_back(value);
            self.clone()
        }

        fn failing(message: &str) -> Self {
            let fake = FakePb::default();
            *fake.0.fail.lock().unwrap() = Some(message.to_string());
            fake
        }

        fn failed(&self) -> Option<String> {
            self.0.fail.lock().unwrap().clone()
        }

        /// 记一笔并回当前条数，给 `next_write` 当兜底 id 的序号。
        fn record(&self, line: String) -> usize {
            let mut log = self.0.log.lock().unwrap();
            log.push(line);
            log.len()
        }

        fn log(&self) -> Vec<String> {
            self.0.log.lock().unwrap().clone()
        }

        fn next_write(&self, index: usize) -> Value {
            self.0
                .writes
                .lock()
                .unwrap()
                .pop_front()
                .unwrap_or_else(|| json!({ "id": format!("r{index}") }))
        }
    }

    impl Transport for FakePb {
        fn list(
            &self,
            session: &SyncSession,
            collection: &str,
            filter: &str,
            page: u32,
            per_page: u32,
        ) -> Result<Vec<Value>, String> {
            if let Some(message) = self.failed() {
                return Err(message);
            }
            self.record(format!(
                "list {collection} base={} filter={filter} page={page} perPage={per_page}",
                session.base
            ));
            let items = self
                .0
                .lists
                .lock()
                .unwrap()
                .iter()
                .find(|reply| reply.collection == collection && reply.page == page)
                .map(|reply| reply.items.clone())
                .unwrap_or_default();
            Ok(items)
        }

        fn create(
            &self,
            session: &SyncSession,
            collection: &str,
            body: Value,
        ) -> Result<Value, String> {
            if let Some(message) = self.failed() {
                return Err(message);
            }
            let index = self.record(format!(
                "create {collection} base={} body={body}",
                session.base
            ));
            Ok(self.next_write(index))
        }

        fn patch(
            &self,
            session: &SyncSession,
            collection: &str,
            id: &str,
            body: Value,
        ) -> Result<Value, String> {
            if let Some(message) = self.failed() {
                return Err(message);
            }
            let index = self.record(format!(
                "patch {collection}/{id} base={} body={body}",
                session.base
            ));
            Ok(self.next_write(index))
        }
    }

    /// 测试用的连接出借：所有操作共用同一根内存库，`with` 永不失败。
    struct Borrowed<'a>(&'a Connection);

    impl Lease for Borrowed<'_> {
        fn with<T>(&self, build: impl FnOnce(&Connection) -> T) -> Option<T> {
            Some(build(self.0))
        }
    }

    fn session() -> SyncSession {
        SyncSession::new("https://sync.test", "tok", "pbuser").expect("valid session")
    }

    /// 走一遍真实的 `sync_all`：假传输 + 内存库 + 确定的时间戳。
    fn run(
        conn: &Connection,
        pb: FakePb,
        user: i64,
        limit: i64,
        stamp: i64,
        pull: bool,
    ) -> Result<SyncSummary, SyncError> {
        sync_all(Borrowed(conn), pb, session(), user, limit, stamp, pull)
    }

    fn seed_user(conn: &Connection) -> i64 {
        conn.execute(
            "INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES ('s@x.com','x',1,1)",
            [],
        )
        .unwrap();
        conn.last_insert_rowid()
    }

    fn favorite_row(conn: &Connection, user: i64, track_uid: &str, title: &str, now: i64) -> i64 {
        conn.execute(
            "INSERT INTO favorites (user_id, track_uid, title, artist, album, duration_ms, cover_url, added_at, updated_at)
             VALUES (?1, ?2, ?3, '艺人', '专辑', 1000, '', ?4, ?4)",
            params![user, track_uid, title, now],
        )
        .unwrap();
        conn.last_insert_rowid()
    }

    fn playlist_row(
        conn: &Connection,
        user: i64,
        name: &str,
        remote_id: &str,
        deleted_at: Option<i64>,
    ) -> i64 {
        conn.execute(
            "INSERT INTO playlists (user_id, name, note, cover_url, created_at, updated_at, deleted_at, remote_id)
             VALUES (?1, ?2, '', '', 1, 1, ?3, ?4)",
            params![user, name, deleted_at, remote_id],
        )
        .unwrap();
        conn.last_insert_rowid()
    }

    fn track_row(conn: &Connection, playlist: i64, track_uid: &str) {
        conn.execute(
            "INSERT INTO playlist_tracks (playlist_id, track_uid, position, meta_json, added_at, updated_at) VALUES (?1, ?2, 0, '{\"title\":\"晴天\"}', 1, 1)",
            params![playlist, track_uid],
        )
        .unwrap();
    }

    fn enqueue(
        conn: &Connection,
        user: i64,
        target: db::OutboxTarget,
        entity_id: i64,
        op: db::OutboxOp,
        payload: &str,
    ) {
        db::enqueue(conn, user, target, entity_id, op, payload, 10).unwrap();
    }

    fn pending(conn: &Connection, user: i64) -> i64 {
        db::pending_count(conn, user).unwrap()
    }

    // ---- 纯函数 -------------------------------------------------------------

    #[test]
    fn pb_date_matches_utc_format() {
        assert_eq!(pb_date(0), "");
        assert_eq!(pb_date(-1), "");
        assert_eq!(pb_date(1_700_000_000_000), "2023-11-14 22:13:20.000");
        assert_eq!(pb_date(1_700_000_123_456), "2023-11-14 22:15:23.456");
        assert_eq!(pb_escape("a'b\\c"), "a\\'b\\\\c");
        assert_eq!(source_kind("ncm:123"), "ncm");
        assert_eq!(source_kind("webdav:https://h/a.mp3"), "webdav");
        assert_eq!(source_kind(""), "");
    }

    #[test]
    fn urls_join_base_collection_and_record_id() {
        assert_eq!(
            collection_url("https://sync.test/", "favorites", None)
                .unwrap()
                .as_str(),
            "https://sync.test/api/collections/favorites/records"
        );
        assert_eq!(
            collection_url("https://sync.test", "favorites", Some("r1"))
                .unwrap()
                .as_str(),
            "https://sync.test/api/collections/favorites/records/r1"
        );
        // 相对地址必须报错，不能悄悄发出去
        assert!(collection_url("sync.test", "favorites", None).is_err());
    }

    /// filter 整段交给 query 编码：引号、空格、`&&`、中文都要被百分号编码，且
    /// `sort=updated` 与分页参数一定在——服务端靠 sort 保证游标推进的顺序稳定。
    #[test]
    fn list_url_lets_reqwest_encode_the_whole_filter() {
        let url = list_url(
            "https://sync.test",
            "playlists",
            "(name='通勤' && kind='user')",
            2,
            200,
        )
        .unwrap();
        assert_eq!(
            url.as_str(),
            "https://sync.test/api/collections/playlists/records?filter=%28name%3D%27%E9%80%9A%E5%8B%A4%27+%26%26+kind%3D%27user%27%29&sort=updated&page=2&perPage=200",
            "空格编码成 + 是 url crate 的 query 编码规则（form_urlencoded），原仓库用的也是同一条 API；\n             Go 侧 url.Query() 会把 + 解回空格，所以服务端看到的 filter 原样"
        );
        // 解码回来必须原样，不能被双重编码
        let pairs: Vec<(String, String)> = url
            .query_pairs()
            .map(|(key, value)| (key.into_owned(), value.into_owned()))
            .collect();
        assert_eq!(
            pairs,
            vec![
                (
                    "filter".to_string(),
                    "(name='通勤' && kind='user')".to_string()
                ),
                ("sort".to_string(), "updated".to_string()),
                ("page".to_string(), "2".to_string()),
                ("perPage".to_string(), "200".to_string()),
            ]
        );
    }

    #[test]
    fn pick_remote_id_prefers_the_alive_record() {
        assert_eq!(pick_remote_id(&[]), "");
        let tomb = json!({ "id": "t", "deletedAt": "2026-12-27 00:00:00.000" });
        let alive = json!({ "id": "a", "deletedAt": "" });
        assert_eq!(pick_remote_id(&[tomb.clone(), alive.clone()]), "a");
        assert_eq!(
            pick_remote_id(&[tomb.clone()]),
            "t",
            "全是墓碑时用第一条：复活走 PATCH，不能新插撞唯一键"
        );
        assert_eq!(pick_remote_id(&[json!({ "name": "x" })]), "");
    }

    #[test]
    fn bodies_map_local_rows_to_pocketbase_fields() {
        let favorite = LocalFavorite {
            track_uid: "ncm:1".into(),
            title: "晴天".into(),
            artist: "周杰伦".into(),
            album: "叶惠美".into(),
            duration_ms: -5,
            cover_url: String::new(),
            added_at: 1_700_000_000_000,
            updated_at: 1_700_000_123_456,
            deleted_at: None,
        };
        let body = favorite_body(&favorite);
        assert_eq!(
            body,
            json!({
                "trackUid": "ncm:1",
                "sourceKind": "ncm",
                "title": "晴天",
                "artist": "周杰伦",
                "album": "叶惠美",
                "durationMs": 0,
                "originAdded": "2023-11-14 22:13:20.000",
                "originUpdated": "2023-11-14 22:15:23.456",
                "deletedAt": ""
            }),
            "coverUrl 空串时不发这个键（PATCH 不带键等于保持原值），durationMs 负数夹到 0"
        );

        let deleted = LocalFavorite {
            cover_url: "https://c/1.jpg".into(),
            deleted_at: Some(1_700_000_000_000),
            ..favorite
        };
        let body = favorite_body(&deleted);
        assert_eq!(body["coverUrl"], json!("https://c/1.jpg"));
        assert_eq!(body["deletedAt"], json!("2023-11-14 22:13:20.000"));

        let playlist = LocalPlaylist {
            id: 3,
            name: "通勤".into(),
            note: "地铁".into(),
            cover_url: String::new(),
            updated_at: 1_700_000_000_000,
            deleted_at: None,
            remote_id: String::new(),
        };
        assert_eq!(
            playlist_body(&playlist),
            json!({
                "name": "通勤",
                "kind": "user",
                "note": "地铁",
                "originUpdated": "2023-11-14 22:13:20.000",
                "deletedAt": ""
            }),
            "kind 固定 user：源平台镜像歌单（mirror）不由这条路径推"
        );

        let track = LocalTrack {
            position: 2,
            meta: json!({ "title": "晴天" }),
            added_at: 1_700_000_000_000,
            updated_at: 1_700_000_000_000,
            deleted_at: Some(1_700_000_000_000),
        };
        assert_eq!(
            playlist_track_body("pl1", "qq:2", &track),
            json!({
                "playlist": "pl1",
                "trackUid": "qq:2",
                "sourceKind": "qq",
                "position": 2,
                "meta": { "title": "晴天" },
                "originAdded": "2023-11-14 22:13:20.000",
                "originUpdated": "2023-11-14 22:13:20.000",
                "deletedAt": "2023-11-14 22:13:20.000"
            })
        );

        let pref = db::LyricPref {
            source_kind: "kugou".into(),
            binding_id: "kg:1".into(),
            offset_ms: 9_000_000,
            is_manual: true,
            updated_at: 1_700_000_000_000,
        };
        let body = lyric_pref_body("ncm:1", &pref);
        assert_eq!(body["offsetMs"], json!(600_000), "偏移夹到 ±10 分钟");
        assert_eq!(body["isManual"], json!(true));
        assert_eq!(body["deletedAt"], json!(""), "推送活行时墓碑恒为空串");
    }

    #[test]
    fn session_requires_token_and_user_and_defaults_the_base() {
        assert_eq!(SyncSession::new("", "", ""), None);
        assert_eq!(SyncSession::new("https://x", "tok", ""), None);
        assert_eq!(SyncSession::new("https://x", "", "u"), None);
        assert_eq!(
            SyncSession::new("  ", "tok", "u"),
            Some(SyncSession {
                base: DEFAULT_SYNC_BASE.to_string(),
                token: "tok".to_string(),
                user_id: "u".to_string(),
            }),
            "base 空串/纯空白用默认地址"
        );
        assert_eq!(
            SyncSession::new(" https://sync.test/// ", "tok", "u")
                .unwrap()
                .base,
            "https://sync.test",
            "首尾空白与结尾斜杠都要清掉，URL 才不会拼出双斜杠"
        );
    }

    // ---- pull 的合并策略：原仓库 sync.rs 的四条用例照搬 ---------------------

    #[test]
    fn pull_favorite_upserts_then_respects_tombstone() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let item = json!({ "id": "f1", "trackUid": "ncm:1", "sourceKind": "ncm", "title": "晴天", "artist": "周杰伦", "durationMs": 1000 });
        assert!(apply_remote_favorite(&conn, user, &item));
        let (title, deleted): (String, Option<i64>) = conn
            .query_row(
                "SELECT title, deleted_at FROM favorites WHERE user_id=?1 AND track_uid='ncm:1'",
                params![user],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!((title.as_str(), deleted), ("晴天", None));

        let tomb =
            json!({ "id": "f1", "trackUid": "ncm:1", "deletedAt": "2026-12-27 00:00:00.000Z" });
        assert!(apply_remote_favorite(&conn, user, &tomb));
        let deleted: Option<i64> = conn
            .query_row(
                "SELECT deleted_at FROM favorites WHERE user_id=?1 AND track_uid='ncm:1'",
                params![user],
                |r| r.get(0),
            )
            .unwrap();
        assert!(deleted.is_some());
    }

    #[test]
    fn pull_skips_keys_with_pending_outbox() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        enqueue(
            &conn,
            user,
            db::OutboxTarget::Favorites,
            1,
            db::OutboxOp::Upsert,
            "{\"trackUid\":\"ncm:1\"}",
        );
        let item = json!({ "id": "f1", "trackUid": "ncm:1", "title": "远端旧值" });
        assert!(!apply_remote_favorite(&conn, user, &item));
        let count: i64 = conn
            .query_row("SELECT COUNT(*) FROM favorites", [], |r| r.get(0))
            .unwrap();
        assert_eq!(count, 0, "本地还没推出去改动时，远端不许覆盖这个键");
    }

    #[test]
    fn pull_lyric_pref_respects_manual_priority_and_tombstone() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let remote_auto = json!({ "id": "l1", "trackUid": "ncm:1", "sourceKind": "qq", "bindingId": "qq:9", "offsetMs": 0, "isManual": false });
        assert!(apply_remote_lyric_pref(&conn, user, &remote_auto));
        set_lyric_pref(&conn, user, "ncm:1", "kugou", "kg:1", 800, true, 10).unwrap();
        let remote_auto2 = json!({ "id": "l1", "trackUid": "ncm:1", "sourceKind": "qq", "bindingId": "qq:9", "offsetMs": 0, "isManual": false });
        assert!(
            !apply_remote_lyric_pref(&conn, user, &remote_auto2),
            "auto remote must not override local manual binding"
        );
        let pref = get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!(
            (pref.binding_id.as_str(), pref.offset_ms, pref.is_manual),
            ("kg:1", 800, true)
        );
        let remote_manual = json!({ "id": "l1", "trackUid": "ncm:1", "sourceKind": "ncm", "bindingId": "lr-1", "offsetMs": -1200, "isManual": true });
        assert!(apply_remote_lyric_pref(&conn, user, &remote_manual));
        let pref = get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!(
            (pref.binding_id.as_str(), pref.offset_ms, pref.is_manual),
            ("lr-1", -1200, true)
        );
        let tomb =
            json!({ "id": "l1", "trackUid": "ncm:1", "deletedAt": "2026-12-27 00:00:00.000Z" });
        assert!(apply_remote_lyric_pref(&conn, user, &tomb));
        let pref = get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.binding_id.as_str(), pref.is_manual), ("", false));
    }

    #[test]
    fn pull_lyric_pref_skips_pending_outbox() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        enqueue(
            &conn,
            user,
            db::OutboxTarget::LyricMatchPrefs,
            0,
            db::OutboxOp::Upsert,
            "{\"trackUid\":\"ncm:2\"}",
        );
        let remote = json!({ "id": "l2", "trackUid": "ncm:2", "sourceKind": "qq", "bindingId": "qq:7", "offsetMs": 50, "isManual": true });
        assert!(!apply_remote_lyric_pref(&conn, user, &remote));
        assert_eq!(get_lyric_pref(&conn, user, "ncm:2").unwrap(), None);
    }

    #[test]
    fn pull_playlist_and_tracks_map_remote_id() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let playlist = json!({ "id": "pl_remote", "kind": "user", "name": "通勤", "note": "n", "coverUrl": "https://c/1.jpg" });
        assert!(apply_remote_playlist(&conn, user, &playlist));
        let local_id: i64 = conn
            .query_row(
                "SELECT id FROM playlists WHERE remote_id = 'pl_remote'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        let track = json!({ "id": "t1", "playlist": "pl_remote", "trackUid": "ncm:1", "position": 0, "meta": { "title": "晴天", "artist": "周杰伦" } });
        assert!(apply_remote_playlist_track(&conn, user, &track));
        let (pos, meta): (i64, String) = conn
            .query_row(
                "SELECT position, meta_json FROM playlist_tracks WHERE playlist_id=?1",
                params![local_id],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(pos, 0);
        assert!(meta.contains("晴天"));
        let tomb = json!({ "id": "pl_remote", "kind": "user", "name": "通勤", "deletedAt": "2026-12-27 00:00:00.000Z" });
        assert!(apply_remote_playlist(&conn, user, &tomb));
    }

    /// 同名但还没有 remote_id 的本地歌单要被接上远端身份，而不是再插一条重复的。
    #[test]
    fn pull_adopts_a_local_playlist_that_lacks_a_remote_id() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let local = playlist_row(&conn, user, "通勤", "", None);
        let item = json!({ "id": "pl_remote", "kind": "user", "name": "通勤", "note": "备注", "coverUrl": "https://c/2.jpg" });
        assert!(apply_remote_playlist(&conn, user, &item));
        let count: i64 = conn
            .query_row("SELECT COUNT(*) FROM playlists", [], |r| r.get(0))
            .unwrap();
        assert_eq!(count, 1, "不能插出第二条同名歌单");
        let (id, remote_id): (i64, String) = conn
            .query_row(
                "SELECT id, remote_id FROM playlists WHERE user_id = ?1",
                params![user],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!((id, remote_id.as_str()), (local, "pl_remote"));
    }

    // ---- push / flush 的状态机（假传输） -----------------------------------

    #[test]
    fn flush_creates_missing_favorite_then_marks_it_sent() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let row = favorite_row(&conn, user, "ncm:1", "晴天", 1_700_000_000_000);
        enqueue(
            &conn,
            user,
            db::OutboxTarget::Favorites,
            row,
            db::OutboxOp::Upsert,
            "{\"trackUid\":\"ncm:1\"}",
        );
        assert_eq!(pending(&conn, user), 1);

        let pb = FakePb::default().on_write(json!({ "id": "created" }));
        let summary = run(&conn, pb.clone(), user, DEFAULT_PUSH_BATCH, 555, false).unwrap();

        let log = pb.log();
        assert_eq!(log.len(), 2, "先查活行再新建：{log:?}");
        assert!(
            log[0].starts_with(
                "list favorites base=https://sync.test filter=(trackUid='ncm:1') page=1 perPage=5"
            ),
            "{log:?}"
        );
        let created = &log[1];
        assert!(
            created.starts_with("create favorites base=https://sync.test body="),
            "{created}"
        );
        assert!(created.contains(r#""trackUid":"ncm:1""#), "{created}");
        assert!(
            created.contains(r#""user":"pbuser""#),
            "新建必须带归属人，否则服务端的 user = @request.auth.id 规则会拒：{created}"
        );
        assert!(
            created.contains(r#""originUpdated":"2023-11-14 22:13:20.000""#),
            "{created}"
        );

        assert_eq!(summary.pushed, 1);
        assert_eq!(summary.pulled, 0);
        assert_eq!(summary.pending, 0, "推送成功后才出队");
        assert_eq!(summary.last_sync_at, 555, "时间戳由调用方给");
        let sent_at: Option<i64> = conn
            .query_row("SELECT sent_at FROM sync_outbox LIMIT 1", [], |r| r.get(0))
            .unwrap();
        assert_eq!(sent_at, Some(555));
    }

    #[test]
    fn flush_patches_an_existing_record_instead_of_creating() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let row = favorite_row(&conn, user, "ncm:2", "夜曲", 1);
        enqueue(
            &conn,
            user,
            db::OutboxTarget::Favorites,
            row,
            db::OutboxOp::Upsert,
            "{}",
        );
        let pb = FakePb::default().on_list(
            "favorites",
            1,
            vec![json!({ "id": "far", "trackUid": "ncm:2", "deletedAt": "" })],
        );
        let summary = run(&conn, pb.clone(), user, 10, 20, false).unwrap();
        let log = pb.log();
        assert!(
            log[1].starts_with("patch favorites/far base=https://sync.test body="),
            "{log:?}"
        );
        assert!(
            !log.iter().any(|line| line.starts_with("create")),
            "查到活行就不能再新建：{log:?}"
        );
        assert!(
            !log[1].contains(r#""user":"#),
            "PATCH 不带 user 字段：{log:?}"
        );
        assert_eq!((summary.pushed, summary.pending), (1, 0));
    }

    /// 本地软删 + 远端只有墓碑：PATCH 那一行把墓碑写上去（复活路径），不新插。
    #[test]
    fn flush_writes_the_tombstone_onto_the_remote_record() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let row = favorite_row(&conn, user, "ncm:3", "删掉的", 1_700_000_000_000);
        conn.execute(
            "UPDATE favorites SET deleted_at = 1700000000000 WHERE id = ?1",
            params![row],
        )
        .unwrap();
        enqueue(
            &conn,
            user,
            db::OutboxTarget::Favorites,
            row,
            db::OutboxOp::Delete,
            "{}",
        );
        let pb = FakePb::default().on_list(
            "favorites",
            1,
            vec![json!({ "id": "tomb", "trackUid": "ncm:3", "deletedAt": "2023-11-14 22:13:20.000" })],
        );
        run(&conn, pb.clone(), user, 10, 20, false).unwrap();
        let log = pb.log();
        assert!(log[1].starts_with("patch favorites/tomb"), "{log:?}");
        assert!(
            log[1].contains(r#""deletedAt":"2023-11-14 22:13:20.000""#),
            "本地删除要落成远端墓碑文本：{log:?}"
        );

        // 本地已软删 + 远端什么都没有：一个请求都不发，但仍要出队（否则会永远重试）
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let row = favorite_row(&conn, user, "ncm:4", "gone", 1);
        conn.execute(
            "UPDATE favorites SET deleted_at = 1 WHERE id = ?1",
            params![row],
        )
        .unwrap();
        enqueue(
            &conn,
            user,
            db::OutboxTarget::Favorites,
            row,
            db::OutboxOp::Delete,
            "{}",
        );
        let pb = FakePb::default();
        let summary = run(&conn, pb.clone(), user, 10, 20, false).unwrap();
        assert_eq!(pb.log().len(), 1, "只查不发：{:?}", pb.log());
        assert_eq!((summary.pushed, summary.pending), (1, 0));
    }

    #[test]
    fn flush_keeps_the_entry_pending_when_the_remote_fails() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let row = favorite_row(&conn, user, "ncm:1", "晴天", 1);
        enqueue(
            &conn,
            user,
            db::OutboxTarget::Favorites,
            row,
            db::OutboxOp::Upsert,
            "{}",
        );
        let failure = run(
            &conn,
            FakePb::failing("无法连接 ZT 同步服务：boom"),
            user,
            10,
            20,
            false,
        )
        .unwrap_err();
        assert_eq!(failure.code, "remote");
        assert!(
            failure.error.contains("无法连接 ZT 同步服务"),
            "{}",
            failure.error
        );
        assert_eq!(
            pending(&conn, user),
            1,
            "推送失败必须留在 outbox 里等下次重试"
        );
        let sent_at: Option<i64> = conn
            .query_row("SELECT sent_at FROM sync_outbox LIMIT 1", [], |r| r.get(0))
            .unwrap();
        assert_eq!(sent_at, None);
    }

    /// 未知 entity 是 no-op，但照样出队——一条脏数据不该把整条队列堵死。
    #[test]
    fn flush_drains_unknown_entities_without_a_request() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        conn.execute(
            "INSERT INTO sync_outbox (user_id, entity, entity_id, op, payload, created_at) VALUES (?1, 'mystery', 1, 'upsert', '{}', 1)",
            params![user],
        )
        .unwrap();
        let pb = FakePb::default();
        let summary = run(&conn, pb.clone(), user, 10, 20, false).unwrap();
        assert_eq!((summary.pushed, summary.pending), (1, 0));
        assert!(pb.log().is_empty(), "{:?}", pb.log());
    }

    #[test]
    fn flush_honours_the_batch_limit() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        for index in 0..3 {
            let row = favorite_row(&conn, user, &format!("ncm:{index}"), "t", 1);
            enqueue(
                &conn,
                user,
                db::OutboxTarget::Favorites,
                row,
                db::OutboxOp::Upsert,
                "{}",
            );
        }
        let summary = run(&conn, FakePb::default(), user, 2, 20, false).unwrap();
        assert_eq!(summary.pushed, 2, "limit 生效");
        assert_eq!(summary.pending, 1, "剩下的留到下一轮");
    }

    /// outbox 里的 payload 不是 JSON / 缺键时是 no-op，不该把整轮同步搞崩。
    #[test]
    fn push_ignores_malformed_payloads() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        for payload in [
            "not json",
            "{}",
            "{\"trackUid\":\"\"}",
            "{\"playlistId\":999}",
        ] {
            enqueue(
                &conn,
                user,
                db::OutboxTarget::PlaylistTracks,
                0,
                db::OutboxOp::Upsert,
                payload,
            );
        }
        enqueue(
            &conn,
            user,
            db::OutboxTarget::LyricMatchPrefs,
            0,
            db::OutboxOp::Upsert,
            "{\"trackUid\":\"\"}",
        );
        let pb = FakePb::default();
        let summary = run(&conn, pb.clone(), user, 10, 20, false).unwrap();
        assert_eq!((summary.pushed, summary.pending), (5, 0));
        assert!(pb.log().is_empty(), "一条请求都不该发：{:?}", pb.log());
    }

    /// 歌单曲目推送前，本地歌单还没有远端身份时要先把歌单推上去并回写 remote_id。
    #[test]
    fn push_playlist_track_backfills_the_playlist_remote_id() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let playlist = playlist_row(&conn, user, "通勤", "", None);
        track_row(&conn, playlist, "ncm:1");
        enqueue(
            &conn,
            user,
            db::OutboxTarget::PlaylistTracks,
            0,
            db::OutboxOp::Upsert,
            &format!("{{\"playlistId\":{playlist},\"trackUid\":\"ncm:1\"}}"),
        );

        let pb = FakePb::default().on_list(
            "playlists",
            1,
            vec![json!({ "id": "pl_remote", "name": "通勤", "kind": "user" })],
        );
        let summary = run(&conn, pb.clone(), user, 10, 20, false).unwrap();
        let log = pb.log();
        assert!(
            log.iter().any(|line| line
                .starts_with("list playlists base=https://sync.test filter=(name='通勤' && kind='user') page=1 perPage=5")),
            "歌单按 (name, kind=user) 唯一键找远端身份：{log:?}"
        );
        assert!(
            log.iter()
                .any(|line| line.starts_with("patch playlists/pl_remote")),
            "查到远端同名歌单就 PATCH 并把 id 记回本地：{log:?}"
        );
        assert!(
            log.iter().any(|line| line
                .starts_with("create playlist_tracks base=https://sync.test body=")
                && line.contains(r#""playlist":"pl_remote""#)),
            "曲目要挂在远端歌单 id 下：{log:?}"
        );
        let remote_id: String = conn
            .query_row(
                "SELECT remote_id FROM playlists WHERE id = ?1",
                params![playlist],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(remote_id, "pl_remote", "远端身份要回写本地");
        assert_eq!((summary.pushed, summary.pending), (1, 0));
    }

    /// 歌单推不上去（远端查不到、本地又是软删状态）时曲目必须报错而不是静默成功。
    #[test]
    fn push_playlist_track_fails_when_the_playlist_never_reaches_the_remote() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let playlist = playlist_row(&conn, user, "删了", "", Some(1));
        track_row(&conn, playlist, "ncm:1");
        enqueue(
            &conn,
            user,
            db::OutboxTarget::PlaylistTracks,
            0,
            db::OutboxOp::Upsert,
            &format!("{{\"playlistId\":{playlist},\"trackUid\":\"ncm:1\"}}"),
        );
        let failure = run(&conn, FakePb::default(), user, 10, 20, false).unwrap_err();
        assert_eq!(failure.error, "歌单尚未同步到远端");
        assert_eq!(failure.code, "remote");
        assert_eq!(pending(&conn, user), 1, "留在队列里重试");
    }

    #[test]
    fn push_lyric_pref_adopts_a_remote_manual_binding() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        set_lyric_pref(&conn, user, "ncm:1", "qq", "qq:9", 0, false, 5).unwrap();
        enqueue(
            &conn,
            user,
            db::OutboxTarget::LyricMatchPrefs,
            0,
            db::OutboxOp::Upsert,
            "{\"trackUid\":\"ncm:1\"}",
        );
        let pb = FakePb::default().on_list(
            "lyric_match_prefs",
            1,
            vec![json!({
                "id": "lr1", "trackUid": "ncm:1", "sourceKind": "ncm",
                "bindingId": "lr-manual", "offsetMs": -1200, "isManual": true
            })],
        );
        run(&conn, pb.clone(), user, 10, 20, false).unwrap();
        let log = pb.log();
        assert_eq!(log.len(), 1, "只查不推：{log:?}");
        let pref = get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!(
            (pref.binding_id.as_str(), pref.offset_ms, pref.is_manual),
            ("lr-manual", -1200, true),
            "远端手动绑定压过本地自动命中，本地改为采纳远端"
        );
        assert_eq!(pending(&conn, user), 0, "采纳也算处理完");
    }

    #[test]
    fn push_lyric_pref_writes_a_tombstone_when_the_local_binding_is_gone() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        set_lyric_pref(&conn, user, "ncm:1", "", "", 0, false, 5).unwrap();
        enqueue(
            &conn,
            user,
            db::OutboxTarget::LyricMatchPrefs,
            0,
            db::OutboxOp::Delete,
            "{\"trackUid\":\"ncm:1\"}",
        );
        let pb = FakePb::default().on_list(
            "lyric_match_prefs",
            1,
            vec![json!({ "id": "lr1", "trackUid": "ncm:1", "bindingId": "x" })],
        );
        run(&conn, pb.clone(), user, 10, 20, false).unwrap();
        let log = pb.log();
        assert!(log[1].starts_with("patch lyric_match_prefs/lr1"), "{log:?}");
        assert!(
            log[1].contains(r#""deletedAt":"#),
            "解绑要写成墓碑，另一台设备据此清掉绑定：{log:?}"
        );
        assert!(!log[1].contains("bindingId"), "墓碑只改 deletedAt：{log:?}");
    }

    #[test]
    fn push_lyric_pref_creates_when_the_remote_has_nothing() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        set_lyric_pref(
            &conn,
            user,
            "ncm:1",
            "kugou",
            "kg:1",
            800,
            true,
            1_700_000_000_000,
        )
        .unwrap();
        enqueue(
            &conn,
            user,
            db::OutboxTarget::LyricMatchPrefs,
            0,
            db::OutboxOp::Upsert,
            "{\"trackUid\":\"ncm:1\"}",
        );
        let pb = FakePb::default();
        run(&conn, pb.clone(), user, 10, 20, false).unwrap();
        let log = pb.log();
        assert!(
            log[1].starts_with("create lyric_match_prefs base=https://sync.test body="),
            "{log:?}"
        );
        assert!(log[1].contains(r#""isManual":true"#), "{log:?}");
        assert!(log[1].contains(r#""bindingId":"kg:1""#), "{log:?}");
        assert!(log[1].contains(r#""user":"pbuser""#), "{log:?}");
        assert!(
            log[1].contains(r#""originUpdated":"2023-11-14 22:13:20.000""#),
            "{log:?}"
        );
    }

    // ---- pull 的游标与分页 --------------------------------------------------

    #[test]
    fn pull_starts_from_the_epoch_cursor_and_advances_it() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let pb = FakePb::default().on_list(
            "favorites",
            1,
            vec![
                json!({ "id": "f1", "trackUid": "ncm:1", "title": "早", "updated": "2026-01-01 00:00:00.000Z" }),
                json!({ "id": "f2", "trackUid": "ncm:2", "title": "晚", "updated": "2026-01-02 00:00:00.000Z" }),
            ],
        );
        let summary = run(&conn, pb.clone(), user, 10, 20, true).unwrap();
        let log = pb.log();
        assert_eq!(
            log.iter().filter(|line| line.starts_with("list ")).count(),
            4,
            "四个集合各拉一次，空页即停：{log:?}"
        );
        assert!(
            log[0].contains(&format!(
                "filter=(updated>'{EPOCH_CURSOR}') page=1 perPage=200"
            )),
            "首次同步从 epoch 游标起：{log:?}"
        );
        assert_eq!(summary.pulled, 2);
        assert_eq!(
            load_cursor(&conn, user, "favorites"),
            "2026-01-02 00:00:00.000Z",
            "游标推进到这一页最大的 updated"
        );
        assert_eq!(
            load_cursor(&conn, user, "playlists"),
            "",
            "空页不写游标（原版条件 `latest != cursor || cursor.is_empty()` 不成立）。\n             下次仍会从 epoch 起，语义等价——这里守住\"没变化就别写库\""
        );
        assert_eq!(pending(&conn, user), 0);
    }

    #[test]
    fn pull_uses_the_saved_cursor_and_pages_until_a_short_page() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        save_cursor(&conn, user, "favorites", "2026-01-02 00:00:00.000Z").unwrap();
        let full_page: Vec<Value> = (0..PULL_PAGE_SIZE)
            .map(|index| {
                json!({
                    "id": format!("f{index}"),
                    "trackUid": format!("ncm:{index}"),
                    "title": "t",
                    "updated": format!("2026-02-01 00:00:{:02}.000Z", index % 60)
                })
            })
            .collect();
        let pb = FakePb::default()
            .on_list("favorites", 1, full_page)
            .on_list(
                "favorites",
                2,
                vec![json!({ "id": "last", "trackUid": "ncm:last", "title": "t", "updated": "2026-02-02 00:00:00.000Z" })],
            );
        let summary = run(&conn, pb.clone(), user, 10, 20, true).unwrap();
        let log = pb.log();
        assert!(
            log[0].contains("filter=(updated>'2026-01-02 00:00:00.000Z') page=1"),
            "已存游标要透传：{log:?}"
        );
        assert!(
            log.iter().any(|line| line.contains("page=2 perPage=200")),
            "满页要继续翻：{log:?}"
        );
        assert!(
            !log.iter().any(|line| line.contains("page=3")),
            "短页（1 < 200）就停：{log:?}"
        );
        assert_eq!(summary.pulled, PULL_PAGE_SIZE as usize + 1);
        assert_eq!(
            load_cursor(&conn, user, "favorites"),
            "2026-02-02 00:00:00.000Z"
        );
    }

    /// 同一批记录再拉一次不该多出第二行，也不该把游标推回去。
    #[test]
    fn pulling_the_same_records_twice_changes_nothing_visible() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let item = json!({
            "id": "f1", "trackUid": "ncm:1", "title": "晴天",
            "updated": "2026-01-01 00:00:00.000Z"
        });
        let pb = FakePb::default().on_list("favorites", 1, vec![item]);
        let first = run(&conn, pb.clone(), user, 10, 20, true).unwrap();
        assert_eq!(first.pulled, 1);
        let second = run(&conn, pb.clone(), user, 10, 21, true).unwrap();
        assert_eq!(
            second.pulled, 1,
            "假传输不看 filter，同一条记录会被再 upsert 一次"
        );
        assert_eq!(
            load_cursor(&conn, user, "favorites"),
            "2026-01-01 00:00:00.000Z",
            "游标不会因为重复拉取而回退"
        );
        let rows: i64 = conn
            .query_row("SELECT COUNT(*) FROM favorites", [], |r| r.get(0))
            .unwrap();
        assert_eq!(rows, 1, "幂等：不产生第二行");
    }

    #[test]
    fn pull_skips_mirror_playlists_and_malformed_records() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let pb = FakePb::default().on_list(
            "playlists",
            1,
            vec![
                json!({ "id": "m1", "kind": "mirror", "name": "源平台镜像", "updated": "2026-01-01 00:00:00.000Z" }),
                json!({ "id": "", "kind": "user", "name": "没有 id" }),
                json!({ "id": "u1", "kind": "user", "name": "" }),
                json!({ "id": "u2", "kind": "user", "name": "正常", "updated": "2026-01-01 00:00:00.000Z" }),
            ],
        );
        let summary = run(&conn, pb.clone(), user, 10, 20, true).unwrap();
        assert_eq!(summary.pulled, 1, "只落地那一条合法的用户歌单");
        let names: Vec<String> = {
            let mut stmt = conn
                .prepare("SELECT name FROM playlists ORDER BY id")
                .unwrap();
            let rows = stmt.query_map([], |r| r.get::<_, String>(0)).unwrap();
            rows.collect::<Result<_, _>>().unwrap()
        };
        assert_eq!(names, vec!["正常".to_string()]);
    }

    /// 未发送 outbox 的键在 pull 里也要让位——这条走完整链路，不只测 `apply_remote_*`。
    #[test]
    fn pull_does_not_touch_keys_that_are_still_waiting_to_be_pushed() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let row = favorite_row(&conn, user, "ncm:1", "本地改过", 5);
        enqueue(
            &conn,
            user,
            db::OutboxTarget::Favorites,
            row,
            db::OutboxOp::Upsert,
            "{\"trackUid\":\"ncm:1\"}",
        );
        let pb = FakePb::default().on_list(
            "favorites",
            1,
            vec![json!({ "id": "f1", "trackUid": "ncm:1", "title": "远端旧值", "updated": "2026-01-01 00:00:00.000Z" })],
        );
        // limit 0：push 阶段一条都不处理，outbox 保持"待发送"，才能验 pull 的让位规则。
        // （limit 1 的话这条会先被推上去并出队，之后远端覆盖本地就是正确行为，见
        // `flush_creates_missing_favorite_then_marks_it_sent`。）
        let summary = run(&conn, pb, user, 0, 20, true).unwrap();
        assert_eq!((summary.pushed, summary.pulled), (0, 0));
        let title: String = conn
            .query_row(
                "SELECT title FROM favorites WHERE track_uid = 'ncm:1'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(title, "本地改过", "本地还没推出去的改动优先于远端");
    }

    #[test]
    fn local_status_reports_pending_and_last_sync_without_network() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        assert_eq!(local_status(&conn, user).unwrap(), (0, 0));
        enqueue(
            &conn,
            user,
            db::OutboxTarget::Favorites,
            1,
            db::OutboxOp::Upsert,
            "{}",
        );
        save_cursor(&conn, user, "favorites", "2026-01-01 00:00:00.000Z").unwrap();
        let (pending, last) = local_status(&conn, user).unwrap();
        assert_eq!(pending, 1);
        assert!(last > 0, "save_cursor 顺手写了 last_sync_at");
    }

    // ---- C ABI -------------------------------------------------------------

    fn c(text: &str) -> CString {
        CString::new(text).unwrap()
    }

    fn reply(ptr: *mut c_char) -> Value {
        assert!(!ptr.is_null(), "导出函数永远要回一个可解析的 JSON 串");
        // SAFETY: 指针刚由本库返回，只读这一次并立刻释放。
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        serde_json::from_str(&text)
            .unwrap_or_else(|error| panic!("ffi reply is not json ({error}): {text}"))
    }

    fn flush(raw: &str) -> Value {
        reply(zt_core_sync_flush(c(raw).as_ptr()))
    }

    fn set_session(raw: &str) -> Value {
        reply(zt_core_sync_set_session(c(raw).as_ptr()))
    }

    /// 会话与全局连接都是进程级状态，这条用例必须与 `db.rs` / `db::ffi` 里走 ABI 的用例
    /// 串行跑（cargo 的测试线程是并行的），所以持 `crate::db::ffi_test_guard`。
    /// 全程只用坏 base / pull:false，一个字节都不会发出去。
    #[test]
    fn abi_covers_session_status_and_flush() {
        let _serial = crate::db::ffi_test_guard();
        zt_core_sync_clear_session();
        assert_eq!(
            reply(db::zt_core_db_close())["ok"],
            json!(true),
            "从干净状态开始"
        );

        // 1) 退化入参：不碰库也不碰网络
        assert_eq!(
            reply(zt_core_sync_flush(std::ptr::null()))["code"],
            json!("bad_request")
        );
        let bad_utf8 = CString::new(b"{\"userId\":1}\xff".to_vec()).unwrap();
        assert_eq!(
            reply(zt_core_sync_flush(bad_utf8.as_ptr()))["code"],
            json!("bad_request")
        );
        assert_eq!(flush("not json")["code"], json!("bad_request"));
        assert_eq!(flush("{}")["code"], json!("bad_request"), "userId 必填");
        assert_eq!(
            flush(r#"{"userId":"1"}"#)["code"],
            json!("bad_request"),
            "userId 传字符串不当作数字宽容处理"
        );
        assert_eq!(
            reply(zt_core_sync_set_session(std::ptr::null()))["code"],
            json!("bad_request")
        );
        assert_eq!(
            reply(zt_core_sync_set_session(c("not json").as_ptr()))["code"],
            json!("bad_request")
        );

        // 2) 没会话 → no_session（与原版 "ZT account session is not configured" 同话术）
        assert_eq!(
            flush(r#"{"userId":1}"#),
            json!({
                "ok": false,
                "result": null,
                "error": "ZT account session is not configured",
                "code": "no_session"
            })
        );
        assert_eq!(
            reply(zt_core_sync_status(1)),
            json!({ "ok": false, "active": false, "pending": 0, "lastSyncAt": 0,
                    "error": "database is not open, call zt_core_db_open first" })
        );

        // 3) 会话开关：token / userId 任一为空就是清空，不算错误
        assert_eq!(
            set_session(r#"{"token":"t"}"#),
            json!({ "ok": true, "active": false }),
            "缺 userId 视为退出登录"
        );
        assert_eq!(set_session(r#"{"userId":"u"}"#)["active"], json!(false));
        assert_eq!(
            set_session(r#"{"base":"https://sync.test/","token":"t","userId":"u"}"#),
            json!({ "ok": true, "active": true })
        );
        assert_eq!(
            set_session(r#"{"token":"t","user_id":"u"}"#)["active"],
            json!(true),
            "蛇形别名同样接受，base 缺省走 DEFAULT_SYNC_BASE"
        );
        assert_eq!(reply(zt_core_sync_status(1))["active"], json!(true));

        // 4) 会话有了但库没开：status 说清楚，flush 归到 db_closed
        let closed = flush(r#"{"userId":1,"pull":false}"#);
        assert_eq!(closed["code"], json!("db_closed"), "{closed}");

        // 5) 开内存库：status 给真数字
        let memory = c(":memory:");
        assert_eq!(
            reply(db::zt_core_db_open(memory.as_ptr()))["ok"],
            json!(true)
        );
        assert_eq!(
            reply(zt_core_sync_status(7)),
            json!({ "ok": true, "active": true, "pending": 0, "lastSyncAt": 0 })
        );

        // 6) base 不是合法 URL → 报错而不是发请求（离线可验"会话里的 base 真的被用上"）
        assert_eq!(
            set_session(r#"{"base":"not a url","token":"t","userId":"u"}"#)["active"],
            json!(true)
        );
        let broken = flush(r#"{"userId":1,"nowMs":42}"#);
        assert_eq!(broken["ok"], json!(false), "{broken}");
        assert_eq!(broken["code"], json!("remote"), "{broken}");
        assert!(
            broken["error"].as_str().unwrap().contains("relative URL"),
            "{broken}"
        );

        // 7) pull:false 且队列为空：零请求直接回 summary；limit 越界被夹住
        assert_eq!(
            flush(r#"{"userId":1,"pull":false,"nowMs":42}"#),
            json!({ "ok": true,
                    "result": { "pushed": 0, "pulled": 0, "pending": 0, "lastSyncAt": 42 } })
        );
        assert_eq!(
            flush(r#"{"userId":1,"pull":false,"limit":0,"nowMs":43}"#)["result"]["lastSyncAt"],
            json!(43),
            "limit 0 夹到 1，不该报错"
        );
        assert!(
            flush(r#"{"userId":1,"pull":false}"#)["result"]["lastSyncAt"]
                .as_i64()
                .unwrap()
                > 1_600_000_000_000,
            "缺省 nowMs 取系统时钟"
        );

        // 8) 清会话 + 关库，把进程级状态交还给其他用例
        assert_eq!(reply(zt_core_sync_clear_session()), json!({ "ok": true }));
        assert_eq!(reply(zt_core_sync_status(1))["active"], json!(false));
        assert_eq!(reply(db::zt_core_db_close())["ok"], json!(true));
        assert_eq!(
            flush(r#"{"userId":1,"pull":false}"#)["code"],
            json!("no_session")
        );
    }
}
