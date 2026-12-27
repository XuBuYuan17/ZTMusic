//! 阶段 2：把本地 SQLite 的收藏、歌单、歌单曲目同步到 ZT PocketBase。
//!
//! 协议不变式见 `infra/hk-pocketbase/README.md` 与 `tests/dual-device.mjs`：
//! - 增量游标用服务端 `updated`，游标存本机 `sync_state`
//! - 删除只写墓碑（`deletedAt`），远端只有墓碑时复活那一行而不是新插
//! - 未发送 outbox 的键优先于远端，pull 不覆盖它们
//! - filter 一律整段交给 reqwest query 编码

use std::time::{Duration, SystemTime, UNIX_EPOCH};

use rusqlite::{params, Connection};
use serde::Serialize;
use serde_json::{json, Value};

use crate::db::{self, Db};

pub const DEFAULT_SYNC_BASE: &str = "https://sync.xubuyuan.top";

#[derive(Clone, Debug)]
pub struct SyncSession {
    pub base: String,
    pub token: String,
    pub user_id: String,
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SyncSummary {
    pub pushed: usize,
    pub pulled: usize,
    pub pending: i64,
    pub last_sync_at: i64,
}

fn now_ms() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as i64).unwrap_or(0)
}

/// 毫秒时间戳 → PocketBase date 文本（UTC，无时区后缀）。
pub fn pb_date(ms: i64) -> String {
    if ms <= 0 {
        return String::new();
    }
    let secs = ms / 1000;
    let days = secs / 86_400;
    let rem = secs % 86_400;
    let (h, m, s) = (rem / 3600, (rem % 3600) / 60, rem % 60);
    let (y, mo, d) = civil_from_days(days);
    format!("{y:04}-{mo:02}-{d:02} {h:02}:{m:02}:{s:02}.{:03}", ms % 1000)
}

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

pub fn pb_escape(value: &str) -> String {
    value.replace('\\', "\\\\").replace('\'', "\\'")
}

fn text(value: Option<&Value>) -> String {
    value.and_then(Value::as_str).unwrap_or_default().to_string()
}

fn source_kind(track_uid: &str) -> String {
    track_uid.split(':').next().unwrap_or_default().to_string()
}

fn is_deleted(item: &Value) -> bool {
    !text(item.get("deletedAt")).is_empty()
}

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
        |r| Ok(LocalFavorite {
            track_uid: r.get(0)?, title: r.get(1)?, artist: r.get(2)?, album: r.get(3)?,
            duration_ms: r.get(4)?, cover_url: r.get(5)?, added_at: r.get(6)?, updated_at: r.get(7)?, deleted_at: r.get(8)?,
        }),
    ).ok()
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
        |r| Ok(LocalPlaylist {
            id: r.get(0)?, name: r.get(1)?, note: r.get(2)?, cover_url: r.get(3)?,
            updated_at: r.get(4)?, deleted_at: r.get(5)?, remote_id: r.get(6)?,
        }),
    ).ok()
}

fn set_playlist_remote_id(conn: &Connection, id: i64, remote_id: &str) -> Result<(), String> {
    conn.execute("UPDATE playlists SET remote_id = ?2 WHERE id = ?1", params![id, remote_id])
        .map_err(|e| e.to_string())?;
    Ok(())
}

fn pending_contains(conn: &Connection, user: i64, entity: &str, field: &str, wanted: &str) -> bool {
    let mut stmt = match conn.prepare("SELECT payload FROM sync_outbox WHERE user_id = ?1 AND entity = ?2 AND sent_at IS NULL") {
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

/// 应用一条远端收藏；返回是否产生了本地变化。
fn apply_remote_favorite(conn: &Connection, user: i64, item: &Value) -> bool {
    let track_uid = text(item.get("trackUid"));
    if track_uid.is_empty() || pending_contains(conn, user, "favorites", "trackUid", &track_uid) {
        return false;
    }
    let now = now_ms();
    if is_deleted(item) {
        let changed = conn.execute(
            "UPDATE favorites SET deleted_at = ?3, updated_at = ?3 WHERE user_id = ?1 AND track_uid = ?2 AND deleted_at IS NULL",
            params![user, track_uid, now],
        ).unwrap_or(0);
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
        params![user, track_uid, text(item.get("title")), text(item.get("artist")), text(item.get("album")), duration, text(item.get("coverUrl")), now],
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
    let existing: Option<i64> = conn.query_row(
        "SELECT id FROM playlists WHERE user_id = ?1 AND remote_id = ?2",
        params![user, remote_id],
        |r| r.get(0),
    ).ok();
    if is_deleted(item) {
        let Some(id) = existing else { return false };
        let changed = conn.execute(
            "UPDATE playlists SET deleted_at = ?3, updated_at = ?3 WHERE id = ?1 AND user_id = ?2 AND deleted_at IS NULL",
            params![id, user, now],
        ).unwrap_or(0);
        return changed > 0;
    }
    if let Some(id) = existing {
        return conn.execute(
            "UPDATE playlists SET name = ?3, note = ?4, cover_url = ?5, updated_at = ?6, deleted_at = NULL WHERE id = ?1 AND user_id = ?2",
            params![id, user, name, text(item.get("note")), text(item.get("coverUrl")), now],
        ).is_ok();
    }
    // 之前没有 remote_id 的本地同名歌单接上远端身份，避免重复插入。
    let legacy: Option<i64> = conn.query_row(
        "SELECT id FROM playlists WHERE user_id = ?1 AND name = ?2 AND remote_id = '' AND deleted_at IS NULL",
        params![user, name],
        |r| r.get(0),
    ).ok();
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
        params![user, name, text(item.get("note")), text(item.get("coverUrl")), now, remote_id],
    ).is_ok()
}

fn apply_remote_playlist_track(conn: &Connection, user: i64, item: &Value) -> bool {
    let remote_playlist = text(item.get("playlist"));
    let track_uid = text(item.get("trackUid"));
    if remote_playlist.is_empty() || track_uid.is_empty() {
        return false;
    }
    let local_playlist: Option<i64> = conn.query_row(
        "SELECT id FROM playlists WHERE user_id = ?1 AND remote_id = ?2",
        params![user, remote_playlist],
        |r| r.get(0),
    ).ok();
    let Some(playlist_id) = local_playlist else { return false };
    if pending_contains(conn, user, "playlist_tracks", "trackUid", &track_uid) {
        return false;
    }
    let now = now_ms();
    if is_deleted(item) {
        let changed = conn.execute(
            "UPDATE playlist_tracks SET deleted_at = ?3, updated_at = ?3 WHERE playlist_id = ?1 AND track_uid = ?2 AND deleted_at IS NULL",
            params![playlist_id, track_uid, now],
        ).unwrap_or(0);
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
    ).is_ok()
}

/// 应用一条远端歌词绑定；手动绑定不被另一台设备的自动命中覆盖。
fn apply_remote_lyric_pref(conn: &Connection, user: i64, item: &Value) -> bool {
    let track_uid = text(item.get("trackUid"));
    if track_uid.is_empty() || pending_contains(conn, user, "lyric_match_prefs", "trackUid", &track_uid) {
        return false;
    }
    let now = now_ms();
    if is_deleted(item) {
        let changed = conn.execute(
            "UPDATE lyric_match_prefs SET source_kind = '', binding_id = '', offset_ms = 0, is_manual = 0, updated_at = ?3
             WHERE user_id = ?1 AND track_uid = ?2 AND binding_id != ''",
            params![user, track_uid, now],
        ).unwrap_or(0);
        return changed > 0;
    }
    let local = db::get_lyric_pref(conn, user, &track_uid).ok().flatten();
    let is_manual = item.get("isManual").and_then(Value::as_bool).unwrap_or(false);
    if local.as_ref().is_some_and(|pref| pref.is_manual) && !is_manual {
        return false;
    }
    let offset = item.get("offsetMs").and_then(Value::as_i64).unwrap_or(0).clamp(-600_000, 600_000);
    db::set_lyric_pref(conn, user, &track_uid, &text(item.get("sourceKind")), &text(item.get("bindingId")), offset, is_manual, now).is_ok()
}

fn load_cursor(conn: &Connection, user: i64, entity: &str) -> String {
    conn.query_row(
        "SELECT cursor FROM sync_state WHERE user_id = ?1 AND entity = ?2",
        params![user, entity],
        |r| r.get(0),
    ).unwrap_or_default()
}

fn save_cursor(conn: &Connection, user: i64, entity: &str, cursor: &str) -> Result<(), String> {
    conn.execute(
        "INSERT INTO sync_state (user_id, entity, cursor, last_sync_at) VALUES (?1, ?2, ?3, ?4)
         ON CONFLICT (user_id, entity) DO UPDATE SET cursor = excluded.cursor, last_sync_at = excluded.last_sync_at",
        params![user, entity, cursor, now_ms()],
    ).map_err(|e| e.to_string())?;
    Ok(())
}

fn collection_url(session: &SyncSession, collection: &str, id: Option<&str>) -> Result<reqwest::Url, String> {
    let base = session.base.trim_end_matches('/');
    match id {
        Some(id) => reqwest::Url::parse(&format!("{base}/api/collections/{collection}/records/{id}")).map_err(|e| e.to_string()),
        None => reqwest::Url::parse(&format!("{base}/api/collections/{collection}/records")).map_err(|e| e.to_string()),
    }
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
    let response = request.send().await.map_err(|e| format!("无法连接 ZT 同步服务：{e}"))?;
    let status = response.status();
    let text = response.text().await.unwrap_or_default();
    if status == reqwest::StatusCode::UNAUTHORIZED || status == reqwest::StatusCode::FORBIDDEN {
        return Err("ZT 账户登录已失效，请重新登录".into());
    }
    if !status.is_success() {
        return Err(format!("ZT 同步请求失败（{}）：{}", status.as_u16(), text.chars().take(160).collect::<String>()));
    }
    serde_json::from_str(&text).map_err(|e| format!("ZT 同步响应解析失败：{e}"))
}

async fn pb_list_page(
    client: &reqwest::Client,
    session: &SyncSession,
    collection: &str,
    filter: &str,
    page: u32,
    per_page: u32,
) -> Result<Vec<Value>, String> {
    let mut url = collection_url(session, collection, None)?;
    {
        let mut query = url.query_pairs_mut();
        query.append_pair("filter", filter);
        query.append_pair("sort", "updated");
        query.append_pair("page", &page.to_string());
        query.append_pair("perPage", &per_page.to_string());
    }
    let value = pb_request(client, reqwest::Method::GET, url, &session.token, None).await?;
    Ok(value.get("items").and_then(Value::as_array).cloned().unwrap_or_default())
}

async fn pb_create(client: &reqwest::Client, session: &SyncSession, collection: &str, body: Value) -> Result<Value, String> {
    pb_request(client, reqwest::Method::POST, collection_url(session, collection, None)?, &session.token, Some(body)).await
}

async fn pb_patch(client: &reqwest::Client, session: &SyncSession, collection: &str, id: &str, body: Value) -> Result<Value, String> {
    pb_request(client, reqwest::Method::PATCH, collection_url(session, collection, Some(id))?, &session.token, Some(body)).await
}

async fn push_favorite(client: &reqwest::Client, session: &SyncSession, db: &Db, user: i64, row_id: i64) -> Result<(), String> {
    let local = { let conn = db.conn(); load_favorite(&conn, user, row_id) };
    let Some(local) = local else { return Ok(()) };
    let filter = format!("(trackUid='{}')", pb_escape(&local.track_uid));
    let existing = pb_list_page(client, session, "favorites", &filter, 1, 5).await?;
    let id = existing.iter().find(|r| !is_deleted(r)).or_else(|| existing.first()).map(|r| text(r.get("id"))).unwrap_or_default();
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
    if !local.cover_url.is_empty() { body["coverUrl"] = json!(local.cover_url); }
    if !id.is_empty() {
        pb_patch(client, session, "favorites", &id, body).await?;
    } else if local.deleted_at.is_none() {
        body["user"] = json!(session.user_id);
        pb_create(client, session, "favorites", body).await?;
    }
    Ok(())
}

async fn push_playlist(client: &reqwest::Client, session: &SyncSession, db: &Db, user: i64, row_id: i64) -> Result<(), String> {
    let local = { let conn = db.conn(); load_playlist(&conn, user, row_id) };
    let Some(local) = local else { return Ok(()) };
    let mut body = json!({
        "name": local.name,
        "kind": "user",
        "note": local.note,
        "originUpdated": pb_date(local.updated_at),
        "deletedAt": local.deleted_at.map(pb_date).unwrap_or_default(),
    });
    if !local.cover_url.is_empty() { body["coverUrl"] = json!(local.cover_url); }
    let mut remote_id = local.remote_id.clone();
    if remote_id.is_empty() {
        let filter = format!("(name='{}' && kind='user')", pb_escape(&local.name));
        let existing = pb_list_page(client, session, "playlists", &filter, 1, 5).await?;
        remote_id = existing.iter().find(|r| !is_deleted(r)).or_else(|| existing.first()).map(|r| text(r.get("id"))).unwrap_or_default();
    }
    if !remote_id.is_empty() {
        pb_patch(client, session, "playlists", &remote_id, body).await?;
        if local.remote_id != remote_id {
            let conn = db.conn();
            set_playlist_remote_id(&conn, local.id, &remote_id)?;
        }
    } else if local.deleted_at.is_none() {
        body["user"] = json!(session.user_id);
        let created = pb_create(client, session, "playlists", body).await?;
        let id = text(created.get("id"));
        if !id.is_empty() {
            let conn = db.conn();
            set_playlist_remote_id(&conn, local.id, &id)?;
        }
    }
    Ok(())
}

async fn push_playlist_track(client: &reqwest::Client, session: &SyncSession, db: &Db, user: i64, payload: &str) -> Result<(), String> {
    let payload: Value = serde_json::from_str(payload).unwrap_or(Value::Null);
    let Some(playlist_id) = payload.get("playlistId").and_then(Value::as_i64) else { return Ok(()) };
    let track_uid = text(payload.get("trackUid"));
    if track_uid.is_empty() { return Ok(()); }
    let mut remote_playlist = { let conn = db.conn(); load_playlist(&conn, user, playlist_id).map(|p| p.remote_id) }.unwrap_or_default();
    if remote_playlist.is_empty() {
        push_playlist(client, session, db, user, playlist_id).await?;
        remote_playlist = { let conn = db.conn(); load_playlist(&conn, user, playlist_id).map(|p| p.remote_id) }.unwrap_or_default();
    }
    if remote_playlist.is_empty() { return Err("歌单尚未同步到远端".into()); }
    struct LocalTrack { position: i64, meta: Value, added_at: i64, updated_at: i64, deleted_at: Option<i64> }
    let local = { let conn = db.conn(); conn.query_row(
        "SELECT position, meta_json, added_at, updated_at, deleted_at FROM playlist_tracks WHERE playlist_id = ?1 AND track_uid = ?2",
        params![playlist_id, track_uid],
        |r| {
            let raw: String = r.get(1)?;
            Ok(LocalTrack { position: r.get(0)?, meta: serde_json::from_str(&raw).unwrap_or_else(|_| json!({})), added_at: r.get(2)?, updated_at: r.get(3)?, deleted_at: r.get(4)? })
        },
    ).ok() };
    let Some(local) = local else { return Ok(()) };
    let filter = format!("(playlist='{}' && trackUid='{}')", pb_escape(&remote_playlist), pb_escape(&track_uid));
    let existing = pb_list_page(client, session, "playlist_tracks", &filter, 1, 5).await?;
    let id = existing.iter().find(|r| !is_deleted(r)).or_else(|| existing.first()).map(|r| text(r.get("id"))).unwrap_or_default();
    let mut body = json!({
        "playlist": remote_playlist,
        "trackUid": track_uid,
        "sourceKind": source_kind(&track_uid),
        "position": local.position,
        "meta": local.meta,
        "originAdded": pb_date(local.added_at),
        "originUpdated": pb_date(local.updated_at),
        "deletedAt": local.deleted_at.map(pb_date).unwrap_or_default(),
    });
    if !id.is_empty() {
        pb_patch(client, session, "playlist_tracks", &id, body).await?;
    } else if local.deleted_at.is_none() {
        body["user"] = json!(session.user_id);
        pb_create(client, session, "playlist_tracks", body).await?;
    }
    Ok(())
}

async fn push_lyric_pref(
    client: &reqwest::Client,
    session: &SyncSession,
    db: &Db,
    user: i64,
    payload: &str,
    op: &str,
) -> Result<(), String> {
    let parsed: Value = serde_json::from_str(payload).unwrap_or(Value::Null);
    let track_uid = text(parsed.get("trackUid"));
    if track_uid.is_empty() { return Ok(()); }
    let filter = format!("(trackUid='{}')", pb_escape(&track_uid));
    let existing = pb_list_page(client, session, "lyric_match_prefs", &filter, 1, 5).await?;
    let alive = existing.iter().find(|row| !is_deleted(row));
    let local = { let conn = db.conn(); db::get_lyric_pref(&conn, user, &track_uid).map_err(|e| e.to_string())? };
    let local_active = local.as_ref().is_some_and(|pref| !pref.binding_id.is_empty());
    if op == "delete" || !local_active {
        if let Some(row) = alive {
            let id = text(row.get("id"));
            if !id.is_empty() {
                pb_patch(client, session, "lyric_match_prefs", &id, json!({ "deletedAt": pb_date(now_ms()) })).await?;
            }
        }
        return Ok(());
    }
    let local = local.expect("local_active checked above");
    if let Some(row) = alive {
        let remote_manual = row.get("isManual").and_then(Value::as_bool).unwrap_or(false);
        if remote_manual && !local.is_manual {
            // 手动绑定压过自动命中：不推送本地自动行，改为采纳远端。
            let offset = row.get("offsetMs").and_then(Value::as_i64).unwrap_or(0).clamp(-600_000, 600_000);
            let conn = db.conn();
            db::set_lyric_pref(&conn, user, &track_uid, &text(row.get("sourceKind")), &text(row.get("bindingId")), offset, true, now_ms()).map_err(|e| e.to_string())?;
            return Ok(());
        }
    }
    let mut body = json!({
        "trackUid": track_uid,
        "sourceKind": local.source_kind,
        "bindingId": local.binding_id,
        "offsetMs": local.offset_ms.clamp(-600_000, 600_000),
        "isManual": local.is_manual,
        "originUpdated": pb_date(local.updated_at),
        "deletedAt": "",
    });
    if let Some(row) = alive.or_else(|| existing.first()) {
        let id = text(row.get("id"));
        pb_patch(client, session, "lyric_match_prefs", &id, body).await?;
    } else {
        body["user"] = json!(session.user_id);
        pb_create(client, session, "lyric_match_prefs", body).await?;
    }
    Ok(())
}

async fn pull_collection(
    client: &reqwest::Client,
    session: &SyncSession,
    db: &Db,
    user: i64,
    entity: &str,
    pulled: &mut usize,
) -> Result<(), String> {
    let cursor = {
        let conn = db.conn();
        let saved = load_cursor(&conn, user, entity);
        if saved.is_empty() { "1970-01-01 00:00:00.000Z".to_string() } else { saved }
    };
    let mut latest = cursor.clone();
    let mut page = 1u32;
    loop {
        let filter = format!("(updated>'{}')", pb_escape(&cursor));
        let items = pb_list_page(client, session, entity, &filter, page, 200).await?;
        let count = items.len();
        if count == 0 { break; }
        {
            let conn = db.conn();
            for item in &items {
                let applied = match entity {
                    "favorites" => apply_remote_favorite(&conn, user, item),
                    "playlists" => apply_remote_playlist(&conn, user, item),
                    "playlist_tracks" => apply_remote_playlist_track(&conn, user, item),
                    "lyric_match_prefs" => apply_remote_lyric_pref(&conn, user, item),
                    _ => false,
                };
                if applied { *pulled += 1; }
                let updated = text(item.get("updated"));
                if !updated.is_empty() && updated.as_str() > latest.as_str() { latest = updated; }
            }
        }
        if count < 200 { break; }
        page += 1;
        if page > 50 { break; }
    }
    if latest != cursor || cursor.is_empty() {
        let conn = db.conn();
        save_cursor(&conn, user, entity, &latest)?;
    }
    Ok(())
}

/// 推完 outbox 后按集合增量拉取；只处理收藏/歌单/歌单曲目。
pub async fn sync_now(db: &Db, user: i64, session: &SyncSession) -> Result<SyncSummary, String> {
    let client = reqwest::Client::builder().timeout(Duration::from_secs(15)).build().map_err(|e| e.to_string())?;
    let entries = { let conn = db.conn(); db::peek_pending(&conn, user, 200).map_err(|e| e.to_string())? };
    let mut pushed = 0usize;
    for entry in entries {
        match entry.entity.as_str() {
            "favorites" => push_favorite(&client, session, db, user, entry.entity_id).await?,
            "playlists" => push_playlist(&client, session, db, user, entry.entity_id).await?,
            "playlist_tracks" => push_playlist_track(&client, session, db, user, &entry.payload).await?,
            "lyric_match_prefs" => push_lyric_pref(&client, session, db, user, &entry.payload, &entry.op).await?,
            _ => {}
        }
        let conn = db.conn();
        db::mark_sent(&conn, entry.id, now_ms()).map_err(|e| e.to_string())?;
        pushed += 1;
    }
    let mut pulled = 0usize;
    for entity in ["favorites", "playlists", "playlist_tracks", "lyric_match_prefs"] {
        pull_collection(&client, session, db, user, entity, &mut pulled).await?;
    }
    let pending = { let conn = db.conn(); db::pending_count(&conn, user).map_err(|e| e.to_string())? };
    Ok(SyncSummary { pushed, pulled, pending, last_sync_at: now_ms() })
}

/// 当前账号未同步条数与最近同步时间（不访问网络）。
pub fn local_status(db: &Db, user: i64) -> Result<(i64, i64), String> {
    let conn = db.conn();
    let pending = db::pending_count(&conn, user).map_err(|e| e.to_string())?;
    let last: i64 = conn.query_row("SELECT COALESCE(MAX(last_sync_at), 0) FROM sync_state WHERE user_id = ?1", params![user], |r| r.get(0)).unwrap_or(0);
    Ok((pending, last))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn seed_user(conn: &Connection) -> i64 {
        conn.execute("INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES ('s@x.com','x',1,1)", []).unwrap();
        conn.last_insert_rowid()
    }

    #[test]
    fn pb_date_matches_utc_format() {
        assert_eq!(pb_date(0), "");
        assert_eq!(pb_date(1_700_000_000_000), "2023-11-14 22:13:20.000");
        assert_eq!(pb_date(1_700_000_123_456), "2023-11-14 22:15:23.456");
        assert_eq!(pb_escape("a'b\\c"), "a\\'b\\\\c");
    }

    #[test]
    fn pull_favorite_upserts_then_respects_tombstone() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let item = json!({ "id": "f1", "trackUid": "ncm:1", "sourceKind": "ncm", "title": "晴天", "artist": "周杰伦", "durationMs": 1000 });
        assert!(apply_remote_favorite(&conn, user, &item));
        let (title, deleted): (String, Option<i64>) = conn.query_row("SELECT title, deleted_at FROM favorites WHERE user_id=?1 AND track_uid='ncm:1'", params![user], |r| Ok((r.get(0)?, r.get(1)?))).unwrap();
        assert_eq!((title.as_str(), deleted), ("晴天", None));

        let tomb = json!({ "id": "f1", "trackUid": "ncm:1", "deletedAt": "2026-12-27 00:00:00.000Z" });
        assert!(apply_remote_favorite(&conn, user, &tomb));
        let deleted: Option<i64> = conn.query_row("SELECT deleted_at FROM favorites WHERE user_id=?1 AND track_uid='ncm:1'", params![user], |r| r.get(0)).unwrap();
        assert!(deleted.is_some());
    }

    #[test]
    fn pull_skips_keys_with_pending_outbox() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        db::enqueue(&conn, user, db::OutboxTarget::Favorites, 1, db::OutboxOp::Upsert, "{\"trackUid\":\"ncm:1\"}", 1).unwrap();
        let item = json!({ "id": "f1", "trackUid": "ncm:1", "title": "远端旧值" });
        assert!(!apply_remote_favorite(&conn, user, &item));
        let count: i64 = conn.query_row("SELECT COUNT(*) FROM favorites", [], |r| r.get(0)).unwrap();
        assert_eq!(count, 0);
    }

    #[test]
    fn pull_lyric_pref_respects_manual_priority_and_tombstone() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let remote_auto = json!({ "id": "l1", "trackUid": "ncm:1", "sourceKind": "qq", "bindingId": "qq:9", "offsetMs": 0, "isManual": false });
        assert!(apply_remote_lyric_pref(&conn, user, &remote_auto));
        db::set_lyric_pref(&conn, user, "ncm:1", "kugou", "kg:1", 800, true, 10).unwrap();
        let remote_auto2 = json!({ "id": "l1", "trackUid": "ncm:1", "sourceKind": "qq", "bindingId": "qq:9", "offsetMs": 0, "isManual": false });
        assert!(!apply_remote_lyric_pref(&conn, user, &remote_auto2), "auto remote must not override local manual binding");
        let pref = db::get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.binding_id.as_str(), pref.offset_ms, pref.is_manual), ("kg:1", 800, true));
        let remote_manual = json!({ "id": "l1", "trackUid": "ncm:1", "sourceKind": "ncm", "bindingId": "lr-1", "offsetMs": -1200, "isManual": true });
        assert!(apply_remote_lyric_pref(&conn, user, &remote_manual));
        let pref = db::get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.binding_id.as_str(), pref.offset_ms, pref.is_manual), ("lr-1", -1200, true));
        let tomb = json!({ "id": "l1", "trackUid": "ncm:1", "deletedAt": "2026-12-27 00:00:00.000Z" });
        assert!(apply_remote_lyric_pref(&conn, user, &tomb));
        let pref = db::get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.binding_id.as_str(), pref.is_manual), ("", false));
    }

    #[test]
    fn pull_lyric_pref_skips_pending_outbox() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        db::enqueue(&conn, user, db::OutboxTarget::LyricMatchPrefs, 0, db::OutboxOp::Upsert, "{\"trackUid\":\"ncm:2\"}", 1).unwrap();
        let remote = json!({ "id": "l2", "trackUid": "ncm:2", "sourceKind": "qq", "bindingId": "qq:7", "offsetMs": 50, "isManual": true });
        assert!(!apply_remote_lyric_pref(&conn, user, &remote));
        assert_eq!(db::get_lyric_pref(&conn, user, "ncm:2").unwrap(), None);
    }

    #[test]
    fn pull_playlist_and_tracks_map_remote_id() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let playlist = json!({ "id": "pl_remote", "kind": "user", "name": "通勤", "note": "n", "coverUrl": "https://c/1.jpg" });
        assert!(apply_remote_playlist(&conn, user, &playlist));
        let local_id: i64 = conn.query_row("SELECT id FROM playlists WHERE remote_id = 'pl_remote'", [], |r| r.get(0)).unwrap();
        let track = json!({ "id": "t1", "playlist": "pl_remote", "trackUid": "ncm:1", "position": 0, "meta": { "title": "晴天", "artist": "周杰伦" } });
        assert!(apply_remote_playlist_track(&conn, user, &track));
        let (pos, meta): (i64, String) = conn.query_row("SELECT position, meta_json FROM playlist_tracks WHERE playlist_id=?1", params![local_id], |r| Ok((r.get(0)?, r.get(1)?))).unwrap();
        assert_eq!(pos, 0);
        assert!(meta.contains("晴天"));
        let tomb = json!({ "id": "pl_remote", "kind": "user", "name": "通勤", "deletedAt": "2026-12-27 00:00:00.000Z" });
        assert!(apply_remote_playlist(&conn, user, &tomb));
    }
}
