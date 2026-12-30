//! 本地变更出站队列（只追加）：每次本地写入在同一事务里记录变更，
//! `sent_at IS NULL` 表示待推送。阶段 2 由 `crate::sync` 推送到 PocketBase，
//! 成功后调用 `mark_sent` 写入发送时间；推送失败保留 NULL，下次同步重试。
//!
//! 本文件是 `src-tauri/src/db/outbox.rs` 的逐字搬迁（含原版单元测试），一字未改。
//! 实验壳里它同样是"只追加、暂不推送"：没有同步传输时 `sent_at` 恒为 NULL，
//! `pending_count` 就是本地变更量的观测值。`enqueue` 的 `target` / `op` 在库里落成
//! [`OutboxTarget::as_str`] / [`OutboxOp::as_str`] 的稳定字符串，Dart 侧按同一套词表传。

use rusqlite::{params, Connection, Result as SqlResult};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OutboxTarget {
    Favorites,
    Playlists,
    PlaylistTracks,
    LyricMatchPrefs,
}

impl OutboxTarget {
    pub fn as_str(self) -> &'static str {
        match self {
            OutboxTarget::Favorites => "favorites",
            OutboxTarget::Playlists => "playlists",
            OutboxTarget::PlaylistTracks => "playlist_tracks",
            OutboxTarget::LyricMatchPrefs => "lyric_match_prefs",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum OutboxOp {
    Upsert,
    Delete,
}

impl OutboxOp {
    pub fn as_str(self) -> &'static str {
        match self {
            OutboxOp::Upsert => "upsert",
            OutboxOp::Delete => "delete",
        }
    }
}

#[derive(Clone, Debug)]
pub struct OutboxEntry {
    pub id: i64,
    pub entity: String,
    pub entity_id: i64,
    pub op: String,
    pub payload: String,
    pub created_at: i64,
}

pub fn enqueue(
    conn: &Connection,
    user_id: i64,
    target: OutboxTarget,
    entity_id: i64,
    op: OutboxOp,
    payload: &str,
    now_ms: i64,
) -> SqlResult<i64> {
    conn.execute(
        "INSERT INTO sync_outbox (user_id, entity, entity_id, op, payload, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        params![user_id, target.as_str(), entity_id, op.as_str(), payload, now_ms],
    )?;
    Ok(conn.last_insert_rowid())
}

/// 待发送条数（`sent_at IS NULL`）。
pub fn pending_count(conn: &Connection, user_id: i64) -> SqlResult<i64> {
    conn.query_row(
        "SELECT COUNT(*) FROM sync_outbox WHERE user_id = ?1 AND sent_at IS NULL",
        params![user_id],
        |row| row.get(0),
    )
}

pub fn mark_sent(conn: &Connection, id: i64, now_ms: i64) -> SqlResult<()> {
    conn.execute(
        "UPDATE sync_outbox SET sent_at = ?2 WHERE id = ?1",
        params![id, now_ms],
    )?;
    Ok(())
}

pub fn peek_pending(conn: &Connection, user_id: i64, limit: i64) -> SqlResult<Vec<OutboxEntry>> {
    let mut stmt = conn.prepare(
        "SELECT id, entity, entity_id, op, payload, created_at
         FROM sync_outbox WHERE user_id = ?1 AND sent_at IS NULL ORDER BY id ASC LIMIT ?2",
    )?;
    let rows = stmt.query_map(params![user_id, limit], |row| {
        Ok(OutboxEntry {
            id: row.get(0)?,
            entity: row.get(1)?,
            entity_id: row.get(2)?,
            op: row.get(3)?,
            payload: row.get(4)?,
            created_at: row.get(5)?,
        })
    })?;
    rows.collect()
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
    fn enqueue_is_append_only_and_stays_pending() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        enqueue(
            &conn,
            user,
            OutboxTarget::Favorites,
            11,
            OutboxOp::Upsert,
            "{\"a\":1}",
            10,
        )
        .unwrap();
        enqueue(
            &conn,
            user,
            OutboxTarget::Favorites,
            11,
            OutboxOp::Delete,
            "{}",
            20,
        )
        .unwrap();

        assert_eq!(pending_count(&conn, user).unwrap(), 2);
        let rows = peek_pending(&conn, user, 10).unwrap();
        assert_eq!(
            rows.len(),
            2,
            "same entity must be able to appear more than once, in order"
        );
        assert_eq!(rows[0].op, "upsert");
        assert_eq!(rows[1].op, "delete");
        assert_eq!(rows[0].entity, "favorites");
        assert!(rows.iter().all(|r| r.created_at > 0));
    }

    #[test]
    fn nothing_is_ever_marked_sent_in_local_only_mode() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        enqueue(
            &conn,
            user,
            OutboxTarget::LyricMatchPrefs,
            3,
            OutboxOp::Upsert,
            "{}",
            10,
        )
        .unwrap();
        let total: i64 = conn
            .query_row("SELECT COUNT(*) FROM sync_outbox", [], |r| r.get(0))
            .unwrap();
        let sent: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM sync_outbox WHERE sent_at IS NOT NULL",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!((total, sent), (1, 0), "no code path may set sent_at yet");
    }

    #[test]
    fn outbox_is_scoped_per_user() {
        let conn = crate::db::test_conn().unwrap();
        let a = seed_user(&conn);
        conn.execute("INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES ('b@e.com','x',1,1)", [])
            .unwrap();
        let b = conn.last_insert_rowid();
        enqueue(
            &conn,
            a,
            OutboxTarget::Playlists,
            1,
            OutboxOp::Upsert,
            "{}",
            10,
        )
        .unwrap();
        assert_eq!(pending_count(&conn, b).unwrap(), 0);
    }

    /// 上面那条守的是"没有哪条写入路径会顺手把 `sent_at` 填上"，本条补另一半：
    /// 显式调用 `mark_sent` 时它得真的能用（实验壳的 C ABI 会导出这条路，将来同步
    /// 成功后就靠它出队），且重复标记同一条不该把已发送的行改回待发送。
    #[test]
    fn mark_sent_takes_the_entry_out_of_pending() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let first = enqueue(
            &conn,
            user,
            OutboxTarget::Favorites,
            5,
            OutboxOp::Upsert,
            "{\"n\":1}",
            10,
        )
        .unwrap();
        enqueue(
            &conn,
            user,
            OutboxTarget::Favorites,
            6,
            OutboxOp::Delete,
            "{}",
            20,
        )
        .unwrap();
        assert_eq!(pending_count(&conn, user).unwrap(), 2);

        mark_sent(&conn, first, 30).unwrap();
        assert_eq!(pending_count(&conn, user).unwrap(), 1);
        let left = peek_pending(&conn, user, 10).unwrap();
        assert_eq!(left.len(), 1, "已发送的条目不再出现在待发送队列里");
        assert_eq!(left[0].entity_id, 6);
        let sent_at: Option<i64> = conn
            .query_row(
                "SELECT sent_at FROM sync_outbox WHERE id = ?1",
                params![first],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(sent_at, Some(30), "发送时间由调用方给，与原版一致");

        // 行不存在的标记是 no-op，不该报错
        mark_sent(&conn, first + 999, 40).unwrap();
    }

    /// `peek_pending` 的 `limit` 是将来分批推送的入口，得真的截断且按 id 升序。
    #[test]
    fn peek_pending_honours_the_limit_and_fifo_order() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        for i in 0..5 {
            enqueue(
                &conn,
                user,
                OutboxTarget::PlaylistTracks,
                i,
                OutboxOp::Upsert,
                "{}",
                10 + i,
            )
            .unwrap();
        }
        let batch = peek_pending(&conn, user, 2).unwrap();
        assert_eq!(batch.len(), 2, "limit 必须生效，不能整表拉");
        assert_eq!(
            batch.iter().map(|e| e.entity_id).collect::<Vec<_>>(),
            vec![0, 1],
            "按 id 升序，先进先出"
        );
        assert_eq!(batch[0].op, "upsert");
        assert_eq!(
            batch[0].entity, "playlist_tracks",
            "target 落成 as_str 的稳定词表"
        );
        assert_eq!(pending_count(&conn, user).unwrap(), 5, "读操作不消耗队列");

        // 标记完再取就是空队列；limit 比剩余条数大也不报错
        for entry in peek_pending(&conn, user, 100).unwrap() {
            mark_sent(&conn, entry.id, 99).unwrap();
        }
        assert_eq!(peek_pending(&conn, user, 10).unwrap().len(), 0);
        assert_eq!(pending_count(&conn, user).unwrap(), 0);
    }
}
