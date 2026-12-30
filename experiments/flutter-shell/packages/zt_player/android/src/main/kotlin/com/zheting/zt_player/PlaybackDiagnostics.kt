// 移植自 plugins/tauri-plugin-zt-player/android/src/main/java/PlaybackDiagnostics.kt，只改了包名。
package com.zheting.zt_player

import android.content.Context
import android.content.pm.ApplicationInfo
import android.os.SystemClock
import android.util.Log

/** Debug-only stage markers; never log payloads, URLs, cookies or track metadata. */
internal object PlaybackDiagnostics {
    fun enabled(context: Context): Boolean =
        context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0

    fun mark(context: Context, event: String) {
        if (!enabled(context)) return
        Log.d("ZTAudioStartup", "ms=${SystemClock.elapsedRealtime()} $event")
    }
}
