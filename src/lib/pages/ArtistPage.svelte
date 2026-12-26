<script lang="ts">
  import type { SongId } from '../types/music.ts'
  import { player } from '../stores/player.svelte.ts'
  import { coverUrl, coverRectUrl } from '../utils/image.ts'
  import SongListActions from '../components/SongListActions.svelte'
  import PlaylistTrackTable from '../components/PlaylistTrackTable.svelte'
  import EditorialTrackSurface from '../components/EditorialTrackSurface.svelte'
  import PlaylistCoverCard from '../components/PlaylistCoverCard.svelte'
  import { albumReleaseYear, groupArtistAlbumsByYear } from './artist-album-years.ts'
  import Icon from '../components/ui/Icon.svelte'
  import BackButton from '../components/ui/BackButton.svelte'
  import { responsive } from '../utils/responsive.ts'

  // 与 router 的 DetailTrack 结构对齐（只列本组件实际读取的字段），router 传入时结构兼容
  interface ArtistTrack {
    id: SongId
    name?: unknown
    picUrl?: string
    ar?: unknown
    artists?: unknown
    al?: unknown
    album?: unknown
    dt?: number
    duration?: number
  }

  // 对应 router.ArtistInfo（{ id: SongId; followed: boolean; [key:string]: unknown }）里本页读取的字段
  interface ArtistInfoLike {
    id: SongId
    name?: unknown
    followed?: boolean
    cover?: unknown
    avatar?: unknown
    picUrl?: unknown
    alias?: unknown
    musicSize?: unknown
    albumSize?: unknown
    identities?: unknown
    briefDesc?: unknown
    accountUserId?: SongId
    identityLabel?: unknown
  }

  interface ArtistAlbumCard {
    id?: SongId
    name?: unknown
    picUrl?: unknown
    size?: unknown
    publishTime?: unknown
  }

  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }

  let {
    artist = null,
    songs = [],
    albums = [],
    loading = false,
    error = '',
    onBack,
    onPlayAll,
    onPlayTrack,
    onOpenAlbum,
    onOpenArtist,
    onToggleFollow,
  }: {
    artist?: ArtistInfoLike | null
    songs?: ArtistTrack[]
    albums?: unknown[]
    loading?: boolean
    error?: string
    onBack?: () => void
    onPlayAll?: () => void
    onPlayTrack?: (track: ArtistTrack) => void
    onOpenAlbum?: (id: unknown) => void
    onOpenArtist?: (id: unknown) => void
    onToggleFollow?: () => void
  } = $props()

  let showAllSongs = $state(false)
  let expandedAlbumYear = $state<number | 'unknown' | null>(null)
  let showFullBio = $state(false)
  let bioOverflow = $state(false)
  let bioEl = $state<HTMLElement | null>(null)
  let songActions = $state<{ bindRow: RowBinder } | null>(null)

  const visibleSongs = $derived(showAllSongs ? songs : songs.slice(0, 5))
  const avatarSource = $derived(artist?.avatar || artist?.picUrl || artist?.cover)
  // router.artistAlbums 是 unknown[]，在边界单点 cast 成本页展示接口
  const albumCards = $derived(albums as unknown as ArtistAlbumCard[])
  const albumYearGroups = $derived(groupArtistAlbumsByYear(albumCards))

  $effect(() => {
    artist?.id
    showAllSongs = false
    expandedAlbumYear = null
    showFullBio = false
    bioOverflow = false
  })

  $effect(() => {
    artist?.briefDesc
    const el = bioEl
    if (!el || showFullBio) return
    const update = () => { bioOverflow = el.scrollHeight > el.clientHeight + 1 }
    const observer = new ResizeObserver(update)
    observer.observe(el)
    update()
    return () => observer.disconnect()
  })

  function playHotTrack(id: SongId): void {
    const track = visibleSongs.find(song => song.id === id)
    if (track) onPlayTrack?.(track)
  }

  function handleCardKeydown(event: KeyboardEvent, action?: () => void): void {
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault()
      action?.()
    }
  }
</script>

{#snippet hotTracks(skeleton = false)}
  <EditorialTrackSurface>
    <PlaylistTrackTable {skeleton} showHeader={false} skeletonLabel="加载热门歌曲"
      tracks={visibleSongs} currentId={player.id} currentTrack={player.currentTrack} playing={player.playing} rowActions={songActions?.bindRow ?? null}
      onPlay={playHotTrack} {onOpenArtist} {onOpenAlbum} />
  </EditorialTrackSurface>
{/snippet}

{#snippet artistBio()}
  {#if artist?.briefDesc}
    <section class="artist-bio-section" class:artist-section={!$responsive.isMobile} aria-label={$responsive.isMobile ? '简介' : undefined}>
      {#if !$responsive.isMobile}<h2>简介</h2>{/if}
      <p class="artist-desc" class:expanded={showFullBio} bind:this={bioEl}>{artist.briefDesc}</p>
      {#if bioOverflow || showFullBio}
        <button class="artist-bio-toggle" type="button" aria-expanded={showFullBio} aria-label={showFullBio ? '收起简介' : '展开简介'} onclick={() => showFullBio = !showFullBio}>
          {showFullBio ? '收起' : '展开'}{#if !$responsive.isMobile}简介{/if}
        </button>
      {/if}
    </section>
  {/if}
{/snippet}

<div class="artist-page">
  {#if loading && !artist}
    <div class="artist-hero" class:editorial-hero={!$responsive.isMobile}>
      <div class="artist-hero-bg"></div>
      <div class="artist-hero-mask"></div>
      {#if onBack}<div class="editorial-back"><BackButton tone="overlay" label="返回" onclick={onBack} /></div>{/if}
      <div class="artist-avatar-wrap">
        <div class="artist-avatar skeleton-block"></div>
      </div>
      <div class="artist-info">
        <div class="artist-label skeleton-line short"></div>
        <div class="skeleton-line medium" style="height:64px;margin:0 0 12px"></div>
        <div class="artist-alias skeleton-line narrow"></div>
        <div class="artist-meta"><span class="skeleton-line medium"></span></div>
      </div>
    </div>
    <section class="artist-section artist-songs-section" aria-label="加载热门歌曲">
      <div class="artist-section-header">
        <h2>热门歌曲</h2>
      </div>
      {@render hotTracks(true)}
    </section>
    <section class="artist-section artist-albums-section" aria-label="加载专辑作品">
      <h2>专辑作品</h2>
      <div class="artist-albums">
        {#each Array(6) as _}
          <div class="artist-album-card skeleton-row">
            <div class="artist-album-cover skeleton-block"></div>
            <div class="artist-album-name skeleton-line"></div>
            <div class="artist-album-meta skeleton-line narrow"></div>
          </div>
        {/each}
      </div>
    </section>
  {:else if error && !artist}
    <div class="artist-empty">
      <p>{error}</p>
      <button onclick={onBack}>返回</button>
    </div>
  {:else if artist}
    <div class="artist-hero" class:editorial-hero={!$responsive.isMobile}>
      <div class="artist-hero-bg" style="background-image:url({coverRectUrl(artist.cover || avatarSource, 160, 90)})"></div>
      <div class="artist-hero-grain"></div>
      <div class="artist-hero-mask"></div>
      {#if onBack}<div class="editorial-back"><BackButton tone="overlay" label="返回" onclick={onBack} /></div>{/if}
      <div class="artist-avatar-wrap">
        {#if avatarSource}
          <img class="artist-avatar" src={coverUrl(avatarSource, $responsive.isMobile ? 240 : 360)} alt={artist.name as string} loading="eager" referrerpolicy="no-referrer" decoding="async" />
        {:else}
          <div class="artist-avatar artist-avatar-placeholder">{(artist.name as string)?.charAt(0) || '?'}</div>
        {/if}
      </div>
      <div class="artist-info">
        <div class="artist-label"><span></span>{artist.identityLabel || '艺人档案'}</div>
        <h1>{artist.name}</h1>
        {#if (artist.alias as unknown[] | undefined)?.length}
          <div class="artist-alias">{(artist.alias as string[]).join(' / ')}</div>
        {/if}
        <div class="artist-meta">
          {#if artist.musicSize}<span>{artist.musicSize} 首歌曲</span>{/if}
          {#if artist.albumSize}<span>{artist.albumSize} 张专辑</span>{/if}
          {#if (artist.identities as unknown[] | undefined)?.length}<span>{(artist.identities as string[]).join(' · ')}</span>{/if}
        </div>
      </div>
      {#if $responsive.isMobile}{@render artistBio()}{/if}
        <div class="artist-actions">
          <button class="artist-play-all" onclick={onPlayAll} disabled={!songs.length}>
            <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor"><path d="M8 5v14l11-7z"/></svg>
            播放热门歌曲
          </button>
          <button class="artist-follow-btn" class:active={artist.followed} onclick={onToggleFollow}>
            {artist.followed ? '已关注' : '关注'}
          </button>
          {#if albums.length}<span class="artist-work-count">{albums.length} 张作品已收录</span>{/if}
        </div>
    </div>

    {#if !$responsive.isMobile}{@render artistBio()}{/if}

    {#if songs.length > 0}
      <section class="artist-section artist-songs-section">
        <div class="artist-section-header">
          <h2>热门歌曲</h2>
          <div class="artist-section-actions">
            {#if songs.length > 5}
              <button class="artist-section-action secondary" onclick={() => showAllSongs = !showAllSongs}>{showAllSongs ? '收起' : `查看全部 ${songs.length} 首`}</button>
            {/if}
            {#if !$responsive.isMobile}<button class="artist-section-action" onclick={onPlayAll}><Icon name="play" size={14} fill="currentColor" />播放全部</button>{/if}
          </div>
        </div>
        {@render hotTracks()}
      </section>
    {:else if loading}
      <section class="artist-section artist-songs-section" aria-label="加载热门歌曲"><div class="artist-section-header"><h2>热门歌曲</h2></div>{@render hotTracks(true)}</section>
    {/if}

    {#if albums.length > 0}
      <section class="artist-section artist-albums-section">
        <h2>专辑作品</h2>
        {#if $responsive.isMobile}
          <div class="artist-album-groups">
            {#each albumYearGroups as group (group.year)}
              {@const key = group.year ?? 'unknown'}
              {@const label = group.year === null ? '年份未知' : group.year + ' 年'}
              {@const expanded = expandedAlbumYear === key}
              {@const preview = group.albums.slice(0, 3)}
              <section class="artist-album-group" class:expanded aria-label={label}>
                <button class="artist-album-group-toggle" type="button" aria-expanded={expanded} onclick={() => expandedAlbumYear = expanded ? null : key}>
                  {#if !expanded}
                    <span class="artist-album-stack" aria-hidden="true">
                      {#each preview as album, index (album.id)}
                        <span class="artist-album-stack-cover" style:--cover-offset={index - (preview.length - 1) / 2}>
                          {#if typeof album.picUrl === 'string' && album.picUrl}
                            <img src={coverUrl(album.picUrl, 220)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
                          {:else}
                            <Icon name="music" size={24} />
                          {/if}
                        </span>
                      {/each}
                    </span>
                  {/if}
                  <span class="artist-album-group-info"><strong>{label}</strong><small>{group.albums.length} 张专辑</small></span>
                  {#if expanded}<span class="artist-album-group-close">收起</span>{/if}
                </button>
                {#if expanded}
                  <div class="artist-album-group-grid">
                    {#each group.albums as album (album.id)}
                      <PlaylistCoverCard title={String(album.name || '未知专辑')} cover={typeof album.picUrl === 'string' ? album.picUrl : ''}
                        meta={album.size ? String(album.size) + ' 首' : ''} onSelect={() => onOpenAlbum?.(album.id)} />
                    {/each}
                  </div>
                {/if}
              </section>
            {/each}
          </div>
        {:else}
          <div class="artist-albums">
            {#each albumCards as album (album.id)}
              <div class="artist-album-card" data-motion="card" role="button" tabindex="0" onclick={() => onOpenAlbum?.(album.id)} onkeydown={(event) => handleCardKeydown(event, () => onOpenAlbum?.(album.id))}>
                <div class="artist-album-cover">
                  {#if album.picUrl}
                    <img src={coverUrl(album.picUrl, 400)} alt={album.name as string} loading="lazy" referrerpolicy="no-referrer" decoding="async" />
                  {:else}
                    <div class="artist-album-placeholder">
                      <svg viewBox="0 0 24 24" width="28" height="28" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"><path d="M9 18V5l12-2v13"/><circle cx="6" cy="18" r="3"/><circle cx="18" cy="16" r="3"/></svg>
                    </div>
                  {/if}
                </div>
                <div class="artist-album-name">{album.name}</div>
                <div class="artist-album-meta">{albumReleaseYear(album.publishTime) ?? ''}{#if album.size} · {album.size} 首{/if}</div>
              </div>
            {/each}
          </div>
        {/if}
      </section>
    {:else if loading}
      <section class="artist-section artist-albums-section" aria-label="加载专辑作品"><h2>专辑作品</h2><div class="artist-albums">{#each Array(3) as _}<div class="artist-album-card skeleton-row"><div class="artist-album-cover skeleton-block"></div><div class="artist-album-name skeleton-line"></div></div>{/each}</div></section>
    {/if}
  {:else}
    <div class="artist-empty">
      <p>没有找到歌手信息</p>
    </div>
  {/if}
  <SongListActions onOpenArtist={onOpenArtist} onOpenAlbum={onOpenAlbum} onBindRow={(fn) => { songActions = { bindRow: fn } }} />
</div>

<style>
  .artist-page { --artist-gutter: 44px; min-height: 100%; padding-bottom: 18px; }
  .artist-empty { display: flex; flex-direction: column; justify-content: center; align-items: center; gap: 14px; min-height: 360px; color: var(--text-secondary); }
  .artist-empty p { margin: 0; }
  .artist-empty button { min-height: 36px; padding: 0 16px; border-radius: var(--radius-lg); background: var(--accent-bg); color: var(--accent); font-size: 13px; font-weight: 700; }
  .artist-empty button:hover { background: var(--accent-bg-hover); }
  .artist-hero { position: relative; display: grid; grid-template-columns: minmax(160px, 220px) minmax(0, 1fr); align-items: end; gap: 34px; min-height: 390px; margin: 0 0 22px; padding: 78px 40px 40px; overflow: hidden; isolation: isolate; border: 1px solid color-mix(in srgb, var(--border) 55%, rgba(255,255,255,.2)); border-radius: var(--radius-xl); box-shadow: 0 24px 64px rgba(0,0,0,.18); }
  .artist-hero-bg { position: absolute; inset: 0; background-size: cover; background-position: center 30%; filter: blur(10px) saturate(1.2); transform: scale(1.04); opacity: 0.58; }
  .artist-hero-grain { position: absolute; inset: 0; background: radial-gradient(circle at 18% 18%, rgba(255,255,255,0.18), transparent 24%), linear-gradient(135deg, rgba(0,0,0,0.12), transparent 48%); mix-blend-mode: overlay; opacity: 0.75; }
  .artist-hero-mask { position: absolute; inset: 0; background: linear-gradient(180deg, rgba(0,0,0,0.14), rgba(0,0,0,0.38) 54%, var(--bg) 100%), linear-gradient(90deg, rgba(0,0,0,0.38), transparent 64%); }
  .artist-avatar-wrap { position: relative; z-index: 1; flex-shrink: 0; }
  .artist-avatar { width: clamp(158px, 18vw, 220px); height: clamp(158px, 18vw, 220px); border-radius: var(--radius-xl); object-fit: cover; box-shadow: 18px 24px 60px rgba(0,0,0,0.42), 0 0 0 1px rgba(255,255,255,0.18); }
  .artist-avatar-placeholder { display: grid; place-items: center; background: var(--accent-bg); color: var(--accent); font-size: 48px; font-weight: 700; }
  .artist-info { position: relative; z-index: 1; min-width: 0; color: #fff; text-shadow: 0 2px 18px rgba(0,0,0,0.36); }
  .artist-label { display: inline-flex; align-items: center; gap: 8px; font-size: 12px; font-weight: 700; letter-spacing: 1.4px; text-transform: uppercase; color: rgba(255,255,255,0.76); margin-bottom: 8px; }
  .artist-label span { width: 7px; height: 7px; border-radius: 50%; background: var(--accent); box-shadow: 0 0 18px var(--accent); }
  .artist-info h1 { font-size: clamp(46px, 8vw, 88px); line-height: 0.92; margin: 0 0 14px; letter-spacing: 0; color: #fff; max-width: 980px; }
  .artist-alias { color: rgba(255,255,255,0.74); font-size: 15px; margin-bottom: 12px; }
  .artist-meta { display: flex; flex-wrap: wrap; gap: 8px; color: rgba(255,255,255,0.82); font-size: 13px; margin-bottom: 22px; }
  .artist-meta span { padding: 5px 10px; border-radius: 999px; background: rgba(255,255,255,0.12); border: 1px solid rgba(255,255,255,0.12); backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px); }
  .artist-actions { display: flex; align-items: center; flex-wrap: wrap; gap: 12px; }
  .artist-work-count { color: rgba(255,255,255,0.68); font-size: 12px; font-weight: 700; }
  .artist-play-all, .artist-section-action, .artist-follow-btn { display: inline-flex; align-items: center; gap: 7px; border: none; border-radius: 999px; background: var(--accent); color: #fff; font-size: 13px; font-weight: 700; padding: 9px 18px; cursor: pointer; transition: background .15s, color .15s; }
  .artist-play-all:hover, .artist-section-action:hover { background: var(--accent-hover); }
  .artist-play-all:disabled { opacity: .5; cursor: default; }
  .artist-follow-btn { background: rgba(255,255,255,0.14); color: #fff; border: 1px solid rgba(255,255,255,0.16); backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px); }
  .artist-follow-btn:hover { background: rgba(255,255,255,0.22); }
  .artist-follow-btn.active { background: #fff; color: #111; }
  .artist-section-actions { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
  .artist-section-action.secondary { background: var(--accent-bg); color: var(--accent); }
  .artist-section-action.secondary:hover { background: var(--accent-bg-hover); }
  .artist-section { margin-bottom: 34px; }
  .artist-bio-section { padding: 22px; border-radius: var(--radius-lg); background: linear-gradient(135deg, var(--bg-surface), var(--bg-layer)); border: 1px solid var(--border); }
  .artist-section-header { display: flex; justify-content: space-between; align-items: center; margin-bottom: 14px; }
  .artist-section h2 { margin: 0 0 14px; color: var(--text); font-size: 22px; letter-spacing: 0; }
  .artist-desc { margin: 0; max-width: 980px; color: var(--text-secondary); line-height: 1.82; white-space: pre-line; display: -webkit-box; line-clamp: 6; -webkit-line-clamp: 6; -webkit-box-orient: vertical; overflow: hidden; }
  .artist-desc.expanded { display: block; overflow: visible; }
  .artist-bio-toggle { min-height: 40px; padding: 8px 0 0; border: 0; background: transparent; color: var(--accent); font-size: 13px; font-weight: 500; }
  .artist-albums { display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 18px; }
  .artist-album-card { cursor: pointer; transition: transform .18s, background-color .18s; min-width: 0; padding: 8px; border-radius: var(--radius-lg); }
  .artist-album-card:hover { transform: translateY(-2px); background: var(--bg-hover); }
  .artist-album-cover { width: 100%; aspect-ratio: 1; border-radius: var(--radius-lg); overflow: hidden; box-shadow: var(--shadow-sm); background: var(--bg-surface); margin-bottom: 10px; }
  .artist-album-cover img { width: 100%; height: 100%; object-fit: cover; }
  .artist-album-placeholder { width: 100%; height: 100%; display: grid; place-items: center; color: var(--text-tertiary); }
  .artist-album-name { color: var(--text); font-size: 13px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .artist-album-meta { color: var(--text-tertiary); font-size: 11px; margin-top: 3px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  :global([data-theme='light']) .artist-hero-mask { background: linear-gradient(180deg, rgba(0,0,0,0.06), rgba(0,0,0,0.24) 58%, var(--bg) 100%), linear-gradient(90deg, rgba(0,0,0,0.28), transparent 64%); }
  :global([data-theme='light']) .artist-avatar { box-shadow: 18px 24px 56px rgba(0,0,0,0.24), 0 0 0 1px rgba(0,0,0,0.06); }

  @media (max-width: 720px) {
    .artist-hero { grid-template-columns: 1fr; align-items: end; min-height: 520px; padding: 78px 24px 32px; margin: 0 0 22px; border-radius: var(--radius-xl); }
    .artist-avatar { width: 142px; height: 142px; border-radius: var(--radius-xl); }
    .artist-info h1 { font-size: 42px; letter-spacing: 0; }
    .artist-albums { grid-template-columns: repeat(auto-fill, minmax(120px, 1fr)); }
  }
  @media (max-width: 900px) { :global(html:not(.mobile-runtime)) .artist-page { --artist-gutter: 16px; } }
  :global(html:not(.mobile-runtime)) .artist-page .artist-hero { display: grid; grid-template-columns: 192px minmax(0, 1fr); grid-template-rows: auto auto; align-content: end; align-items: end; column-gap: 28px; row-gap: 20px; width: calc(100% + var(--artist-gutter) * 2); min-height: 312px; margin: -32px calc(-1 * var(--artist-gutter)) 22px; padding: 72px var(--artist-gutter) 28px; border: 0; border-radius: 0; background: var(--hero-page-bg); box-shadow: none; overflow: hidden; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-hero-bg { position: absolute; inset: -60px; width: calc(100% + 120px); height: calc(100% + 120px); background-size: cover; background-position: center; filter: blur(70px) saturate(160%); -webkit-filter: blur(70px) saturate(160%); opacity: var(--hero-blur-opacity); transform: scale(1.12); }
  :global(html:not(.mobile-runtime)) .artist-page :is(.artist-hero-mask, .artist-hero-grain) { display: none; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-avatar-wrap { position: relative; grid-column: 1; grid-row: 1 / span 2; align-self: end; z-index: 2; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-avatar { width: 192px; height: 192px; border-radius: 50%; object-fit: cover; border: 1px solid var(--hero-cover-border); box-shadow: var(--hero-cover-shadow); background: #1a1a1f; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-avatar-placeholder { display: grid; place-items: center; background: var(--hero-surface-pill); color: var(--hero-text-secondary); font-size: 56px; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-info { grid-column: 2; grid-row: 1; align-self: end; z-index: 2; color: var(--hero-text); text-shadow: none; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-label { margin-bottom: 6px; color: var(--hero-text-secondary); font-size: 12px; font-weight: 500; letter-spacing: .06em; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-label span { display: none; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-info h1 { margin: 0 0 8px; color: var(--hero-text); font-size: clamp(28px, 3.6vw, 44px); line-height: 1.12; letter-spacing: 0; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-alias { margin: 0 0 10px; color: var(--hero-text-secondary); font-size: 14px; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-meta { margin: 0; gap: 8px 12px; color: var(--hero-text-secondary); font-size: 13px; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-meta span { padding: 0; border: 0; background: transparent; backdrop-filter: none; -webkit-backdrop-filter: none; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-actions { position: relative; grid-column: 2; grid-row: 2; align-self: start; z-index: 2; gap: 10px; margin-top: 0; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-actions :is(.artist-play-all, .artist-follow-btn) { min-height: 38px; height: 38px; padding: 0 18px; border: 0; border-radius: 999px; font-size: 13.5px; font-weight: 500; backdrop-filter: blur(14px); -webkit-backdrop-filter: blur(14px); }
  :global(html:not(.mobile-runtime)) .artist-page .artist-actions .artist-play-all { padding: 0 22px; background: var(--accent); color: #fff; font-weight: 700; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-actions .artist-play-all:hover { background: var(--accent-hover); }
  :global(html:not(.mobile-runtime)) .artist-page .artist-actions .artist-follow-btn { background: var(--hero-surface-pill); color: var(--hero-text); }
  :global(html:not(.mobile-runtime)) .artist-page .artist-actions .artist-follow-btn:hover { background: var(--hero-surface-pill-hover); }
  :global(html:not(.mobile-runtime)) .artist-page .artist-actions .artist-follow-btn.active { background: var(--hero-text); color: var(--hero-page-bg); }
  :global(html:not(.mobile-runtime)) .artist-page .artist-actions .artist-work-count { color: var(--hero-text-tertiary); font-weight: 500; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-section { margin-bottom: 30px; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-section-header { align-items: center; margin-bottom: 10px; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-section-header h2 { margin: 0; font-size: 21px; line-height: 1.3; font-weight: 700; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-section-actions { gap: 6px; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-section-action { height: 34px; min-height: 34px; padding: 0 14px; border-radius: 999px; gap: 6px; background: transparent; color: var(--text-secondary); font-size: 13px; font-weight: 500; }
  :global(html:not(.mobile-runtime)) .artist-page .artist-section-action:hover { background: var(--bg-hover); color: var(--text); }
  :global(html:not(.mobile-runtime)) .artist-page .artist-songs-section .artist-section-action:not(.secondary) { background: var(--accent-bg); color: var(--accent); }
  :global(html:not(.mobile-runtime)) .artist-page .artist-songs-section .artist-section-action:not(.secondary):hover { background: var(--accent-bg-hover); }
</style>
