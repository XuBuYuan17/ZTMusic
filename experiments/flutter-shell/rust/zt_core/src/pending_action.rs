//! 待处理的媒体按键动作队列，从 `src-tauri/src/pending_action.rs` 的 `pollPendingAction`
//! 搬迁而来。
//!
//! 原实现把两个来源合成一个出口：原生媒体会话（Windows SMTC / Linux MPRIS）的按钮回调把
//! 动作塞进**单格** `Mutex<Option<String>>`（后到的覆盖先到的，同一格只留最新一次按键），
//! 托盘菜单则往 **FIFO 队列** `VecDeque<String>` 尾部追加。`pollPendingAction` 每次取一条，
//! 优先取单格（原生），再取队首（托盘），都空就返回空串。前端按固定间隔轮询，取到非空即派发。
//!
//! Flutter 实验壳里没有 SMTC/MPRIS 线程，也没有 Tauri 托盘，所以这里只搬**队列本体与取走
//! 语义**：单格叫 hot（`set_hot`，对应原生按钮），队列叫 queue（`push_back`，对应托盘菜单）。
//! 真正的动作产生方（Android 媒体按键 Service、桌面端 SMTC 桥、Flutter 侧托盘菜单）将来通过
//! [`zt_core_pending_action_push`] 投递，Dart 侧继续按间隔调 [`zt_core_pending_action_poll`]。
//! 这样"谁产生动作"和"取走语义"解耦，取走语义仍然只有一份实现。
//!
//! 与原实现的两处刻意差异：
//! - 队列原本无上限（托盘菜单项数有限，且前端一直在轮询，实际不会涨）。这里加了
//!   [`PENDING_QUEUE_CAP`]，满了丢最老的并计数——宿主忘了轮询时不能让它无限吃内存。
//! - 入队时做词法校验（[`normalize_action`]）。原版不用校验，因为动作名全是 Rust 内部写死的；
//!   现在动作名从 FFI 进来，得挡住空串与"整段 JSON 当成动作名"这类垃圾。校验只认词法，
//!   **不认语义**：未知但合法的名字照样入队，只在返回里给 `known: false`，免得前端以后加
//!   一个新动作就得改 Rust。
//!
//! # C ABI 协议
//!
//! 三个导出返回的都是新分配的 JSON C 字符串，用完交给 [`crate::zt_core_string_free`]。
//!
//! [`zt_core_pending_action_push`] 入参：
//! ```json
//! { "action": "next", "mode": "queue" }   // mode 可缺省："queue" 追加队尾 | "hot" 覆盖单格
//! ```
//! 出参：`{ "ok": true, "pending": 2, "evicted": null, "known": true, "error": null }`
//! - `pending`：入队后待取的条数（单格 + 队列）；
//! - `evicted`：因为队列满被丢掉的那条动作名，没丢则 `null`；
//! - `known`：是否命中 [`KNOWN_ACTIONS`]，只作提示，不影响是否入队。
//!
//! [`zt_core_pending_action_poll`] 出参：
//! ```json
//! { "ok": true, "action": "next", "pending": 1, "dropped": 0, "known": true, "error": null }
//! ```
//! 没有待取动作时 `action` 是空串（与原版 `NativePendingAction { action: "" }` 一致），
//! `pending` 是取走之后还剩几条，`dropped` 是累计因队列满被丢弃的条数。
//!
//! [`zt_core_pending_action_clear`] 出参：`{ "ok": true, "cleared": 2 }`。
//!
//! 错误统一 `{ "ok": false, "code": "bad_request" | "invalid_action", "error": "..." }`。

use std::collections::VecDeque;
use std::ffi::{c_char, CStr};
use std::panic::AssertUnwindSafe;
use std::sync::{Mutex, MutexGuard};

use serde::Deserialize;
use serde_json::{json, Value};

use crate::api::into_c_string;

/// 前端认得的媒体按键动作名，对齐 `src/lib/stores/player.svelte.ts` 的 `_handleMediaButton`
/// 与 `src-tauri/src/windows_smtc.rs` / `tray.rs` 里写死的字面量。
/// Windows SMTC 的 `Stop` 按钮原本就映射成 `pause`，这里不再单列 `stop`。
pub const KNOWN_ACTIONS: &[&str] = &["play", "pause", "toggle", "next", "prev"];

/// 队列上限：满了丢最老的。宿主正常按几百毫秒的间隔轮询，永远碰不到这条线。
const PENDING_QUEUE_CAP: usize = 16;

/// 单个动作名的长度上限，超出直接判非法（防把整段 JSON 当动作名塞进来）。
const MAX_ACTION_CHARS: usize = 64;

/// 连兜底 JSON 都要用的最后一级返回，必须是合法 JSON 且不含 NUL。
const FALLBACK_JSON: &str =
    r#"{"ok":false,"pending":0,"action":null,"code":"internal","error":"zt_core internal error"}"#;

/// 把动作名规整成小写 token。返回 `None` 表示这不是个能派发的动作名。
///
/// 只校验词法（非空、纯 `[a-z0-9_-]`、不超长），不校验是否已知：`trim` + 小写让
/// `"Next "` 与 `"NEXT"` 都能落到同一个名字上，将来加新动作不必改这里。
pub fn normalize_action(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() || trimmed.chars().count() > MAX_ACTION_CHARS {
        return None;
    }
    let lowered = trimmed.to_ascii_lowercase();
    let lexed = lowered
        .chars()
        .all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-'));
    lexed.then_some(lowered)
}

/// 是否命中 [`KNOWN_ACTIONS`]。
pub fn is_known_action(action: &str) -> bool {
    KNOWN_ACTIONS.contains(&action)
}

/// 单格（最新覆盖）+ FIFO 队列两路动作，对应原版的 SMTC/MPRIS 与托盘两个来源。
#[derive(Debug)]
pub struct PendingActions {
    hot: Option<String>,
    queue: VecDeque<String>,
    dropped: usize,
}

impl PendingActions {
    pub const fn new() -> Self {
        PendingActions {
            hot: None,
            queue: VecDeque::new(),
            dropped: 0,
        }
    }

    /// 覆盖单格，对应 `set_pending_action`（同一格只留最新一次原生按键）。
    pub fn set_hot(&mut self, action: impl Into<String>) {
        self.hot = Some(action.into());
    }

    /// 追加到队尾，对应托盘菜单的 `push_back`。返回被容量挤掉的那条（丢最老的）。
    pub fn push_back(&mut self, action: impl Into<String>) -> Option<String> {
        let evicted = if self.queue.len() >= PENDING_QUEUE_CAP {
            self.dropped += 1;
            self.queue.pop_front()
        } else {
            None
        };
        self.queue.push_back(action.into());
        evicted
    }

    /// 取走一条：单格优先，然后队首。一次只给一条，与原版每个轮询周期一条一致。
    pub fn poll(&mut self) -> Option<String> {
        self.hot.take().or_else(|| self.queue.pop_front())
    }

    /// 还有几条待取（单格算一条）。
    pub fn pending(&self) -> usize {
        usize::from(self.hot.is_some()) + self.queue.len()
    }

    /// 累计因队列满被丢弃的条数。
    pub fn dropped(&self) -> usize {
        self.dropped
    }

    /// 清空（宿主退出播放、切账号时用），返回清掉了几条。
    pub fn clear(&mut self) -> usize {
        let cleared = self.pending();
        self.hot = None;
        self.queue.clear();
        cleared
    }
}

impl Default for PendingActions {
    fn default() -> Self {
        Self::new()
    }
}

static PENDING: Mutex<PendingActions> = Mutex::new(PendingActions::new());

/// 取全局队列。中毒锁继续用：队列里只有 `String`，前一个线程 panic 不该让宿主再也取不到动作。
fn locked() -> MutexGuard<'static, PendingActions> {
    PENDING
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// 规整并追加到队尾（托盘语义）。返回规整后的动作名；`None` 表示动作名非法、没进队列。
/// 队列满导致的丢弃只在全局队列里计数，由 [`zt_core_pending_action_poll`] 的 `dropped` 反映。
pub fn push_back(raw: &str) -> Option<String> {
    let action = normalize_action(raw)?;
    locked().push_back(action.clone());
    Some(action)
}

/// 规整并写入单格（原生按钮语义：覆盖旧的）。非法动作名返回 `false`。
pub fn push_hot(raw: &str) -> bool {
    match normalize_action(raw) {
        Some(action) => {
            locked().set_hot(action);
            true
        }
        None => false,
    }
}

/// 取走一条动作，没有则 `None`。
pub fn poll() -> Option<String> {
    locked().poll()
}

/// 当前待取条数。
pub fn pending_count() -> usize {
    locked().pending()
}

/// 清空队列，返回清掉的条数。
pub fn clear() -> usize {
    locked().clear()
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct PushRequest {
    action: String,
    /// `"queue"`（缺省，追加队尾）或 `"hot"`（覆盖单格）。
    #[serde(default)]
    mode: Option<String>,
}

fn ok_reply(pending: usize, evicted: Option<String>, known: bool) -> String {
    json!({
        "ok": true,
        "pending": pending,
        "evicted": evicted.filter(|value| !value.is_empty()),
        "known": known,
        "error": Value::Null,
    })
    .to_string()
}

fn push_error(message: &str) -> String {
    json!({ "ok": false, "code": "bad_request", "pending": pending_count(), "error": message })
        .to_string()
}

fn invalid_action(raw: &str) -> String {
    // 报错里回显原值，但截断长度：整段 JSON 塞进日志比塞进队列更糟。
    let snippet: String = raw.chars().take(32).collect();
    json!({
        "ok": false,
        "code": "invalid_action",
        "pending": pending_count(),
        "error": format!("not a usable action name: {snippet:?}"),
    })
    .to_string()
}

fn push(request: &PushRequest) -> String {
    let mode = request.mode.as_deref().unwrap_or("queue").trim();
    if !matches!(mode, "" | "queue" | "hot") {
        return push_error(&format!("unknown push mode: {mode}"));
    }
    let Some(action) = normalize_action(&request.action) else {
        return invalid_action(&request.action);
    };
    let known = is_known_action(&action);
    let mut pending = locked();
    let evicted = if matches!(mode, "hot") {
        pending.set_hot(action);
        None
    } else {
        pending.push_back(action).map(|evicted| evicted.to_string())
    };
    let remaining = pending.pending();
    drop(pending);
    ok_reply(remaining, evicted, known)
}

// ==== C ABI ====

/// 空指针 / 非法 UTF-8 的错误文本。
fn request_text<'a>(ptr: *const c_char) -> Result<&'a str, String> {
    if ptr.is_null() {
        return Err("request_json is a null pointer".to_string());
    }
    // SAFETY: 调用方保证传入以 NUL 结尾的合法 C 字符串，且在本函数返回前保持有效。
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .map_err(|_| "request_json is not valid UTF-8".to_string())
}

/// 包住一个 FFI 调用：panic 兜住不外溢（外溢会直接带走宿主进程）。
fn guarded(build: impl FnOnce() -> String) -> *mut c_char {
    let text = match std::panic::catch_unwind(AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => FALLBACK_JSON.to_string(),
    };
    into_c_string(text)
}

/// 投递一条待处理动作（`mode` 见模块注释）。入参非法只回 JSON 错误，不会 panic。
#[no_mangle]
pub extern "C" fn zt_core_pending_action_push(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        let raw = match request_text(request_json) {
            Ok(raw) => raw,
            Err(error) => return push_error(&error),
        };
        match serde_json::from_str::<PushRequest>(raw) {
            Ok(request) => push(&request),
            Err(error) => push_error(&format!("Invalid request JSON: {error}")),
        }
    })
}

/// 取走一条待处理动作。没有动作时 `action` 为空串，与 Tauri 版返回形状一致。
#[no_mangle]
pub extern "C" fn zt_core_pending_action_poll() -> *mut c_char {
    guarded(|| {
        let mut pending = locked();
        let action = pending.poll().unwrap_or_default();
        let remaining = pending.pending();
        let dropped = pending.dropped();
        drop(pending);
        json!({
            "ok": true,
            "action": action,
            "pending": remaining,
            "dropped": dropped,
            "known": is_known_action(&action),
            "error": Value::Null,
        })
        .to_string()
    })
}

/// 清空待处理动作队列（播放端销毁、切换账号时用）。
#[no_mangle]
pub extern "C" fn zt_core_pending_action_clear() -> *mut c_char {
    guarded(|| json!({ "ok": true, "cleared": clear() }).to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    /// 队列是进程级全局状态，所有碰它的用例串行跑（同 `db::ffi_test_guard` 的理由）。
    static QUEUE_TEST_LOCK: Mutex<()> = Mutex::new(());

    fn guard() -> MutexGuard<'static, ()> {
        QUEUE_TEST_LOCK
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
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

    fn push_json(raw: &str) -> Value {
        let request = CString::new(raw).unwrap();
        reply(zt_core_pending_action_push(request.as_ptr()))
    }

    #[test]
    fn action_names_are_lexed_not_validated() {
        assert_eq!(normalize_action(" Next "), Some("next".to_string()));
        assert_eq!(normalize_action("PLAY"), Some("play".to_string()));
        assert_eq!(
            normalize_action("seek-forward"),
            Some("seek-forward".to_string())
        );
        assert_eq!(normalize_action(""), None);
        assert_eq!(normalize_action("   "), None);
        assert_eq!(normalize_action("next track"), None, "空格不是动作名");
        assert_eq!(normalize_action(r#"{"action":"next"}"#), None);
        assert_eq!(
            normalize_action("next\r\n"),
            Some("next".to_string()),
            "首尾空白（含换行）该被 trim 掉"
        );
        assert_eq!(
            normalize_action("next\ntrack"),
            None,
            "中间的分隔符不是空白噪声"
        );
        assert_eq!(normalize_action("-next"), Some("-next".to_string()));
        assert_eq!(normalize_action(&"a".repeat(MAX_ACTION_CHARS + 1)), None);
        assert!(is_known_action("toggle"));
        assert!(!is_known_action("seek-forward"));
    }

    #[test]
    fn poll_prefers_hot_and_then_consumes_fifo() {
        let mut actions = PendingActions::new();
        assert_eq!(actions.poll(), None);

        assert_eq!(actions.push_back("next"), None);
        assert_eq!(actions.push_back("prev"), None);
        actions.set_hot("play".to_string());
        // 原生单格覆盖：两次按键只留最后一次。
        actions.set_hot("pause".to_string());
        assert_eq!(actions.pending(), 3);

        assert_eq!(actions.poll().as_deref(), Some("pause"));
        assert_eq!(actions.poll().as_deref(), Some("next"));
        assert_eq!(actions.poll().as_deref(), Some("prev"));
        assert_eq!(actions.poll(), None, "取走语义：队列空了不该再吐动作");
        assert_eq!(actions.pending(), 0);
    }

    #[test]
    fn queue_cap_drops_the_oldest_and_counts() {
        let mut actions = PendingActions::new();
        for index in 0..PENDING_QUEUE_CAP {
            assert_eq!(
                actions.push_back(format!("act{index}")),
                None,
                "刚好装满时不该丢东西"
            );
        }
        assert_eq!(actions.push_back("late"), Some("act0".to_string()));
        assert_eq!(actions.dropped(), 1);
        assert_eq!(actions.pending(), PENDING_QUEUE_CAP);
        assert_eq!(actions.poll().as_deref(), Some("act1"));
    }

    #[test]
    fn clear_reports_and_empties() {
        let mut actions = PendingActions::new();
        actions.push_back("next");
        actions.set_hot("play".to_string());
        assert_eq!(actions.clear(), 2);
        assert_eq!(actions.pending(), 0);
        assert_eq!(actions.clear(), 0);
    }

    #[test]
    fn rust_api_rejects_garbage_without_touching_the_queue() {
        let _serial = guard();
        reply(zt_core_pending_action_clear());
        assert!(!push_hot("  "));
        assert_eq!(push_back("a b"), None);
        assert_eq!(pending_count(), 0);
        assert_eq!(push_back("toggle").as_deref(), Some("toggle"));
        assert_eq!(pending_count(), 1);
        assert_eq!(poll().as_deref(), Some("toggle"));
    }

    #[test]
    fn push_and_poll_round_trip_over_ffi() {
        let _serial = guard();
        reply(zt_core_pending_action_clear());

        let queued = push_json(r#"{"action":"Next"}"#);
        assert_eq!(queued["ok"], json!(true), "{queued}");
        assert_eq!(queued["pending"], json!(1), "mode 缺省走队列");
        assert_eq!(queued["known"], json!(true));
        assert_eq!(queued["evicted"], Value::Null);

        // 单格覆盖单格：两次 hot 只留最后一次，所以待取总数是 2 而不是 3。
        assert_eq!(
            push_json(r#"{"action":"play","mode":"hot"}"#)["pending"],
            json!(2)
        );
        assert_eq!(
            push_json(r#"{"action":"pause","mode":"hot"}"#)["pending"],
            json!(2)
        );

        let first = reply(zt_core_pending_action_poll());
        assert_eq!(first["action"], json!("pause"), "hot 优先于队列");
        assert_eq!(first["pending"], json!(1));
        assert_eq!(first["known"], json!(true));
        assert_eq!(first["dropped"], json!(0));

        let second = reply(zt_core_pending_action_poll());
        assert_eq!(second["action"], json!("next"));
        assert_eq!(second["pending"], json!(0));

        let empty = reply(zt_core_pending_action_poll());
        assert_eq!(empty["ok"], json!(true));
        assert_eq!(
            empty["action"],
            json!(""),
            "没动作时回空串，与 Tauri 版一致"
        );
        assert_eq!(empty["known"], json!(false), "空串不是已知动作");
    }

    #[test]
    fn push_rejects_bad_input_with_stable_codes() {
        let _serial = guard();
        reply(zt_core_pending_action_clear());

        assert_eq!(push_json("not json")["code"], json!("bad_request"));
        assert_eq!(
            push_json("{}")["code"],
            json!("bad_request"),
            "缺 action 字段"
        );
        assert_eq!(push_json(r#"{"action":42}"#)["code"], json!("bad_request"));
        assert_eq!(
            push_json(r#"{"action":"next","mode":"side"}"#)["code"],
            json!("bad_request")
        );
        assert_eq!(
            push_json(r#"{"action":"next track"}"#)["code"],
            json!("invalid_action")
        );
        assert_eq!(
            push_json(r#"{"action":""}"#)["code"],
            json!("invalid_action")
        );

        // 空指针与非法 UTF-8 也不能外溢。
        let bad_utf8 = CString::new(b"{\"action\":\"next\"}\xff".to_vec()).unwrap();
        let reply_text = reply(zt_core_pending_action_push(bad_utf8.as_ptr()));
        assert_eq!(reply_text["code"], json!("bad_request"));
        assert_eq!(
            reply(zt_core_pending_action_push(std::ptr::null()))["code"],
            json!("bad_request")
        );

        assert_eq!(pending_count(), 0, "被拒的入参不该进队列");
        assert_eq!(reply(zt_core_pending_action_clear())["cleared"], json!(0));
    }

    #[test]
    fn unknown_but_well_formed_action_is_kept_and_flagged() {
        let _serial = guard();
        reply(zt_core_pending_action_clear());
        let pushed = push_json(r#"{"action":"seek-forward"}"#);
        assert_eq!(pushed["ok"], json!(true));
        assert_eq!(pushed["known"], json!(false));
        let polled = reply(zt_core_pending_action_poll());
        assert_eq!(polled["action"], json!("seek-forward"));
        assert_eq!(polled["known"], json!(false));
    }
}
