<script lang="ts">
  import { coverUrl } from '../utils/image.ts'
  // 平台图标统一放 src/assets/brands，两个角标只是底色的差别
  import neteaseIcon from '../../assets/brands/netease-music.png'
  import bilibiliIcon from '../../assets/brands/bilibili.svg'
  import Icon from './ui/Icon.svelte'
  import SongMoreButton from './SongMoreButton.svelte'
  import type { SongRowData } from './song-row.ts'
  import { openAlbumRef, openArtistRef } from '../app/nav-refs.ts'

  // 共享歌曲行：只接收归一后的数据与回调。
  // 表格语义保持在父级 <table>/<tbody> 里，本组件只负责一个 <tr> 及其单元格。
  type RowBinder = (track: unknown) => { oncontextmenu: (event: MouseEvent) => void }

  let {
    row,
    index = 0,
    current = false,
    playing = false,
    rowActions = null,
    /** 长按刚触发过菜单时，列表会在短时间内屏蔽这一行的点击（避免松手又播放） */
    clickBlocked,
    /** 多音源混合列表里每行都标注来源；单音源页面只给 B 站行标注 */
    showSource = false,
    onPlay,
    onOpenArtist = openArtistRef,
    onOpenAlbum = openAlbumRef,
  }: {
    row: SongRowData
    index?: number
    /** 与播放器当前曲目一致（沿用玩家状态，不另存播放态） */
    current?: boolean
    playing?: boolean
    rowActions?: RowBinder | null
    clickBlocked?: () => boolean
    showSource?: boolean
    onPlay?: (row: SongRowData) => void
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
  } = $props()

  const isBilibili = $derived((row.source as { source?: string } | null)?.source === 'bilibili')
  let rowEl = $state<HTMLTableRowElement | null>(null)
  // 触摸长按由列表统一处理，这里只需要区分「鼠标右键」与「触摸合成的 contextmenu」
  let lastPointerType: string | null = null

  /** 三种入口（右键 / 更多按钮 / 键盘）统一走这里：先聚焦行，菜单关闭后焦点回到这里 */
  function openRowMenu(event?: MouseEvent | KeyboardEvent): void {
    rowEl?.focus({ preventScroll: true })
    rowActions?.(row.source).oncontextmenu(event as MouseEvent)
  }

  function handleContextMenu(event: MouseEvent): void {
    event.preventDefault()
    event.stopPropagation()
    if (lastPointerType && lastPointerType !== 'mouse') return
    openRowMenu(event)
  }

  function handleClick(): void {
    if (clickBlocked?.()) return
    onPlay?.(row)
  }

  function handleKeydown(event: KeyboardEvent): void {
    if (event.target !== event.currentTarget) return
    // 键盘打开菜单，与右键、更多按钮同一入口
    if (event.key === 'ContextMenu' || (event.shiftKey && event.key === 'F10')) {
      event.preventDefault()
      openRowMenu(event)
    }
  }
</script>

<tr
  bind:this={rowEl}
  data-row-index={index}
  class:playlist-track-row={index < 14}
  class:active={current}
  style={`--playlist-row-i:${Math.min(index, 12)}`}
  tabindex="-1"
  aria-keyshortcuts={rowActions ? 'Shift+F10' : undefined}
  onpointerdown={(event) => { lastPointerType = event.pointerType }}
  onclick={handleClick}
  onkeydown={handleKeydown}
  oncontextmenu={handleContextMenu}
>
  <td class="col-num">{index + 1}</td>
  <td class="col-cover">
    <span class="track-cover">
      {#if row.cover}
        <img class="track-cover-img" src={coverUrl(row.cover, 80)} alt="" loading="lazy" referrerpolicy="no-referrer" decoding="async" />
      {:else}
        <div class="track-cover-placeholder">
          <Icon name="music-note" size={16} strokeWidth={1.5} />
        </div>
      {/if}
      {#if isBilibili}
        <em class="track-cover-badge track-cover-badge--bili" title="Bilibili" aria-label="Bilibili">
          <img src={bilibiliIcon} alt="" loading="lazy" decoding="async" />
        </em>
      {:else if showSource}
        <em class="track-cover-badge track-cover-badge--netease" title="网易云音乐" aria-label="网易云音乐">
          <img src={neteaseIcon} alt="" loading="lazy" decoding="async" />
        </em>
      {/if}
    </span>
  </td>
  <td class="col-title"><button class="song-row-play" type="button" onclick={(event) => { event.stopPropagation(); handleClick() }} aria-label={`播放：${row.name}${current ? playing ? '，正在播放' : '，当前歌曲已暂停' : ''}`}>{#if current}<span class="playing-bars" class:is-playing={playing} aria-hidden="true"><i></i><i></i><i></i></span>{/if}{row.name}</button></td>
  <td class="col-artist" data-album={row.album?.name ?? ''}>{#if row.quality}<em class="song-row-quality" data-quality={row.quality}>{row.quality}</em>{/if}<div class="artist-links">
    {#if row.artists.length}
      {#each row.artists as artist, artistIndex ((artist.id ?? artist.name) + ':' + artistIndex)}
        {#if artistIndex > 0}<span class="artist-sep">/</span>{/if}
        {#if artist.id}
          <button class="artist-link" onclick={(event) => { event.stopPropagation(); onOpenArtist?.(artist.id) }}>{artist.name || '未知歌手'}</button>
        {:else}
          <span>{artist.name || '未知歌手'}</span>
        {/if}
      {/each}
    {:else}
      <span class="song-row__muted">未知歌手</span>
    {/if}
  </div></td>
  <td class="col-album" data-empty={!row.album?.name}>
    {#if row.album?.id}
      {@const albumId = row.album.id}
      <button class="artist-link" onclick={(event) => { event.stopPropagation(); onOpenAlbum?.(albumId) }}>{row.album?.name}</button>
    {:else}
      {row.album?.name || '—'}
    {/if}
  </td>
  <td class="col-added" title={row.addedTitle}>{row.addedLabel}</td>
  <td class="col-dur" data-duration-missing={!row.durationMs}>{row.durationLabel}</td>
  <td class="col-more"><SongMoreButton class="m-track-more" songName={row.name} onOpen={openRowMenu} /></td>
</tr>

<style>
  .song-row-play { display: block; width: 100%; min-width: 0; overflow: hidden; padding: 0; border: 0; background: transparent; color: inherit; font: inherit; line-height: inherit; text-align: left; text-overflow: ellipsis; white-space: inherit; }
  .song-row-quality { display: none; align-items: center; height: 16px; margin-right: 5px; padding: 0 4px; border: 1px solid var(--border); border-radius: var(--radius-xs); font-size: 9px; font-style: normal; font-weight: 700; line-height: 1; vertical-align: 1px; }
  :global(html:not(.mobile-runtime)) .song-row-quality { display: inline-flex; }
  .song-row-quality[data-quality="Hi-Res"] { border-color: rgb(245 158 11 / .42); background: rgb(245 158 11 / .14); color: #b45309; }
  .song-row-quality[data-quality="FLAC"] { border-color: color-mix(in srgb, var(--accent) 42%, transparent); background: color-mix(in srgb, var(--accent) 12%, transparent); color: var(--accent); }
  .song-row-play:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: var(--radius-xs); }
  .playing-bars { display: inline-flex; align-items: center; gap: 2px; width: 13px; height: 13px; margin-right: 6px; vertical-align: -1px; color: var(--accent); }
  .playing-bars i { width: 3px; height: 9px; border-radius: 2px; background: currentColor; transform-origin: center; }
  .playing-bars i:nth-child(2) { height: 13px; animation-delay: -220ms; }
  .playing-bars i:nth-child(3) { height: 6px; animation-delay: -440ms; }
  .playing-bars.is-playing i { animation-name: playing-bar; animation-duration: 700ms; animation-timing-function: ease-in-out; animation-iteration-count: infinite; animation-direction: alternate; }
  @keyframes playing-bar { from { transform: scaleY(.35); } to { transform: scaleY(1); } }
  @media (prefers-reduced-motion: reduce) { .playing-bars.is-playing i { animation: none; } }

  /* 来源标记贴在封面右下角，多音源混排时一眼分平台 */
  .track-cover { position: relative; display: inline-block; line-height: 0; }
  /* 内缩 1px：贴在封面右下角，但不出封面边界 —— td 的 overflow:hidden 会裁掉溢出的部分 */
  .track-cover-badge { position: absolute; right: 1px; bottom: 1px; display: grid; place-items: center; width: 42%; min-width: 13px; max-width: 18px; aspect-ratio: 1; overflow: hidden; border-radius: var(--radius-xs); font-style: normal; }
  .track-cover-badge img { width: 100%; height: 100%; display: block; object-fit: contain; }
  .track-cover-badge--bili { background: #fb7299; color: #fff; }
  .track-cover-badge--bili img { padding: 16%; }
  /* 首屏行错峰：行本体由本组件拥有，动画与关键帧一起放在这里 */  .playlist-track-row {
    opacity: 0;
    animation: playlistTrackRowIn 0.36s cubic-bezier(0.16, 1, 0.3, 1) both;
    animation-delay: calc(0.12s + var(--playlist-row-i, 0) * 24ms);
  }

  @keyframes playlistTrackRowIn {
    from { opacity: 0; transform: translateY(7px); }
    to { opacity: 1; transform: translateY(0); }
  }

  @media (prefers-reduced-motion: reduce) {
    .playlist-track-row {
      animation: none;
      opacity: 1;
      transform: none;
    }
  }

  /* 桌面：页面整体入场由 host 的 pageMotion 处理 */
  :global(html:not(.mobile-runtime)) .playlist-track-row {
    animation: none;
    opacity: 1;
    transform: none;
  }

  /* 特异性需压过 desktop-system.css 对 .track-table 行的 animation: none */
  :global(html:not(.mobile-runtime) .playlist-detail-page.rows-intro .playlist-track-table tbody tr).playlist-track-row {
    animation: playlistTrackRowIn var(--motion-panel) var(--ease-out) backwards;
    animation-delay: calc(80ms + var(--playlist-row-i, 0) * 24ms);
  }

  .song-row__muted { color: var(--text-tertiary); }
</style>
