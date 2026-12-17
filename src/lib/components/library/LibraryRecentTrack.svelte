<script lang="ts">
  import type { SongRowData } from '../song-row.ts'
  import { coverUrl } from '../../utils/image.ts'
  import { useTrackLike } from '../../composables/useLike.svelte.ts'
  import { toast } from '../../stores/toast.svelte.ts'
  import Icon from '../ui/Icon.svelte'

  let { row, current = false, playing = false, rowActions = null, onPlay }: {
    row: SongRowData
    current?: boolean
    playing?: boolean
    rowActions?: ((track: unknown) => { oncontextmenu: (event: MouseEvent) => void }) | null
    onPlay?: (row: SongRowData) => void
  } = $props()

  const sourceKind = $derived.by(() => {
    const source = row.source as { source?: unknown } | null
    return typeof source?.source === 'string' ? source.source : 'online'
  })
  const canLike = $derived(sourceKind !== 'bilibili' && sourceKind !== 'local' && sourceKind !== 'webdav')
  const like = useTrackLike(() => row.id, () => canLike, text => toast.show(text))
  const artists = $derived(row.artists.map(artist => artist.name).filter(Boolean).join(' / ') || '未知歌手')

  function openMenu(event: MouseEvent): void {
    event.preventDefault()
    event.stopPropagation()
    rowActions?.(row.source).oncontextmenu(event)
  }
</script>

<article class="library-recent-card" class:active={current} oncontextmenu={(event) => { if (!rowActions) return; openMenu(event) }}>
  <button type="button" class="library-recent-open" aria-label={`播放：${row.name}${current ? playing ? '，正在播放' : '，当前歌曲已暂停' : ''}`} onclick={() => onPlay?.(row)}>
    <span class="library-recent-cover">
      {#if row.cover}
        <img src={coverUrl(row.cover, 96)} alt="" loading="lazy" referrerpolicy="no-referrer" />
      {:else}
        <Icon name="music" size={16} />
      {/if}
    </span>
    <span class="library-recent-copy">
      <strong class:active={current}>
        {#if current}<span class="library-recent-wave" class:is-playing={playing} aria-hidden="true"><i></i><i></i><i></i></span>{/if}
        <span>{row.name || '未知歌曲'}</span>
      </strong>
      <small>
        {#if row.quality}<em class="library-quality" data-quality={row.quality}>{row.quality}</em>{/if}
        <span>{artists}</span>
      </small>
    </span>
  </button>
  <div class="library-recent-actions">
    {#if canLike}
      <button type="button" class="library-recent-like" class:active={like.liked} aria-label={like.liked ? `取消喜欢 ${row.name}` : `喜欢 ${row.name}`}
        aria-pressed={like.liked} disabled={like.busy} onclick={() => void like.toggle()}>
        <Icon name={like.liked ? 'heart-filled' : 'heart'} size={15} fill={like.liked ? 'currentColor' : 'none'} />
      </button>
    {/if}
    <span class="library-recent-duration">{row.durationLabel}</span>
    {#if rowActions}
      <button type="button" class="library-recent-more" aria-label={`更多操作 ${row.name}`} onclick={openMenu}><Icon name="more" size={16} /></button>
    {/if}
  </div>
</article>

<style>
  .library-recent-card {
    min-width: 0;
    display: flex;
    align-items: center;
    gap: 6px;
    padding: 7px 8px 7px 9px;
    border: 1px solid var(--border);
    border-radius: var(--radius-md);
    background: linear-gradient(180deg, color-mix(in srgb, var(--text) 2%, var(--bg-surface)), var(--bg-surface));
    box-shadow: var(--card-highlight);
    transition: border-color 150ms ease, background-color 150ms ease;
  }
  .library-recent-card:hover { border-color: var(--border-strong); background: var(--bg-elevated); }
  .library-recent-card.active { border-color: color-mix(in srgb, var(--accent) 45%, var(--border)); background: color-mix(in srgb, var(--accent) 7%, var(--bg-surface)); }
  .library-recent-open {
    flex: 1;
    min-width: 0;
    display: flex;
    align-items: center;
    gap: 10px;
    padding: 0;
    border: 0;
    background: transparent;
    color: inherit;
    font: inherit;
    text-align: left;
    cursor: pointer;
  }
  .library-recent-open:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: var(--radius-xs); }
  .library-recent-cover { flex: none; width: 40px; height: 40px; display: grid; place-items: center; overflow: hidden; border-radius: var(--radius-sm); background: var(--bg-layer); color: var(--text-tertiary); }
  .library-recent-cover img { width: 100%; height: 100%; object-fit: cover; }
  .library-recent-copy { min-width: 0; display: grid; gap: 3px; }
  .library-recent-copy strong {
    min-width: 0;
    display: flex;
    align-items: center;
    overflow: hidden;
    color: var(--text);
    font-size: 13px;
    font-weight: 500;
    line-height: 1.3;
    white-space: nowrap;
    text-overflow: ellipsis;
  }
  .library-recent-copy strong.active { color: var(--accent); }
  .library-recent-copy strong > span:last-child { overflow: hidden; text-overflow: ellipsis; }
  .library-recent-copy small { min-width: 0; display: flex; align-items: center; gap: 5px; color: var(--text-tertiary); font-size: 11px; line-height: 1.3; }
  .library-recent-copy small > span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .library-quality {
    flex: none;
    padding: 0 4px;
    border: 1px solid var(--border);
    border-radius: var(--radius-xs);
    background: color-mix(in srgb, var(--text) 6%, transparent);
    color: var(--text-secondary);
    font-size: 9px;
    font-style: normal;
    font-weight: 700;
    line-height: 1.5;
    letter-spacing: 0;
  }
  .library-quality[data-quality="Hi-Res"] { border-color: rgb(245 158 11 / .3); background: rgb(245 158 11 / .14); color: rgb(252 211 77); }
  .library-quality[data-quality="FLAC"] { border-color: rgb(52 211 153 / .25); background: rgb(52 211 153 / .12); color: rgb(110 231 183); }
  .library-recent-actions { flex: none; display: flex; align-items: center; gap: 2px; }
  .library-recent-like, .library-recent-more {
    display: grid;
    place-items: center;
    width: 30px;
    height: 30px;
    padding: 0;
    border: 0;
    border-radius: 50%;
    background: transparent;
    color: var(--text-tertiary);
    cursor: pointer;
  }
  .library-recent-like:hover, .library-recent-more:hover { background: var(--bg-hover); color: var(--text); }
  .library-recent-like.active { color: var(--accent); }
  .library-recent-like:disabled { opacity: .5; cursor: default; }
  .library-recent-like:focus-visible, .library-recent-more:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .library-recent-duration { min-width: 34px; color: var(--text-tertiary); font-size: 11px; font-variant-numeric: tabular-nums; text-align: right; }
  .library-recent-wave { display: inline-flex; align-items: flex-end; gap: 2px; width: 11px; height: 12px; margin-right: 5px; flex: none; }
  .library-recent-wave i { width: 2px; height: 5px; border-radius: 2px; background: currentColor; }
  .library-recent-wave i:nth-child(2) { height: 9px; }
  .library-recent-wave i:nth-child(3) { height: 4px; }
  .library-recent-wave.is-playing i { animation: libraryRecentWave 620ms ease-in-out infinite alternate; }
  .library-recent-wave.is-playing i:nth-child(2) { animation-delay: -180ms; }
  .library-recent-wave.is-playing i:nth-child(3) { animation-delay: -360ms; }
  @keyframes libraryRecentWave { from { transform: scaleY(.35); } to { transform: scaleY(1); } }
  @media (prefers-reduced-motion: reduce) { .library-recent-wave.is-playing i { animation: none; } }
</style>
