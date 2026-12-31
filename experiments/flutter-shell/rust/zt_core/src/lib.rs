//! 哲听 Flutter 实验的 Rust 内核 FFI 门面。
//!
//! 对外只暴露稳定的 C ABI。这里保留版本号与 SSRF 白名单校验两个轻量导出，
//! 网络代理（`zt_core_api_request`）在 [`api`] 模块，本地数据库（`zt_core_db_*`）在
//! [`db`] 模块，WebDAV 扫描与音频缓存（`zt_core_webdav_*`）在 [`webdav`] 模块，
//! PocketBase 同步（`zt_core_sync_*`）在 [`sync`] 模块，B 站纯逻辑（`zt_core_bili_*`）在
//! [`bilibili`] 模块，B 站音频本机代理（`zt_core_bili_audio_*`）在 [`bili_audio`] 模块，
//! 多音源抽象层（Provider 契约 / 注册表 / 归一化 / 网易云 WEAPI）在 [`sources`] 模块。
//!
//! 所有返回 `*mut c_char` 的导出共用 [`zt_core_string_free`] 释放，出错一律是
//! `{"ok":false,...}` 的 JSON，不会把 panic 或裸指针漏给宿主。

use std::ffi::{c_char, CStr, CString};

// 白名单只有一份定义：api 模块的 SSRF 校验与下面的 zt_core_host_allowed 共用，避免两处漂移。
use api::NETEASE_ALLOWED_HOSTS;

mod api;
// 数据层对外只经 C ABI 用，但模块本身是 pub：`pub use` 的门面（SCHEMA_VERSION / prefs_* /
// open_at）要能被 rlib 使用者看到，才不会退化成"只在测试里用到的死代码"。
pub mod db;
// 同 db：模块 pub 是为了让 PROPFIND 解析、URL/origin 校验这些纯逻辑能被 rlib 使用者与测试
// 直接调，对外真正的契约仍是 `zt_core_webdav_list_audio` / `zt_core_webdav_cache_audio`。
pub mod webdav;
// 原生媒体会话（元数据 + 播放状态）与待取走的媒体按键动作。同样声明为 pub：归一化规则与队列
// 语义要能被 rlib 使用者与测试直接调，对外的契约是 `zt_core_media_*` / `zt_core_pending_action_*`。
pub mod native_media;
pub mod pending_action;
// Nagi 歌词面板的本地文件桥：只写 `%LOCALAPPDATA%\Nagi\media_*.json`，不起监听、不联网。
pub mod nagi_bridge;
// PocketBase 同步运输层（收藏 / 歌单 / 歌单曲目 / 歌词绑定）。模块 pub 的理由同 db：
// pb_date / pb_escape / list_url 与合并策略这些纯逻辑要能被 rlib 使用者与测试直接调，
// 对外的契约是 `zt_core_sync_set_session` / `zt_core_sync_status` / `zt_core_sync_flush`。
pub mod sync;
// ZT 同步账户（PocketBase users）的登录/注册 C ABI：`zt_core_sync_login` /
// `zt_core_sync_register`。只做请求，会话交给 `zt_core_sync_set_session`。
pub mod sync_auth;
// B 站模块的纯逻辑（WBI 签名、BV 号 / 链接解析、接口地址与表单构造、响应映射），
// 对外的契约是 `zt_core_bili_*`。
pub mod bilibili;
// B 站网络命令层（对照原 `bili_*` Tauri 命令）：接进 `zt_core_bili_invoke` 的同一张方法表，
// 持有进程级登录会话（可选经设备偏好落盘）。模块 pub 是为了让会话与请求构造能被测试直接调。
pub mod bilibili_net;
// B 站音频本机代理（loopback HTTP，对应原 `src-tauri/src/bili_audio.rs`）：注册 CDN 镜像组、
// Range 转发与镜像切换。`bili_resolve` 注册音轨后返回这里的代理地址，对外的契约是
// `zt_core_bili_audio_*`。
pub mod bili_audio;
// 多音源抽象层（原 `src-tauri/src/sources/`）：统一模型、Provider 契约、注册表调度与
// 网易云 WEAPI Provider。纯逻辑与同步 FFI 分发 `zt_core_sources_invoke` 都在这里。
pub mod sources;

const ABI_VERSION: u32 = 1;
const CORE_VERSION: &str = concat!(env!("CARGO_PKG_VERSION"), "-flutter-experiment");

#[no_mangle]
pub extern "C" fn zt_core_abi_version() -> u32 {
    ABI_VERSION
}

/// 返回新分配的 C 字符串，调用方必须用 [`zt_core_string_free`] 释放。
///
/// 本库所有返回 `*mut c_char` 的函数（含 [`api::zt_core_api_request`]、[`db`] 的
/// `zt_core_db_*` 与 [`webdav`] 的 `zt_core_webdav_*`）共用这一个释放入口。
#[no_mangle]
pub extern "C" fn zt_core_version() -> *mut c_char {
    CString::new(CORE_VERSION)
        .map(CString::into_raw)
        .unwrap_or(std::ptr::null_mut())
}

#[no_mangle]
pub extern "C" fn zt_core_string_free(ptr: *mut c_char) {
    if ptr.is_null() {
        return;
    }
    // SAFETY: 指针只来自本库返回 *mut c_char 的导出函数（zt_core_version / zt_core_api_request /
    // zt_core_db_* / zt_core_webdav_*），且每个指针只释放一次。
    unsafe {
        drop(CString::from_raw(ptr));
    }
}

/// 返回 1 表示 host 在网易云白名单内，0 表示拒绝；空指针或非法 UTF-8 一律拒绝。
#[no_mangle]
pub extern "C" fn zt_core_host_allowed(host: *const c_char) -> i32 {
    if host.is_null() {
        return 0;
    }
    // SAFETY: 调用方保证传进来的是以 NUL 结尾的 C 字符串。
    let Ok(text) = unsafe { CStr::from_ptr(host) }.to_str() else {
        return 0;
    };
    i32::from(NETEASE_ALLOWED_HOSTS.iter().any(|h| *h == text))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn whitelist_matches_exactly() {
        let allowed = CString::new("music.163.com").unwrap();
        let denied_suffix = CString::new("attacker-music.163.com").unwrap();
        assert_eq!(zt_core_host_allowed(allowed.as_ptr()), 1);
        assert_eq!(zt_core_host_allowed(denied_suffix.as_ptr()), 0);
        assert_eq!(zt_core_host_allowed(std::ptr::null()), 0);
    }

    #[test]
    fn version_round_trips() {
        let ptr = zt_core_version();
        assert!(!ptr.is_null());
        let text = unsafe { CStr::from_ptr(ptr) }.to_str().unwrap().to_owned();
        zt_core_string_free(ptr);
        assert!(text.ends_with("-flutter-experiment"));
    }
}
