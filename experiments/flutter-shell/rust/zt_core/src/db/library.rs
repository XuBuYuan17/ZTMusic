//! 收藏与跨音源混排歌单的 CRUD。
//!
//! 两处刻意的设计：
//! - 软删除与 `UNIQUE(user_id, track_uid)` 并存，所以"删了再加"必须走 upsert 把
//!   `deleted_at` 清回 NULL，直接 INSERT 会撞唯一约束——这条有专门的测试守着。
//! - `meta_json` 存一份标题/艺人/时长快照，离线打开歌单也能渲染列表。
//!
//! 本文件是 `src-tauri/src/db/library.rs` 的逐字搬迁：SQL、签名、结构体与原版单元测试
//! 一字未改，只额外补了下面两条与实验壳相关的断言（v4 触发器的 `source_kind` 回填、
//! 外键级联）。`FavoriteMeta` / `Favorite` 等结构原本就要整份回给前端，所以 `camelCase`
//! 的 serde 标注在实验壳里正好直接用作 FFI 的 JSON 形状。

use rusqlite::{params, Connection, Result as SqlResult};

#[derive(Clone, Debug, Default, serde::Serialize, serde::Deserialize)]
// 这个结构会整份存进 `playlist_tracks.meta_json`，也会原样返回给前端，
// 所以两边共用一套键名（camelCase，与仓库里既有的 invoke DTO 一致）。
#[serde(rename_all = "camelCase")]
pub struct FavoriteMeta {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub duration_ms: i64,
    pub cover_url: String,
}

#[derive(Clone, Debug, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Favorite {
    pub track_uid: String,
    pub meta: FavoriteMeta,
    pub added_at: i64,
}

#[derive(Clone, Debug, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Playlist {
    pub id: i64,
    pub name: String,
    pub note: String,
    pub cover_url: String,
    pub created_at: i64,
    pub updated_at: i64,
}

#[derive(Clone, Debug, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PlaylistItem {
    pub track_uid: String,
    pub position: i64,
    pub meta: FavoriteMeta,
}

pub fn add_favorite(
    conn: &Connection,
    user_id: i64,
    track_uid: &str,
    meta: &FavoriteMeta,
    now_ms: i64,
) -> SqlResult<()> {
    conn.execute(
        "INSERT INTO favorites
           (user_id, track_uid, title, artist, album, duration_ms, cover_url, added_at, updated_at, deleted_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8, NULL)
         ON CONFLICT (user_id, track_uid) DO UPDATE SET
           title = excluded.title, artist = excluded.artist, album = excluded.album,
           duration_ms = excluded.duration_ms, cover_url = excluded.cover_url,
           updated_at = excluded.updated_at, deleted_at = NULL",
        params![
            user_id,
            track_uid,
            meta.title,
            meta.artist,
            meta.album,
            meta.duration_ms,
            meta.cover_url,
            now_ms
        ],
    )?;
    Ok(())
}

/// 软删除。返回是否真的删掉了一行（已删除或不存在都返回 false）。
pub fn remove_favorite(
    conn: &Connection,
    user_id: i64,
    track_uid: &str,
    now_ms: i64,
) -> SqlResult<bool> {
    let changed = conn.execute(
        "UPDATE favorites SET deleted_at = ?3, updated_at = ?3
         WHERE user_id = ?1 AND track_uid = ?2 AND deleted_at IS NULL",
        params![user_id, track_uid, now_ms],
    )?;
    Ok(changed > 0)
}

pub fn is_favorite(conn: &Connection, user_id: i64, track_uid: &str) -> SqlResult<bool> {
    let found: i64 = conn.query_row(
        "SELECT COUNT(*) FROM favorites WHERE user_id = ?1 AND track_uid = ?2 AND deleted_at IS NULL",
        params![user_id, track_uid],
        |row| row.get(0),
    )?;
    Ok(found > 0)
}

pub fn list_favorites(conn: &Connection, user_id: i64) -> SqlResult<Vec<Favorite>> {
    let mut stmt = conn.prepare(
        "SELECT track_uid, title, artist, album, duration_ms, cover_url, added_at
         FROM favorites WHERE user_id = ?1 AND deleted_at IS NULL
         ORDER BY added_at DESC, id DESC",
    )?;
    let rows = stmt.query_map(params![user_id], |row| {
        Ok(Favorite {
            track_uid: row.get(0)?,
            meta: FavoriteMeta {
                title: row.get(1)?,
                artist: row.get(2)?,
                album: row.get(3)?,
                duration_ms: row.get(4)?,
                cover_url: row.get(5)?,
            },
            added_at: row.get(6)?,
        })
    })?;
    rows.collect()
}

pub fn list_favorite_uids(conn: &Connection, user_id: i64) -> SqlResult<Vec<String>> {
    let mut stmt =
        conn.prepare("SELECT track_uid FROM favorites WHERE user_id = ?1 AND deleted_at IS NULL ORDER BY added_at DESC, id DESC")?;
    let rows = stmt.query_map(params![user_id], |row| row.get::<_, String>(0))?;
    rows.collect()
}

pub fn create_playlist(conn: &Connection, user_id: i64, name: &str, now_ms: i64) -> SqlResult<i64> {
    conn.execute(
        "INSERT INTO playlists (user_id, name, created_at, updated_at) VALUES (?1, ?2, ?3, ?3)",
        params![user_id, name, now_ms],
    )?;
    Ok(conn.last_insert_rowid())
}

pub fn list_playlists(conn: &Connection, user_id: i64) -> SqlResult<Vec<Playlist>> {
    let mut stmt = conn.prepare(
        "SELECT id, name, note, cover_url, created_at, updated_at
         FROM playlists WHERE user_id = ?1 AND deleted_at IS NULL ORDER BY created_at ASC, id ASC",
    )?;
    let rows = stmt.query_map(params![user_id], |row| {
        Ok(Playlist {
            id: row.get(0)?,
            name: row.get(1)?,
            note: row.get(2)?,
            cover_url: row.get(3)?,
            created_at: row.get(4)?,
            updated_at: row.get(5)?,
        })
    })?;
    rows.collect()
}

pub fn rename_playlist(
    conn: &Connection,
    user_id: i64,
    playlist_id: i64,
    name: &str,
    now_ms: i64,
) -> SqlResult<bool> {
    let changed = conn.execute(
        "UPDATE playlists SET name = ?3, updated_at = ?4
         WHERE id = ?2 AND user_id = ?1 AND deleted_at IS NULL",
        params![user_id, playlist_id, name, now_ms],
    )?;
    Ok(changed > 0)
}

pub fn delete_playlist(
    conn: &Connection,
    user_id: i64,
    playlist_id: i64,
    now_ms: i64,
) -> SqlResult<bool> {
    let tx = conn.unchecked_transaction()?;
    let changed = tx.execute(
        "UPDATE playlists SET deleted_at = ?3, updated_at = ?3
         WHERE id = ?2 AND user_id = ?1 AND deleted_at IS NULL",
        params![user_id, playlist_id, now_ms],
    )?;
    if changed > 0 {
        // 歌单条目一并软删除，列表查询就不会再看到它们
        tx.execute(
            "UPDATE playlist_tracks SET deleted_at = ?2, updated_at = ?2
             WHERE playlist_id = ?1 AND deleted_at IS NULL",
            params![playlist_id, now_ms],
        )?;
    }
    tx.commit()?;
    Ok(changed > 0)
}

/// `position` 传 `None` 时追加到末尾。同样必须走 upsert 以复活被软删的条目。
pub fn add_playlist_track(
    conn: &Connection,
    playlist_id: i64,
    track_uid: &str,
    position: Option<i64>,
    meta: &FavoriteMeta,
    now_ms: i64,
) -> SqlResult<i64> {
    let position = match position {
        Some(p) => p,
        None => {
            let highest: Option<i64> = conn.query_row(
                "SELECT MAX(position) FROM playlist_tracks WHERE playlist_id = ?1 AND deleted_at IS NULL",
                params![playlist_id],
                |row| row.get(0),
            )?;
            highest.map(|h| h + 1).unwrap_or(0)
        }
    };
    conn.execute(
        "INSERT INTO playlist_tracks (playlist_id, track_uid, position, meta_json, added_at, updated_at, deleted_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?5, NULL)
         ON CONFLICT (playlist_id, track_uid) DO UPDATE SET
           position = excluded.position, meta_json = excluded.meta_json,
           updated_at = excluded.updated_at, deleted_at = NULL",
        params![
            playlist_id,
            track_uid,
            position,
            serde_json::to_string(meta).unwrap_or_else(|_| "{}".into()),
            now_ms
        ],
    )?;
    Ok(position)
}

pub fn remove_playlist_track(
    conn: &Connection,
    playlist_id: i64,
    track_uid: &str,
    now_ms: i64,
) -> SqlResult<bool> {
    let changed = conn.execute(
        "UPDATE playlist_tracks SET deleted_at = ?3, updated_at = ?3
         WHERE playlist_id = ?1 AND track_uid = ?2 AND deleted_at IS NULL",
        params![playlist_id, track_uid, now_ms],
    )?;
    Ok(changed > 0)
}

/// 按给定顺序重写 position（稠密整数）。列表规模是百级，整列重写比维护间隙更简单也不会漂移。
/// 不在 `ordered_uids` 里的存活条目不会被改动。
pub fn reorder_playlist_tracks(
    conn: &Connection,
    playlist_id: i64,
    ordered_uids: &[String],
    now_ms: i64,
) -> SqlResult<usize> {
    let tx = conn.unchecked_transaction()?;
    let mut updated = 0usize;
    for (index, uid) in ordered_uids.iter().enumerate() {
        updated += tx.execute(
            "UPDATE playlist_tracks SET position = ?3, updated_at = ?4
             WHERE playlist_id = ?1 AND track_uid = ?2 AND deleted_at IS NULL",
            params![playlist_id, uid, index as i64, now_ms],
        )?;
    }
    tx.commit()?;
    Ok(updated)
}

pub fn list_playlist_tracks(conn: &Connection, playlist_id: i64) -> SqlResult<Vec<PlaylistItem>> {
    let mut stmt = conn.prepare(
        "SELECT track_uid, position, meta_json FROM playlist_tracks
         WHERE playlist_id = ?1 AND deleted_at IS NULL ORDER BY position ASC, id ASC",
    )?;
    let rows = stmt.query_map(params![playlist_id], |row| {
        let uid: String = row.get(0)?;
        let position: i64 = row.get(1)?;
        let raw: String = row.get(2)?;
        Ok((uid, position, raw))
    })?;
    let mut out = Vec::new();
    for row in rows {
        let (uid, position, raw) = row?;
        let meta = serde_json::from_str(&raw).unwrap_or_default();
        out.push(PlaylistItem {
            track_uid: uid,
            position,
            meta,
        });
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::db::track_uid::{build_track_uid, TrackSource};

    fn seed_user(conn: &Connection) -> i64 {
        conn.execute(
            "INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES (?1, ?2, 1, 1)",
            params!["u@example.com", "x"],
        )
        .unwrap();
        conn.last_insert_rowid()
    }

    fn meta(title: &str) -> FavoriteMeta {
        FavoriteMeta {
            title: title.into(),
            artist: "a".into(),
            album: String::new(),
            duration_ms: 1000,
            cover_url: String::new(),
        }
    }

    #[test]
    fn favorite_survives_readd_after_soft_delete() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let uid = build_track_uid(TrackSource::Netease, "123");

        add_favorite(&conn, user, &uid, &meta("第一次"), 10).unwrap();
        assert!(remove_favorite(&conn, user, &uid, 20).unwrap());
        assert!(!is_favorite(&conn, user, &uid).unwrap());

        // 关键回归点：没有 upsert 的话这里会因 UNIQUE 冲突而失败
        add_favorite(&conn, user, &uid, &meta("第二次"), 30).unwrap();
        assert!(is_favorite(&conn, user, &uid).unwrap());

        let list = list_favorites(&conn, user).unwrap();
        assert_eq!(
            list.len(),
            1,
            "re-add must revive the row, not duplicate it"
        );
        assert_eq!(list[0].meta.title, "第二次");
        assert_eq!(list[0].added_at, 10, "original add time must be kept");
    }

    #[test]
    fn removing_twice_reports_noop() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let uid = build_track_uid(TrackSource::Qq, "1");
        add_favorite(&conn, user, &uid, &meta("t"), 10).unwrap();
        assert!(remove_favorite(&conn, user, &uid, 20).unwrap());
        assert!(!remove_favorite(&conn, user, &uid, 30).unwrap());
    }

    #[test]
    fn favorites_are_isolated_per_user() {
        let conn = crate::db::test_conn().unwrap();
        let a = seed_user(&conn);
        conn.execute(
            "INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES ('b@example.com','x',1,1)",
            [],
        )
        .unwrap();
        let b = conn.last_insert_rowid();
        let uid = build_track_uid(TrackSource::Netease, "same");
        add_favorite(&conn, a, &uid, &meta("A 的收藏"), 10).unwrap();
        assert_eq!(
            list_favorite_uids(&conn, b).unwrap().len(),
            0,
            "other user must not see it"
        );
        assert_eq!(list_favorite_uids(&conn, a).unwrap(), vec![uid]);
    }

    #[test]
    fn playlist_orders_by_position_and_reorders() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let pl = create_playlist(&conn, user, "混合歌单", 10).unwrap();

        for (i, src_id) in ["1", "2", "3"].iter().enumerate() {
            let uid = build_track_uid(TrackSource::Netease, src_id);
            add_playlist_track(
                &conn,
                pl,
                &uid,
                None,
                &meta(&format!("曲{}", i)),
                20 + i as i64,
            )
            .unwrap();
        }
        let before: Vec<String> = list_playlist_tracks(&conn, pl)
            .unwrap()
            .into_iter()
            .map(|item| item.track_uid)
            .collect();
        assert_eq!(before.len(), 3);
        assert_eq!(
            before[0],
            build_track_uid(TrackSource::Netease, "1"),
            "append must keep insertion order"
        );

        let mut reversed = before.clone();
        reversed.reverse();
        let touched = reorder_playlist_tracks(&conn, pl, &reversed, 99).unwrap();
        assert_eq!(touched, 3);
        let after: Vec<String> = list_playlist_tracks(&conn, pl)
            .unwrap()
            .into_iter()
            .map(|item| item.track_uid)
            .collect();
        assert_eq!(after, reversed);
    }

    #[test]
    fn mixed_sources_coexist_in_one_playlist() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let pl = create_playlist(&conn, user, "跨源", 10).unwrap();
        let uids = [
            build_track_uid(TrackSource::Netease, "1"),
            build_track_uid(TrackSource::Qq, "2"),
            build_track_uid(TrackSource::Kuwo, "3"),
            build_track_uid(TrackSource::Bilibili, "BV1"),
            build_track_uid(TrackSource::Local, "hash1"),
            build_track_uid(TrackSource::WebDav, "https://h:8443/a.mp3"),
        ];
        for uid in &uids {
            add_playlist_track(&conn, pl, uid, None, &meta("t"), 20).unwrap();
        }
        let got: Vec<String> = list_playlist_tracks(&conn, pl)
            .unwrap()
            .into_iter()
            .map(|i| i.track_uid)
            .collect();
        assert_eq!(
            got,
            uids.to_vec(),
            "six different sources must coexist in insertion order"
        );
    }

    #[test]
    fn playlist_track_readd_revives_and_restores_meta_snapshot() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let pl = create_playlist(&conn, user, "p", 10).unwrap();
        let uid = build_track_uid(TrackSource::Netease, "9");
        add_playlist_track(&conn, pl, &uid, None, &meta("旧标题"), 20).unwrap();
        assert!(remove_playlist_track(&conn, pl, &uid, 30).unwrap());
        add_playlist_track(&conn, pl, &uid, Some(7), &meta("新标题"), 40).unwrap();

        let items = list_playlist_tracks(&conn, pl).unwrap();
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].position, 7, "explicit position must win on re-add");
        assert_eq!(items[0].meta.title, "新标题", "meta snapshot must refresh");
    }

    #[test]
    fn deleting_playlist_hides_its_tracks() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let pl = create_playlist(&conn, user, "要删的", 10).unwrap();
        let uid = build_track_uid(TrackSource::Netease, "1");
        add_playlist_track(&conn, pl, &uid, None, &meta("t"), 11).unwrap();

        assert!(delete_playlist(&conn, user, pl, 20).unwrap());
        assert_eq!(list_playlists(&conn, user).unwrap().len(), 0);
        assert_eq!(
            list_playlist_tracks(&conn, pl).unwrap().len(),
            0,
            "tracks must disappear with the playlist"
        );
        assert!(
            !delete_playlist(&conn, user, pl, 30).unwrap(),
            "second delete is a no-op"
        );
    }

    #[test]
    fn playlist_is_not_touchable_by_another_user() {
        let conn = crate::db::test_conn().unwrap();
        let owner = seed_user(&conn);
        conn.execute("INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES ('other@e.com','x',1,1)", [])
            .unwrap();
        let other = conn.last_insert_rowid();
        let pl = create_playlist(&conn, owner, "私有", 10).unwrap();
        assert!(!rename_playlist(&conn, other, pl, "篡改", 20).unwrap());
        assert_eq!(list_playlists(&conn, owner).unwrap()[0].name, "私有");
    }

    /// schema v4 用触发器给"只写 track_uid 的旧 SQL"补 `source_kind`。本文件的 SQL 正是
    /// 那类旧写入，所以这条是"迁移过来的 CRUD 与 v4 列真的对得上"的直接证据，原版没有。
    #[test]
    fn v4_triggers_backfill_source_kind_for_these_writes() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let uid = build_track_uid(TrackSource::Bilibili, "BV1xx411c7mD");
        add_favorite(&conn, user, &uid, &meta("b 站"), 10).unwrap();
        let pl = create_playlist(&conn, user, "p", 10).unwrap();
        add_playlist_track(&conn, pl, &uid, None, &meta("b 站"), 11).unwrap();

        let fav_source: String = conn
            .query_row(
                "SELECT source_kind FROM favorites WHERE track_uid = ?1",
                params![uid],
                |r| r.get(0),
            )
            .unwrap();
        let track_source: String = conn
            .query_row(
                "SELECT source_kind FROM playlist_tracks WHERE track_uid = ?1",
                params![uid],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(
            (fav_source.as_str(), track_source.as_str()),
            ("bili", "bili")
        );

        // 软删再复活，`updated_at` 变了但 `source_kind` 不能被触发器改回空
        remove_favorite(&conn, user, &uid, 20).unwrap();
        add_favorite(&conn, user, &uid, &meta("复活"), 30).unwrap();
        let (kind, title): (String, String) = conn
            .query_row(
                "SELECT source_kind, title FROM favorites WHERE track_uid = ?1",
                params![uid],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!((kind.as_str(), title.as_str()), ("bili", "复活"));
    }

    /// schema 声明的是 `ON DELETE CASCADE`，硬删账号要连带收走收藏/歌单/条目/出站队列。
    /// 应用层只软删（`accounts::delete_user`），所以这条只在数据层守：将来若真接上
    /// "彻底清除本地数据"，不能留下指向已删用户的孤儿行。
    #[test]
    fn hard_deleting_a_user_cascades_to_every_owned_row() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        let uid = build_track_uid(TrackSource::Qq, "7");
        add_favorite(&conn, user, &uid, &meta("t"), 10).unwrap();
        let pl = create_playlist(&conn, user, "p", 10).unwrap();
        add_playlist_track(&conn, pl, &uid, None, &meta("t"), 11).unwrap();
        crate::db::outbox::enqueue(
            &conn,
            user,
            crate::db::outbox::OutboxTarget::Favorites,
            1,
            crate::db::outbox::OutboxOp::Upsert,
            "{}",
            12,
        )
        .unwrap();
        conn.execute("DELETE FROM local_users WHERE id = ?1", params![user])
            .unwrap();

        for table in ["favorites", "playlists", "playlist_tracks", "sync_outbox"] {
            let left: i64 = conn
                .query_row(&format!("SELECT COUNT(*) FROM {table}"), [], |r| r.get(0))
                .unwrap();
            assert_eq!(left, 0, "cascade must clear {table}");
        }
    }
}
