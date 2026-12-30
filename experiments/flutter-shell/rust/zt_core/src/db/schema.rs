//! 建表与版本化迁移。用 `PRAGMA user_version` 做单调整序版本，
//! 每个版本一个事务，失败即整体回滚，不留半成品 schema。
//!
//! 本文件是 `src-tauri/src/db/schema.rs` 的逐字搬迁（含原版单元测试）：表名、列名、
//! 默认值、索引、触发器与 `SCHEMA_VERSION = 4` 都保持不动，将来接 library/accounts/outbox
//! 时才能直接对着同一份 schema 写。改动需同步回原仓库，不要在这里单飞。

use rusqlite::{Connection, Result as SqlResult};

pub const SCHEMA_VERSION: i64 = 4;

/// 逐级往前推。`user_version` 只增不减，所以旧库升上来会依次补齐缺的版本，
/// 已经到最新版本的库直接返回。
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
    if version < 4 {
        apply_step(conn, V4, 4)?;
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
///
/// 比原版多一个 `pub(crate)`：`db.rs` 的测试要手搭一个停在 v1 的库来验逐级升级路径。
pub(crate) const V1: &str = r#"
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

/// v4：显式键模型列 + 源版本隔离（兼容现有 `track_uid = "{source}:{id}"` 单键）。
///
/// - `favorites` / `playlist_tracks` 增加 `source_kind`（从 track_uid 前缀回填）与
///   `source_version`（默认 1，供将来源接口升级时区分缓存/快照）；
/// - `lyric_match_prefs` 原本的 `source_kind` 表示歌词绑定来源，保持不变，只补 `source_version`；
/// - 触发器让所有旧写入路径（只写 track_uid 的 SQL）自动补齐 `source_kind`，无需改调用方。
const V4: &str = r#"
ALTER TABLE favorites ADD COLUMN source_kind TEXT NOT NULL DEFAULT '';
ALTER TABLE favorites ADD COLUMN source_version INTEGER NOT NULL DEFAULT 1;
ALTER TABLE playlist_tracks ADD COLUMN source_kind TEXT NOT NULL DEFAULT '';
ALTER TABLE playlist_tracks ADD COLUMN source_version INTEGER NOT NULL DEFAULT 1;
ALTER TABLE lyric_match_prefs ADD COLUMN source_version INTEGER NOT NULL DEFAULT 1;

UPDATE favorites SET source_kind = CASE WHEN instr(track_uid, ':') > 1 THEN substr(track_uid, 1, instr(track_uid, ':') - 1) ELSE '' END WHERE source_kind = '';
UPDATE playlist_tracks SET source_kind = CASE WHEN instr(track_uid, ':') > 1 THEN substr(track_uid, 1, instr(track_uid, ':') - 1) ELSE '' END WHERE source_kind = '';

CREATE INDEX IF NOT EXISTS idx_favorites_user_source ON favorites (user_id, source_kind, deleted_at);
CREATE INDEX IF NOT EXISTS idx_playlist_tracks_source ON playlist_tracks (source_kind, playlist_id, deleted_at);

CREATE TRIGGER IF NOT EXISTS trg_favorites_source_kind_insert
AFTER INSERT ON favorites
WHEN NEW.source_kind = '' AND instr(NEW.track_uid, ':') > 1
BEGIN
  UPDATE favorites SET source_kind = substr(NEW.track_uid, 1, instr(NEW.track_uid, ':') - 1) WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_favorites_source_kind_update
AFTER UPDATE OF track_uid ON favorites
WHEN NEW.source_kind != CASE WHEN instr(NEW.track_uid, ':') > 1 THEN substr(NEW.track_uid, 1, instr(NEW.track_uid, ':') - 1) ELSE '' END
BEGIN
  UPDATE favorites SET source_kind = CASE WHEN instr(NEW.track_uid, ':') > 1 THEN substr(NEW.track_uid, 1, instr(NEW.track_uid, ':') - 1) ELSE '' END WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_playlist_tracks_source_kind_insert
AFTER INSERT ON playlist_tracks
WHEN NEW.source_kind = '' AND instr(NEW.track_uid, ':') > 1
BEGIN
  UPDATE playlist_tracks SET source_kind = substr(NEW.track_uid, 1, instr(NEW.track_uid, ':') - 1) WHERE id = NEW.id;
END;

CREATE TRIGGER IF NOT EXISTS trg_playlist_tracks_source_kind_update
AFTER UPDATE OF track_uid ON playlist_tracks
WHEN NEW.source_kind != CASE WHEN instr(NEW.track_uid, ':') > 1 THEN substr(NEW.track_uid, 1, instr(NEW.track_uid, ':') - 1) ELSE '' END
BEGIN
  UPDATE playlist_tracks SET source_kind = CASE WHEN instr(NEW.track_uid, ':') > 1 THEN substr(NEW.track_uid, 1, instr(NEW.track_uid, ':') - 1) ELSE '' END WHERE id = NEW.id;
END;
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

        let version: i64 = conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(version, SCHEMA_VERSION);
        let (is_manual, offset, binding): (i64, i64, String) = conn
            .query_row("SELECT is_manual, offset_ms, binding_id FROM lyric_match_prefs WHERE track_uid = 'ncm:1'", [], |r| {
                Ok((r.get::<_, i64>(0)?, r.get::<_, i64>(1)?, r.get::<_, String>(2)?))
            })
            .unwrap();
        assert_eq!(
            (is_manual, offset, binding.as_str()),
            (0, -900, "qq:7"),
            "旧行必须补 0 而不是丢掉"
        );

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

        assert!(
            migrate(&conn).is_err(),
            "ALTER 打不存在的表必须报错，不能被吞掉"
        );
        let version: i64 = conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(version, 1, "失败的事务不能推进版本号");
    }

    #[test]
    fn migrate_twice_does_not_recreate() {
        let conn = Connection::open_in_memory().unwrap();
        migrate(&conn).unwrap();
        migrate(&conn).unwrap();
        let indexes: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name LIKE 'idx_%'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(indexes, 6, "index set must not duplicate on re-run");
    }

    #[test]
    fn v4_backfills_source_columns_and_is_idempotent() {
        let conn = Connection::open_in_memory().unwrap();
        conn.execute_batch(V1).unwrap();
        conn.execute_batch(V2).unwrap();
        conn.execute_batch(V3).unwrap();
        conn.pragma_update(None, "user_version", 3).unwrap();
        conn.execute(
            "INSERT INTO local_users (id, email, password_hash, created_at, updated_at) VALUES (1, 'v4@x.com', 'x', 1, 1)",
            [],
        )
        .unwrap();
        conn.execute(
            "INSERT INTO playlists (id, user_id, name, created_at, updated_at) VALUES (1, 1, 'p', 1, 1)",
            [],
        )
        .unwrap();
        conn.execute(
            "INSERT INTO favorites (user_id, track_uid, title, added_at, updated_at)
             VALUES (1, 'ncm:42', 'a', 1, 1), (1, 'qq:42', 'b', 1, 1)",
            [],
        )
        .unwrap();
        conn.execute(
            "INSERT INTO playlist_tracks (playlist_id, track_uid, added_at, updated_at) VALUES (1, 'bili:BV1abc', 1, 1)",
            [],
        )
        .unwrap();
        conn.execute(
            "INSERT INTO lyric_match_prefs (user_id, track_uid, source_kind, binding_id, offset_ms, updated_at)
             VALUES (1, 'ncm:42', 'qq', 'qq:1', 0, 1)",
            [],
        )
        .unwrap();

        migrate(&conn).unwrap();
        let version: i64 = conn
            .query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap();
        assert_eq!(version, SCHEMA_VERSION);

        let mut favorites: Vec<(String, String, i64)> = conn
            .prepare(
                "SELECT track_uid, source_kind, source_version FROM favorites ORDER BY track_uid",
            )
            .unwrap()
            .query_map([], |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)))
            .unwrap()
            .collect::<Result<_, _>>()
            .unwrap();
        favorites.sort();
        assert_eq!(
            favorites,
            vec![
                ("ncm:42".to_string(), "ncm".to_string(), 1),
                ("qq:42".to_string(), "qq".to_string(), 1),
            ],
            "favorites source_kind backfilled from track_uid prefix"
        );

        let (source_kind, source_version): (String, i64) = conn
            .query_row("SELECT source_kind, source_version FROM playlist_tracks WHERE track_uid = 'bili:BV1abc'", [], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .unwrap();
        assert_eq!((source_kind.as_str(), source_version), ("bili", 1));

        let (lyric_source_kind, lyric_version): (String, i64) = conn
            .query_row("SELECT source_kind, source_version FROM lyric_match_prefs WHERE track_uid = 'ncm:42'", [], |r| {
                Ok((r.get(0)?, r.get(1)?))
            })
            .unwrap();
        assert_eq!(
            (lyric_source_kind.as_str(), lyric_version),
            ("qq", 1),
            "existing lyric binding source_kind meaning is preserved"
        );

        // 旧写入路径（只写 track_uid）经触发器自动补齐 source_kind
        conn.execute(
            "INSERT INTO favorites (user_id, track_uid, title, added_at, updated_at) VALUES (1, 'local:abc', 'c', 1, 1)",
            [],
        )
        .unwrap();
        let trigger_kind: String = conn
            .query_row(
                "SELECT source_kind FROM favorites WHERE track_uid = 'local:abc'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(
            trigger_kind, "local",
            "insert trigger fills source_kind for legacy writers"
        );

        conn.execute(
            "UPDATE favorites SET track_uid = 'webdav:xyz' WHERE track_uid = 'local:abc'",
            [],
        )
        .unwrap();
        let updated_kind: String = conn
            .query_row(
                "SELECT source_kind FROM favorites WHERE track_uid = 'webdav:xyz'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(
            updated_kind, "webdav",
            "update trigger keeps source_kind in sync"
        );

        migrate(&conn).unwrap();
        let count: i64 = conn
            .query_row("SELECT COUNT(*) FROM favorites", [], |r| r.get(0))
            .unwrap();
        assert_eq!(count, 3, "second migrate is a no-op");
    }

    #[test]
    fn cross_source_same_id_rows_stay_isolated() {
        let conn = Connection::open_in_memory().unwrap();
        migrate(&conn).unwrap();
        conn.execute(
            "INSERT INTO local_users (id, email, password_hash, created_at, updated_at) VALUES (1, 'iso@x.com', 'x', 1, 1)",
            [],
        )
        .unwrap();
        conn.execute(
            "INSERT INTO playlists (id, user_id, name, created_at, updated_at) VALUES (1, 1, 'p', 1, 1)",
            [],
        )
        .unwrap();
        for uid in ["ncm:42", "qq:42", "bili:42"] {
            conn.execute(
                "INSERT INTO favorites (user_id, track_uid, title, added_at, updated_at) VALUES (1, ?1, ?1, 1, 1)",
                rusqlite::params![uid],
            )
            .unwrap();
            conn.execute(
                "INSERT INTO playlist_tracks (playlist_id, track_uid, added_at, updated_at) VALUES (1, ?1, 1, 1)",
                rusqlite::params![uid],
            )
            .unwrap();
        }
        for source in ["ncm", "qq", "bili"] {
            let uid = format!("{source}:42");
            let fav: i64 = conn
                .query_row("SELECT COUNT(*) FROM favorites WHERE user_id = 1 AND source_kind = ?1 AND track_uid = ?2", rusqlite::params![source, uid], |r| r.get(0))
                .unwrap();
            let track: i64 = conn
                .query_row("SELECT COUNT(*) FROM playlist_tracks WHERE playlist_id = 1 AND source_kind = ?1 AND track_uid = ?2", rusqlite::params![source, uid], |r| r.get(0))
                .unwrap();
            assert_eq!(
                (fav, track),
                (1, 1),
                "same source_id under different sources stays isolated"
            );
        }
        let total: i64 = conn
            .query_row("SELECT COUNT(*) FROM favorites", [], |r| r.get(0))
            .unwrap();
        let parts: i64 = conn
            .query_row("SELECT COUNT(*) FROM playlist_tracks", [], |r| r.get(0))
            .unwrap();
        assert_eq!(
            (total, parts),
            (3, 3),
            "cross-source same numeric ID never collapses into one row"
        );
        // source_version 可以按 (source_kind, track_uid) 独立推进
        conn.execute(
            "UPDATE favorites SET source_version = 2 WHERE user_id = 1 AND track_uid = 'ncm:42'",
            [],
        )
        .unwrap();
        let (ncm_version, qq_version): (i64, i64) = conn
            .query_row(
                "SELECT (SELECT source_version FROM favorites WHERE track_uid = 'ncm:42'), (SELECT source_version FROM favorites WHERE track_uid = 'qq:42')",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(
            (ncm_version, qq_version),
            (2, 1),
            "source_version is independent per source row"
        );
    }
}
