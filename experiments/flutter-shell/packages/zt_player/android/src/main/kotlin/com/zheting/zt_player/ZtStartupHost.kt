// 移植自 plugins/tauri-plugin-zt-player/android/src/main/java/ZtStartupHost.kt，只改了包名。
package com.zheting.zt_player

/** Implemented by the single launcher Activity; independent of the generated app package. */
interface ZtStartupHost {
    fun startupTheme(): String
    fun onStartupFrameReady(reducedMotion: Boolean = false)
    fun onAppThemeChanged(theme: String, lightStatusIcons: Boolean? = null)
}
