mod api;
mod bili_audio;
mod bilibili;
// 本地优先能力的 invoke 命令面（账号 / 曲库 / 音源 / 歌词偏好）。
pub mod commands;
// 本地 SQLite 底座（账号/收藏/歌单/歌词偏好/出站队列）。
// 声明为 pub：本 crate 是 rlib，私有且暂未被 run() 使用的模块会被判成 dead_code。
pub mod db;
// 多音源抽象层：统一模型 / Provider 契约 / 注册表调度与回退。
pub mod sources;
// ZT 跨设备同步：收藏 / 歌单 / 歌单曲目的 PocketBase 运输层。
pub mod sync;
// 歌词四级优先级引擎（手动绑定 / 自动记忆 / 本源 / 跨源）。
pub mod lyrics_pref;
#[cfg(target_os = "linux")]
mod linux_mpris;
mod media_metadata;
mod nagi_bridge;
mod media_playback;
mod pending_action;
mod playback_capture;
#[cfg(desktop)]
mod tray;
mod webdav;
#[cfg(target_os = "windows")]
mod windows_smtc;

use serde::{Deserialize, Serialize};
use serde_json::Value;
use tauri::Manager;

pub(crate) const API_TIMEOUT_SECS: u64 = 15;
// 版本号从 Cargo.toml 取，别再手写：这里曾是第 5 处版本号，早就漂到 0.1.0 了，
// 而 check:versions 只守 package.json / tauri.conf.json / Cargo.toml / Cargo.lock 四处。
pub(crate) const APP_USER_AGENT: &str = concat!(
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) zheting/",
    env!("CARGO_PKG_VERSION"),
    " Chrome/120.0.0.0 Safari/537.36"
);
const NATIVE_MEDIA_PLUGIN_NAME: &str = "nativeMedia";

/// 普通 API / 同步请求统一走 rustls。
/// Windows 目标为了 `bili_audio` 的 Schannel 回退额外启用了 `native-tls`（见 Cargo.toml），
/// Cargo feature 合并后 `Client::builder()` 的默认 TLS 后端不再稳定；这里显式锁定 rustls。
pub(crate) fn http_client(timeout: std::time::Duration) -> Result<reqwest::Client, reqwest::Error> {
    http_client_builder().timeout(timeout).build()
}

/// 与 [`http_client`] 同源的 rustls builder，供需要自定义重定向策略的调用方使用。
pub(crate) fn http_client_builder() -> reqwest::ClientBuilder {
    reqwest::Client::builder().use_rustls_tls()
}

pub(crate) struct AppState {
    pub(crate) client: reqwest::Client,
}

#[derive(Default)]
pub(crate) struct TrayState(pub(crate) std::sync::Mutex<std::collections::VecDeque<String>>);

pub(crate) struct NativeMediaState {
    #[cfg(target_os = "linux")]
    pub(crate) mpris: linux_mpris::LinuxMprisState,
    #[cfg(target_os = "windows")]
    pub(crate) smtc: windows_smtc::WindowsSmtcState,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct ApiRequest {
    pub(crate) provider: Option<String>,
    pub(crate) base: String,
    pub(crate) endpoint: String,
    pub(crate) params: Value,
    pub(crate) method: String,
    pub(crate) body: Option<Value>,
    pub(crate) cookie: Option<String>,
    pub(crate) allow_error_body: Option<bool>,
}

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct ApiResponse {
    pub(crate) data: Value,
    pub(crate) cookie: String,
}

#[derive(Debug, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct NativePendingAction {
    pub(crate) action: String,
}

#[derive(Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ClientErrorLog {
    level: String,
    message: String,
    stack: Option<String>,
    source: Option<String>,
}

#[tauri::command]
fn dev_report_client_error(log: ClientErrorLog) {
    if cfg!(any(debug_assertions, feature = "dev-channel")) {
        log::error!(
            "[client:{}] {}{}{}",
            log.level,
            log.message,
            log.source
                .map(|source| format!("\nsource: {source}"))
                .unwrap_or_default(),
            log.stack
                .map(|stack| format!("\n{stack}"))
                .unwrap_or_default()
        );
    }
}

#[tauri::command]
fn dev_open_devtools(window: tauri::WebviewWindow) -> Result<(), String> {
    #[cfg(any(debug_assertions, feature = "dev-channel"))]
    {
        window.open_devtools();
        Ok(())
    }
    #[cfg(not(any(debug_assertions, feature = "dev-channel")))]
    {
        let _ = window;
        Err("Developer tools are disabled in stable builds".into())
    }
}

#[tauri::command]
fn open_external_url(url: String) -> Result<(), String> {
    if url.len() > 8192 { return Err("Invalid external URL".into()); }
    let parsed = reqwest::Url::parse(&url).map_err(|_| "Invalid external URL")?;
    if !matches!(parsed.scheme(), "http" | "https") || parsed.host_str().is_none() || !parsed.username().is_empty() || parsed.password().is_some() {
        return Err("Invalid external URL".into());
    }
    #[cfg(target_os = "windows")]
    {
        use windows::core::{w, PCWSTR};
        use windows::Win32::UI::Shell::ShellExecuteW;
        use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;
        let wide: Vec<u16> = parsed.as_str().encode_utf16().chain(std::iter::once(0)).collect();
        let result = unsafe { ShellExecuteW(None, w!("open"), PCWSTR(wide.as_ptr()), PCWSTR::null(), PCWSTR::null(), SW_SHOWNORMAL) };
        if result.0 as isize <= 32 { return Err("Unable to open external URL".into()); }
        Ok(())
    }
    #[cfg(target_os = "linux")]
    {
        std::process::Command::new("xdg-open").arg(parsed.as_str()).spawn().map_err(|_| "Unable to open external URL")?;
        Ok(())
    }
    #[cfg(not(any(target_os = "windows", target_os = "linux")))]
    { Err("External URL opening is unavailable on this platform".into()) }
}

fn native_media_plugin() -> tauri::plugin::TauriPlugin<tauri::Wry> {
    tauri::plugin::Builder::new(NATIVE_MEDIA_PLUGIN_NAME)
        .setup(|app, api| {
            #[cfg(target_os = "linux")]
            {
                let _ = api;
                app.manage(NativeMediaState {
                    mpris: linux_mpris::LinuxMprisState::new(),
                });
            }

            #[cfg(target_os = "windows")]
            {
                // WebView2 GPU flags live in tauri.conf.json / tauri.dev.conf.json:
                // --enable-gpu-rasterization --enable-zero-copy.
                // Discrete GPU is not forced by default (battery/fan cost on dual-GPU laptops);
                // use Windows Settings > System > Display > Graphics per-app preference when needed.
                let _ = (app, api);
            }

            #[cfg(not(any(target_os = "linux", target_os = "windows")))]
            {
                let _ = api;
                app.manage(NativeMediaState {});
            }

            Ok(())
        })
        .build()
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    #[cfg(target_os = "windows")]
    if let Err(error) = windows_smtc::set_process_app_id() {
        eprintln!("failed to set Windows AppUserModelID: {error}");
    }

    let client = http_client_builder()
        .timeout(std::time::Duration::from_secs(API_TIMEOUT_SECS))
        // 禁用自动重定向：防止白名单 host 302 到内网/攻击者地址绕过 SSRF 校验
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .expect("failed to create HTTP client");

    let builder = tauri::Builder::default();
    #[cfg(target_os = "android")]
    let builder = builder.plugin(tauri_plugin_zt_player::init());
    builder
        .manage(AppState { client })
        .manage(TrayState::default())
        .manage(bilibili::BiliState::default())
        .manage(bili_audio::AudioProxy::default())
        .register_asynchronous_uri_scheme_protocol(bili_audio::SCHEME, |context, request, responder| {
            bili_audio::respond(context.app_handle(), request, responder);
        })
        .plugin(native_media_plugin())
        .setup(|app| {
            // 本地优先底座：SQLite 曲库 + 音源注册表 + 本地会话。
            // 打开失败不 panic——本地库写坏不该让应用起不来，命令层会统一回明确错误。
            let netease_auth = std::sync::Arc::new(sources::NeteaseAuth::default());
            let netease = std::sync::Arc::new(sources::NeteaseProvider::new(
                app.state::<AppState>().client.clone(),
                std::sync::Arc::clone(&netease_auth),
            ));
            let registry = std::sync::Arc::new(sources::Registry::new(vec![netease]));
            // create_dir_all 是 io::Result、Db::open 是 rusqlite::Result，两者不能
            // 串在一条 and_then 上；先各自映射成同一种 String 错误再合并。
            let dir = app.path().app_data_dir().map_err(|e| format!("cannot resolve app data dir: {e}"));
            let opened = match &dir {
                Ok(path) => std::fs::create_dir_all(path)
                    .map_err(|e| format!("cannot create app data dir: {e}"))
                    .and_then(|()| db::Db::open(path.join("local-library.db")).map_err(|e| format!("cannot open local library: {e}")))
                    .map(std::sync::Arc::new),
                Err(error) => Err(error.clone()),
            };
            let local = match opened {
                Ok(handle) => {
                    log::info!("local library ready");
                    commands::LocalState::ready(handle, std::sync::Arc::clone(&registry), std::sync::Arc::clone(&netease_auth))
                }
                Err(error) => {
                    log::error!("{error}");
                    commands::LocalState::broken(error, std::sync::Arc::clone(&registry), std::sync::Arc::clone(&netease_auth))
                }
            };
            app.manage(local);

            #[cfg(target_os = "windows")]
            {
                let window = app.get_webview_window("main").ok_or_else(|| {
                    std::io::Error::new(std::io::ErrorKind::NotFound, "main window not found")
                })?;
                let hwnd = window.hwnd()?.0 as isize;
                app.manage(NativeMediaState {
                    smtc: windows_smtc::WindowsSmtcState::new(hwnd),
                });
            }

            #[cfg(desktop)]
            {
                // 单实例：桌面端再次启动时聚焦已有窗口，避免多开
                app.handle()
                    .plugin(tauri_plugin_single_instance::init(|app, _argv, _cwd| {
                        if let Some(window) = app.get_webview_window("main") {
                            let _ = window.unminimize();
                            let _ = window.show();
                            let _ = window.set_focus();
                        }
                    }))?;
                // 窗口状态：记住桌面端窗口大小与位置
                app.handle()
                    .plugin(tauri_plugin_window_state::Builder::default().build())?;
                // 开机自启：只注册命令，**不自动开启**——现状保持由用户在托盘菜单里勾选
                app.handle().plugin(tauri_plugin_autostart::init(
                    tauri_plugin_autostart::MacosLauncher::LaunchAgent,
                    None,
                ))?;
                tray::setup(app)?;
            }
            if cfg!(any(debug_assertions, feature = "dev-channel")) {
                app.handle().plugin(
                    tauri_plugin_log::Builder::default()
                        .level(log::LevelFilter::Info)
                        .build(),
                )?;
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            api::api_request,
            bilibili::bili_qr_start,
            bilibili::bili_qr_poll,
            bilibili::bili_qr_cancel,
            bilibili::bili_session,
            bilibili::bili_profile,
            bilibili::bili_logout,
            bilibili::bili_wbi_keys,
            bilibili::bili_search,
            bilibili::bili_favorites,
            bilibili::bili_favorite_items,
            bilibili::bili_fav_create,
            bilibili::bili_fav_delete,
            bilibili::bili_fav_deal,
            bilibili::bili_fav_membership,
            bilibili::bili_fav_info,
            bilibili::bili_fav_edit,
            bilibili::bili_resolve,
    bilibili::bili_view_detail,
    bilibili::bili_subtitles,
            media_metadata::updateMetadata,
            media_playback::updatePlaybackState,
            pending_action::pollPendingAction,
            nagi_bridge::nagi_bridge_enabled,
            nagi_bridge::nagi_bridge_publish,
            webdav::webdav_list_audio,
            webdav::webdav_cache_audio,
            playback_capture::playback_capture,
            commands::account_create,
            commands::account_login,
            commands::account_current,
            commands::account_logout,
            commands::account_change_password,
            commands::account_delete,
            commands::favorites_list,
            commands::favorite_status,
            commands::favorite_add,
            commands::favorite_remove,
            commands::playlist_create,
            commands::playlist_list,
            commands::playlist_tracks,
            commands::playlist_add_tracks,
            commands::playlist_remove_track,
            commands::playlist_rename,
            commands::playlist_delete,
            commands::sources_status,
            commands::source_set_token,
            commands::source_search,
            commands::source_stream,
            commands::source_lyrics,
            commands::source_lyric_bind,
            commands::source_lyric_offset,
            commands::source_lyric_unbind,
            commands::local_pending_changes,
            commands::sync_set_session,
            commands::sync_now,
            commands::sync_status,
            dev_report_client_error,
            dev_open_devtools,
            open_external_url
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
