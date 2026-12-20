<script lang="ts">
  import { untrack } from 'svelte'
  import { getCurrentWindow } from '@tauri-apps/api/window'
  import { isTauriDesktop } from '../utils/runtime.ts'
  import { installWindowOcclusion, setWindowOccluded } from '../app/idle-hibernation.ts'
  import { chrome, wakeChrome, scheduleChromeHide, holdChrome, releaseChrome, registerChromeZone, hideChromeNow } from '../app/chrome-visibility.svelte.ts'
  import Icon from './ui/Icon.svelte'

  const CHROME_HOLD = 'window-controls'

  let { preview = false }: { preview?: boolean } = $props()
  const tauriDesktop = isTauriDesktop()
  const desktop = $derived(preview || tauriDesktop)
  const appWindow = tauriDesktop ? getCurrentWindow() : undefined
  let maximized = $state(false)
  let pillEl = $state<HTMLDivElement | null>(null)
  let hovered = false
  let focusedInside = false

  // 显隐状态与歌词页音量条共用同一套时钟，两者在右上角一起出现、一起消失
  const visible = $derived(chrome.visible)

  function inRevealZone(event: PointerEvent): boolean {
    return event.clientY <= 64 && event.clientX >= window.innerWidth - 240
  }

  /** 只要 hover 或焦点还落在组内任一浮层上，就不许隐藏。 */
  function syncHold(): void {
    if (hovered || focusedInside) holdChrome(CHROME_HOLD, pillEl ?? undefined)
    else releaseChrome(CHROME_HOLD)
  }

  function runWindowAction(action: () => Promise<void>, name: string): void {
    action().catch((error) => console.error(`[window:${name}]`, error))
  }

  // 顶部透明拖拽热区：只拦截非交互区域，按钮/输入框/药丸本体继续走自己的点击
  function interactiveTarget(target: EventTarget | null): boolean {
    if (!(target instanceof Element)) return false
    return !!target.closest(
      'button, a, input, textarea, select, option, label, [role="button"], [role="link"], [role="slider"], [role="menuitem"], [contenteditable="true"], [tabindex="0"], [data-win-ctrl], [data-no-window-drag]',
    )
  }

  function handleDragStart(event: MouseEvent): void {
    if (!appWindow || event.button !== 0 || event.defaultPrevented) return
    const root = document.documentElement
    const safeTop = parseFloat(getComputedStyle(root).getPropertyValue('--win-ctrl-safe-top')) || 0
    if (safeTop <= 0 || event.clientY > safeTop || interactiveTarget(event.target)) return
    event.preventDefault()
    runWindowAction(() => appWindow.startDragging(), 'drag')
  }

  // 同步窗口最大化状态，切换“最大化/还原”图标与标签
  $effect(() => {
    if (!appWindow) return
    let unlisten: (() => void) | undefined
    const syncMaximized = () => appWindow.isMaximized()
      .then(value => { maximized = value })
      .catch(() => {})
    syncMaximized()
    appWindow.onResized(syncMaximized)
      .then(unsubscribe => { unlisten = unsubscribe })
      .catch(() => {})
    return () => unlisten?.()
  })

  // WebView2 最小化不会触发 visibilitychange，这里把原生窗口状态喂给休眠总闸
  $effect(() => {
    if (!appWindow) return
    return installWindowOcclusion(appWindow)
  })

  $effect(() => {
    if (!desktop) return
    window.addEventListener('mousedown', handleDragStart)
    return () => window.removeEventListener('mousedown', handleDragStart)
  })

  $effect(() => {
    if (!desktop) return
    const unregister = registerChromeZone(inRevealZone)
    // 开/关转场期间整组收起，避免浮层被舞台拖着走；落定后一起唤回
    const onStage = (event: Event) => {
      const active = Boolean((event as CustomEvent<{ active?: boolean }>).detail?.active)
      if (active) { if (!hovered && !focusedInside) hideChromeNow(); return }
      wakeChrome()
    }
    window.addEventListener('pc-lyrics-stage', onStage)
    untrack(() => { wakeChrome() })
    return () => {
      window.removeEventListener('pc-lyrics-stage', onStage)
      releaseChrome(CHROME_HOLD)
      unregister()
    }
  })
</script>

{#if desktop}
  <div class="global-drag-strip" data-tauri-drag-region aria-hidden="true"></div>
  <div
    class="win-ctrl-pill"
    class:is-hidden={!visible}
    bind:this={pillEl}
    data-window-chrome
    data-win-ctrl
    role="group"
    aria-label="窗口控制"
    onpointerenter={() => { hovered = true; wakeChrome(); syncHold() }}
    onpointerleave={() => { hovered = false; syncHold() }}
    onfocusin={() => { focusedInside = true; wakeChrome(); syncHold() }}
    onfocusout={() => { focusedInside = false; syncHold() }}
  >
    <button type="button" aria-label="最小化" title="最小化" onclick={() => { if (appWindow) runWindowAction(async () => { await appWindow.minimize(); setWindowOccluded(true) }, 'minimize') }}>
      <Icon name="minimize" size={19} strokeWidth={3} />
    </button>
    <button
      type="button"
      aria-label={maximized ? '还原' : '最大化'}
      title={maximized ? '还原' : '最大化'}
      onclick={() => { if (appWindow) runWindowAction(() => appWindow.toggleMaximize(), 'toggle-maximize') }}
    >
      <Icon name={maximized ? 'restore' : 'maximize'} size={19} strokeWidth={2.8} />
    </button>
    <button class="close" type="button" aria-label="关闭" title="关闭" onclick={() => { if (appWindow) runWindowAction(() => appWindow.close(), 'close') }}>
      <Icon name="close" size={19} strokeWidth={3} />
    </button>
  </div>
{/if}

<style>
  .global-drag-strip {
    position: fixed;
    top: 0;
    left: 0;
    right: 0;
    height: var(--win-ctrl-safe-top);
    z-index: calc(var(--z-window-chrome) - 10);
    pointer-events: none;
  }

  .win-ctrl-pill {
    position: fixed;
    top: var(--win-ctrl-top);
    right: var(--win-ctrl-right);
    height: var(--win-ctrl-height);
    z-index: var(--z-window-chrome);
    display: inline-flex;
    align-items: center;
    gap: 2px;
    padding: 0 6px;
    border: 1px solid var(--floating-chrome-border);
    border-radius: 999px;
    background: var(--floating-chrome-bg);
    box-shadow: 0 4px 14px rgba(0, 0, 0, .14), inset 0 1px 0 rgba(255, 255, 255, .10);
    color: var(--text-secondary);
    user-select: none;
    -webkit-user-select: none;
    transition: opacity 220ms var(--ease-out), transform 220ms var(--ease-out), background-color 180ms var(--ease-out), border-color 180ms var(--ease-out);
  }

  .win-ctrl-pill.is-hidden {
    opacity: 0;
    transform: translateY(-6px) scale(.96);
    pointer-events: none;
  }

  .win-ctrl-pill button {
    width: 30px;
    height: 30px;
    display: grid;
    place-items: center;
    padding: 0;
    border: 0;
    border-radius: 50%;
    background: transparent;
    color: inherit;
    cursor: pointer;
    transition: background-color 150ms ease, color 150ms ease;
  }

  .win-ctrl-pill button:hover {
    background: rgba(0, 0, 0, .08);
    color: var(--text);
  }

  .win-ctrl-pill button:active { background: rgba(0, 0, 0, .14); }

  :global(html[data-theme="dark"]) .win-ctrl-pill button:hover {
    background: rgba(255, 255, 255, .14);
    color: #fff;
  }

  :global(html[data-theme="dark"]) .win-ctrl-pill button:active { background: rgba(255, 255, 255, .22); }
  .win-ctrl-pill button:focus-visible { outline: 2px solid var(--text-secondary); outline-offset: 1px; }
  .win-ctrl-pill button.close:hover,
  .win-ctrl-pill button.close:active { background: var(--danger); color: #fff; }

  @media (prefers-reduced-transparency: reduce) {
    .win-ctrl-pill,
    :global(html[data-theme="dark"]) .win-ctrl-pill {
      background: var(--bg-elevated);
    }
  }

  @media (prefers-reduced-motion: reduce) {
    .win-ctrl-pill,
    .win-ctrl-pill button { transition: none; }
    .win-ctrl-pill.is-hidden { transform: none; }
  }
</style>
