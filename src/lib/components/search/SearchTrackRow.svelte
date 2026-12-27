<script lang="ts">
  import type { SongRowData } from '../song-row.ts'
  import { coverUrl as imageCoverUrl } from '../../utils/image.ts'
  import { useTrackLike } from '../../composables/useLike.svelte.ts'
  import { toast } from '../../stores/toast.svelte.ts'
  import { highlightParts } from '../../search/highlight.ts'
  import { formatSearchDuration, isLongAudio } from '../../search/format.ts'
  import ArtistNames from '../ArtistNames.svelte'
  import Icon from '../ui/Icon.svelte'
  import SongMoreButton from '../SongMoreButton.svelte'

  let {
    row,
    variant = 'grid',
    keyword = '',
    current = false,
    playing = false,
    rowActions = null,
    onPlay,
    onNext,
    onOpenArtist,
  }: {
    row: SongRowData
    variant?: 'grid' | 'full'
    keyword?: string
    current?: boolean
    playing?: boolean
    rowActions?: ((track: unknown) => { oncontextmenu: (event: MouseEvent) => void }) | null
    onPlay?: (row: SongRowData) => void
    onNext?: (row: SongRowData) => void
    onOpenArtist?: (id: unknown) => void
  } = $props()

  const source = $derived((row.source as { source?: string } | null)?.source === 'bilibili' ? 'bilibili' : 'netease')
  const sourceLabel = $derived(source === 'bilibili' ? 'B站' : '网易云')
  const coverSrc = $derived(row.cover ? imageCoverUrl(row.cover, 160) : '')
  const albumLabel = $derived(source === 'bilibili' || !row.album?.name ? '—' : row.album.name)
  const duration = $derived(formatSearchDuration(row.durationMs))
  const longAudio = $derived(isLongAudio(row.durationMs))
  let likeReady = $state(false)
  const like = useTrackLike(() => row.id, () => likeReady && source !== 'bilibili', (text) => toast.show(text))
  let rowEl = $state<HTMLElement | null>(null)

  function openMenu(event?: MouseEvent): void {
    rowEl?.focus({ preventScroll: true })
    rowActions?.(row.source).oncontextmenu(event as MouseEvent)
  }

  function handleClick(): void {
    onPlay?.(row)
  }

  async function toggleLike(event: MouseEvent): Promise<void> {
    event.stopPropagation()
    await like.toggle()
  }

  function queueNext(event: MouseEvent): void {
    event.stopPropagation()
    onNext?.(row)
  }
</script>

<!-- 整行点击只是鼠标便利；键盘/读屏通过封面播放按钮和行内操作按钮完成 -->
<!-- svelte-ignore a11y_click_events_have_key_events -->
<!-- svelte-ignore a11y_no_static_element_interactions -->
<div
  class="tr-row"
  class:full={variant === 'full'}
  class:is-current={current}
  bind:this={rowEl}
  onclick={handleClick}
  onpointerenter={() => { likeReady = true }}
  onfocusin={() => { likeReady = true }}
  oncontextmenu={(event) => { event.preventDefault(); openMenu(event) }}
>
  <button type="button" class="tr-cover" aria-label={`播放：${row.name}`}>
    {#if coverSrc}
      <img src={coverSrc} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
    {:else}
      <span class="tr-cover__ph" aria-hidden="true"><Icon name="music-note" size={16} strokeWidth={1.5} /></span>
    {/if}
    <span class="tr-cover__mask" class:playing aria-hidden="true">
      {#if playing}
        <span class="tr-eq"><i></i><i></i><i></i></span>
      {:else}
        <Icon name="play" size={14} fill="currentColor" />
      {/if}
    </span>
  </button>

  <div class="tr-info">
    <div class="tr-title" title={row.name}>
      {#each highlightParts(row.name, keyword) as part, index (index)}
        {#if part.match}<mark>{part.text}</mark>{:else}{part.text}{/if}
      {/each}
    </div>
    <div class="tr-sub">
      <span class="tr-artist"><ArtistNames artists={row.artists} {onOpenArtist} /></span>
      {#if variant === 'grid'}
        <span class="micro-tag">{sourceLabel}</span>
        {#if longAudio}<span class="micro-tag tr-long">长音频</span>{/if}
      {/if}
    </div>
  </div>

  {#if variant === 'full'}
    <div class="tr-album" title={albumLabel}>{albumLabel}</div>
    <div class="tr-src"><span class="micro-tag">{sourceLabel}</span></div>
    <div class="tr-dur">{duration}</div>
  {/if}

  <div class="tr-actions">
    {#if source !== 'bilibili'}
      <button
        type="button"
        class="tr-btn tr-hover"
        class:liked={like.liked}
        aria-label={like.liked ? `取消收藏 ${row.name}` : `收藏 ${row.name}`}
        aria-pressed={like.liked}
        disabled={like.busy}
        onclick={(event) => void toggleLike(event)}
      >
        <Icon name={like.liked ? 'heart-filled' : 'heart'} size={14} strokeWidth={1.9} />
      </button>
    {/if}
    <button type="button" class="tr-btn tr-hover" aria-label={`下一首播放：${row.name}`} onclick={queueNext}>
      <Icon name="add" size={16} />
    </button>
    {#if variant === 'grid'}
      <span class="tr-dur tr-dur--grid">{duration}</span>
    {/if}
    <SongMoreButton class="tr-more" songName={row.name} onOpen={(event) => { event.stopPropagation(); openMenu(event) }} />
  </div>
</div>

<style>
  .tr-row {
    position: relative;
    display: grid;
    grid-template-columns: 46px minmax(0, 1fr) auto;
    align-items: center;
    gap: 12px;
    height: 60px;
    min-width: 0;
    padding: 0 10px 0 8px;
    border-radius: var(--radius-md);
    contain: layout style paint;
    content-visibility: auto;
    contain-intrinsic-size: auto 60px;
    cursor: pointer;
    transition: background-color .15s ease;
  }
  .tr-row:hover { background: var(--bg-hover); }
  .tr-row.is-current { background: var(--accent-bg); }
  .tr-row.is-current .tr-title { color: var(--accent); }
  .tr-row:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }

  .tr-cover { position: relative; width: 46px; height: 46px; padding: 0; border: 0; overflow: hidden; border-radius: var(--radius-sm); background: var(--bg-elevated); color: var(--text-tertiary); cursor: pointer; }
  .tr-cover:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .tr-cover img { display: block; width: 100%; height: 100%; object-fit: cover; }
  .tr-cover__ph { display: grid; place-items: center; width: 100%; height: 100%; }
  .tr-cover__mask {
    position: absolute;
    inset: 0;
    display: grid;
    place-items: center;
    background: rgba(10, 10, 14, .46);
    color: #fff;
    opacity: 0;
    transition: opacity .15s ease;
  }
  .tr-row:hover .tr-cover__mask, .tr-row:focus-visible .tr-cover__mask, .tr-row.is-current .tr-cover__mask { opacity: 1; }
  .tr-eq { display: inline-flex; align-items: flex-end; gap: 2px; height: 13px; }
  .tr-eq i { width: 3px; height: 8px; border-radius: 2px; background: currentColor; animation: tr-eq-bar 650ms ease-in-out infinite alternate; }
  .tr-eq i:nth-child(2) { height: 12px; animation-delay: -200ms; }
  .tr-eq i:nth-child(3) { height: 6px; animation-delay: -400ms; }
  @keyframes tr-eq-bar { from { transform: scaleY(.4); } to { transform: scaleY(1); } }

  .tr-info { display: grid; gap: 2px; min-width: 0; }
  .tr-title { overflow: hidden; color: var(--text); font-size: 14px; line-height: 20px; font-weight: 500; text-overflow: ellipsis; white-space: nowrap; }
  .tr-title mark { padding: 0 2px; border-radius: 3px; background: var(--accent-bg); color: var(--text); font-weight: 700; }
  .tr-sub { display: flex; align-items: center; gap: 5px; min-width: 0; overflow: hidden; color: var(--text-secondary); font-size: 12px; line-height: 16px; white-space: nowrap; }
  .tr-artist { min-width: 0; overflow: hidden; text-overflow: ellipsis; }
  .tr-sub :global(.artist-links) { display: inline-flex; align-items: center; gap: 4px; min-width: 0; max-width: 100%; }
  .tr-sub :global(.artist-link) { overflow: hidden; padding: 0; border: 0; background: transparent; color: inherit; font: inherit; text-overflow: ellipsis; white-space: nowrap; cursor: pointer; }
  .tr-sub :global(.artist-link:hover) { color: var(--text); }
  .tr-sub :global(.artist-sep) { color: var(--text-tertiary); }

  .micro-tag { flex: none; display: inline-flex; align-items: center; height: 16px; padding: 0 5px; border-radius: var(--radius-xs); background: var(--bg-hover); color: var(--text-tertiary); font-size: 10px; line-height: 1; font-weight: 500; white-space: nowrap; }
  .tr-long { border: 1px dashed var(--border); background: transparent; }

  .tr-actions { display: flex; align-items: center; justify-content: flex-end; gap: 2px; min-width: 0; }
  .tr-btn { display: grid; place-items: center; width: 26px; height: 26px; padding: 0; border: 0; border-radius: 50%; background: transparent; color: var(--text-tertiary); cursor: pointer; transition: opacity .15s ease, color .15s ease, background-color .15s ease; }
  .tr-btn:hover { color: var(--text); background: var(--bg-elevated); }
  .tr-btn.liked { color: var(--accent); }
  .tr-btn:disabled { opacity: .45; cursor: default; }
  .tr-hover { opacity: 0; }
  .tr-row:hover .tr-hover, .tr-row:focus-within .tr-hover { opacity: 1; }
  .tr-dur { flex: none; min-width: 40px; color: var(--text-tertiary); font-size: 12px; font-variant-numeric: tabular-nums; text-align: right; white-space: nowrap; }
  .tr-actions :global(.tr-more) { width: 26px; height: 26px; min-height: 0; padding: 0; border-radius: 50%; color: var(--text-tertiary); opacity: .55; }
  .tr-row:hover .tr-actions :global(.tr-more), .tr-row:focus-within .tr-actions :global(.tr-more) { opacity: 1; }

  .tr-row.full {
    grid-template-columns: 46px minmax(0, 1.55fr) minmax(0, 1fr) 64px 66px 84px;
    gap: 12px;
  }
  .tr-row.full .tr-actions { gap: 4px; }
  .tr-album { overflow: hidden; color: var(--text-secondary); font-size: 12.5px; text-overflow: ellipsis; white-space: nowrap; }
  .tr-src { min-width: 0; }
  .tr-dur--grid { min-width: 44px; }

  @media (hover: none), (pointer: coarse) {
    .tr-hover { display: none; }
  }
  @media (prefers-reduced-motion: reduce) {
    .tr-row, .tr-cover__mask, .tr-btn { transition: none; }
    .tr-eq i { animation: none; }
  }

  :global(html.mobile-runtime) .tr-row { gap: 10px; height: 58px; padding: 0 2px 0 0; contain-intrinsic-size: auto 58px; }
  :global(html.mobile-runtime) .tr-cover:focus-visible { outline-offset: -2px; }
  :global(html.mobile-runtime) .tr-actions :global(.tr-more:focus-visible) { outline-offset: -2px; }
  :global(html.mobile-runtime) .tr-row:hover { background: transparent; }
  :global(html.mobile-runtime) .tr-row.is-current { background: var(--accent-bg); }
  :global(html.mobile-runtime) .tr-title { font-size: 15px; font-weight: 400; }
  :global(html.mobile-runtime) .tr-hover { display: none; }
  :global(html.mobile-runtime) .tr-dur--grid { display: none; }
  :global(html.mobile-runtime) .tr-row.full { grid-template-columns: 46px minmax(0, 1fr) 40px; gap: 10px; }
  :global(html.mobile-runtime) .tr-row.full .tr-album,
  :global(html.mobile-runtime) .tr-row.full .tr-src,
  :global(html.mobile-runtime) .tr-row.full .tr-dur { display: none; }
  :global(html.mobile-runtime) .tr-cover__mask { opacity: 1; background: transparent; color: #fff; text-shadow: 0 1px 4px rgba(0, 0, 0, .55); }
  :global(html.mobile-runtime) .tr-actions :global(.tr-more) { width: 34px; height: 34px; opacity: .7; }
</style>
