<script lang="ts">
  import type { Snippet } from 'svelte'
  import { onDestroy, tick } from 'svelte'
  import CoverImage from '../ui/CoverImage.svelte'
  import Icon from '../ui/Icon.svelte'
  import PlaylistCabinetHead from './PlaylistCabinetHead.svelte'
  import PlaylistHand from './PlaylistHand.svelte'
  import type { HandEnterMap } from './hand-motion.ts'

  export interface CabinetCard {
    id: string
    name: string
    cover: string
    count: number
    kind: 'owned' | 'saved' | 'bili'
    updated?: number
  }

  export type CabinetMode = 'browse' | 'grid'

  // browse 模式交给物理手牌 PlaylistHand；grid 使用响应式 CSS 网格并按发牌节奏渐入。
  let {
    cards = [],
    mode = $bindable<CabinetMode>('browse'),
    focus = $bindable(0),
    returnId = '',
    title = '私人歌单', createLabel = '新建歌单',
    createOptions = [],
    filters,
    empty,
    onOpen,
    onManage,
    onPlay,
    onCreate,
    onModeChange,
  }: {
    cards?: CabinetCard[]
    mode?: CabinetMode
    focus?: number
    /** 从详情返回时，对应卡片封面挂上共享元素标记，供返回飞行定位 */
    returnId?: string
    /** 卡片柜标题：登录后是「私人歌单」，登录前放 B 站收藏夹时用「B 站收藏」 */
    title?: string; createLabel?: string
    /** 多个新建入口时「+」先弹菜单，否则直接走 onCreate */
    createOptions?: Array<{ label: string; onSelect: () => void }>
    /** 与标题同一行的筛选胶囊（全部 / 网易云歌单 / B 站歌单） */
    filters?: Snippet
    /** 空数据时的自定义空状态（未连接 B 站等） */
    empty?: Snippet
    onOpen?: (card: CabinetCard, element: HTMLElement | null) => void
    onManage?: (card: CabinetCard, event: MouseEvent | KeyboardEvent) => void
    onPlay?: (card: CabinetCard) => void
    onCreate?: () => void
    onModeChange?: (mode: CabinetMode) => void
  } = $props()

  let createOpen = $state(false)
  let cabinetNode = $state<HTMLElement | null>(null)
  let gridNode = $state<HTMLElement | null>(null)
  let gridCols = $state(4)
  let enterFrom = $state<HandEnterMap | null>(null)
  let morphAnimations: Animation[] = []
  let morphToken = 0

  const total = $derived(cards.length)
  const safeFocus = $derived(total ? Math.min(Math.max(focus, 0), total - 1) : 0)
  const isMobile = $derived(typeof document !== 'undefined' && document.documentElement.classList.contains('mobile-runtime'))
  const gridKey = $derived(cards.map(card => card.id).join('\u0001'))
  const GRID_GAP = 14

  function measureGrid(): void {
    const node = gridNode
    if (!node) return
    const W = node.clientWidth
    if (!W) return
    const min = isMobile ? 132 : 176
    const gap = isMobile ? 12 : GRID_GAP
    gridCols = Math.max(2, Math.min(isMobile ? 3 : 4, Math.floor((W + gap) / (min + gap))))
  }

  $effect(() => {
    const node = gridNode
    if (!node) return
    measureGrid()
    if (typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(measureGrid)
    observer.observe(node)
    return () => observer.disconnect()
  })

  function clearMorph(): void {
    for (const animation of morphAnimations) animation.cancel()
    morphAnimations = []
  }

  function captureRects(openSelector: string, coverSelector: string): HandEnterMap {
    const root = cabinetNode
    const map: HandEnterMap = {}
    if (!root) return map
    const base = root.getBoundingClientRect()
    for (const open of root.querySelectorAll<HTMLElement>(openSelector)) {
      const id = open.dataset.cardId
      const cover = open.querySelector<HTMLElement>(coverSelector)
      if (!id || !cover) continue
      const rect = cover.getBoundingClientRect()
      if (!rect.width || !rect.height) continue
      const holder = open.closest<HTMLElement>('.hand-card, .cab-sleeve') ?? open
      const hand = holder.classList.contains('hand-card')
      const matrix = hand ? getComputedStyle(holder).transform : 'none'
      const transform = matrix !== 'none' && typeof DOMMatrixReadOnly !== 'undefined' ? new DOMMatrixReadOnly(matrix) : null
      const scale = transform ? Math.hypot(transform.a, transform.b) : 1
      const width = hand ? cover.offsetWidth * scale : rect.width
      const height = hand ? cover.offsetHeight * scale : rect.height
      const opacity = Number(getComputedStyle(holder).opacity)
      map[id] = {
        left: rect.left + rect.width / 2 - width / 2 - base.left,
        top: rect.top + rect.height / 2 - height / 2 - base.top,
        width, height, opacity: Number.isFinite(opacity) ? opacity : 1,
      }
    }
    return map
  }

  function morphGridIn(rects: HandEnterMap): void {
    const node = gridNode
    const root = cabinetNode
    if (!node || !root || typeof Element.prototype.animate !== 'function') return
    const sleeves = Array.from(node.querySelectorAll<HTMLElement>('.cab-sleeve'))
    for (const el of sleeves) el.style.animation = 'none'
    const base = root.getBoundingClientRect()
    sleeves.forEach((el, index) => {
      const rect = el.getBoundingClientRect()
      if (!rect.width || !rect.height) return
      const id = el.querySelector<HTMLElement>('.cab-open')?.dataset.cardId ?? ''
      const from = rects[id]
      const delay = Math.min(index, 10) * 14
      if (from && (from.opacity ?? 1) > 0.04) {
        const dx = from.left - (rect.left - base.left)
        const dy = from.top - (rect.top - base.top)
        const sx = from.width / rect.width
        const sy = from.height / rect.height
        el.style.transformOrigin = '0 0'
        morphAnimations.push(el.animate([
          { transform: `translate3d(${dx}px, ${dy}px, 0) scale(${sx}, ${sy})`, opacity: from.opacity ?? 1 },
          { transform: 'translate3d(0, 0, 0) scale(1)', opacity: 1 },
        ], { duration: 520, delay, easing: 'cubic-bezier(.22, 1, .36, 1)', fill: 'backwards' }))
      } else {
        morphAnimations.push(el.animate([
          { transform: 'translate3d(0, 28px, 0) scale(.88)', opacity: 0 },
          { transform: 'translate3d(0, 0, 0) scale(1)', opacity: 1 },
        ], { duration: 520, delay, easing: 'cubic-bezier(.22, 1, .36, 1)', fill: 'backwards' }))
      }
    })
  }

  async function setMode(next: CabinetMode): Promise<void> {
    if (mode === next) return
    const prev = mode
    const handRects = prev === 'browse' && next === 'grid' ? captureRects('.hand-open', '.hand-cover') : null
    if (prev === 'grid' && next === 'browse') enterFrom = captureRects('.cab-open', '.cab-cover')
    if (next === 'grid') enterFrom = null
    clearMorph()
    mode = next
    onModeChange?.(next)
    const token = ++morphToken
    await tick()
    if (token !== morphToken) return
    if (handRects) morphGridIn(handRects)
    else if (prev === 'grid' && next === 'browse') enterFrom = null
  }

  onDestroy(() => {
    morphToken++
    clearMorph()
  })

  function activate(index: number, event: MouseEvent): void {
    const card = cards[index]
    if (!card) return
    onOpen?.(card, event.currentTarget as HTMLElement)
  }

  function manage(event: MouseEvent, card: CabinetCard): void {
    event.preventDefault()
    event.stopPropagation()
    onManage?.(card, event)
  }

  $effect(() => {
    if (focus !== safeFocus) focus = safeFocus
  })

  // 新建菜单：点外面或 Esc 关掉
  $effect(() => {
    if (!createOpen) return
    function close(event: Event): void {
      if (event instanceof KeyboardEvent) { if (event.key === 'Escape') createOpen = false; return }
      if (event.target instanceof Element && event.target.closest('.cab-create, .cab-create-menu')) return
      createOpen = false
    }
    window.addEventListener('pointerdown', close, true)
    window.addEventListener('keydown', close)
    return () => {
      window.removeEventListener('pointerdown', close, true)
      window.removeEventListener('keydown', close)
    }
  })
</script>
<div class="cab" class:is-grid={mode === 'grid'} class:has-cards={total > 0} bind:this={cabinetNode}>
  <PlaylistCabinetHead
    {title}
    {total}
    {mode}
    {createLabel}
    {createOptions}
    bind:createOpen
    {filters}
    onMode={setMode}
    {onCreate}
  />

  {#if total === 0 && empty}
    <div class="cab-empty-slot">{@render empty()}</div>
  {:else if total === 0}
    <div class="cab-empty">
      <p>还没有歌单</p>
      {#if onCreate}<button type="button" class="cab-empty__create" onclick={() => onCreate?.()}>{createLabel}</button>{/if}
    </div>
  {:else if mode === 'browse'}
    <PlaylistHand {cards} bind:focus {returnId} {enterFrom} {onOpen} {onManage} {onPlay} />
  {:else}
    {#key gridKey}
      <div class="cab-grid" style={`--cols:${gridCols}`} bind:this={gridNode} role="group" aria-label="歌单网格">
        {#each cards as card, index (card.id)}
          <div class="cab-sleeve" class:focused={index === safeFocus} data-index={index} style={`--delay:${Math.min(index, 12) * 26}ms`}>
            <button type="button" class="cab-open" data-motion="card" data-card-id={card.id} tabindex="0"
              aria-label={`打开${card.kind === 'bili' ? '收藏夹' : '歌单'} ${card.name}`}
              onclick={(event) => activate(index, event)}>
              <span class="cab-cover">
                {#if card.cover}
                  <CoverImage src={card.cover} size={isMobile ? 400 : 512} slot={card.id} returnTarget={!!returnId && returnId === card.id} />
                {:else}
                  <Icon name="music" size={26} />
                {/if}
              </span>
              <span class="cab-meta">
                <strong>{card.name}</strong>
                <small>{card.count} 首 · {card.kind === 'bili' ? 'B站' : '网易云'}</small>
              </span>
            </button>
            <button type="button" class="cab-more" title="歌单操作" aria-label={`更多操作 ${card.name}`} tabindex="0" onclick={(event) => manage(event, card)}><Icon name="more" size={16} /></button>
          </div>
        {/each}
      </div>
    {/key}
  {/if}
</div>

<style>
  .cab { display: grid; gap: 14px; min-width: 0; }
  .cab-grid { display: grid; grid-template-columns: repeat(var(--cols, 4), minmax(0, 1fr)); gap: 22px 18px; padding: 4px 0 8px; min-width: 0; }
  .cab-sleeve { position: relative; min-width: 0; }
  .cab-open { display: flex; flex-direction: column; gap: 10px; width: 100%; padding: 0; border: 0; border-radius: var(--radius-lg); background: transparent; color: var(--text); text-align: left; cursor: pointer; }
  .cab-open:focus-visible { outline: 2px solid var(--accent); outline-offset: 3px; }
  .cab-cover { position: relative; display: grid; place-items: center; width: 100%; aspect-ratio: 1; overflow: hidden; border: 1px solid var(--border); border-radius: var(--radius-lg); background: var(--bg-layer); color: var(--text-tertiary); box-shadow: var(--shadow-sm); transition: transform .22s var(--ease-out), box-shadow .22s var(--ease-out); }
  .cab-sleeve:hover .cab-cover { transform: translateY(-2px); box-shadow: var(--shadow-md); }
  .cab-cover :global(img) { width: 100%; height: 100%; object-fit: cover; }
  .cab-meta { display: grid; gap: 3px; min-width: 0; padding: 0 2px; }
  .cab-meta strong { overflow: hidden; color: var(--text); font-size: 14px; font-weight: 500; line-height: 1.35; text-overflow: ellipsis; white-space: nowrap; }
  .cab-meta small { color: var(--text-tertiary); font-size: 12px; line-height: 1.4; font-variant-numeric: tabular-nums; }
  .cab-more { position: absolute; top: 8px; right: 8px; z-index: 3; width: 30px; height: 30px; display: none; place-items: center; border: 0; border-radius: 50%; background: rgb(18 18 22 / .62); color: #fff; cursor: pointer; }
  .cab-sleeve:hover .cab-more, .cab-sleeve:focus-within .cab-more { display: grid; }
  .cab-empty-slot { min-width: 0; }

  .cab-empty { display: grid; justify-items: start; gap: 12px; padding: 28px 0 8px; color: var(--text-secondary); font-size: 13px; }
  .cab-empty p { margin: 0; }
  .cab-empty__create { min-height: 34px; padding: 0 16px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text); font-size: 13px; cursor: pointer; transition: background-color 150ms ease; }
  .cab-empty__create:hover { background: var(--bg-hover); }

  :global(html.mobile-runtime) .cab-grid { gap: 18px 12px; padding: 2px 0 6px; }
  :global(html.mobile-runtime) .cab-meta strong { font-size: 13px; }
  :global(html.mobile-runtime) .cab-more { display: grid; }

  @media (prefers-reduced-motion: reduce) { .cab-cover { transition: none; } }
</style>
