<script module lang="ts">
  let recentSnapshot: { userId: unknown; tracks: unknown[] } | null = null
</script>

<script lang="ts">
  import type { CompactTrackInput } from '../../player/queue.ts'
  import type { NormalizedRecordSong, NormalizedLocalHistorySong } from '../../utils/normalize.ts'
  import { auth } from '../../stores/auth.svelte.ts'
  import { player } from '../../stores/player.svelte.ts'
  import { ncm } from '../../api/client.ts'
  import { loadRecentData } from '../../services/home.ts'
  import SongListActions from '../../components/SongListActions.svelte'
  import SongList from '../../components/SongList.svelte'
  import { toSongRows } from '../../components/song-row.ts'
  import { getScrollViewport, trackScrollTop, restoreScrollTop } from '../../app/scroll-viewport.ts'
  import ErrorBlock from '../../components/ui/ErrorBlock.svelte'
  import PageState from '../../components/ui/PageState.svelte'
  import Icon from '../../components/ui/Icon.svelte'

  type RecentTrack = NormalizedRecordSong | NormalizedLocalHistorySong
  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }

  let { onOpenArtist, onOpenAlbum }: {
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
  } = $props()

  let recentTracks = $state<RecentTrack[]>((recentSnapshot && recentSnapshot.userId === auth.user?.userId ? recentSnapshot.tracks : []) as RecentTrack[])
  let recentLoading = $state(!recentSnapshot || recentSnapshot.userId !== auth.user?.userId)
  let error = $state('')
  let songActions = $state<{ bindRow: RowBinder } | null>(null)
  let _requestId = 0

  async function load(): Promise<void> {
    const rid = ++_requestId; recentLoading = true; error = ''
    try {
      const tracks = await loadRecentData(ncm, auth.user)
      if (rid === _requestId) { recentTracks = tracks; recentSnapshot = { userId: auth.user?.userId, tracks: [...tracks] } }
    } catch (e) { if (rid === _requestId) error = (e as { message?: string } | null | undefined)?.message || '加载失败' }
    finally { if (rid === _requestId) recentLoading = false }
  }

  function playTrack(track: RecentTrack): void {
    const idx = recentTracks.findIndex(t => t.id === track.id)
    if (idx >= 0) player.playQueue(recentTracks as unknown as CompactTrackInput[], idx); else player.playTrack(track as unknown as CompactTrackInput, 0)
  }
  function playAll(): void { if (recentTracks.length) player.playQueue(recentTracks as unknown as CompactTrackInput[], 0) }

  $effect(() => {
    load()
    const refresh = () => load()
    window.addEventListener('local-listening-history-change', refresh)
    return () => window.removeEventListener('local-listening-history-change', refresh)
  })

  const scrollViewport = getScrollViewport()

  // 移动外壳负责路由滚动；桌面页在挂载时恢复并记录。
  $effect(() => {
    const cancelRestore = restoreScrollTop('recent', scrollViewport)
    const stopTracking = trackScrollTop('recent', scrollViewport)
    return () => { cancelRestore(); stopTracking() }
  })

  const rows = $derived(toSongRows(recentTracks))
  const localCount = $derived(recentTracks.filter(track => {
    const source = (track as { source?: unknown }).source
    return source === 'local' || source === 'webdav'
  }).length)
  const sourceSummary = $derived.by(() => {
    if (!recentTracks.length) return ''
    const online = recentTracks.length - localCount
    const parts: string[] = []
    if (online) parts.push(`网易云 ${online}`)
    if (localCount) parts.push(`本机 ${localCount}`)
    return parts.join(' · ')
  })
</script>

<div class="recent-page fade-in">
  <header class="recent-hero">
    <span class="recent-hero__mark" aria-hidden="true"><Icon name="history" size={26} /></span>
    <div class="recent-hero__copy">
      <p class="recent-hero__kicker">资料库 · 聆听足迹</p>
      <h1>最近播放</h1>
      {#if recentLoading && recentTracks.length === 0}
        <p class="recent-hero__meta">正在读取最近播放…</p>
      {:else if error && recentTracks.length === 0}
        <p class="recent-hero__meta">读取最近播放失败</p>
      {:else}
        <p class="recent-hero__meta">共 {recentTracks.length} 首歌曲{#if !auth.isLoggedIn}{' · 本地记录'}{:else if sourceSummary}{' · '}{sourceSummary}{/if}</p>
      {/if}
    </div>
    {#if recentTracks.length > 0}
      <button class="recent-hero__play" type="button" onclick={playAll}>
        <Icon name="play" size={16} />
        播放全部
      </button>
    {/if}
  </header>

  {#if recentLoading && recentTracks.length === 0}
    <div class="playlist-track-surface">
      <SongList skeleton variant="rows" rows={[]} skeletonLabel="加载最近播放" />
    </div>
  {:else if recentTracks.length > 0}
    <div class="playlist-track-surface">
      <SongList
        variant="rows"
        {rows}
        currentId={player.id} currentTrack={player.currentTrack} playing={player.playing}
        rowActions={songActions?.bindRow ?? null}
        onPlay={(row) => playTrack(row.source as RecentTrack)}
        {onOpenArtist}
        {onOpenAlbum}
      />
    </div>
  {:else if error}
    <ErrorBlock message={error} onRetry={load} />
  {:else}
    <PageState icon="clock" message="还没有播放记录" detail="去首页听听歌吧" />
  {/if}
  {#if error && recentTracks.length > 0}
    <ErrorBlock compact message={error} onRetry={load} retrying={recentLoading} />
  {/if}

  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn: RowBinder) => { songActions = { bindRow: fn } }} />
</div>

<style>
  .recent-page { display: grid; gap: 18px; max-width: 1180px; margin: 0 auto; }
  .recent-hero {
    position: relative;
    display: flex;
    align-items: center;
    gap: 18px;
    padding: 22px 24px;
    border: 1px solid var(--border);
    border-radius: var(--radius-xl);
    background:
      radial-gradient(120% 150% at 0% 0%, color-mix(in srgb, var(--accent) 14%, transparent), transparent 62%),
      linear-gradient(180deg, color-mix(in srgb, var(--text) 3%, var(--bg-surface)), var(--bg-surface));
    box-shadow: var(--card-highlight);
    overflow: hidden;
  }
  .recent-hero__mark {
    flex: none;
    display: grid;
    place-items: center;
    width: 56px;
    height: 56px;
    border-radius: var(--radius-lg);
    background: color-mix(in srgb, var(--accent) 12%, var(--bg-surface));
    color: var(--accent);
  }
  .recent-hero__copy { flex: 1; min-width: 0; display: grid; gap: 2px; }
  .recent-hero__kicker { margin: 0; color: var(--text-tertiary); font-size: 12px; letter-spacing: .08em; }
  .recent-hero h1 { margin: 0; font-size: 26px; font-weight: 700; line-height: 1.2; letter-spacing: -.02em; }
  .recent-hero__meta { margin: 2px 0 0; overflow: hidden; color: var(--text-secondary); font-size: 13px; white-space: nowrap; text-overflow: ellipsis; }
  .recent-hero__play {
    flex: none;
    display: inline-flex;
    align-items: center;
    gap: 6px;
    min-height: 40px;
    padding: 0 18px;
    border: 0;
    border-radius: 999px;
    background: var(--accent);
    color: #fff;
    font-size: 14px;
    font-weight: 500;
    cursor: pointer;
    transition: filter 150ms ease;
  }
  .recent-hero__play:hover { filter: brightness(1.06); }
  .recent-hero__play:active { scale: .97; }

  :global(html.mobile-runtime) .recent-page { gap: 12px; }
  :global(html.mobile-runtime) .recent-hero { gap: 12px; padding: 0 2px 2px; border: 0; border-radius: 0; background: transparent; box-shadow: none; overflow: visible; }
  :global(html.mobile-runtime) .recent-hero__mark,
  :global(html.mobile-runtime) .recent-hero__kicker,
  :global(html.mobile-runtime) .recent-hero h1 { display: none; }
  :global(html.mobile-runtime) .recent-hero__meta { margin: 0; white-space: normal; font-size: 13px; line-height: 1.5; }
  :global(html.mobile-runtime) .recent-hero__play { min-height: 48px; height: 48px; padding: 0 18px; font-size: 14px; background: var(--md-primary); color: var(--md-on-primary); }
</style>
