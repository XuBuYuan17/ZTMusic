<script module lang="ts">
  import type { SongId } from '../../types/music.ts'
  import type { ExploreData } from '../../services/explore.ts'
  import type { NormalizedAlbum, NormalizedPlaylist, NormalizedSong, HomepageBlock } from '../../utils/normalize.ts'

  interface Toplist { id: SongId; name?: unknown; coverImgUrl?: string; updateFrequency?: string }

  let exploreSnapshot: ExploreData | null = null
  let exploreSnapshotAt = 0
  let exploreSnapshotOwner: unknown = null
  let exploreSnapshotScope = ''
  let toplistsSnapshot: Toplist[] = []
  let toplistsSnapshotAt = 0
  let toplistsSnapshotBase = ''
  const SNAPSHOT_TTL = 5 * 60 * 1000
</script>

<script lang="ts">
  import { untrack } from 'svelte'
  import { auth } from '../../stores/auth.svelte.ts'
  import { router } from '../../stores/router.svelte.ts'
  import { player } from '../../stores/player.svelte.ts'
  import DiscoveryPlaylists from '../../components/DiscoveryPlaylists.svelte'
  import type { DiscoveryPlaylistKey } from '../../app/discovery-playlists.ts'
  import SongListActions from '../../components/SongListActions.svelte'
  import { preloadCover } from '../../utils/image.ts'
  import ErrorBlock from '../../components/ui/ErrorBlock.svelte'
  import { ncm } from '../../api/client.ts'
  import { apiSession } from '../../api/session.ts'
  import { readPageSnapshot, savePageSnapshot } from '../../utils/storage.ts'
  import { loadCachedExploreData as fetchExploreData } from '../../services/explore.ts'
  import { loadToplistsData } from '../../services/home.ts'
  import FeaturedContent from '../../components/FeaturedContent.svelte'
  import NewSongsModule from '../../components/NewSongsModule.svelte'
  import NewAlbumsModule from '../../components/NewAlbumsModule.svelte'
  import RecommendedPlaylistsModule from '../../components/RecommendedPlaylistsModule.svelte'
  import ToplistsModule from '../../components/ToplistsModule.svelte'
  import { queuePlaylist } from '../../components/PlaylistActionSheet.svelte'

  interface TrackArtist { id?: SongId; name: string }
  interface CoverCard { id: SongId; name?: unknown; picUrl?: string; copywriter?: string; trackCount?: number }
  interface SongCard { id: SongId; name?: unknown; picUrl?: string; ar?: TrackArtist[]; artists?: TrackArtist[] }
  interface FeaturedItem {
    title: string
    pic?: string
    meta?: string
    action: string
    open: () => void
  }
  let {
    mobile = false,
    active = true,
    onOpenRecommendation,
    onPlayRecommendation,
    onOpenLogin,
    onOpenQuickMenu,
    onBannerClick,
    onOpenPlaylist,
    onOpenAlbum,
    onPlaySong,
    onOpenArtist,
  }: {
    mobile?: boolean
    active?: boolean
    onOpenRecommendation?: (key: DiscoveryPlaylistKey) => void
    onPlayRecommendation?: (key: DiscoveryPlaylistKey) => boolean | void | Promise<boolean | void>
    onOpenLogin?: () => void
    onOpenQuickMenu?: () => void
    onBannerClick?: (banner: ExploreData['banners'][number]) => void
    onOpenPlaylist?: (id: unknown, push?: boolean, preview?: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onPlaySong?: (track: unknown) => void
    onOpenArtist?: (id: SongId) => void
  } = $props()

  const initialOwner = auth.isLoggedIn && auth.cookieOk ? auth.user : null
  const initialScope = exploreScope(initialOwner)
  const initialExplore = exploreSnapshotOwner === initialOwner && exploreSnapshotScope === initialScope && Date.now() - exploreSnapshotAt < SNAPSHOT_TTL
    ? exploreSnapshot : readExploreSnapshot(initialScope)
  const initialToplists = readPageSnapshot<Toplist[]>('startup-toplists-v1', apiSession.getBase())
  const toplistsAreFresh = toplistsSnapshotBase === apiSession.getBase() && toplistsSnapshot.length > 0 && Date.now() - toplistsSnapshotAt < SNAPSHOT_TTL

  let exploreLoading = $state(!initialExplore)
  let exploreBanners = $state<ExploreData['banners']>(initialExplore?.banners ?? [])
  let explorePersonalized = $state<NormalizedPlaylist[]>(initialExplore?.personalized ?? [])
  let exploreTopPlaylists = $state<NormalizedPlaylist[]>(initialExplore?.topPlaylists ?? [])
  let exploreRecommendSongs = $state<NormalizedSong[]>(initialExplore?.recommendSongs ?? [])
  let exploreNewAlbums = $state<NormalizedAlbum[]>(initialExplore?.newAlbums ?? [])
  let exploreBlocks = $state<HomepageBlock[]>(initialExplore?.blocks ?? [])
  let toplists = $state<Toplist[]>(toplistsAreFresh ? toplistsSnapshot : Array.isArray(initialToplists) ? initialToplists : [])
  let toplistsLoading = $state(false)
  let toplistsLoaded = $state(toplistsAreFresh)
  let toplistsError = $state('')
  let error = $state('')
  let bindSongRow = $state<((track: unknown) => { oncontextmenu: (event: MouseEvent) => void }) | null>(null)
  let requestId = 0
  let displayedScope = initialScope

  function exploreScope(owner: typeof initialOwner): string {
    return JSON.stringify([apiSession.getBase(), owner?.userId == null ? null : String(owner.userId)])
  }

  function readExploreSnapshot(scope: string): ExploreData | null {
    const data = readPageSnapshot<ExploreData>('startup-explore-v1', scope)
    return data && [data.banners, data.personalized, data.topPlaylists, data.recommendSongs, data.newAlbums, data.blocks].every(Array.isArray) ? data : null
  }

  function showExplore(data: ExploreData | null): void {
    exploreBanners = data?.banners ?? []
    explorePersonalized = data?.personalized ?? []
    exploreTopPlaylists = data?.topPlaylists ?? []
    exploreRecommendSongs = data?.recommendSongs ?? []
    exploreNewAlbums = data?.newAlbums ?? []
    exploreBlocks = data?.blocks ?? []
  }

  function errorMessage(e: unknown): string {
    return (e as { message?: string } | null | undefined)?.message || '加载失败'
  }

  async function loadExplore(refresh = false): Promise<void> {
    const owner = auth.isLoggedIn && auth.cookieOk ? auth.user : null
    const scope = exploreScope(owner)
    const sessionVersion = apiSession.getVersion()
    const rid = ++requestId
    if (displayedScope !== scope) {
      displayedScope = scope
      showExplore(readExploreSnapshot(scope))
    }
    exploreLoading = true; error = ''
    try {
      const d = await fetchExploreData(ncm, owner, refresh)
      if (rid !== requestId || sessionVersion !== apiSession.getVersion() || owner !== (auth.isLoggedIn && auth.cookieOk ? auth.user : null)) return
      if (![d.banners, d.personalized, d.topPlaylists, d.recommendSongs, d.newAlbums, d.blocks].some(items => items.length)) {
        error = '发现页加载失败'
        return
      }
      exploreSnapshot = d; exploreSnapshotOwner = owner; exploreSnapshotAt = Date.now(); exploreSnapshotScope = scope
      showExplore(d)
      if (owner?.userId || !apiSession.getCookie()) savePageSnapshot('startup-explore-v1', scope, d)
    } catch (e) { if (rid === requestId) error = errorMessage(e) }
    finally { if (rid === requestId) exploreLoading = false }
  }

  async function loadToplists(): Promise<void> {
    // 失败只记在榜单自己的状态里：榜单挂了不该让整页显示错误块
    toplistsError = ''
    toplistsLoading = toplists.length === 0
    const base = apiSession.getBase()
    try {
      const lists = await loadToplistsData(ncm) as unknown as Toplist[]
      if (base !== apiSession.getBase() || !lists.length) return
      toplists = lists; toplistsSnapshot = lists; toplistsSnapshotAt = Date.now(); toplistsSnapshotBase = base
      savePageSnapshot('startup-toplists-v1', base, lists)
    }
    catch (e) { toplistsError = errorMessage(e) }
    finally { toplistsLoading = false; toplistsLoaded = true }
  }

  $effect(() => {
    auth.user; auth.cookieOk; auth.isLoggedIn
    if (active) untrack(() => { void loadExplore(); router.prefetchRecommendations() })
  })
  // 榜单是业务能力，不随布局开关：窄屏同样加载（/toplist 有 60 分钟缓存）
  $effect(() => { if (!toplistsLoaded && !toplistsLoading) loadToplists() })

  const playlistBlocks = $derived(exploreBlocks.filter(block => block.kind === 'playlist'))
  const songBlocks = $derived(exploreBlocks.filter(block => block.kind === 'song'))
  const primaryPlaylists = $derived.by(() => {
    const items = (playlistBlocks[0]?.items?.length ? playlistBlocks[0].items : [...explorePersonalized, ...exploreTopPlaylists]) as unknown as CoverCard[]
    const seen = new Set<SongId>()
    return items.filter(item => !seen.has(item.id) && !!seen.add(item.id))
  })
  const secondaryPlaylistBlock = $derived(playlistBlocks[1])
  const secondaryPlaylists = $derived<CoverCard[]>(
    secondaryPlaylistBlock ? secondaryPlaylistBlock.items as unknown as CoverCard[] : []
  )
  const playlistTabs = $derived.by(() => {
    const tabs = []
    if (secondaryPlaylistBlock || secondaryPlaylists.length) {
      tabs.push({ key: 'secondary', title: secondaryPlaylistBlock?.title || '雷达歌单', playlists: secondaryPlaylists })
    }
    tabs.push({ key: 'primary', title: playlistBlocks[0]?.title || '推荐歌单', playlists: primaryPlaylists })
    return tabs
  })
  const primarySongBlock = $derived(songBlocks[0])
  $effect(() => {
    if (!active) return
    const playlists = [...primaryPlaylists, ...secondaryPlaylists]
    router.prefetchPlaylists(playlists.map(playlist => playlist.id))
    for (const playlist of playlists.slice(0, 6)) void preloadCover(playlist.picUrl, 360)
  })
  const songPanelTitle = $derived(primarySongBlock?.title || '新歌精选')

  // 加载生命周期：初载（无内容）→ 缓存（有内容）→ 后台刷新（有内容且在请求）→ 失败（有内容则降级为提示）
  const hasContent = $derived(Boolean(exploreBanners.length || explorePersonalized.length || exploreTopPlaylists.length || exploreRecommendSongs.length || exploreNewAlbums.length || exploreBlocks.length))
  const phase = $derived.by(() => {
    if (!hasContent) return error ? 'failed' : 'initial'
    if (exploreLoading) return 'refreshing'
    return error ? 'stale' : 'cached'
  })
  const songs = $derived<SongCard[]>((
    primarySongBlock?.items?.length ? primarySongBlock.items : exploreRecommendSongs
  ) as unknown as SongCard[])

  const spotlight = $derived.by(() => {
    const items: FeaturedItem[] = []
    const playlist = primaryPlaylists.find(item => item.id && item.name && item.picUrl)
    const song = songs.find(item => item.id && item.name && item.picUrl)
    const album = exploreNewAlbums.find(item => item.id && item.name && item.picUrl)
    if (song) items.push({
      title: String(song.name), pic: song.picUrl,
      meta: (Array.isArray(song.ar) ? song.ar : Array.isArray(song.artists) ? song.artists : []).map(artist => artist?.name).filter(Boolean).join(' / '),
      action: '立即聆听', open: () => onPlaySong?.(song),
    })
    if (playlist) items.push({
      title: String(playlist.name), pic: playlist.picUrl, meta: playlist.copywriter && playlist.copywriter !== '歌单' ? playlist.copywriter : '推荐歌单',
      action: '立即聆听', open: () => onOpenPlaylist?.(playlist.id, true, playlist),
    })
    if (album) items.push({
      title: String(album.name), pic: album.picUrl, meta: album.artistName,
      action: '立即聆听', open: () => onOpenAlbum?.(album.id),
    })
    for (const banner of (mobile ? exploreBanners : exploreBanners.slice(0, 4))) {
      items.push({ title: banner.title || '音乐动态', pic: banner.pic, action: '立即聆听', open: () => onBannerClick?.(banner) })
    }
    return items
  })
</script>

<div class="music-discovery">
  <header class="music-discovery-header">
    <div class="discover-masthead"><h1>{#if mobile}<button class="page-title-trigger" type="button" aria-label="发现，打开快捷菜单" onclick={() => onOpenQuickMenu?.()}>发现</button>{:else}发现{/if}</h1>{#if !mobile}<span>聆听手记</span>{/if}</div>
  </header>

  {#if phase === 'failed'}
    <ErrorBlock message={error} onRetry={() => loadExplore(true)} />
  {:else if phase === 'stale'}
    <div class="explore-stale" role="status">
      <p>刷新失败，先显示上次的内容</p>
      <button type="button" onclick={() => loadExplore(true)}>重试</button>
    </div>
  {/if}

  {#if !mobile}
    <FeaturedContent items={spotlight} loading={exploreLoading} {active} onSelect={(item) => item.open()} />
  {/if}
  <DiscoveryPlaylists {mobile} {onOpenRecommendation} {onPlayRecommendation} {onOpenLogin} />
  <NewSongsModule {mobile} title={songPanelTitle} songs={songs} loading={exploreLoading}
    onPlaySong={(song) => onPlaySong?.(song)}
    onPlayAll={(list) => { if (list.length) player.playQueue(list as never, 0) }}
    onRefresh={() => loadExplore(true)}
    bindSongRow={bindSongRow ?? undefined}
    onOpenArtist={(id) => onOpenArtist?.(id as SongId)} />
  <RecommendedPlaylistsModule {mobile} limit={6} label="精选歌单" tabs={playlistTabs} loading={exploreLoading}
    onOpenPlaylist={(playlist) => onOpenPlaylist?.(playlist.id as SongId, true, playlist)}
    onPlayPlaylist={(playlist) => { void queuePlaylist(playlist.id, 'play') }} />
  <NewAlbumsModule {mobile} albums={exploreNewAlbums} loading={exploreLoading} onOpenAlbum={(id) => onOpenAlbum?.(id)} />
  <ToplistsModule {mobile} limit={6} toplists={toplists} loading={toplistsLoading} error={toplistsError} onOpenPlaylist={(chart) => onOpenPlaylist?.(chart.id, true, chart)} onRetry={loadToplists} />
</div>

<SongListActions onBindRow={(bind) => { bindSongRow = bind }} onOpenArtist={(id) => { if (typeof id === 'string' || typeof id === 'number') onOpenArtist?.(id) }} onOpenAlbum={onOpenAlbum} />

<style>
  /* 有内容但刷新失败：只提示，不盖住已有内容 */
  .explore-stale { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 10px 14px; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-surface); color: var(--text-secondary); font-size: 12px; }
  .explore-stale p { margin: 0; }
  .explore-stale button { min-height: 32px; padding: 0 14px; border-radius: var(--radius-lg); background: var(--accent-bg); color: var(--accent); font-size: 12px; font-weight: 700; }
</style>
