<script lang="ts" generics="T extends { title: string; pic?: string; meta?: string; action: string }">
  import { normalizeImageUrl } from '../utils/image.ts'
  import { createMobileSwipe } from '../app/mobile-interaction.ts'

  let { items = [], loading = false, onSelect }: {
    items?: T[]
    loading?: boolean
    onSelect?: (item: T) => void
  } = $props()

  let active = $state(0)
  let enterDirection = $state(1)
  const selected = $derived(Math.min(active, Math.max(items.length - 1, 0)))
  const item = $derived(items[selected])
  const source = $derived(normalizeImageUrl(item?.pic))
  let failedSource = $state('')
  // 封面当卡片背景，取不到图就退回普通表面色（文字用默认色）
  const hasCover = $derived(Boolean(source) && failedSource !== source)
  const swipe = createMobileSwipe(true)
  const AUTOPLAY_MS = 10_000
  let paused = $state(false)
  let dragged = false

  function step(by: number) {
    if (items.length <= 1) return
    enterDirection = by
    active = (selected + by + items.length) % items.length
  }

  // 10 秒一张自动轮播；鼠标悬停/聚焦时暂停，标签页不可见时也不推进
  $effect(() => {
    if (items.length < 2 || paused) return
    if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return
    const timer = setInterval(() => { if (!document.hidden) step(1) }, AUTOPLAY_MS)
    return () => clearInterval(timer)
  })

  // PC 鼠标也能横向拖拽翻页：用 pointer 事件统一鼠标与触摸
  function startDrag(event: PointerEvent) {
    if (event.pointerType === 'mouse' && event.button !== 0) return
    dragged = false
    swipe.start(event.clientX, event.clientY)
  }

  function moveDrag(event: PointerEvent) {
    const result = swipe.move(event.clientX, event.clientY)
    if (result.direction === 'horizontal' && Math.abs(result.x) > 12) dragged = true
  }

  function finishDrag() {
    const direction = swipe.end()
    if (direction === 'next') step(1)
    if (direction === 'previous') step(-1)
    // 拖拽结束后紧跟的那次 click 不该被当成点卡片
    setTimeout(() => { dragged = false })
  }

  function blockClickAfterDrag(event: MouseEvent) {
    if (!dragged) return
    event.stopPropagation()
    event.preventDefault()
  }

  function hideBrokenImage({ currentTarget }: Event) {
    if (currentTarget instanceof HTMLImageElement) {
      currentTarget.style.visibility = 'hidden'
      failedSource = source
    }
  }

  function animateLoadedCover(image: HTMLImageElement) {
    const ready = () => {
      failedSource = ''
      image.classList.add('cover-ready')
    }
    if (image.complete && image.naturalWidth > 0) ready()
    else image.addEventListener('load', ready, { once: true })
    return { destroy: () => image.removeEventListener('load', ready) }
  }
</script>

{#snippet cover()}
  {#if source}
    {#key source}
      <img src={source} alt="" draggable="false" use:animateLoadedCover onerror={hideBrokenImage} referrerpolicy="no-referrer" />
    {/key}
  {/if}
{/snippet}

{#if loading || item}
  <section class="discover-feature" aria-label="精选推荐" aria-busy={loading && !item}>
    <div
      class="feature-panel"
      class:has-cover={hasCover}
      style:--feature-enter-x={enterDirection < 0 ? '-10px' : '10px'}
      role="group"
      onpointerdown={startDrag}
      onpointermove={moveDrag}
      onpointerup={finishDrag}
      onpointercancel={swipe.cancel}
      onclickcapture={blockClickAfterDrag}
      onpointerenter={() => (paused = true)}
      onpointerleave={() => (paused = false)}
      onfocusin={() => (paused = true)}
      onfocusout={() => (paused = false)}
    >
      {#if hasCover}
        <span class="feature-backdrop" aria-hidden="true">
          {@render cover()}
          <span class="feature-scrim"></span>
        </span>
      {/if}
      <div class="feature-copy">
        <p class="feature-kicker">今日精选</p>
        {#if item}
          <div aria-live="polite" aria-atomic="true">
            {#key item.title}
              <div class="feature-text">
                <h2>{item.title}</h2>
                {#if item.meta}<p class="feature-meta">{item.meta}</p>{/if}
              </div>
            {/key}
          </div>
          <button class="feature-action" type="button" onclick={() => onSelect?.(item)}>
            {item.action}
          </button>
        {:else}
          <span class="skeleton-line feature-title-placeholder"></span>
          <span class="skeleton-line feature-meta-placeholder"></span>
        {/if}
      </div>
    </div>
  </section>
{/if}

<style>
  .discover-feature { display: grid; gap: 4px; min-width: 0; }
  /* 封面铺满整卡当背景，文字压在左下角 */
  .feature-panel {
    --feature-inset: clamp(14px, 3cqi, 28px);
    position: relative; isolation: isolate; display: grid; align-content: end;
    min-height: clamp(200px, 32cqi, 300px); padding: var(--feature-inset); overflow: hidden;
    border: 1px solid var(--border); border-radius: var(--radius-lg);
    background: var(--bg-surface);
    touch-action: pan-y;
    cursor: grab;
    user-select: none;
  }
  .feature-panel:active { cursor: grabbing; }
  .feature-backdrop { position: absolute; inset: 0; z-index: -1; display: block; background: var(--bg-layer); }
  .feature-backdrop img { width: 100%; height: 100%; object-fit: cover; }
  .feature-scrim {
    position: absolute; inset: 0;
    background: linear-gradient(to top, rgb(0 0 0 / .78), rgb(0 0 0 / .42) 46%, rgb(0 0 0 / .06));
  }
  .feature-copy { position: relative; z-index: 1; min-width: 0; }
  .feature-kicker { display: flex; align-items: center; gap: 7px; margin: 0 0 8px; color: var(--accent); font-size: var(--discover-meta-size); font-weight: 700; }
  .feature-kicker::before { content: ''; width: 15px; height: 1px; background: currentColor; }
  .feature-copy h2 {
    display: -webkit-box; overflow: hidden; margin: 0; color: var(--text);
    font-size: clamp(21px, 3.5cqi, 36px); font-weight: 700; line-height: 1.18; overflow-wrap: anywhere;
    -webkit-box-orient: vertical; line-clamp: 3; -webkit-line-clamp: 3;
  }
  .feature-meta { display: -webkit-box; overflow: hidden; margin: 8px 0 0; color: var(--text-secondary); font-size: var(--discover-meta-size); line-height: 1.45; -webkit-box-orient: vertical; line-clamp: 2; -webkit-line-clamp: 2; }
  .feature-action {
    display: inline-flex; align-items: center; justify-content: center; min-height: 44px;
    max-width: 100%; margin-top: clamp(10px, 1.8cqi, 18px); padding: 0 clamp(9px, 2cqi, 18px); border-radius: var(--radius-sm);
    background: var(--text); color: var(--bg-elevated); font-size: var(--discover-control-size); font-weight: 500;
  }
  .feature-action:hover { background: color-mix(in srgb, var(--text) 85%, var(--bg-elevated)); }
  .feature-action:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  /* 有封面时文字与按钮翻成浅色，保证压在图上可读 */
  .has-cover .feature-kicker { color: white; }
  .has-cover .feature-copy h2 { color: white; }
  .has-cover .feature-meta { color: rgb(255 255 255 / .86); }
  .has-cover .feature-action { background: white; color: rgb(23 23 25); }
  .has-cover .feature-action:hover { background: rgb(255 255 255 / .88); }
  .feature-title-placeholder, .feature-meta-placeholder { display: block; margin-block: 12px; }
  .feature-title-placeholder { width: 75%; height: 26px; }
  .feature-meta-placeholder { width: 46%; }
  @media (prefers-reduced-motion: no-preference) {
    .feature-text { animation: feature-text-in 220ms var(--discover-ease) both; }
    .feature-backdrop img:global(.cover-ready) { animation: feature-cover-in var(--discover-enter) var(--discover-ease) both; }
    .feature-action {
      transition: background-color var(--discover-fast) var(--discover-ease), color var(--discover-fast) var(--discover-ease), scale var(--discover-fast) var(--discover-ease);
    }
    .feature-action:active { scale: .97; }
    @keyframes feature-text-in {
      from { opacity: .35; translate: calc(var(--feature-enter-x) * .55) 0; }
    }
    @keyframes feature-cover-in {
      from { opacity: 0; scale: 1.03; }
    }
  }
</style>
