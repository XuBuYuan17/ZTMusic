// 抽公共的 Tauri 运行时探测。原本在 4 个文件里重复定义 isTauriRuntime()。
// 统一入口：desktop/mobile 区分、platform 字符串。

type WindowWithTauri = Window & typeof globalThis & { __TAURI_INTERNALS__?: unknown }
type NavigatorWithUAData = Navigator & { userAgentData?: { platform?: string } }

/** 是否在 Tauri 容器里（任何平台） */
export function isTauriRuntime(): boolean {
  return typeof window !== 'undefined' && !!(window as WindowWithTauri).__TAURI_INTERNALS__
}

/** 拼接 navigator 的平台信息，类比 `native-media.js` 里的 runtimePlatform() */
export function runtimePlatform(): string {
  // The OHOS CI build sets this marker: ArkWeb UA strings can also contain Linux/Android.
  if (import.meta.env?.VITE_ZT_OHOS === '1' && isTauriRuntime()) return 'HarmonyOS OHOS'
  if (typeof navigator === 'undefined') return ''
  const nav = navigator as NavigatorWithUAData
  return [
    nav.userAgentData?.platform,
    nav.platform,
    nav.userAgent,
  ].filter(Boolean).join(' ')
}

/** Tauri 桌面平台；Android 的 UA 也包含 Linux，需要先排除移动系统。 */
export function isTauriDesktop(): boolean {
  if (!isTauriRuntime()) return false
  const p = runtimePlatform()
  return !/Android|iPhone|iPad|iPod|HarmonyOS|OpenHarmony|OHOS/i.test(p) && /Linux|Win|Mac/i.test(p)
}

/**
 * Android 原生容器。**平台能力判定**，与窗口宽高、当前布局无关：
 * 返回键、原生媒体控制等能力不受屏幕方向影响。
 * 只复用上面的 isTauriRuntime / runtimePlatform，不引入新的识别规则。
 */
export function isAndroidRuntime(): boolean {
  return isTauriRuntime() && !isHarmonyRuntime() && /Android/i.test(runtimePlatform())
}

/** ArkWeb must not select Android's Media3 plugin or desktop window APIs. */
export function isHarmonyRuntime(): boolean {
  return isTauriRuntime() && /HarmonyOS|OpenHarmony|OHOS/i.test(runtimePlatform())
}
