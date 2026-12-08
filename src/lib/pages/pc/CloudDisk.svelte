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

  const PAGE_SIZE = 200

  let { onOpenArtist, onOpenAlbum }: {
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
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

<div class="cloud-page fade-in">
  <header class="cloud-hero">
    <span class="cloud-hero__mark" aria-hidden="true"><Icon name="cloud" size={26} /></span>
    <div class="cloud-hero__copy">
      <p class="cloud-hero__kicker">我的上传</p>
      <h1>网易云云盘</h1>
      <p class="cloud-hero__meta">{loading && !tracks.length ? '正在读取云盘…' : tracks.length ? `共 ${tracks.length} 首歌曲${hasMore ? ' · 还有更多' : ''}` : error ? '读取云盘失败' : '还没有上传的音乐'}</p>
    </div>
    {#if tracks.length}
      <button class="cloud-hero__play" type="button" onclick={playAll}>
        <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor" aria-hidden="true"><path d="M8 5v14l11-7z"/></svg>
        播放全部
      </button>
    {/if}
  </header>
  {#if !auth.isLoggedIn}
    <PageState icon="cloud" message="登录网易云后即可查看云盘歌曲" />
  {:else if loading && tracks.length === 0}
    <div class="cloud-list playlist-track-surface">
      <SongList skeleton rows={[]} skeletonLabel="加载云盘" />
    </div>
  {:else if tracks.length > 0}
    <div class="cloud-list playlist-track-surface">
      <SongList
        variant="rows"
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
    </div>
  {:else if error}
    <ErrorBlock message={error} onRetry={() => void load()} />
  {:else}
    <PageState icon="cloud" message="云盘里还没有歌曲" detail="在网易云客户端上传音乐后会出现在这里" />
  {/if}
  {#if error && tracks.length > 0}
    <ErrorBlock compact message={error} onRetry={() => void load()} retrying={loading} />
  {/if}

  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn: (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }) => { songActions = { bindRow: fn } }} />
</div>

<style>
  .cloud-page { display: grid; gap: 18px; }

  /* 云盘自己的头图：不铺专辑封面，用一块带主题色晕染的「云」面板，和歌单页的封面大图区分开 */
  .cloud-hero {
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
    overflow: hidden;
  }

  .cloud-hero__mark {
    flex: none;
    display: grid;
    place-items: center;
    width: 56px;
    height: 56px;
    border-radius: var(--radius-lg);
    background: color-mix(in srgb, var(--accent) 12%, var(--bg-surface));
    color: var(--accent);
  }

  .cloud-hero__copy { flex: 1; min-width: 0; display: grid; gap: 2px; }
  .cloud-hero__kicker { margin: 0; color: var(--text-tertiary); font-size: 12px; letter-spacing: .08em; }
  .cloud-hero h1 { margin: 0; font-size: 26px; font-weight: 700; line-height: 1.2; letter-spacing: -.02em; }
  .cloud-hero__meta { margin: 2px 0 0; overflow: hidden; color: var(--text-secondary); font-size: 13px; white-space: nowrap; text-overflow: ellipsis; }

  .cloud-hero__play {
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
  .cloud-hero__play:hover { filter: brightness(1.06); }
  .cloud-hero__play:active { scale: .97; }

  /* 云盘列表：桌面也用手机端那种卡片行，外面套一层圆角容器 */
  .cloud-list { border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-surface); overflow: hidden; }

  :global(html.mobile-runtime) .cloud-hero { gap: 14px; padding: 16px; border-radius: var(--radius-lg); }
  :global(html.mobile-runtime) .cloud-hero__mark { width: 48px; height: 48px; border-radius: var(--radius-md); }
  :global(html.mobile-runtime) .cloud-hero h1 { font-size: 22px; }
  :global(html.mobile-runtime) .cloud-hero__play { min-height: 36px; padding: 0 14px; font-size: 13px; }
</style>
