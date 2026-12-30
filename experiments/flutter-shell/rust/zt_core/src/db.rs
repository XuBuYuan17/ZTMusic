//! 本地优先的 SQLite 底座：建表迁移 + 账号 + 收藏/歌单 + 歌词偏好 + 变更出站队列 + C ABI。
//!
//! 搬自 `src-tauri/src/db/`，七个子模块与原仓库一一对应：[`schema`]（表结构与
//! `user_version` 迁移）、[`accounts`]（本地账号，argon2id）、[`library`]（收藏与跨音源
//! 混排歌单）、[`prefs`]（歌词匹配偏好 + 实验壳需要的设备级键值偏好）、[`outbox`]（变更
//! 出站队列）、[`track_uid`]（跨音源唯一键编解码）。所有函数都直接收 `&Connection`，不复制
//! 原版的 `Db` 包装。
//!
//! 与 Tauri 版的差异集中在最外层：原版的 `Db` 是 `tauri::State`，这里改成一根进程级的
//! `Mutex<Option<Connection>>`（实验壳只有一个库、一个用户）。C ABI 分两层：
//! 少量高频且形状简单的走 [`zt_core_db_open`] / [`zt_core_db_close`] /
//! [`zt_core_db_prefs_get`] / [`zt_core_db_prefs_set`] / [`zt_core_db_prefs_remove`]，
//! 账号 / 收藏 / 歌单 / 出站队列那二十多个操作统一走一个分发入口
//! [`ffi::zt_core_db_invoke`]（方法表与协议见该模块的注释）。
//!
//! # C ABI 协议
//!
//! 入参都是 UTF-8 C 字符串；返回一律是新分配的 JSON C 字符串，用完交给
//! [`crate::zt_core_string_free`] 释放。空指针、非法 UTF-8、SQLite 报错、内部 panic
//! 都不会外溢，统一以 `{"ok":false,...}` 返回。
//! ```json
//! // zt_core_db_open(path)   path 为空串或 ":memory:" → 内存库
//! { "ok": true } | { "ok": false, "error": "..." }
//! // zt_core_db_close()      幂等，没开过也回 ok
//! { "ok": true } | { "ok": false, "error": "..." }
//! // zt_core_db_prefs_get(key)
//! { "ok": true, "value": "dark" } | { "ok": true, "value": null }
//! { "ok": false, "value": null, "error": "..." }
//! // zt_core_db_prefs_set(key, value) / zt_core_db_prefs_remove(key)
//! { "ok": true } | { "ok": false, "error": "..." }
//! ```
//!
//! 阻塞语义：这些调用在当前线程上直接跑 SQLite，正常是微秒~毫秒级；单连接 + `Mutex`
//! 串行，Dart 侧可以直接在 UI isolate 上调（与 [`crate::api`] 的网络代理不同）。

mod accounts;
mod ffi;
mod library;
mod outbox;
mod prefs;
mod schema;
mod track_uid;

use std::ffi::{c_char, CStr};
use std::panic::AssertUnwindSafe;
use std::path::Path;
use std::sync::{Mutex, MutexGuard};

use rusqlite::{Connection, Result as SqlResult};
use serde_json::{json, Value};

use crate::api::into_c_string;

// 与原仓库 `src-tauri/src/db/mod.rs` 的同一段 `pub use` 对齐（`DbError` 等是实验壳
// 的键值偏好层新增的）。列出来而不是 `pub use xxx::*`：门面上有哪些函数要一眼能数清。
pub use accounts::{
    authenticate, change_password, create_user, delete_user, list_users, verify_password_for,
    AccountError, LocalUser, MIN_PASSWORD_LEN,
};
pub use ffi::zt_core_db_invoke;
pub use library::{
    add_favorite, add_playlist_track, create_playlist, delete_playlist, is_favorite,
    list_favorite_uids, list_favorites, list_playlist_tracks, list_playlists, remove_favorite,
    remove_playlist_track, rename_playlist, reorder_playlist_tracks, Favorite, FavoriteMeta,
    Playlist, PlaylistItem,
};
pub use outbox::{
    enqueue, mark_sent, peek_pending, pending_count, OutboxEntry, OutboxOp, OutboxTarget,
};
pub use prefs::{
    get_lyric_pref, prefs_get, prefs_get_for, prefs_remove, prefs_remove_for, prefs_set,
    prefs_set_for, remember_auto_pref, set_lyric_pref, DbError, LyricPref, DEVICE_USER_ID,
    MAX_PREF_KEY_LEN,
};
pub use schema::{migrate, SCHEMA_VERSION};
pub use track_uid::{build_track_uid, parse_track_uid, TrackSource};

/// 与 `src-tauri/src/db/mod.rs` 一致。
const BUSY_TIMEOUT_MS: u64 = 5000;

/// 兜底回包：连 JSON 都拼不出来时的最后一级，必须是合法 JSON 且不含 NUL。
const FALLBACK_JSON: &str = r#"{"ok":false,"error":"zt_core internal error"}"#;

/// 全局连接还没建立时给调用方的话术。
const DB_CLOSED: &str = "database is not open, call zt_core_db_open first";

/// 实验壳只挂一个库。`Connection` 不是 `Sync`，包一层 `Mutex` 才敢放进 `static`。
static DB: Mutex<Option<Connection>> = Mutex::new(None);

/// 建好 schema 的内存库。
pub fn open_in_memory() -> SqlResult<Connection> {
    init(Connection::open_in_memory()?)
}

/// 建好 schema 的文件库（WAL；目录不存在时由 SQLite 报错，不自动建目录）。
pub fn open_at(path: impl AsRef<Path>) -> SqlResult<Connection> {
    init(Connection::open(path)?)
}

fn init(conn: Connection) -> SqlResult<Connection> {
    configure(&conn)?;
    migrate(&conn)?;
    Ok(conn)
}

/// 与原版 `configure` 逐条一致。内存库上 `journal_mode` 会回退为 memory 而不报错，
/// 所以测试能走同一条路径。
fn configure(conn: &Connection) -> SqlResult<()> {
    conn.pragma_update(None, "journal_mode", "WAL")?;
    conn.pragma_update(None, "synchronous", "NORMAL")?;
    conn.pragma_update(None, "foreign_keys", "ON")?;
    conn.busy_timeout(std::time::Duration::from_millis(BUSY_TIMEOUT_MS))?;
    Ok(())
}

fn db_slot() -> MutexGuard<'static, Option<Connection>> {
    // 只有持锁线程 panic 才会毒化 Mutex；SQLite 连接没有跨调用的不变量，
    // 取回内部值继续用比抛错更安全（同原版 Db::conn）。
    DB.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// 借出全局连接跑一次操作；没 open 时回 `None`，由各导出函数自己决定错误形状。
///
/// `pub(crate)` + 泛型返回值：[`crate::sync`] 的一轮同步要多次"借连接 → 打网络 → 再借连接"，
/// 每次借完立刻还（原版 `{ let conn = db.conn(); … }` 的同一条规则），所以它需要拿回任意类型
/// 而不是本模块 FFI 用的 `String`。
pub(crate) fn with_conn<T>(build: impl FnOnce(&Connection) -> T) -> Option<T> {
    let slot = db_slot();
    slot.as_ref().map(build)
}

/// 建好 schema 的内存库，供各子模块测试复用（裸 `open_in_memory` 会没有表）。
#[cfg(test)]
pub(crate) fn test_conn() -> SqlResult<Connection> {
    let conn = Connection::open_in_memory()?;
    configure(&conn)?;
    migrate(&conn)?;
    Ok(conn)
}

/// 全局连接是进程级状态：凡是走 `zt_core_db_*` 导出（会 open/close 它）的测试都必须
/// 串行跑，否则两个测试互相把对方的连接关掉。`db.rs` 与 `db::ffi` 两边的 ABI 用例
/// 各自持这把锁；只测纯函数的用例（拿 `test_conn()` 的）不需要。
#[cfg(test)]
pub(crate) static FFI_TEST_LOCK: Mutex<()> = Mutex::new(());

#[cfg(test)]
pub(crate) fn ffi_test_guard() -> MutexGuard<'static, ()> {
    // 前一个持锁的用例 panic 了不该连带拖死这一个。
    FFI_TEST_LOCK
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// 包住一个 FFI 调用：内部错误转 JSON，panic 兜住不外溢。
fn guarded(build: impl FnOnce() -> String) -> *mut c_char {
    let text = match std::panic::catch_unwind(AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => FALLBACK_JSON.to_string(),
    };
    into_c_string(text)
}

fn ack_ok() -> String {
    json!({ "ok": true }).to_string()
}

fn ack_error(message: &str) -> String {
    json!({ "ok": false, "error": message }).to_string()
}

/// `prefs_get` 的成功形状。失败时也带 `"value": null`，让 Dart 侧只按一条路径取值。
fn value_reply(value: Option<String>) -> String {
    json!({ "ok": true, "value": value }).to_string()
}

fn value_error(message: &str) -> String {
    json!({ "ok": false, "value": Value::Null, "error": message }).to_string()
}

/// `Ok(&str)` 或一段错误文本（空指针 / 非法 UTF-8）。
///
/// `pub(crate)`：[`crate::sync`] 的导出函数收的也是 C 字符串 JSON，共用这一份判空与
/// UTF-8 校验，避免每个模块各写一遍"空指针 / 非法 UTF-8"的话术。
pub(crate) fn c_text<'a>(ptr: *const c_char, what: &str) -> Result<&'a str, String> {
    if ptr.is_null() {
        return Err(format!("{what} is a null pointer"));
    }
    // SAFETY: 调用方保证传入以 NUL 结尾的合法 C 字符串，且在本函数返回前保持有效。
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map_err(|_| format!("{what} is not valid UTF-8"))
}

/// 打开（或换一根连接重新打开）SQLite 库。空串与 `":memory:"` 走内存库。
///
/// 已经打开时再调一次是"关掉旧的、换成新路径"：偏好都存在库文件里，换文件不会丢数据，
/// 但会丢掉内存库的内容——Dart 侧要保证进程内只 open 一次。
#[no_mangle]
pub extern "C" fn zt_core_db_open(path: *const c_char) -> *mut c_char {
    guarded(|| {
        let raw = match c_text(path, "path") {
            Ok(raw) => raw,
            Err(error) => return ack_error(&error),
        };
        let opened = if raw.is_empty() || raw == ":memory:" {
            open_in_memory()
        } else {
            open_at(raw)
        };
        match opened {
            Ok(conn) => {
                *db_slot() = Some(conn);
                ack_ok()
            }
            Err(error) => ack_error(&format!("failed to open database: {error}")),
        }
    })
}

/// 关掉全局连接。幂等：没开过或重复调用都回 `ok:true`。
#[no_mangle]
pub extern "C" fn zt_core_db_close() -> *mut c_char {
    guarded(|| {
        db_slot().take();
        ack_ok()
    })
}

/// 读一个偏好键。键不存在回 `"value": null`（不是错误）。
#[no_mangle]
pub extern "C" fn zt_core_db_prefs_get(key: *const c_char) -> *mut c_char {
    guarded(|| {
        let key = match c_text(key, "key") {
            Ok(key) => key,
            Err(error) => return value_error(&error),
        };
        with_conn(|conn| match prefs_get(conn, key) {
            Ok(value) => value_reply(value),
            Err(error) => value_error(&error.to_string()),
        })
        .unwrap_or_else(|| value_error(DB_CLOSED))
    })
}

/// 写一个偏好键（设备作用域，见 [`prefs`] 的说明）。值是文本；结构体请 Dart 侧先编码。
#[no_mangle]
pub extern "C" fn zt_core_db_prefs_set(key: *const c_char, value: *const c_char) -> *mut c_char {
    guarded(|| {
        let key = match c_text(key, "key") {
            Ok(key) => key,
            Err(error) => return ack_error(&error),
        };
        let value = match c_text(value, "value") {
            Ok(value) => value,
            Err(error) => return ack_error(&error),
        };
        with_conn(|conn| match prefs_set(conn, key, value) {
            Ok(()) => ack_ok(),
            Err(error) => ack_error(&error.to_string()),
        })
        .unwrap_or_else(|| ack_error(DB_CLOSED))
    })
}

/// 删一个偏好键。键本来就不存在也算成功（`ok:true`），Dart 侧不需要区分"删了/没删"。
#[no_mangle]
pub extern "C" fn zt_core_db_prefs_remove(key: *const c_char) -> *mut c_char {
    guarded(|| {
        let key = match c_text(key, "key") {
            Ok(key) => key,
            Err(error) => return ack_error(&error),
        };
        with_conn(|conn| match prefs_remove(conn, key) {
            Ok(_) => ack_ok(),
            Err(error) => ack_error(&error.to_string()),
        })
        .unwrap_or_else(|| ack_error(DB_CLOSED))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    fn c(text: &str) -> CString {
        CString::new(text).unwrap()
    }

    fn table_names(conn: &Connection) -> Vec<String> {
        let mut stmt = conn
            .prepare("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
            .unwrap();
        let names = stmt.query_map([], |r| r.get::<_, String>(0)).unwrap();
        names.collect::<Result<_, _>>().unwrap()
    }

    fn count(conn: &Connection, object_type: &str, pattern: &str) -> i64 {
        conn.query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = ?1 AND name LIKE ?2",
            rusqlite::params![object_type, pattern],
            |r| r.get(0),
        )
        .unwrap()
    }

    fn user_version(conn: &Connection) -> i64 {
        conn.query_row("PRAGMA user_version", [], |r| r.get(0))
            .unwrap()
    }

    fn temp_dir(tag: &str) -> std::path::PathBuf {
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir =
            std::env::temp_dir().join(format!("zt-core-db-{tag}-{}-{nonce}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    /// 解析一条 JSON 回包并释放指针。
    fn reply(ptr: *mut c_char) -> Value {
        assert!(!ptr.is_null(), "导出函数永远要回一个可解析的 JSON 串");
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        crate::zt_core_string_free(ptr);
        serde_json::from_str(&text)
            .unwrap_or_else(|error| panic!("ffi reply is not json ({error}): {text}"))
    }

    #[test]
    fn open_in_memory_lands_on_the_original_schema() {
        let conn = open_in_memory().unwrap();
        let mut got = table_names(&conn);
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
        // 原版断言过 6 个 idx_* 索引；v4 还带来 4 个 trg_* 触发器
        assert_eq!(count(&conn, "index", "idx_%"), 6);
        assert_eq!(count(&conn, "trigger", "trg_%"), 4);
        assert_eq!(user_version(&conn), SCHEMA_VERSION);
        assert_eq!(SCHEMA_VERSION, 4, "版本号必须与 src-tauri 一致");
        // 内存库上 journal_mode 回退成 memory，不是错误（与原版同一条路径）
        let journal: String = conn
            .query_row("PRAGMA journal_mode", [], |r| r.get(0))
            .unwrap();
        assert_eq!(journal, "memory");
        // 原版把外键约束留给数据层兜底，这里确认 pragma 真的生效
        let err = conn.execute(
            "INSERT INTO lyric_match_prefs (user_id, track_uid, updated_at) VALUES (999, 'ncm:1', 1)",
            [],
        );
        assert!(err.is_err(), "foreign_keys=ON 必须挡住孤儿行");
    }

    /// 原仓库 `src-tauri/src/db/mod.rs` 的 `foreign_keys_are_enforced`：开着外键时，
    /// 指向不存在用户的收藏必须写不进去。上一轮没有 library 模块时只能拿
    /// `lyric_match_prefs` 代验（见上面那条），现在按原样搬回来。
    #[test]
    fn foreign_keys_are_enforced() {
        let conn = open_in_memory().unwrap();
        let err = add_favorite(
            &conn,
            999,
            &build_track_uid(TrackSource::Netease, "1"),
            &FavoriteMeta {
                title: "t".into(),
                artist: "a".into(),
                album: String::new(),
                duration_ms: 1000,
                cover_url: String::new(),
            },
            1,
        );
        assert!(
            err.is_err(),
            "foreign_keys=ON must reject an orphan favorite row"
        );
    }

    /// 四个模块在同一个连接上串一遍：注册 → 收藏 → 歌单 → 出站队列 → 歌词偏好。
    /// 各模块自己的测试都只用自己那几张表，这条守的是"共用一根连接、共用一套
    /// `user_id` 时互不冲突"，尤其是不撞上 `prefs` 那行 `DEVICE_USER_ID` 宿主行。
    #[test]
    fn every_module_cooperates_on_one_connection() {
        let conn = open_in_memory().unwrap();
        prefs_set(&conn, "theme", "dark").unwrap(); // 先落一行设备宿主（id = -1）

        let user = create_user(&conn, "solo@x.com", "correct-horse-9", "独", 1).unwrap();
        assert!(user > 0, "自增 id 必须是正数，才不会撞上 DEVICE_USER_ID");
        assert_eq!(
            list_users(&conn).unwrap().len(),
            1,
            "设备宿主行不进账号列表"
        );

        let uid = build_track_uid(TrackSource::WebDav, "https://h:8443/a.mp3");
        let meta = FavoriteMeta {
            title: "曲".into(),
            artist: "人".into(),
            album: String::new(),
            duration_ms: 2000,
            cover_url: String::new(),
        };
        add_favorite(&conn, user, &uid, &meta, 2).unwrap();
        assert!(is_favorite(&conn, user, &uid).unwrap());

        let playlist = create_playlist(&conn, user, "混排", 3).unwrap();
        add_playlist_track(&conn, playlist, &uid, None, &meta, 4).unwrap();
        assert_eq!(list_playlist_tracks(&conn, playlist).unwrap().len(), 1);

        enqueue(
            &conn,
            user,
            OutboxTarget::Favorites,
            1,
            OutboxOp::Upsert,
            "{}",
            5,
        )
        .unwrap();
        assert_eq!(pending_count(&conn, user).unwrap(), 1);
        assert_eq!(peek_pending(&conn, user, 10).unwrap().len(), 1);

        set_lyric_pref(&conn, user, &uid, "ncm", "ncm:1", 100, true, 6).unwrap();
        assert_eq!(
            get_lyric_pref(&conn, user, &uid)
                .unwrap()
                .map(|p| p.binding_id),
            Some("ncm:1".to_string())
        );

        // 删号（软删）只关掉登录入口：数据层按 `user_id` 查的接口照常返回数据，
        // "换人登录后看不到上一个人的收藏"是上层用会话里的 user_id 保证的，不是这里。
        assert!(delete_user(&conn, user, 7).unwrap());
        assert_eq!(
            authenticate(&conn, "solo@x.com", "correct-horse-9").err(),
            Some(AccountError::UnknownAccount)
        );
        assert!(list_users(&conn).unwrap().is_empty());
        assert_eq!(
            list_favorites(&conn, user).unwrap().len(),
            1,
            "收藏行本身没被软删，仍按 user_id 可查"
        );
        assert_eq!(
            pending_count(&conn, user).unwrap(),
            1,
            "待同步的数据不因删号而消失"
        );
        // 只有硬删（schema 的 ON DELETE CASCADE）才真的收走
        conn.execute(
            "DELETE FROM local_users WHERE id = ?1",
            rusqlite::params![user],
        )
        .unwrap();
        assert!(list_favorites(&conn, user).unwrap().is_empty());
        assert_eq!(pending_count(&conn, user).unwrap(), 0);
    }

    #[test]
    fn migrate_twice_is_a_no_op() {
        let conn = open_in_memory().unwrap();
        migrate(&conn).expect("second migrate must be a no-op");
        migrate(&conn).expect("third migrate must be a no-op");
        assert_eq!(count(&conn, "index", "idx_%"), 6);
        assert_eq!(count(&conn, "trigger", "trg_%"), 4);
        assert_eq!(table_names(&conn).len(), 7);
        assert_eq!(user_version(&conn), SCHEMA_VERSION);
    }

    #[test]
    fn open_at_creates_a_migrated_file_db() {
        let dir = temp_dir("open-at");
        let path = dir.join("library.sqlite3");
        assert!(!path.exists());
        {
            let conn = open_at(&path).unwrap();
            prefs_set(&conn, "theme", "dark").unwrap();
            assert_eq!(user_version(&conn), SCHEMA_VERSION);
        }
        assert!(path.exists(), "文件库要真的落盘");
        {
            let conn = open_at(&path).unwrap();
            assert_eq!(prefs_get(&conn, "theme").unwrap().as_deref(), Some("dark"));
            let journal: String = conn
                .query_row("PRAGMA journal_mode", [], |r| r.get(0))
                .unwrap();
            assert_eq!(journal, "wal", "文件库要走 WAL，与原版一致");
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn an_old_database_is_upgraded_step_by_step() {
        // 手搭一个停在 v1 的库（没有 is_manual 列），让它经 open_at 升上来，
        // 验的是真迁移路径而不是新建路径。
        let dir = temp_dir("upgrade");
        let path = dir.join("old.sqlite3");
        {
            let conn = Connection::open(&path).unwrap();
            conn.execute_batch(schema::V1).unwrap();
            conn.pragma_update(None, "user_version", 1).unwrap();
            conn.execute(
                "INSERT INTO local_users (id, email, password_hash, prefs_json, created_at, updated_at) VALUES (1, 'old@x.com', 'x', '{\"theme\":\"light\"}', 1, 1)",
                [],
            )
            .unwrap();
        }
        {
            let conn = open_at(&path).unwrap();
            assert_eq!(user_version(&conn), SCHEMA_VERSION);
            let is_manual: i64 = conn
                .query_row("SELECT is_manual FROM lyric_match_prefs LIMIT 1", [], |r| {
                    r.get(0)
                })
                .unwrap_or(-1);
            assert_eq!(is_manual, -1, "v2 的列要存在；表是空的所以取不到行");
            assert!(count(&conn, "trigger", "trg_%") == 4, "v4 的触发器要补齐");
            assert_eq!(
                prefs_get_for(&conn, 1, "theme").unwrap().as_deref(),
                Some("light"),
                "老库里已有的 prefs_json 必须原样读到，迁移不能顺手覆盖"
            );
            assert_eq!(
                prefs_get(&conn, "theme").unwrap(),
                None,
                "设备作用域读的是 {DEVICE_USER_ID} 号行，不该看到真实账号 1 的偏好"
            );
        }
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// 全局连接是进程级状态，所有走 ABI 的断言都排在同一个测试里按顺序跑，
    /// 再叠上 [`ffi_test_guard`] 与 `db::ffi` 那条 ABI 用例互斥（cargo 的测试线程是并行的）。
    #[test]
    fn ffi_surface_covers_open_prefs_and_close() {
        let _serial = ffi_test_guard();

        // 1) 未 open 之前，prefs 读写必须 ok:false（且不能 panic）
        let value = reply(zt_core_db_prefs_get(c("theme").as_ptr()));
        assert_eq!(value["ok"], json!(false), "{value}");
        assert_eq!(value["value"], Value::Null);
        assert!(
            value["error"].as_str().unwrap().contains("not open"),
            "{value}"
        );
        assert_eq!(
            reply(zt_core_db_prefs_set(
                c("theme").as_ptr(),
                c("dark").as_ptr()
            ))["ok"],
            json!(false)
        );
        assert_eq!(
            reply(zt_core_db_prefs_remove(c("theme").as_ptr()))["ok"],
            json!(false)
        );
        // close 幂等，没开过也算成功
        assert_eq!(reply(zt_core_db_close())["ok"], json!(true));

        // 2) 非法入参：空指针与非 UTF-8 都不许穿过去
        assert_eq!(reply(zt_core_db_open(std::ptr::null()))["ok"], json!(false));
        let bad_utf8 = CString::new(b"bad\xff\xfe".to_vec()).unwrap();
        assert_eq!(
            reply(zt_core_db_open(bad_utf8.as_ptr()))["error"]
                .as_str()
                .unwrap(),
            "path is not valid UTF-8"
        );
        let memory = c(":memory:");
        assert_eq!(reply(zt_core_db_open(memory.as_ptr()))["ok"], json!(true));
        assert_eq!(
            reply(zt_core_db_prefs_get(std::ptr::null()))["error"]
                .as_str()
                .unwrap(),
            "key is a null pointer"
        );
        assert_eq!(
            reply(zt_core_db_prefs_set(c("k").as_ptr(), std::ptr::null()))["error"]
                .as_str()
                .unwrap(),
            "value is a null pointer"
        );

        // 3) set / get 往返
        assert_eq!(
            reply(zt_core_db_prefs_set(
                c("theme").as_ptr(),
                c("深色").as_ptr()
            ))["ok"],
            json!(true)
        );
        assert_eq!(
            reply(zt_core_db_prefs_get(c("theme").as_ptr())),
            json!({ "ok": true, "value": "深色" })
        );
        assert_eq!(
            reply(zt_core_db_prefs_set(
                c("theme").as_ptr(),
                c("light").as_ptr()
            ))["ok"],
            json!(true)
        );
        assert_eq!(
            reply(zt_core_db_prefs_get(c("theme").as_ptr()))["value"],
            json!("light")
        );
        // 不存在的键：ok:true + value null
        assert_eq!(
            reply(zt_core_db_prefs_get(c("nope").as_ptr())),
            json!({ "ok": true, "value": null })
        );
        // 空串 path 也走内存库（覆盖后上一根连接丢掉）
        let empty = c("");
        assert_eq!(reply(zt_core_db_open(empty.as_ptr()))["ok"], json!(true));
        assert_eq!(
            reply(zt_core_db_prefs_get(c("theme").as_ptr()))["value"],
            Value::Null
        );

        // 4) 非法键
        let value = reply(zt_core_db_prefs_set(c("").as_ptr(), c("v").as_ptr()));
        assert_eq!(value["ok"], json!(false), "{value}");
        assert!(
            value["error"]
                .as_str()
                .unwrap()
                .contains("invalid preference key"),
            "{value}"
        );
        assert_eq!(
            reply(zt_core_db_prefs_get(c("a\nb").as_ptr()))["ok"],
            json!(false)
        );
        let too_long = c(&"k".repeat(MAX_PREF_KEY_LEN + 1));
        assert_eq!(
            reply(zt_core_db_prefs_set(too_long.as_ptr(), c("v").as_ptr()))["ok"],
            json!(false)
        );

        // 5) 文件库：值要活过 close
        let dir = temp_dir("ffi");
        let file = dir.join("ffi.sqlite3");
        let file_text = CString::new(file.to_string_lossy().as_bytes().to_vec()).unwrap();
        assert_eq!(
            reply(zt_core_db_open(file_text.as_ptr()))["ok"],
            json!(true)
        );
        assert_eq!(
            reply(zt_core_db_prefs_set(
                c("from_disk").as_ptr(),
                c("1").as_ptr()
            ))["ok"],
            json!(true)
        );
        assert_eq!(
            reply(zt_core_db_prefs_remove(c("from_disk").as_ptr()))["ok"],
            json!(true)
        );
        assert_eq!(reply(zt_core_db_close())["ok"], json!(true));
        assert_eq!(
            reply(zt_core_db_open(file_text.as_ptr()))["ok"],
            json!(true)
        );
        assert_eq!(
            reply(zt_core_db_prefs_get(c("from_disk").as_ptr()))["value"],
            Value::Null
        );

        // 6) close 之后一切回到"未 open"
        assert_eq!(reply(zt_core_db_close())["ok"], json!(true));
        assert_eq!(
            reply(zt_core_db_prefs_get(c("from_disk").as_ptr()))["ok"],
            json!(false)
        );
        assert_eq!(reply(zt_core_db_close())["ok"], json!(true));

        // 7) 坏文件：open 必须失败，且不能把全局连接置上
        let garbage_dir = temp_dir("garbage");
        let garbage = garbage_dir.join("not-a-db.sqlite");
        std::fs::write(&garbage, vec![b'z'; 4096]).unwrap();
        let garbage_text = CString::new(garbage.to_string_lossy().as_bytes().to_vec()).unwrap();
        let value = reply(zt_core_db_open(garbage_text.as_ptr()));
        assert_eq!(value["ok"], json!(false), "{value}");
        assert!(
            value["error"]
                .as_str()
                .unwrap()
                .contains("failed to open database"),
            "{value}"
        );
        assert_eq!(
            reply(zt_core_db_prefs_get(c("theme").as_ptr()))["ok"],
            json!(false)
        );
        // 缺目录同样干净失败（open 不负责创建目录）
        let missing = CString::new(
            garbage_dir
                .join("nope")
                .join("x.sqlite")
                .to_string_lossy()
                .as_bytes()
                .to_vec(),
        )
        .unwrap();
        assert_eq!(reply(zt_core_db_open(missing.as_ptr()))["ok"], json!(false));

        let _ = std::fs::remove_dir_all(&dir);
        let _ = std::fs::remove_dir_all(&garbage_dir);
    }
}
