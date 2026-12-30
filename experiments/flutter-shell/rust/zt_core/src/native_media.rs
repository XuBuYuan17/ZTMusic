//! 原生媒体会话（元数据 + 播放状态），从 `src-tauri/src/media_metadata.rs` 的
//! `updateMetadata` 与 `src-tauri/src/media_playback.rs` 的 `updatePlaybackState` 搬迁而来。
//!
//! 原实现两条命令都只是把参数塞给 `NativeMediaState` 里的 SMTC（Windows）/ MPRIS（Linux）
//! 线程：有界通道容量 8、`try_send` 塞满即丢、消费端拿最新一条去更新系统媒体卡片；按钮回调
//! 再反向写一格待取动作（那部分在 [`crate::pending_action`]）。**通道、WinRT 公寓线程、
//! MPRIS bus name 这些都得贴着平台 API，非 Tauri 环境下搬不过来，也没有可搬的语义**。
//! 这里留下来的是两件事：
//! 1. 会话数据模型与**取值归一化**（时长 NaN/负数/荒谬值、进度不超出时长、封面 URL 只留能
//!    被系统解析的 scheme、文本按字符数截断）——原版把裸值直接喂给 WinRT，坏值表现为卡片
//!    时长乱跳或缩略图丢失，现在在入口就收敛掉；
//! 2. 一份进程内的「当前会话」快照 + 单调递增的 `seq`，让 Rust 侧（将来是 Android JNI 回调、
//!    桌面端 SMTC 桥）能读到同一份状态，不必让 Dart 把参数原样再传一遍。
//!
//! 没搬的东西，逐条列清楚：
//! - `windows_smtc.rs` / `linux_mpris.rs` 的线程、通道容量 8 与 `note_send` 的「通道死了只记
//!   一次日志」策略：属于平台 sink，改由宿主（Dart 平台通道 / 原生插件）承担。
//! - 前端 `src/lib/player/native-media.ts` 的防抖与阈值（元数据变化立即同步、播放状态 500ms
//!   防抖、进度变化阈值 `NATIVE_POSITION_THRESHOLD`）：留在 Dart，那是调用节奏不是数据模型。
//! - `duration` 在两条命令里重复出现：SMTC 的时间轴只用 `updatePlaybackState` 的 `duration`，
//!   MPRIS 的元数据用 `updateMetadata` 的。这里合成一个 [`MediaSession::effective_duration`]
//!   ——播放状态里的时长优先，为 0 时退回元数据时长，与两条平台路径的实际取值一致。
//!
//! # C ABI 协议
//!
//! 四个导出返回的都是新分配的 JSON C 字符串，用完交给 [`crate::zt_core_string_free`]，
//! 出参形状统一是**更新后的整份快照**（Dart 不必再回读一次）：
//! ```json
//! { "ok": true, "seq": 7,
//!   "metadata": { "title": "歌", "artist": "歌手", "coverUrl": "https://…", "duration": 213.5 },
//!   "playback": { "playing": true, "position": 12.0, "duration": 213.5 },
//!   "duration": 213.5, "error": null }
//! ```
//! 入参字段名按 camelCase，同时接受等价的 snake_case（`coverUrl` / `cover_url`），与
//! [`crate::api`] 的容错口径一致。字段必填：`duration` 缺省成 0 会让系统卡片显示「0:00」，
//! 与其默默填 0 不如报错。
//!
//! - [`zt_core_media_metadata_update`]：`{ "title", "artist", "coverUrl", "duration" }`
//!   （时长单位秒；`NaN`/`Infinity`/负数按 0 处理）
//! - [`zt_core_media_playback_update`]：`{ "playing", "position", "duration" }`
//!   （进度会被夹到 `[0, duration]`）
//! - [`zt_core_media_snapshot`]：只读，不改状态
//! - [`zt_core_media_reset`]：清空会话（播放端销毁时用），`seq` 不回退，便于宿主判断「变没变」
//!
//! 错误统一 `{ "ok": false, "code": "bad_request" | "internal", "seq": <当前值>, "error": "…" }`。

use std::ffi::{c_char, CStr};
use std::panic::AssertUnwindSafe;
use std::sync::{Mutex, MutexGuard};

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use crate::api::into_c_string;

/// 曲名/歌手名截断长度，与 `nagi_bridge.rs` 外部面板的上限同量级：系统卡片本来也放不下更长。
pub const MAX_TEXT_CHARS: usize = 512;

/// 封面 URL 截断长度。
pub const MAX_COVER_URL_CHARS: usize = 2048;

/// 时长/进度的合理上限（24 小时）。超过的一律按上限收：SMTC 的时间轴是
/// `(秒 * 1e7) as i64` 的 100ns 计数，荒谬时长会直接溢出成负数。
pub const MAX_SECONDS: f64 = 86_400.0;

/// 连兜底 JSON 都要用的最后一级返回，必须是合法 JSON 且不含 NUL。
const FALLBACK_JSON: &str = r#"{"ok":false,"seq":0,"metadata":null,"playback":null,"code":"internal","error":"zt_core internal error"}"#;

/// 秒数收敛：非有限值（`NaN`/`Infinity`）与负数按 0，超长封顶。
fn sanitize_seconds(value: f64) -> f64 {
    if !value.is_finite() || value < 0.0 {
        0.0
    } else {
        value.min(MAX_SECONDS)
    }
}

/// 按**字符**数截断（不是字节）：标题里全是中文时按字节切会在字符中间断开。
fn truncate_chars(value: &str, limit: usize) -> String {
    value.trim().chars().take(limit).collect()
}

/// 封面 URL 是否值得往下传。原版是让 WinRT `CreateUri` 去试、失败只记一条 warn，
/// 这里提前判掉：空值、以及 http/https/file 之外的 scheme（`data:` 内联图能大到挤爆卡片）。
/// `http://127.0.0.1:port/cover.jpg` 这类本机回环地址保留——应用自己起的封面服务就长这样。
fn kept_cover_url(raw: &str) -> String {
    let trimmed = raw.trim();
    let lowered = trimmed.to_ascii_lowercase();
    let usable = ["http://", "https://", "file://"]
        .iter()
        .any(|scheme| lowered.starts_with(scheme));
    if usable {
        truncate_chars(trimmed, MAX_COVER_URL_CHARS)
    } else {
        String::new()
    }
}

/// 歌曲元数据，对应原 `WindowsSmtcMessage::Metadata` / `LinuxMprisMessage::Metadata`。
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MediaMetadata {
    pub title: String,
    pub artist: String,
    #[serde(alias = "cover_url")]
    pub cover_url: String,
    pub duration: f64,
}

impl MediaMetadata {
    /// 收敛字段：trim + 截断 + 时长与封面清洗。
    pub fn normalized(mut self) -> Self {
        self.title = truncate_chars(&self.title, MAX_TEXT_CHARS);
        self.artist = truncate_chars(&self.artist, MAX_TEXT_CHARS);
        self.cover_url = kept_cover_url(&self.cover_url);
        self.duration = sanitize_seconds(self.duration);
        self
    }

    /// 没有任何可展示内容（曲名歌手名都空）——平台侧可以把会话关掉。
    pub fn is_blank(&self) -> bool {
        self.title.is_empty() && self.artist.is_empty()
    }
}

/// 播放状态，对应原 `WindowsSmtcMessage::Playback` / `LinuxMprisMessage::Playback`。
#[derive(Debug, Clone, Copy, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlaybackState {
    pub playing: bool,
    pub position: f64,
    pub duration: f64,
}

impl PlaybackState {
    /// 收敛字段：先清洗时长与进度，再把进度夹进 `[0, duration]`——进度超过时长会让
    /// 系统进度条画到轨道外，MPRIS 那边还会被校验成非法状态。
    pub fn normalized(mut self) -> Self {
        self.position = sanitize_seconds(self.position);
        self.duration = sanitize_seconds(self.duration);
        if self.duration > 0.0 && self.position > self.duration {
            self.position = self.duration;
        }
        self
    }
}

/// 当前会话：元数据 + 播放状态 + 变更序号。
#[derive(Debug, Clone, Default, PartialEq)]
pub struct MediaSession {
    pub metadata: MediaMetadata,
    pub playback: PlaybackState,
    /// 每次成功更新 +1，用于「和上次比有没有变」。
    pub seq: u64,
}

impl MediaSession {
    /// 时间轴实际使用的时长：播放状态优先，为 0 时退回元数据（见模块注释）。
    pub fn effective_duration(&self) -> f64 {
        if self.playback.duration > 0.0 {
            self.playback.duration
        } else {
            self.metadata.duration
        }
    }

    /// 写入元数据，返回新的 `seq`。
    pub fn set_metadata(&mut self, metadata: MediaMetadata) -> u64 {
        self.metadata = metadata.normalized();
        self.seq = self.seq.wrapping_add(1);
        self.seq
    }

    /// 写入播放状态，返回新的 `seq`。
    pub fn set_playback(&mut self, playback: PlaybackState) -> u64 {
        self.playback = playback.normalized();
        // 播放状态里的时长顺手回填元数据，避免两条路径各存一份不一致的时长。
        if self.playback.duration > 0.0 {
            self.metadata.duration = self.playback.duration;
        }
        self.seq = self.seq.wrapping_add(1);
        self.seq
    }

    /// 清空会话，`seq` 保留（宿主据此判断"清空也是一次变更"）。
    pub fn reset(&mut self) -> u64 {
        self.metadata = MediaMetadata::default();
        self.playback = PlaybackState::default();
        self.seq = self.seq.wrapping_add(1);
        self.seq
    }
}

/// 快照的统一 JSON 形状，四个导出共用。
fn snapshot_json(session: &MediaSession) -> String {
    json!({
        "ok": true,
        "seq": session.seq,
        "metadata": session.metadata,
        "playback": session.playback,
        "duration": session.effective_duration(),
        "error": Value::Null,
    })
    .to_string()
}

/// 空会话写成 `const` 字面量，好让全局 `static` 不依赖 `LazyLock`（`String::new()` 是 const）。
const EMPTY_SESSION: MediaSession = MediaSession {
    metadata: MediaMetadata {
        title: String::new(),
        artist: String::new(),
        cover_url: String::new(),
        duration: 0.0,
    },
    playback: PlaybackState {
        playing: false,
        position: 0.0,
        duration: 0.0,
    },
    seq: 0,
};

static SESSION: Mutex<MediaSession> = Mutex::new(EMPTY_SESSION);

/// 取全局会话。中毒锁继续用：结构体里全是 `String`/`f64`，不值得因为一次 panic 让卡片卡死。
fn locked() -> MutexGuard<'static, MediaSession> {
    SESSION
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// 更新元数据并返回收敛后的快照。
pub fn update_metadata(metadata: MediaMetadata) -> MediaSession {
    let mut session = locked();
    session.set_metadata(metadata);
    session.clone()
}

/// 更新播放状态并返回收敛后的快照。
pub fn update_playback(playback: PlaybackState) -> MediaSession {
    let mut session = locked();
    session.set_playback(playback);
    session.clone()
}

/// 只读快照。
pub fn snapshot() -> MediaSession {
    locked().clone()
}

/// 清空会话，返回新的 `seq`。
pub fn reset() -> u64 {
    locked().reset()
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct MetadataRequest {
    title: String,
    artist: String,
    #[serde(alias = "cover_url")]
    cover_url: String,
    duration: f64,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct PlaybackRequest {
    playing: bool,
    position: f64,
    duration: f64,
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

/// 包住一个 FFI 调用：panic 兜住不外溢（外溢会直接带走宿主进程）。
fn guarded(build: impl FnOnce() -> String) -> *mut c_char {
    let text = match std::panic::catch_unwind(AssertUnwindSafe(build)) {
        Ok(text) => text,
        Err(_) => FALLBACK_JSON.to_string(),
    };
    into_c_string(text)
}

fn bad_request(message: &str) -> String {
    json!({
        "ok": false,
        "code": "bad_request",
        "seq": snapshot().seq,
        "metadata": Value::Null,
        "playback": Value::Null,
        "error": message,
    })
    .to_string()
}

/// 更新原生媒体元数据（对应 Tauri 版的 `updateMetadata`）。入参见模块注释。
#[no_mangle]
pub extern "C" fn zt_core_media_metadata_update(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        let raw = match request_text(request_json) {
            Ok(raw) => raw,
            Err(error) => return bad_request(&error),
        };
        let request: MetadataRequest = match serde_json::from_str(raw) {
            Ok(request) => request,
            Err(error) => return bad_request(&format!("Invalid request JSON: {error}")),
        };
        let session = update_metadata(MediaMetadata {
            title: request.title,
            artist: request.artist,
            cover_url: request.cover_url,
            duration: request.duration,
        });
        snapshot_json(&session)
    })
}

/// 更新原生播放状态（对应 Tauri 版的 `updatePlaybackState`）。入参见模块注释。
#[no_mangle]
pub extern "C" fn zt_core_media_playback_update(request_json: *const c_char) -> *mut c_char {
    guarded(|| {
        let raw = match request_text(request_json) {
            Ok(raw) => raw,
            Err(error) => return bad_request(&error),
        };
        let request: PlaybackRequest = match serde_json::from_str(raw) {
            Ok(request) => request,
            Err(error) => return bad_request(&format!("Invalid request JSON: {error}")),
        };
        let session = update_playback(PlaybackState {
            playing: request.playing,
            position: request.position,
            duration: request.duration,
        });
        snapshot_json(&session)
    })
}

/// 读取当前会话快照，不改动状态。
#[no_mangle]
pub extern "C" fn zt_core_media_snapshot() -> *mut c_char {
    guarded(|| snapshot_json(&snapshot()))
}

/// 清空会话。
#[no_mangle]
pub extern "C" fn zt_core_media_reset() -> *mut c_char {
    guarded(|| {
        let seq = reset();
        json!({ "ok": true, "seq": seq, "cleared": true, "error": Value::Null }).to_string()
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    /// 会话是进程级全局状态，碰它的用例串行跑。
    static SESSION_TEST_LOCK: Mutex<()> = Mutex::new(());

    fn guard() -> MutexGuard<'static, ()> {
        SESSION_TEST_LOCK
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

    fn call(export: extern "C" fn(*const c_char) -> *mut c_char, raw: &str) -> Value {
        let request = CString::new(raw).unwrap();
        reply(export(request.as_ptr()))
    }

    fn metadata() -> MediaMetadata {
        MediaMetadata {
            title: "  夜航船  ".to_string(),
            artist: "河图".to_string(),
            cover_url: "https://p1.music.126.net/x.jpg".to_string(),
            duration: 213.5,
        }
    }

    #[test]
    fn metadata_normalization_cleans_every_field() {
        let clean = metadata().normalized();
        assert_eq!(clean.title, "夜航船", "trim 掉两侧空白");
        assert_eq!(clean.artist, "河图");
        assert_eq!(clean.cover_url, "https://p1.music.126.net/x.jpg");
        assert_eq!(clean.duration, 213.5);
        assert!(!clean.is_blank());
        assert!(MediaMetadata::default().is_blank());

        let long = MediaMetadata {
            title: "字".repeat(MAX_TEXT_CHARS + 300),
            ..MediaMetadata::default()
        }
        .normalized();
        assert_eq!(long.title.chars().count(), MAX_TEXT_CHARS);
        assert_eq!(
            long.title,
            "字".repeat(MAX_TEXT_CHARS),
            "按字符截断，不留半个字"
        );

        for bad in [
            "data:image/png;base64,AAAA",
            "javascript:alert(1)",
            "  ",
            "//cdn/x.jpg",
        ] {
            let blank = MediaMetadata {
                cover_url: bad.to_string(),
                title: "t".to_string(),
                ..MediaMetadata::default()
            }
            .normalized();
            assert_eq!(blank.cover_url, "", "{bad} 不该往下传");
        }
        // 回环地址是应用自己的封面服务，不能被 scheme 白名单误杀。
        assert_eq!(
            kept_cover_url("http://127.0.0.1:4310/cover.jpg"),
            "http://127.0.0.1:4310/cover.jpg"
        );
        assert_eq!(
            kept_cover_url("FILE://C:/music/cover.jpg").to_ascii_lowercase(),
            "file://c:/music/cover.jpg"
        );
    }

    #[test]
    fn second_values_are_converged_before_hitting_the_platform() {
        for bad in [f64::NAN, f64::INFINITY, f64::NEG_INFINITY, -5.0] {
            assert_eq!(sanitize_seconds(bad), 0.0, "{bad}");
        }
        assert_eq!(sanitize_seconds(1e18), MAX_SECONDS);

        let clamped = PlaybackState {
            playing: true,
            position: 900.0,
            duration: 213.5,
        }
        .normalized();
        assert_eq!(clamped.position, 213.5, "进度不该超过时长");

        let nan = PlaybackState {
            playing: false,
            position: f64::NAN,
            duration: f64::NAN,
        }
        .normalized();
        assert_eq!((nan.position, nan.duration), (0.0, 0.0));

        // duration 为 0（未知时长）时不该拿 0 去夹进度。
        let unknown = PlaybackState {
            playing: true,
            position: 42.0,
            duration: 0.0,
        }
        .normalized();
        assert_eq!(unknown.position, 42.0);
    }

    #[test]
    fn session_merges_both_updates_and_counts_changes() {
        let mut session = MediaSession::default();
        assert_eq!(session.effective_duration(), 0.0);

        session.set_metadata(metadata());
        assert_eq!(session.seq, 1);
        assert_eq!(
            session.effective_duration(),
            213.5,
            "只有元数据时退回元数据时长"
        );

        session.set_playback(PlaybackState {
            playing: true,
            position: 10.0,
            duration: 0.0,
        });
        assert_eq!(session.seq, 2);
        assert_eq!(
            session.effective_duration(),
            213.5,
            "播放时长为 0 时不覆盖元数据时长"
        );

        session.set_playback(PlaybackState {
            playing: true,
            position: 10.0,
            duration: 240.0,
        });
        assert_eq!(session.seq, 3);
        assert_eq!(session.effective_duration(), 240.0);
        assert_eq!(
            session.metadata.duration, 240.0,
            "播放时长回填元数据，两边不打架"
        );

        let seq = session.reset();
        assert_eq!(seq, 4, "清空也算一次变更");
        assert!(session.metadata.is_blank());
        assert_eq!(session.playback, PlaybackState::default());
    }

    #[test]
    fn abi_returns_the_whole_snapshot_after_each_update() {
        let _serial = guard();
        reply(zt_core_media_reset());

        let meta = call(
            zt_core_media_metadata_update,
            r#"{"title":" 夜航船","artist":"河图","coverUrl":"https://cdn/x.jpg","duration":213.5}"#,
        );
        assert_eq!(meta["ok"], json!(true), "{meta}");
        assert_eq!(meta["metadata"]["title"], json!("夜航船"));
        assert_eq!(meta["metadata"]["coverUrl"], json!("https://cdn/x.jpg"));
        assert_eq!(meta["duration"], json!(213.5));
        let first_seq = meta["seq"].as_u64().expect("seq 是数字");

        // snake_case 别名同样接受，与 api 模块的容错口径一致。
        let alias = call(
            zt_core_media_metadata_update,
            r#"{"title":"t","artist":"a","cover_url":"HTTPS://cdn/y.jpg","duration":180}"#,
        );
        assert_eq!(alias["ok"], json!(true), "{alias}");
        assert_eq!(alias["metadata"]["coverUrl"], json!("HTTPS://cdn/y.jpg"));

        // duration 传 null 是坏请求而不是 0：默默填 0 会让卡片显示「0:00」。
        let bad = call(
            zt_core_media_metadata_update,
            r#"{"title":"t","artist":"a","cover_url":"","duration":null}"#,
        );
        assert_eq!(bad["ok"], json!(false));
        assert_eq!(bad["code"], json!("bad_request"));

        let playback = call(
            zt_core_media_playback_update,
            r#"{"playing":true,"position":900,"duration":213.5}"#,
        );
        assert_eq!(playback["playback"]["position"], json!(213.5));
        assert_eq!(playback["playback"]["playing"], json!(true));
        assert!(playback["seq"].as_u64().unwrap() > first_seq);

        let read = reply(zt_core_media_snapshot());
        assert_eq!(read["metadata"]["title"], json!("t"));
        assert_eq!(read["playback"]["position"], json!(213.5));
        assert_eq!(read["seq"], playback["seq"], "snapshot 只读，不该再推 seq");

        let cleared = reply(zt_core_media_reset());
        assert_eq!(cleared["ok"], json!(true));
        assert!(cleared["seq"].as_u64().unwrap() > read["seq"].as_u64().unwrap());
        assert_eq!(
            reply(zt_core_media_snapshot())["metadata"]["title"],
            json!("")
        );
    }

    #[test]
    fn abi_replies_json_for_every_degenerate_input() {
        let _serial = guard();
        for export in [zt_core_media_metadata_update, zt_core_media_playback_update] {
            assert_eq!(
                reply(export(std::ptr::null()))["code"],
                json!("bad_request")
            );
            let bad_utf8 = CString::new(b"{\"title\":\"x\"}\xff".to_vec()).unwrap();
            assert_eq!(
                reply(export(bad_utf8.as_ptr()))["code"],
                json!("bad_request")
            );
            assert_eq!(
                reply(export(c"not json".as_ptr()))["code"],
                json!("bad_request")
            );
            assert_eq!(
                reply(export(c"{}".as_ptr()))["code"],
                json!("bad_request"),
                "缺必填字段"
            );
            assert_eq!(
                reply(export(
                    c"{\"playing\":true,\"position\":\"12\",\"duration\":1}".as_ptr()
                ))["code"],
                json!("bad_request"),
                "数字字段不收字符串"
            );
        }
        // 只读导出在任何时刻都该回合法快照。
        assert_eq!(reply(zt_core_media_snapshot())["ok"], json!(true));
    }
}
