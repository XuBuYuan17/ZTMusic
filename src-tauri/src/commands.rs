//! 本地优先能力的 `invoke` 命令面（PR-E）。
//!
//! 分工是刻意的：命令只做三件事——取状态、调 `logic` 里的同名函数、把错误映射成
//! 字符串。判定与事务全部放在不依赖 Tauri 的 `logic` 模块里，这样单测不需要起
//! 应用、也不用伪造 `AppHandle`；命令本身薄到不值得单独测。
//!
//! 本地库打不开时应用照常启动（`LocalState::broken`），所有本地命令返回同一条明确
//! 错误，而不是 panic 或悄悄退化成内存库——后者会让收藏在重启后凭空消失，比报错更难解释。

use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use tauri::State;

use crate::db::{self, Db};
use crate::sources::{
    MultiSearch, NeteaseAuth, Registry, ResolvedStream, SourceError, SourceStatus, StreamRequest, TrackMeta,
    DEFAULT_SOURCE_BUDGET,
};

/// 取词链路的单源预算。四级最多 4 次取词再加 1 次候选搜索，所以这里比取流（4s）更紧，
/// 免得最坏情况卡在 4×4s 上——歌词不是首帧阻塞项，宁可早点降级成"暂无歌词"。
pub const LYRIC_BUDGET: Duration = Duration::from_millis(1500);

/// 应用内管理的本地状态。
pub struct LocalState {
    db: Option<Arc<Db>>,
    db_error: Option<String>,
    registry: Arc<Registry>,
    netease: Arc<NeteaseAuth>,
    user: Mutex<Option<i64>>,
    sync: Mutex<Option<crate::sync::SyncSession>>,
}

impl LocalState {
    pub fn ready(db: Arc<Db>, registry: Arc<Registry>, netease: Arc<NeteaseAuth>) -> Self {
        LocalState { db: Some(db), db_error: None, registry, netease, user: Mutex::new(None), sync: Mutex::new(None) }
    }

    pub fn broken(reason: String, registry: Arc<Registry>, netease: Arc<NeteaseAuth>) -> Self {
        LocalState { db: None, db_error: Some(reason), registry, netease, user: Mutex::new(None), sync: Mutex::new(None) }
    }

    fn set_sync_session(&self, token: Option<&str>, user_id: Option<&str>, base: Option<&str>) -> bool {
        let mut slot = self.sync.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
        match (token, user_id) {
            (Some(token), Some(user_id)) if !token.is_empty() && !user_id.is_empty() => {
                let base = base.filter(|value| !value.is_empty()).unwrap_or(crate::sync::DEFAULT_SYNC_BASE);
                *slot = Some(crate::sync::SyncSession { base: base.to_string(), token: token.to_string(), user_id: user_id.to_string() });
                true
            }
            _ => { *slot = None; false }
        }
    }

    fn sync_session(&self) -> Option<crate::sync::SyncSession> {
        self.sync.lock().unwrap_or_else(|poisoned| poisoned.into_inner()).clone()
    }

    pub fn netease_auth(&self) -> Arc<NeteaseAuth> {
        Arc::clone(&self.netease)
    }

    pub fn registry(&self) -> Arc<Registry> {
        Arc::clone(&self.registry)
    }

    fn db(&self) -> Result<Arc<Db>, String> {
        match self.db.as_ref() {
            Some(db) => Ok(Arc::clone(db)),
            None => Err(self.db_error.clone().unwrap_or_else(|| "local database is unavailable".to_string())),
        }
    }

    fn user_id(&self) -> Result<i64, String> {
        let slot = self.user.lock().unwrap_or_else(|poisoned| poisoned.into_inner());
        (*slot).ok_or_else(|| "no active local account".to_string())
    }

    fn set_user(&self, user_id: Option<i64>) {
        *self.user.lock().unwrap_or_else(|poisoned| poisoned.into_inner()) = user_id;
    }

    fn current_user(&self) -> Option<i64> {
        *self.user.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
    }
}

#[derive(Clone, Debug, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AccountView {
    pub id: i64,
    pub email: String,
    pub display_name: String,
    pub created_at: i64,
    pub updated_at: i64,
}

impl From<db::LocalUser> for AccountView {
    fn from(user: db::LocalUser) -> Self {
        AccountView { id: user.id, email: user.email, display_name: user.display_name, created_at: user.created_at, updated_at: user.updated_at }
    }
}

/// 歌词命中层级与逐环失败原因，压成前端好渲染的形状（枚举 → 字符串 + 序号）。
#[derive(Clone, Debug, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LyricDecision {
    pub payload: crate::sources::LyricPayload,
    pub origin: &'static str,
    /// 1..=4，越小越可信
    pub origin_rank: u8,
    pub offset_ms: i64,
    pub misses: Vec<LyricMissView>,
    /// 本次跨源命中是否写回了偏好表（被手动绑定挡住时为 false）
    pub remembered: bool,
}

#[derive(Clone, Debug, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LyricMissView {
    pub origin: &'static str,
    pub target: String,
    pub reason: String,
}

/// 出站日志的 payload 只记 `trackUid`。刻意不落整条曲目：这张表是给将来接同步用的
/// 变更日志，把标题艺人塞进去会让库随收藏数线性膨胀。
fn change_payload(track_uid: &str) -> String {
    format!("{{\"trackUid\":\"{track_uid}\"}}")
}

mod logic {
    use super::*;

    pub fn now_ms() -> i64 {
        SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_millis() as i64).unwrap_or(0)
    }

    fn favorite_meta(track: &TrackMeta) -> db::FavoriteMeta {
        db::FavoriteMeta {
            title: track.title.clone(),
            artist: track.artists.join(" / "),
            album: track.album.clone(),
            duration_ms: track.duration_ms,
            cover_url: track.cover_url.clone(),
        }
    }

    pub fn account_create(state: &LocalState, email: &str, password: &str, display_name: &str) -> Result<AccountView, String> {
        let db = state.db()?;
        let conn = db.conn();
        let created = db::create_user(&conn, email, password, display_name, now_ms()).map_err(|e| e.to_string())?;
        // 注册即切入本地会话：否则用户建完号做第一次收藏还得再登录一次
        state.set_user(Some(created));
        let view = db::list_users(&conn)
            .map_err(|e| e.to_string())?
            .into_iter()
            .find(|u| u.id == created)
            .ok_or_else(|| "account vanished right after creation".to_string())?;
        Ok(view.into())
    }

    pub fn account_login(state: &LocalState, email: &str, password: &str) -> Result<AccountView, String> {
        let db = state.db()?;
        let user = {
            let conn = db.conn();
            db::authenticate(&conn, email, password).map_err(|e| e.to_string())?
        };
        state.set_user(Some(user.id));
        Ok(user.into())
    }

    /// 会话指针必须指向真实存活的账号：账号可能在别处被删（或库被换过），
    /// 指针留着只会让后面的写入全部撞外键。
    pub fn account_current(state: &LocalState) -> Result<Option<AccountView>, String> {
        let Some(id) = state.current_user() else { return Ok(None) };
        let Ok(db) = state.db() else { return Ok(None) };
        let conn = db.conn();
        let found = db::list_users(&conn).map_err(|e| e.to_string())?.into_iter().find(|u| u.id == id);
        if found.is_none() {
            state.set_user(None);
        }
        Ok(found.map(AccountView::from))
    }

    pub fn account_logout(state: &LocalState) {
        state.set_user(None);
    }

    pub fn account_change_password(state: &LocalState, current: &str, next: &str) -> Result<(), String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let conn = db.conn();
        db::change_password(&conn, user, current, next, now_ms()).map_err(|e| e.to_string())
    }

    pub fn account_delete(state: &LocalState, password: &str) -> Result<bool, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let deleted = {
            let conn = db.conn();
            // 删号要证明知道当前口令：这一行后面挂着收藏、歌单和歌词绑定关系
            db::verify_password_for(&conn, user, password).map_err(|e| e.to_string())?;
            db::delete_user(&conn, user, now_ms()).map_err(|e| e.to_string())?
        };
        if deleted {
            state.set_user(None);
        }
        Ok(deleted)
    }

    pub fn favorites_list(state: &LocalState) -> Result<Vec<db::Favorite>, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let conn = db.conn();
        db::list_favorites(&conn, user).map_err(|e| e.to_string())
    }

    pub fn favorite_status(state: &LocalState, track_uid: &str) -> Result<bool, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let conn = db.conn();
        db::is_favorite(&conn, user, track_uid).map_err(|e| e.to_string())
    }

    /// 收藏与出站日志同事务写入：只成一半的话，将来接同步就会漏改动、
    /// 或者凭空多出一条对应的行已经不存在的变更。
    pub fn favorite_add(state: &LocalState, track: &TrackMeta) -> Result<(), String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let now = now_ms();
        let conn = db.conn();
        let tx = conn.unchecked_transaction().map_err(|e| e.to_string())?;
        db::add_favorite(&tx, user, &track.track_uid, &favorite_meta(track), now).map_err(|e| e.to_string())?;
        let row = favorite_row(&tx, user, &track.track_uid)?;
        db::enqueue(&tx, user, db::OutboxTarget::Favorites, row, db::OutboxOp::Upsert, &change_payload(&track.track_uid), now)
            .map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())
    }

    pub fn favorite_remove(state: &LocalState, track_uid: &str) -> Result<bool, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let now = now_ms();
        let conn = db.conn();
        let tx = conn.unchecked_transaction().map_err(|e| e.to_string())?;
        let row = favorite_row(&tx, user, track_uid).ok();
        let removed = db::remove_favorite(&tx, user, track_uid, now).map_err(|e| e.to_string())?;
        if removed {
            if let Some(row) = row {
                db::enqueue(&tx, user, db::OutboxTarget::Favorites, row, db::OutboxOp::Delete, &change_payload(track_uid), now)
                    .map_err(|e| e.to_string())?;
            }
        }
        tx.commit().map_err(|e| e.to_string())?;
        Ok(removed)
    }

    /// upsert 之后 `last_insert_rowid` 在命中冲突时不可靠，所以直接按键回查行号。
    fn favorite_row(tx: &rusqlite::Transaction<'_>, user: i64, track_uid: &str) -> Result<i64, String> {
        tx.query_row(
            "SELECT id FROM favorites WHERE user_id = ?1 AND track_uid = ?2",
            rusqlite::params![user, track_uid],
            |r| r.get::<_, i64>(0),
        )
        .map_err(|e| e.to_string())
    }

    pub fn playlist_create(state: &LocalState, name: &str) -> Result<i64, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let now = now_ms();
        let conn = db.conn();
        let tx = conn.unchecked_transaction().map_err(|e| e.to_string())?;
        let id = db::create_playlist(&tx, user, name, now).map_err(|e| e.to_string())?;
        db::enqueue(&tx, user, db::OutboxTarget::Playlists, id, db::OutboxOp::Upsert, &format!("{{\"id\":{id}}}"), now)
            .map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())?;
        Ok(id)
    }

    pub fn playlist_list(state: &LocalState) -> Result<Vec<db::Playlist>, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let conn = db.conn();
        db::list_playlists(&conn, user).map_err(|e| e.to_string())
    }

    pub fn playlist_tracks(state: &LocalState, playlist_id: i64) -> Result<Vec<db::PlaylistItem>, String> {
        let db = state.db()?;
        let conn = db.conn();
        db::list_playlist_tracks(&conn, playlist_id).map_err(|e| e.to_string())
    }

    pub fn playlist_add_tracks(state: &LocalState, playlist_id: i64, tracks: &[TrackMeta]) -> Result<usize, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let now = now_ms();
        let conn = db.conn();
        let tx = conn.unchecked_transaction().map_err(|e| e.to_string())?;
        for track in tracks {
            let row = db::add_playlist_track(&tx, playlist_id, &track.track_uid, None, &favorite_meta(track), now)
                .map_err(|e| e.to_string())?;
            let payload = serde_json::json!({"playlistId": playlist_id, "trackUid": track.track_uid}).to_string();
            db::enqueue(&tx, user, db::OutboxTarget::PlaylistTracks, row, db::OutboxOp::Upsert, &payload, now)
                .map_err(|e| e.to_string())?;
        }
        // 歌单自身的 updated_at 也要推进，否则列表排序停在旧值
        tx.execute("UPDATE playlists SET updated_at = ?2 WHERE id = ?1 AND deleted_at IS NULL", rusqlite::params![playlist_id, now])
            .map_err(|e| e.to_string())?;
        tx.commit().map_err(|e| e.to_string())?;
        Ok(tracks.len())
    }

    pub fn playlist_remove_track(state: &LocalState, playlist_id: i64, track_uid: &str) -> Result<bool, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let now = now_ms();
        let conn = db.conn();
        let tx = conn.unchecked_transaction().map_err(|e| e.to_string())?;
        let row = tx
            .query_row(
                "SELECT id FROM playlist_tracks WHERE playlist_id = ?1 AND track_uid = ?2",
                rusqlite::params![playlist_id, track_uid],
                |r| r.get::<_, i64>(0),
            )
            .ok();
        let removed = db::remove_playlist_track(&tx, playlist_id, track_uid, now).map_err(|e| e.to_string())?;
        if let (true, Some(row)) = (removed, row) {
            let payload = serde_json::json!({"playlistId": playlist_id, "trackUid": track_uid}).to_string();
            db::enqueue(&tx, user, db::OutboxTarget::PlaylistTracks, row, db::OutboxOp::Delete, &payload, now)
                .map_err(|e| e.to_string())?;
        }
        tx.commit().map_err(|e| e.to_string())?;
        Ok(removed)
    }

    pub fn playlist_rename(state: &LocalState, playlist_id: i64, name: &str) -> Result<bool, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let now = now_ms();
        let conn = db.conn();
        let renamed = db::rename_playlist(&conn, user, playlist_id, name, now).map_err(|e| e.to_string())?;
        if renamed {
            db::enqueue(&conn, user, db::OutboxTarget::Playlists, playlist_id, db::OutboxOp::Upsert, &format!("{{\"id\":{playlist_id}}}"), now)
                .map_err(|e| e.to_string())?;
        }
        Ok(renamed)
    }

    pub fn playlist_delete(state: &LocalState, playlist_id: i64) -> Result<bool, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let now = now_ms();
        let conn = db.conn();
        let deleted = db::delete_playlist(&conn, user, playlist_id, now).map_err(|e| e.to_string())?;
        if deleted {
            db::enqueue(&conn, user, db::OutboxTarget::Playlists, playlist_id, db::OutboxOp::Delete, &format!("{{\"id\":{playlist_id}}}"), now)
                .map_err(|e| e.to_string())?;
        }
        Ok(deleted)
    }

    pub fn sources_status(state: &LocalState) -> Vec<SourceStatus> {
        state.registry.status()
    }

    pub fn set_netease_token(state: &LocalState, token: Option<&str>) -> bool {
        state.netease.set_token(token);
        state.netease.token().is_some()
    }

    /// 搜索/取流不依赖本地库，所以库打不开也照样能问音源——把它们绑在本地状态上
    /// 只会让"曲库写坏了"表现成"整首歌都搜不到"。
    pub async fn search(state: &LocalState, keyword: &str, limit: u32) -> MultiSearch {
        state.registry.search_all(keyword, limit, DEFAULT_SOURCE_BUDGET).await
    }

    pub async fn stream(state: &LocalState, track: TrackMeta, quality: &str, allow_switch: bool) -> Result<ResolvedStream, SourceError> {
        let request = StreamRequest { track, quality: quality.to_string(), allow_switch };
        state.registry.resolve_stream_with_fallback(&request, DEFAULT_SOURCE_BUDGET).await
    }

    pub async fn lyric(state: &LocalState, track: &TrackMeta) -> Result<LyricDecision, SourceError> {
        let db = state.db().map_err(SourceError::Storage)?;
        let user = state.user_id().map_err(SourceError::Storage)?;
        let resolved = crate::lyrics_pref::LyricResolver::new(&db, &state.registry, LYRIC_BUDGET)
            .resolve(user, track)
            .await?;
        Ok(LyricDecision {
            payload: resolved.payload,
            origin: resolved.origin.as_str(),
            origin_rank: resolved.origin.rank(),
            offset_ms: resolved.offset_ms,
            misses: resolved
                .misses
                .into_iter()
                .map(|m| LyricMissView { origin: m.origin.as_str(), target: m.target, reason: m.reason })
                .collect(),
            remembered: resolved.remembered,
        })
    }

    /// 绑定一律经 `LyricResolver`，与查询走同一套写入路径（含 `is_manual` 语义）。
    pub fn bind_lyric(state: &LocalState, track_uid: &str, lyric_uid: &str, offset_ms: i64) -> Result<(), SourceError> {
        let db = state.db().map_err(SourceError::Storage)?;
        let user = state.user_id().map_err(SourceError::Storage)?;
        crate::lyrics_pref::LyricResolver::new(&db, &state.registry, LYRIC_BUDGET).bind(user, track_uid, lyric_uid, offset_ms, now_ms())
    }

    pub fn set_lyric_offset(state: &LocalState, track: &TrackMeta, offset_ms: i64) -> Result<(), SourceError> {
        let db = state.db().map_err(SourceError::Storage)?;
        let user = state.user_id().map_err(SourceError::Storage)?;
        crate::lyrics_pref::LyricResolver::new(&db, &state.registry, LYRIC_BUDGET).set_offset(user, track, offset_ms, now_ms())
    }

    pub fn unbind_lyric(state: &LocalState, track_uid: &str) -> Result<(), SourceError> {
        let db = state.db().map_err(SourceError::Storage)?;
        let user = state.user_id().map_err(SourceError::Storage)?;
        crate::lyrics_pref::LyricResolver::new(&db, &state.registry, LYRIC_BUDGET).unbind(user, track_uid, now_ms())
    }

    pub fn pending_changes(state: &LocalState) -> Result<i64, String> {
        let db = state.db()?;
        let user = state.user_id()?;
        let conn = db.conn();
        db::pending_count(&conn, user).map_err(|e| e.to_string())
    }
}

// ── 命令包装 ────────────────────────────────────────────────────

#[tauri::command]
pub fn account_create(state: State<'_, LocalState>, email: String, password: String, display_name: String) -> Result<AccountView, String> {
    logic::account_create(&state, &email, &password, &display_name)
}

#[tauri::command]
pub fn account_login(state: State<'_, LocalState>, email: String, password: String) -> Result<AccountView, String> {
    logic::account_login(&state, &email, &password)
}

#[tauri::command]
pub fn account_current(state: State<'_, LocalState>) -> Result<Option<AccountView>, String> {
    logic::account_current(&state)
}

#[tauri::command]
pub fn account_logout(state: State<'_, LocalState>) -> Result<(), String> {
    Ok(logic::account_logout(&state))
}

#[tauri::command]
pub fn account_change_password(state: State<'_, LocalState>, current: String, next: String) -> Result<(), String> {
    logic::account_change_password(&state, &current, &next)
}

#[tauri::command]
pub fn account_delete(state: State<'_, LocalState>, password: String) -> Result<bool, String> {
    logic::account_delete(&state, &password)
}

#[tauri::command]
pub fn favorites_list(state: State<'_, LocalState>) -> Result<Vec<db::Favorite>, String> {
    logic::favorites_list(&state)
}

#[tauri::command]
pub fn favorite_status(state: State<'_, LocalState>, track_uid: String) -> Result<bool, String> {
    logic::favorite_status(&state, &track_uid)
}

#[tauri::command]
pub fn favorite_add(state: State<'_, LocalState>, track: TrackMeta) -> Result<(), String> {
    logic::favorite_add(&state, &track)
}

#[tauri::command]
pub fn favorite_remove(state: State<'_, LocalState>, track_uid: String) -> Result<bool, String> {
    logic::favorite_remove(&state, &track_uid)
}

#[tauri::command]
pub fn playlist_create(state: State<'_, LocalState>, name: String) -> Result<i64, String> {
    logic::playlist_create(&state, &name)
}

#[tauri::command]
pub fn playlist_list(state: State<'_, LocalState>) -> Result<Vec<db::Playlist>, String> {
    logic::playlist_list(&state)
}

#[tauri::command]
pub fn playlist_tracks(state: State<'_, LocalState>, playlist_id: i64) -> Result<Vec<db::PlaylistItem>, String> {
    logic::playlist_tracks(&state, playlist_id)
}

#[tauri::command]
pub fn playlist_add_tracks(state: State<'_, LocalState>, playlist_id: i64, tracks: Vec<TrackMeta>) -> Result<usize, String> {
    logic::playlist_add_tracks(&state, playlist_id, &tracks)
}

#[tauri::command]
pub fn playlist_remove_track(state: State<'_, LocalState>, playlist_id: i64, track_uid: String) -> Result<bool, String> {
    logic::playlist_remove_track(&state, playlist_id, &track_uid)
}

#[tauri::command]
pub fn playlist_rename(state: State<'_, LocalState>, playlist_id: i64, name: String) -> Result<bool, String> {
    logic::playlist_rename(&state, playlist_id, &name)
}

#[tauri::command]
pub fn playlist_delete(state: State<'_, LocalState>, playlist_id: i64) -> Result<bool, String> {
    logic::playlist_delete(&state, playlist_id)
}

#[tauri::command]
pub fn sources_status(state: State<'_, LocalState>) -> Result<Vec<SourceStatus>, String> {
    Ok(logic::sources_status(&state))
}

/// 把前端已有的网易云登录态推进 Rust 侧。返回是否算已认证（token 合不合法在这里判）。
#[tauri::command]
pub fn source_set_token(state: State<'_, LocalState>, token: Option<String>) -> Result<bool, String> {
    Ok(logic::set_netease_token(&state, token.as_deref()))
}

#[tauri::command]
pub async fn source_search(state: State<'_, LocalState>, keyword: String, limit: u32) -> Result<MultiSearch, String> {
    Ok(logic::search(&state, &keyword, limit).await)
}

#[tauri::command]
pub async fn source_stream(
    state: State<'_, LocalState>,
    track: TrackMeta,
    quality: String,
    allow_switch: bool,
) -> Result<ResolvedStream, String> {
    logic::stream(&state, track, &quality, allow_switch).await.map_err(|e| e.to_string())
}

#[tauri::command]
pub async fn source_lyrics(state: State<'_, LocalState>, track: TrackMeta) -> Result<LyricDecision, String> {
    logic::lyric(&state, &track).await.map_err(|e| e.to_string())
}

#[tauri::command]
pub fn source_lyric_bind(state: State<'_, LocalState>, track_uid: String, lyric_uid: String, offset_ms: i64) -> Result<(), String> {
    logic::bind_lyric(&state, &track_uid, &lyric_uid, offset_ms).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn source_lyric_offset(state: State<'_, LocalState>, track: TrackMeta, offset_ms: i64) -> Result<(), String> {
    logic::set_lyric_offset(&state, &track, offset_ms).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn source_lyric_unbind(state: State<'_, LocalState>, track_uid: String) -> Result<(), String> {
    logic::unbind_lyric(&state, &track_uid).map_err(|e| e.to_string())
}

/// 待同步变更条数。当前是纯本地模式（不发任何请求），这个数只用来验证埋点确实写进去了。
#[tauri::command]
pub fn local_pending_changes(state: State<'_, LocalState>) -> Result<i64, String> {
    logic::pending_changes(&state)
}

/// 登录 ZT 账户后把会话交给 Rust 侧同步（仅内存保存，不落盘）。
/// 带上 email 时把同邮箱的本地曲库账号设为当前会话，这样重启后无需再存明文口令也能同步。
#[tauri::command]
pub fn sync_set_session(
    state: State<'_, LocalState>,
    token: Option<String>,
    user_id: Option<String>,
    base: Option<String>,
    email: Option<String>,
) -> bool {
    let active = state.set_sync_session(token.as_deref(), user_id.as_deref(), base.as_deref());
    if active {
        if let Some(email) = email.as_deref().map(|value| value.trim().to_lowercase()).filter(|value| !value.is_empty()) {
            if let Ok(db) = state.db() {
                let conn = db.conn();
                if let Ok(users) = db::list_users(&conn) {
                    if let Some(local) = users.into_iter().find(|user| user.email.eq_ignore_ascii_case(&email)) {
                        state.set_user(Some(local.id));
                    }
                }
            }
        }
    }
    active
}

#[tauri::command]
pub async fn sync_now(state: State<'_, LocalState>) -> Result<crate::sync::SyncSummary, String> {
    let session = state.sync_session().ok_or_else(|| "ZT account session is not configured".to_string())?;
    let db = state.db()?;
    let user = state.user_id()?;
    crate::sync::sync_now(&db, user, &session).await
}

#[tauri::command]
pub fn sync_status(state: State<'_, LocalState>) -> Result<serde_json::Value, String> {
    let pending = logic::pending_changes(&state).unwrap_or(0);
    let last_sync_at = match state.db() {
        Ok(db) => match state.user_id() {
            Ok(user) => crate::sync::local_status(&db, user).map(|(_, last)| last).unwrap_or(0),
            Err(_) => 0,
        },
        Err(_) => 0,
    };
    Ok(serde_json::json!({
        "configured": state.sync_session().is_some(),
        "pending": pending,
        "lastSyncAt": last_sync_at,
    }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sources::{LyricPayload, SourceKind};

    fn state() -> LocalState {
        LocalState::ready(
            Arc::new(Db::open_in_memory().unwrap()),
            Arc::new(Registry::new(Vec::new())),
            Arc::new(NeteaseAuth::default()),
        )
    }

    fn track(uid: &str) -> TrackMeta {
        TrackMeta {
            track_uid: uid.to_string(),
            source: SourceKind::Netease,
            source_id: uid.split(':').nth(1).unwrap_or_default().to_string(),
            title: "晴天".into(),
            artists: vec!["周杰伦".into()],
            album: "叶惠美".into(),
            duration_ms: 255_000,
            cover_url: "https://p/1.jpg".into(),
        }
    }

    #[test]
    fn library_writes_require_an_active_account() {
        let s = state();
        assert_eq!(logic::favorites_list(&s).unwrap_err(), "no active local account");
        assert_eq!(logic::favorite_add(&s, &track("ncm:1")).unwrap_err(), "no active local account");
        assert_eq!(logic::playlist_create(&s, "x").unwrap_err(), "no active local account");
        assert_eq!(logic::pending_changes(&s).unwrap_err(), "no active local account");
    }

    #[test]
    fn broken_database_reports_one_clear_error() {
        let s = LocalState::broken("disk gone".into(), Arc::new(Registry::new(Vec::new())), Arc::new(NeteaseAuth::default()));
        assert_eq!(logic::favorites_list(&s).unwrap_err(), "disk gone");
        // 没有会话指针时先回"没登录"而不是库错：报错顺序要符合用户实际卡住的那一步
        assert_eq!(logic::account_current(&s).unwrap(), None);
    }

    #[test]
    fn account_create_logs_in_and_logout_clears() {
        let s = state();
        let view = logic::account_create(&s, "A@X.com", "password-long", "小明").unwrap();
        assert_eq!(view.email, "a@x.com", "邮箱入库前归一化");
        assert_eq!(view.display_name, "小明");
        assert_eq!(logic::account_current(&s).unwrap().unwrap().id, view.id, "注册即登录本地会话");

        logic::account_logout(&s);
        assert_eq!(logic::account_current(&s).unwrap(), None);
        assert!(logic::account_login(&s, "a@x.com", "wrong password here").is_err());
        assert_eq!(logic::account_current(&s).unwrap(), None, "登录失败不该动会话");
        assert!(logic::account_login(&s, "A@X.COM", "password-long").is_ok());
        assert_eq!(logic::account_current(&s).unwrap().unwrap().id, view.id);
    }

    #[test]
    fn changing_password_takes_effect_immediately() {
        let s = state();
        logic::account_create(&s, "cp@x.com", "password-long", "").unwrap();
        logic::account_change_password(&s, "password-long", "brand-new-password").unwrap();
        logic::account_logout(&s);
        assert!(logic::account_login(&s, "cp@x.com", "password-long").is_err());
        assert!(logic::account_login(&s, "cp@x.com", "brand-new-password").is_ok());
    }

    #[test]
    fn deleting_account_requires_password_and_clears_session() {
        let s = state();
        logic::account_create(&s, "d@x.com", "password-long", "").unwrap();
        let err = logic::account_delete(&s, "not the password").unwrap_err();
        assert!(err.contains("wrong password"), "实际是 {err}");
        assert!(logic::account_delete(&s, "password-long").unwrap());
        assert_eq!(logic::account_current(&s).unwrap(), None);
        assert_eq!(logic::favorites_list(&s).unwrap_err(), "no active local account");
    }

    #[test]
    fn stale_session_pointer_self_heals() {
        let s = state();
        let user = logic::account_create(&s, "s@x.com", "password-long", "").unwrap();
        // 账号在别处被删（直接操作库），会话指针不能继续指向一条不存在的行
        {
            // `s.db().unwrap().conn()` 会把锁守卫借给一个已经出作用域的临时 Arc
            let db = s.db().unwrap();
            let conn = db.conn();
            db::delete_user(&conn, user.id, 99).unwrap();
        }
        assert_eq!(logic::account_current(&s).unwrap(), None);
        assert_eq!(logic::favorites_list(&s).unwrap_err(), "no active local account");
    }

    #[test]
    fn favorites_are_upserted_and_logged() {
        let s = state();
        logic::account_create(&s, "f@x.com", "password-long", "").unwrap();
        logic::favorite_add(&s, &track("ncm:1")).unwrap();
        logic::favorite_add(&s, &track("ncm:1")).unwrap(); // 重复收藏走 upsert，不该报错
        logic::favorite_add(&s, &track("ncm:2")).unwrap();
        assert_eq!(logic::favorites_list(&s).unwrap().len(), 2);
        assert!(logic::favorite_status(&s, "ncm:1").unwrap());
        assert!(!logic::favorite_status(&s, "ncm:404").unwrap());
        assert_eq!(logic::pending_changes(&s).unwrap(), 3, "出站日志按改动次数记，不按存活条数");

        assert!(logic::favorite_remove(&s, "ncm:1").unwrap());
        assert!(!logic::favorite_remove(&s, "ncm:1").unwrap(), "重复删除返回 false 且不再记变更");
        assert_eq!(logic::pending_changes(&s).unwrap(), 4);
        assert_eq!(logic::favorites_list(&s).unwrap().len(), 1);
    }

    #[test]
    fn multiple_artists_survive_the_favorite_row() {
        // FavoriteMeta 只有一个 artist 字段，多艺人必须拼起来，否则列表里只剩第一个
        let s = state();
        logic::account_create(&s, "m@x.com", "password-long", "").unwrap();
        let mut song = track("ncm:1");
        song.artists = vec!["周杰伦".into(), "费玉清".into()];
        logic::favorite_add(&s, &song).unwrap();
        assert_eq!(logic::favorites_list(&s).unwrap()[0].meta.artist, "周杰伦 / 费玉清");
    }

    #[test]
    fn playlist_round_trip_records_every_change() {
        let s = state();
        logic::account_create(&s, "p@x.com", "password-long", "").unwrap();
        let id = logic::playlist_create(&s, "通勤").unwrap();
        assert_eq!(logic::playlist_list(&s).unwrap().len(), 1);

        assert_eq!(logic::playlist_add_tracks(&s, id, &[track("ncm:1"), track("qq:2")]).unwrap(), 2);
        let items = logic::playlist_tracks(&s, id).unwrap();
        assert_eq!(items.iter().map(|i| i.track_uid.as_str()).collect::<Vec<_>>(), vec!["ncm:1", "qq:2"], "顺序按加入顺序");
        assert_eq!(items[0].meta.title, "晴天");

        assert!(logic::playlist_remove_track(&s, id, "ncm:1").unwrap());
        assert_eq!(logic::playlist_tracks(&s, id).unwrap().len(), 1);
        assert!(logic::playlist_rename(&s, id, "改名").unwrap());
        assert_eq!(logic::playlist_list(&s).unwrap()[0].name, "改名");
        assert!(logic::playlist_delete(&s, id).unwrap());
        assert!(logic::playlist_list(&s).unwrap().is_empty());
        // 建单 1 + 加两首 2 + 删一首 1 + 改名 1 + 删单 1
        assert_eq!(logic::pending_changes(&s).unwrap(), 6);
    }

    #[test]
    fn search_and_stream_do_not_need_the_local_library() {
        // 没注册任何音源：该回"没有结果/没有这个源"，而不是"库坏了"
        let s = LocalState::broken("disk gone".into(), Arc::new(Registry::new(Vec::new())), Arc::new(NeteaseAuth::default()));
        let runtime = tokio::runtime::Builder::new_current_thread().enable_all().build().unwrap();
        assert_eq!(runtime.block_on(logic::search(&s, "晴天", 10)).outcomes.len(), 0);
        assert_eq!(
            runtime.block_on(logic::stream(&s, track("ncm:1"), "exhigh", false)).unwrap_err(),
            SourceError::Unsupported("source not registered")
        );
    }

    #[test]
    fn token_seeding_reports_authentication_state() {
        let s = state();
        assert!(!logic::set_netease_token(&s, Some("  ")), "空白串不算登录");
        assert!(logic::set_netease_token(&s, Some("real-token")));
        assert_eq!(s.netease_auth().token().as_deref(), Some("real-token"));
        // 含控制符的串会被 NeteaseAuth 挡下（拼 header 会 panic），这里必须如实回 false
        assert!(!logic::set_netease_token(&s, Some("bad\r\ntoken")));
        assert_eq!(s.netease_auth().token(), None);
    }

    #[test]
    fn lyric_decision_flattens_the_enum_for_the_ui() {
        let decision = LyricDecision {
            payload: LyricPayload { track_uid: "qq:9".into(), lrc: "[00:01.00]x".into(), translation: None, source_kind: "qq".into() },
            origin: "cross-source",
            origin_rank: 4,
            offset_ms: -300,
            misses: vec![LyricMissView { origin: "native", target: "ncm:1".into(), reason: "empty lyric body".into() }],
            remembered: true,
        };
        let json = serde_json::to_value(&decision).unwrap();
        assert_eq!(json["originRank"], 4);
        assert_eq!(json["origin"], "cross-source");
        assert_eq!(json["payload"]["trackUid"], "qq:9");
        assert_eq!(json["offsetMs"], -300);
        assert_eq!(json["misses"][0]["origin"], "native");
        assert_eq!(json["remembered"], true);
    }

    #[test]
    fn lyric_commands_report_storage_without_account() {
        let s = state();
        let err = logic::bind_lyric(&s, "ncm:1", "qq:2", 0).unwrap_err();
        assert_eq!(err, SourceError::Storage("no active local account".to_string()));
        assert!(matches!(logic::unbind_lyric(&s, "ncm:1"), Err(SourceError::Storage(_))));
    }
}
