use tauri::menu::{Menu, MenuItem, PredefinedMenuItem};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Manager, Runtime};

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
fn toggle_autostart<R: Runtime>(app: &AppHandle<R>, item: &MenuItem<R>) {
    use tauri_plugin_autostart::ManagerExt;

    let Ok(manager) = app.autostart() else { return };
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
    let autostart = MenuItem::with_id(app, "tray-autostart", "开机自启动", true, None::<&str>)?;
    // 打开菜单前先反映系统里的真实状态（用户可能直接在注册表 / XDG 里改过）
    autostart
        .set_checked(
            tauri_plugin_autostart::ManagerExt::autostart(app)
                .and_then(|manager| manager.is_enabled())
                .unwrap_or(false),
        )
        .ok();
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
        .on_menu_event(|app, event| match event.id().as_ref() {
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
