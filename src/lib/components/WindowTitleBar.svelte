<script lang="ts">
  import { getCurrentWindow } from '@tauri-apps/api/window'
  import { isTauriDesktop } from '../utils/runtime.ts'

  const appWindow = isTauriDesktop() ? getCurrentWindow() : undefined
  let maximized = $state(false)

  function runWindowAction(action: () => Promise<void>, name: string): void {
    action().catch((error) => console.error(`[window:${name}]`, error))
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
</script>

<header class="window-titlebar" aria-label="窗口控制">
  <div
    class="window-titlebar__drag"
    data-tauri-drag-region="deep"
    aria-hidden="true"
    ondblclick={() => { if (appWindow) runWindowAction(() => appWindow.toggleMaximize(), 'toggle-maximize') }}
  ></div>
  <div class="window-titlebar__controls">
    <button type="button" aria-label="最小化" title="最小化" onclick={() => { if (appWindow) runWindowAction(() => appWindow.minimize(), 'minimize') }}>
      <svg viewBox="0 0 12 12" aria-hidden="true"><path d="M2 6.5h8" /></svg>
    </button>
    <button
      type="button"
      aria-label={maximized ? '还原' : '最大化'}
      title={maximized ? '还原' : '最大化'}
      onclick={() => { if (appWindow) runWindowAction(() => appWindow.toggleMaximize(), 'toggle-maximize') }}
    >
      {#if maximized}
        <svg viewBox="0 0 12 12" aria-hidden="true"><path d="M4 2.5h5.5V8" /><rect x="2.5" y="4" width="5.5" height="5.5" /></svg>
      {:else}
        <svg viewBox="0 0 12 12" aria-hidden="true"><rect x="2.5" y="2.5" width="7" height="7" /></svg>
      {/if}
    </button>
    <button class="window-titlebar__close" type="button" aria-label="关闭" title="关闭" onclick={() => { if (appWindow) runWindowAction(() => appWindow.close(), 'close') }}>
      <svg viewBox="0 0 12 12" aria-hidden="true"><path d="m2.5 2.5 7 7m0-7-7 7" /></svg>
    </button>
  </div>
</header>

<style>
  /* 透明拖拽带属于内容卡片，不额外绘制一条系统标题栏。 */
  .window-titlebar {
    --window-control-h: 34px;
    position: absolute;
    inset: 0 0 auto;
    z-index: 5;
    display: flex;
    align-items: flex-start;
    height: var(--window-control-h);
    user-select: none;
    -webkit-user-select: none;
  }

  .window-titlebar__drag {
    align-self: stretch;
    flex: 1;
    min-width: 48px;
  }

  .window-titlebar__controls {
    display: flex;
    align-items: center;
    flex: none;
    gap: 0;
    margin: 0;
    padding: 0;
    border-radius: 0 var(--radius-lg) 0 var(--radius-sm);
    overflow: hidden;
    background: color-mix(in srgb, var(--bg-elevated) 72%, transparent);
    backdrop-filter: blur(16px) saturate(140%);
    -webkit-backdrop-filter: blur(16px) saturate(140%);
  }

  .window-titlebar__controls button {
    width: 42px;
    height: var(--window-control-h);
    display: grid;
    place-items: center;
    border: 0;
    border-radius: 0;
    background: transparent;
    color: color-mix(in srgb, var(--text) 76%, transparent);
    cursor: default;
    transition: color var(--dur-fast), background var(--dur-fast), transform var(--dur-fast);
  }

  .window-titlebar__controls button:hover {
    color: var(--text);
    background: var(--bg-hover);
  }

  .window-titlebar__controls button:active {
    background: var(--bg-active);
    transform: scale(0.94);
  }

  .window-titlebar__controls .window-titlebar__close:hover {
    color: #fff;
    background: var(--danger);
  }

  .window-titlebar__controls svg {
    width: 12px;
    height: 12px;
    fill: none;
    stroke: currentColor;
    stroke-width: 1.35;
    stroke-linecap: square;
  }
</style>
