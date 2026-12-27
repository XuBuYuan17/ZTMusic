package __PACKAGE__

import android.Manifest
import android.app.UiModeManager
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.View
import android.webkit.WebView
import androidx.activity.enableEdgeToEdge
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.core.view.WindowCompat
import com.zheting.player.ZtStartupHost

class MainActivity : TauriActivity(), ZtStartupHost {
    private var uiFrameSubmitted = false
    private var webView: WebView? = null
    private var currentTheme = "light"
    private var lightStatusIcons: Boolean? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        currentTheme = if (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES) "dark" else "light"
        val splash = installSplashScreen()
        // Android requires a launch surface. Keep only the static system surface until
        // the WebView shell mounts, then remove it immediately with no custom exit motion.
        splash.setKeepOnScreenCondition { !uiFrameSubmitted }
        splash.setOnExitAnimationListener { provider -> provider.remove() }
        // Leave insets unconsumed: CSS env() owns system bars/cutouts; mobileViewport reads
        // the resized WebView viewport for IME height, so native padding would double-count.
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        requestNotificationPermissionIfNeeded()
        applyHighRefreshRate()
        applyBaseBackground()
    }

    /** Android 13+ 的媒体前台服务通知需要运行时权限；用户拒绝时播放继续，仅隐藏通知。 */
    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED) return
        ActivityCompat.requestPermissions(this, arrayOf(permission), NOTIFICATION_PERMISSION_REQUEST)
    }

    companion object {
        private const val NOTIFICATION_PERMISSION_REQUEST = 1001
    }

    private fun applyHighRefreshRate() {
        val targetDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            display
        } else {
            @Suppress("DEPRECATION")
            windowManager.defaultDisplay
        }
        val modes = try {
            targetDisplay?.supportedModes
        } catch (_: Throwable) {
            null
        } ?: return
        val currentMode = try {
            targetDisplay?.mode
        } catch (_: Throwable) {
            null
        } ?: return
        val sameResolutionModes = modes.filter {
            it.physicalWidth == currentMode.physicalWidth && it.physicalHeight == currentMode.physicalHeight
        }
        val bestMode = sameResolutionModes.maxByOrNull { it.refreshRate } ?: return
        val attrs = window.attributes
        attrs.preferredDisplayModeId = bestMode.modeId
        attrs.preferredRefreshRate = bestMode.refreshRate
        window.attributes = attrs
    }

    override fun onWebViewCreate(view: WebView) {
        super.onWebViewCreate(view)
        webView = view
        view.setBackgroundColor(baseColor())
        // 渲染层：保持硬件层、预光栅化滚动区域、提升渲染进程优先级，去掉边缘回弹光晕避免与自绘手势冲突。
        view.overScrollMode = View.OVER_SCROLL_NEVER
        view.setLayerType(View.LAYER_TYPE_HARDWARE, null)
        view.settings.offscreenPreRaster = true
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            view.setRendererPriorityPolicy(WebView.RENDERER_PRIORITY_IMPORTANT, false)
        }
        // Do not hide the WebView behind a second branded transition. The mounted shell
        // can paint as soon as its JS/CSS are ready.
        view.postDelayed({
            if (isDestroyed || uiFrameSubmitted) return@postDelayed
            Log.w("ZTStartup", "shell-ready timeout; releasing system splash")
            uiFrameSubmitted = true
            window.decorView.invalidate()
        }, 3000L)
    }

    private fun baseColor() = Color.parseColor(if (currentTheme == "dark") "#111113" else "#ffffff")

    override fun startupTheme(): String = currentTheme

    private fun applyBaseBackground() {
        window.setBackgroundDrawable(ColorDrawable(baseColor()))
        window.decorView.setBackgroundColor(baseColor())
        webView?.setBackgroundColor(baseColor())
        applyStatusBarAppearance()
    }

    private fun applyStatusBarAppearance() {
        WindowCompat.getInsetsController(window, window.decorView).isAppearanceLightStatusBars = !(lightStatusIcons ?: (currentTheme == "dark"))
    }

    override fun onAppThemeChanged(theme: String, lightStatusIcons: Boolean?) {
        if (theme != "dark" && theme != "light") return
        val themeChanged = currentTheme != theme
        currentTheme = theme
        if (lightStatusIcons != null) this.lightStatusIcons = lightStatusIcons
        if (themeChanged && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            getSystemService(UiModeManager::class.java).setApplicationNightMode(
                if (theme == "dark") UiModeManager.MODE_NIGHT_YES else UiModeManager.MODE_NIGHT_NO
            )
        }
        if (themeChanged) applyBaseBackground() else applyStatusBarAppearance()
    }

    override fun onStartupFrameReady(reducedMotion: Boolean) {
        if (uiFrameSubmitted) return
        uiFrameSubmitted = true
        Log.i("ZTStartup", "shell-ready; release system splash")
        window.decorView.invalidate()
    }
}
