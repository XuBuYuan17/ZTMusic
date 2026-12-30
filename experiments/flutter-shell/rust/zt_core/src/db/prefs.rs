//! 偏好存取，两块内容：
//!
//! 1. 歌词匹配偏好（`src-tauri/src/db/prefs.rs` 的逐字搬迁，含原版单元测试）：
//!    按 `track_uid` 记住歌词来源与毫秒级偏移。优先级判定本身在原仓库的
//!    `crate::lyrics_pref`，本轮没搬过来，这里只负责存取（以及"自动记忆不得覆盖
//!    手动绑定"这条数据层约束）。
//! 2. 键值偏好（实验壳新增，见下方分节注释）：设备级 `set/get/remove`，落在
//!    原 schema 已有的 `local_users.prefs_json` 上，不新增表、不改列。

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

pub fn get_lyric_pref(
    conn: &Connection,
    user_id: i64,
    track_uid: &str,
) -> SqlResult<Option<LyricPref>> {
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

// ---------------------------------------------------------------------------
// 键值偏好（实验壳新增，原仓库此刻还没有读写它的代码）
// ---------------------------------------------------------------------------
//
// 原 schema 的 V1 就给 `local_users` 留了 `prefs_json TEXT NOT NULL DEFAULT '{}'`，
// 即"一个账号一份 JSON 对象"。这里按同一模型提供键值读写，不新增表、不改列，
// `SCHEMA_VERSION` 仍是 4。三条刻意的约定：
//
// - **整段 blob 读-改-写**：一次 `set` 读回 JSON 对象、改一个键、写回。单连接
//   （上层 `Mutex` 串行）下不存在丢键的并发窗口，也不用依赖 SQLite 的 JSON1 扩展。
// - **值按 JSON 字符串存**：`get` 原样回文本，与 C ABI 的 `value: string|null` 对齐。
//   Dart 侧要存结构体就自己 `jsonEncode` 后再 set，避免 "30" 究竟是字符串 30 还是
//   数字 30 这种来回猜测。
// - **设备级作用域 = `DEVICE_USER_ID`**：M3 这一步还没有账号模块，`zt_core_db_prefs_*`
//   固定读写这一行。它是软删态（`deleted_at = created_at`），将来 accounts.rs 搬过来后
//   `list_users()` / `authenticate()` 都会天然跳过它，不会冒出一个可登录的幽灵账号；
//   而 `prefs_*` 按 id 直读直写，不看 `deleted_at`。

use serde_json::{Map, Value};

/// 设备级偏好的宿主行（见上面的说明）。
///
/// 取 `-1` 而不是 `1`：`local_users.id` 是 `INTEGER PRIMARY KEY AUTOINCREMENT`，
/// 自增只会给正数，负数行永远撞不上真实账号。写成 1 的话，第一个注册的账号就是 1 号行，
/// 设备偏好会和它的 `prefs_json` 共用一行（本轮测试就是这么炸出来的）。
/// 显式插入 `-1` 也不会把 `sqlite_sequence` 抬高，正数序列照常从 1 开始。
pub const DEVICE_USER_ID: i64 = -1;
/// 偏好行占用的邮箱，只为满足 `email NOT NULL UNIQUE`，不代表一个能登录的账号。
/// `pub(crate)`：`accounts.rs` 的测试要拿它确认这行不会从账号列表里冒出来。
pub(crate) const DEVICE_PREFS_EMAIL: &str = "device@zheting.local";
/// 键长上限：偏好键是代码里写死的标识符，超长基本等于调用方把整段文本塞进来了。
pub const MAX_PREF_KEY_LEN: usize = 128;

/// 键值偏好层的错误。`Sqlite` 变体保留原始报错文本，ABI 层直接回给 Dart。
#[derive(Debug)]
pub enum DbError {
    /// 空白、超长或含控制字符的键。
    InvalidKey(String),
    /// `prefs_json` 不是合法的 JSON 对象：宁可报错，不静默把用户的偏好清掉。
    CorruptPrefs(String),
    /// 指定 `user_id` 的行不存在。
    UnknownUser(i64),
    Sqlite(rusqlite::Error),
}

impl From<rusqlite::Error> for DbError {
    fn from(error: rusqlite::Error) -> Self {
        DbError::Sqlite(error)
    }
}

impl std::fmt::Display for DbError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            DbError::InvalidKey(key) => write!(f, "invalid preference key: {key}"),
            DbError::CorruptPrefs(e) => write!(f, "stored prefs_json is unreadable: {e}"),
            DbError::UnknownUser(id) => write!(f, "no local user with id {id}"),
            DbError::Sqlite(e) => write!(f, "database error: {e}"),
        }
    }
}

impl std::error::Error for DbError {}

/// 键的合法性。按字符数不看字节（中文键不算超长），拒绝空白、超长与控制字符。
fn validate_key(key: &str) -> Result<(), DbError> {
    if key.trim().is_empty() {
        return Err(DbError::InvalidKey("key is empty".into()));
    }
    if key.chars().count() > MAX_PREF_KEY_LEN {
        return Err(DbError::InvalidKey(format!(
            "key longer than {MAX_PREF_KEY_LEN} characters"
        )));
    }
    if key.chars().any(char::is_control) {
        return Err(DbError::InvalidKey(
            "key contains control characters".into(),
        ));
    }
    Ok(())
}

/// 毫秒时间戳。`pub(crate)` 是给 `db::ffi` 的 C ABI 层复用的：数据层一律由调用方给时间，
/// 但过 FFI 时不可能让 Dart 传时钟，就由这一层取。
pub(crate) fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        // 系统时钟被调到 1970 之前：用 0 而不是 panic，SQLite 那边只是时间戳没意义。
        .unwrap_or(0)
}

/// 报错文案用的类型名（serde_json 没公开 `type_str`，自己列一遍，顺带保证不会把整段
/// blob 印进错误串里）。
fn value_kind(value: &Value) -> &'static str {
    match value {
        Value::Null => "null",
        Value::Bool(_) => "a boolean",
        Value::Number(_) => "a number",
        Value::String(_) => "a string",
        Value::Array(_) => "an array",
        Value::Object(_) => "an object",
    }
}

/// 读某账号的偏好对象。`None` 表示这一行还不存在（不是"偏好为空"）。
fn load_prefs_map(conn: &Connection, user_id: i64) -> Result<Option<Map<String, Value>>, DbError> {
    let blob = match conn.query_row(
        "SELECT prefs_json FROM local_users WHERE id = ?1",
        params![user_id],
        |row| row.get::<_, String>(0),
    ) {
        Ok(blob) => blob,
        Err(rusqlite::Error::QueryReturnedNoRows) => return Ok(None),
        Err(error) => return Err(error.into()),
    };
    match serde_json::from_str::<Value>(&blob) {
        Ok(Value::Object(map)) => Ok(Some(map)),
        Ok(other) => Err(DbError::CorruptPrefs(format!(
            "prefs_json holds {}, expected an object",
            value_kind(&other)
        ))),
        Err(error) => Err(DbError::CorruptPrefs(error.to_string())),
    }
}

/// 写回整段偏好对象。返回是否真的落到了一行上（行被删干净时是 `false`）。
fn store_prefs_map(
    conn: &Connection,
    user_id: i64,
    map: &Map<String, Value>,
    now_ms: i64,
) -> Result<bool, DbError> {
    let blob = serde_json::to_string(map)
        // Map<String, Value> 的序列化不会失败，兜底退回默认值而不是把库写成半截。
        .unwrap_or_else(|_| "{}".to_string());
    let changed = conn.execute(
        "UPDATE local_users SET prefs_json = ?2, updated_at = ?3 WHERE id = ?1",
        params![user_id, blob, now_ms],
    )?;
    Ok(changed > 0)
}

/// 非字符串值（外部工具改过库时会出现）按紧凑 JSON 文本回，保证 ABI 的 `value` 恒为字符串。
fn value_to_text(value: &Value) -> String {
    match value {
        Value::String(text) => text.clone(),
        other => other.to_string(),
    }
}

/// 设备偏好宿主行：不存在就建一行软删态的壳（`deleted_at = created_at`）。
/// 用 `INSERT OR IGNORE`，并发或重复调用都是 no-op。
fn ensure_device_row(conn: &Connection) -> Result<(), DbError> {
    let stamp = now_ms();
    conn.execute(
        "INSERT OR IGNORE INTO local_users (id, email, display_name, password_hash, prefs_json, created_at, updated_at, deleted_at)
         VALUES (?1, ?2, '', '', '{}', ?3, ?3, ?3)",
        params![DEVICE_USER_ID, DEVICE_PREFS_EMAIL, stamp],
    )?;
    Ok(())
}

/// 读一个键。键不存在、或宿主账号不存在，都回 `Ok(None)`（ABI 里是 `value: null`）。
pub fn prefs_get(conn: &Connection, key: &str) -> Result<Option<String>, DbError> {
    prefs_get_for(conn, DEVICE_USER_ID, key)
}

/// 写一个键（存在即覆盖）。设备作用域，宿主行不存在时自动建出来。
pub fn prefs_set(conn: &Connection, key: &str, value: &str) -> Result<(), DbError> {
    validate_key(key)?;
    let stamp = now_ms();
    if !prefs_set_for(conn, DEVICE_USER_ID, key, value, stamp)? {
        ensure_device_row(conn)?;
        if !prefs_set_for(conn, DEVICE_USER_ID, key, value, stamp)? {
            return Err(DbError::UnknownUser(DEVICE_USER_ID));
        }
    }
    Ok(())
}

/// 删一个键。返回是否真的删掉了（键本来就不存在回 `false`，不报错）。
pub fn prefs_remove(conn: &Connection, key: &str) -> Result<bool, DbError> {
    validate_key(key)?;
    prefs_remove_for(conn, DEVICE_USER_ID, key, now_ms())
}

/// [`prefs_get`] 的按账号版本（阶段 2 接上 accounts 后走这条）。
pub fn prefs_get_for(
    conn: &Connection,
    user_id: i64,
    key: &str,
) -> Result<Option<String>, DbError> {
    validate_key(key)?;
    let Some(map) = load_prefs_map(conn, user_id)? else {
        return Ok(None);
    };
    Ok(map.get(key).map(value_to_text))
}

/// [`prefs_set`] 的按账号版本。`now_ms` 由调用方给，与原版 db 层一致（数据层不自己取时间）。
/// 返回 `false` 表示这个 `user_id` 没有行——不会替调用方造账号。
pub fn prefs_set_for(
    conn: &Connection,
    user_id: i64,
    key: &str,
    value: &str,
    now_ms: i64,
) -> Result<bool, DbError> {
    validate_key(key)?;
    let Some(mut map) = load_prefs_map(conn, user_id)? else {
        return Ok(false);
    };
    map.insert(key.to_string(), Value::String(value.to_string()));
    store_prefs_map(conn, user_id, &map, now_ms)
}

/// [`prefs_remove`] 的按账号版本。返回 `false` 表示键本来就不在（或账号没有行）。
pub fn prefs_remove_for(
    conn: &Connection,
    user_id: i64,
    key: &str,
    now_ms: i64,
) -> Result<bool, DbError> {
    validate_key(key)?;
    let Some(mut map) = load_prefs_map(conn, user_id)? else {
        return Ok(false);
    };
    if map.remove(key).is_none() {
        return Ok(false);
    }
    store_prefs_map(conn, user_id, &map, now_ms)
}

#[cfg(test)]
mod kv_tests {
    use super::*;
    use rusqlite::Connection;

    fn seeded_user() -> (Connection, i64) {
        let conn = crate::db::test_conn().unwrap();
        conn.execute(
            "INSERT INTO local_users (email, password_hash, created_at, updated_at) VALUES ('kv@e.com','x',1,1)",
            [],
        )
        .unwrap();
        let id = conn.last_insert_rowid();
        (conn, id)
    }

    #[test]
    fn device_row_is_created_lazily_and_stays_soft_deleted() {
        let conn = crate::db::test_conn().unwrap();
        // 新库没有任何行，读不存在的键不该报错，也不该顺手建行
        assert_eq!(prefs_get(&conn, "theme").unwrap(), None);
        let rows: i64 = conn
            .query_row("SELECT COUNT(*) FROM local_users", [], |r| r.get(0))
            .unwrap();
        assert_eq!(rows, 0, "a read must not create the device row");

        prefs_set(&conn, "theme", "dark").unwrap();
        let (deleted_at, password_hash): (Option<i64>, String) = conn
            .query_row(
                "SELECT deleted_at, password_hash FROM local_users WHERE id = ?1",
                params![DEVICE_USER_ID],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert!(
            deleted_at.is_some(),
            "设备行必须是软删态，否则 accounts 搬过来后会列出幽灵账号"
        );
        assert!(password_hash.is_empty());

        // 幂等：再来一次不该插出第二行
        prefs_set(&conn, "quality", "320").unwrap();
        let rows: i64 = conn
            .query_row("SELECT COUNT(*) FROM local_users", [], |r| r.get(0))
            .unwrap();
        assert_eq!(rows, 1);
    }

    #[test]
    fn round_trip_set_get_update_remove() {
        let conn = crate::db::test_conn().unwrap();
        prefs_set(&conn, "theme", "dark").unwrap();
        assert_eq!(prefs_get(&conn, "theme").unwrap().as_deref(), Some("dark"));

        prefs_set(&conn, "theme", "light").unwrap();
        assert_eq!(prefs_get(&conn, "theme").unwrap().as_deref(), Some("light"));

        assert!(prefs_remove(&conn, "theme").unwrap());
        assert_eq!(prefs_get(&conn, "theme").unwrap(), None);
        assert!(!prefs_remove(&conn, "theme").unwrap(), "重复删除返回 false");
    }

    #[test]
    fn keys_share_one_json_object() {
        let conn = crate::db::test_conn().unwrap();
        prefs_set(&conn, "b", "2").unwrap();
        prefs_set(&conn, "a", "1").unwrap();
        let blob: String = conn
            .query_row(
                "SELECT prefs_json FROM local_users WHERE id = ?1",
                params![DEVICE_USER_ID],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(
            blob, r#"{"a":"1","b":"2"}"#,
            "整段 blob 是 JSON 对象，键有序可比对"
        );

        // 删一个键不能带走另一个
        assert!(prefs_remove(&conn, "a").unwrap());
        assert_eq!(prefs_get(&conn, "b").unwrap().as_deref(), Some("2"));
    }

    #[test]
    fn values_survive_unicode_quotes_and_newlines() {
        let conn = crate::db::test_conn().unwrap();
        let tricky = "说 \"引号\" 与\n换行 \\ 反斜杠   ";
        prefs_set(&conn, "tricky", tricky).unwrap();
        assert_eq!(prefs_get(&conn, "tricky").unwrap().as_deref(), Some(tricky));
        // 数字/布尔外观的文本按字符串往返，不被重新解释成别的类型
        prefs_set(&conn, "numericish", "30").unwrap();
        assert_eq!(
            prefs_get(&conn, "numericish").unwrap().as_deref(),
            Some("30")
        );
    }

    #[test]
    fn invalid_keys_are_rejected_without_touching_the_blob() {
        let conn = crate::db::test_conn().unwrap();
        prefs_set(&conn, "ok", "1").unwrap();
        let before: String = conn
            .query_row(
                "SELECT prefs_json FROM local_users WHERE id = ?1",
                params![DEVICE_USER_ID],
                |r| r.get(0),
            )
            .unwrap();

        for bad in ["", " ", "\n", "\u{1}x", &"k".repeat(MAX_PREF_KEY_LEN + 1)] {
            assert!(
                matches!(prefs_set(&conn, bad, "v"), Err(DbError::InvalidKey(_))),
                "must reject {bad:?}"
            );
            assert!(matches!(prefs_get(&conn, bad), Err(DbError::InvalidKey(_))));
            assert!(matches!(
                prefs_remove(&conn, bad),
                Err(DbError::InvalidKey(_))
            ));
        }
        let after: String = conn
            .query_row(
                "SELECT prefs_json FROM local_users WHERE id = ?1",
                params![DEVICE_USER_ID],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(before, after, "非法键必须挡在写库之前");

        // 长度正好卡在上限的键是合法的（上面拒的是 +1）
        let edge = "k".repeat(MAX_PREF_KEY_LEN);
        assert!(prefs_set(&conn, &edge, "v").is_ok());
        assert_eq!(prefs_get(&conn, &edge).unwrap().as_deref(), Some("v"));
    }

    #[test]
    fn corrupt_blob_fails_closed() {
        let conn = crate::db::test_conn().unwrap();
        prefs_set(&conn, "theme", "dark").unwrap();
        conn.execute(
            "UPDATE local_users SET prefs_json = 'not json' WHERE id = ?1",
            params![DEVICE_USER_ID],
        )
        .unwrap();
        // 坏了要报错，不能当成"空偏好"然后写回 `{}` 把数据抹了
        assert!(matches!(
            prefs_get(&conn, "theme"),
            Err(DbError::CorruptPrefs(_))
        ));
        assert!(matches!(
            prefs_set(&conn, "theme", "light"),
            Err(DbError::CorruptPrefs(_))
        ));
        let still: String = conn
            .query_row(
                "SELECT prefs_json FROM local_users WHERE id = ?1",
                params![DEVICE_USER_ID],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(still, "not json", "失败的写不能覆盖原值");

        // 合法 JSON 但不是对象（数组/标量）同样拒绝
        conn.execute(
            "UPDATE local_users SET prefs_json = '[]' WHERE id = ?1",
            params![DEVICE_USER_ID],
        )
        .unwrap();
        assert!(matches!(
            prefs_remove(&conn, "theme"),
            Err(DbError::CorruptPrefs(_))
        ));
    }

    #[test]
    fn non_string_values_read_back_as_json_text() {
        let conn = crate::db::test_conn().unwrap();
        prefs_set(&conn, "keep", "yes").unwrap();
        conn.execute(
            "UPDATE local_users SET prefs_json = '{\"n\":30,\"on\":true,\"obj\":{\"a\":1}}' WHERE id = ?1",
            params![DEVICE_USER_ID],
        )
        .unwrap();
        assert_eq!(prefs_get(&conn, "n").unwrap().as_deref(), Some("30"));
        assert_eq!(prefs_get(&conn, "on").unwrap().as_deref(), Some("true"));
        assert_eq!(
            prefs_get(&conn, "obj").unwrap().as_deref(),
            Some(r#"{"a":1}"#)
        );
        assert_eq!(prefs_get(&conn, "missing").unwrap(), None);
    }

    #[test]
    fn per_user_scope_does_not_invent_accounts() {
        let (conn, user) = seeded_user();
        assert!(
            !prefs_set_for(&conn, user + 999, "theme", "dark", 5).unwrap(),
            "没有这行就不替调用方造账号"
        );
        assert_eq!(
            prefs_get_for(&conn, user + 999, "theme").unwrap(),
            None,
            "不存在的账号读出来是空，不是错误"
        );

        assert!(prefs_set_for(&conn, user, "theme", "dark", 5).unwrap());
        let (blob, updated_at): (String, i64) = conn
            .query_row(
                "SELECT prefs_json, updated_at FROM local_users WHERE id = ?1",
                params![user],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .unwrap();
        assert_eq!(blob, r#"{"theme":"dark"}"#);
        assert_eq!(updated_at, 5, "写偏好要推进 updated_at，时间戳由调用方给");

        // 设备作用域与账号作用域互不干扰
        assert_eq!(prefs_get(&conn, "theme").unwrap(), None);
        assert!(prefs_remove_for(&conn, user, "theme", 6).unwrap());
        assert_eq!(prefs_get_for(&conn, user, "theme").unwrap(), None);
    }

    #[test]
    fn prefs_survive_a_reopen_of_the_same_file() {
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir =
            std::env::temp_dir().join(format!("zt-core-prefs-{}-{nonce}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("library.sqlite3");
        {
            let conn = crate::db::open_at(&path).unwrap();
            prefs_set(&conn, "theme", "dark").unwrap();
            prefs_set(&conn, "lyric_font", "20").unwrap();
        }
        {
            let conn = crate::db::open_at(&path).unwrap();
            assert_eq!(prefs_get(&conn, "theme").unwrap().as_deref(), Some("dark"));
            assert!(prefs_remove(&conn, "theme").unwrap());
            assert_eq!(prefs_get(&conn, "theme").unwrap(), None);
            assert_eq!(
                prefs_get(&conn, "lyric_font").unwrap().as_deref(),
                Some("20")
            );
        }
        let _ = std::fs::remove_dir_all(&dir);
    }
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
            LyricPref {
                source_kind: "qq".into(),
                binding_id: "mid-77".into(),
                offset_ms: 250,
                is_manual: false,
                updated_at: 20
            }
        );

        let count: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM lyric_match_prefs WHERE user_id = ?1",
                params![user],
                |r| r.get(0),
            )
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
        assert!(
            get_lyric_pref(&conn, user, "ncm:1")
                .unwrap()
                .unwrap()
                .is_manual
        );
        set_lyric_pref(&conn, user, "ncm:2", "qq", "qq:9", 0, false, 11).unwrap();
        assert!(
            !get_lyric_pref(&conn, user, "ncm:2")
                .unwrap()
                .unwrap()
                .is_manual,
            "列是 INTEGER，读回来必须归一成 bool"
        );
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
            LyricPref {
                source_kind: "kugou".into(),
                binding_id: "kg:77".into(),
                offset_ms: 800,
                is_manual: true,
                updated_at: 10
            },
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
        assert_eq!(
            (
                pref.source_kind.as_str(),
                pref.binding_id.as_str(),
                pref.offset_ms,
                pref.updated_at
            ),
            ("qq", "qq:5", -1200, 30)
        );
        assert!(!pref.is_manual);
    }

    #[test]
    fn auto_memory_creates_the_row_when_absent() {
        let conn = crate::db::test_conn().unwrap();
        let user = seed_user(&conn);
        assert!(remember_auto_pref(&conn, user, "ncm:9", "bili", "bili:x", 40).unwrap());
        let pref = get_lyric_pref(&conn, user, "ncm:9").unwrap().unwrap();
        assert_eq!(
            (pref.binding_id.as_str(), pref.offset_ms, pref.is_manual),
            ("bili:x", 0, false)
        );
    }
}
