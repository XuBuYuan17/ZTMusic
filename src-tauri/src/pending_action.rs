use tauri::State;

use crate::{NativeMediaState, NativePendingAction, TrayState};

fn finish(action: String, tray: &TrayState) -> NativePendingAction {
    if !action.is_empty() {
        return NativePendingAction { action };
    }
    let action = tray
        .0
        .lock()
        .ok()
        .and_then(|mut pending| pending.pop_front())
        .unwrap_or_default();
    NativePendingAction { action }
}

/// Linux / Windows 轮询待处理的媒体按钮动作。
#[allow(non_snake_case, unreachable_code)]
#[tauri::command]
pub fn pollPendingAction(
    state: State<'_, NativeMediaState>,
    tray: State<'_, TrayState>,
) -> Result<NativePendingAction, String> {
    #[cfg(target_os = "linux")]
    {
        return Ok(finish(state.mpris.poll_pending_action(), &tray));
    }

    #[cfg(target_os = "windows")]
    {
        return Ok(finish(state.smtc.poll_pending_action(), &tray));
    }

    #[cfg(not(any(target_os = "linux", target_os = "windows")))]
    {
        let _ = state;
    }

    Ok(finish(String::new(), &tray))
}
