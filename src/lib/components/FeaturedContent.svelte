<script lang="ts" generics="T extends { title: string; pic?: string; meta?: string; action: string; wide?: boolean }">
  import { normalizeImageUrl } from '../utils/image.ts'
  import { createMobileSwipe } from '../app/mobile-interaction.ts'
  import Icon from './ui/Icon.svelte'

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
  const swipe = createMobileSwipe(true)

  function step(by: number) {
    if (items.length <= 1) return
    enterDirection = by
    active = (selected + by + items.length) % items.length
  }

  function select(index: number) {
    enterDirection = index < selected ? -1 : 1
    active = index
  }

  function startSwipe(event: TouchEvent) {
    const touch = event.touches.length === 1 ? event.touches[0] : null
    if (touch) swipe.start(touch.clientX, touch.clientY)
    else swipe.cancel()
  }

  function moveSwipe(event: TouchEvent) {
    const touch = event.touches.length === 1 ? event.touches[0] : null
    if (touch) swipe.move(touch.clientX, touch.clientY)
    else swipe.cancel()
  }

  function finishSwipe() {
    const direction = swipe.end()
    if (direction === 'next') step(1)
    if (direction === 'previous') step(-1)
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
      <img src={source} alt="" use:animateLoadedCover onerror={hideBrokenImage} referrerpolicy="no-referrer" />
    {/key}
  {/if}
{/snippet}

{#if loading || item}
  <section class="discover-feature" aria-label="精选推荐" aria-busy={loading && !item}>
    <div class="feature-panel" class:wide-banner={item?.wide} style:--feature-enter-x={enterDirection < 0 ? '-10px' : '10px'}>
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

      <div class="feature-visual" aria-hidden="true" ontouchstart={startSwipe} ontouchmove={moveSwipe} ontouchend={finishSwipe} ontouchcancel={swipe.cancel}>
        {#if item?.wide}
          <span class="feature-banner">
            {#if !source || failedSource === source}<span class="feature-banner-fallback"><Icon name="music" size={28} /></span>{/if}
            {@render cover()}
          </span>
        {:else}
          <span class="feature-orbit"></span>
          <span class="feature-record-art">
            <span class="feature-disc"></span>
            <span class="feature-sleeve">
              {#if !item}
                <span class="feature-art-placeholder skeleton-block"></span>
              {:else}
                {#if !source || failedSource === source}<Icon name="music" size={28} />{/if}
                {@render cover()}
              {/if}
            </span>
          </span>
        {/if}
      </div>
    </div>

    {#if items.length > 1}
      <div class="feature-controls" role="group" aria-label="切换精选推荐">
        <span class="feature-count">{selected + 1} / {items.length}</span>
        <div class="feature-dots">
          {#each items as entry, index (index)}
            <button type="button" aria-pressed={selected === index} aria-label={`精选 ${index + 1}：${entry.title}`} onclick={() => select(index)}></button>
          {/each}
        </div>
      </div>
    {/if}
  </section>
{/if}

<style>
  .discover-feature { display: grid; gap: 4px; min-width: 0; }
  .feature-panel {
    --feature-inset: clamp(14px, 3cqi, 28px);
    --feature-art-size: clamp(140px, 29cqi, 232px);
    position: relative; isolation: isolate; display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1.1fr); align-items: center;
    gap: var(--discover-grid-gap); min-height: max(200px, calc(var(--feature-art-size) + 2 * var(--feature-inset) + 2px)); padding: var(--feature-inset); overflow: hidden;
    border: 1px solid var(--border); border-radius: var(--radius-lg);
    background: var(--bg-surface);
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
  .feature-action:focus-visible, .feature-controls button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .feature-title-placeholder, .feature-meta-placeholder { display: block; margin-block: 12px; }
  .feature-title-placeholder { width: 75%; height: 26px; }
  .feature-meta-placeholder { width: 46%; }
  .feature-visual { position: relative; display: grid; place-items: center; min-width: 0; touch-action: pan-y; }
  .feature-orbit { position: absolute; inset: 12% 6% 12% 1%; border: 1px solid var(--border-strong); border-radius: 50%; transform: rotate(-16deg); }
  .feature-record-art { position: relative; display: block; width: min(72%, var(--feature-art-size)); aspect-ratio: 1; margin-right: 12%; }
  .feature-disc {
    position: absolute; top: 5%; left: 36%; width: 90%; aspect-ratio: 1; border-radius: 50%; box-shadow: var(--shadow-md);
    background: conic-gradient(from 35deg, transparent, var(--discover-disc-shine), transparent 28%, transparent 54%, var(--discover-disc-shine), transparent 82%),
                radial-gradient(circle, var(--text-tertiary) 0 17%, transparent 18%),
                repeating-radial-gradient(circle, var(--discover-disc) 0 2px, var(--discover-groove) 3px 4px);
  }
  .feature-sleeve {
    position: absolute; inset: 0; display: grid; place-items: center; overflow: hidden; padding: 5px;
    border-radius: var(--radius-xs); background: var(--bg-elevated); color: var(--text-secondary);
    box-shadow: var(--shadow-md); transform: rotate(-4deg);
  }
  .feature-sleeve img, .feature-art-placeholder { position: absolute; inset: 5px; width: calc(100% - 10px); height: calc(100% - 10px); object-fit: cover; }
  .feature-banner {
    display: grid; width: 100%; max-width: 720px; overflow: hidden;
    border-radius: var(--radius-md); background: var(--bg-layer);
  }
  .feature-banner img, .feature-banner-fallback { grid-area: 1 / 1; width: 100%; }
  .feature-banner img { display: block; height: auto; aspect-ratio: auto 27 / 10; }
  .feature-banner-fallback { display: grid; place-items: center; aspect-ratio: 27 / 10; color: var(--text-tertiary); }
  .feature-controls { display: flex; flex-wrap: wrap; align-items: center; justify-content: center; column-gap: 6px; min-width: 0; }
  .feature-count { min-width: 42px; color: var(--text-secondary); font-size: var(--discover-meta-size); text-align: center; font-variant-numeric: tabular-nums; }
  .feature-dots { display: flex; flex-wrap: wrap; align-items: center; justify-content: center; }
  .feature-dots button { display: grid; place-items: center; width: clamp(16px, 5cqi, 24px); height: 30px; border-radius: var(--radius-sm); }
  .feature-dots button::after { content: ''; width: 6px; height: 6px; border-radius: 50%; background: var(--text-tertiary); }
  .feature-dots button[aria-pressed='true']::after { width: 16px; border-radius: var(--radius-sm); background: var(--accent); }
  @container discover (width < 480px) {
    .feature-record-art { width: min(85%, 150px); }
    .feature-panel.wide-banner { grid-template-columns: minmax(0, 1fr); min-height: 0; }
  }
  @media (prefers-reduced-motion: no-preference) {
    .feature-text { animation: feature-text-in 220ms var(--discover-ease) both; }
    .feature-sleeve img:global(.cover-ready) { animation: feature-cover-in var(--discover-enter) var(--discover-ease) both; }
    .feature-banner img:global(.cover-ready) { animation: feature-banner-in var(--discover-enter) var(--discover-ease) both; }
    .feature-action {
      transition: background-color var(--discover-fast) var(--discover-ease), color var(--discover-fast) var(--discover-ease), scale var(--discover-fast) var(--discover-ease);
    }
    .feature-action:active { scale: .97; }
    .feature-dots button::after { transition: width var(--discover-fast) var(--discover-ease), background-color var(--discover-fast) var(--discover-ease); }
    @keyframes feature-text-in {
      from { opacity: .35; translate: calc(var(--feature-enter-x) * .55) 0; }
    }
    @keyframes feature-cover-in {
      from { opacity: 0; translate: var(--feature-enter-x) 0; scale: 1.025; }
    }
    @keyframes feature-banner-in {
      from { opacity: 0; }
    }
  }
</style>
