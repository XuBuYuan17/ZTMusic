import './styles.css'
import { mount, unmount } from 'svelte'
import MobileRoot from './MobileRoot.svelte'
import LaunchAnimation from '../../../src/lib/components/LaunchAnimation.svelte'
import { isAndroidRuntime } from '../../../src/lib/utils/runtime.ts'
import { announceAndroidFrame, prepareAndroidStartup } from '../../../src/lib/app/android-startup.ts'
import { installNativeShell } from '../../../src/lib/app/native-shell.ts'
import { installMobileResumeGuard } from '../../../src/lib/app/mobile-resume.ts'
import { installIdleHibernation } from '../../../src/lib/app/idle-hibernation.ts'
import { installHapticFeedback } from '../../../src/lib/utils/haptics.ts'

document.documentElement.dataset.app = 'mobile'
document.documentElement.classList.add('mobile-runtime')

installNativeShell()
installMobileResumeGuard()
installIdleHibernation()
installHapticFeedback()
if (isAndroidRuntime()) prepareAndroidStartup()

document.querySelector('meta[name="viewport"]')?.setAttribute('content', 'width=device-width, initial-scale=1.0, viewport-fit=cover')

;(async () => {
  const appTarget = document.getElementById('app')
  const launchTarget = document.getElementById('launch-animation-root')
  let launch
  try {
    if (!appTarget) throw new Error('缺少 #app 挂载点')
    let completeAnimation: (() => void) | undefined
    const animationReady = new Promise<void>(resolve => { completeAnimation = resolve })
    performance.mark('ztmusic:launch-start')
    if (launchTarget) launch = mount(LaunchAnimation, { target: launchTarget, props: { onComplete: () => completeAnimation?.() } })
    appTarget.inert = true
    requestAnimationFrame(() => requestAnimationFrame(() => announceAndroidFrame()))

    if (launchTarget?.hidden) {
      if (launch) await unmount(launch)
      return
    }

    let completeShell: (() => void) | undefined
    const shellReady = new Promise<void>(resolve => { completeShell = resolve })
    mount(MobileRoot, { target: appTarget, props: { onReady: () => completeShell?.() } })
    await shellReady
    performance.mark('ztmusic:launch-shell-ready')
    window.dispatchEvent(new Event('ztmusic:startup-ready'))

    await animationReady
    if (launch) await unmount(launch, { outro: !launchTarget?.hidden })
    document.documentElement.removeAttribute('data-launch-pending')
    appTarget.inert = false
    performance.mark('ztmusic:launch-finished')
  } catch (e) {
    if (launch) void unmount(launch)
    if (appTarget) appTarget.inert = false
    console.error('[哲听] 初始加载错误:', e)
    if (import.meta.hot) import.meta.hot.on('vite:error', () => window.location.reload())
    window.dispatchEvent(new CustomEvent('ztmusic:startup-error', { detail: e }))
  }
})()
