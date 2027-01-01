<script lang="ts" generics="T extends { title: string; pic?: string; meta?: string; action: string }">
  import { coverUrl, normalizeImageUrl } from '../utils/image.ts'
  import Icon from './ui/Icon.svelte'

  let {
    items = [],
    selected = 0,
    enterDirection = 1,
    paused = false,
    manualPaused = false,
    autoplayRunning = false,
    playToken = 0,
    onSelectIndex,
    onTogglePause,
    onPlay,
    onDragStart,
    onDragMove,
    onDragEnd,
    onDragCancel,
    onBlockClick,
    onHoverPause,
  }: {
    items?: T[]
    selected?: number
    enterDirection?: number
    paused?: boolean
    manualPaused?: boolean
    autoplayRunning?: boolean
    playToken?: number
    onSelectIndex?: (index: number) => void
    onTogglePause?: () => void
    onPlay?: (item: T) => void
    onDragStart?: (event: PointerEvent) => void
    onDragMove?: (event: PointerEvent) => void
    onDragEnd?: () => void
    onDragCancel?: () => void
    onBlockClick?: (event: MouseEvent) => void
    onHoverPause?: (value: boolean) => void
  } = $props()

  const item = $derived(items[selected])
  const source = $derived(normalizeImageUrl(item?.pic))
  let failedSource = $state('')
  const hasCover = $derived(Boolean(source) && failedSource !== source)
  let squareSource = $state('')
  const squareMode = $derived(Boolean(source) && squareSource === source && hasCover)
  const blurSource = $derived(source ? coverUrl(source, 96) : '')

  function hideBrokenImage({ currentTarget }: Event) {
    if (currentTarget instanceof HTMLImageElement) {
      currentTarget.style.visibility = 'hidden'
      failedSource = source
    }
  }

  function backdropFailed({ currentTarget }: Event) {
    if (!(currentTarget instanceof HTMLImageElement)) return
    if (source && currentTarget.getAttribute('src') !== source) currentTarget.src = source
  }

  function animateLoadedCover(image: HTMLImageElement, coverSource: string) {
    const ready = () => {
      failedSource = ''
      image.classList.add('cover-ready')
      const square = image.naturalWidth > 0 && image.naturalHeight > 0 && Math.abs(image.naturalWidth / image.naturalHeight - 1) < 0.08
      squareSource = square ? coverSource : ''
    }
    if (image.complete && image.naturalWidth > 0) ready()
    else image.addEventListener('load', ready, { once: true })
    return { destroy: () => image.removeEventListener('load', ready) }
  }
</script>

{#snippet cover()}
  {#if source}
    {#key source}
      <img src={source} alt="" draggable="false" use:animateLoadedCover={source} onerror={hideBrokenImage} referrerpolicy="no-referrer" decoding="async" />
    {/key}
  {/if}
{/snippet}

<div class="feature-desktop">
  <div
    class="feature-panel"
    class:has-cover={hasCover}
    class:is-square={squareMode}
    style:--feature-enter-x={enterDirection < 0 ? '-10px' : '10px'}
    role="group"
    onpointerdown={onDragStart}
    onpointermove={onDragMove}
    onpointerup={onDragEnd}
    onpointercancel={onDragCancel}
    onclickcapture={onBlockClick}
    onpointerenter={() => onHoverPause?.(true)}
    onpointerleave={() => onHoverPause?.(false)}
  >
    {#if hasCover}
      <span class="feature-backdrop" aria-hidden="true">
        {#if squareMode && blurSource}
          <img src={blurSource} alt="" draggable="false" referrerpolicy="no-referrer" onerror={backdropFailed} decoding="async" />
        {:else}
          {@render cover()}
        {/if}
        <span class="feature-scrim banner-scrim"></span>
      </span>
    {/if}
    {#if squareMode && item}
      <span class="feature-square-art" aria-hidden="true">
        <img src={source} alt="" draggable="false" referrerpolicy="no-referrer" decoding="async" />
      </span>
    {/if}
    {#if items.length > 1}
      <span class="feature-paused-badge" class:show={paused || manualPaused} aria-hidden={!(paused || manualPaused)}>轮播已暂停</span>
    {/if}
    <div class="feature-copy">
      <p class="feature-kicker">今日精选</p>
      {#if item}
        <div>
          {#key item.title}
            <div class="feature-text">
              <h2>{item.title}</h2>
              {#if item.meta}<p class="feature-meta">{item.meta}</p>{/if}
            </div>
          {/key}
        </div>
        <div class="feature-actions">
          <button class="feature-action" type="button" onclick={(event) => { event.stopPropagation(); onPlay?.(item) }}>
            <Icon name="play" size={12} fill="currentColor" /><span>{item.action}</span>
          </button>
        </div>
      {:else}
        <span class="skeleton-line feature-title-placeholder"></span>
        <span class="skeleton-line feature-meta-placeholder"></span>
      {/if}
    </div>
    {#if items.length > 1}
      <div class="pc-corner-controls" role="group" aria-label="精选内容轮播控制">
        <div class="pc-dots" role="group" aria-label="选择精选内容">
          {#each items as option, index (index)}
            <button type="button" class="pc-dot" class:active={index === selected} aria-label={`第 ${index + 1} 项：${option.title}`} aria-current={index === selected ? 'true' : undefined} onclick={(event) => { event.stopPropagation(); onSelectIndex?.(index) }}>
              {#if index === selected}
                {#key `${selected}-${playToken}`}
                  <span class="pc-dot-fill" style:animation-play-state={autoplayRunning ? 'running' : 'paused'}></span>
                {/key}
              {/if}
            </button>
          {/each}
        </div>
        <button class="pc-autoplay" type="button" aria-label={manualPaused ? '继续轮播' : '暂停轮播'} aria-pressed={manualPaused} onclick={(event) => { event.stopPropagation(); onTogglePause?.() }}>
          <Icon name={manualPaused ? 'play' : 'pause'} size={10} fill="currentColor" />
        </button>
      </div>
    {/if}
  </div>
</div>

<style>
  .feature-desktop { display: block; min-width: 0; }
  .feature-panel { position: relative; isolation: isolate; height: clamp(280px, 24vw, 300px); overflow: hidden; border: 1px solid rgba(255, 255, 255, 0.14); border-radius: var(--radius-poster); background: #16161b; box-shadow: 0 12px 30px rgba(0, 0, 0, 0.18); touch-action: pan-y; cursor: grab; user-select: none; }
  .feature-panel:active { cursor: grabbing; }
  .feature-backdrop { position: absolute; inset: 0; z-index: 0; display: block; overflow: hidden; background: var(--bg-layer); }
  .feature-backdrop img { width: 100%; height: 100%; object-fit: cover; object-position: center; display: block; }
  .feature-panel.is-square .feature-backdrop img { filter: blur(44px) saturate(165%) brightness(0.68); -webkit-filter: blur(44px) saturate(165%) brightness(0.68); transform: scale(1.16); }
  .banner-scrim { position: absolute; inset: 0; z-index: 2; pointer-events: none; background: linear-gradient(to top, rgba(10, 10, 14, 0.88) 0%, rgba(10, 10, 14, 0.44) 46%, rgba(10, 10, 14, 0.14) 100%), linear-gradient(to right, rgba(10, 10, 14, 0.72) 0%, rgba(10, 10, 14, 0.34) 48%, transparent 82%); }
  .feature-square-art { position: absolute; right: 42px; top: 50%; z-index: 3; width: 196px; height: 196px; margin-top: -98px; overflow: hidden; border-radius: var(--radius-lg); border: 1px solid rgba(255, 255, 255, 0.18); box-shadow: 0 20px 44px rgba(0, 0, 0, 0.5); pointer-events: none; }
  .feature-square-art img { width: 100%; height: 100%; object-fit: cover; display: block; }
  .feature-copy { position: absolute; left: clamp(18px, 2.4vw, 28px); bottom: clamp(18px, 2.2vw, 24px); z-index: 6; max-width: 58%; min-width: 0; display: grid; justify-items: start; }
  .feature-kicker { display: inline-flex; align-items: center; height: 24px; margin: 0 0 10px; padding: 0 10px; border-radius: 999px; background: rgba(16, 16, 22, 0.5); backdrop-filter: blur(14px); -webkit-backdrop-filter: blur(14px); border: 1px solid rgba(255, 255, 255, 0.18); color: #ffffff; font-size: 11px; font-weight: 700; letter-spacing: 0.04em; }
  .feature-copy h2 { display: -webkit-box; overflow: hidden; margin: 0; color: #ffffff; font-size: clamp(22px, 2.8vw, 34px); font-weight: 700; line-height: 1.2; overflow-wrap: anywhere; text-shadow: 0 2px 12px rgba(0, 0, 0, 0.28); -webkit-box-orient: vertical; line-clamp: 2; -webkit-line-clamp: 2; }
  .feature-meta { display: block; overflow: hidden; margin: 8px 0 0; color: rgba(255, 255, 255, 0.84); font-size: 13px; line-height: 1.45; text-overflow: ellipsis; white-space: nowrap; }
  .feature-actions { display: flex; align-items: center; gap: 10px; margin-top: 16px; }
  .feature-action { display: inline-flex; align-items: center; justify-content: center; gap: 7px; height: 40px; max-width: 100%; padding: 0 20px; border: 0; border-radius: 999px; background: var(--accent); color: #ffffff; font-family: inherit; font-size: 13px; font-weight: 700; cursor: pointer; box-shadow: 0 6px 18px color-mix(in srgb, var(--accent) 28%, transparent); transition: background-color 0.16s ease, transform 0.14s cubic-bezier(0.22, 1, 0.36, 1); }
  .feature-action:hover { background: var(--accent-hover); }
  .feature-action:active { transform: scale(0.96); }
  .feature-paused-badge { position: absolute; top: 16px; right: 18px; z-index: 11; display: inline-flex; align-items: center; height: 24px; padding: 0 10px; border-radius: 999px; background: rgba(16, 16, 22, 0.52); backdrop-filter: blur(14px); -webkit-backdrop-filter: blur(14px); border: 1px solid rgba(255, 255, 255, 0.16); color: rgba(255, 255, 255, 0.92); font-size: 11px; font-weight: 500; opacity: 0; transform: translateY(-4px); pointer-events: none; transition: opacity 0.22s ease, transform 0.22s ease; }
  .feature-paused-badge.show { opacity: 1; transform: translateY(0); }
  .pc-corner-controls { position: absolute; right: 22px; bottom: 20px; z-index: 12; display: flex; align-items: center; gap: 10px; padding: 6px 10px 6px 12px; border-radius: 999px; background: rgba(16, 16, 22, 0.52); backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px); border: 1px solid rgba(255, 255, 255, 0.14); }
  .pc-dots { display: flex; align-items: center; gap: 8px; }
  .pc-dot { position: relative; width: 6px; height: 6px; padding: 0; border: 0; border-radius: 999px; background: rgba(255, 255, 255, 0.3); overflow: hidden; cursor: pointer; transition: width 0.3s cubic-bezier(0.22, 1, 0.36, 1), background-color 0.22s ease; }
  .pc-dot.active { width: 28px; background: rgba(255, 255, 255, 0.24); }
  .pc-dot-fill { position: absolute; inset: 0; border-radius: inherit; background: #ffffff; transform-origin: left center; animation: feature-progress 10s linear forwards; }
  @keyframes feature-progress { from { transform: scaleX(0); } to { transform: scaleX(1); } }
  .pc-autoplay { width: 22px; height: 22px; padding: 0; display: grid; place-items: center; border-radius: 999px; border: 1px solid rgba(255, 255, 255, 0.18); background: rgba(255, 255, 255, 0.1); color: #ffffff; cursor: pointer; transition: background-color 0.16s ease, transform 0.14s ease; }
  .pc-autoplay:hover { background: rgba(255, 255, 255, 0.22); transform: scale(1.06); }
  .pc-dot:focus-visible, .pc-autoplay:focus-visible, .feature-action:focus-visible { outline: 2px solid #ffffff; outline-offset: 2px; }
  .feature-title-placeholder, .feature-meta-placeholder { display: block; margin-block: 12px; }
  .feature-title-placeholder { width: 70%; height: 26px; }
  .feature-meta-placeholder { width: 42%; }
  @media (prefers-reduced-motion: no-preference) {
    .feature-text { animation: feature-text-in 240ms var(--discover-ease) both; }
    .feature-backdrop img:global(.cover-ready) { animation: feature-cover-in 520ms cubic-bezier(0.22, 1, 0.36, 1) both; }
    .feature-panel.is-square .feature-backdrop img:global(.cover-ready) { animation-name: feature-cover-square-in; }
    @keyframes feature-text-in { from { opacity: 0.55; transform: translateY(8px); } }
    @keyframes feature-cover-in { from { opacity: 0; transform: scale(1.04); } to { opacity: 1; transform: scale(1); } }
    @keyframes feature-cover-square-in { from { opacity: 0; transform: scale(1.2); } to { opacity: 1; transform: scale(1.16); } }
  }
  @media (max-width: 768px) { .feature-desktop { display: none; } }
  @media (prefers-reduced-motion: reduce) {
    .feature-action, .feature-paused-badge, .pc-dot, .pc-autoplay { transition: none; }
    .pc-dot-fill { animation: none; transform: scaleX(1); }
  }
</style>
