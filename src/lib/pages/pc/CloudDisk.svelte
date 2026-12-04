<script module lang="ts">
  let cloudSnapshot: { userId: unknown; tracks: unknown[] } | null = null
</script>

<script lang="ts">
  import type { SongId } from '../../types/music.ts'
  import type { CompactTrackInput } from '../../player/queue.ts'
  import { auth } from '../../stores/auth.svelte.ts'
  import { player } from '../../stores/player.svelte.ts'
  import { ncm } from '../../api/client.ts'
  import { cloudHasMore, cloudTracks, type CloudDiskTrack } from '../../services/cloud-disk.ts'
  import SongList from '../../components/SongList.svelte'
  import SongListActions from '../../components/SongListActions.svelte'
  import { toSongRows } from '../../components/song-row.ts'
  import { getScrollViewport, restoreScrollTop, trackScrollTop } from '../../app/scroll-viewport.ts'
  import ErrorBlock from '../../components/ui/ErrorBlock.svelte'

  const PAGE_SIZE = 200

  let { onOpenArtist, onOpenAlbum }: {
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
  } = $props()

  let tracks = $state<CloudDiskTrack[]>((cloudSnapshot && cloudSnapshot.userId === auth.user?.userId ? cloudSnapshot.tracks : []) as CloudDiskTrack[])
  let loading = $state(false)
  let loadingMore = $state(false)
  let hasMore = $state(false)
  let error = $state('')
  let songActions = $state<{ bindRow: (track: unknown) => { oncontextmenu: (event: MouseEvent) => void } } | null>(null)
  let request = 0

  async function load(reset = true): Promise<void> {
    if (!reset && (loadingMore || !hasMore)) return
    const rid = ++request
    if (reset) { loading = true; error = '' } else loadingMore = true
    try {
      const payload = await ncm.userCloud(PAGE_SIZE, reset ? 0 : tracks.length)
      if (rid !== request) return
      const page = cloudTracks(payload)
      tracks = reset ? page : [...tracks, ...page]
      cloudSnapshot = { userId: auth.user?.userId, tracks: [...tracks] }
      hasMore = cloudHasMore(payload, page.length, PAGE_SIZE)
    } catch (e) {
      if (rid === request) error = (e as { message?: string } | null | undefined)?.message || '读取云盘失败'
    } finally {
      if (rid === request) { loading = false; loadingMore = false }
    }
  }

  function playTrack(track: CloudDiskTrack): void {
    const index = tracks.findIndex(item => item.id === track.id)
    if (index >= 0) player.playQueue(tracks as unknown as CompactTrackInput[], index)
    else player.playTrack(track as unknown as CompactTrackInput, 0)
  }
  function playAll(): void { if (tracks.length) player.playQueue(tracks as unknown as CompactTrackInput[], 0) }

  $effect(() => {
    if (!cloudSnapshot || cloudSnapshot.userId !== auth.user?.userId) void load()
  })

  const scrollViewport = getScrollViewport()
  $effect(() => {
    const cancelRestore = restoreScrollTop('cloud', scrollViewport)
    const stopTracking = trackScrollTop('cloud', scrollViewport)
    return () => { cancelRestore(); stopTracking() }
  })

  const rows = $derived(toSongRows(tracks))
</script>

<div class="cloud-page fade-in">
  <div class="page-header">
    <h1>网易云云盘</h1>
    <div class="subtitle">共 {tracks.length} 首歌曲{#if hasMore} · 还有更多{/if}</div>
  </div>
  {#if !auth.isLoggedIn}
    <div class="empty-state"><p>登录网易云后即可查看云盘歌曲</p></div>
  {:else if loading && tracks.length === 0}
    <SongList skeleton rows={[]} skeletonLabel="加载云盘" />
  {:else if tracks.length > 0}
    <div class="recent-actions">
      <button class="play-all-btn" onclick={playAll}>
        <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor"><path d="M8 5v14l11-7z"/></svg>
        播放全部
      </button>
    </div>
    <SongList
      {rows}
      currentId={player.id}
      rowActions={songActions?.bindRow ?? null}
      onPlay={(row) => playTrack(row.source as CloudDiskTrack)}
      showFooter
      {hasMore}
      {loadingMore}
      error={error}
      onLoadMore={() => void load(false)}
      {onOpenArtist}
      {onOpenAlbum}
    />
  {:else}
    <div class="empty-state">
      <div class="large-icon">
        <svg viewBox="0 0 24 24" width="48" height="48" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"><path d="M6 18a4 4 0 0 1 .6-8A5.5 5.5 0 0 1 17 9.6 3.7 3.7 0 0 1 17.4 18z"/></svg>
      </div>
      <p>云盘里还没有歌曲</p>
      <p style="font-size:13px;color:var(--text-tertiary);margin-top:4px;">在网易云客户端上传音乐后会出现在这里</p>
    </div>
  {/if}
  {#if error && tracks.length > 0}
    <ErrorBlock message={error} onRetry={() => void load()} />
  {/if}

  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn: (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }) => { songActions = { bindRow: fn } }} />
</div>
