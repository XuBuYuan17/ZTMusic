<script lang="ts">
  import type { Snippet } from 'svelte'
  import { tick } from 'svelte'
  import CoverImage from '../ui/CoverImage.svelte'
  import Icon from '../ui/Icon.svelte'
  import PlaylistMaterial from './PlaylistMaterial.svelte'
  import PlaylistCabinetHead from './PlaylistCabinetHead.svelte'
  import PlaylistCabinetList from './PlaylistCabinetList.svelte'

  export interface CabinetCard {
    id: string
    name: string
    cover: string
    count: number
    kind: 'owned' | 'saved' | 'bili'
  }

  export type CabinetMode = 'browse' | 'grid' | 'list'

  // 唱片柜模式共用一份卡片数据；列表模式单独排 DOM，其余模式用 transform 过渡避免封面闪烁。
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
    onCreate?: () => void
    onModeChange?: (mode: CabinetMode) => void
  } = $props()

  let createOpen = $state(false)

  let stage = $state<HTMLElement | null>(null)
  let width = $state(0)
  let cardWidth = $state(166)
  let stageHeight = $state(252)
  let dragOffset = $state(0)
  let dragging = $state(false)
  let skipClick = false
  let drag: { x: number; y: number; active: boolean } | null = null
  // 等返回焦点落定再开过渡，避免整叠卡片漂移。
  let settling = $state(true)

  const total = $derived(cards.length)
  const safeFocus = $derived(total ? Math.min(Math.max(focus, 0), total - 1) : 0)
  const isMobile = $derived(typeof document !== 'undefined' && document.documentElement.classList.contains('mobile-runtime'))

  const GAP = 14
  // 文字压到封面上了，这个值现在只当网格行间距用
  const LABEL_H = 12
  // 左右各留一点余量，卡片旋转后才不会被舞台/页边切掉
  const pad = $derived(isMobile ? 6 : 18)
  const spreadY = $derived(isMobile ? 2 : 3)
  const gridCols = $derived(isMobile
    ? Math.max(2, Math.min(3, Math.floor((width + GAP) / 132)))
    : Math.max(2, Math.min(4, Math.floor((width + GAP) / 176))))

  function setMode(next: CabinetMode): void {
    if (mode === next) return
    mode = next
    onModeChange?.(next)
    dragOffset = 0
    void tick().then(layout)
  }

  function move(step: number): void {
    if (!total || mode === 'grid' || mode === 'list') return
    focus = (safeFocus + step + total) % total
  }

  function layout(): void {
    const node = stage
    if (!node || mode === 'list') return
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
    // 桌面唱片柜放大封面，同时按实际容器宽度收缩，窄窗口不强行撑开。
    const cw = Math.min(isMobile ? 190 : 248, Math.floor(W * (isMobile ? 0.52 : 0.35)))
    cardWidth = cw
    // 文字压在封面上，高度只要「最远一张的纵向位移 + 封面 + 一点投影余量」，不留死空
    const top = isMobile ? 11 : 28
    const yMax = top + spreadY * 11
    stageHeight = Math.round(yMax + cw + (isMobile ? 8 : 24))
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
    // 优先让中心与邻居留在舞台内，中窄窗口压紧间距。
    const sideScale = isMobile ? 0.84 : 0.86
    const rotationSlack = cw * sideScale * 0.06
    const half = (W - cw) / 2 - pad - rotationSlack
    const stepFloor = isMobile ? 12 : cw * 0.34
    const step = Math.max(stepFloor, Math.min(cw * 0.82, half / spreadY))
    const fit = Math.max(1, Math.min(spreadY, Math.floor(half / step)))
    const shown = Math.max(-fit, Math.min(fit, d))
    // 仅中心卡跟手。
    const centered = shown === 0
    const x = W / 2 - cw / 2 + shown * step + (centered ? dragOffset : 0)
    const y = (isMobile ? 11 : 28) + Math.abs(shown) * 11
    const tilt = shown * 3 + (centered ? Math.max(-7, Math.min(7, dragOffset * 0.05)) : 0)
    const scale = centered ? 1 : Math.max(0.7, sideScale - Math.abs(shown) * 0.04)
    const hidden = Math.abs(d) > fit
    return `transform: translate(${x}px, ${y}px) rotate(${tilt}deg) scale(${scale}); opacity: ${hidden ? 0 : 1}; z-index: ${10 - Math.abs(shown)};${hidden ? ' pointer-events:none; visibility:hidden;' : ''}`
  }

  function activate(index: number, event: MouseEvent): void {
    if (skipClick) return
    const card = cards[index]
    if (!card) return
    if (mode === 'list') { focus = index; onOpen?.(card, event.currentTarget as HTMLElement); return }
    if (mode === 'grid') { onOpen?.(card, event.currentTarget as HTMLElement); return }
    if (index !== safeFocus) { focus = index; return }
    onOpen?.(card, event.currentTarget as HTMLElement)
  }

  function pointerDown(event: PointerEvent): void {
    if (mode === 'grid' || mode === 'list' || event.button !== 0) return
    if ((event.target as Element).closest('.cab-more')) return
    drag = { x: event.clientX, y: event.clientY, active: false }
  }

  // 跟手 1:1，越过约半张卡后加阻尼，防止把卡片拖出舞台太远
  function rubber(dx: number): number {
    const limit = Math.max(90, cardWidth * 0.6)
    const over = Math.abs(dx) - limit
    return over > 0 ? Math.sign(dx) * (limit + over * 0.3) : dx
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
    }
    if (drag.active) dragOffset = rubber(dx)
  }

  function pointerUp(): void {
    if (!drag) return
    const offset = dragOffset
    if (drag.active) {
      skipClick = true
      setTimeout(() => { skipClick = false }, 120)
      // 门槛按卡片宽度走：手上感觉是「推过 1/4 张」，而不是固定像素
      if (Math.abs(offset) > Math.max(26, cardWidth * 0.25)) move(offset < 0 ? 1 : -1)
      dragOffset = 0
    }
    drag = null
    dragging = false
  }

  let wheelAt = 0
  function wheel(event: WheelEvent): void {
    if (mode === 'grid' || mode === 'list') return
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

  // 缩放后补两帧重测宽度。
  $effect(() => {
    const nudge = () => requestAnimationFrame(() => requestAnimationFrame(layout))
    nudge()
    window.addEventListener('resize', nudge)
    return () => window.removeEventListener('resize', nudge)
  })

  // 等首屏数据/焦点落定后再打开定位过渡，避免返回时整叠卡片自己滑动
  $effect(() => {
    let frame = requestAnimationFrame(() => {
      frame = requestAnimationFrame(() => { settling = false })
    })
    return () => cancelAnimationFrame(frame)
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
<div class="cab" class:is-grid={mode === 'grid'} class:is-list={mode === 'list'} class:no-motion={settling} class:has-cards={total > 0}>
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
  {:else if mode === 'list'}
    <PlaylistCabinetList {cards} focus={safeFocus} {returnId} coverSize={isMobile ? 400 : 512} onActivate={activate} onManage={manage} />
  {:else}
    <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
    <!-- svelte-ignore a11y_no_static_element_interactions -->
    <!-- svelte-ignore a11y_no_noninteractive_tabindex -->
    <div class="cab-stage" class:dragging bind:this={stage} style={`height:${stageHeight}px; --cw:${cardWidth}px`}
      role="group" aria-label="私人歌单，左右键翻阅" tabindex="0"
      onpointerdown={pointerDown} onpointermove={pointerMove} onpointerup={pointerUp} onpointercancel={pointerUp}
      onwheel={wheel} onkeydown={keydown}>
      {#each cards as card, index (card.id)}
        <div class="cab-sleeve" class:focused={index === safeFocus} style={styleOf(index)}>
          <button type="button" class="cab-open" data-motion="card" data-card-id={card.id} tabindex={mode === 'grid' || index === safeFocus ? 0 : -1}
            aria-label={`打开${card.kind === 'bili' ? '收藏夹' : '歌单'} ${card.name}`}
            onclick={(event) => activate(index, event)}>
            <PlaylistMaterial>
              {#if card.cover}
                <CoverImage src={card.cover} size={isMobile ? 400 : 512} slot={card.id} returnTarget={!!returnId && returnId === card.id} />
              {:else}
                <Icon name="music" size={26} />
              {/if}
              <em class="cab-source" class:cab-source--bili={card.kind === 'bili'}><i aria-hidden="true"></i>{card.kind === 'bili' ? 'B站' : '网易云'}</em>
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

  /* PC 上按住封面拖会触发浏览器原生图片拖拽（pointerdown 后立刻 pointercancel），
     这样跟手就断了；禁掉原生拖拽和文字选中，两端手势才一致 */
  .cab-stage { position: relative; min-width: 0; touch-action: pan-y; overflow: clip; overflow-clip-margin: 18px; user-select: none; -webkit-user-drag: none; }
  .cab-stage :global(img) { -webkit-user-drag: none; }
  .cab-stage.dragging { cursor: grabbing; }
  .cab-sleeve { position: absolute; top: 0; left: 0; width: var(--cw); transition: transform 420ms cubic-bezier(.22,.78,.2,1), opacity 240ms ease; will-change: transform; }
  .cab-stage.dragging .cab-sleeve { transition: none; }
  .cab.no-motion .cab-sleeve { transition: none; }

  .cab-open { position: relative; display: block; width: 100%; padding: 0; border: 0; background: transparent; color: #fff; text-align: left; cursor: pointer; }
  .cab-source {
    position: absolute; top: 8px; left: 8px; z-index: 2; display: inline-flex; align-items: center; gap: 4px;
    padding: 1px 7px; border: 1px solid rgb(255 255 255 / .14); border-radius: 999px;
    background: rgb(10 10 12 / .58); color: rgb(255 255 255 / .88); font-size: 10px; font-style: normal; line-height: 1.5;
    backdrop-filter: blur(8px); -webkit-backdrop-filter: blur(8px);
  }
  .cab-source i { width: 5px; height: 5px; border-radius: 50%; background: var(--accent); }
  .cab-source--bili i { background: rgb(64 170 235); }
  .cab-meta { position: absolute; inset: auto 0 0 0; display: grid; gap: 1px; min-width: 0; padding: 22px 10px 9px; border-radius: 0 0 var(--radius-md) var(--radius-md); background: linear-gradient(180deg, transparent, rgb(12 12 14 / .78)); opacity: 0; transition: opacity 200ms ease; }
  .cab-sleeve.focused .cab-meta, .cab.is-grid .cab-meta { opacity: 1; }
  .cab-meta strong { overflow: hidden; color: #fff; font-size: 13px; font-weight: 500; line-height: 1.35; text-overflow: ellipsis; white-space: nowrap; }
  .cab-meta small { color: rgb(255 255 255 / .8); font-size: 12px; }
  .cab-more { position: absolute; top: 4px; right: 4px; width: 30px; height: 30px; display: none; place-items: center; border: 0; border-radius: 50%; background: rgb(18 18 22 / .6); color: #fff; cursor: pointer; }
  .cab.is-grid .cab-sleeve:hover .cab-more, .cab.is-grid .cab-sleeve:focus-within .cab-more { display: grid; }

  .cab-empty-slot { min-width: 0; }
  .cab:not(.is-grid):not(.is-list) .cab-sleeve:hover .cab-more,
  .cab:not(.is-grid):not(.is-list) .cab-sleeve:focus-within .cab-more { display: grid; }

  .cab-empty { display: grid; justify-items: start; gap: 12px; padding: 28px 0 8px; color: var(--text-secondary); font-size: 13px; }
  .cab-empty p { margin: 0; }
  .cab-empty__create { min-height: 34px; padding: 0 16px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text); font-size: 13px; cursor: pointer; transition: background-color 150ms ease; }
  .cab-empty__create:hover { background: var(--bg-hover); }

  /* 桌面唱片展台：静态主题材质，不叠加实时模糊或新动画。 */
  :global(html:not(.mobile-runtime)) .cab.has-cards:not(.is-grid):not(.is-list) .cab-stage {
    border-radius: var(--radius-xl);
    isolation: isolate;
    background:
      radial-gradient(ellipse at 50% 34%, color-mix(in srgb, var(--accent) 10%, transparent), transparent 60%),
      repeating-radial-gradient(circle at 92% 105%, transparent 0 18px, color-mix(in srgb, var(--text) 4%, transparent) 19px 20px),
      linear-gradient(155deg, var(--bg-elevated), var(--bg-layer));
    box-shadow: inset 0 0 0 1px var(--border);
  }
  :global(html:not(.mobile-runtime)) .cab:not(.is-grid):not(.is-list) .cab-meta { padding: 42px 16px 14px; }
  :global(html:not(.mobile-runtime)) .cab:not(.is-grid):not(.is-list) .cab-meta strong { font-size: 16px; }
  :global(html:not(.mobile-runtime)) .cab:not(.is-grid):not(.is-list) .cab-meta small { font-size: 13px; }
  :global(html:not(.mobile-runtime)) .cab.is-grid .cab-sleeve { border-radius: var(--radius-lg); }
  :global(html:not(.mobile-runtime)) .cab.is-grid .cab-open { border-radius: var(--radius-lg); box-shadow: var(--card-highlight); }
  :global(html:not(.mobile-runtime)) .cab.is-grid .cab-meta { padding: 28px 12px 10px; }

  @media (prefers-reduced-motion: reduce) {
    .cab-sleeve { transition: none; }
  }
</style>
