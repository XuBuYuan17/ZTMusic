//! Optional, local-only integration with Nagi. No listener or network service.
use serde::{Deserialize, Serialize};

#[derive(Deserialize, Serialize)]
pub(crate) struct Snapshot {
    title: String,
    artist: String,
    lyric: String,
    next: Vec<String>,
}

#[cfg(target_os = "windows")]
fn paths() -> Option<(std::path::PathBuf, std::path::PathBuf)> {
    let root = std::path::PathBuf::from(std::env::var_os("LOCALAPPDATA")?).join("Nagi");
    let output = root.join(format!("media_{}.json", crate::windows_smtc::APP_USER_MODEL_ID));
    Some((root.join("enable_ztmusic"), output))
}

#[tauri::command]
pub(crate) fn nagi_bridge_enabled() -> bool {
    #[cfg(target_os = "windows")]
    { return paths().is_some_and(|(marker, _)| marker.is_file()); }
    #[cfg(not(target_os = "windows"))]
    { false }
}

#[tauri::command]
pub(crate) fn nagi_bridge_publish(snapshot: Option<Snapshot>) -> Result<bool, String> {
    #[cfg(target_os = "windows")]
    {
        let Some((marker, output)) = paths() else { return Ok(false); };
        if !marker.is_file() || snapshot.is_none() {
            let _ = std::fs::remove_file(&output);
            return Ok(false);
        }
        let mut s = snapshot.unwrap();
        s.title = s.title.chars().take(512).collect();
        s.artist = s.artist.chars().take(512).collect();
        s.lyric = s.lyric.chars().take(240).collect();
        s.next.truncate(3);
        for item in &mut s.next { *item = item.chars().take(160).collect(); }
        let payload = serde_json::json!({
            "version": 1, "app": crate::windows_smtc::APP_USER_MODEL_ID,
            "title": s.title, "artist": s.artist, "lyric": s.lyric, "next": s.next
        });
        let bytes = serde_json::to_vec(&payload).map_err(|e| e.to_string())?;
        if bytes.len() > 65536 { return Ok(false); }
        let temp = output.with_extension(format!("{}.tmp", std::process::id()));
        std::fs::write(&temp, bytes).map_err(|e| e.to_string())?;
        if let Err(e) = std::fs::rename(&temp, &output) {
            let _ = std::fs::remove_file(temp);
            return Err(e.to_string());
        }
        Ok(true)
    }
    #[cfg(not(target_os = "windows"))]
    { let _ = snapshot; Ok(false) }
}
