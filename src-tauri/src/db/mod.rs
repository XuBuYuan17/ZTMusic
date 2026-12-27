//! 本地优先的 SQLite 底座：账号、跨音源收藏/歌单、歌词匹配偏好、变更出站队列。
//!
//! 与前端 `src/lib/db/`（SQLocal + IndexedDB 的 API 响应缓存）是两套独立存储，
//! 互不写入：这里只放"用户自己的数据"。

mod accounts;
mod library;
mod outbox;
mod prefs;
mod schema;
mod track_uid;

pub use accounts::{authenticate, change_password, create_user, delete_user, list_users, verify_password_for, AccountError, LocalUser};
pub use library::{
    add_favorite, add_playlist_track, create_playlist, delete_playlist, is_favorite, list_favorite_uids, list_favorites,
    list_playlist_tracks, list_playlists, remove_favorite, remove_playlist_track, rename_playlist, reorder_playlist_tracks,
    Favorite, FavoriteMeta, Playlist, PlaylistItem,
};
pub use outbox::{enqueue, mark_sent, peek_pending, pending_count, OutboxEntry, OutboxOp, OutboxTarget};
pub use prefs::{get_lyric_pref, remember_auto_pref, set_lyric_pref, LyricPref};
pub use schema::SCHEMA_VERSION;
pub use track_uid::{build_track_uid, parse_track_uid, TrackSource};

use rusqlite::{Connection, Result as SqlResult};
use std::path::Path;
use std::sync::{Mutex, MutexGuard};

const BUSY_TIMEOUT_MS: u64 = 5000;

/// 包一层 Mutex：Tauri 命令按 `&State<Db>` 并发调用，rusqlite 的 Connection 不是 Sync。
pub struct Db {
    conn: Mutex<Connection>,
}

impl Db {
    pub fn open(path: impl AsRef<Path>) -> SqlResult<Db> {
        let conn = Connection::open(path)?;
        Self::init(conn)
    }

    pub fn open_in_memory() -> SqlResult<Db> {
        let conn = Connection::open_in_memory()?;
        Self::init(conn)
    }

    fn init(conn: Connection) -> SqlResult<Db> {
        configure(&conn)?;
        schema::migrate(&conn)?;
        Ok(Db { conn: Mutex::new(conn) })
    }

    pub fn conn(&self) -> MutexGuard<'_, Connection> {
        // 只有持锁线程 panic 才会毒化 Mutex；SQLite 连接本身没有跨调用的不变量，
        // 取回内部值继续用比抛错更安全。
        self.conn.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
    }
}

/// 建好 schema 的内存库，供各子模块测试复用（直接 open_in_memory 会没有表）。
#[cfg(test)]
pub(crate) fn test_conn() -> SqlResult<Connection> {
    let conn = Connection::open_in_memory()?;
    configure(&conn)?;
    schema::migrate(&conn)?;
    Ok(conn)
}

fn configure(conn: &Connection) -> SqlResult<()> {
    // 内存库上 journal_mode 会回退为 MEMORY，不报错，测试因此可走同一条路径。
    conn.pragma_update(None, "journal_mode", "WAL")?;
    conn.pragma_update(None, "synchronous", "NORMAL")?;
    conn.pragma_update(None, "foreign_keys", "ON")?;
    conn.busy_timeout(std::time::Duration::from_millis(BUSY_TIMEOUT_MS))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn foreign_keys_are_enforced() {
        let db = Db::open_in_memory().unwrap();
        let conn = db.conn();
        // 开启外键后，指向不存在用户的收藏必须写入失败
        let err = add_favorite(
            &conn,
            999,
            &build_track_uid(TrackSource::Netease, "1"),
            &FavoriteMeta { title: "t".into(), artist: "a".into(), album: String::new(), duration_ms: 1000, cover_url: String::new() },
            1,
        );
        assert!(err.is_err(), "foreign_keys=ON must reject an orphan favorite row");
    }

    #[test]
    fn schema_is_idempotent_and_versioned() {
        let db = Db::open_in_memory().unwrap();
        let conn = db.conn();
        schema::migrate(&conn).expect("second migrate must be a no-op");
        let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0)).unwrap();
        assert_eq!(version, SCHEMA_VERSION);
    }
}
