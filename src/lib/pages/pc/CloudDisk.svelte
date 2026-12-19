<script module lang="ts">
  let cloudSnapshot: { userId: unknown; tracks: unknown[]; hasMore: boolean } | null = null
</script>

<script lang="ts">
  import { untrack } from 'svelte'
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
  import PageState from '../../components/ui/PageState.svelte'
  import Icon from '../../components/ui/Icon.svelte'
  import EditorialPage from '../../components/EditorialPage.svelte'
  import EditorialCollectionHero from '../../components/EditorialCollectionHero.svelte'
  import EditorialTrackSurface from '../../components/EditorialTrackSurface.svelte'

  const PAGE_SIZE = 200

  let { onOpenArtist, onOpenAlbum, onBack, mobile = false }: {
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onBack?: () => void
    mobile?: boolean
  } = $props()

  const initial = cloudSnapshot?.userId === auth.user?.userId ? cloudSnapshot : null
  let tracks = $state<CloudDiskTrack[]>((initial?.tracks ?? []) as CloudDiskTrack[])
  let loading = $state(auth.isLoggedIn && !initial)
  let loadingMore = $state(false)
  let hasMore = $state(initial?.hasMore ?? false)
  let error = $state('')
  let pagingError = $state('')
  let owner = auth.user?.userId
  let songActions = $state<{ bindRow: (track: unknown) => { oncontextmenu: (event: MouseEvent) => void } } | null>(null)
  let request = 0

  async function load(reset = true): Promise<void> {
    const uid = auth.user?.userId
    if (!auth.isLoggedIn || !uid || (!reset && (loading || loadingMore || !hasMore))) return
    const rid = ++request
    const current = () => rid === request && auth.isLoggedIn && auth.user?.userId === uid
    if (reset) { loading = true; loadingMore = false; error = ''; pagingError = '' }
    else { loadingMore = true; pagingError = '' }
    try {
      const payload = await ncm.userCloud(PAGE_SIZE, reset ? 0 : tracks.length)
      if (!current()) return
      const page = cloudTracks(payload)
      tracks = reset ? page : [...tracks, ...page]
      hasMore = cloudHasMore(payload, page.length, PAGE_SIZE)
      cloudSnapshot = { userId: uid, tracks: [...tracks], hasMore }
    } catch (e) {
      if (current()) {
        const message = (e as { message?: string } | null | undefined)?.message || '读取云盘失败'
        if (reset) error = message
        else pagingError = message
      }
    } finally {
      if (current()) { loading = false; loadingMore = false }
    }
  }

  function playTrack(track: CloudDiskTrack): void {
    const index = tracks.findIndex(item => item.id === track.id)
    if (index >= 0) player.playQueue(tracks as unknown as CompactTrackInput[], index)
    else player.playTrack(track as unknown as CompactTrackInput, 0)
  }
  function playAll(): void { if (tracks.length) player.playQueue(tracks as unknown as CompactTrackInput[], 0) }

  $effect(() => {
    const uid = auth.user?.userId
    const loggedIn = auth.isLoggedIn
    untrack(() => {
      if (uid !== owner || !loggedIn) {
        owner = uid; tracks = []; hasMore = false; error = ''; pagingError = ''
      }
      if (!loggedIn || !uid) { loading = false; loadingMore = false; return }
      if (cloudSnapshot && cloudSnapshot.userId === uid) {
        tracks = cloudSnapshot.tracks as CloudDiskTrack[]; hasMore = cloudSnapshot.hasMore; loading = false; loadingMore = false
      } else void load()
    })
    return () => { request++ }
  })

  const scrollViewport = getScrollViewport()
  $effect(() => {
    const cancelRestore = restoreScrollTop('cloud', scrollViewport)
    const stopTracking = trackScrollTop('cloud', scrollViewport)
    return () => { cancelRestore(); stopTracking() }
  })

  const rows = $derived(toSongRows(tracks))
</script>

{#snippet heroActions()}
  {#if tracks.length}
    <button class="editorial-play cloud-hero__play" type="button" onclick={playAll}>
      <Icon name="play" size={16} fill="currentColor" />
      <span>播放全部</span>
    </button>
  {/if}
{/snippet}

<EditorialPage className="cloud-page fade-in" {mobile}>
  <EditorialCollectionHero
    title="网易云云盘"
    kicker="NETEASE CLOUD"
    statusLabel="我的上传"
    count={tracks.length}
    posterSource={rows[0]?.cover ?? ''}
    fallbackIcon="cloud"
    tone="cloud"
    metaText={loading && !tracks.length ? '正在读取云盘…' : tracks.length ? `共 ${tracks.length} 首歌曲${hasMore ? ' · 还有更多' : ''}` : error ? '读取云盘失败' : '还没有上传的音乐'}
    actions={heroActions}
    {onBack}
    compact={mobile}
  />

  <div class="editorial-tracks">
    {#if !auth.isLoggedIn}
      <PageState icon="cloud" message="登录网易云后即可查看云盘歌曲" />
    {:else if loading && tracks.length === 0}
      <EditorialTrackSurface>
        <SongList skeleton rows={[]} skeletonLabel="加载云盘" />
      </EditorialTrackSurface>
    {:else if tracks.length > 0}
      <EditorialTrackSurface>
        <SongList
          {rows}
          currentId={player.id} currentTrack={player.currentTrack} playing={player.playing}
          rowActions={songActions?.bindRow ?? null}
          onPlay={(row) => playTrack(row.source as CloudDiskTrack)}
          showFooter
          hasMore={hasMore && !error && !loading}
          {loadingMore}
          error={pagingError}
          onLoadMore={() => void load(false)}
          {onOpenArtist}
          {onOpenAlbum}
        />
      </EditorialTrackSurface>
    {:else if error}
      <ErrorBlock message={error} onRetry={() => void load()} />
    {:else}
      <PageState icon="cloud" message="云盘里还没有歌曲" detail="在网易云客户端上传音乐后会出现在这里" />
    {/if}
    {#if error && tracks.length > 0}
      <ErrorBlock compact message={error} onRetry={() => void load()} retrying={loading} />
    {/if}
  </div>

  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn: (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }) => { songActions = { bindRow: fn } }} />
</EditorialPage>
