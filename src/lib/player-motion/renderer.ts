import { cancelFrame, frame } from 'motion'
import { sheetCoverTransform } from '../app/mobile-player-motion.ts'
import type { PlayerSurfaceController } from './controller.ts'
import type { SurfaceRect } from './geometry.ts'

const SHEET_DURATION = 300
const SHEET_EASING = 'cubic-bezier(.2,.78,.15,1)'
const SHEET_CORNER = 28
const FULL_CLIP = 'inset(0px 0px 0px 0px round 0px 0px 0px 0px)'

export function renderPlayerSurface(root: HTMLElement, controller: PlayerSurfaceController) {
  const sheet = root.querySelector<HTMLElement>('.ly-container')!
  const player = root.querySelector<HTMLElement>('.apple-music-player')!
  const cover = root.querySelector<HTMLElement>('.am-flying-cover')
  const dismiss = root.querySelector<HTMLElement>('.m-player-dismiss')
  const backdrop = root.querySelector<HTMLElement>('.m-player-backdrop')
  const background = root.querySelector<HTMLElement>('.am-bg')
  const nav = document.querySelector<HTMLElement>('.mobile-tab-bar')
  const integrated = document.querySelector<HTMLElement>('.mobile-integrated-player')
  const mini = integrated ?? document.querySelector<HTMLElement>('.mobile-mini-player')
  const integratedInNav = Boolean(integrated && nav?.contains(integrated))
  const miniCover = mini?.querySelector<HTMLElement>('.mini-player-artwork')

  let viewport = { width: innerWidth, height: innerHeight }
  let source: SurfaceRect = { left: 0, top: viewport.height, width: viewport.width, height: 0 }
  let miniSource: SurfaceRect | undefined
  let coverSource: SurfaceRect | undefined
  let coverTarget: SurfaceRect | undefined
  let dismissTravel = 0
  let navBaseTransform = 'none'
  let navTravel = 0
  let ghost: HTMLElement | undefined
  let savedMiniCoverVisibility: { value: string; priority: string } | undefined
  let captured = false
  let destroyed = false
  let animations: Animation[] = []
  let timelineEasing = 'linear'
  let builtEasing = ''
  let lastMeasureKey = ''
  let content: Array<{ node: HTMLElement; opacity: number; transform: string }> = []

  function cancelAnimations() {
    for (const animation of animations) animation.cancel()
    animations = []
  }

  function hideIntegratedMiniCover() {
    if (!integratedInNav || !miniCover || savedMiniCoverVisibility) return
    savedMiniCoverVisibility = {
      value: miniCover.style.getPropertyValue('visibility'),
      priority: miniCover.style.getPropertyPriority('visibility'),
    }
    miniCover.style.setProperty('visibility', 'hidden', 'important')
  }

  function restoreIntegratedMiniCover() {
    if (!miniCover || !savedMiniCoverVisibility) return
    const saved = savedMiniCoverVisibility
    if (saved.value) miniCover.style.setProperty('visibility', saved.value, saved.priority)
    else miniCover.style.removeProperty('visibility')
    savedMiniCoverVisibility = undefined
  }

  function addAnimation(node: HTMLElement | null | undefined, frames: Keyframe[]) {
    if (!node) return
    const animation = node.animate(frames, {
      duration: SHEET_DURATION,
      easing: timelineEasing,
      fill: 'both',
    })
    animation.pause()
    animations.push(animation)
  }

  function seek(progress: number) {
    const time = Math.max(0, Math.min(1, progress)) * SHEET_DURATION
    for (const animation of animations) animation.currentTime = time
  }

  function measure(): boolean {
    const classes = document.documentElement.classList
    const wasExpanded = classes.contains('mobile-player-expanded')
    const transition = nav?.style.getPropertyValue('transition') ?? ''
    const transitionPriority = nav?.style.getPropertyPriority('transition') ?? ''

    // Measure both endpoints with transitions disabled. The expanded distance
    // is read from CSS, including the extra safe-area travel used by floating dock.
    if (nav) nav.style.setProperty('transition', 'none', 'important')
    let collapsedNavTop = 0
    let expandedNavTop = 0
    if (nav) {
      if (wasExpanded) {
        expandedNavTop = nav.getBoundingClientRect().top
        classes.remove('mobile-player-expanded')
        collapsedNavTop = nav.getBoundingClientRect().top
      } else {
        collapsedNavTop = nav.getBoundingClientRect().top
        classes.add('mobile-player-expanded')
        expandedNavTop = nav.getBoundingClientRect().top
        classes.remove('mobile-player-expanded')
      }
      navBaseTransform = getComputedStyle(nav).transform
      navTravel = Math.max(0, expandedNavTop - collapsedNavTop)
    } else {
      navBaseTransform = 'none'
      navTravel = 0
    }

    viewport = { width: innerWidth, height: innerHeight }
    miniSource = mini?.getBoundingClientRect()
    source = (integratedInNav ? nav?.getBoundingClientRect() : miniSource) ?? {
      left: 0, top: viewport.height, width: viewport.width, height: 0,
    }
    const from = miniCover?.getBoundingClientRect()
    const to = cover?.getBoundingClientRect()
    coverSource = from?.width && from.height
      ? { left: from.left, top: from.top, width: from.width, height: from.height }
      : undefined
    coverTarget = to?.width && to.height
      ? { left: to.left, top: to.top, width: to.width, height: to.height }
      : undefined
    dismissTravel = Math.max(0, source.top - (dismiss?.getBoundingClientRect().top ?? 0))

    if (wasExpanded) classes.add('mobile-player-expanded')
    if (nav) {
      if (transition) nav.style.setProperty('transition', transition, transitionPriority)
      else nav.style.removeProperty('transition')
    }

    const rectKey = (rect: SurfaceRect | undefined) => rect
      ? `${rect.left},${rect.top},${rect.width},${rect.height}`
      : ''
    const key = [
      viewport.width, viewport.height,
      rectKey(source), rectKey(miniSource), rectKey(coverSource), rectKey(coverTarget),
      dismissTravel, navTravel, navBaseTransform,
    ].join('|')
    const changed = key !== lastMeasureKey
    lastMeasureKey = key
    return changed
  }

  function measureContent() {
    content = [...root.querySelectorAll<HTMLElement>(
      '.am-track-info, .am-corner-info, .am-bottom-controls, .am-mobile-footer, .am-more-shell, .am-mobile-like, .am-lyrics-area',
    )].map(node => {
      const style = getComputedStyle(node)
      const opacity = Number.parseFloat(style.opacity)
      return {
        node,
        opacity: Number.isFinite(opacity) ? opacity : 1,
        transform: style.transform === 'none' ? 'none' : style.transform,
      }
    })
  }

  function createGhost() {
    if (!mini || integratedInNav || !miniSource) return
    const parent = sheet.getBoundingClientRect()
    const ghostNode = mini.cloneNode(true) as HTMLElement
    ghostNode.classList.add('player-surface-mini')
    ghostNode.setAttribute('aria-hidden', 'true')
    ghostNode.inert = true
    ghostNode.querySelector<HTMLElement>('.mini-player-artwork')?.style.setProperty('visibility', 'hidden')
    Object.assign(ghostNode.style, {
      position: 'absolute',
      inset: 'auto',
      left: (miniSource.left - parent.left) + 'px',
      top: (miniSource.top - parent.top) + 'px',
      width: miniSource.width + 'px',
      height: miniSource.height + 'px',
      minHeight: miniSource.height + 'px',
      margin: '0',
      padding: getComputedStyle(mini).padding,
      background: 'transparent',
      border: '0',
      boxShadow: 'none',
      visibility: 'visible',
      zIndex: '20',
      pointerEvents: 'none',
    })
    sheet.append(ghostNode)
    ghost = ghostNode
  }

  function miniClip() {
    if (!source.height) return 'inset(100% 0px 0px 0px round 0px)'
    const top = Math.max(0, source.top)
    const right = Math.max(0, viewport.width - source.left - source.width)
    const bottom = Math.max(0, viewport.height - source.top - source.height)
    const left = Math.max(0, source.left)
    const corner = Math.min(SHEET_CORNER, source.height / 2)
    return 'inset(' + top + 'px ' + right + 'px ' + bottom + 'px ' + left + 'px round ' + corner + 'px ' + corner + 'px 0px 0px)'
  }

  function buildTimeline() {
    // Grow the sheet out of the mini-player rectangle, keeping the old morph look.
    addAnimation(sheet, [
      { clipPath: miniClip() },
      { clipPath: 'inset(0px 0px 0px 0px round ' + SHEET_CORNER + 'px ' + SHEET_CORNER + 'px 0px 0px)', offset: .86 },
      { clipPath: FULL_CLIP },
    ])

    // The original mobile player moves the real artwork node. It does not create
    // a second cover layer, so the mini cover and fullscreen cover never race.
    if (cover && coverSource && coverTarget) {
      addAnimation(cover, [
        {
          transformOrigin: '0 0',
          transform: sheetCoverTransform(coverTarget, coverSource),
        },
        { transformOrigin: '0 0', transform: 'none' },
      ])
    }

    if (ghost) addAnimation(ghost, [
      { opacity: 1 },
      { opacity: 0, offset: .18 },
      { opacity: 0 },
    ])

    // The dismiss handle rides the clipped top edge as the sheet rises, then fades in.
    if (dismiss) addAnimation(dismiss, [
      { transform: 'translateY(' + dismissTravel + 'px)', opacity: 0 },
      { transform: 'translateY(0px)', opacity: 1, offset: .86 },
      { transform: 'translateY(0px)', opacity: 1 },
    ])

    if (nav) {
      const navFrom = navBaseTransform
      const navTo = 'translateY(' + navTravel + 'px)' + (navBaseTransform !== 'none' ? ' ' + navBaseTransform : '')
      addAnimation(nav, [{ transform: navFrom }, { transform: navTo }])
    }

    addAnimation(backdrop, [{ opacity: 0 }, { opacity: 1 }])
    addAnimation(background, [
      { opacity: 0 },
      { opacity: 1, offset: .16 },
      { opacity: 1 },
    ])

    const sourceBottom = source.top + source.height
    const coverBottom = coverTarget ? coverTarget.top + coverTarget.height : 0
    const contentOffset = Math.max(24, sourceBottom - coverBottom)
    for (const item of content) {
      addAnimation(item.node, [
        { opacity: 0, transform: 'translateY(' + contentOffset + 'px)' },
        { opacity: item.opacity, transform: item.transform },
      ])
    }
    builtEasing = timelineEasing
  }

  function render() {
    if (destroyed || !captured) return
    seek(controller.sheetProgress.get())
    // Publish visibility only after the sheet, artwork, scrim and content all
    // share the same progress value.
    root.classList.add('surface-ready')
  }

  function release() {
    const hadCapture = captured
    cancelFrame(render)
    cancelAnimations()
    ghost?.remove()
    ghost = undefined
    restoreIntegratedMiniCover()
    captured = false
    root.classList.remove('surface-transitioning')
    if (hadCapture) player.dispatchEvent(new Event('mobile-player-resume'))
  }

  function capture() {
    if (captured) return
    captured = true
    timelineEasing = controller.phase === 'dragging' ? 'linear' : SHEET_EASING
    root.classList.add('surface-transitioning')
    player.dispatchEvent(new Event('mobile-player-suspend'))

    measure()
    measureContent()
    hideIntegratedMiniCover()
    createGhost()
    buildTimeline()
    document.documentElement.classList.add('mobile-player-expanded')
    render()

    // Svelte can finish a pending layout update after the open/drag event. Rebuild
    // the paused WAAPI timeline from the settled DOM geometry before the next paint.
    queueMicrotask(remeasure)
  }

  function remeasure() {
    if (destroyed || !captured) return
    const progress = controller.sheetProgress.get()
    // 先撤掉正在控制 nav 的 WAAPI 动画再量 expanded/collapsed 距离，否则两次 rect 都等于动画值，navTravel 会误算成 0。
    cancelAnimations()
    ghost?.remove()
    ghost = undefined
    measure()
    measureContent()
    hideIntegratedMiniCover()
    createGhost()
    buildTimeline()
    seek(progress)
  }

  const unsubscribeProgress = controller.sheetProgress.on('change', () => frame.render(render))
  const unsubscribeState = controller.subscribe(({ phase }) => {
    if (phase === 'open') {
      // 展开完成后不要立刻 cancel 掉填满的时间线：clip-path 动画层在同一帧被撤掉/换层会让 Android WebView 闪回一帧底下的页面。
      // 保留填满动画直到下次关闭，只移除已淡出的 ghost 并通知播放器恢复；关闭时再统一 release。
      ghost?.remove()
      ghost = undefined
      document.documentElement.classList.add('mobile-player-expanded')
      root.classList.add('surface-ready')
      if (captured) player.dispatchEvent(new Event('mobile-player-resume'))
      return
    }
    if (phase === 'closed') {
      root.classList.remove('surface-ready')
      document.documentElement.classList.remove('mobile-player-expanded')
      release()
      return
    }
    if (captured && phase === 'dragging' && timelineEasing !== 'linear') {
      timelineEasing = 'linear'
      remeasure()
    }
    capture()
    render()
  })

  function refresh() {
    if (document.hidden) return
    controller.refresh()
    remeasure()
  }
  const media = window.matchMedia('(prefers-reduced-motion: reduce)')
  window.addEventListener('resize', refresh)
  document.addEventListener('visibilitychange', refresh)
  media.addEventListener('change', refresh)

  return {
    destroy() {
      destroyed = true
      unsubscribeProgress()
      unsubscribeState()
      release()
      document.documentElement.classList.remove('mobile-player-expanded')
      window.removeEventListener('resize', refresh)
      document.removeEventListener('visibilitychange', refresh)
      media.removeEventListener('change', refresh)
    },
  }
}
