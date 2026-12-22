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

    if let Some(icon) = app.default_window_icon() {
        builder = builder.icon(icon.clone());
    }
    builder.build(app)?;
    Ok(())
}
