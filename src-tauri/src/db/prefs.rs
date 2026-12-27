//! 歌词匹配偏好：按 `track_uid` 记住歌词来源与毫秒级偏移。
//! 优先级判定本身在 `crate::lyrics_pref`，这里只负责存取（以及"自动记忆不得覆盖
//! 手动绑定"这条数据层约束）。

use rusqlite::{params, Connection, Result as SqlResult};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LyricPref {
    /// 命中歌词所属的源前缀（`ncm` / `qq` …），仅作展示与失效判断用。
    pub source_kind: String,
    /// 实际去取歌词的 `track_uid`。空串表示"就用主曲目自己"。
    pub binding_id: String,
    pub offset_ms: i64,
    /// true = 用户手动指定。引擎的自动记忆只能覆盖 `false` 的行。
    pub is_manual: bool,
    pub updated_at: i64,
}

pub fn get_lyric_pref(conn: &Connection, user_id: i64, track_uid: &str) -> SqlResult<Option<LyricPref>> {
    let mut stmt = conn.prepare(
        "SELECT source_kind, binding_id, offset_ms, is_manual, updated_at
         FROM lyric_match_prefs WHERE user_id = ?1 AND track_uid = ?2",
    )?;
    let mut rows = stmt.query_map(params![user_id, track_uid], |row| {
        Ok(LyricPref {
            source_kind: row.get(0)?,
            binding_id: row.get(1)?,
            offset_ms: row.get(2)?,
            is_manual: row.get::<_, i64>(3)? != 0,
            updated_at: row.get(4)?,
        })
    })?;
    match rows.next() {
        Some(row) => Ok(Some(row?)),
        None => Ok(None),
    }
}

/// 写一条偏好。`is_manual = true` 是用户意图，会覆盖同键上的旧行（含另一条手动绑定）。
pub fn set_lyric_pref(
    conn: &Connection,
    user_id: i64,
    track_uid: &str,
    source_kind: &str,
    binding_id: &str,
    offset_ms: i64,
    is_manual: bool,
    now_ms: i64,
) -> SqlResult<()> {
    conn.execute(
        "INSERT INTO lyric_match_prefs (user_id, track_uid, source_kind, binding_id, offset_ms, is_manual, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
         ON CONFLICT (user_id, track_uid) DO UPDATE SET
           source_kind = excluded.source_kind, binding_id = excluded.binding_id,
           offset_ms = excluded.offset_ms, is_manual = excluded.is_manual,
           updated_at = excluded.updated_at",
        params![user_id, track_uid, source_kind, binding_id, offset_ms, is_manual as i64, now_ms],
    )?;
    Ok(())
}

/// 引擎的自动记忆专用。两条硬约束写在 SQL 里而不是调用方：
/// - `WHERE is_manual = 0` 保证自动命中**永远不会**冲掉用户手动绑定；
/// - 不更新 `offset_ms`，用户手工调过的毫秒偏移必须留着。
/// 返回是否真的落库（被手动绑定挡住时返回 `false`）。
pub fn remember_auto_pref(
    conn: &Connection,
    user_id: i64,
    track_uid: &str,
    source_kind: &str,
    binding_id: &str,
    now_ms: i64,
) -> SqlResult<bool> {
    let changed = conn.execute(
        "INSERT INTO lyric_match_prefs (user_id, track_uid, source_kind, binding_id, offset_ms, is_manual, updated_at)
         VALUES (?1, ?2, ?3, ?4, 0, 0, ?5)
         ON CONFLICT (user_id, track_uid) DO UPDATE SET
           source_kind = excluded.source_kind, binding_id = excluded.binding_id,
           updated_at = excluded.updated_at
         WHERE lyric_match_prefs.is_manual = 0",
        params![user_id, track_uid, source_kind, binding_id, now_ms],
    )?;
    Ok(changed > 0)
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
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        assert_eq!(get_lyric_pref(&conn, user, "ncm:1").unwrap(), None);
    }

    #[test]
    fn set_is_an_upsert_and_keeps_negative_offset() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        set_lyric_pref(&conn, user, "ncm:1", "ncm", "track-9", -1500, true, 10).unwrap();
        set_lyric_pref(&conn, user, "ncm:1", "qq", "mid-77", 250, false, 20).unwrap();

        let pref = get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!(
            pref,
            LyricPref { source_kind: "qq".into(), binding_id: "mid-77".into(), offset_ms: 250, is_manual: false, updated_at: 20 }
        );

        let count: i64 = conn
            .query_row("SELECT COUNT(*) FROM lyric_match_prefs WHERE user_id = ?1", params![user], |r| r.get(0))
            .unwrap();
        assert_eq!(count, 1, "second set must update in place, not append");
    }

    #[test]
    fn prefs_are_isolated_per_user_and_uid() {
        let conn = crate::db::test_conn().unwrap();
        let a = seed_user(&conn);
        conn.execute("INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES ('b@e.com','x',1,1)", [])
            .unwrap();
        let b = conn.last_insert_rowid();
        set_lyric_pref(&conn, a, "ncm:1", "ncm", "", 100, false, 10).unwrap();
        assert_eq!(get_lyric_pref(&conn, b, "ncm:1").unwrap(), None);
        assert_eq!(get_lyric_pref(&conn, a, "ncm:2").unwrap(), None);
    }

    #[test]
    fn manual_flag_round_trips() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        set_lyric_pref(&conn, user, "ncm:1", "qq", "qq:9", 0, true, 10).unwrap();
        assert!(get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap().is_manual);
        set_lyric_pref(&conn, user, "ncm:2", "qq", "qq:9", 0, false, 11).unwrap();
        assert!(!get_lyric_pref(&conn, user, "ncm:2").unwrap().unwrap().is_manual, "列是 INTEGER，读回来必须归一成 bool");
    }

    #[test]
    fn auto_memory_cannot_overwrite_a_manual_binding() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        set_lyric_pref(&conn, user, "ncm:1", "kugou", "kg:77", 800, true, 10).unwrap();

        let applied = remember_auto_pref(&conn, user, "ncm:1", "qq", "qq:1", 20).unwrap();
        assert!(!applied, "引擎的自动命中不得冲掉用户手动绑定");
        let pref = get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!(
            pref,
            LyricPref { source_kind: "kugou".into(), binding_id: "kg:77".into(), offset_ms: 800, is_manual: true, updated_at: 10 },
            "被挡下时整行原样不动"
        );
    }

    #[test]
    fn auto_memory_updates_source_but_keeps_the_user_offset() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        // 先有一次自动记忆，用户随后只调了偏移（仍然是非手动行）
        remember_auto_pref(&conn, user, "ncm:1", "ncm", "ncm:1", 10).unwrap();
        set_lyric_pref(&conn, user, "ncm:1", "ncm", "ncm:1", -1200, false, 11).unwrap();

        assert!(remember_auto_pref(&conn, user, "ncm:1", "qq", "qq:5", 30).unwrap());
        let pref = get_lyric_pref(&conn, user, "ncm:1").unwrap().unwrap();
        assert_eq!((pref.source_kind.as_str(), pref.binding_id.as_str(), pref.offset_ms, pref.updated_at), ("qq", "qq:5", -1200, 30));
        assert!(!pref.is_manual);
    }

    #[test]
    fn auto_memory_creates_the_row_when_absent() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        assert!(remember_auto_pref(&conn, user, "ncm:9", "bili", "bili:x", 40).unwrap());
        let pref = get_lyric_pref(&conn, user, "ncm:9").unwrap().unwrap();
        assert_eq!((pref.binding_id.as_str(), pref.offset_ms, pref.is_manual), ("bili:x", 0, false));
    }
}
