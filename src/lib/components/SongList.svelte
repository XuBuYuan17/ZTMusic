<script lang="ts">
  import type { Snippet } from 'svelte'
  import type { SongId } from '../types/music.ts'
  import { sameTrack, type TrackIdentity } from '../player/track-identity.ts'
  import SongRow from './SongRow.svelte'
  import { withRowKeys, type SongRowData } from './song-row.ts'
  import { openAlbumRef, openArtistRef } from '../app/nav-refs.ts'
  // 共享歌曲列表：只负责表格骨架、表头插槽、行渲染、序号与当前播放标识。
  // 搜索、排序、队列策略全部由上层通过 rows / onPlay / header 决定，这里不碰播放器。
  let {
    rows = [],
    header,
    skeleton = false,
    waiting = false,
    loading = false,
    currentId = null, currentTrack = null, playing = false,
    rowActions = null,
    showSource = false,
    emptyText = '没有匹配的歌曲',
    skeletonLabel = '加载歌曲',
    showFooter = false,
    hasMore = false,
    loadingMore = false,
    error = '',
    onPlay,
    onOpenArtist = openArtistRef,
    onOpenAlbum = openAlbumRef,
    onLoadMore,
    /** 行菜单：右键/更多/键盘/长按最终都走同一个入口 */
    onRowMenu,
    /** 列表形态：table = 桌面表格；rows = 手机端那种「封面 + 两行文字」卡片行（任何窗口宽都生效） */
    variant = 'table',
  }: {
    /** 已归一、已按上层策略排好序的行 */
    rows?: SongRowData[]
    /** 表头由上层提供（例如歌单的可排序表头）；不传则只有列宽样式 */
    header?: Snippet
    /** 纯骨架：表头仍由上层提供，表体显示占位行 */
    skeleton?: boolean
    /** 曲目还在补：表头正常、表体骨架 */
    waiting?: boolean
    loading?: boolean
    /** 与播放器当前曲目一致的行（沿用播放器状态来源） */
    currentId?: SongId | number | null; currentTrack?: TrackIdentity | null; playing?: boolean
    rowActions?: ((track: unknown) => { oncontextmenu: (event: MouseEvent) => void }) | null
    /** 多音源混合列表：每行标注来源平台（单音源页面保持只有 B 站标注） */
    showSource?: boolean
    emptyText?: string
    skeletonLabel?: string
    /** 是否渲染底部「加载更多」行（由上层根据分页状态决定） */
    showFooter?: boolean
    hasMore?: boolean
    loadingMore?: boolean
    error?: string
    onPlay?: (row: SongRowData) => void
    onOpenArtist?: (id: unknown) => void
    onOpenAlbum?: (id: unknown) => void
    onLoadMore?: () => void
    onRowMenu?: (row: SongRowData, event: MouseEvent) => void
    variant?: 'table' | 'rows'
  } = $props()

  const keyed = $derived(withRowKeys(rows))
  const showSkeleton = $derived(skeleton || waiting)

  // ── 触摸长按打开行菜单 ──
  // 逐行挂手势会产生成百上千个监听器，这里在 <tbody> 上统一识别一次；
  // 位移超过阈值、列表滚动、抬手都会取消，避免滚动时误开菜单。
  const LONG_PRESS_MS = 500
  const MOVE_TOLERANCE_PX = 10
  const CLICK_BLOCK_MS = 700
  let pressPointer: { id: number; index: number; element: HTMLElement; row: SongRowData } | null = null
  let pressTimer: ReturnType<typeof setTimeout> | undefined
  let pressOrigin = { x: 0, y: 0 }
  let clickBlockedUntil = 0
  let blockedPointer: number | null = null

  function cancelPress(): void {
    clearTimeout(pressTimer)
    pressTimer = undefined
    pressPointer = null
  }

  function isClickBlocked(): boolean {
    return Date.now() < clickBlockedUntil
  }

  function rowOf(target: EventTarget | null): { index: number; element: HTMLElement } | null {
    if (!(target instanceof Element)) return null
    const element = target.closest<HTMLElement>('[data-row-index]')
    if (!element) return null
    const index = Number(element.dataset.rowIndex)
    return Number.isInteger(index) ? { index, element } : null
  }

  function handlePointerDown(event: PointerEvent): void {
    if (!(onRowMenu || rowActions) || event.pointerType === 'mouse' || !event.isPrimary) return
    // 行内按钮/链接有自己的点击语义，长按不接管
    if (event.target instanceof Element && event.target.closest('button, a, input, textarea, select')) return
    const hit = rowOf(event.target)
    const row = hit && keyed[hit.index]?.row
    if (!hit || !row || hit.element.closest('[inert]')) return
    cancelPress()
    pressPointer = { id: event.pointerId, index: hit.index, element: hit.element, row }
    pressOrigin = { x: event.clientX, y: event.clientY }
    pressTimer = setTimeout(() => {
      pressTimer = undefined
      const press = pressPointer
      pressPointer = null
      const entry = press ? keyed[press.index] : undefined
      if (!press || !entry || entry.row !== press.row || !press.element.isConnected || press.element.closest('[inert]')) return
      // 与右键/键盘一致：先把焦点放到行上，Escape 关闭后焦点能回到这一行
      press.element.focus({ preventScroll: true })
      blockedPointer = event.pointerId
      clickBlockedUntil = Number.POSITIVE_INFINITY
      if (onRowMenu) onRowMenu(entry.row, event)
      else rowActions?.(entry.row.source).oncontextmenu(event)
    }, LONG_PRESS_MS)
  }

  function handlePointerMove(event: PointerEvent): void {
    if (!pressPointer || event.pointerId !== pressPointer.id) return
    if (Math.hypot(event.clientX - pressOrigin.x, event.clientY - pressOrigin.y) > MOVE_TOLERANCE_PX) cancelPress()
  }

  function handlePointerEnd(event: PointerEvent): void {
    if (blockedPointer === event.pointerId) {
      blockedPointer = null
      clickBlockedUntil = Date.now() + CLICK_BLOCK_MS
    }
    if (pressPointer && event.pointerId === pressPointer.id) cancelPress()
  }

  $effect(() => {
    if (!onRowMenu && !rowActions) return
    window.addEventListener('scroll', cancelPress, true)
    window.addEventListener('pointerup', handlePointerEnd, true)
    window.addEventListener('pointercancel', handlePointerEnd, true)
    return () => {
      window.removeEventListener('scroll', cancelPress, true)
      window.removeEventListener('pointerup', handlePointerEnd, true)
      window.removeEventListener('pointercancel', handlePointerEnd, true)
      cancelPress()
      blockedPointer = null
      clickBlockedUntil = 0
    }
  })

  function loadMoreSentinel(
    node: Element,
    control: { hasMore: () => boolean; loadingMore: () => boolean; error: () => string },
  ): { destroy: () => void } {
    if (typeof IntersectionObserver === 'undefined') return { destroy: () => {} }
    const observer = new IntersectionObserver((entries) => {
      const entry = entries[0]
      if (entry?.isIntersecting && node.isConnected && !node.closest('[inert]') && control.hasMore() && !control.loadingMore() && !control.error()) onLoadMore?.()
    }, { rootMargin: '240px 0px' })
    observer.observe(node)
    return { destroy: () => observer.disconnect() }
  }
</script>

<table class="track-table" class:playlist-track-table={!skeleton} class:song-list--rows={variant === 'rows'} class:large-list={rows.length >= 100} aria-label={skeleton ? skeletonLabel : undefined} aria-busy={skeleton ? 'true' : undefined}>
  <thead>{@render header?.()}</thead>
  <tbody
    onpointerdown={handlePointerDown}
    onpointermove={handlePointerMove}
    onpointerup={handlePointerEnd}
    onpointercancel={handlePointerEnd}
  >
    {#if showSkeleton}
      {#each Array(10) as _, i}
        <tr class="skeleton-table-row playlist-skeleton-row" style={`--playlist-row-i:${i}`}>
          <td class="col-num">{i + 1}</td>
          <td class="col-cover"><div class="track-cover-placeholder skeleton-block"></div></td>
          <td class="col-title"><span class="skeleton-line"></span></td>
          <td class="col-artist"><span class="skeleton-line medium"></span></td>
          <td class="col-album"><span class="skeleton-line narrow"></span></td>
          <td class="col-added"><span class="skeleton-line short"></span></td>
          <td class="col-dur"><span class="skeleton-line short"></span></td>
          <td class="col-more"></td>
        </tr>
      {/each}
    {:else}
      {#if rows.length === 0 && !loading}
        <tr class="track-empty-row">
          <td colspan="8">{emptyText}</td>
        </tr>
      {/if}
      {#each keyed as { key, row }, i (key)}
        <SongRow {row} index={i} current={currentId != null && String(currentId) === String(row.id) && (!currentTrack || sameTrack(row.source as TrackIdentity, currentTrack))} {playing} {rowActions} {showSource} clickBlocked={isClickBlocked}
          onPlay={() => onPlay?.(row)} {onOpenArtist} {onOpenAlbum} />
      {/each}
      {#if showFooter}
        <tr class="loading-more-row" use:loadMoreSentinel={{ hasMore: () => hasMore, loadingMore: () => loadingMore, error: () => error }}>
          <td colspan="8">
            {#if error && !loadingMore}
              <span role="status">{error}</span>
              {#if hasMore}<button type="button" onclick={() => onLoadMore?.()}>重试加载</button>{/if}
            {:else}
              {#if loadingMore}
                <span class="loading-more-spinner"></span>
              {/if}
              {loadingMore ? '正在加载更多歌曲…' : '下滑加载更多'}
            {/if}
          </td>
        </tr>
      {/if}
    {/if}
  </tbody>
</table>

<style>
  /* 骨架行属于列表自己 */
  .playlist-skeleton-row {
    opacity: 0;
    animation: playlistSkeletonRowIn 0.34s cubic-bezier(0.16, 1, 0.3, 1) both;
    animation-delay: calc(0.08s + var(--playlist-row-i, 0) * 34ms);
  }

  .playlist-skeleton-row .skeleton-block,
  .playlist-skeleton-row .skeleton-line {
    background: color-mix(in srgb, var(--bg-elevated) 78%, var(--border) 22%);
  }

  /* 表头与列宽由上层提供的表头元素承载，只能整段 global */
  :global(.playlist-track-table thead th) {
    height: 42px;
    padding-top: 0;
    padding-bottom: 0;
    background: color-mix(in srgb, var(--bg-layer) 48%, transparent);
  }

  .playlist-track-table {
    table-layout: fixed;
  }

  :global(.playlist-track-table .col-num) { width: 46px; padding-right: 8px; }
  :global(.playlist-track-table .col-cover) { width: 56px; }
  /* 固定布局下表宽由表头决定；除歌曲名外都给确定宽度，歌曲名 100% 吃掉剩余空间，表格才真正铺满 */
  :global(.playlist-track-table .col-title) { width: 100%; }
  :global(.playlist-track-table .col-artist) { width: 150px; }
  :global(.playlist-track-table .col-album) { width: 140px; }
  :global(.playlist-track-table .col-added) { width: 96px; }
  :global(.playlist-track-table .col-dur) { width: 64px; }
  /* 行尾「更多」列：只给三点点留位置，表头与行共用同一列宽，时长才能对得上 */
  :global(.playlist-track-table .col-more) { width: 44px; padding: 0; }

  /* 行与单元格的实际元素在 SongRow / 上层表头里，必须整段 global 才能命中，
     同时继续覆盖列表自己的空态行与加载更多行。 */
  :global(.playlist-track-table tbody tr) {
    border-bottom: 1px solid color-mix(in srgb, var(--border) 70%, transparent);
    transition: background 0.16s ease, box-shadow 0.16s ease;
  }

  :global(.playlist-track-table tbody tr:hover) {
    background: color-mix(in srgb, var(--bg-hover) 82%, transparent);
  }

  :global(html:not(.mobile-runtime) .playlist-track-table tbody tr.active) { background: color-mix(in srgb, var(--text) 7%, var(--bg-surface)); box-shadow: none; }
  :global(html:not(.mobile-runtime) .playlist-track-table tbody tr.active .col-title) { color: var(--accent); }

  :global(.playlist-track-table tbody td) {
    height: 54px;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  :global(.playlist-track-table .col-title) {
    color: var(--text);
    font-weight: 500;
  }

  /* 三点点放在整行最右：td 只是 HTML 语义载体（display: contents），按钮按行尾绝对定位。
     行布局各页不同（表格 / 网格），只有行尾是共同可用的定位基准 */
  :global(.playlist-track-table tbody tr) { position: relative; }
  :global(.playlist-track-table tbody td.col-more) { display: contents; }
  :global(.playlist-track-table tbody td.col-more .m-track-more) {
    position: absolute;
    top: 50%;
    right: 2px;
    display: grid;
    place-items: center;
    width: 30px;
    height: 30px;
    transform: translateY(-50%);
    border-radius: var(--radius-sm);
    background: transparent;
    color: var(--text-tertiary);
  }
  /* 悬停只让点变深：加底色会在触摸后残留一块圆角方块（三点自己已有按压反馈） */
  :global(.playlist-track-table tbody td.col-more .m-track-more:hover) { color: var(--text); }

  :global(.playlist-track-table .col-added) {
    color: var(--text-tertiary);
    font-size: 11px;
    font-variant-numeric: tabular-nums;
    white-space: nowrap;
  }

  :global(.playlist-track-table .col-dur) {
    font-variant-numeric: tabular-nums;
  }

  :global(.playlist-track-table tbody tr:last-child) {
    border-bottom: 0;
  }

  .loading-more-row td {
    text-align: center;
    padding: 16px !important;
    color: var(--text-secondary);
    font-size: 13px;
  }

  .loading-more-row button {
    min-height: 36px;
    margin-left: 12px;
    padding: 0 16px;
    border-radius: var(--radius-lg);
    background: var(--accent-bg);
    color: var(--accent);
    font-size: 13px;
    font-weight: 700;
  }

  .loading-more-row button:hover {
    background: var(--accent-bg-hover);
  }

  .loading-more-spinner {
    display: inline-block;
    width: 14px;
    height: 14px;
    border: 2px solid var(--border);
    border-top-color: var(--accent);
    border-radius: 50%;
    animation: spin 0.6s linear infinite;
    vertical-align: middle;
    margin-right: 6px;
  }

  @keyframes playlistSkeletonRowIn {
    from { opacity: 0; transform: translateX(-8px); }
    to { opacity: 1; transform: translateX(0); }
  }

  /* 行式列表：宽屏也折叠成手机端那种「封面 + 标题/歌手」两行卡片；手机上由 mobile-runtime 规则接管 */
  :global(html:not(.mobile-runtime) .song-list--rows thead),
  :global(html:not(.mobile-runtime) .song-list--rows .col-num),
  :global(html:not(.mobile-runtime) .song-list--rows .col-album),
  :global(html:not(.mobile-runtime) .song-list--rows .col-added),
  :global(html:not(.mobile-runtime) .song-list--rows .col-dur) { display: none; }
  :global(html:not(.mobile-runtime) .song-list--rows) { display: block; width: 100%; }
  :global(html:not(.mobile-runtime) .song-list--rows tbody) { display: grid; width: 100%; }
  :global(html:not(.mobile-runtime) .song-list--rows tbody tr) { display: grid; grid-template-columns: 40px minmax(0, 1fr); grid-template-rows: 20px 16px; align-items: center; gap: 1px 10px; min-height: 58px; padding: 8px 44px 8px 8px; }
  :global(html:not(.mobile-runtime) .song-list--rows tbody td) { display: block; width: auto; height: auto; min-width: 0; padding: 0; font-size: 13px; line-height: 18px; }
  :global(html:not(.mobile-runtime) .song-list--rows .col-cover) { grid-column: 1; grid-row: 1 / 3; }
  :global(html:not(.mobile-runtime) .song-list--rows .col-cover :is(.track-cover-img, .track-cover-placeholder)) { width: 40px; height: 40px; border-radius: var(--radius-sm); }
  :global(html:not(.mobile-runtime) .song-list--rows .col-title) { grid-column: 2; grid-row: 1; overflow: hidden; font-size: 15px; font-weight: 500; line-height: 20px; text-overflow: ellipsis; white-space: nowrap; }
  :global(html:not(.mobile-runtime) .song-list--rows .col-artist) { grid-column: 2; grid-row: 2; display: flex; align-items: center; gap: 4px; overflow: hidden; color: var(--text-tertiary); white-space: nowrap; }
  :global(html:not(.mobile-runtime) .song-list--rows .col-more) { display: contents; }
  :global(html:not(.mobile-runtime) .song-list--rows :is(.track-empty-row, .loading-more-row)) { display: block; }
  :global(html:not(.mobile-runtime) .song-list--rows :is(.track-empty-row, .loading-more-row) td) { display: flex; justify-content: center; padding: 22px 0; }

  /* 行形态的容器（.playlist-track-surface）在桌面也统一成圆角卡片，「最近播放」和新歌精选共用这一条 */
  :global(html:not(.mobile-runtime) .playlist-track-surface.has-song-rows) { border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-elevated); overflow: hidden; }

  /* 窄布局：表格结构变卡片。td 在 SongRow 里，单列出来整段 global */
  :global(html.mobile-runtime) :global(.playlist-track-surface) .track-table,
  :global(html.mobile-runtime) :global(.playlist-track-surface) .track-table tbody,
  :global(html.mobile-runtime .playlist-track-surface .track-table td) { display: block; }

  :global(html.mobile-runtime) :global(.playlist-track-surface) .track-table {
    width: 100%;
    table-layout: fixed;
    border-collapse: separate;
    border-spacing: 0;
  }

  :global(html.mobile-runtime .playlist-track-surface .track-table thead),
  :global(html.mobile-runtime .playlist-track-surface .track-table .col-num),
  :global(html.mobile-runtime .playlist-track-surface .track-table .col-added) {
    display: none !important;
  }

  :global(html.mobile-runtime) :global(.playlist-track-surface) .track-table tbody {
    display: grid;
    gap: 4px;
  }

  :global(html.mobile-runtime) :global(.playlist-track-surface) .track-empty-row,
  :global(html.mobile-runtime) :global(.playlist-track-surface) .loading-more-row {
    display: block !important;
    min-height: 76px !important;
  }

  :global(html.mobile-runtime) :global(.playlist-track-surface) .track-empty-row td,
  :global(html.mobile-runtime) :global(.playlist-track-surface) .loading-more-row td {
    display: flex !important;
    justify-content: center;
    padding: 22px 0 !important;
  }

  /* 歌单移动行已有 58px 最小高度和 16px 垂直内边距，屏外仅保留占位。 */
  :global(html.mobile-runtime .playlist-detail-page) .large-list :global(tr[data-row-index]) { content-visibility: auto; contain-intrinsic-block-size: auto 42px; } :global(html:not(.mobile-runtime) .playlist-detail-page) .large-list :global(tr[data-row-index]) { content-visibility: auto; contain-intrinsic-block-size: auto 52px; }

  /* 列显隐同时作用于表头 th 与 SongRow 的 td；加入时间对 B 站收藏夹恒为「—」，窄窗口先让位给歌曲名 */
  @media (max-width: 1240px) {
    :global(html:not(.mobile-runtime) .playlist-track-table .col-album),
    :global(html:not(.mobile-runtime) .playlist-track-table .col-added) {
      display: none;
    }
  }

  @media (min-width: 1400px) {
    :global(html:not(.mobile-runtime) .playlist-track-table .col-artist) { width: 190px; }
    :global(html:not(.mobile-runtime) .playlist-track-table .col-album) { width: 180px; }
  }

  @media (prefers-reduced-motion: reduce) {
    .playlist-skeleton-row {
      animation: none;
      opacity: 1;
      transform: none;
    }
  }

  :global(html:not(.mobile-runtime)) .playlist-skeleton-row {
    animation: none;
    opacity: 1;
    transform: none;
  }
</style>
