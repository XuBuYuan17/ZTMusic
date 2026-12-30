//! 数据层的批量 C ABI 入口 [`zt_core_db_invoke`]。
//!
//! 为什么是一个分发入口而不是几十个导出函数：账号 / 收藏 / 歌单 / 出站队列四个模块一共
//! 二十多个操作，逐个导出意味着 Dart 侧要写二十多个 `lookupFunction` typedef 与符号查找，
//! 而且参数顺序（哪个是 `user_id`、哪个是 `playlist_id`）在 FFI 层面完全没有检查。这里沿用
//! [`crate::api::zt_core_api_request`] 已经确立的"JSON 进 / JSON 出"协议：Dart 只需要一个
//! typedef，参数按名传递，加方法不再动 ABI。低频的 `zt_core_db_prefs_*` 保持原有导出不变。
//!
//! # 协议
//!
//! 入参一段 UTF-8 JSON：
//! ```json
//! { "method": "favorite_add", "args": { "userId": 1, "trackUid": "ncm:123", "meta": { "title": "歌" } } }
//! ```
//! - `method` 必填，字符串；`args` 可缺省（等价 `{}`），必须是 JSON 对象。
//! - 参数名按 camelCase 写，同时接受等价的 snake_case（`trackUid` / `track_uid` 都行），
//!   与 [`crate::api`] 的容错口径一致。
//! - 写操作的 `now_ms` 由本层取系统时钟；需要固定时间戳（同步回放、测试）时可传 `nowMs`。
//!
//! 出参一律是新分配的 JSON C 字符串，用完交给 [`crate::zt_core_string_free`]：
//! ```json
//! { "ok": true, "result": <方法的返回值> }
//! { "ok": false, "result": null, "error": "给人看的文本", "code": "wrong_password" }
//! ```
//! `code` 是给 Dart 做分支的稳定标识，不要解析 `error` 文本。可能出现的 `code`：
//! `bad_request`（入参不合法 / 方法名未知）、`db_closed`（还没 `zt_core_db_open`）、
//! `db`（SQLite 报错）、`internal`（返回值序列化失败），以及账号与偏好层的
//! `invalid_email` / `weak_password` / `email_taken` / `unknown_account` / `wrong_password` /
//! `corrupt_hash` / `invalid_key` / `corrupt_prefs`。
//!
//! # 方法表
//!
//! | method | args | result |
//! | --- | --- | --- |
//! | `account_create` | `email`*, `password`*, `displayName` | `{ "userId": 1 }` |
//! | `account_authenticate` | `email`*, `password`* | 账号对象 |
//! | `account_list` | — | 账号对象数组 |
//! | `account_change_password` | `userId`*, `current`*, `next`* | `true` |
//! | `account_delete` | `userId`* | 是否真删了一行 |
//! | `favorite_add` | `userId`*, `trackUid`*, `meta` | `true` |
//! | `favorite_remove` | `userId`*, `trackUid`* | 是否真删了一行 |
//! | `favorite_is` | `userId`*, `trackUid`* | 是否在收藏里 |
//! | `favorite_list` | `userId`* | 收藏数组（含 meta 快照） |
//! | `favorite_uids` | `userId`* | `track_uid` 数组 |
//! | `playlist_create` | `userId`*, `name`* | `{ "playlistId": 1 }` |
//! | `playlist_list` | `userId`* | 歌单数组 |
//! | `playlist_rename` | `userId`*, `playlistId`*, `name`* | 是否改到了 |
//! | `playlist_delete` | `userId`*, `playlistId`* | 是否删到了（连带条目） |
//! | `playlist_track_add` | `playlistId`*, `trackUid`*, `position`, `meta` | `{ "position": 3 }` |
//! | `playlist_track_remove` | `playlistId`*, `trackUid`* | 是否删到了 |
//! | `playlist_track_reorder` | `playlistId`*, `trackUids`*（数组） | `{ "updated": 3 }` |
//! | `playlist_tracks` | `playlistId`* | 条目数组 |
//! | `outbox_enqueue` | `userId`*, `target`*, `entityId`*, `op`*, `payload` | `{ "outboxId": 1 }` |
//! | `outbox_pending_count` | `userId`* | `{ "count": 2 }` |
//! | `outbox_peek` | `userId`*, `limit`（默认 50，上限 1000） | 待发送条目数组 |
//! | `outbox_mark_sent` | `id`* | `true` |
//! | `lyric_pref_get` | `userId`*, `trackUid`* | 偏好对象或 `null` |
//! | `lyric_pref_set` | `userId`*, `trackUid`*, `sourceKind`, `bindingId`, `offsetMs`, `isManual` | `true` |
//! | `lyric_pref_remember_auto` | `userId`*, `trackUid`*, `sourceKind`, `bindingId` | `{ "applied": true }` |
//! | `prefs_user_get` | `userId`*, `key`* | 值文本或 `null` |
//! | `prefs_user_set` | `userId`*, `key`*, `value`* | `true` |
//! | `prefs_user_remove` | `userId`*, `key`* | 是否真删了一个键 |
//!
//! 星号是必填。设备级键值偏好（`DEVICE_USER_ID` 那一行）走原有的
//! [`super::zt_core_db_prefs_get`] 系列导出，这里不重复。
//!
//! 阻塞语义与 `zt_core_db_prefs_*` 相同：在当前线程上直接跑 SQLite，微秒~毫秒级
//! （`account_create` / `account_authenticate` 例外——argon2id 派生要几十毫秒，
//! Dart 侧登录/注册流程建议放 worker isolate）。单连接 + `Mutex` 串行，不存在并发窗口。

use std::ffi::c_char;

use rusqlite::Connection;
use serde_json::{json, Map, Value};

use super::prefs::now_ms;
use super::{
    accounts, c_text, guarded, library, outbox, prefs, with_conn, AccountError, DbError, DB_CLOSED,
};

/// 一次调度的失败。`code` 是给 Dart 的稳定分支标识，`error` 是给人看的文本。
struct InvokeError {
    code: &'static str,
    error: String,
}

type Call<T> = Result<T, InvokeError>;

impl InvokeError {
    fn bad_request(message: impl Into<String>) -> Self {
        InvokeError {
            code: "bad_request",
            error: message.into(),
        }
    }

    fn internal(message: impl Into<String>) -> Self {
        InvokeError {
            code: "internal",
            error: message.into(),
        }
    }
}

impl From<String> for InvokeError {
    fn from(error: String) -> Self {
        InvokeError {
            code: "bad_request",
            error,
        }
    }
}

impl From<rusqlite::Error> for InvokeError {
    fn from(error: rusqlite::Error) -> Self {
        InvokeError {
            code: "db",
            error: error.to_string(),
        }
    }
}

impl From<AccountError> for InvokeError {
    fn from(error: AccountError) -> Self {
        let code = match error {
            AccountError::InvalidEmail => "invalid_email",
            AccountError::WeakPassword { .. } => "weak_password",
            AccountError::EmailTaken => "email_taken",
            AccountError::UnknownAccount => "unknown_account",
            AccountError::WrongPassword => "wrong_password",
            AccountError::CorruptHash => "corrupt_hash",
            AccountError::Db(_) => "db",
        };
        InvokeError {
            code,
            error: error.to_string(),
        }
    }
}

impl From<DbError> for InvokeError {
    fn from(error: DbError) -> Self {
        let code = match error {
            DbError::InvalidKey(_) => "invalid_key",
            DbError::CorruptPrefs(_) => "corrupt_prefs",
            DbError::UnknownUser(_) => "unknown_account",
            DbError::Sqlite(_) => "db",
        };
        InvokeError {
            code,
            error: error.to_string(),
        }
    }
}

fn ok_reply(result: Value) -> String {
    json!({ "ok": true, "result": result }).to_string()
}

fn fail_reply(error: String, code: &'static str) -> String {
    json!({ "ok": false, "result": Value::Null, "error": error, "code": code }).to_string()
}

// ---------------------------------------------------------------------------
// 取参数：缺省宽容、必填严格
// ---------------------------------------------------------------------------

/// `camelCase` → `camel_case`，用来同时接受两种拼写。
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

fn req_i64(args: &Value, key: &str) -> Call<i64> {
    lookup(args, key)
        .and_then(Value::as_i64)
        .ok_or_else(|| InvokeError::bad_request(format!("\"{key}\" must be an integer")))
}

fn req_str<'a>(args: &'a Value, key: &str) -> Call<&'a str> {
    lookup(args, key)
        .and_then(Value::as_str)
        .ok_or_else(|| InvokeError::bad_request(format!("\"{key}\" must be a string")))
}

fn opt_i64(args: &Value, key: &str) -> Call<Option<i64>> {
    match lookup(args, key) {
        None | Some(Value::Null) => Ok(None),
        Some(value) => value
            .as_i64()
            .map(Some)
            .ok_or_else(|| InvokeError::bad_request(format!("\"{key}\" must be an integer"))),
    }
}

/// 可选字符串。缺省、`null`、类型不对都退回 `fallback`——这几个位置都对应库里
/// 有默认值的列（显示名、艺人、封面…），不值得为一个错别字让整次调用失败。
fn opt_text<'a>(args: &'a Value, key: &str, fallback: &'a str) -> &'a str {
    match lookup(args, key) {
        Some(Value::String(text)) => text.as_str(),
        _ => fallback,
    }
}

/// [`opt_text`] 的 `Map` 版本，给 [`opt_meta`] 拆解 `meta` 对象用。
fn map_text<'a>(map: &'a Map<String, Value>, key: &str, fallback: &'a str) -> &'a str {
    match map.get(key).or_else(|| map.get(to_snake(key).as_str())) {
        Some(Value::String(text)) => text.as_str(),
        _ => fallback,
    }
}

fn opt_bool(args: &Value, key: &str, default: bool) -> bool {
    match lookup(args, key) {
        Some(Value::Bool(flag)) => *flag,
        _ => default,
    }
}

/// 写操作的时间戳：显式传了 `nowMs` 就用它（同步回放、测试），否则取系统时钟。
fn stamp(args: &Value) -> i64 {
    opt_i64(args, "nowMs").ok().flatten().unwrap_or_else(now_ms)
}

/// 歌曲元信息快照。逐字段取而不是 `from_value`：`FavoriteMeta` 的五个字段在 serde 层面
/// 都是必填，但这里的调用方是"随手带一份标题"的 UI，缺字段按库里的列默认值补更合题意。
fn opt_meta(args: &Value, key: &str) -> library::FavoriteMeta {
    let empty = Map::new();
    let map = match lookup(args, key) {
        Some(Value::Object(map)) => map,
        _ => &empty,
    };
    library::FavoriteMeta {
        title: map_text(map, "title", "").to_string(),
        artist: map_text(map, "artist", "").to_string(),
        album: map_text(map, "album", "").to_string(),
        duration_ms: map
            .get("durationMs")
            .or_else(|| map.get("duration_ms"))
            .and_then(Value::as_i64)
            .unwrap_or(0),
        cover_url: map_text(map, "coverUrl", "").to_string(),
    }
}

fn str_list(args: &Value, key: &str) -> Call<Vec<String>> {
    let Some(Value::Array(items)) = lookup(args, key) else {
        return Err(InvokeError::bad_request(format!(
            "\"{key}\" must be an array of strings"
        )));
    };
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        match item.as_str() {
            Some(text) => out.push(text.to_string()),
            None => {
                return Err(InvokeError::bad_request(format!(
                    "\"{key}\" must hold only strings"
                )))
            }
        }
    }
    Ok(out)
}

/// 出站队列的 `target` 词表直接从 [`outbox::OutboxTarget::as_str`] 生成，
/// 免得这里的拼写和落库的字符串各说各话。
const OUTBOX_TARGETS: [outbox::OutboxTarget; 4] = [
    outbox::OutboxTarget::Favorites,
    outbox::OutboxTarget::Playlists,
    outbox::OutboxTarget::PlaylistTracks,
    outbox::OutboxTarget::LyricMatchPrefs,
];

const OUTBOX_OPS: [outbox::OutboxOp; 2] = [outbox::OutboxOp::Upsert, outbox::OutboxOp::Delete];

fn outbox_target(raw: &str) -> Call<outbox::OutboxTarget> {
    let snake = to_snake(raw);
    OUTBOX_TARGETS
        .iter()
        .copied()
        .find(|target| target.as_str() == raw || target.as_str() == snake)
        .ok_or_else(|| InvokeError::bad_request(format!("unknown outbox target \"{raw}\"")))
}

fn outbox_op(raw: &str) -> Call<outbox::OutboxOp> {
    let snake = to_snake(raw);
    OUTBOX_OPS
        .iter()
        .copied()
        .find(|op| op.as_str() == raw || op.as_str() == snake)
        .ok_or_else(|| InvokeError::bad_request(format!("unknown outbox op \"{raw}\"")))
}

// ---------------------------------------------------------------------------
// 返回值形状：结构与原仓库回给前端的 DTO 同名同形（camelCase）
// ---------------------------------------------------------------------------

fn user_json(user: &accounts::LocalUser) -> Value {
    json!({
        "id": user.id,
        "email": user.email,
        "displayName": user.display_name,
        "createdAt": user.created_at,
        "updatedAt": user.updated_at,
    })
}

/// `Favorite` / `Playlist` / `PlaylistItem` 原本就要整份回给前端，serde 标注已经是
/// camelCase，直接复用，不再手写一遍键名。
fn dto_json<T: serde::Serialize>(value: &T) -> Call<Value> {
    serde_json::to_value(value).map_err(|error| InvokeError::internal(error.to_string()))
}

fn outbox_json(entry: &outbox::OutboxEntry) -> Value {
    json!({
        "id": entry.id,
        "entity": entry.entity,
        "entityId": entry.entity_id,
        "op": entry.op,
        "payload": entry.payload,
        "createdAt": entry.created_at,
    })
}

// ---------------------------------------------------------------------------
// 分发
// ---------------------------------------------------------------------------

/// `peek_pending` 的分批上限。上限只用来挡住"Dart 侧忘传 limit 于是想一次拉完整张表"，
/// 正常分页给 50~200。
const MAX_PEEK_LIMIT: i64 = 1000;
const DEFAULT_PEEK_LIMIT: i64 = 50;

fn dispatch(conn: &Connection, method: &str, args: &Value) -> Call<Value> {
    let now = stamp(args);
    match method {
        // ---- 账号 ----
        "account_create" => {
            let id = accounts::create_user(
                conn,
                req_str(args, "email")?,
                req_str(args, "password")?,
                opt_text(args, "displayName", ""),
                now,
            )?;
            Ok(json!({ "userId": id }))
        }
        "account_authenticate" => {
            let user =
                accounts::authenticate(conn, req_str(args, "email")?, req_str(args, "password")?)?;
            Ok(user_json(&user))
        }
        "account_list" => {
            let users = accounts::list_users(conn)?;
            Ok(Value::Array(users.iter().map(user_json).collect()))
        }
        "account_change_password" => {
            accounts::change_password(
                conn,
                req_i64(args, "userId")?,
                req_str(args, "current")?,
                req_str(args, "next")?,
                now,
            )?;
            Ok(json!(true))
        }
        "account_delete" => Ok(json!(accounts::delete_user(
            conn,
            req_i64(args, "userId")?,
            now
        )?)),

        // ---- 收藏 ----
        "favorite_add" => {
            library::add_favorite(
                conn,
                req_i64(args, "userId")?,
                req_str(args, "trackUid")?,
                &opt_meta(args, "meta"),
                now,
            )?;
            Ok(json!(true))
        }
        "favorite_remove" => Ok(json!(library::remove_favorite(
            conn,
            req_i64(args, "userId")?,
            req_str(args, "trackUid")?,
            now
        )?)),
        "favorite_is" => Ok(json!(library::is_favorite(
            conn,
            req_i64(args, "userId")?,
            req_str(args, "trackUid")?
        )?)),
        "favorite_list" => {
            let rows = library::list_favorites(conn, req_i64(args, "userId")?)?;
            Ok(Value::Array(
                rows.iter().map(dto_json).collect::<Call<Vec<_>>>()?,
            ))
        }
        "favorite_uids" => Ok(Value::Array(
            library::list_favorite_uids(conn, req_i64(args, "userId")?)?
                .into_iter()
                .map(Value::String)
                .collect(),
        )),

        // ---- 歌单 ----
        "playlist_create" => {
            let id = library::create_playlist(
                conn,
                req_i64(args, "userId")?,
                req_str(args, "name")?,
                now,
            )?;
            Ok(json!({ "playlistId": id }))
        }
        "playlist_list" => {
            let rows = library::list_playlists(conn, req_i64(args, "userId")?)?;
            Ok(Value::Array(
                rows.iter().map(dto_json).collect::<Call<Vec<_>>>()?,
            ))
        }
        "playlist_rename" => Ok(json!(library::rename_playlist(
            conn,
            req_i64(args, "userId")?,
            req_i64(args, "playlistId")?,
            req_str(args, "name")?,
            now
        )?)),
        "playlist_delete" => Ok(json!(library::delete_playlist(
            conn,
            req_i64(args, "userId")?,
            req_i64(args, "playlistId")?,
            now
        )?)),
        "playlist_track_add" => {
            let position = library::add_playlist_track(
                conn,
                req_i64(args, "playlistId")?,
                req_str(args, "trackUid")?,
                opt_i64(args, "position")?,
                &opt_meta(args, "meta"),
                now,
            )?;
            Ok(json!({ "position": position }))
        }
        "playlist_track_remove" => Ok(json!(library::remove_playlist_track(
            conn,
            req_i64(args, "playlistId")?,
            req_str(args, "trackUid")?,
            now
        )?)),
        "playlist_track_reorder" => {
            let updated = library::reorder_playlist_tracks(
                conn,
                req_i64(args, "playlistId")?,
                &str_list(args, "trackUids")?,
                now,
            )?;
            Ok(json!({ "updated": updated }))
        }
        "playlist_tracks" => {
            let rows = library::list_playlist_tracks(conn, req_i64(args, "playlistId")?)?;
            Ok(Value::Array(
                rows.iter().map(dto_json).collect::<Call<Vec<_>>>()?,
            ))
        }

        // ---- 出站队列 ----
        "outbox_enqueue" => {
            let target = outbox_target(req_str(args, "target")?)?;
            let op = outbox_op(req_str(args, "op")?)?;
            // payload 允许直接给 JSON 值，落成紧凑文本，与列的 TEXT 类型对齐
            let payload = match lookup(args, "payload") {
                None | Some(Value::Null) => "{}".to_string(),
                Some(Value::String(text)) => text.clone(),
                Some(other) => other.to_string(),
            };
            let id = outbox::enqueue(
                conn,
                req_i64(args, "userId")?,
                target,
                req_i64(args, "entityId")?,
                op,
                &payload,
                now,
            )?;
            Ok(json!({ "outboxId": id }))
        }
        "outbox_pending_count" => {
            Ok(json!({ "count": outbox::pending_count(conn, req_i64(args, "userId")?)? }))
        }
        "outbox_peek" => {
            let limit = opt_i64(args, "limit")?
                .unwrap_or(DEFAULT_PEEK_LIMIT)
                .clamp(1, MAX_PEEK_LIMIT);
            let rows = outbox::peek_pending(conn, req_i64(args, "userId")?, limit)?;
            Ok(Value::Array(rows.iter().map(outbox_json).collect()))
        }
        "outbox_mark_sent" => {
            outbox::mark_sent(conn, req_i64(args, "id")?, now)?;
            Ok(json!(true))
        }

        // ---- 歌词匹配偏好 ----
        "lyric_pref_get" => {
            let pref =
                prefs::get_lyric_pref(conn, req_i64(args, "userId")?, req_str(args, "trackUid")?)?;
            Ok(match pref {
                Some(pref) => json!({
                    "sourceKind": pref.source_kind,
                    "bindingId": pref.binding_id,
                    "offsetMs": pref.offset_ms,
                    "isManual": pref.is_manual,
                    "updatedAt": pref.updated_at,
                }),
                None => Value::Null,
            })
        }
        "lyric_pref_set" => {
            prefs::set_lyric_pref(
                conn,
                req_i64(args, "userId")?,
                req_str(args, "trackUid")?,
                opt_text(args, "sourceKind", ""),
                opt_text(args, "bindingId", ""),
                opt_i64(args, "offsetMs")?.unwrap_or(0),
                opt_bool(args, "isManual", false),
                now,
            )?;
            Ok(json!(true))
        }
        "lyric_pref_remember_auto" => Ok(json!({ "applied": prefs::remember_auto_pref(
            conn,
            req_i64(args, "userId")?,
            req_str(args, "trackUid")?,
            opt_text(args, "sourceKind", ""),
            opt_text(args, "bindingId", ""),
            now
        )? })),

        // ---- 按账号的键值偏好（设备级走 zt_core_db_prefs_*）----
        "prefs_user_get" => Ok(
            match prefs::prefs_get_for(conn, req_i64(args, "userId")?, req_str(args, "key")?)? {
                Some(value) => Value::String(value),
                None => Value::Null,
            },
        ),
        "prefs_user_set" => {
            if !prefs::prefs_set_for(
                conn,
                req_i64(args, "userId")?,
                req_str(args, "key")?,
                req_str(args, "value")?,
                now,
            )? {
                return Err(InvokeError {
                    code: "unknown_account",
                    error: "no local user row to hold these preferences".into(),
                });
            }
            Ok(json!(true))
        }
        "prefs_user_remove" => Ok(json!(prefs::prefs_remove_for(
            conn,
            req_i64(args, "userId")?,
            req_str(args, "key")?,
            now
        )?)),

        other => Err(InvokeError::bad_request(format!(
            "unknown method \"{other}\""
        ))),
    }
}

/// 数据层的批量入口。入参/出参协议见模块注释。
///
/// 与 `zt_core_db_prefs_*` 一样跑在当前线程上；空指针、非法 UTF-8、非法 JSON、未知方法、
/// SQLite 报错、内部 panic 都不外溢，统一以 `{"ok":false,...}` 返回。
#[no_mangle]
pub extern "C" fn zt_core_db_invoke(request_json: *const c_char) -> *mut c_char {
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
            return fail_reply(
                "request_json must carry a string \"method\"".into(),
                "bad_request",
            );
        };
        let args = match parsed.get("args") {
            None | Some(Value::Null) => Value::Object(Map::new()),
            Some(Value::Object(map)) => Value::Object(map.clone()),
            Some(_) => return fail_reply("\"args\" must be a JSON object".into(), "bad_request"),
        };
        with_conn(|conn| match dispatch(conn, method, &args) {
            Ok(result) => ok_reply(result),
            Err(failure) => fail_reply(failure.error, failure.code),
        })
        .unwrap_or_else(|| fail_reply(DB_CLOSED.into(), "db_closed"))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::{c_char, CStr, CString};

    /// 直接测分发层：每个用例一个独立的内存库，不碰进程级全局连接，
    /// 因此可以和 `db.rs` 里那条走 ABI 的长用例并行跑。
    fn call(conn: &Connection, method: &str, args: Value) -> Call<Value> {
        dispatch(conn, method, &args)
    }

    /// 造一个账号行。argon2id 派生每次几十毫秒，所以只有确实要验口令链路时才走
    /// `account_create`，其余用例直接插行。
    fn seeded_user(conn: &Connection) -> i64 {
        conn.execute(
            "INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES (?1, '$argon2id$v=19$m=19456,t=2,p=1$AAAAAAAAAAAAAAAAAAAAAA$c2FsdGVkc3VtbWFyeXRlc3R2ZWN0b3I', 1, 1)",
            rusqlite::params![format!("seed{}@x.com", conn.last_insert_rowid() + 1)],
        )
        .unwrap();
        conn.last_insert_rowid()
    }

    fn ok_value(result: Call<Value>) -> Value {
        match result {
            Ok(value) => value,
            Err(failure) => panic!(
                "expected success, got {} (code {})",
                failure.error, failure.code
            ),
        }
    }

    fn err_code(result: Call<Value>) -> String {
        match result {
            Ok(value) => panic!("expected a failure, got {value}"),
            Err(failure) => failure.code.to_string(),
        }
    }

    #[test]
    fn unknown_method_and_bad_args_are_bad_request() {
        let conn = crate::db::test_conn().unwrap();
        let unknown = call(&conn, "no_such_method", json!({}));
        assert_eq!(err_code(unknown), "bad_request");

        // 必填项缺失 / 类型不对
        assert_eq!(
            err_code(call(&conn, "favorite_is", json!({"userId": 1}))),
            "bad_request"
        );
        assert_eq!(
            err_code(call(
                &conn,
                "favorite_is",
                json!({"userId": "1", "trackUid": "ncm:1"})
            )),
            "bad_request",
            "userId 传字符串不当作数字宽容处理"
        );
        assert_eq!(
            err_code(call(
                &conn,
                "playlist_track_reorder",
                json!({"playlistId": 1, "trackUids": "ncm:1"})
            )),
            "bad_request"
        );
        assert_eq!(
            err_code(call(
                &conn,
                "playlist_track_reorder",
                json!({"playlistId": 1, "trackUids": [1, 2]})
            )),
            "bad_request"
        );
        // 越界的外键是 SQLite 报错，不是 bad_request
        assert_eq!(
            err_code(call(
                &conn,
                "favorite_add",
                json!({"userId": 999, "trackUid": "ncm:1"})
            )),
            "db"
        );
    }

    #[test]
    fn camel_and_snake_arg_spellings_both_work() {
        let conn = crate::db::test_conn().unwrap();
        let user = seeded_user(&conn);
        let camel = ok_value(call(
            &conn,
            "favorite_add",
            json!({"userId": user, "trackUid": "ncm:1", "nowMs": 10, "meta": {"title": "甲", "durationMs": 4000}}),
        ));
        assert_eq!(camel, json!(true));
        ok_value(call(
            &conn,
            "favorite_add",
            json!({"user_id": user, "track_uid": "qq:2", "now_ms": 11, "meta": {"title": "乙", "duration_ms": 5000}}),
        ));
        let listed = ok_value(call(&conn, "favorite_list", json!({"user_id": user})));
        assert_eq!(listed.as_array().unwrap().len(), 2);
        let first = &listed[0];
        assert_eq!(
            first["meta"]["title"],
            json!("乙"),
            "added_at DESC，后加的排前面"
        );
        assert_eq!(
            first["meta"]["durationMs"],
            json!(5000),
            "meta 的 camelCase/snake_case 都能吃"
        );
        assert_eq!(first["trackUid"], json!("qq:2"));
        assert_eq!(first["addedAt"], json!(11));
    }

    /// 时间戳由 `nowMs` 显式给出，顺带验住"ABI 层不自己造时间"这条约定。
    #[test]
    fn writes_use_the_supplied_stamp_and_fall_back_to_the_clock() {
        let conn = crate::db::test_conn().unwrap();
        let user = seeded_user(&conn);
        let created = ok_value(call(
            &conn,
            "playlist_create",
            json!({"userId": user, "name": "p", "nowMs": 77}),
        ));
        let id = created["playlistId"].as_i64().unwrap();
        let listed = ok_value(call(&conn, "playlist_list", json!({"userId": user})));
        assert_eq!(listed[0]["createdAt"], json!(77));
        assert_eq!(listed[0]["updatedAt"], json!(77));
        assert_eq!(listed[0]["name"], json!("p"));
        assert_eq!(listed[0]["note"], json!(""), "没传的列走 schema 默认值");

        let implicit = ok_value(call(
            &conn,
            "playlist_create",
            json!({"userId": user, "name": "q"}),
        ));
        let implicit_id = implicit["playlistId"].as_i64().unwrap();
        assert!(implicit_id > id);
        let again = ok_value(call(&conn, "playlist_list", json!({"userId": user})));
        let created_now = again[1]["createdAt"].as_i64().unwrap();
        assert!(
            created_now > 1_600_000_000_000,
            "缺省 nowMs 时应当取到系统时钟：{created_now}"
        );
    }

    /// argon2id 每次几十毫秒，这一条把账号全生命周期串起来跑，全程只派生 4 次。
    #[test]
    fn account_lifecycle_round_trips_through_the_dispatcher() {
        let conn = crate::db::test_conn().unwrap();
        let created = ok_value(call(
            &conn,
            "account_create",
            json!({"email": "  Mix@Ex.COM ", "password": "correct-horse-9", "displayName": "小明", "nowMs": 5}),
        ));
        let id = created["userId"].as_i64().unwrap();
        assert!(id > 0);

        let authed = ok_value(call(
            &conn,
            "account_authenticate",
            json!({"email": "mix@ex.com", "password": "correct-horse-9"}),
        ));
        assert_eq!(
            authed,
            json!({"id": id, "email": "mix@ex.com", "displayName": "小明", "createdAt": 5, "updatedAt": 5}),
            "邮箱入库前要归一化，DTO 是 camelCase"
        );

        let listed = ok_value(call(&conn, "account_list", json!({})));
        assert_eq!(listed.as_array().unwrap().len(), 1);

        assert_eq!(
            err_code(call(
                &conn,
                "account_authenticate",
                json!({"email": "mix@ex.com", "password": "nope-nope-nope"})
            )),
            "wrong_password"
        );
        assert_eq!(
            err_code(call(
                &conn,
                "account_create",
                json!({"email": "mix@ex.com", "password": "another-good-pw"})
            )),
            "email_taken"
        );
        assert_eq!(
            err_code(call(
                &conn,
                "account_create",
                json!({"email": "no-at-sign", "password": "another-good-pw"})
            )),
            "invalid_email"
        );
        assert_eq!(
            err_code(call(
                &conn,
                "account_create",
                json!({"email": "short@x.com", "password": "tiny"})
            )),
            "weak_password"
        );

        ok_value(call(
            &conn,
            "account_change_password",
            json!({"userId": id, "current": "correct-horse-9", "next": "brand-new-horse-1", "nowMs": 9}),
        ));
        assert_eq!(
            err_code(call(
                &conn,
                "account_authenticate",
                json!({"email": "mix@ex.com", "password": "correct-horse-9"})
            )),
            "wrong_password",
            "改密后旧口令必须失效"
        );
        let after = ok_value(call(
            &conn,
            "account_authenticate",
            json!({"email": "mix@ex.com", "password": "brand-new-horse-1"}),
        ));
        assert_eq!(after["updatedAt"], json!(9));

        assert_eq!(
            ok_value(call(
                &conn,
                "account_delete",
                json!({"userId": id, "nowMs": 11})
            )),
            json!(true)
        );
        assert_eq!(ok_value(call(&conn, "account_list", json!({}))), json!([]));
        assert_eq!(
            err_code(call(
                &conn,
                "account_authenticate",
                json!({"email": "mix@ex.com", "password": "brand-new-horse-1"})
            )),
            "unknown_account",
            "软删后连正确的旧口令也不能进"
        );
        assert_eq!(
            ok_value(call(&conn, "account_delete", json!({"userId": id}))),
            json!(false)
        );
    }

    #[test]
    fn favorites_and_playlists_cover_the_whole_crud_surface() {
        let conn = crate::db::test_conn().unwrap();
        let user = seeded_user(&conn);

        // 收藏：增 / 查 / 列 / 删
        ok_value(call(
            &conn,
            "favorite_add",
            json!({"userId": user, "trackUid": "ncm:1", "nowMs": 10}),
        ));
        assert_eq!(
            ok_value(call(
                &conn,
                "favorite_is",
                json!({"userId": user, "trackUid": "ncm:1"})
            )),
            json!(true)
        );
        assert_eq!(
            ok_value(call(&conn, "favorite_uids", json!({"userId": user}))),
            json!(["ncm:1"])
        );
        assert_eq!(
            ok_value(call(
                &conn,
                "favorite_remove",
                json!({"userId": user, "trackUid": "ncm:1", "nowMs": 20})
            )),
            json!(true)
        );
        assert_eq!(
            ok_value(call(
                &conn,
                "favorite_is",
                json!({"userId": user, "trackUid": "ncm:1"})
            )),
            json!(false)
        );
        assert_eq!(
            ok_value(call(&conn, "favorite_list", json!({"userId": user}))),
            json!([])
        );
        // 删了再加走 upsert 复活，这条是 library.rs 的头号回归点
        ok_value(call(
            &conn,
            "favorite_add",
            json!({"userId": user, "trackUid": "ncm:1", "meta": {"title": "复活"}, "nowMs": 30}),
        ));
        let revived = ok_value(call(&conn, "favorite_list", json!({"userId": user})));
        assert_eq!(revived.as_array().unwrap().len(), 1);
        assert_eq!(revived[0]["meta"]["title"], json!("复活"));
        assert_eq!(revived[0]["addedAt"], json!(10), "原始收藏时间不被复活改写");
        assert_eq!(
            ok_value(call(
                &conn,
                "favorite_remove",
                json!({"userId": user, "trackUid": "ncm:1"})
            )),
            json!(true)
        );
        assert_eq!(
            ok_value(call(
                &conn,
                "favorite_remove",
                json!({"userId": user, "trackUid": "ncm:1"})
            )),
            json!(false)
        );

        // 歌单：建 / 改名 / 加条目 / 排序 / 删
        let pl = ok_value(call(
            &conn,
            "playlist_create",
            json!({"userId": user, "name": "混合", "nowMs": 40}),
        ))["playlistId"]
            .as_i64()
            .unwrap();
        assert_eq!(
            ok_value(call(
                &conn,
                "playlist_rename",
                json!({"userId": user, "playlistId": pl, "name": "改名后", "nowMs": 41})
            )),
            json!(true)
        );
        for uid in ["ncm:1", "qq:2", "bili:BV1"] {
            let added = ok_value(call(
                &conn,
                "playlist_track_add",
                json!({"playlistId": pl, "trackUid": uid, "nowMs": 42}),
            ));
            assert!(added["position"].is_number());
        }
        let before: Vec<String> =
            ok_value(call(&conn, "playlist_tracks", json!({"playlistId": pl})))
                .as_array()
                .unwrap()
                .iter()
                .map(|item| item["trackUid"].as_str().unwrap().to_string())
                .collect();
        assert_eq!(
            before,
            vec!["ncm:1", "qq:2", "bili:BV1"],
            "缺省 position 追加到末尾"
        );

        let mut reversed = before.clone();
        reversed.reverse();
        let moved = ok_value(call(
            &conn,
            "playlist_track_reorder",
            json!({"playlistId": pl, "trackUids": reversed, "nowMs": 50}),
        ));
        assert_eq!(moved, json!({"updated": 3}));
        let after: Vec<String> =
            ok_value(call(&conn, "playlist_tracks", json!({"playlistId": pl})))
                .as_array()
                .unwrap()
                .iter()
                .map(|item| item["trackUid"].as_str().unwrap().to_string())
                .collect();
        assert_eq!(after, reversed);
        assert_eq!(
            ok_value(call(&conn, "playlist_tracks", json!({"playlistId": pl})))[0]["position"],
            json!(0),
            "重排后 position 是稠密整数"
        );

        assert_eq!(
            ok_value(call(
                &conn,
                "playlist_track_remove",
                json!({"playlistId": pl, "trackUid": "qq:2", "nowMs": 60})
            )),
            json!(true)
        );
        assert_eq!(
            ok_value(call(&conn, "playlist_tracks", json!({"playlistId": pl})))
                .as_array()
                .unwrap()
                .len(),
            2
        );

        assert_eq!(
            ok_value(call(
                &conn,
                "playlist_delete",
                json!({"userId": user, "playlistId": pl, "nowMs": 70})
            )),
            json!(true)
        );
        assert_eq!(
            ok_value(call(&conn, "playlist_list", json!({"userId": user}))),
            json!([])
        );
        assert_eq!(
            ok_value(call(&conn, "playlist_tracks", json!({"playlistId": pl}))),
            json!([]),
            "条目随歌单一起消失"
        );
        // 越权：别人的歌单动不了，返回 false 而不是报错
        let other = seeded_user(&conn);
        let mine = ok_value(call(
            &conn,
            "playlist_create",
            json!({"userId": other, "name": "私有", "nowMs": 71}),
        ))["playlistId"]
            .as_i64()
            .unwrap();
        assert_eq!(
            ok_value(call(
                &conn,
                "playlist_rename",
                json!({"userId": user, "playlistId": mine, "name": "篡改", "nowMs": 72})
            )),
            json!(false)
        );
    }

    #[test]
    fn outbox_lyric_prefs_and_per_user_prefs_all_reach_their_modules() {
        let conn = crate::db::test_conn().unwrap();
        let user = seeded_user(&conn);

        // 出站队列
        let enqueued = ok_value(call(
            &conn,
            "outbox_enqueue",
            json!({"userId": user, "target": "favorites", "entityId": 7, "op": "upsert", "payload": {"n": 1}, "nowMs": 10}),
        ));
        let outbox_id = enqueued["outboxId"].as_i64().unwrap();
        assert!(outbox_id > 0);
        ok_value(call(
            &conn,
            "outbox_enqueue",
            json!({"userId": user, "target": "playlist_tracks", "entityId": 8, "op": "delete", "payload": "{}", "nowMs": 11}),
        ));
        assert_eq!(
            ok_value(call(&conn, "outbox_pending_count", json!({"userId": user}))),
            json!({"count": 2})
        );
        let batch = ok_value(call(
            &conn,
            "outbox_peek",
            json!({"userId": user, "limit": 1}),
        ));
        assert_eq!(
            batch.as_array().unwrap().len(),
            1,
            "limit 必须透传给 peek_pending"
        );
        assert_eq!(batch[0]["entity"], json!("favorites"));
        assert_eq!(
            batch[0]["payload"],
            json!("{\"n\":1}"),
            "payload 给 JSON 值也要落成紧凑文本"
        );
        ok_value(call(
            &conn,
            "outbox_mark_sent",
            json!({"id": outbox_id, "nowMs": 20}),
        ));
        assert_eq!(
            ok_value(call(&conn, "outbox_pending_count", json!({"userId": user}))),
            json!({"count": 1})
        );
        assert_eq!(
            err_code(call(
                &conn,
                "outbox_enqueue",
                json!({"userId": user, "target": "tidal", "entityId": 1, "op": "upsert"})
            )),
            "bad_request"
        );
        assert_eq!(
            err_code(call(
                &conn,
                "outbox_enqueue",
                json!({"userId": user, "target": "favorites", "entityId": 1, "op": "squash"})
            )),
            "bad_request"
        );

        // 歌词匹配偏好
        assert_eq!(
            ok_value(call(
                &conn,
                "lyric_pref_get",
                json!({"userId": user, "trackUid": "ncm:1"})
            )),
            Value::Null
        );
        ok_value(call(
            &conn,
            "lyric_pref_set",
            json!({"userId": user, "trackUid": "ncm:1", "sourceKind": "kugou", "bindingId": "kg:7", "offsetMs": -800, "isManual": true, "nowMs": 30}),
        ));
        let pref = ok_value(call(
            &conn,
            "lyric_pref_get",
            json!({"userId": user, "trackUid": "ncm:1"}),
        ));
        assert_eq!(
            pref,
            json!({"sourceKind": "kugou", "bindingId": "kg:7", "offsetMs": -800, "isManual": true, "updatedAt": 30})
        );
        assert_eq!(
            ok_value(call(
                &conn,
                "lyric_pref_remember_auto",
                json!({"userId": user, "trackUid": "ncm:1", "sourceKind": "qq", "bindingId": "qq:1", "nowMs": 31})
            )),
            json!({"applied": false}),
            "手动绑定必须挡住引擎的自动记忆"
        );

        // 按账号的键值偏好
        assert_eq!(
            ok_value(call(
                &conn,
                "prefs_user_get",
                json!({"userId": user, "key": "theme"})
            )),
            Value::Null
        );
        ok_value(call(
            &conn,
            "prefs_user_set",
            json!({"userId": user, "key": "theme", "value": "深色", "nowMs": 40}),
        ));
        assert_eq!(
            ok_value(call(
                &conn,
                "prefs_user_get",
                json!({"userId": user, "key": "theme"})
            )),
            json!("深色")
        );
        assert_eq!(
            ok_value(call(
                &conn,
                "prefs_user_remove",
                json!({"userId": user, "key": "theme", "nowMs": 41})
            )),
            json!(true)
        );
        assert_eq!(
            ok_value(call(
                &conn,
                "prefs_user_remove",
                json!({"userId": user, "key": "theme"})
            )),
            json!(false)
        );
        assert_eq!(
            err_code(call(
                &conn,
                "prefs_user_set",
                json!({"userId": user + 500, "key": "theme", "value": "x"})
            )),
            "unknown_account",
            "不替调用方造账号"
        );
        assert_eq!(
            err_code(call(
                &conn,
                "prefs_user_get",
                json!({"userId": user, "key": ""})
            )),
            "invalid_key"
        );
    }

    /// 实验壳的全局连接是进程级状态，走 ABI 的用例必须与
    /// `db.rs::tests::ffi_surface_covers_open_prefs_and_close` 串行，
    /// 所以两边都持 `crate::db::ffi_test_guard`。上面那些 `dispatch_*` 用例各开各的
    /// 内存库，不受这条约束。
    #[test]
    fn abi_replies_json_for_every_degenerate_input() {
        let _serial = crate::db::ffi_test_guard();

        // 1) 没 open 之前：db_closed
        let closed = invoke(r#"{"method":"account_list"}"#);
        assert_eq!(closed["ok"], json!(false), "{closed}");
        assert_eq!(closed["code"], json!("db_closed"));
        assert_eq!(closed["result"], Value::Null);

        // 2) 空指针 / 非 UTF-8 / 非 JSON / 缺 method / method 非字符串 / args 不是对象
        assert_eq!(
            reply(zt_core_db_invoke(std::ptr::null()))["code"],
            json!("bad_request")
        );
        let bad_utf8 = CString::new(b"{\"method\":\"account_list\"}\xff".to_vec()).unwrap();
        assert_eq!(
            reply(zt_core_db_invoke(bad_utf8.as_ptr()))["code"],
            json!("bad_request")
        );
        assert_eq!(invoke("not json at all")["code"], json!("bad_request"));
        assert_eq!(invoke(r#"{"method":42}"#)["code"], json!("bad_request"));
        assert_eq!(invoke("{}")["code"], json!("bad_request"));
        assert_eq!(
            invoke(r#"{"method":"account_list","args":[]}"#)["code"],
            json!("bad_request"),
            "args 不是对象时在进库之前就被挡下"
        );

        // 3) 开一根内存连接：真实链路 + 未知方法 + 方法内部错误
        let memory = c(":memory:");
        assert_eq!(
            reply(crate::db::zt_core_db_open(memory.as_ptr()))["ok"],
            json!(true)
        );
        assert_eq!(
            invoke(r#"{"method":"account_list"}"#),
            json!({ "ok": true, "result": [] })
        );

        let foreign = invoke(r#"{"method":"playlist_create","args":{"userId":999,"name":"越权"}}"#);
        assert_eq!(foreign["ok"], json!(false), "{foreign}");
        assert_eq!(
            foreign["code"],
            json!("db"),
            "外键失败归到 db，不是 bad_request"
        );

        let unknown = invoke(r#"{"method":"nope"}"#);
        assert_eq!(unknown["code"], json!("bad_request"));
        assert!(
            unknown["error"].as_str().unwrap().contains("nope"),
            "{unknown}"
        );

        // 建一个真账号，验一条跨方法的链路（注册 → 登录 → 收藏 → 列表）
        let registered = invoke(
            r#"{"method":"account_create","args":{"email":"Ab@Ex.COM","password":"correct-horse-9","displayName":"小明","nowMs":5}}"#,
        );
        assert_eq!(registered["ok"], json!(true), "{registered}");
        let uid = registered["result"]["userId"].as_i64().unwrap();
        let authed = invoke(
            r#"{"method":"account_authenticate","args":{"email":"ab@ex.com","password":"correct-horse-9"}}"#,
        );
        assert_eq!(authed["result"]["email"], json!("ab@ex.com"), "{authed}");
        assert_eq!(authed["result"]["displayName"], json!("小明"));
        assert_eq!(
            invoke(&format!(
                r#"{{"method":"favorite_add","args":{{"userId":{uid},"trackUid":"ncm:9","meta":{{"title":"一首"}},"nowMs":6}}}}"#
            ))["ok"],
            json!(true)
        );
        let listed = invoke(&format!(
            r#"{{"method":"favorite_list","args":{{"userId":{uid}}}}}"#
        ));
        assert_eq!(listed["result"].as_array().unwrap().len(), 1, "{listed}");
        assert_eq!(listed["result"][0]["meta"]["title"], json!("一首"));

        // 4) 关掉连接后又回到 db_closed
        assert_eq!(reply(crate::db::zt_core_db_close())["ok"], json!(true));
        assert_eq!(
            invoke(r#"{"method":"account_list"}"#)["code"],
            json!("db_closed")
        );
    }

    /// 组一段 JSON、过一遍 C 字符串边界、解析回包并释放指针。
    fn invoke(request: &str) -> Value {
        reply(zt_core_db_invoke(c(request).as_ptr()))
    }

    fn c(text: &str) -> CString {
        CString::new(text).unwrap()
    }

    /// 解析一条 JSON 回包并释放指针。
    fn reply(ptr: *mut c_char) -> Value {
        assert!(!ptr.is_null(), "导出函数永远要回一个可解析的 JSON 串");
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        serde_json::from_str(&text)
            .unwrap_or_else(|error| panic!("ffi reply is not json ({error}): {text}"))
    }
}
