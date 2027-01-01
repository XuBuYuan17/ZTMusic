import './app.css'
import './styles/shell.css'
import './styles/wallpaper.css'
import './styles/search-overlay.css'
import './styles/player-bar.css'
import './styles/theme-transition.css'
import './styles/loading.css'
import './styles/home.css'
import './styles/library.css'
import './styles/content.css'
import './styles/lyrics.css'
import './styles/explore.css'
import './styles/daily-editorial.css'
import './styles/lyrics/player.css'
import './styles/lyrics/context.css'
import './styles/lyrics/controls.css'
import '../apps/mobile/src/styles/lyrics/mobile.css'
import './app-pc.css'
import './styles/product-polish.css'
import './styles/desktop-system.css'
import '../apps/mobile/src/styles/app-mobile.css'
import '../apps/mobile/src/styles/mobile/lyrics.css'
import '../apps/mobile/src/styles/mobile/responsive.css'
import '../apps/mobile/src/styles/mobile/search.css'
import '../apps/mobile/src/styles/mobile/artist.css'
import '../apps/mobile/src/styles/mobile/playlist-motion.css'
import '../apps/mobile/src/styles/mobile/playlist-layout.css'
import '../apps/mobile/src/styles/mobile/action-panels.css'
import '../apps/mobile/src/styles/mobile/interaction-polish.css'
import '../apps/mobile/src/styles/mobile/library-appearance.css'
import './styles/design-system.css'
import './styles/local-music.css'
import { mount, unmount } from 'svelte'
import LaunchAnimation from './lib/components/LaunchAnimation.svelte'
import { isMobileDevice } from './lib/utils/responsive.ts'
import { isAndroidRuntime } from './lib/utils/runtime.ts'
import { announceAndroidFrame, prepareAndroidStartup } from './lib/app/android-startup.ts'
import { installNativeShell } from './lib/app/native-shell.ts'
import { installMobileResumeGuard } from './lib/app/mobile-resume.ts'
import { installIdleHibernation } from './lib/app/idle-hibernation.ts'
import { installHapticFeedback } from './lib/utils/haptics.ts'

installNativeShell()
installMobileResumeGuard()
installIdleHibernation()
// 触感反馈全局装一次：PC 与移动布局、网页与桌面端共用
installHapticFeedback()
if (isAndroidRuntime()) prepareAndroidStartup()

const viewport = document.querySelector('meta[name="viewport"]')
viewport?.setAttribute('content', 'width=device-width, initial-scale=1.0, viewport-fit=cover')

function serializeClientError(value) {
  if (value instanceof Error) {
    return {
      message: value.message,
      stack: value.stack || '',
    }
  }
  return {
    message: typeof value === 'string' ? value : JSON.stringify(value),
    stack: '',
  }
}

async function installDevErrorReporter() {
  if (!(import.meta.env.DEV || import.meta.env.VITE_APP_CHANNEL === 'dev') || !window.__TAURI_INTERNALS__) return
  let invoke
  try {
    ;({ invoke } = await import('@tauri-apps/api/core'))
  } catch {
    return
  }

  console.info('[build]', {
    channel: import.meta.env.VITE_APP_CHANNEL || 'local',
    commit: import.meta.env.VITE_BUILD_SHA || 'local',
  })
  window.addEventListener('keydown', (event) => {
    if (event.key !== 'F12' && !(event.ctrlKey && event.shiftKey && event.key.toLowerCase() === 'i')) return
    event.preventDefault()
    invoke('dev_open_devtools').catch(error => console.warn('[devtools]', error))
  })

  const report = (level, value, source = '') => {
    const serialized = serializeClientError(value)
    invoke('dev_report_client_error', {
      log: {
        level,
        message: serialized.message,
        stack: serialized.stack,
        source,
      },
    }).catch(() => {})
  }

  window.addEventListener('error', (event) => {
    report('error', event.error || event.message, event.filename || '')
  })
  window.addEventListener('unhandledrejection', (event) => {
    report('unhandledrejection', event.reason)
  })

  const originalError = console.error.bind(console)
  console.error = (...args) => {
    originalError(...args)
    report('console.error', args.map((arg) => serializeClientError(arg).message).join(' '))
  }
}

installDevErrorReporter()

// 首帧同步一次，消除 FOUC 窗口。之后的切换由 App.svelte 独占 —— 它要把 class 切换
// 和 Svelte 渲染一起包进 View Transition 回调，第二个订阅者会抢在旧快照之前改 DOM。
document.documentElement.classList.toggle('mobile-runtime', isMobileDevice())

;(async () => {
  const appTarget = document.getElementById('app')
  const launchTarget = document.getElementById('launch-animation-root')
  let launch

  try {
    let completeAnimation
    const animationReady = new Promise(resolve => { completeAnimation = resolve })
    performance.mark('ztmusic:launch-start')
    launch = mount(LaunchAnimation, { target: launchTarget, props: { onComplete: completeAnimation } })
    appTarget.inert = true
    requestAnimationFrame(() => requestAnimationFrame(() => announceAndroidFrame()))

    const mobile = isMobileDevice()
    // 移动壳（含全部共享页面）必须和 App.svelte 并行取。App.svelte 有 45 个静态 import，
    // 等它整个模块图求值完才执行 App 里的 loadMobileApp()，移动壳就只能串行排在后面，
    // Android 冷启动首帧会明显靠后。这里先起同一次 import，App 里的调用命中模块缓存。
    const [{ default: App }] = await Promise.all([
      import('./App.svelte'),
      mobile ? import('../apps/mobile/src/components/MobileApp.svelte') : null,
    ])
    if (launchTarget.hidden) {
      await unmount(launch)
      return
    }

    let completeShell
    const shellReady = new Promise(resolve => { completeShell = resolve })
    mount(App, { target: appTarget, props: { onReady: completeShell } })
    await shellReady
    performance.mark('ztmusic:launch-shell-ready')
    window.dispatchEvent(new Event('ztmusic:startup-ready'))

    await animationReady
    await unmount(launch, { outro: !launchTarget.hidden })
    document.documentElement.removeAttribute('data-launch-pending')
    appTarget.inert = false
    performance.mark('ztmusic:launch-finished')
  } catch (e) {
    if (launch) void unmount(launch)
    if (appTarget) appTarget.inert = false
    console.error('[哲听] 初始加载错误:', e)
    if (import.meta.hot) {
      import.meta.hot.on('vite:error', () => window.location.reload())
    }
    window.dispatchEvent(new CustomEvent('ztmusic:startup-error', { detail: e }))
  }
})()
