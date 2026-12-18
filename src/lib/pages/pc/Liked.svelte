<script module lang="ts">
  let likedSnapshot: { userId: unknown; songs: unknown[] } | null = null
</script>

<script lang="ts">
  import { untrack } from 'svelte'
  import type { SongId } from '../../types/music.ts'
  import type { NormalizedSong } from '../../utils/normalize.ts'
  import type { CompactTrackInput } from '../../player/queue.ts'
  import { auth } from '../../stores/auth.svelte.ts'
  import { ncm } from '../../api/client.ts'
  import { musicService } from '../../music/service.ts'
  import { player } from '../../stores/player.svelte.ts'
  import { formatDuration } from '../../format.ts'
  import { coverUrl } from '../../utils/image.ts'
  import { normalizeSong } from '../../utils/normalize.ts'
  import PageState from '../../components/ui/PageState.svelte'
  import ErrorBlock from '../../components/ui/ErrorBlock.svelte'
  import SongListActions from '../../components/SongListActions.svelte'
  import SongList from '../../components/SongList.svelte'
  import { toSongRows } from '../../components/song-row.ts'
  import { LIKE_CHANGE } from '../../services/likes.ts'
  import Icon from '../../components/ui/Icon.svelte'
  import EditorialPage from '../../components/EditorialPage.svelte'
  import EditorialCollectionHero from '../../components/EditorialCollectionHero.svelte'
  import EditorialTrackSurface from '../../components/EditorialTrackSurface.svelte'

  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }

  interface RefArtist { id?: SongId; name?: unknown }

  let {
    onOpenArtist,
    onOpenAlbum,
    onOpenLogin,
    onBack,
    mobile = false,
  }: {
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onOpenLogin?: () => void
    onBack?: () => void
    mobile?: boolean
  } = $props()

  const initial = likedSnapshot?.userId === auth.user?.userId ? likedSnapshot : null
  let songs = $state<NormalizedSong[]>((initial?.songs as NormalizedSong[] | undefined) ?? [])
  let loading = $state(!initial)
  let error = $state('')
  let songActions = $state<{ bindRow: RowBinder } | null>(null)
  let request = 0
  let owner = auth.user?.userId

  function rec(v: unknown): Record<string, unknown> | null {
    return typeof v === 'object' && v !== null && !Array.isArray(v) ? v as Record<string, unknown> : null
  }

  async function loadLiked(): Promise<void> {
    const uid = auth.user?.userId
    if (!auth.isLoggedIn || !uid) return
    const rid = ++request
    const current = () => rid === request && auth.isLoggedIn && auth.user?.userId === uid
    loading = true
    error = ''
    try {
      const res = await ncm.likelist(uid)
      const r = rec(res)
      const rawIds = r?.ids || rec(r?.data)?.ids || []
      const ids: unknown[] = Array.isArray(rawIds) ? rawIds : []
      if (!current()) return
      const next = ids.length ? (await musicService.getTracks(ids as SongId[])).map(normalizeSong).filter((s): s is NormalizedSong => s !== null) : []
      if (!current()) return
      songs = next
      likedSnapshot = { userId: uid, songs: [...songs] }
    } catch (e) {
      if (current()) { error = '加载失败'; console.error(e) }
    } finally {
      if (current()) loading = false
    }
  }

  function playAll(): void {
    if (songs.length) player.playQueue(songs as unknown as CompactTrackInput[], 0)
  }

  function playTrack(track: NormalizedSong): void {
    const idx = songs.findIndex(t => t.id === track.id)
    if (idx >= 0) player.playQueue(songs as unknown as CompactTrackInput[], idx)
    else player.playTrack(track as unknown as CompactTrackInput, 0)
  }

  function artistsOf(track: NormalizedSong): RefArtist[] {
    const list = track.ar || track.artists || []
    return Array.isArray(list) ? list as RefArtist[] : []
  }

  const rows = $derived(toSongRows(songs))

  $effect(() => {
    const uid = auth.user?.userId
    const loggedIn = auth.isLoggedIn
    untrack(() => {
      if (uid !== owner || !loggedIn) { owner = uid; songs = []; error = '' }
      if (loggedIn) void loadLiked()
      else loading = false
    })
    return () => { request++ }
  })

  // 菜单里取消喜欢后刷新列表与计数；请求失败不会触发事件，行保持原样
  $effect(() => {
    const refresh = () => void loadLiked()
    window.addEventListener(LIKE_CHANGE, refresh)
    return () => window.removeEventListener(LIKE_CHANGE, refresh)
  })
</script>

{#snippet heroMeta()}
  <span>你收藏的歌曲都会保存在这里</span>
  <span aria-hidden="true">·</span>
  <span>哲听 · {songs.length} 首歌曲</span>
{/snippet}

{#snippet heroActions()}
  {#if songs.length > 0}
    <button class="editorial-play liked-hero-play" type="button" onclick={playAll}>
      <Icon name="play" size={16} fill="currentColor" />
      <span>播放</span>
    </button>
  {/if}
{/snippet}

<EditorialPage className="liked-page fade-in" {mobile}>
  <EditorialCollectionHero
    title="我喜欢的音乐"
    kicker="FAVORITES"
    statusLabel="资料库 · 歌单"
    count={songs.length}
    posterSource={rows[0]?.cover ?? ''}
    fallbackIcon="heart-filled"
    tone="liked"
    meta={heroMeta}
    actions={heroActions}
    {onBack}
    compact={mobile}
  />

  <div class="editorial-tracks">
    {#if !auth.isLoggedIn}
      <PageState icon="heart" message="登录网易云后即可查看喜欢的歌曲" />
    {:else if loading && !songs.length}
      <EditorialTrackSurface>
        <SongList skeleton rows={[]} skeletonLabel="加载喜欢的歌曲" />
      </EditorialTrackSurface>
    {:else if error && !songs.length}
      <ErrorBlock message={error} onRetry={loadLiked} />
    {:else if songs.length === 0}
      <PageState icon="heart" message="还没有喜欢的歌曲" detail="在播放时点击喜欢按钮添加" />
    {:else}
      <EditorialTrackSurface>
        <SongList
          {rows}
          currentId={player.id} currentTrack={player.currentTrack} playing={player.playing}
          rowActions={songActions?.bindRow ?? null}
          emptyText="还没有喜欢的歌曲"
          onPlay={(row) => playTrack(row.source as NormalizedSong)}
          {onOpenArtist}
          {onOpenAlbum}
        />
      </EditorialTrackSurface>
    {/if}
    {#if error && songs.length > 0}<ErrorBlock compact message={error} onRetry={loadLiked} retrying={loading} />{/if}
  </div>

  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn: RowBinder) => { songActions = { bindRow: fn } }} />
</EditorialPage>
