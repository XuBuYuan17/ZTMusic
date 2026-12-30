//! 本地账号：口令**只存 argon2id 摘要**，任何路径都不落明文。
//!
//! 摘要用 PHC 字符串存（`$argon2id$v=19$m=19456,t=2,p=1$盐$摘要`），参数自带在串里，
//! 将来提高成本参数时旧账号仍可校验、按登录 Success 渐进重哈希。
//!
//! 威胁模型说清楚：这是**单用户设备上的本地库**。argon2id 挡的是"拿到 db 文件的
//! 离线暴破"，挡不住已经能调试进程的恶意软件；真正的账号凭证（MUSIC_U）目前
//! 仍是明文存在应用数据目录里（与 `bilibili.rs` 的会话文件同级），那部分的加密
//! 归 PR-D 之后的登录改造，不在本文件范围内假装已解决。
//!
//! 本文件是 `src-tauri/src/db/accounts.rs` 的逐字搬迁，函数体一字未改。唯一的差别在
//! 最外层：原版测试用 `crate::db::Db::open()` 拿包装连接，实验壳没有 `tauri::State` 那层
//! `Db`，改成 [`crate::db::open_at`] 直接得到 `Connection`。另外补了一条与实验壳
//! `prefs::DEVICE_USER_ID` 的交叉断言（见测试末尾），原版没有这条。

use std::time::{SystemTime, UNIX_EPOCH};

use argon2::{
    password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString},
    Argon2,
};
use rusqlite::{params, Connection, Result as SqlResult};

/// 最短口令。按"攻击者拿到库文件离线暴破"估：8 位混合字符的搜索空间配上
/// argon2id 默认参数（19MiB × 2 轮）已让单次尝试付出几十毫秒，不值得再把
/// 用户挡在注册页外。
pub const MIN_PASSWORD_LEN: usize = 8;
/// 邮箱列上限，防把整段文本塞进 UNIQUE 列。
const MAX_EMAIL_LEN: usize = 254;
const MAX_NAME_LEN: usize = 64;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LocalUser {
    pub id: i64,
    pub email: String,
    pub display_name: String,
    pub created_at: i64,
    pub updated_at: i64,
}

/// 明确分类，命令面（PR-E）可以直接按变体映射成人话，而不是解析错误字符串。
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AccountError {
    InvalidEmail,
    WeakPassword {
        min: usize,
    },
    /// 邮箱已被占用（含已软删的账号：库里数据还在，不静默复活）
    EmailTaken,
    /// 没有这个账号，或已删除
    UnknownAccount,
    WrongPassword,
    /// 存的摘要解析不了：迁移异常或库被改坏
    CorruptHash,
    Db(String),
}

/// 只映射成 `Db`：`UNIQUE` 到 `EmailTaken` 的换算放在真正关心它的那一处，
/// 免得别处的约束冲突被误报成邮箱占用。
impl From<rusqlite::Error> for AccountError {
    fn from(error: rusqlite::Error) -> Self {
        AccountError::Db(error.to_string())
    }
}

impl std::fmt::Display for AccountError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            AccountError::InvalidEmail => write!(f, "invalid email"),
            AccountError::WeakPassword { min } => {
                write!(f, "password must be at least {min} characters")
            }
            AccountError::EmailTaken => write!(f, "email already registered"),
            AccountError::UnknownAccount => write!(f, "no such account"),
            AccountError::WrongPassword => write!(f, "wrong password"),
            AccountError::CorruptHash => write!(f, "stored credential is unreadable"),
            AccountError::Db(e) => write!(f, "database error: {e}"),
        }
    }
}

/// 归一化邮箱。刻意宽松：本地应用没有邮件验证环节，误杀合法地址比收下
/// 一个奇怪地址更糟。只挡空、含空白、无 `@`、超长。
fn normalize_email(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.len() > MAX_EMAIL_LEN || !trimmed.contains('@') {
        return None;
    }
    if trimmed.chars().any(char::is_whitespace) {
        return None;
    }
    Some(trimmed.to_ascii_lowercase())
}

fn validate_password(password: &str) -> Result<(), AccountError> {
    // 按字符数而不是字节数：中文口令不该被 UTF-8 长度冤枉
    if password.chars().count() < MIN_PASSWORD_LEN {
        return Err(AccountError::WeakPassword {
            min: MIN_PASSWORD_LEN,
        });
    }
    Ok(())
}

/// 生成 argon2id 摘要串。盐每次新取，同一口令两次注册得到不同摘要。
fn password_hash(password: &str) -> Result<String, AccountError> {
    let salt = random_salt()?;
    Argon2::default()
        .hash_password(password.as_bytes(), &salt)
        .map(|hash| hash.to_string())
        .map_err(|error| AccountError::Db(format!("argon2 failed: {error}")))
}

/// 16 字节熵 → PHC 的 B64 盐（编码交给 `SaltString::encode_b64`，它自己保证字符合法）。
///
/// 刻意不用 `SaltString::generate(&mut OsRng)`：`OsRng` 需要 `rand_core` 的
/// `getrandom` 特性，而 argon2 的默认特性并不开它——现在能编过只是因为依赖树里
/// 别的 crate 顺带统一了那个特性。熵源直接走本 crate 已声明的 `getrandom`，
/// 与 `sources/netease/crypto.rs` 里的 salt 同一套兜底策略（失败退化到时间熵，
/// 不 panic、也不硬编码固定盐）。
fn random_salt() -> Result<SaltString, AccountError> {
    let mut bytes = [0u8; 16];
    if getrandom::getrandom(&mut bytes).is_err() {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        bytes = nanos.to_le_bytes();
    }
    SaltString::encode_b64(&bytes)
        .map_err(|error| AccountError::Db(format!("salt rejected: {error}")))
}

fn verify_against(stored: &str, password: &str) -> Result<(), AccountError> {
    let parsed = PasswordHash::new(stored).map_err(|_| AccountError::CorruptHash)?;
    match Argon2::default().verify_password(password.as_bytes(), &parsed) {
        Ok(()) => Ok(()),
        Err(_) => Err(AccountError::WrongPassword),
    }
}

pub fn create_user(
    conn: &Connection,
    email: &str,
    password: &str,
    display_name: &str,
    now_ms: i64,
) -> Result<i64, AccountError> {
    let email = normalize_email(email).ok_or(AccountError::InvalidEmail)?;
    validate_password(password)?;
    let name = display_name.trim();
    let name: String = name.chars().take(MAX_NAME_LEN).collect();
    let hash = password_hash(password)?;

    let inserted = conn.execute(
        "INSERT INTO local_users (email, display_name, password_hash, created_at, updated_at)
         VALUES (?1, ?2, ?3, ?4, ?4)",
        params![email, name, hash, now_ms],
    );
    match inserted {
        Ok(_) => Ok(conn.last_insert_rowid()),
        Err(error) => {
            if is_unique_violation(&error) {
                return Err(AccountError::EmailTaken);
            }
            Err(AccountError::Db(error.to_string()))
        }
    }
}

fn is_unique_violation(error: &rusqlite::Error) -> bool {
    matches!(
        error,
        rusqlite::Error::SqliteFailure(f, Some(msg)) if f.code == rusqlite::ErrorCode::ConstraintViolation && msg.contains("UNIQUE")
    )
}

/// 校验口令并返回账号。已软删的账号查不到（`UnknownAccount`），
/// 这样删除后旧口令即便正确也不能继续用。
pub fn authenticate(
    conn: &Connection,
    email: &str,
    password: &str,
) -> Result<LocalUser, AccountError> {
    let email = normalize_email(email).ok_or(AccountError::InvalidEmail)?;
    let user = find_alive_by_email(conn, &email)?.ok_or(AccountError::UnknownAccount)?;
    verify_against(&alive_hash(conn, user.id)?, password)?;
    Ok(user)
}

/// 取存活账号的摘要。查不到行就是「没有这个账号」，不能靠 `?` 把
/// `QueryReturnedNoRows` 混进通用数据库错误里。
fn alive_hash(conn: &Connection, user_id: i64) -> Result<String, AccountError> {
    match conn.query_row(
        "SELECT password_hash FROM local_users WHERE id = ?1 AND deleted_at IS NULL",
        params![user_id],
        |row| row.get::<_, String>(0),
    ) {
        Ok(stored) => Ok(stored),
        Err(rusqlite::Error::QueryReturnedNoRows) => Err(AccountError::UnknownAccount),
        Err(error) => Err(AccountError::Db(error.to_string())),
    }
}

/// 只知道 `user_id` 时的口令校验（删号、改密这类入口）。语义与 `authenticate` 一致：
/// 账号不存在或已软删一律 `UnknownAccount`，摘要坏了 `CorruptHash`。
pub fn verify_password_for(
    conn: &Connection,
    user_id: i64,
    password: &str,
) -> Result<(), AccountError> {
    verify_against(&alive_hash(conn, user_id)?, password)
}

fn find_alive_by_email(conn: &Connection, email: &str) -> SqlResult<Option<LocalUser>> {
    let mut stmt = conn.prepare(
        "SELECT id, email, display_name, created_at, updated_at
         FROM local_users WHERE email = ?1 AND deleted_at IS NULL",
    )?;
    let mut rows = stmt.query_map(params![email], row_to_user)?;
    match rows.next() {
        Some(row) => Ok(Some(row?)),
        None => Ok(None),
    }
}

fn row_to_user(row: &rusqlite::Row<'_>) -> SqlResult<LocalUser> {
    Ok(LocalUser {
        id: row.get(0)?,
        email: row.get(1)?,
        display_name: row.get(2)?,
        created_at: row.get(3)?,
        updated_at: row.get(4)?,
    })
}

pub fn list_users(conn: &Connection) -> SqlResult<Vec<LocalUser>> {
    let mut stmt = conn.prepare(
        "SELECT id, email, display_name, created_at, updated_at
         FROM local_users WHERE deleted_at IS NULL ORDER BY created_at, id",
    )?;
    // 必须先 `let` 绑住 rows 再 collect：写成 `stmt.query_map(..)?.collect()` 当尾表达式，
    // 会让 stmt 在借用仍生效时就离开作用域（E0597）。
    let rows = stmt.query_map([], row_to_user)?;
    rows.collect()
}

/// 改口令：必须先证明知道旧口令，且新摘要用**新盐**重算。
pub fn change_password(
    conn: &Connection,
    user_id: i64,
    current: &str,
    next: &str,
    now_ms: i64,
) -> Result<(), AccountError> {
    validate_password(next)?;
    verify_against(&alive_hash(conn, user_id)?, current)?;
    let hash = password_hash(next)?;
    conn.execute(
        "UPDATE local_users SET password_hash = ?2, updated_at = ?3 WHERE id = ?1 AND deleted_at IS NULL",
        params![user_id, hash, now_ms],
    )?;
    Ok(())
}

/// 软删除。返回是否真的删掉一行。
pub fn delete_user(conn: &Connection, user_id: i64, now_ms: i64) -> SqlResult<bool> {
    Ok(conn.execute(
        "UPDATE local_users SET deleted_at = ?2, updated_at = ?2 WHERE id = ?1 AND deleted_at IS NULL",
        params![user_id, now_ms],
    )? > 0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use rusqlite::Connection;

    /// 19MiB × 2 轮的 argon2id 每次约几十毫秒，一个测试里哈希几次可以接受，
    /// 但别在断言里做无谓的重复派生。
    fn conn() -> Connection {
        crate::db::test_conn().unwrap()
    }

    #[test]
    fn email_is_normalized_and_validated() {
        assert_eq!(
            normalize_email("  XuBuYuan@Ex.COM  ").as_deref(),
            Some("xubuyuan@ex.com")
        );
        assert_eq!(normalize_email("no-at-sign"), None);
        assert_eq!(normalize_email("a b@c.com"), None, "内部空白不合法");
        assert_eq!(normalize_email("   "), None);
        assert_eq!(
            normalize_email(&format!("{}@x.com", "a".repeat(MAX_EMAIL_LEN))),
            None,
            "超长拒绝"
        );

        let db = conn();
        assert_eq!(
            create_user(&db, "bad-email", "longenoughpw", "", 1),
            Err(AccountError::InvalidEmail)
        );
        assert!(create_user(&db, "ok@x.com", "longenoughpw", "", 1).is_ok());
    }

    #[test]
    fn short_passwords_are_rejected_before_any_hashing() {
        let db = conn();
        assert_eq!(
            create_user(&db, "a@x.com", "short", "", 1),
            Err(AccountError::WeakPassword {
                min: MIN_PASSWORD_LEN
            })
        );
        // 8 个字符正好卡线，且按字符数不按字节数
        assert!(create_user(&db, "a@x.com", "八个汉字的口令啊", "", 1).is_ok());
        assert_eq!(
            create_user(&db, "b@x.com", "七个汉字的口令", "", 1).err(),
            Some(AccountError::WeakPassword {
                min: MIN_PASSWORD_LEN
            })
        );
    }

    #[test]
    fn salts_are_unique_and_pad_free() {
        let mut seen = std::collections::HashSet::new();
        for _ in 0..32 {
            let salt = random_salt().unwrap();
            assert!(
                !salt.as_str().contains('='),
                "PHC 盐段不能带 = 填充：{}",
                salt.as_str()
            );
            assert!(salt
                .as_str()
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || c == '+' || c == '/'));
            assert!(
                seen.insert(salt.as_str().to_string()),
                "盐重复了：{}",
                salt.as_str()
            );
        }
        assert_eq!(seen.len(), 32);
    }

    #[test]
    fn stored_form_is_phc_and_holds_no_plaintext() {
        let db = conn();
        let password = "Correct-Horse-9";
        create_user(&db, "phc@x.com", password, "小明", 5).unwrap();
        let stored: String = db
            .query_row(
                "SELECT password_hash FROM local_users WHERE email = 'phc@x.com'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert!(stored.starts_with("$argon2id$v=19$"), "实际存的是 {stored}");
        assert!(!stored.contains(password), "摘要里绝不能出现明文");
        assert!(
            stored.split('$').count() >= 6,
            "PHC 串应带算法/版本/参数/盐/摘要"
        );
        let name: String = db
            .query_row(
                "SELECT display_name FROM local_users WHERE email = 'phc@x.com'",
                [],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(name, "小明");
    }

    #[test]
    fn same_password_hashes_differently_per_user() {
        let db = conn();
        let password = "shared-secret-pw";
        let a = create_user(&db, "a@x.com", password, "", 1).unwrap();
        let b = create_user(&db, "b@x.com", password, "", 2).unwrap();
        let hash = |id: i64| -> String {
            db.query_row(
                "SELECT password_hash FROM local_users WHERE id = ?1",
                params![id],
                |r| r.get(0),
            )
            .unwrap()
        };
        assert_ne!(hash(a), hash(b), "盐必须每次新取，否则撞库可以横向比对");
        // 同一口令两条摘要都必须能各自验通（说明盐是随摘要自解释的，不是全局常量）
        assert!(verify_against(&hash(a), password).is_ok());
        assert!(verify_against(&hash(b), password).is_ok());
        // 段序：["", "argon2id", "v=19", "m=…", "盐", "摘要"]
        assert_eq!(
            hash(a).split('$').nth(3),
            hash(b).split('$').nth(3),
            "成本参数段应一致"
        );
        assert_ne!(
            hash(a).split('$').nth(4),
            hash(b).split('$').nth(4),
            "盐段必须不同"
        );
    }

    #[test]
    fn authenticate_checks_password_and_alive_state() {
        let db = conn();
        let user = create_user(&db, "login@x.com", "right-horse-battery", "LL", 1).unwrap();
        let got = authenticate(&db, "LOGIN@X.com", "right-horse-battery").unwrap();
        assert_eq!(
            (got.id, got.email.as_str(), got.display_name.as_str()),
            (user, "login@x.com", "LL")
        );

        assert_eq!(
            authenticate(&db, "login@x.com", "wrong-password").err(),
            Some(AccountError::WrongPassword)
        );
        assert_eq!(
            authenticate(&db, "ghost@x.com", "whatever-1").err(),
            Some(AccountError::UnknownAccount)
        );
        assert_eq!(
            authenticate(&db, "bad email", "whatever-1").err(),
            Some(AccountError::InvalidEmail)
        );

        assert!(delete_user(&db, user, 10).unwrap());
        assert_eq!(
            authenticate(&db, "login@x.com", "right-horse-battery").err(),
            Some(AccountError::UnknownAccount),
            "删号后旧口令不该还能进"
        );
        assert_eq!(list_users(&db).unwrap().len(), 0);
        assert!(!delete_user(&db, user, 11).unwrap(), "重复删除返回 false");
    }

    #[test]
    fn duplicate_email_is_taken_not_resurrected() {
        let db = conn();
        let first = create_user(&db, "dup@x.com", "password-one", "", 1).unwrap();
        assert_eq!(
            create_user(&db, "DUP@x.com", "password-two", "", 2),
            Err(AccountError::EmailTaken)
        );
        // 软删后同邮箱也不能静默复活：老数据还在库里
        delete_user(&db, first, 3).unwrap();
        assert_eq!(
            create_user(&db, "dup@x.com", "password-two", "", 4),
            Err(AccountError::EmailTaken)
        );
    }

    #[test]
    fn change_password_requires_the_current_one_and_rehashes() {
        let db = conn();
        let user = create_user(&db, "chg@x.com", "old-password-here", "", 1).unwrap();
        let before: String = db
            .query_row(
                "SELECT password_hash FROM local_users WHERE id = ?1",
                params![user],
                |r| r.get(0),
            )
            .unwrap();

        assert_eq!(
            change_password(&db, user, "wrong-old", "brand-new-password", 5).err(),
            Some(AccountError::WrongPassword)
        );
        assert_eq!(
            change_password(&db, user, "old-password-here", "tiny", 5).err(),
            Some(AccountError::WeakPassword {
                min: MIN_PASSWORD_LEN
            })
        );
        assert_eq!(
            change_password(&db, 999, "x", "brand-new-password", 5).err(),
            Some(AccountError::UnknownAccount)
        );

        change_password(&db, user, "old-password-here", "brand-new-password", 7).unwrap();
        let after: String = db
            .query_row(
                "SELECT password_hash FROM local_users WHERE id = ?1",
                params![user],
                |r| r.get(0),
            )
            .unwrap();
        assert_ne!(before, after, "改密必须产生新摘要（含新盐）");
        assert_eq!(
            authenticate(&db, "chg@x.com", "old-password-here").err(),
            Some(AccountError::WrongPassword)
        );
        assert!(authenticate(&db, "chg@x.com", "brand-new-password").is_ok());

        let updated: i64 = db
            .query_row(
                "SELECT updated_at FROM local_users WHERE id = ?1",
                params![user],
                |r| r.get(0),
            )
            .unwrap();
        assert_eq!(updated, 7, "改密要推进 updated_at");
    }

    #[test]
    fn corrupt_hash_is_reported_not_authenticated() {
        let db = conn();
        let user = create_user(&db, "broken@x.com", "password-long-enough", "", 1).unwrap();
        db.execute(
            "UPDATE local_users SET password_hash = 'not-a-phc-string' WHERE id = ?1",
            params![user],
        )
        .unwrap();
        // 摘要坏了必须失败关闭，不能当成"匹配"
        assert_eq!(
            authenticate(&db, "broken@x.com", "password-long-enough").err(),
            Some(AccountError::CorruptHash)
        );
    }

    #[test]
    fn list_users_is_alive_only_and_stable() {
        let db = conn();
        let a = create_user(&db, "a@x.com", "password-long-enough", "A", 3).unwrap();
        let b = create_user(&db, "b@x.com", "password-long-enough", "B", 1).unwrap();
        delete_user(&db, b, 9).unwrap();
        let listed = list_users(&db).unwrap();
        assert_eq!(
            listed.iter().map(|u| u.id).collect::<Vec<_>>(),
            vec![a],
            "按 created_at 排序，删掉的不在"
        );
    }

    #[test]
    fn plaintext_never_reaches_the_database_file() {
        // 这一条比"列里没明文"更硬：把库落盘、VACUUM 收敛 WAL，再直接扫文件字节。
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir =
            std::env::temp_dir().join(format!("zheting-users-{}-{nonce}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("library.sqlite3");
        let password = "Disk-Scan-Password-42";
        {
            let db = crate::db::open_at(&path).unwrap();
            create_user(&db, "disk@x.com", password, "", 1).unwrap();
            db.execute_batch("PRAGMA wal_checkpoint(FULL); VACUUM;")
                .unwrap();
        }
        let bytes = std::fs::read(&path).expect("db file written");
        let needle = password.as_bytes();
        assert!(
            !bytes.windows(needle.len()).any(|w| w == needle),
            "明文出现在库文件里"
        );
        // 反向自检：扫描逻辑本身得能抓到东西，否则上一个断言是假的通过
        assert!(
            bytes
                .windows("$argon2id$".len())
                .any(|w| w == b"$argon2id$"),
            "自检：扫描必须能在库里找到摘要前缀"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }

    /// `verify_password_for` 是删号、改密这类只握得住 `user_id` 的入口用的，实验壳的
    /// C ABI 也走这条路；原版没有直接覆盖它的测试，这里补齐。
    #[test]
    fn verify_password_for_follows_the_same_rules_as_authenticate() {
        let db = conn();
        let user = create_user(&db, "vid@x.com", "password-long-enough", "", 1).unwrap();
        assert!(verify_password_for(&db, user, "password-long-enough").is_ok());
        assert_eq!(
            verify_password_for(&db, user, "not-the-password").err(),
            Some(AccountError::WrongPassword)
        );
        assert_eq!(
            verify_password_for(&db, user + 500, "password-long-enough").err(),
            Some(AccountError::UnknownAccount),
            "没有这一行不能混进通用数据库错误里"
        );
        // 软删后按 id 同样进不去，与 authenticate 一条语义
        delete_user(&db, user, 9).unwrap();
        assert_eq!(
            verify_password_for(&db, user, "password-long-enough").err(),
            Some(AccountError::UnknownAccount)
        );
    }

    /// 实验壳的 `prefs` 会懒建一行 `DEVICE_USER_ID`（软删态）当设备偏好的宿主，
    /// prefs.rs 的注释把「accounts 搬过来后天然看不见它」当成前提，这里把前提变成断言。
    #[test]
    fn the_device_prefs_host_row_is_invisible_to_accounts() {
        let db = conn();
        crate::db::prefs_set(&db, "theme", "dark").unwrap();
        assert_eq!(
            list_users(&db).unwrap().len(),
            0,
            "设备偏好宿主行不该被列成一个账号"
        );
        assert_eq!(
            authenticate(
                &db,
                crate::db::prefs::DEVICE_PREFS_EMAIL,
                "anything-goes-here"
            )
            .err(),
            Some(AccountError::UnknownAccount),
            "宿主行是软删态，登录路径必须进不去"
        );
        assert_eq!(
            verify_password_for(&db, crate::db::DEVICE_USER_ID, "anything-goes-here").err(),
            Some(AccountError::UnknownAccount)
        );

        // 真实账号照常增删，且不牵动设备偏好那一行
        create_user(&db, "real@x.com", "password-long-enough", "真", 2).unwrap();
        assert_eq!(list_users(&db).unwrap().len(), 1);
        assert_eq!(
            crate::db::prefs_get(&db, "theme").unwrap().as_deref(),
            Some("dark"),
            "建账号不能动到设备偏好那行"
        );
    }
}
