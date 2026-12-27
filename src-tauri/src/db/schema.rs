//! 建表与版本化迁移。用 `PRAGMA user_version` 做单调整序版本，
//! 每个版本一个事务，失败即整体回滚，不留半成品 schema。

use rusqlite::{Connection, Result as SqlResult};

pub const SCHEMA_VERSION: i64 = 3;

/// 逐级往前推。`user_version` 只增不减，所以旧库升上来会依次补齐缺的版本，
/// 已经到 2 的库直接返回。
pub fn migrate(conn: &Connection) -> SqlResult<()> {
    let version: i64 = conn.query_row("PRAGMA user_version", [], |row| row.get(0))?;
    if version >= SCHEMA_VERSION {
        return Ok(());
    }
    if version == 0 {
        apply_step(conn, V1, 1)?;
    }
    if version < 2 {
        apply_step(conn, V2, 2)?;
    }
    if version < 3 {
        apply_step(conn, V3, 3)?;
    }
    Ok(())
}

/// 每个版本一个事务：要么整段生效并推进 `user_version`，要么整体回滚，
/// 不留"表建了但版本号没动"的半成品。
fn apply_step(conn: &Connection, sql: &str, to_version: i64) -> SqlResult<()> {
    let tx = conn.unchecked_transaction()?;
    tx.execute_batch(sql)?;
    tx.pragma_update(None, "user_version", to_version)?;
    tx.commit()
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

/// v2：歌词偏好要能区分「用户手动指定」与「引擎自动记下的跨源命中」——两者都存在
/// 同一条 `(user_id, track_uid)` 记录里，靠 `is_manual` 分级（手动永远压过自动）。
/// `ADD COLUMN … NOT NULL DEFAULT 0` 在 SQLite 里是纯元数据操作，不重写既有行，
/// 所以老用户升级不产生一次性写放大。
const V2: &str = r#"
ALTER TABLE lyric_match_prefs ADD COLUMN is_manual INTEGER NOT NULL DEFAULT 0;
"#;

/// v3：阶段 2 同步需要的远端歌单 id 映射与每集合增量游标。
const V3: &str = r#"
ALTER TABLE playlists ADD COLUMN remote_id TEXT NOT NULL DEFAULT '';
CREATE TABLE IF NOT EXISTS sync_state (
  user_id      INTEGER NOT NULL REFERENCES local_users(id) ON DELETE CASCADE,
  entity       TEXT    NOT NULL,
  cursor       TEXT    NOT NULL DEFAULT '',
  last_sync_at INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, entity)
);
"#;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn v1_creates_all_core_tables() {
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
            "sync_state",
        ];
        want.sort();
        assert_eq!(got, want);
    }

    #[test]
    fn v2_adds_the_manual_flag_and_keeps_existing_rows() {
        // 手搭一个 v1 库（版本号停在 1），再让它升上来，验的是真迁移路径而不是新建路径
        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(V1).unwrap();
        conn.pragma_update(None, "user_version", 1).unwrap();
        // rusqlite 0.32 起 `foreign_keys` 默认就是 ON，所以先要有父行
        conn.execute(
            "INSERT INTO local_users (id, email, password_hash, created_at, updated_at) VALUES (1, 'm@x.com', 'x', 1, 1)",
            [],
        )
        .unwrap();
        conn.execute(
            "INSERT INTO lyric_match_prefs (user_id, track_uid, source_kind, binding_id, offset_ms, updated_at)
             VALUES (1, 'ncm:1', 'qq', 'qq:7', -900, 5)",
            [],
        )
        .unwrap();

        migrate(&conn).unwrap();

        let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0)).unwrap();
        assert_eq!(version, SCHEMA_VERSION);
        let (is_manual, offset, binding): (i64, i64, String) = conn
            .query_row("SELECT is_manual, offset_ms, binding_id FROM lyric_match_prefs WHERE track_uid = 'ncm:1'", [], |r| {
                Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)?, r.get::<_, String>(2)?))
            })
            .unwrap();
        assert_eq!((is_manual, offset, binding.as_str()), (0, -900, "qq:7"), "旧行必须补 0 而不是丢掉");

        // 再跑一次必须幂等：ALTER 重复执行会报 duplicate column，说明版本判断真的挡住了
        migrate(&conn).unwrap();
    }

    #[test]
    fn a_failing_step_does_not_bump_the_version() {
        // user_version=1 但 lyric_match_prefs 不见了：v2 的 ALTER 必然失败。
        // 版本号必须停在 1——推进了下次开机就以为"升过了"，库永远修不好。
        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(V1).unwrap();
        conn.pragma_update(None, "user_version", 1).unwrap();
        conn.execute_batch("DROP TABLE lyric_match_prefs;").unwrap();

        assert!(migrate(&conn).is_err(), "ALTER 打不存在的表必须报错，不能被吞掉");
        let version: i64 = conn.query_row("PRAGMA user_version", [], |r| r.get(0)).unwrap();
        assert_eq!(version, 1, "失败的事务不能推进版本号");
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
