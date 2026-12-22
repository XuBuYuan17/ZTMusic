use tauri::menu::{CheckMenuItem, Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Manager, Runtime};
// 方法名是 autolaunch()（插件源码里写着 v3 才改名成 autostart），且要在作用域内才能当方法调
use tauri_plugin_autostart::ManagerExt;

use crate::TrayState;

fn show_main_window<R: Runtime>(app: &AppHandle<R>) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.unminimize();
        let _ = window.show();
        let _ = window.set_focus();
    }
}

fn queue_action<R: Runtime>(app: &AppHandle<R>, action: &str) {
    if let Some(state) = app.try_state::<TrayState>() {
        if let Ok(mut pending) = state.0.lock() {
            pending.push_back(action.to_string());
        }
    }
}

/// 切换开机自启，并把结果反映回菜单项的勾。
/// 失败时不动勾——显示一个和实际不符的状态比不显示更糟。
fn toggle_autostart<R: Runtime>(app: &AppHandle<R>, item: &CheckMenuItem<R>) {
    // autolaunch() 返回 State，不是 Result——插件没注册时这里是 panic 而不是 Err，
    // 所以调用方必须保证 setup 里已在 tray::setup 之前注册过插件（见 lib.rs 的顺序）
    let manager = app.autolaunch();
    let want_enabled = !manager.is_enabled().unwrap_or(false);
    let result = if want_enabled {
        manager.enable()
    } else {
        manager.disable()
    };
    if result.is_ok() {
        let _ = item.set_checked(want_enabled);
    }
}

/// 托盘图标：Windows 的托盘不会像 macOS 的 template image 那样自动按明暗重着色，
/// 所以这里自己出两套墨色，并按系统主题 + 实际小图标尺寸挑选，避免"彩色 logo 缩到 16px 糊成一坨"。
/// 资源由 tools/gen-tray-icons.ps1 生成（蒙版 = alpha × 暗度，保留 logo 内部白色纹路为负空间）。
#[cfg(target_os = "windows")]
fn tray_image() -> tauri::image::Image<'static> {
    let light = windows_uses_light_theme();
    // SM_CXSMICON 已经是 DPI 感知后的像素宽（100% 下 16，150% 下 24）
    let px = small_icon_px();
    match (light, px) {
        (false, 0..=17) => tauri::include_image!("../icons/tray/tray-dark-16.png"),
        (false, 18..=22) => tauri::include_image!("../icons/tray/tray-dark-20.png"),
        (false, 23..=28) => tauri::include_image!("../icons/tray/tray-dark-24.png"),
        (false, _) => tauri::include_image!("../icons/tray/tray-dark-32.png"),
        (true, 0..=17) => tauri::include_image!("../icons/tray/tray-light-16.png"),
        (true, 18..=22) => tauri::include_image!("../icons/tray/tray-light-20.png"),
        (true, 23..=28) => tauri::include_image!("../icons/tray/tray-light-24.png"),
        (true, _) => tauri::include_image!("../icons/tray/tray-light-32.png"),
    }
}

/// 读 HKCU 的 AppsUseLightTheme；读不到时按浅色处理（多数机器默认浅色，且浅色下错配最不显眼）
#[cfg(target_os = "windows")]
fn windows_uses_light_theme() -> bool {
    use windows::core::PCWSTR;
    use windows::Win32::System::Registry::{RegGetValueW, HKEY_CURRENT_USER, RRF_RT_DWORD};

    let sub_key: Vec<u16> = "Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    let value: Vec<u16> = "AppsUseLightTheme"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();

    let mut buffer: u32 = 1;
    let mut size = std::mem::size_of::<u32>() as u32;
    let result = unsafe {
        RegGetValueW(
            HKEY_CURRENT_USER,
            PCWSTR(sub_key.as_ptr()),
            PCWSTR(value.as_ptr()),
            RRF_RT_DWORD,
            None,
            Some(&mut buffer as *mut u32 as *mut std::ffi::c_void),
            Some(&mut size),
        )
    };
    // 读不到就按浅色处理：多数机器默认浅色，且浅色下错配最不显眼
    if result.is_err() {
        return true;
    }
    buffer != 0
}

/// 系统小图标尺寸（DPI 感知）；拿不到就按 32 走最清晰的一档
#[cfg(target_os = "windows")]
fn small_icon_px() -> u32 {
    use windows::Win32::UI::WindowsAndMessaging::{GetSystemMetrics, SM_CXSMICON};
    let px = unsafe { GetSystemMetrics(SM_CXSMICON) };
    if px > 0 {
        px as u32
    } else {
        32
    }
}

pub fn setup<R: Runtime>(app: &tauri::App<R>) -> tauri::Result<()> {
    let show = MenuItem::with_id(app, "tray-show", "显示主界面", true, None::<&str>)?;
    let play_pause = MenuItem::with_id(app, "tray-toggle", "播放 / 暂停", true, None::<&str>)?;
    let prev = MenuItem::with_id(app, "tray-prev", "上一首", true, None::<&str>)?;
    let next = MenuItem::with_id(app, "tray-next", "下一首", true, None::<&str>)?;
    let quit = MenuItem::with_id(app, "tray-quit", "退出哲听", true, None::<&str>)?;
    // 初值取系统里的真实状态，而不是本地变量——用户可能直接在注册表 / XDG autostart 里改过
    let autostart = CheckMenuItem::with_id(
        app,
        "tray-autostart",
        "开机自启动",
        true,
        app.autolaunch().is_enabled().unwrap_or(false),
        None::<&str>,
    )?;
    let autostart_handler = autostart.clone();
    let separator_top = PredefinedMenuItem::separator(app)?;
    let separator_bottom = PredefinedMenuItem::separator(app)?;
    let separator_app = PredefinedMenuItem::separator(app)?;
    let menu = Menu::with_items(
        app,
        &[
            &show,
            &separator_top,
            &play_pause,
            &prev,
            &next,
            &separator_bottom,
            &autostart,
            &separator_app,
            &quit,
        ],
    )?;

    let mut builder = TrayIconBuilder::<R>::with_id("zheting")
        .menu(&menu)
        .tooltip("哲听")
        .show_menu_on_left_click(false)
        // move：on_menu_event 要求闭包 'static，借用的 autostart_handler 必须移进去（E0373）
        .on_menu_event(move |app, event| match event.id().as_ref() {
            "tray-show" => show_main_window(app),
            "tray-toggle" => queue_action(app, "toggle"),
            "tray-prev" => queue_action(app, "prev"),
            "tray-next" => queue_action(app, "next"),
            "tray-autostart" => toggle_autostart(app, &autostart_handler),
            "tray-quit" => app.exit(0),
            _ => {}
        })
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                ..
            } = event
            {
                show_main_window(tray.app_handle());
            }
        });

    // Windows 用按主题/DPI 挑好的单色托盘图；Linux 沿用应用图标（托盘走图标主题更贴合）
    #[cfg(target_os = "windows")]
    {
        builder = builder.icon(tray_image());
    }
    #[cfg(not(target_os = "windows"))]
    if let Some(icon) = app.default_window_icon() {
        builder = builder.icon(icon.clone());
    }
    builder.build(app)?;
    Ok(())
}
