<script lang="ts">
  import { tick } from 'svelte'
  import type { SongId } from '../types/music.ts'
  import { player } from '../stores/player.svelte.ts'
  import { auth } from '../stores/auth.svelte.ts'
  import { ncm } from '../api/client.ts'
  import { coverUrl } from '../utils/image.ts'
  import ArtistNames from './ArtistNames.svelte'
  import Icon from './ui/Icon.svelte'
  import { openArtistRef } from '../app/nav-refs.ts'

  type ContextPanel = 'songs' | 'playlists' | 'comments'

  interface TrackArtist { id?: SongId; name: string }

  interface NormalizedTrack {
    id: SongId
    name?: unknown
    ar: TrackArtist[]
    al: Record<string, unknown>
    dt: number
    picUrl: string
  }

  interface SongComment {
    commentId?: SongId
    user?: { nickname?: string | null; avatarUrl?: string | null } | null
    content?: string
    likedCount?: number
    timeStr?: string
  }

  interface SimilarPlaylist {
    id: SongId
    name?: string
    coverImgUrl?: string
    trackCount?: number
    creator?: { nickname?: string | null } | null
  }

  let { activePanel = null, onOpenArtist = openArtistRef }: {
    activePanel?: ContextPanel | null
    onOpenArtist?: (id: SongId) => void
  } = $props()

  let loading = $state(Boolean(player.id))
  let commentsLoading = $state(Boolean(player.id))
  let playlistsLoading = $state(Boolean(player.id))
  let extrasRequest = 0
  let songComments = $state<SongComment[]>([])
  let similarSongs = $state<NormalizedTrack[]>([])
  let similarPlaylists = $state<SimilarPlaylist[]>([])

  let commentDraft = $state('')
  let commentComposerOpen = $state(false)
  let commentInput = $state<HTMLTextAreaElement | null>(null)
  let commentSending = $state(false)
  let commentError = $state('')

  let selectedSimilarPlaylist = $state<SimilarPlaylist | null>(null)
  let selectedPlaylistTracks = $state<NormalizedTrack[]>([])
  let selectedPlaylistLoading = $state(false)
  let playlistRequest = 0

  function rec(value: unknown): Record<string, unknown> | null {
    return typeof value === 'object' && value !== null && !Array.isArray(value)
      ? value as Record<string, unknown>
      : null
  }
  function arr(value: unknown): unknown[] {
    return Array.isArray(value) ? value : []
  }

  function normalizeTrack(track: unknown): NormalizedTrack | null {
    if (!track) return null
    const t = track as {
      id?: SongId
      name?: unknown
      ar?: unknown
      artists?: unknown
      al?: { picUrl?: unknown } | null
      album?: { picUrl?: unknown } | null
      dt?: unknown
      duration?: unknown
      picUrl?: unknown
      coverImgUrl?: unknown
    }
    return {
      ...(track as Record<string, unknown>),
      id: t.id as SongId,
      name: t.name,
      ar: (t.ar || t.artists || []) as TrackArtist[],
      al: (t.al || t.album || {}) as Record<string, unknown>,
      dt: (t.dt || t.duration || 0) as number,
      picUrl: (t.al?.picUrl || t.album?.picUrl || t.picUrl || t.coverImgUrl || '') as string,
    }
  }

  async function fetchExtras(): Promise<void> {
    const id = player.id
    if (!id) return
    const request = ++extrasRequest
    loading = true; commentsLoading = true; playlistsLoading = true
    songComments = []; similarSongs = []; similarPlaylists = []
    const current = () => request === extrasRequest && player.id === id
    await Promise.all([
      ncm.commentMusic(id, 8).then(cr => {
        if (!current()) return
        const crRec = rec(cr)
        const hotComments = crRec?.hotComments
        songComments = ((Array.isArray(hotComments) && hotComments.length
          ? hotComments
          : crRec?.comments || []) as unknown[]).slice(0, 6) as unknown as SongComment[]
      }).catch(() => {}).finally(() => { if (current()) commentsLoading = false }),
      ncm.simiSong(id).then(sr => {
        if (!current()) return
        similarSongs = arr(rec(sr)?.songs)
          .map(normalizeTrack)
          .filter((t): t is NormalizedTrack => t !== null)
          .slice(0, 6)
      }).catch(() => {}),
      ncm.simiPlaylist(id).then(pr => {
        if (!current()) return
        similarPlaylists = arr(rec(pr)?.playlists).slice(0, 6) as unknown as SimilarPlaylist[]
      }).catch(() => {}).finally(() => { if (current()) playlistsLoading = false }),
    ])
    if (current()) loading = false
  }

  function playSimilarSong(track: NormalizedTrack): void {
    const idx = similarSongs.findIndex(t => t.id === track.id)
    if (idx >= 0) player.playQueue(similarSongs, idx)
    else player.playTrack(track, 0)
  }

  async function loadSimilarPlaylist(pl: SimilarPlaylist): Promise<void> {
    if (!pl?.id) return
    const request = ++playlistRequest
    selectedSimilarPlaylist = pl
    selectedPlaylistTracks = []
    selectedPlaylistLoading = true
    try {
      const resRec = rec(await ncm.playlistTracks(pl.id, 20))
      if (request !== playlistRequest) return
      const playlistRec = rec(resRec?.playlist)
      const tracks = (resRec?.songs || playlistRec?.tracks || []) as unknown[]
      selectedPlaylistTracks = tracks
        .map(normalizeTrack)
        .filter((t): t is NormalizedTrack => t !== null)
    } catch {
      if (request !== playlistRequest) return
      selectedPlaylistTracks = []
    }
    if (request === playlistRequest) selectedPlaylistLoading = false
  }

  function playSelectedPlaylistTrack(track: NormalizedTrack): void {
    const idx = selectedPlaylistTracks.findIndex(t => t.id === track.id)
    if (idx >= 0) player.playQueue(selectedPlaylistTracks, idx)
    else player.playTrack(track, 0)
  }

  function openArtist(id: SongId): void {
    if (id) onOpenArtist?.(id)
  }

  function formatCount(value?: number): string {
    if (!value) return ''
    if (value >= 10000) return `${(value / 10000).toFixed(value >= 100000 ? 0 : 1)}万`
    return String(value)
  }

  function commentInitial(comment: SongComment): string {
    return (comment.user?.nickname || '听众').trim().slice(0, 1) || '听'
  }

  async function openCommentComposer(): Promise<void> {
    commentComposerOpen = true
    await tick()
    commentInput?.focus({ preventScroll: true })
  }

  async function submitComment(): Promise<void> {
    const content = commentDraft.trim()
    const id = player.id
    if (!content || commentSending || !id) return
    commentSending = true
    commentError = ''
    try {
      const r = rec(await ncm.commentAdd(id, content))
      if (r && r.code !== 200) throw new Error((r.message || r.msg || '发表失败') as string)
      if (player.id !== id) return
      commentDraft = ''
      commentComposerOpen = false
      // 本地插到最前面而不是重拉：热评只取 6 条，刚发的评论不可能挤进热评榜，
      // 重拉会让用户以为没发出去。下次打开这个面板自然会重新拉
      songComments = [{
        commentId: `local-${Date.now()}`,
        user: { nickname: auth.user?.nickname || '我', avatarUrl: auth.user?.avatarUrl || '' },
        content,
        likedCount: 0,
        timeStr: '刚刚',
      }, ...songComments]
    } catch (e) {
      if (player.id === id) commentError = ((e as { message?: unknown } | null | undefined)?.message || '发表失败') as string
    } finally {
      commentSending = false
    }
  }

  // 输入法组字期间的 Enter 是「选中候选词」，不能当发送
  function handleCommentKeydown(event: KeyboardEvent): void {
    if (event.key === 'Enter' && !event.shiftKey && !event.isComposing) {
      event.preventDefault()
      void submitComment()
    }
  }

  // Fetch when track changes while the sheet is open
  $effect(() => {
    const id = player.id
    if (!id) {
      extrasRequest++; loading = false; commentsLoading = false; playlistsLoading = false
      songComments = []
      similarSongs = []
      similarPlaylists = []
      return
    }
    void fetchExtras()
    return () => { extrasRequest++ }
  })

  $effect(() => {
    if (activePanel !== 'playlists') {
      playlistRequest++
      selectedSimilarPlaylist = null
      selectedPlaylistTracks = []
      selectedPlaylistLoading = false
    }
  })
</script>

{#if activePanel === 'songs'}
  {#if similarSongs.length > 0}
    <div class="similar-song-list">
      {#each similarSongs as track (track.id)}
        {@const name = String(track.name || '未知歌曲')}
        <div class="similar-song-row">
          <span class="similar-song-cover" aria-hidden="true">
            {#if track.picUrl}
              <img src={coverUrl(track.picUrl, 96)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
            {:else}
              <Icon name="music-note" size={19} />
            {/if}
          </span>
          <div class="similar-song-copy">
            <strong>{name}</strong>
            <span class="similar-song-artists"><ArtistNames artists={track.ar || []} onOpenArtist={openArtist} /></span>
          </div>
          <button class="similar-song-play" type="button" aria-label={'播放 ' + name} onclick={() => playSimilarSong(track)}>
            <Icon name="play" size={17} />
          </button>
        </div>
      {/each}
    </div>
  {:else if loading}<div class="ly-context-empty" role="status">正在加载相似歌曲…</div>
  {:else}<div class="ly-context-empty">暂时没有找到相似歌曲</div>{/if}
{:else if activePanel === 'playlists'}
  {#if selectedSimilarPlaylist}
    <div class="ly-context-subhead">
      <button onclick={() => { playlistRequest++; selectedSimilarPlaylist = null; selectedPlaylistTracks = []; selectedPlaylistLoading = false }}>返回</button>
      <span>{selectedSimilarPlaylist.name}</span>
    </div>
    {#if selectedPlaylistLoading}<div class="ly-context-empty">正在载入歌单…</div>
    {:else if selectedPlaylistTracks.length > 0}<div class="ly-context-detail-list">
      {#each selectedPlaylistTracks as track, i (track.id)}
        <button class="ly-context-detail-row" onclick={() => playSelectedPlaylistTrack(track)}>
          <span class="ly-context-index">{String(i + 1).padStart(2, '0')}</span>
          <span class="ly-context-art">{#if track.picUrl}<img src={coverUrl(track.picUrl, 96)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />{:else}<span class="ly-context-cover-ph">♫</span>{/if}<span class="ly-context-play"><Icon name="play" size={12}/></span></span>
          <span class="ly-context-track-copy"><strong>{track.name}</strong><em><ArtistNames artists={track.ar || []} onOpenArtist={openArtist}/></em></span>
          <span class="ly-context-row-action"><Icon name="play" size={13}/></span>
        </button>
      {/each}
    </div>
    {:else}<div class="ly-context-empty">这个歌单暂时没有可预览的歌曲</div>{/if}
  {:else if playlistsLoading}<div class="ly-context-empty" role="status">正在加载相似歌单…</div>
  {:else if similarPlaylists.length > 0}<div class="ly-context-detail-grid">
    {#each similarPlaylists as pl (pl.id)}
      <button class="ly-context-detail-playlist" onclick={() => loadSimilarPlaylist(pl)}>
        <span class="ly-context-playlist-art">
          {#if pl.coverImgUrl}<img src={coverUrl(pl.coverImgUrl, 240)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />{:else}<span class="ly-context-cover-ph">♫</span>{/if}
        </span>
        <strong>{pl.name}</strong>
        <em>{pl.creator?.nickname || (pl.trackCount ? `${pl.trackCount} 首歌曲` : '为你推荐')}</em>
      </button>
    {/each}
  </div>
  {:else}<div class="ly-context-empty">暂时没有找到相似歌单</div>{/if}
{:else if activePanel === 'comments'}
  <div class="ly-context-comments">
    {#if commentsLoading}<div class="ly-context-empty" role="status">正在加载热评…</div>
    {:else if songComments.length > 0}<div class="ly-context-comment-list">
      {#each songComments as c, i (c.commentId || i)}
        <article class="ly-context-comment-row">
          <div class="ly-context-comment-avatar">
            {#if c.user?.avatarUrl}<img src={coverUrl(c.user.avatarUrl, 72)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />{:else}<span>{commentInitial(c)}</span>{/if}
          </div>
          <div class="ly-context-comment-main">
            <div class="ly-context-comment-heading">
              <div class="ly-context-comment-meta"><strong>{c.user?.nickname || '听众'}</strong><small>{c.timeStr || '网易云音乐热评'}</small></div>
              {#if c.likedCount}<em>♥ {formatCount(c.likedCount)}</em>{/if}
            </div>
            <p>{c.content}</p>
          </div>
        </article>
      {/each}
    </div>
    {:else}<div class="ly-context-empty">暂时没有热门评论</div>{/if}
    {#if commentComposerOpen}
      <form class="ly-context-comment-form" onsubmit={(e) => { e.preventDefault(); void submitComment() }}>
        <textarea class="ly-context-comment-input" bind:this={commentInput} bind:value={commentDraft}
          placeholder="说点什么…（Enter 发表，Shift+Enter 换行）" rows="2" maxlength="140"
          disabled={commentSending} aria-label="发表评论" onkeydown={handleCommentKeydown}></textarea>
        <div class="ly-context-comment-foot">
          <button class="ly-context-comment-cancel" type="button" onclick={() => { commentComposerOpen = false; commentInput?.blur() }}>取消</button>
          {#if commentError}<span class="ly-context-comment-error" role="status">{commentError}</span>{/if}
          <button class="ly-context-comment-submit" type="submit" disabled={commentSending || !commentDraft.trim()}>
            {commentSending ? '发表中…' : '发表'}
          </button>
        </div>
      </form>
    {:else}
      <button class="ly-context-comment-compose" type="button" onclick={() => void openCommentComposer()}>
        <Icon name="messages" size={16} strokeWidth={1.8}/><span>发表评论</span>
      </button>
    {/if}
  </div>
{/if}

<style>
  .similar-song-list {
    height: 100%;
    padding: 4px 6px 8px;
    overflow-y: auto;
    overscroll-behavior: contain;
  }

  .similar-song-row {
    position: relative;
    display: grid;
    grid-template-columns: 40px minmax(0, 1fr) 40px;
    align-items: center;
    gap: 10px;
    min-height: 60px;
    padding: 8px 6px;
    color: var(--text);
  }

  .similar-song-row + .similar-song-row::before {
    content: '';
    position: absolute;
    inset: 0 6px auto 56px;
    height: 1px;
    background: var(--border);
    pointer-events: none;
  }

  .similar-song-cover {
    display: grid;
    place-items: center;
    aspect-ratio: 1;
    overflow: hidden;
    border-radius: var(--radius-sm);
    background: var(--bg-hover);
    color: var(--text-secondary);
  }

  .similar-song-cover img { display: block; width: 100%; height: 100%; object-fit: cover; }
  .similar-song-copy { min-width: 0; display: grid; gap: 2px; }
  .similar-song-copy strong, .similar-song-artists { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .similar-song-copy strong { font-size: 15px; line-height: 20px; font-weight: 500; }
  .similar-song-artists { position: relative; z-index: 1; pointer-events: none; font-size: 12px; line-height: 18px; color: var(--text-secondary); }
  .similar-song-artists :global(.artist-link) { pointer-events: auto; color: inherit; }
  .similar-song-artists :global(.artist-link:focus-visible) { outline-offset: -2px; }

  .similar-song-play {
    position: absolute;
    inset: 0;
    display: flex;
    align-items: center;
    justify-content: flex-end;
    padding-inline: 16px;
    border-radius: var(--radius-sm);
    color: var(--text-secondary);
    background: transparent;
  }

  .similar-song-play:focus-visible { outline-offset: -2px; }
  .similar-song-row:active { background: var(--bg-hover); }

  @media (hover: hover) {
    .similar-song-row:hover { background: var(--bg-hover); }
  }
</style>