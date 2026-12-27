//! Opt-in structured playback trace. Never read arbitrary log files or raw HTTP bodies.
//! 与 lib.rs 的 dev-channel 同口径：仅 debug 构建或启用 dev-channel 时才采集，
//! 发布构建下 `Trace::begin()` 恒为空、`playback_capture` 返回 inactive 快照，不分配/不记录事件。
use serde_json::{json, Value};
use std::{collections::VecDeque, sync::Mutex, time::{Instant, SystemTime, UNIX_EPOCH}};

const LIMIT: usize = 512;
const CAPTURE_ENABLED: bool = cfg!(any(debug_assertions, feature = "dev-channel"));

fn disabled_snapshot() -> Value {
    json!({
        "active": false, "startedAtMs": 0, "dropped": 0, "limit": LIMIT, "disabled": true,
        "version": env!("CARGO_PKG_VERSION"), "platform": std::env::consts::OS, "events": [],
    })
}
struct Capture {
    generation: u64,
    started: Option<Instant>,
    epoch_ms: u64,
    rows: VecDeque<Value>,
    dropped: u64,
}
static CAPTURE: Mutex<Capture> = Mutex::new(Capture { generation: 0, started: None, epoch_ms: 0, rows: VecDeque::new(), dropped: 0 });

fn epoch_ms() -> u64 {
    SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_millis() as u64
}

#[derive(Clone, Copy)]
pub(crate) struct Trace(Option<u64>);
impl Trace {
    pub(crate) fn begin() -> Self {
        if !CAPTURE_ENABLED { return Self(None); }
        Self(CAPTURE.lock().ok().and_then(|c| c.started.map(|_| c.generation)))
    }
    // Callers supply only explicitly selected safe fields, never headers, URLs or bodies.
    pub(crate) fn event(self, stage: &'static str, details: impl FnOnce() -> Value) {
        let Some(generation) = self.0 else { return };
        let Ok(mut c) = CAPTURE.lock() else { return };
        if c.generation != generation { return; }
        let Some(started) = c.started else { return };
        if c.rows.len() >= LIMIT { c.rows.pop_front(); c.dropped += 1; }
        c.rows.push_back(json!({"stage":stage,"elapsedMs":started.elapsed().as_millis() as u64,"details":details()}));
    }
}
pub(crate) fn valid_bvid(bvid: &str) -> Option<&str> {
    (bvid.len()==12 && bvid.starts_with("BV") && bvid.as_bytes()[2..].iter().all(u8::is_ascii_alphanumeric)).then_some(bvid)
}
#[tauri::command]
pub fn playback_capture(action: String) -> Result<Value,String> {
    if !CAPTURE_ENABLED { return Ok(disabled_snapshot()); }
    let mut c = CAPTURE.lock().map_err(|_| "诊断会话不可用")?;
    match action.as_str() {
        "start" => { c.generation=c.generation.wrapping_add(1); c.started=Some(Instant::now()); c.epoch_ms=epoch_ms(); c.rows.clear(); c.dropped=0; },
        "stop" => { c.started=None; },
        "clear" => { c.generation=c.generation.wrapping_add(1); c.started=None; c.rows.clear(); c.dropped=0; c.epoch_ms=0; },
        "snapshot" => {},
        _ => return Err("诊断操作无效".into()),
    }
    Ok(json!({"active":c.started.is_some(),"startedAtMs":c.epoch_ms,"dropped":c.dropped,"limit":LIMIT,"version":env!("CARGO_PKG_VERSION"),"platform":std::env::consts::OS,"events":c.rows}))
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn session_bounds_and_stale_requests() {
        playback_capture("clear".into()).unwrap();
        let old=Trace::begin();
        playback_capture("start".into()).unwrap();
        old.event("old",||json!({}));
        let trace=Trace::begin();
        for n in 0..LIMIT+3 { trace.event("test",||json!({"n":n})); }
        let report=playback_capture("stop".into()).unwrap();
        assert_eq!(report["dropped"],3);
        assert_eq!(report["events"].as_array().unwrap().len(),LIMIT);
        trace.event("late",||json!({}));
        playback_capture("start".into()).unwrap();
        trace.event("stale",||json!({}));
        assert_eq!(playback_capture("snapshot".into()).unwrap()["events"].as_array().unwrap().len(),0);
        playback_capture("clear".into()).unwrap();
        assert!(valid_bvid("BV12jSUBzE6D").is_some());
        assert!(valid_bvid("https://secret").is_none());
    }
    #[test]
    fn disabled_snapshot_never_records_events() {
        let snapshot = disabled_snapshot();
        assert_eq!(snapshot["active"], false);
        assert_eq!(snapshot["disabled"], true);
        assert_eq!(snapshot["events"].as_array().unwrap().len(), 0);
        // debug/cargo test 构建下捕获开关应启用；发布构建（无 dev-channel）下应为 false。
        if cfg!(any(debug_assertions, feature = "dev-channel")) { assert!(CAPTURE_ENABLED); }
    }
}
