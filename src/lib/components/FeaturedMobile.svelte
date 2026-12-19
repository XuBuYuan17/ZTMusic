<script lang="ts" generics="T extends { title: string; pic?: string; meta?: string; action: string }">
  import { onDestroy } from 'svelte'
  import { normalizeImageUrl } from '../utils/image.ts'
  import Icon from './ui/Icon.svelte'

  let {
    items = [],
    loading = false,
    selected = 0,
    onSelect,
    onPlay,
    onIndex,
    onSelectIndex,
    onPauseTouch,
    onResumeTouch,
  }: {
    items?: T[]
    loading?: boolean
    selected?: number
    onSelect?: (item: T) => void
    onPlay?: (item: T) => void
    onIndex?: (index: number) => void
    onSelectIndex?: (index: number) => void
    onPauseTouch?: () => void
    onResumeTouch?: () => void
  } = $props()

  let failedMobile = $state<string[]>([])
  let track = $state<HTMLElement | null>(null)
  let pauseTimer: ReturnType<typeof setTimeout> | undefined

  onDestroy(() => { clearTimeout(pauseTimer) })

  function itemSource(option: T): string {
    return normalizeImageUrl(option?.pic)
  }

  function itemHasCover(option: T): boolean {
    const url = itemSource(option)
    return Boolean(url) && !failedMobile.includes(url)
  }

  function hideMobileImage(event: Event, url: string) {
    if (event.currentTarget instanceof HTMLImageElement) {
      event.currentTarget.style.visibility = 'hidden'
      if (!failedMobile.includes(url)) failedMobile = [...failedMobile, url]
    }
  }

  function syncScroll(): void {
    const node = track
    if (!node) return
    clearTimeout(pauseTimer)
    onPauseTouch?.()
    pauseTimer = setTimeout(() => onResumeTouch?.(), 180)
    const first = node.querySelector<HTMLElement>('.mobile-banner-card')
    if (!first) return
    const stepWidth = first.offsetWidth + 12
    if (stepWidth <= 0) return
    const max = node.scrollWidth - node.clientWidth
    const index = max > 0 && node.scrollLeft >= max - 2 ? items.length - 1 : Math.round(node.scrollLeft / stepWidth)
    onIndex?.(Math.max(0, Math.min(items.length - 1, index)))
  }

  function scrollToCard(index: number): void {
    const node = track
    if (!node) return
    const card = node.querySelectorAll<HTMLElement>('.mobile-banner-card')[index]
    if (!card) return
    const pad = Number.parseFloat(getComputedStyle(node).paddingLeft) || 18
    const target = node.scrollLeft + (card.getBoundingClientRect().left - node.getBoundingClientRect().left) - pad
    node.scrollTo({ left: Math.max(0, target), behavior: 'smooth' })
  }

  function selectMobile(index: number): void {
    onSelectIndex?.(index)
    scrollToCard(index)
  }
</script>

<div class="feature-mobile">
  {#if items.length}
    <div class="mobile-carousel-track" role="group" aria-label="精选海报轮播" bind:this={track} onscroll={syncScroll} onpointerdown={onPauseTouch} onpointerup={onResumeTouch} onpointercancel={onResumeTouch}>
      {#each items as option, index (index)}
        {@const url = itemSource(option)}
        {@const has = itemHasCover(option)}
        <article class="mobile-banner-card" class:has-cover={has}>
          <button type="button" class="mobile-banner-open" data-motion="card" aria-label={`打开${option.title}`} onclick={() => onSelect?.(option)}>
            {#if has}
              <img class="mobile-banner-art" src={url} alt="" loading="lazy" draggable="false" referrerpolicy="no-referrer" onerror={(event) => hideMobileImage(event, url)} />
            {/if}
            <span class="banner-scrim" aria-hidden="true"></span>
            <span class="mobile-banner-badge">今日精选</span>
            <span class="mobile-banner-copy">
              <strong class="mobile-banner-title">{option.title}</strong>
              {#if option.meta}<span class="mobile-banner-meta">{option.meta}</span>{/if}
            </span>
          </button>
          <button type="button" class="mobile-banner-play" aria-label={`播放${option.title}`} onclick={(event) => { event.stopPropagation(); onPlay?.(option) }}>
            <Icon name="play" size={15} fill="currentColor" />
          </button>
        </article>
      {/each}
    </div>
    {#if items.length > 1}
      <div class="feature-mobile-dots" role="group" aria-label="选择精选内容">
        {#each items as option, index (index)}
          <button type="button" class="mobile-dot" class:active={index === selected} aria-label={`第 ${index + 1} 项：${option.title}`} aria-current={index === selected ? 'true' : undefined} onclick={() => selectMobile(index)}></button>
        {/each}
      </div>
    {/if}
  {:else if loading}
    <div class="mobile-banner-card mobile-banner-card--loading skeleton-block" aria-hidden="true"></div>
  {/if}
</div>

<style>
  .feature-mobile { display: none; --hub-gutter: var(--mobile-content-gutter, 18px); }
  .mobile-carousel-track { display: flex; gap: 12px; overflow-x: auto; padding: 4px var(--hub-gutter) 12px; margin: 0 calc(-1 * var(--hub-gutter)); scroll-snap-type: x mandatory; scroll-padding-left: var(--hub-gutter); scrollbar-width: none; -webkit-overflow-scrolling: touch; }
  .mobile-carousel-track::-webkit-scrollbar { display: none; }
  .mobile-banner-card { position: relative; flex: 0 0 88%; height: 212px; overflow: hidden; border-radius: var(--radius-xl); border: 1px solid rgba(255, 255, 255, 0.12); background: #16161b; box-shadow: none; isolation: isolate; scroll-snap-align: start; }
  .mobile-banner-open { position: absolute; inset: 0; z-index: 1; display: block; width: 100%; height: 100%; padding: 0; border: 0; border-radius: inherit; background: transparent; color: #ffffff; font-family: inherit; text-align: left; cursor: pointer; }
  .mobile-banner-open:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
  .mobile-banner-art { position: absolute; left: -2px; top: -2px; width: calc(100% + 4px); height: calc(100% + 4px); object-fit: cover; display: block; }
  .banner-scrim { position: absolute; inset: -2px; z-index: 2; pointer-events: none; background: linear-gradient(to top, rgba(10, 10, 14, 0.88) 0%, rgba(10, 10, 14, 0.44) 46%, rgba(10, 10, 14, 0.14) 100%), linear-gradient(to right, rgba(10, 10, 14, 0.72) 0%, rgba(10, 10, 14, 0.34) 48%, transparent 82%); }
  .mobile-banner-badge { position: absolute; top: 12px; left: 12px; z-index: 4; display: inline-flex; align-items: center; height: 22px; padding: 0 9px; border-radius: 999px; background: rgba(16, 16, 22, 0.48); backdrop-filter: blur(14px); -webkit-backdrop-filter: blur(14px); border: 1px solid rgba(255, 255, 255, 0.18); color: #ffffff; font-size: 10px; font-weight: 700; letter-spacing: 0.04em; pointer-events: none; }
  .mobile-banner-copy { position: absolute; left: 14px; right: 58px; bottom: 14px; z-index: 4; display: flex; flex-direction: column; gap: 4px; min-width: 0; pointer-events: none; }
  .mobile-banner-title { display: -webkit-box; overflow: hidden; color: #ffffff; font-size: 17px; font-weight: 700; line-height: 1.25; overflow-wrap: anywhere; text-shadow: 0 2px 8px rgba(0, 0, 0, 0.25); -webkit-box-orient: vertical; line-clamp: 2; -webkit-line-clamp: 2; }
  .mobile-banner-meta { display: block; overflow: hidden; color: rgba(255, 255, 255, 0.82); font-size: 12px; line-height: 1.35; text-overflow: ellipsis; white-space: nowrap; }
  .mobile-banner-play { position: absolute; right: 12px; bottom: 12px; z-index: 6; width: 38px; height: 38px; padding: 0; display: inline-flex; align-items: center; justify-content: center; border-radius: 999px; border: 0; background: var(--accent); color: #ffffff; cursor: pointer; box-shadow: 0 8px 20px rgba(219, 12, 28, 0.4); }
  .mobile-banner-play:active { transform: scale(0.94); }
  .mobile-banner-card--loading { flex: 0 0 88%; height: 212px; border: 0; }
  .feature-mobile-dots { display: flex; align-items: center; justify-content: center; gap: 5px; margin-top: 2px; }
  .mobile-dot { width: 5px; height: 5px; padding: 0; border: 0; border-radius: 999px; background: var(--border-strong); transition: width 0.25s cubic-bezier(0.22, 1, 0.36, 1), background-color 0.2s ease; }
  .mobile-dot.active { width: 18px; background: var(--text); }
  .mobile-dot:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  @media (max-width: 768px) { .feature-mobile { display: block; min-width: 0; } }
  @media (prefers-reduced-motion: reduce) { .mobile-banner-play:active { transform: none; } .mobile-dot { transition: none; } }
</style>
