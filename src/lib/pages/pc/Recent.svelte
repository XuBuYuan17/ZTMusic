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
  import EditorialPage from '../../components/EditorialPage.svelte'
  import EditorialCollectionHero from '../../components/EditorialCollectionHero.svelte'
  import EditorialTrackSurface from '../../components/EditorialTrackSurface.svelte'

  type RecentTrack = NormalizedRecordSong | NormalizedLocalHistorySong
  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }

  let { onOpenArtist, onOpenAlbum, onBack, mobile = false }: {
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onBack?: () => void
    mobile?: boolean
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

{#snippet heroMeta()}
  {#if recentLoading && recentTracks.length === 0}
    正在读取最近播放…
  {:else if error && recentTracks.length === 0}
    读取最近播放失败
  {:else}
    共 {recentTracks.length} 首歌曲{#if !auth.isLoggedIn}{' · 本地记录'}{:else if sourceSummary}{' · '}{sourceSummary}{/if}
  {/if}
{/snippet}

{#snippet heroActions()}
  {#if recentTracks.length > 0}
    <button class="editorial-play recent-hero__play" type="button" onclick={playAll}>
      <Icon name="play" size={16} fill="currentColor" />
      <span>播放全部</span>
    </button>
  {/if}
{/snippet}

<EditorialPage className="recent-page fade-in" {mobile}>
  <EditorialCollectionHero
    title="最近播放"
    kicker="RECENTLY PLAYED"
    statusLabel="聆听足迹"
    count={recentTracks.length}
    posterSource={rows[0]?.cover ?? ''}
    fallbackIcon="history"
    tone="recent"
    meta={heroMeta}
    actions={heroActions}
    {onBack}
    compact={mobile}
  />

  <div class="editorial-tracks">
    {#if recentLoading && recentTracks.length === 0}
      <EditorialTrackSurface>
        <SongList skeleton rows={[]} skeletonLabel="加载最近播放" />
      </EditorialTrackSurface>
    {:else if recentTracks.length > 0}
      <EditorialTrackSurface>
        <SongList
          {rows}
          currentId={player.id} currentTrack={player.currentTrack} playing={player.playing}
          rowActions={songActions?.bindRow ?? null}
          onPlay={(row) => playTrack(row.source as RecentTrack)}
          {onOpenArtist}
          {onOpenAlbum}
        />
      </EditorialTrackSurface>
    {:else if error}
      <ErrorBlock message={error} onRetry={load} />
    {:else}
      <PageState icon="clock" message="还没有播放记录" detail="去首页听听歌吧" />
    {/if}
    {#if error && recentTracks.length > 0}
      <ErrorBlock compact message={error} onRetry={load} retrying={recentLoading} />
    {/if}
  </div>

  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn: RowBinder) => { songActions = { bindRow: fn } }} />
</EditorialPage>
