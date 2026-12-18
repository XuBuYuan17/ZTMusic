<script lang="ts">
  import type { DailyDateItem } from '../services/dailyHistory.ts'
  import BackButton from './ui/BackButton.svelte'
  import Icon from './ui/Icon.svelte'

  type PosterLayer = { key: number; url: string }

  let {
    posterFront, posterBack, posterOnFront = true,
    dateInfo, statusLabel, selectedDate, totalCount, loading, canPlay,
    dates, todayKey, thumbUrls, fallbackCover,
    formatShortDate, formatFullDate,
    onSelectDate, onPlayAll, onShuffle, onBack,
    compact = false,
  }: {
    posterFront: PosterLayer | null
    posterBack?: PosterLayer | null
    posterOnFront?: boolean
    dateInfo: { day: string; month: string; weekday: string }
    statusLabel: string
    selectedDate: string
    totalCount: number
    loading: boolean
    canPlay: boolean
    dates: DailyDateItem[]
    todayKey: string
    thumbUrls: Record<string, string>
    fallbackCover: string
    formatShortDate: (date: string) => string
    formatFullDate: (date: string) => string
    onSelectDate: (date: string) => void
    onPlayAll: () => void
    onShuffle: () => void
    onBack: () => void
    compact?: boolean
  } = $props()

  let dockEl = $state<HTMLDivElement | null>(null)
  let hoveredIndex = $state(-1)
  let hoveredTip = $state<{ label: string; x: number; y: number } | null>(null)

  function showTip(event: PointerEvent | FocusEvent, date: string, index: number): void {
    if (event instanceof PointerEvent && event.pointerType === 'touch') return
    const target = event.currentTarget
    if (!(target instanceof HTMLElement) || !dockEl) return
    if (event instanceof FocusEvent && !target.matches(':focus-visible')) return
    const base = dockEl.getBoundingClientRect()
    const rect = target.getBoundingClientRect()
    const x = Math.min(Math.max(rect.left + rect.width / 2 - base.left, 52), Math.max(52, base.width - 52))
    hoveredIndex = index
    hoveredTip = { label: formatFullDate(date), x, y: rect.top - base.top - 16 }
  }

  function hideTip(): void {
    hoveredIndex = -1
    hoveredTip = null
  }
</script>

<section class="editorial-hero" class:editorial-hero--compact={compact} class:has-art={Boolean(posterFront?.url || posterBack?.url)} aria-label="每日推荐画报">
  <div class="editorial-poster" aria-hidden="true">
    {#if posterBack?.url}
      {#key posterBack.key}
        <img class="editorial-hero-bg" class:active={!posterOnFront} src={posterBack.url} alt="" referrerpolicy="no-referrer" loading="lazy" />
      {/key}
    {/if}
    {#if posterFront?.url}
      {#key posterFront.key}
        <img class="editorial-hero-bg" class:active={posterOnFront} src={posterFront.url} alt="" referrerpolicy="no-referrer" fetchpriority="high" />
      {/key}
    {/if}
  </div>

  <div class="editorial-back">
    <BackButton tone="overlay" label="返回" onclick={onBack} />
  </div>

  <div class="editorial-inner">
    <div class="editorial-cover">
      {#if posterBack?.url}
        {#key posterBack.key}
          <img class="editorial-cover-img" class:active={!posterOnFront} src={posterBack.url} alt="" referrerpolicy="no-referrer" loading="lazy" />
        {/key}
      {/if}
      {#if posterFront?.url}
        {#key posterFront.key}
          <img class="editorial-cover-img" class:active={posterOnFront} src={posterFront.url} alt="" referrerpolicy="no-referrer" fetchpriority="high" />
        {/key}
      {/if}
      {#if !posterFront?.url && !posterBack?.url}
        <div class="editorial-cover-empty"><Icon name="calendar" size={56} strokeWidth={1.4} /></div>
      {/if}
    </div>

    <div class="editorial-info">
      <div class="editorial-tag">{dateInfo.month} · {dateInfo.weekday} · {statusLabel}</div>
      <h1 class="editorial-title">每日推荐</h1>
      <p class="editorial-meta">
        <time class="playlist-mobile-creator" datetime={selectedDate || undefined}>{selectedDate || dateInfo.day}</time>
        <span aria-hidden="true">·</span>
        <span>{loading ? '正在同步' : `${totalCount} 首歌曲`}</span>
      </p>

      <div class="editorial-actions">
        <button class="editorial-play" type="button" disabled={!canPlay} onclick={onPlayAll}>
          <Icon name="play" size={16} fill="currentColor" />
          <span>播放全部</span>
        </button>
        <button class="editorial-shuffle" type="button" disabled={!canPlay} onclick={onShuffle}>
          <Icon name="shuffle" size={16} strokeWidth={2} />
          <span>随机播放</span>
        </button>
      </div>

      <div class="editorial-dock-wrap" bind:this={dockEl}>
        {#if loading && dates.length === 0}
          <div class="filmstrip-dock" aria-label="加载历史日期">
            <div class="daily-date-scroll filmstrip-scroll">
              {#each Array(7) as _}
                <div class="filmstrip-item filmstrip-skeleton" aria-hidden="true"></div>
              {/each}
            </div>
          </div>
        {:else if dates.length > 0}
          <div class="filmstrip-dock" aria-label="历史日期">
            <div class="daily-date-scroll filmstrip-scroll" onscroll={hideTip}>
              {#each dates as item, index (item.date)}
                {@const date = item.date}
                <button
                  type="button"
                  class="daily-date-chip filmstrip-item"
                  class:active={selectedDate === date}
                  class:neighbor={hoveredIndex >= 0 && Math.abs(hoveredIndex - index) === 1}
                  aria-current={selectedDate === date ? 'date' : undefined}
                  aria-label={`${formatFullDate(date)}${date === todayKey ? '，今天' : ''}`}
                  onclick={() => onSelectDate(date)}
                  onpointerenter={(event) => showTip(event, date, index)}
                  onpointerleave={hideTip}
                  onfocus={(event) => showTip(event, date, index)}
                  onblur={hideTip}
                >
                  <span class="filmstrip-thumb">
                    <img src={thumbUrls[date] || fallbackCover} alt="" loading="lazy" referrerpolicy="no-referrer" />
                  </span>
                  <span class="filmstrip-date">{date === todayKey ? '今天' : formatShortDate(date)}</span>
                </button>
              {/each}
            </div>
          </div>
        {/if}
        {#if hoveredTip}
          <div class="filmstrip-tooltip" role="tooltip" style:left={`${hoveredTip.x}px`} style:top={`${hoveredTip.y}px`}>{hoveredTip.label}</div>
        {/if}
      </div>
    </div>
  </div>
</section>
