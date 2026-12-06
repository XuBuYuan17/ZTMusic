<script lang="ts">
  import { tick } from 'svelte'
  import CoverImage from '../ui/CoverImage.svelte'
  import Icon from '../ui/Icon.svelte'
  import PlaylistMaterial from './PlaylistMaterial.svelte'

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
    title = '私人歌单',
    createOptions = [],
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
    title?: string
    /** 多个新建入口时「+」先弹菜单，否则直接走 onCreate */
    createOptions?: Array<{ label: string; onSelect: () => void }>
    onOpen?: (card: CabinetCard, element: HTMLElement | null) => void
    onManage?: (card: CabinetCard, event: MouseEvent | KeyboardEvent) => void
    onCreate?: () => void
    onModeChange?: (mode: CabinetMode) => void
  } = $props()

  let createOpen = $state(false)

  function pickCreate(): void {
    if (createOptions.length > 1) { createOpen = !createOpen; return }
    onCreate?.()
  }

  let stage = $state<HTMLElement | null>(null)
  let width = $state(0)
  let cardWidth = $state(166)
  let stageHeight = $state(252)
  let dragOffset = $state(0)
  let dragging = $state(false)
  let skipClick = false
  let drag: { x: number; y: number; active: boolean } | null = null
  // 首帧不发定位过渡：卡片从详情页返回时焦点/数据是异步到位的，
  // 让 sleeve 从旧位置滑过去看起来就是「整叠卡片在漂」
  let settling = $state(true)

  const total = $derived(cards.length)
  const safeFocus = $derived(total ? Math.min(Math.max(focus, 0), total - 1) : 0)
  const isMobile = $derived(typeof document !== 'undefined' && document.documentElement.classList.contains('mobile-runtime'))

  const GAP = 14
  // 文字压到封面上了，这个值现在只当网格行间距用
  const LABEL_H = 12
  // 左右各留一点余量，卡片旋转后才不会被舞台/页边切掉
  const pad = $derived(isMobile ? 6 : 18)
  const spread = $derived(isMobile ? 2 : 3)
  // 翻阅模式左右各摆几张：手机上也摆到「中央 + 左右各 2 张」，少于 5 张太空
  const spreadY = $derived(isMobile ? 2 : 3)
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
    // 桌面唱片柜放大封面，同时按实际容器宽度收缩，窄窗口不强行撑开。
    const cw = Math.min(isMobile ? 190 : 248, Math.floor(W * (isMobile ? 0.52 : 0.35)))
    cardWidth = cw
    // 文字压在封面上，高度只要「最远一张的纵向位移 + 封面 + 一点投影余量」，不留死空
    const top = mode === 'browse' ? (isMobile ? 11 : 28) : (isMobile ? 21 : 38)
    const yMax = mode === 'browse' ? top + spreadY * 11 : top + spread * 4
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
    if (mode === 'stack') {
      // 只摆左右各 spread 张，剩下的收在牌堆里：位置也钳到最外那一张，
      // 否则 hidden 的卡还按 d*step 铺到几万像素外，页面会多出一截横向滚动
      const step = Math.min(28, Math.max(8, (W - cw - pad * 2) / (spread * 2)))
      const fit = Math.max(1, Math.min(spread, Math.floor((W / 2 - cw / 2 - pad) / step)))
      const shown = Math.max(-fit, Math.min(fit, d))
      const x = W / 2 - cw / 2 + shown * step
      const y = (isMobile ? 21 : 38) + Math.abs(shown) * 4
      const hidden = Math.abs(d) > fit
      return `transform: translate(${x}px, ${y}px) rotate(${shown * 9}deg) scale(${1 - Math.abs(shown) * 0.035}); opacity: ${hidden ? 0 : 1}; z-index: ${10 - Math.abs(shown)};${hidden ? ' pointer-events:none; visibility:hidden;' : ''}`
    }
    // 翻阅：先保证「中央卡 + 左右邻居」都落在舞台内，再考虑纵向层次。
    // 半宽不够铺开时把间距压紧（卡片像手牌那样叠一点），这样中等宽度也能露出左右各 2~3 张，
    // 而不是只剩最近的一张。手机上下限放到 12px：卡大、间距小，5 张才都露得出来。
    const sideScale = isMobile ? 0.84 : 0.86
    const rotationSlack = cw * sideScale * 0.06
    const half = (W - cw) / 2 - pad - rotationSlack
    const stepFloor = isMobile ? 12 : cw * 0.34
    const step = Math.max(stepFloor, Math.min(cw * 0.82, half / spreadY))
    const fit = Math.max(1, Math.min(spreadY, Math.floor(half / step)))
    const shown = Math.max(-fit, Math.min(fit, d))
    // 拖拽只跟手当前这张，后面的牌不动：整扇一起漂像在拖动一张画，
    // 只有中间那张跟手才像手机上的翻页。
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
      if (mode === 'stack') setMode('browse')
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

  // 窗口缩放时容器宽度要等浏览器重排完才准，补两帧再量一次，
  // 否则卡片会按旧宽度摆到舞台外面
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

<div class="cab" class:is-grid={mode === 'grid'} class:no-motion={settling} class:has-cards={total > 0}>
  <div class="cab-head">
    <div class="cab-title">
      <h2>{title}</h2>
      {#if total > 0}<small>{String(total).padStart(2, '0')}</small>{/if}
    </div>
    <div class="cab-tools">
      {#if total > 1}
      <div class="cab-modes" role="group" aria-label="歌单视图">
        <button type="button" class:active={mode === 'stack'} title="收纳" aria-label="收纳" aria-pressed={mode === 'stack'} onclick={() => setMode('stack')}><Icon name="queue" size={16} /></button>
        <button type="button" class:active={mode === 'browse'} title="翻阅" aria-label="翻阅" aria-pressed={mode === 'browse'} onclick={() => setMode('browse')}><Icon name="list" size={16} /></button>
        <button type="button" class:active={mode === 'grid'} title="网格" aria-label="网格" aria-pressed={mode === 'grid'} onclick={() => setMode('grid')}><Icon name="grid" size={16} /></button>
      </div>
      {/if}
      {#if onCreate}
        <button type="button" class="cab-create" title={createOptions.length > 1 ? '新建' : '新建歌单'} aria-label={createOptions.length > 1 ? '新建' : '新建歌单'} aria-expanded={createOptions.length > 1 ? createOpen : undefined} onclick={pickCreate}><Icon name="add" size={17} /></button>
      {/if}
      {#if createOpen && createOptions.length > 1}
        <div class="cab-create-menu" role="menu">
          {#each createOptions as option (option.label)}
            <button type="button" role="menuitem" onclick={() => { createOpen = false; option.onSelect() }}>{option.label}</button>
          {/each}
        </div>
      {/if}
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
        <button type="button" class="cab-open" data-motion="card" data-card-id={card.id} tabindex={mode === 'grid' || index === safeFocus ? 0 : -1}
          aria-label={`打开${card.kind === 'bili' ? '收藏夹' : '歌单'} ${card.name}`}
          onclick={(event) => activate(index, event)}>
          <PlaylistMaterial>
            {#if card.cover}
              <CoverImage src={card.cover} size={isMobile ? 400 : 512} slot={card.id} returnTarget={!!returnId && returnId === card.id} />
            {:else}
              <Icon name="music" size={26} />
            {/if}
            {#if card.kind === 'bili'}
              <em class="cab-badge" aria-hidden="true"><Icon name="bilibili" size={12} strokeWidth={2.2} /></em>
            {/if}
            <span class="cab-meta">
              <strong>{card.name}</strong>
              <small>{card.count} 首</small>
            </span>
          </PlaylistMaterial>
        </button>
        <button type="button" class="cab-more" title="歌单操作" aria-label={`更多操作 ${card.name}`} tabindex="0" onclick={(event) => manage(event, card)}><Icon name="more" size={16} /></button>
      </div>
    {:else}
      <div class="cab-empty">
        <p>还没有歌单</p>
        {#if onCreate}<button type="button" class="cab-empty__create" onclick={() => onCreate?.()}>新建歌单</button>{/if}
      </div>
    {/each}
  </div>
</div>

<style>
  .cab { display: grid; gap: 12px; min-width: 0; }
  .cab-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  .cab-title { display: flex; align-items: baseline; gap: 8px; min-width: 0; }
  .cab-title h2 { margin: 0; font-size: 21px; line-height: 1.3; }
  .cab-title small { color: var(--text-tertiary); font-size: 12px; font-variant-numeric: tabular-nums; }
  .cab-tools { position: relative; display: flex; align-items: center; gap: 8px; }
  .cab-modes { display: flex; gap: 2px; padding: 2px; border: 1px solid var(--border); border-radius: 999px; background: var(--bg-surface); }
  .cab-modes button { width: 32px; height: 28px; display: grid; place-items: center; border: 0; border-radius: 999px; background: transparent; color: var(--text-tertiary); cursor: pointer; transition: background-color 140ms ease, color 140ms ease; }
  .cab-modes button:hover { color: var(--text); }
  .cab-modes button.active { background: var(--bg-elevated); color: var(--text); }
  .cab-create { width: 34px; height: 34px; display: grid; place-items: center; border: 0; border-radius: 50%; background: var(--accent-bg); color: var(--accent); cursor: pointer; }
  .cab-create:hover { background: color-mix(in srgb, var(--accent) 18%, var(--bg-surface)); }
  .cab-create-menu { position: absolute; top: calc(100% + 6px); right: 0; z-index: 30; display: grid; gap: 2px; min-width: 156px; padding: 6px; border: 1px solid var(--border); border-radius: var(--radius-md); background: var(--bg-elevated); box-shadow: var(--shadow-lg); }
  .cab-create-menu button { min-height: 34px; padding: 0 10px; border: 0; border-radius: var(--radius-sm); background: transparent; color: var(--text); font-size: 13px; text-align: left; cursor: pointer; }
  .cab-create-menu button:hover { background: var(--bg-hover); }

  /* PC 上按住封面拖会触发浏览器原生图片拖拽（pointerdown 后立刻 pointercancel），
     这样跟手就断了；禁掉原生拖拽和文字选中，两端手势才一致 */
  .cab-stage { position: relative; min-width: 0; touch-action: pan-y; overflow: clip; overflow-clip-margin: 18px; user-select: none; -webkit-user-drag: none; }
  .cab-stage :global(img) { -webkit-user-drag: none; }
  .cab-stage.dragging { cursor: grabbing; }
  .cab-sleeve { position: absolute; top: 0; left: 0; width: var(--cw); transition: transform 420ms cubic-bezier(.22,.78,.2,1), opacity 240ms ease; will-change: transform; }
  .cab-stage.dragging .cab-sleeve { transition: none; }
  .cab.no-motion .cab-sleeve { transition: none; }

  .cab-open { position: relative; display: block; width: 100%; padding: 0; border: 0; background: transparent; color: #fff; text-align: left; cursor: pointer; }
  .cab-badge { position: absolute; top: 7px; left: 7px; width: 18px; height: 18px; display: grid; place-items: center; border-radius: var(--radius-xs); background: rgb(251 114 153 / .92); color: #fff; font-style: normal; }
  .cab-meta { position: absolute; inset: auto 0 0 0; display: grid; gap: 1px; min-width: 0; padding: 22px 10px 9px; border-radius: 0 0 var(--radius-md) var(--radius-md); background: linear-gradient(180deg, transparent, rgb(12 12 14 / .78)); opacity: 0; transition: opacity 200ms ease; }
  .cab-sleeve.focused .cab-meta, .cab.is-grid .cab-meta { opacity: 1; }
  .cab-meta strong { overflow: hidden; color: #fff; font-size: 13px; font-weight: 500; line-height: 1.35; text-overflow: ellipsis; white-space: nowrap; }
  .cab-meta small { color: rgb(255 255 255 / .8); font-size: 12px; }
  .cab-more { position: absolute; top: 4px; right: 4px; width: 30px; height: 30px; display: none; place-items: center; border: 0; border-radius: 50%; background: rgb(18 18 22 / .6); color: #fff; cursor: pointer; }
  .cab.is-grid .cab-sleeve:hover .cab-more, .cab.is-grid .cab-sleeve:focus-within .cab-more { display: grid; }

  .cab-empty { display: grid; justify-items: start; gap: 12px; padding: 28px 0 8px; color: var(--text-secondary); font-size: 13px; }
  .cab-empty p { margin: 0; }
  .cab-empty__create { min-height: 34px; padding: 0 16px; border: 1px solid var(--border); border-radius: 999px; background: transparent; color: var(--text); font-size: 13px; cursor: pointer; transition: background-color 150ms ease; }
  .cab-empty__create:hover { background: var(--bg-hover); }

  /* 桌面唱片展台：静态主题材质，不叠加实时模糊或新动画。 */
  :global(html:not(.mobile-runtime)) .cab.has-cards:not(.is-grid) .cab-stage {
    border-radius: var(--radius-xl);
    isolation: isolate;
    background:
      radial-gradient(ellipse at 50% 34%, color-mix(in srgb, var(--accent) 10%, transparent), transparent 60%),
      repeating-radial-gradient(circle at 92% 105%, transparent 0 18px, color-mix(in srgb, var(--text) 4%, transparent) 19px 20px),
      linear-gradient(155deg, var(--bg-elevated), var(--bg-layer));
    box-shadow: inset 0 0 0 1px var(--border);
  }
  :global(html:not(.mobile-runtime)) .cab:not(.is-grid) .cab-meta { padding: 42px 16px 14px; }
  :global(html:not(.mobile-runtime)) .cab:not(.is-grid) .cab-meta strong { font-size: 16px; }
  :global(html:not(.mobile-runtime)) .cab:not(.is-grid) .cab-meta small { font-size: 13px; }

  @media (prefers-reduced-motion: reduce) {
    .cab-sleeve { transition: none; }
  }
</style>
