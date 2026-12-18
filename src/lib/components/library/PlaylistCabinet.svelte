<script lang="ts">
  import type { Snippet } from 'svelte'
  import { tick } from 'svelte'
  import CoverImage from '../ui/CoverImage.svelte'
  import Icon from '../ui/Icon.svelte'
  import PlaylistMaterial from './PlaylistMaterial.svelte'
  import PlaylistCabinetHead from './PlaylistCabinetHead.svelte'
  import PlaylistHand from './PlaylistHand.svelte'
  import neteaseIcon from '../../../assets/brands/netease-music.png'
  import bilibiliIcon from '../../../assets/brands/bilibili.png'

  export interface CabinetCard {
    id: string
    name: string
    cover: string
    count: number
    kind: 'owned' | 'saved' | 'bili'
    updated?: number
  }

  export type CabinetMode = 'browse' | 'grid' | 'list'

  // browse 模式交给物理手牌 PlaylistHand；grid/list 共用同一份网格/列表 DOM。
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

  let stage = $state<HTMLElement | null>(null)
  let width = $state(0)
  let cardWidth = $state(166)
  let stageHeight = $state(252)

  const total = $derived(cards.length)
  const safeFocus = $derived(total ? Math.min(Math.max(focus, 0), total - 1) : 0)
  const isMobile = $derived(typeof document !== 'undefined' && document.documentElement.classList.contains('mobile-runtime'))

  const GAP = 14
  const LIST_GAP = 2
  // 文字压到封面上了，这个值现在只当网格行间距用
  const LABEL_H = 12
  const listRowH = $derived(isMobile ? 64 : 60)
  const gridCols = $derived(isMobile
    ? Math.max(2, Math.min(3, Math.floor((width + GAP) / 132)))
    : Math.max(2, Math.min(4, Math.floor((width + GAP) / 176))))

  function setMode(next: CabinetMode): void {
    if (mode === next) return
    mode = next
    onModeChange?.(next)
    void tick().then(layout)
  }

  function layout(): void {
    const node = stage
    if (!node) return
    const W = node.clientWidth
    if (!W) return
    width = W
    if (!total) { cardWidth = 0; stageHeight = 0; return }
    if (mode === 'list') {
      cardWidth = W
      stageHeight = total * listRowH + Math.max(0, total - 1) * LIST_GAP + 4
      return
    }
    const cols = gridCols
    const cw = Math.floor((W - (cols - 1) * GAP) / cols)
    cardWidth = cw
    stageHeight = Math.ceil(total / cols) * (cw + LABEL_H) + 4
  }

  function styleOf(index: number): string {
    if (!width || !total) return 'opacity:0'
    if (mode === 'list') {
      const y = 2 + index * (listRowH + LIST_GAP)
      return `transform: translate(0px, ${y}px); opacity: 1; z-index: ${index === safeFocus ? 2 : 1};`
    }
    const cols = gridCols, cw = cardWidth
    const start = (width - (cols * cw + (cols - 1) * GAP)) / 2
    return `transform: translate(${start + (index % cols) * (cw + GAP)}px, ${4 + Math.floor(index / cols) * (cw + LABEL_H)}px); opacity: 1; z-index: 1;`
  }

  function activate(index: number, event: MouseEvent): void {
    const card = cards[index]
    if (!card) return
    if (mode === 'list') { focus = index; onOpen?.(card, event.currentTarget as HTMLElement); return }
    if (mode === 'grid') { onOpen?.(card, event.currentTarget as HTMLElement); return }
  }

  function manage(event: MouseEvent, card: CabinetCard): void {
    event.preventDefault()
    event.stopPropagation()
    onManage?.(card, event)
  }

  $effect(() => {
    const node = stage
    if (!node || typeof ResizeObserver === 'undefined') return
    const observer = new ResizeObserver(() => layout())
    observer.observe(node)
    return () => observer.disconnect()
  })

  // 缩放后补两帧重测宽度。
  $effect(() => {
    const nudge = () => requestAnimationFrame(() => requestAnimationFrame(layout))
    nudge()
    window.addEventListener('resize', nudge)
    return () => window.removeEventListener('resize', nudge)
  })

  $effect(() => {
    cards.length
    mode
    safeFocus
    if (focus !== safeFocus) focus = safeFocus
    layout()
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
<div class="cab" class:is-grid={mode === 'grid'} class:is-list={mode === 'list'} class:has-cards={total > 0}>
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
    <PlaylistHand {cards} bind:focus {returnId} {onOpen} {onManage} {onPlay} />
  {:else}
    <div class="cab-stage" bind:this={stage} style={`height:${stageHeight}px; --cw:${cardWidth}px; --cover-size:${mode === 'list' ? listRowH : cardWidth}px; --row-h:${listRowH}px`}>
      {#each cards as card, index (card.id)}
        <div class="cab-sleeve" class:focused={index === safeFocus} data-index={index} style={styleOf(index)}>
          <button type="button" class="cab-open" data-motion="card" data-card-id={card.id} tabindex={mode === 'grid' || mode === 'list' || index === safeFocus ? 0 : -1}
            aria-label={`打开${card.kind === 'bili' ? '收藏夹' : '歌单'} ${card.name}`}
            onclick={(event) => activate(index, event)}>
            <PlaylistMaterial>
              <span class="cab-cover">
                {#if card.cover}
                  <CoverImage src={card.cover} size={isMobile ? 400 : 512} slot={card.id} returnTarget={!!returnId && returnId === card.id} />
                {:else}
                  <Icon name="music" size={26} />
                {/if}
                <em class="cab-source" class:cab-source--bili={card.kind === 'bili'} title={card.kind === 'bili' ? 'B站' : '网易云音乐'} aria-label={card.kind === 'bili' ? 'B站' : '网易云音乐'}>
                  <img src={card.kind === 'bili' ? bilibiliIcon : neteaseIcon} alt="" loading="lazy" />
                </em>
              </span>
              <span class="cab-meta">
                <strong>{card.name}</strong>
                <small>{card.count} 首</small>
              </span>
            </PlaylistMaterial>
          </button>
          <button type="button" class="cab-more" title="歌单操作" aria-label={`更多操作 ${card.name}`} tabindex="0" onclick={(event) => manage(event, card)}><Icon name="more" size={16} /></button>
        </div>
      {/each}
    </div>
  {/if}
</div>

<style>
  .cab { display: grid; gap: 12px; min-width: 0; }
  .cab-stage { position: relative; min-width: 0; user-select: none; -webkit-user-drag: none; transition: height 420ms cubic-bezier(.22,.78,.2,1); }
  .cab-stage :global(img) { -webkit-user-drag: none; }
  .cab-stage :global(.material) { aspect-ratio: auto; height: var(--cover-size); transition: height 420ms cubic-bezier(.22,.78,.2,1); }
  .cab-sleeve { position: absolute; top: 0; left: 0; width: var(--cw); transition: transform 360ms cubic-bezier(.2,.9,.25,1.05), opacity 200ms ease, width 420ms cubic-bezier(.22,.78,.2,1); will-change: transform; }
  .cab-open { position: relative; display: block; width: 100%; padding: 0; border: 0; background: transparent; color: #fff; text-align: left; cursor: pointer; }
  .cab-open:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: var(--radius-md); }
  .cab-cover { position: relative; display: grid; place-items: center; width: 100%; height: 100%; overflow: hidden; background: var(--bg-layer); color: var(--text-tertiary); box-shadow: inset 0 0 0 1px rgb(0 0 0 / .18), inset 0 1px 0 rgb(255 255 255 / .24); transition: width 420ms cubic-bezier(.22,.78,.2,1), height 420ms cubic-bezier(.22,.78,.2,1), border-radius 420ms ease; }
  .cab-source { position: absolute; right: 0; bottom: 0; z-index: 2; display: block; width: clamp(30px, 21%, 42px); aspect-ratio: 1; overflow: hidden; pointer-events: none; font-style: normal; line-height: 0; border-radius: var(--radius-sm); filter: drop-shadow(0 1px 3px rgb(0 0 0 / .28)); }
  .cab .cab-sleeve .cab-cover .cab-source img { width: 100%; height: 100%; display: block; object-fit: contain; padding: 0; }
  .cab-source::after { content: ''; position: absolute; inset: 0; border-radius: inherit; pointer-events: none; box-shadow: inset 0 1px 0 rgb(255 255 255 / .26), inset 0 0 0 1px rgb(255 255 255 / .10); }
  .cab-source--bili { background: linear-gradient(160deg, #ff6f9f, #f84f85); }
  .cab .cab-sleeve .cab-cover .cab-source--bili img { padding: 3%; filter: brightness(0) invert(1); }
  .cab-meta { position: absolute; inset: auto 0 0 0; display: grid; gap: 1px; min-width: 0; padding: 22px 46px 9px 10px; border-radius: 0 0 var(--radius-md) var(--radius-md); background: linear-gradient(180deg, transparent, rgb(12 12 14 / .78)); opacity: 0; transition: opacity 200ms ease; }
  .cab-sleeve.focused .cab-meta, .cab.is-grid .cab-meta { opacity: 1; }
  :global(html.mobile-runtime) .cab:not(.is-grid):not(.is-list) .cab-sleeve:not(.focused) .cab-source { opacity: 0; }
  :global(html.mobile-runtime) .cab:not(.is-grid):not(.is-list) .cab-sleeve:not(.focused) .cab-more { display: none; }
  .cab-meta strong { overflow: hidden; color: #fff; font-size: 13px; font-weight: 500; line-height: 1.35; text-overflow: ellipsis; white-space: nowrap; }
  .cab-meta small { color: rgb(255 255 255 / .8); font-size: 12px; }
  .cab-more { position: absolute; top: 4px; right: 4px; width: 30px; height: 30px; display: none; place-items: center; border: 0; border-radius: 50%; background: rgb(18 18 22 / .6); color: #fff; cursor: pointer; }
  .cab.is-grid .cab-sleeve:hover .cab-more, .cab.is-grid .cab-sleeve:focus-within .cab-more { display: grid; }
  .cab-empty-slot { min-width: 0; }
  .cab:not(.is-grid):not(.is-list) .cab-sleeve:hover .cab-more,
  .cab:not(.is-grid):not(.is-list) .cab-sleeve:focus-within .cab-more { display: grid; }

  /* 列表沿用同一张封套卡片，只把材质摊平成一行；卡片位置 / 尺寸过渡让三种模式互相变形。 */
  .cab.is-list .cab-open :global(.material) { perspective: none; }
  .cab.is-list .cab-open :global(.material::before), .cab.is-list .cab-open :global(.material .back), .cab.is-list .cab-open :global(.material .light) { opacity: 0; }
  .cab.is-list .cab-open :global(.material .plate) { transform: none !important; transition: none; }
  .cab.is-list .cab-open :global(.front) { display: flex; align-items: center; gap: 12px; padding: 6px 48px 6px 6px; transform: none; border-radius: var(--radius-md); background: transparent; box-shadow: none; transition: background-color 160ms ease; }
  .cab.is-list .cab-open:hover :global(.front), .cab.is-list .cab-sleeve.focused .cab-open :global(.front) { background: var(--bg-hover); }
  .cab.is-list .cab-cover { flex: none; width: calc(var(--row-h) - 16px); height: calc(var(--row-h) - 16px); border-radius: var(--radius-sm); box-shadow: none; }
  .cab.is-list .cab-source { width: 16px; border-radius: var(--radius-xs); filter: none; } .cab.is-list .cab-source::after { display: none; }
  .cab.is-list .cab-meta { position: static; order: 2; flex: 1; min-width: 0; display: grid; gap: 2px; padding: 0; border-radius: 0; background: none; opacity: 1; }
  .cab.is-list .cab-meta strong { color: var(--text); font-size: 14px; font-weight: 500; line-height: 1.35; } .cab.is-list .cab-meta small { color: var(--text-tertiary); font-size: 12px; }
  .cab.is-list .cab-more { display: grid; top: 50%; right: 6px; width: 34px; height: 34px; translate: 0 -50%; background: transparent; color: var(--text-tertiary); }
  .cab.is-list .cab-sleeve:hover .cab-more, .cab.is-list .cab-sleeve:focus-within .cab-more { background: var(--bg-hover); color: var(--text); }
  @media (hover: hover) { .cab.is-list .cab-more { opacity: 0; transition: opacity 160ms ease; } .cab.is-list .cab-sleeve:hover .cab-more, .cab.is-list .cab-sleeve:focus-within .cab-more { opacity: 1; } }

  .cab-empty { display: grid; justify-items: start; gap: 12px; padding: 28px 0 8px; color: var(--text-secondary); font-size: 13px; }
  .cab-empty p { margin: 0; }
  .cab-empty__create { min-height: 34px; padding: 0 16px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text); font-size: 13px; cursor: pointer; transition: background-color 150ms ease; }
  .cab-empty__create:hover { background: var(--bg-hover); }

  :global(html:not(.mobile-runtime)) .cab.is-grid .cab-sleeve { border-radius: var(--radius-lg); }
  :global(html:not(.mobile-runtime)) .cab.is-grid .cab-open { border-radius: var(--radius-lg); box-shadow: 0 0 0 1px rgb(0 0 0 / .16), 0 4px 12px rgb(0 0 0 / .16), var(--card-highlight); }
  :global(html:not(.mobile-runtime)) .cab.is-grid .cab-meta { padding: 28px 46px 10px 12px; }

  @media (prefers-reduced-motion: reduce) { .cab-sleeve, .cab-stage, .cab-stage :global(.material), .cab-cover { transition: none; } }
</style>
