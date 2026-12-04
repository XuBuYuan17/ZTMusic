<script lang="ts">
  import { tick } from 'svelte'
  import { coverUrl } from '../../utils/image.ts'
  import Icon from '../ui/Icon.svelte'

  export interface CabinetCard {
    id: string
    name: string
    cover: string
    count: number
    kind: 'owned' | 'saved' | 'bili'
  }

  export type CabinetMode = 'stack' | 'browse' | 'grid'

  // 私人唱片柜：同一个 DOM，三种排布。位置全部算成 transform，
  // 切模式只改 transform，展开/收起由 CSS 过渡，避免搬节点导致封面闪烁。
  let {
    cards = [],
    mode = $bindable<CabinetMode>('stack'),
    focus = $bindable(0),
    returnId = '',
    onOpen,
    onManage,
    onCreate,
    onModeChange,
  }: {
    cards?: CabinetCard[]
    mode?: CabinetMode
    focus?: number
    /** 从详情返回时，对应卡片封面挂上共享元素标记，供返回飞行定位 */
    returnId?: string
    onOpen?: (card: CabinetCard, element: HTMLElement | null) => void
    onManage?: (card: CabinetCard, event: MouseEvent | KeyboardEvent) => void
    onCreate?: () => void
    onModeChange?: (mode: CabinetMode) => void
  } = $props()

  let stage = $state<HTMLElement | null>(null)
  let width = $state(0)
  let cardWidth = $state(166)
  let stageHeight = $state(252)
  let dragOffset = $state(0)
  let dragging = $state(false)
  let skipClick = false
  let drag: { x: number; y: number; active: boolean } | null = null

  const total = $derived(cards.length)
  const safeFocus = $derived(total ? Math.min(Math.max(focus, 0), total - 1) : 0)
  const isMobile = $derived(typeof document !== 'undefined' && document.documentElement.classList.contains('mobile-runtime'))

  const GAP = 14
  const LABEL_H = 44
  // 左右各留一点余量，卡片旋转后才不会被舞台/页边切掉
  const pad = $derived(isMobile ? 6 : 10)
  const spread = $derived(isMobile ? 2 : 3)
  const spreadY = $derived(isMobile ? 1 : 2)
  const gridCols = $derived(Math.max(2, Math.min(isMobile ? 3 : 6, Math.floor((width + GAP) / (isMobile ? 132 : 158)))))

  function setMode(next: CabinetMode): void {
    if (mode === next) return
    mode = next
    onModeChange?.(next)
    dragOffset = 0
    void tick().then(layout)
  }

  function move(step: number): void {
    if (!total || mode === 'grid') return
    if (mode === 'stack') setMode('browse')
    focus = (safeFocus + step + total) % total
  }

  function layout(): void {
    const node = stage
    if (!node) return
    const W = node.clientWidth
    if (!W) return
    width = W
    if (!total) { cardWidth = 0; stageHeight = 0; return }
    if (mode === 'grid') {
      const cols = gridCols
      const cw = Math.floor((W - (cols - 1) * GAP) / cols)
      cardWidth = cw
      stageHeight = Math.ceil(total / cols) * (cw + LABEL_H) + 4
      return
    }
    const cw = Math.min(isMobile ? 137 : 166, Math.floor(W * 0.37))
    cardWidth = cw
    // 高度按「最远一张的纵向位移 + 封面 + 文字 + 旋转余量」算，不留死空
    const top = mode === 'browse' ? (isMobile ? 11 : 17) : (isMobile ? 21 : 30)
    const yMax = mode === 'browse' ? top + spreadY * 11 : top + spread * 4
    stageHeight = Math.round(yMax + cw + LABEL_H + cw * 0.04)
  }

  function styleOf(index: number): string {
    const W = width
    const cw = cardWidth
    if (!W || !total) return 'opacity:0'
    if (mode === 'grid') {
      const cols = gridCols
      const start = (W - (cols * cw + (cols - 1) * GAP)) / 2
      const x = start + (index % cols) * (cw + GAP)
      const y = 4 + Math.floor(index / cols) * (cw + LABEL_H)
      return `transform: translate(${x}px, ${y}px); opacity: 1; z-index: 1;`
    }
    let d = index - safeFocus
    while (d > total / 2) d -= total
    while (d < -total / 2) d += total
    if (mode === 'stack') {
      // 只摆左右各 spread 张，剩下的收在牌堆里，窄屏也不会铺到屏幕外
      const step = Math.min(28, Math.max(8, (W - cw - pad * 2) / (spread * 2)))
      const x = W / 2 - cw / 2 + d * step
      const y = (isMobile ? 21 : 30) + Math.abs(d) * 4
      const hidden = Math.abs(d) > spread
      return `transform: translate(${x}px, ${y}px) rotate(${d * 9}deg) scale(${1 - Math.abs(d) * 0.035}); opacity: ${hidden ? 0 : 1}; z-index: ${10 - Math.abs(d)};${hidden ? ' pointer-events:none; visibility:hidden;' : ''}`
    }
    // 翻阅：先保证「中央卡 + 左右邻居」完整落在舞台内，再考虑纵向层次
    const sideScale = isMobile ? 0.84 : 0.86
    const rotationSlack = cw * sideScale * 0.06
    const maxStep = (W - cw) / 2 - pad - rotationSlack
    const step = Math.max(16, Math.min(cw * 0.82, maxStep))
    const x = W / 2 - cw / 2 + d * step + dragOffset
    const y = (isMobile ? 11 : 17) + Math.abs(d) * 11
    const scale = d === 0 ? 1 : Math.max(0.7, sideScale - Math.abs(d) * 0.04)
    const hidden = Math.abs(d) > spreadY
    return `transform: translate(${x}px, ${y}px) rotate(${d * 3}deg) scale(${scale}); opacity: ${hidden ? 0 : 1}; z-index: ${10 - Math.abs(d)};${hidden ? ' pointer-events:none; visibility:hidden;' : ''}`
  }

  function activate(index: number, event: MouseEvent): void {
    if (skipClick) return
    const card = cards[index]
    if (!card) return
    if (mode === 'grid') { onOpen?.(card, event.currentTarget as HTMLElement); return }
    if (mode === 'stack') { focus = index; setMode('browse'); return }
    if (index !== safeFocus) { focus = index; return }
    onOpen?.(card, event.currentTarget as HTMLElement)
  }

  function pointerDown(event: PointerEvent): void {
    if (mode === 'grid' || event.button !== 0) return
    if ((event.target as Element).closest('.cab-more')) return
    drag = { x: event.clientX, y: event.clientY, active: false }
  }

  function pointerMove(event: PointerEvent): void {
    if (!drag) return
    const dx = event.clientX - drag.x
    const dy = event.clientY - drag.y
    // 明显的纵向手势交还给页面滚动，别抢
    if (!drag.active && Math.abs(dy) > Math.abs(dx) && Math.abs(dy) > 10) { drag = null; return }
    if (Math.abs(dx) > 12 && !drag.active) {
      drag.active = true
      dragging = true
      if (mode === 'stack') setMode('browse')
    }
    if (drag.active) dragOffset = dx * 0.65
  }

  function pointerUp(): void {
    if (!drag) return
    const offset = dragOffset
    if (drag.active) {
      skipClick = true
      setTimeout(() => { skipClick = false }, 120)
      if (Math.abs(offset) > 38) move(offset < 0 ? 1 : -1)
      dragOffset = 0
    }
    drag = null
    dragging = false
  }

  let wheelAt = 0
  function wheel(event: WheelEvent): void {
    if (mode === 'grid') return
    if (Math.abs(event.deltaX) <= Math.abs(event.deltaY) || Math.abs(event.deltaX) < 8) return
    event.preventDefault()
    if (Date.now() - wheelAt < 320) return
    wheelAt = Date.now()
    move(event.deltaX > 0 ? 1 : -1)
  }

  function keydown(event: KeyboardEvent): void {
    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return
    event.preventDefault()
    move(event.key === 'ArrowLeft' ? -1 : 1)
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

  $effect(() => {
    cards.length
    mode
    safeFocus
    if (focus !== safeFocus) focus = safeFocus
    layout()
  })
</script>

<div class="cab" class:is-grid={mode === 'grid'}>
  <div class="cab-head">
    <div class="cab-title">
      <h2>私人歌单</h2>
      <small>{String(total).padStart(2, '0')}</small>
    </div>
    <div class="cab-tools">
      <div class="cab-modes" role="group" aria-label="歌单视图">
        <button type="button" class:active={mode === 'stack'} title="收纳" aria-label="收纳" aria-pressed={mode === 'stack'} onclick={() => setMode('stack')}><Icon name="queue" size={16} /></button>
        <button type="button" class:active={mode === 'browse'} title="翻阅" aria-label="翻阅" aria-pressed={mode === 'browse'} onclick={() => setMode('browse')}><Icon name="list" size={16} /></button>
        <button type="button" class:active={mode === 'grid'} title="网格" aria-label="网格" aria-pressed={mode === 'grid'} onclick={() => setMode('grid')}><Icon name="grid" size={16} /></button>
      </div>
      <button type="button" class="cab-create" title="新建歌单" aria-label="新建歌单" onclick={() => onCreate?.()}><Icon name="add" size={17} /></button>
    </div>
  </div>

  <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
  <!-- svelte-ignore a11y_no_static_element_interactions -->
  <!-- svelte-ignore a11y_no_noninteractive_tabindex -->
  <div class="cab-stage" class:dragging bind:this={stage} style={`height:${stageHeight}px; --cw:${cardWidth}px`}
    role="group" aria-label="私人歌单，左右键翻阅" tabindex="0"
    onpointerdown={pointerDown} onpointermove={pointerMove} onpointerup={pointerUp} onpointercancel={pointerUp}
    onwheel={wheel} onkeydown={keydown}>
    {#each cards as card, index (card.id)}
      <div class="cab-sleeve" class:focused={index === safeFocus} style={styleOf(index)}>
        <button type="button" class="cab-open" data-motion="card" tabindex={mode === 'grid' || index === safeFocus ? 0 : -1}
          aria-label={`打开${card.kind === 'bili' ? '收藏夹' : '歌单'} ${card.name}`}
          onclick={(event) => activate(index, event)}>
          <span class="cab-cover">
            {#if card.cover}
              <img src={coverUrl(card.cover, 400)} alt="" loading="lazy" referrerpolicy="no-referrer"
                data-shared-cover-return={returnId && returnId === card.id ? 'true' : undefined} />
            {:else}
              <Icon name="music" size={26} />
            {/if}
            {#if card.kind === 'bili'}<em class="cab-badge">B 站</em>{/if}
          </span>
          <span class="cab-meta">
            <strong>{card.name}</strong>
            <small>{card.count} 首</small>
          </span>
        </button>
        <button type="button" class="cab-more" title="歌单操作" aria-label={`更多操作 ${card.name}`} tabindex="0" onclick={(event) => manage(event, card)}><Icon name="more" size={16} /></button>
      </div>
    {:else}
      <p class="cab-empty">还没有歌单，先新建一个。</p>
    {/each}
  </div>

  <div class="cab-foot">
    <span class="cab-hint">{mode === 'stack' ? '点击唱片堆，打开你的收藏' : mode === 'browse' ? '左右翻阅 · 点击中央唱片' : '全部歌单 · 点击进入'}</span>
    {#if mode !== 'grid' && total > 1}
      <span class="cab-count">{safeFocus + 1} / {total}</span>
    {/if}
  </div>
</div>

<style>
  .cab { display: grid; gap: 12px; min-width: 0; }
  .cab-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  .cab-title { display: flex; align-items: baseline; gap: 8px; min-width: 0; }
  .cab-title h2 { margin: 0; font-size: 21px; line-height: 1.3; }
  .cab-title small { color: var(--text-tertiary); font-size: 12px; font-variant-numeric: tabular-nums; }
  .cab-tools { display: flex; align-items: center; gap: 8px; }
  .cab-modes { display: flex; gap: 2px; padding: 2px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-surface); }
  .cab-modes button { width: 32px; height: 28px; display: grid; place-items: center; border: 0; border-radius: 999px; background: transparent; color: var(--text-tertiary); cursor: pointer; transition: background-color 140ms ease, color 140ms ease; }
  .cab-modes button:hover { color: var(--text); }
  .cab-modes button.active { background: var(--bg-elevated); color: var(--text); }
  .cab-create { width: 34px; height: 34px; display: grid; place-items: center; border: 0; border-radius: 50%; background: var(--accent-bg); color: var(--accent); cursor: pointer; }
  .cab-create:hover { background: color-mix(in srgb, var(--accent) 18%, var(--bg-surface)); }

  .cab-stage { position: relative; min-width: 0; touch-action: pan-y; }
  .cab-stage.dragging { cursor: grabbing; }
  .cab-sleeve { position: absolute; top: 0; left: 0; width: var(--cw); transition: transform 420ms cubic-bezier(.22,.78,.2,1), opacity 240ms ease; will-change: transform; }
  .cab-stage.dragging .cab-sleeve { transition: none; }

  .cab-open { display: grid; gap: 8px; width: 100%; padding: 0; border: 0; background: transparent; color: var(--text); text-align: left; cursor: pointer; }
  .cab-cover { position: relative; display: grid; place-items: center; width: 100%; aspect-ratio: 1; overflow: hidden; border-radius: var(--radius-md); background: var(--bg-elevated); color: var(--text-tertiary); box-shadow: 0 10px 24px rgb(0 0 0 / .26); }
  .cab-cover img { width: 100%; height: 100%; object-fit: cover; }
  .cab-badge { position: absolute; top: 7px; left: 7px; padding: 0 7px; border-radius: 999px; background: rgb(18 18 22 / .74); color: #fff; font-size: 10px; font-style: normal; line-height: 17px; }
  .cab-meta { display: grid; gap: 2px; min-width: 0; opacity: 0; transition: opacity 200ms ease; }
  .cab-sleeve.focused .cab-meta, .cab.is-grid .cab-meta { opacity: 1; }
  .cab-meta strong { overflow: hidden; font-size: 14px; font-weight: 500; line-height: 1.35; text-overflow: ellipsis; white-space: nowrap; }
  .cab-meta small { color: var(--text-secondary); font-size: 12px; }
  .cab-more { position: absolute; top: 4px; right: 4px; width: 30px; height: 30px; display: none; place-items: center; border: 0; border-radius: 50%; background: rgb(18 18 22 / .6); color: #fff; cursor: pointer; }
  .cab.is-grid .cab-sleeve:hover .cab-more, .cab.is-grid .cab-sleeve:focus-within .cab-more { display: grid; }

  .cab-foot { display: flex; align-items: center; gap: 12px; min-height: 30px; }
  .cab-hint { flex: 1; min-width: 0; color: var(--text-tertiary); font-size: 12px; }
  .cab-count { color: var(--text-secondary); font-size: 12px; font-variant-numeric: tabular-nums; }
  .cab-empty { padding: 40px 0; color: var(--text-secondary); font-size: 13px; }

  @media (prefers-reduced-motion: reduce) {
    .cab-sleeve { transition: none; }
  }
</style>
