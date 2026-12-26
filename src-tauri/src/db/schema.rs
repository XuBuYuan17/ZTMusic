//! 建表与版本化迁移。用 `PRAGMA user_version` 做单调整序版本，
//! 每个版本一个事务，失败即整体回滚，不留半成品 schema。

use rusqlite::{Connection, Result as SqlResult};

pub const SCHEMA_VERSION: i64 = 1;

pub fn migrate(conn: &Connection) -> SqlResult<()> {
    let version: i64 = conn.query_row("PRAGMA user_version", [], |row| row.get(0))?;
    if version >= SCHEMA_VERSION {
        return Ok(());
    }
    if version == 0 {
        let tx = conn.unchecked_transaction()?;
        tx.execute_batch(V1)?;
        tx.pragma_update(None, "user_version", SCHEMA_VERSION)?;
        tx.commit()?;
    }
    Ok(())
}

/// 时间戳统一为 INTEGER 毫秒（排序、比较、体积都优于 ISO 文本，且无时区歧义）。
/// `deleted_at IS NULL` 表示存活；软删除与 UNIQUE 并存意味着"删了再加"必须走 upsert。
const V1: &str = r#"
CREATE TABLE IF NOT EXISTS local_users (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  email         TEXT    NOT NULL UNIQUE COLLATE NOCASE,
  display_name  TEXT    NOT NULL DEFAULT '',
  password_hash TEXT    NOT NULL,
  prefs_json    TEXT    NOT NULL DEFAULT '{}',
  created_at    INTEGER NOT NULL,
  updated_at    INTEGER NOT NULL,
  deleted_at    INTEGER
);

CREATE TABLE IF NOT EXISTS favorites (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id     INTEGER NOT NULL REFERENCES local_users(id) ON DELETE CASCADE,
  track_uid   TEXT    NOT NULL,
  title       TEXT    NOT NULL DEFAULT '',
  artist      TEXT    NOT NULL DEFAULT '',
  album       TEXT    NOT NULL DEFAULT '',
  duration_ms INTEGER NOT NULL DEFAULT 0,
  cover_url   TEXT    NOT NULL DEFAULT '',
  meta_json   TEXT    NOT NULL DEFAULT '{}',
  added_at    INTEGER NOT NULL,
  updated_at  INTEGER NOT NULL,
  deleted_at  INTEGER,
  UNIQUE (user_id, track_uid)
);
CREATE INDEX IF NOT EXISTS idx_favorites_alive
  ON favorites (user_id, deleted_at, added_at);

CREATE TABLE IF NOT EXISTS playlists (
  id         INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id    INTEGER NOT NULL REFERENCES local_users(id) ON DELETE CASCADE,
  name       TEXT    NOT NULL,
  note       TEXT    NOT NULL DEFAULT '',
  cover_url  TEXT    NOT NULL DEFAULT '',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  deleted_at INTEGER
);
CREATE INDEX IF NOT EXISTS idx_playlists_alive
  ON playlists (user_id, deleted_at);

CREATE TABLE IF NOT EXISTS playlist_tracks (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
  track_uid   TEXT    NOT NULL,
  position    INTEGER NOT NULL DEFAULT 0,
  meta_json   TEXT    NOT NULL DEFAULT '{}',
  added_at    INTEGER NOT NULL,
  updated_at  INTEGER NOT NULL,
  deleted_at  INTEGER,
  UNIQUE (playlist_id, track_uid)
);
CREATE INDEX IF NOT EXISTS idx_playlist_tracks_order
  ON playlist_tracks (playlist_id, deleted_at, position);

CREATE TABLE IF NOT EXISTS lyric_match_prefs (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id     INTEGER NOT NULL REFERENCES local_users(id) ON DELETE CASCADE,
  track_uid   TEXT    NOT NULL,
  source_kind TEXT    NOT NULL DEFAULT '',
  binding_id  TEXT    NOT NULL DEFAULT '',
  offset_ms   INTEGER NOT NULL DEFAULT 0,
  updated_at  INTEGER NOT NULL,
  UNIQUE (user_id, track_uid)
);

-- 只追加。sent_at 恒为 NULL（LocalOnlyTransport 不发任何请求），
-- 将来接同步时它就是现成的变更日志。
CREATE TABLE IF NOT EXISTS sync_outbox (
  id         INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id    INTEGER NOT NULL REFERENCES local_users(id) ON DELETE CASCADE,
  entity     TEXT    NOT NULL,
  entity_id  INTEGER NOT NULL,
  op         TEXT    NOT NULL,
  payload    TEXT    NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL,
  sent_at    INTEGER
);
CREATE INDEX IF NOT EXISTS idx_outbox_pending
  ON sync_outbox (user_id, sent_at);
"#;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn v1_creates_all_six_tables() {
        let conn = Connection::open_in_memory().unwrap();
        migrate(&conn).unwrap();
        let names: Vec<String> = conn
            .prepare("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
            .unwrap()
            .query_map([], |r| r.get(0))
            .unwrap()
            .collect::<Result<_, _>>()
            .unwrap();
        // 两边都排序再比，免得断言本身依赖手写顺序（上一轮就是这么错的）
        let mut got = names;
        got.sort();
        let mut want = vec![
            "favorites",
            "local_users",
            "lyric_match_prefs",
            "playlist_tracks",
            "playlists",
            "sync_outbox",
        ];
        want.sort();
        assert_eq!(got, want);
    }

    #[test]
    fn migrate_twice_does_not_recreate() {
        let conn = Connection::open_in_memory().unwrap();
        migrate(&conn).unwrap();
        migrate(&conn).unwrap();
        let indexes: i64 = conn
            .query_row("SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name LIKE 'idx_%'", [], |r| r.get(0))
            .unwrap();
        assert_eq!(indexes, 4, "index set must not duplicate on re-run");
    }
}
