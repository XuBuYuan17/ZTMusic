//! 与 Nagi 歌词面板的本地文件桥，从 `src-tauri/src/nagi_bridge.rs` 搬迁而来。
//!
//! 机制与原版一致，**没有监听端口、没有网络服务**：用户在 `%LOCALAPPDATA%\Nagi\` 下放一个
//! `enable_ztmusic` 空文件当开关，哲听就把当前播放快照原子写进同目录的
//! `media_<AppUserModelID>.json`，Nagi 自己读这个文件。开关不在、或快照为空，就删掉那个
//! JSON（让 Nagi 侧立刻停更）。逐条对齐原实现：截断上限（曲名/歌手 512 字、歌词 240 字、
//! 下曲队列 3 条、每条 160 字）、payload 超过 64 KiB 直接不写、临时文件 + rename 保证原子、
//! `rename` 失败清临时文件并回错误。
//!
//! 与原版的两处差别：
//! - 原版用 `#[cfg(target_os = "windows")]` 把整块实现裁掉；这里改成运行时判断（非 Windows
//!   且没有目录注入时一样返回「未启用」），这样同一份逻辑在 Linux CI 上也能跑测试。
//! - 新增 [`ENV_ROOT_DIR`]：把根目录指到别处，只为测试与本地预演用。生产机器不会设这个变量，
//!   行为与原版完全一致。发布前会核对开关文件仍然来自真实根目录。
//!
//! 没搬的东西：`src/lib/player/nagi-bridge.ts` 那边的节奏（开关 2s 轮询、启用时 350ms 一帧、
//! payload 未变且距上次不足 5s 就跳过、发布失败则把开关判死重新确认）、歌词行选取与
//! `upcoming()` 的下曲队列构造。那些是播放器与歌词引擎的事，留在 Dart；
//! [`zt_core_nagi_bridge_payload`] 把规整后的 payload 文本回吐给调用方，正是为了那边还能按
//! 「payload 变没变」做节流。
//!
//! # C ABI 协议
//!
//! [`zt_core_nagi_bridge_enabled`] 直接回 `i32`（1 开 0 关），与原 Tauri 命令的 `bool` 等价，
//! 不需要 JSON。另外两个导出的返回值是新分配的 JSON C 字符串，用完交给
//! [`crate::zt_core_string_free`]。
//!
//! [`zt_core_nagi_bridge_publish`] 入参：`{ "snapshot": { "title", "artist", "lyric", "next": [] } }`
//! ——`snapshot` 缺省或 `null` 等价于「清除已发布文件」。出参：
//! ```json
//! { "ok": true, "published": true, "error": null }
//! ```
//! `published: false` 表示开关没开或快照为空（已顺手删掉旧文件），不是错误。
//! 真正的读写失败才是 `ok: false`，带稳定的 `"code": "io"`。
//!
//! [`zt_core_nagi_bridge_payload`] 入参同上（但 `snapshot` 必填），只算 payload 不碰文件系统：
//! ```json
//! { "ok": true, "payload": { "version": 1, "app": "com.zheting.music", "title": "…",
//!   "artist": "…", "lyric": "…", "next": ["歌手 · 曲名"] },
//!   "payloadText": "{…}", "bytes": 128, "truncated": false, "error": null }
//! ```
//! 超过 64 KiB 时回 `{ "ok": false, "code": "too_large", "bytes": 70000 }`，与发布路径「超限就不写」
//! 的判断一致——但注意各路截断上限加起来远小于 64 KiB，正常输入永远够不着这条，它是第二道防线
//! （原版同样如此，截断在体积判定之前）。入参非法回 `"code": "bad_request"`。

use std::ffi::{c_char, CStr};
use std::panic::AssertUnwindSafe;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::api::into_c_string;

/// 与 `src-tauri/src/windows_smtc.rs` 同一套 AppUserModelID：dev 构建的 JSON 文件名要跟正式
/// 版分开，否则两个实例会互相覆盖同一个 `media_*.json`。
#[cfg(feature = "dev-channel")]
pub const APP_USER_MODEL_ID: &str = "com.zheting.music.dev";
#[cfg(not(feature = "dev-channel"))]
pub const APP_USER_MODEL_ID: &str = "com.zheting.music";

/// 开关文件名（放在 Nagi 根目录下，内容是空的，存在即开启）。
pub const ENABLE_MARKER: &str = "enable_ztmusic";

/// 测试/本地预演用的根目录覆盖。生产不设这个变量，走 `%LOCALAPPDATA%\Nagi`。
pub const ENV_ROOT_DIR: &str = "ZT_CORE_NAGI_DIR";

/// 曲名与歌手名的字符上限（按字符算，中文标题按字节切会断字）。
pub const TITLE_LIMIT: usize = 512;
pub const ARTIST_LIMIT: usize = 512;
/// 单行歌词上限，Nagi 面板一行放不下更多。
pub const LYRIC_LIMIT: usize = 240;
/// 下曲队列条数与每条长度上限。
pub const NEXT_LIMIT: usize = 3;
pub const NEXT_ITEM_LIMIT: usize = 160;
/// payload 字节上限：超过就当作异常输入，宁可不写也不让读文件的那端卡住。
pub const MAX_PAYLOAD_BYTES: usize = 65_536;

const PUBLISH_FALLBACK_JSON: &str =
    r#"{"ok":false,"published":false,"code":"internal","error":"zt_core internal error"}"#;
const PAYLOAD_FALLBACK_JSON: &str = r#"{"ok":false,"payload":null,"payloadText":null,"bytes":0,"code":"internal","error":"zt_core internal error"}"#;

/// 一次发布的快照，字段与前端 `nagi-bridge.ts` 构造的对象同名。
#[derive(Debug, Clone, Default, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Snapshot {
    pub title: String,
    pub artist: String,
    pub lyric: String,
    pub next: Vec<String>,
}

/// 按字符截断（不是字节）。
fn truncate(value: &str, limit: usize) -> String {
    value.chars().take(limit).collect()
}

impl Snapshot {
    /// 就地收到各路上限，与原版逐行一致。
    pub fn clamp(&mut self) {
        self.title = truncate(&self.title, TITLE_LIMIT);
        self.artist = truncate(&self.artist, ARTIST_LIMIT);
        self.lyric = truncate(&self.lyric, LYRIC_LIMIT);
        self.next.truncate(NEXT_LIMIT);
        for item in &mut self.next {
            *item = truncate(item, NEXT_ITEM_LIMIT);
        }
    }

    /// 规整后的副本。
    pub fn clamped(&self) -> Snapshot {
        let mut copy = self.clone();
        copy.clamp();
        copy
    }

    /// 写盘的 payload。字段顺序与原版逐字一致。
    pub fn payload(&self) -> Value {
        json!({
            "version": 1,
            "app": APP_USER_MODEL_ID,
            "title": self.title,
            "artist": self.artist,
            "lyric": self.lyric,
            "next": self.next,
        })
    }

    /// 规整 + 出 payload + 序列化成 UTF-8 字节。返回 `(payload, bytes, truncated)`。
    /// 序列化失败回 `Err`（字段全是字符串与数组，实际不可能失败，走的是兜底路径）。
    pub fn build_payload(&self) -> Result<(Value, Vec<u8>, bool), String> {
        let clamped = self.clamped();
        let truncated = clamped.title != self.title
            || clamped.artist != self.artist
            || clamped.lyric != self.lyric
            || clamped.next != self.next;
        let payload = clamped.payload();
        let bytes = serde_json::to_vec(&payload).map_err(|error| error.to_string())?;
        Ok((payload, bytes, truncated))
    }
}

/// 测试与预演用的注入口：不查环境变量与 `LOCALAPPDATA`，直接用给定根目录。
pub fn paths_at(root: &Path) -> (PathBuf, PathBuf) {
    let output = root.join(format!("media_{APP_USER_MODEL_ID}.json"));
    (root.join(ENABLE_MARKER), output)
}

/// 桥的根目录，见 [`ENV_ROOT_DIR`] 的说明。拿不到就是「这台机器上没有 Nagi」。
fn root_dir() -> Option<PathBuf> {
    if let Some(dir) = std::env::var_os(ENV_ROOT_DIR) {
        if !dir.is_empty() {
            return Some(PathBuf::from(dir));
        }
    }
    if !cfg!(windows) {
        return None;
    }
    Some(PathBuf::from(std::env::var_os("LOCALAPPDATA")?).join("Nagi"))
}

/// `(开关文件, 输出文件)`，根目录不可用时 `None`。
pub fn paths() -> Option<(PathBuf, PathBuf)> {
    let root = root_dir()?;
    Some(paths_at(&root))
}

/// 开关文件是否存在（存在即开启）。
pub fn enabled() -> bool {
    paths().is_some_and(|(marker, _)| marker.is_file())
}

/// 给定根目录下的开关状态，供测试与「换目录预演」用。
pub fn enabled_at(root: &Path) -> bool {
    paths_at(root).0.is_file()
}

/// 发布或清除快照。返回 `false` 表示「没发布成，但不是故障」：开关没开、快照为 `None`、
/// 或 payload 超过 [`MAX_PAYLOAD_BYTES`]。只有真正的读写失败才回 `Err`。
///
/// 语义与原版逐条一致：开关不在或快照为 `None` 时先尽力删掉旧文件再回 `false`；
/// 写临时文件后 `rename`，失败则清掉临时文件并回错误。
pub fn publish_at(root: &Path, snapshot: Option<Snapshot>) -> Result<bool, String> {
    let (marker, output) = paths_at(root);
    let Some(mut snapshot) = snapshot.filter(|_| marker.is_file()) else {
        let _ = std::fs::remove_file(&output);
        return Ok(false);
    };
    snapshot.clamp();
    let payload = snapshot.payload();
    let bytes = serde_json::to_vec(&payload).map_err(|error| error.to_string())?;
    if bytes.len() > MAX_PAYLOAD_BYTES {
        return Ok(false);
    }
    // 临时文件名带上 pid：哲听正式版与 dev 版共用同一个目录，别互相踩。
    let temp = output.with_extension(format!("{}.tmp", std::process::id()));
    std::fs::write(&temp, bytes).map_err(|error| error.to_string())?;
    if let Err(error) = std::fs::rename(&temp, &output) {
        let _ = std::fs::remove_file(temp);
        return Err(error.to_string());
    }
    Ok(true)
}

/// 走默认根目录（`%LOCALAPPDATA%\Nagi`）的 [`publish_at`]；拿不到根目录按「未启用」处理。
pub fn publish(snapshot: Option<Snapshot>) -> Result<bool, String> {
    match root_dir() {
        Some(root) => publish_at(&root, snapshot),
        None => Ok(false),
    }
}

/// 清除已发布的文件（等价于 `publish(None)`）。
pub fn clear() -> Result<bool, String> {
    publish(None)
}

#[derive(Debug, Deserialize)]
struct PublishRequest {
    #[serde(default)]
    snapshot: Option<Snapshot>,
}

// ==== C ABI ====

fn request_text<'a>(ptr: *const c_char) -> Result<&'a str, String> {
    if ptr.is_null() {
        return Err("request_json is a null pointer".to_string());
    }
    // SAFETY: 调用方保证传入以 NUL 结尾的合法 C 字符串，且在本函数返回前保持有效。
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map_err(|_| "request_json is not valid UTF-8".to_string())
}

fn guarded(build: impl FnOnce() -> String, fallback: &str) -> *mut c_char {
    let text = match std::panic::catch_unwind(AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => fallback.to_string(),
    };
    into_c_string(text)
}

fn publish_reply(result: Result<bool, String>) -> String {
    match result {
        Ok(published) => {
            json!({ "ok": true, "published": published, "error": Value::Null }).to_string()
        }
        Err(error) => json!({
            "ok": false, "published": false, "code": "io", "error": error,
        })
        .to_string(),
    }
}

fn publish_error(message: &str) -> String {
    json!({ "ok": false, "published": false, "code": "bad_request", "error": message }).to_string()
}

fn payload_error(message: &str) -> String {
    json!({
        "ok": false, "payload": Value::Null, "payloadText": Value::Null, "bytes": 0,
        "code": "bad_request", "error": message,
    })
    .to_string()
}

/// 桥是否启用（开关文件存在）。1 开 0 关；根目录拿不到（非 Windows 且未注入目录）也是 0。
#[no_mangle]
pub extern "C" fn zt_core_nagi_bridge_enabled() -> i32 {
    // `is_file()` 不会 panic，这里兜的是「环境变量都读不到」这类意外；兜住即视为关闭。
    let outcome = std::panic::catch_unwind(AssertUnwindSafe(enabled));
    i32::from(outcome.unwrap_or(false))
}

/// 发布或清除 Nagi 快照（入参见模块注释）。
#[no_mangle]
pub extern "C" fn zt_core_nagi_bridge_publish(request_json: *const c_char) -> *mut c_char {
    guarded(
        || {
            let raw = match request_text(request_json) {
                Ok(raw) => raw,
                Err(error) => return publish_error(&error),
            };
            match serde_json::from_str::<PublishRequest>(raw) {
                Ok(request) => publish_reply(publish(request.snapshot)),
                Err(error) => publish_error(&format!("Invalid request JSON: {error}")),
            }
        },
        PUBLISH_FALLBACK_JSON,
    )
}

/// 只构造并返回 payload（含规整与体积判定），不碰文件系统。`snapshot` 必填。
#[no_mangle]
pub extern "C" fn zt_core_nagi_bridge_payload(request_json: *const c_char) -> *mut c_char {
    guarded(
        || {
            let raw = match request_text(request_json) {
                Ok(raw) => raw,
                Err(error) => return payload_error(&error),
            };
            let request: PublishRequest = match serde_json::from_str(raw) {
                Ok(request) => request,
                Err(error) => return payload_error(&format!("Invalid request JSON: {error}")),
            };
            let Some(snapshot) = request.snapshot else {
                return payload_error("snapshot is required for payload building");
            };
            let (payload, bytes, truncated) = match snapshot.build_payload() {
                Ok(built) => built,
                Err(error) => {
                    return json!({
                        "ok": false, "payload": Value::Null, "payloadText": Value::Null,
                        "bytes": 0, "code": "internal", "error": error,
                    })
                    .to_string()
                }
            };
            let byte_len = bytes.len();
            if byte_len > MAX_PAYLOAD_BYTES {
                return json!({
                    "ok": false, "payload": Value::Null, "payloadText": Value::Null,
                    "bytes": byte_len, "code": "too_large",
                    "error": format!("payload exceeds {MAX_PAYLOAD_BYTES} bytes"),
                })
                .to_string();
            }
            let payload_text = String::from_utf8(bytes).unwrap_or_default();
            json!({
                "ok": true,
                "payload": payload,
                "payloadText": payload_text,
                "bytes": byte_len,
                "truncated": truncated,
                "error": Value::Null,
            })
            .to_string()
        },
        PAYLOAD_FALLBACK_JSON,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;
    use std::sync::atomic::{AtomicU32, Ordering};

    /// `ENV_ROOT_DIR` 是进程级状态，改它的用例串行跑。
    static NAGI_TEST_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

    fn guard() -> std::sync::MutexGuard<'static, ()> {
        NAGI_TEST_LOCK
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
    }

    /// 一次性临时目录，Drop 时删掉（不引 tempfile，避免为测试加依赖）。
    struct Scratch(PathBuf);

    impl Scratch {
        fn new(tag: &str) -> Self {
            static SEQ: AtomicU32 = AtomicU32::new(0);
            let seq = SEQ.fetch_add(1, Ordering::Relaxed);
            let dir = std::env::temp_dir()
                .join(format!("zt_core_nagi_{tag}_{}_{seq}", std::process::id()));
            let _ = std::fs::remove_dir_all(&dir);
            std::fs::create_dir_all(&dir).expect("建临时目录");
            Scratch(dir)
        }

        fn path(&self) -> &Path {
            &self.0
        }

        /// 打开开关（模拟用户在 Nagi 目录里放了 `enable_ztmusic`）。
        fn enable(&self) {
            std::fs::write(self.path().join(ENABLE_MARKER), b"").expect("写开关文件");
        }
    }

    impl Drop for Scratch {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    fn snapshot() -> Snapshot {
        Snapshot {
            title: "夜航船".to_string(),
            artist: "河图".to_string(),
            lyric: "划 one 桨 过 一 座 桥".to_string(),
            next: vec!["歌手 · 曲名".to_string()],
        }
    }

    fn reply(ptr: *mut c_char) -> Value {
        assert!(!ptr.is_null(), "导出函数不该返回空指针");
        let text = unsafe { CStr::from_ptr(ptr) }
            .to_str()
            .expect("返回的是合法 UTF-8")
            .to_owned();
        crate::zt_core_string_free(ptr);
        serde_json::from_str(&text).unwrap_or_else(|error| panic!("返回的不是合法 JSON: {error}"))
    }

    fn call(export: extern "C" fn(*const c_char) -> *mut c_char, raw: &str) -> Value {
        let request = CString::new(raw).unwrap();
        reply(export(request.as_ptr()))
    }

    fn published_text(root: &Path) -> Option<String> {
        std::fs::read_to_string(paths_at(root).1).ok()
    }

    #[test]
    fn snapshot_limits_count_characters_not_bytes() {
        let mut big = Snapshot {
            title: "字".repeat(TITLE_LIMIT + 400),
            artist: "歌".repeat(ARTIST_LIMIT + 100),
            lyric: "词".repeat(LYRIC_LIMIT + 100),
            next: (0..10).map(|_| "下".repeat(NEXT_ITEM_LIMIT + 50)).collect(),
        };
        big.clamp();
        assert_eq!(big.title.chars().count(), TITLE_LIMIT);
        assert_eq!(big.artist.chars().count(), ARTIST_LIMIT);
        assert_eq!(big.lyric.chars().count(), LYRIC_LIMIT);
        assert_eq!(big.next.len(), NEXT_LIMIT);
        assert!(big
            .next
            .iter()
            .all(|item| item.chars().count() == NEXT_ITEM_LIMIT));
        // 全是一样的多字节字符：截断处若落在字符中间，字符串就不可能等于整数个字。
        assert_eq!(big.title, "字".repeat(TITLE_LIMIT));
    }

    #[test]
    fn clamped_snapshot_leaves_short_input_alone() {
        let untouched = snapshot().clamped();
        assert_eq!(untouched.title, "夜航船");
        assert_eq!(untouched.next.len(), 1);

        let (payload, bytes, truncated) = snapshot().build_payload().expect("payload 构造成功");
        assert_eq!(payload["version"], json!(1));
        assert_eq!(payload["app"], json!(APP_USER_MODEL_ID));
        assert_eq!(payload["title"], json!("夜航船"));
        assert_eq!(payload["next"].as_array().map(Vec::len), Some(1));
        assert!(!truncated, "没超限不该报截断");
        assert!(!bytes.is_empty());

        let long = Snapshot {
            title: "长".repeat(TITLE_LIMIT + 1),
            ..Snapshot::default()
        };
        let (payload, _, truncated) = long.build_payload().expect("payload 构造成功");
        assert!(truncated);
        assert_eq!(
            payload["title"]
                .as_str()
                .map(str::chars)
                .map(|it| it.count()),
            Some(TITLE_LIMIT)
        );
    }

    #[test]
    fn publish_needs_the_marker_and_clears_the_file_without_it() {
        let scratch = Scratch::new("marker");
        assert!(!enabled_at(scratch.path()), "空目录不该算开启");

        scratch.enable();
        assert!(enabled_at(scratch.path()));
        assert!(
            publish_at(scratch.path(), Some(snapshot())).expect("发布不该失败"),
            "开关在 + 有快照就该发布成功"
        );
        let written = published_text(scratch.path()).expect("输出文件写好");
        let payload: Value = serde_json::from_str(&written).expect("写出去的是合法 JSON");
        assert_eq!(payload["app"], json!(APP_USER_MODEL_ID));
        assert_eq!(payload["lyric"], json!("划 one 桨 过 一 座 桥"));
        // 原子写不留临时文件。
        let leftovers: Vec<String> = std::fs::read_dir(scratch.path())
            .expect("读目录")
            .filter_map(|entry| entry.ok())
            .map(|entry| entry.file_name().to_string_lossy().into_owned())
            .filter(|name| name.ends_with(".tmp"))
            .collect();
        assert!(leftovers.is_empty(), "残留临时文件: {leftovers:?}");

        // 快照为 None：删文件并回 false（原版语义，不是错误）。
        assert!(
            !publish_at(scratch.path(), None).expect("清除不该失败"),
            "清除回 false，不是错误"
        );
        assert!(published_text(scratch.path()).is_none());

        // 开关撤掉后即使给快照也不写，还要顺手删掉旧文件。
        scratch.enable();
        assert!(publish_at(scratch.path(), Some(snapshot())).expect("发布不该失败"));
        std::fs::remove_file(scratch.path().join(ENABLE_MARKER)).expect("撤开关");
        assert!(
            !publish_at(scratch.path(), Some(snapshot())).expect("不该失败"),
            "开关不在时是「没发布」而不是「失败」"
        );
        assert!(
            published_text(scratch.path()).is_none(),
            "开关不在时顺手删掉旧文件"
        );
    }

    /// 64 KiB 那道上限在截断之后其实够不着：各路截断加起来最多 512+512+240+3*160 字，
    /// 就算全是最长编码的字符也才 ~5 KiB。测试把这条钉住——它是第二道防线，不是主判据。
    #[test]
    fn clamping_keeps_every_snapshot_under_the_size_cap() {
        let worst = Snapshot {
            title: "字".repeat(TITLE_LIMIT + 400),
            artist: "歌".repeat(ARTIST_LIMIT + 400),
            lyric: "词".repeat(100_000),
            next: (0..40).map(|_| "下".repeat(NEXT_ITEM_LIMIT + 80)).collect(),
        };
        let (payload, bytes, truncated) = worst.build_payload().expect("payload 构造成功");
        assert!(truncated);
        assert!(
            bytes.len() < MAX_PAYLOAD_BYTES,
            "截断后仍有 {} 字节，上限判据需要重新审视",
            bytes.len()
        );
        assert_eq!(payload["next"].as_array().map(Vec::len), Some(NEXT_LIMIT));

        let scratch = Scratch::new("cap");
        scratch.enable();
        assert!(publish_at(scratch.path(), Some(worst)).expect("发布不该失败"));
        let written = std::fs::metadata(paths_at(scratch.path()).1)
            .expect("文件写好")
            .len();
        assert!((written as usize) < MAX_PAYLOAD_BYTES);
    }

    #[test]
    fn clear_on_a_clean_directory_is_not_an_error() {
        let scratch = Scratch::new("clean");
        scratch.enable();
        let (marker, output) = paths_at(scratch.path());
        assert!(marker.is_file());
        assert!(!output.exists());
        assert!(
            !publish_at(scratch.path(), None).expect("清除不存在的文件不该报错"),
            "没有输出文件时清除也是 false 而不是 Err"
        );
    }

    #[test]
    fn env_override_redirects_the_root_and_drives_the_abi() {
        let _serial = guard();
        let scratch = Scratch::new("env");
        std::env::set_var(ENV_ROOT_DIR, scratch.path());

        assert_eq!(zt_core_nagi_bridge_enabled(), 0, "开关文件还没放");
        assert_eq!(
            paths().expect("注入了根目录").0,
            scratch.path().join(ENABLE_MARKER)
        );

        scratch.enable();
        assert_eq!(zt_core_nagi_bridge_enabled(), 1);

        let published = call(
            zt_core_nagi_bridge_publish,
            r#"{"snapshot":{"title":"夜航船","artist":"河图","lyric":"桨声","next":["A · B","C · D","E · F","G · H"]}}"#,
        );
        assert_eq!(published["ok"], json!(true), "{published}");
        assert_eq!(published["published"], json!(true));
        let written = published_text(scratch.path()).expect("文件写好");
        let payload: Value = serde_json::from_str(&written).expect("合法 JSON");
        assert_eq!(payload["lyric"], json!("桨声"));
        assert_eq!(
            payload["next"].as_array().map(Vec::len),
            Some(NEXT_LIMIT),
            "4 条下曲被截到 3 条"
        );

        // `snapshot` 缺省或 null 都是「清除」，不是错误。
        for raw in [r#"{"snapshot":null}"#, "{}"] {
            let cleared = call(zt_core_nagi_bridge_publish, raw);
            assert_eq!(cleared["ok"], json!(true), "{raw} -> {cleared}");
            assert_eq!(cleared["published"], json!(false));
            assert_eq!(cleared["error"], Value::Null);
            assert!(published_text(scratch.path()).is_none());
        }

        // 撤掉注入后回到平台默认口径：绝不能再往 scratch 里写。
        std::env::remove_var(ENV_ROOT_DIR);
        let escaped = paths().map(|(marker, _)| marker).unwrap_or_default();
        assert_ne!(
            escaped,
            scratch.path().join(ENABLE_MARKER),
            "环境变量撤了还在用注入目录"
        );
    }

    #[test]
    fn payload_export_reports_size_and_rejects_garbage() {
        let built = call(
            zt_core_nagi_bridge_payload,
            r#"{"snapshot":{"title":"t","artist":"a","lyric":"l","next":[]}}"#,
        );
        assert_eq!(built["ok"], json!(true), "{built}");
        assert_eq!(built["payload"]["version"], json!(1));
        assert_eq!(built["truncated"], json!(false));
        let text = built["payloadText"].as_str().expect("带 payload 文本");
        assert_eq!(built["bytes"].as_u64().unwrap() as usize, text.len());

        // 超限输入会被截断后照样给出 payload：截断本身就把它压回上限之内，
        // 所以 `too_large` 分支是第二道防线（见 clamping_keeps_every_snapshot_under_the_size_cap）。
        let trimmed = call(
            zt_core_nagi_bridge_payload,
            &json!({ "snapshot": { "title": "字".repeat(TITLE_LIMIT + 1),
                                    "lyric": "词".repeat(30_000),
                                    "artist": "", "next": [] } })
            .to_string(),
        );
        assert_eq!(trimmed["ok"], json!(true), "{trimmed}");
        assert_eq!(trimmed["truncated"], json!(true));
        assert!((trimmed["bytes"].as_u64().unwrap() as usize) < MAX_PAYLOAD_BYTES);

        // 不碰文件系统的导出也不该被坏输入带崩。
        assert_eq!(
            call(zt_core_nagi_bridge_payload, "{}")["code"],
            json!("bad_request")
        );
        assert_eq!(
            call(zt_core_nagi_bridge_payload, "not json")["code"],
            json!("bad_request")
        );
        assert_eq!(
            reply(zt_core_nagi_bridge_payload(std::ptr::null()))["code"],
            json!("bad_request")
        );
        assert_eq!(
            call(zt_core_nagi_bridge_publish, r#"{"snapshot":42}"#)["code"],
            json!("bad_request")
        );
    }
}
