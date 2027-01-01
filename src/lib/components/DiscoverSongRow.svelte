<script lang="ts">
  import type { SongRowData } from './song-row.ts'
  import Icon from './ui/Icon.svelte'
  import SongMoreButton from './SongMoreButton.svelte'
  import { coverUrl } from '../utils/image.ts'
  import { useTrackLike } from '../composables/useLike.svelte.ts'
  import { toast } from '../stores/toast.svelte.ts'

  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }

  let {
    row,
    index = 0,
    current = false,
    playing = false,
    rowActions = null,
    onPlay,
    onOpenArtist,
  }: {
    row: SongRowData
    index?: number
    current?: boolean
    playing?: boolean
    rowActions?: RowBinder | null
    onPlay?: (row: SongRowData) => void
    onOpenArtist?: (id: unknown) => void
  } = $props()

  const like = useTrackLike(() => row.id, () => true, (text) => toast.show(text))
  const artists = $derived(row.artists.length ? row.artists : [{ name: '未知歌手' }])
  const isPlaying = $derived(current && playing)

  function play(event?: Event): void {
    event?.stopPropagation()
    onPlay?.(row)
  }

  function toggleLike(event: MouseEvent): void {
    event.stopPropagation()
    void like.toggle()
  }

  function openMenu(event: MouseEvent): void {
    event.stopPropagation()
    rowActions?.(row.source)?.oncontextmenu(event)
  }

  function openArtist(event: MouseEvent, id: unknown): void {
    event.stopPropagation()
    onOpenArtist?.(id)
  }

  function handleKeydown(event: KeyboardEvent): void {
    if (event.target !== event.currentTarget) return
    if (event.key !== 'Enter' && event.key !== ' ') return
    event.preventDefault()
    onPlay?.(row)
  }
</script>

<!-- svelte-ignore a11y_no_noninteractive_element_interactions (Row mirrors the shared track row: keyboard and pointer share one play action.) -->
<div class="djr-row" class:is-current={current} class:is-playing={isPlaying} class:liked={like.liked} role="button" tabindex="0"
  aria-label={`播放：${row.name || '未知歌曲'}`} style={`--djr-i:${Math.min(index, 5)}`}
  onclick={() => onPlay?.(row)} onkeydown={handleKeydown}>
  <button type="button" class="djr-thumb" onclick={play} aria-label={`播放：${row.name || '未知歌曲'}`}>
    {#if row.cover}<img src={coverUrl(row.cover, 120)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />{:else}<span class="djr-placeholder"><Icon name="music" size={20} /></span>{/if}
    <span class="djr-thumb-mask" aria-hidden="true">
      {#if isPlaying}<span class="djr-eq"><i></i><i></i><i></i></span>{:else}<Icon name="play" size={14} fill="currentColor" />{/if}
    </span>
  </button>
  <div class="djr-meta">
    <button type="button" class="djr-title" onclick={play}>{row.name || '未知歌曲'}</button>
    <div class="djr-artist">
      {#each artists as artist, artistIndex ((artist.id ?? artist.name) + ':' + artistIndex)}
        {#if artistIndex > 0}<span class="djr-sep" aria-hidden="true">/</span>{/if}
        {#if artist.id}<button type="button" class="djr-artist-link" onclick={(event) => openArtist(event, artist.id)}>{artist.name}</button>
        {:else}<span class="djr-artist-text">{artist.name}</span>{/if}
      {/each}
    </div>
  </div>
  <div class="djr-right">
    <span class="djr-dur">{row.durationLabel}</span>
    <button type="button" class="djr-like" class:active={like.liked} aria-label={like.liked ? `取消收藏 ${row.name}` : `收藏 ${row.name}`}
      aria-pressed={like.liked} disabled={like.busy} onclick={toggleLike}>
      <Icon name={like.liked ? 'heart-filled' : 'heart'} size={15} strokeWidth={1.9} />
    </button>
    {#if rowActions}<SongMoreButton class="djr-more" songName={row.name} onOpen={openMenu} />{/if}
  </div>
</div>

<style>
  .djr-row {
    display: flex; align-items: center; gap: 10px; min-width: 0;
    padding: 7px 8px; border: 0; border-radius: var(--radius-md);
    contain: layout style;
    cursor: pointer; scroll-snap-align: start;
    transition: background-color 0.16s ease;
    animation: djr-row-in 0.34s cubic-bezier(0.22, 1, 0.36, 1) both;
    animation-delay: calc(var(--djr-i, 0) * 24ms);
  }
  @keyframes djr-row-in { from { opacity: 0; transform: translateY(6px); } to { opacity: 1; transform: translateY(0); } }
  .djr-row:hover { background: var(--bg-hover); }
  .djr-row.is-playing { background: var(--accent-bg); }
  .djr-row:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }

  .djr-thumb {
    position: relative; width: 48px; height: 48px; flex: none; padding: 0; overflow: hidden;
    border: 0; border-radius: var(--radius-sm); background: var(--bg-elevated); cursor: pointer;
    box-shadow: 0 4px 12px rgba(0, 0, 0, 0.18);
  }
  .djr-thumb img { width: 100%; height: 100%; object-fit: cover; display: block; }
  .djr-placeholder { width: 100%; height: 100%; display: grid; place-items: center; color: var(--text-tertiary); }
  .djr-thumb-mask {
    position: absolute; inset: 0; display: grid; place-items: center; color: #fff;
    background: rgba(12, 12, 16, 0.52);
    opacity: 0; transition: opacity 0.16s ease;
  }
  .djr-row:hover .djr-thumb-mask, .djr-row.is-playing .djr-thumb-mask, .djr-thumb:focus-visible .djr-thumb-mask { opacity: 1; }

  .djr-eq { display: inline-flex; align-items: flex-end; gap: 2px; height: 12px; }
  .djr-eq i { width: 2.5px; border-radius: 2px; background: #fff; animation: djr-eq 0.8s ease-in-out infinite; }
  .djr-eq i:nth-child(1) { height: 6px; }
  .djr-eq i:nth-child(2) { height: 12px; animation-delay: 0.18s; }
  .djr-eq i:nth-child(3) { height: 8px; animation-delay: 0.36s; }
  @keyframes djr-eq { 0%, 100% { transform: scaleY(0.4); } 50% { transform: scaleY(1); } }

  .djr-meta { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 3px; align-items: flex-start; }
  .djr-title {
    max-width: 100%; padding: 0; border: 0; background: transparent; color: var(--text);
    font: inherit; font-size: 14px; font-weight: 500; line-height: 1.35; text-align: left;
    overflow: hidden; text-overflow: ellipsis; white-space: nowrap; cursor: pointer;
  }
  .djr-title:focus-visible, .djr-artist-link:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: var(--radius-xs); }
  .djr-row.is-playing .djr-title { color: var(--accent); }
  .djr-artist { display: flex; align-items: center; gap: 3px; max-width: 100%; min-width: 0; color: var(--text-secondary); font-size: 12px; line-height: 1.35; }
  .djr-artist-link { padding: 0; border: 0; background: transparent; color: inherit; font: inherit; cursor: pointer; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .djr-artist-link:hover { color: var(--text); }
  .djr-artist-text { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .djr-sep { color: var(--text-tertiary); }

  .djr-right { position: relative; width: 30px; height: 28px; flex: none; }
  .djr-dur {
    position: absolute; right: 0; top: 50%; transform: translateY(-50%); width: 30px; text-align: right;
    color: var(--text-tertiary); font-size: 12px; font-variant-numeric: tabular-nums;
    transition: opacity 0.15s ease;
  }
  .djr-like, .djr-row :global(.djr-more) {
    position: absolute; top: 50%; right: 0; width: 28px; height: 28px; padding: 0; border: 0; border-radius: 50%;
    display: inline-grid; place-items: center; background: transparent; color: var(--text-secondary); cursor: pointer;
    opacity: 0; transform: translateY(-50%) scale(0.9);
    transition: opacity 0.15s ease, transform 0.15s ease, right 0.15s ease, background-color 0.14s ease, color 0.14s ease;
  }
  .djr-like.active { color: var(--accent); }
  .djr-row.liked .djr-like { opacity: 1; transform: translateY(-50%) scale(1); }
  .djr-row.liked .djr-dur { opacity: 0; }
  .djr-row:hover .djr-dur, .djr-row:focus-within .djr-dur { opacity: 0; }
  .djr-row:hover .djr-like, .djr-row:focus-within .djr-like, .djr-row:hover :global(.djr-more), .djr-row:focus-within :global(.djr-more) {
    opacity: 1; transform: translateY(-50%) scale(1);
  }
  .djr-row:hover .djr-like, .djr-row:focus-within .djr-like { right: 30px; }
  .djr-like:hover, .djr-row :global(.djr-more:hover) { background: var(--bg-hover); color: var(--text); }
  .djr-like.active:hover { color: var(--accent); }
  .djr-like:disabled { cursor: default; opacity: 0.45; }
  .djr-like:focus-visible, .djr-row :global(.djr-more:focus-visible) { outline: 2px solid var(--accent); outline-offset: 1px; }
  .djr-row :global(.djr-more .zt-more-glyph svg) { width: 18px; height: 18px; }

  :global(.songs-radio.is-mobile) .djr-row { gap: 8px; padding: 6px; }
  :global(.songs-radio.is-mobile) .djr-thumb { width: 52px; height: 52px; }
  :global(.songs-radio.is-mobile) .djr-dur, :global(.songs-radio.is-mobile) .djr-like { display: none; }
  :global(.songs-radio.is-mobile) .djr-right { width: 28px; }
  :global(.songs-radio.is-mobile) .djr-row :global(.djr-more) { opacity: 0.72; transform: translateY(-50%) scale(1); }
  :global(.songs-radio.is-mobile) .djr-row :global(.djr-more)::before { content: ''; position: absolute; inset: -8px; }
  :global(.songs-radio.is-mobile) .djr-title { font-size: 14px; }

  @media (prefers-reduced-motion: reduce) {
    .djr-row { animation: none; }
    .djr-eq i { animation: none; }
  }
</style>
