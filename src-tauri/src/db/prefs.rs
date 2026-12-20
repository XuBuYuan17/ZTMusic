//! 歌词匹配偏好：按 `track_uid` 记住用户手动绑定的歌词源与毫秒级偏移。
//! 优先级判定本身属于播放链路（PR-D 的 `lyrics_pref` 服务），这里只负责存取。

use rusqlite::{params, Connection, Result as SqlResult};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LyricPref {
    pub source_kind: String,
    pub binding_id: String,
    pub offset_ms: i64,
    pub updated_at: i64,
}

pub fn get_lyric_pref(conn: &Connection, user_id: i64, track_uid: &str) -> SqlResult<Option<LyricPref>> {
    let mut stmt = conn.prepare(
        "SELECT source_kind, binding_id, offset_ms, updated_at
         FROM lyric_match_prefs WHERE user_id = ?1 AND track_uid = ?2",
    )?;
    let mut rows = stmt.query_map(params![user_id, track_uid], |row| {
        Ok(LyricPref {
            source_kind: row.get(0)?,
            binding_id: row.get(1)?,
            offset_ms: row.get(2)?,
            updated_at: row.get(3)?,
        })
    })?;
    match rows.next() {
        Some(row) => Ok(Some(row?)),
        None => Ok(None),
    }
}

pub fn set_lyric_pref(
    conn: &Connection,
    user_id: i64,
    track_uid: &str,
    source_kind: &str,
    binding_id: &str,
    offset_ms: i64,
    now_ms: i64,
) -> SqlResult<()> {
    conn.execute(
        "INSERT INTO lyric_match_prefs (user_id, track_uid, source_kind, binding_id, offset_ms, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6)
         ON CONFLICT (user_id, track_uid) DO UPDATE SET
           source_kind = excluded.source_kind, binding_id = excluded.binding_id,
           offset_ms = excluded.offset_ms, updated_at = excluded.updated_at",
        params![user_id, track_uid, source_kind, binding_id, offset_ms, now_ms],
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use rusqlite::Connection;

    fn seed_user(conn: &Connection) -> i64 {
        conn.execute(
            "INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES ('u@e.com','x',1,1)",
            [],
        )
        .unwrap();
        conn.last_insert_rowid()
    }

    #[test]
    fn missing_pref_reads_back_as_none() {
        let conn = Connection::open_in_memory().unwrap();
        let user = seed_user(&conn);
        assert_eq!(get_lyric_pref(&conn, user, "ncm:1").unwrap(), None);
    }

    #[test]
    fn set_is_an_upsert_and_keeps_negative_offset() {
        let conn = Connection::open_in_memory().unwrap();
        let user = seed_user(&conn);
        set_lyric_pref(&conn, user, "ncm:1", "ncm", "track-9", -1500, 10).unwrap();
        set_lyric_pref(&conn, user, "ncm:1", "qq", "mid-77", 250, 20).unwrap();

        let pref = get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!(
            pref,
            LyricPref { source_kind: "qq".into(), binding_id: "mid-77".into(), offset_ms: 250, updated_at: 20 }
        );

        let count: i64 = conn
            .query_row("SELECT COUNT(*) FROM lyric_match_prefs WHERE user_id = ?1", params![user], |r| r.get(0))
            .unwrap();
        assert_eq!(count, 1, "second set must update in place, not append");
    }

    #[test]
    fn prefs_are_isolated_per_user_and_uid() {
        let conn = Connection::open_in_memory().unwrap();
        let a = seed_user(&conn);
        conn.execute("INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES ('b@e.com','x',1,1)", [])
            .unwrap();
        let b = conn.last_insert_rowid();
        set_lyric_pref(&conn, a, "ncm:1", "ncm", "", 100, 10).unwrap();
        assert_eq!(get_lyric_pref(&conn, b, "ncm:1").unwrap(), None);
        assert_eq!(get_lyric_pref(&conn, a, "ncm:2").unwrap(), None);
    }
}
