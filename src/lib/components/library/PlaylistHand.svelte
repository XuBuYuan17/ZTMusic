<script lang="ts">
  import { onDestroy, onMount } from 'svelte'
  import CoverImage from '../ui/CoverImage.svelte'
  import Icon from '../ui/Icon.svelte'
  import { useLayoutSurface } from '../../app/layout-surface.ts'
  const layoutSurface = useLayoutSurface()
  import { createHandDeck, type HandDeckHost } from './hand-deck.ts'
  import { formatUpdated, type HandEnterMap } from './hand-motion.ts'
  import { isWindowHidden, onHibernationChange } from '../../app/idle-hibernation.ts'
  import { preloadCover } from '../../utils/image.ts'
  import neteaseIcon from '../../../assets/brands/netease-music.png'
  import bilibiliIcon from '../../../assets/brands/bilibili.png'

  export interface HandCard {
    id: string
    name: string
    cover: string
    count: number
    kind: 'owned' | 'saved' | 'bili'
    updated?: number
    /** 覆盖默认的「N 首 · 更新时间」信息行 */
    meta?: string
  }

  let {
    cards = [],
    focus = $bindable(0),
    returnId = '',
    enterFrom = null,
    localKeys = false,
    onOpen,
    onManage,
    onPlay,
  }: {
    cards: HandCard[]
    focus?: number
    returnId?: string
    enterFrom?: HandEnterMap | null
    /** 同页有多副手牌时把方向键限制在手牌聚焦范围内 */
    localKeys?: boolean
    onOpen?: (card: HandCard, element: HTMLElement | null) => void
    onManage?: (card: HandCard, event: MouseEvent) => void
    onPlay?: (card: HandCard) => void
  } = $props()

  const total = $derived(cards.length)
  const safeFocus = $derived(total ? Math.min(Math.max(focus, 0), total - 1) : 0)
  const activeCard = $derived(cards[safeFocus] ?? null)
  const isMobile = $derived(layoutSurface() === 'mobile')

  let stage = $state<HTMLElement | null>(null)
  let orbPrimary = $state<HTMLElement | null>(null)
  let orbSecondary = $state<HTMLElement | null>(null)
  let entering = $state(false)
  let enterTimer: ReturnType<typeof setTimeout> | undefined
  let raf = 0
  let lastFrame = 0
  let lastProbe = -Infinity
  let onStage = false
  let probeTimer: ReturnType<typeof setTimeout> | undefined
  let destroyed = false
  const PROBE_INTERVAL = 250

  function wake(): void {
    if (raf || destroyed || isWindowHidden()) return
    raf = requestAnimationFrame(frame)
  }

  const host: HandDeckHost = {
    stage: () => stage,
    cards: () => cards,
    focus: () => safeFocus,
    setFocus: (index) => { focus = Math.max(0, Math.min(total - 1, index)) },
    isMobile: () => isMobile,
    orbs: () => ({ primary: orbPrimary, secondary: orbSecondary }),
    open: () => openCentered(),
    wake,
  }
  const deck = createHandDeck(host)

  $effect(() => {
    const list = cards
    const center = safeFocus
    const size = isMobile ? 400 : 512
    let cancelled = false
    const run = () => {
      if (cancelled) return
      for (const offset of [1, -1, 2, 3]) {
        const card = list[center + offset]
        if (card?.cover) void preloadCover(card.cover, size)
      }
    }
    const cleanup = typeof requestIdleCallback === 'function'
      ? cancelIdleCallback.bind(window, requestIdleCallback(run, { timeout: 900 }))
      : clearTimeout.bind(window, setTimeout(run, 200))
    return () => { cancelled = true; cleanup() }
  })

  function goTo(index: number): void {
    if (!total) return
    focus = Math.max(0, Math.min(total - 1, index))
  }

  function openCard(index: number, event?: MouseEvent): void {
    const card = cards[index]
    if (!card || entering) return
    entering = true
    deck.tuck()
    clearTimeout(enterTimer)
    enterTimer = setTimeout(() => { entering = false; deck.resetTuck() }, 900)
    onOpen?.(card, (event?.currentTarget as HTMLElement | null) ?? null)
  }

  function openCentered(): void {
    if (entering || !total) return
    deck.clearClickSuppress()
    const button = stage?.children[safeFocus]?.querySelector<HTMLButtonElement>('.hand-open')
    if (button) button.click()
    else openCard(safeFocus)
  }

  function cardClick(index: number, event: MouseEvent): void {
    if (deck.ignoreClick()) return
    if (index !== safeFocus) { focus = index; return }
    openCard(index, event)
  }

  function manage(event: MouseEvent, card: HandCard): void {
    event.preventDefault()
    event.stopPropagation()
    onManage?.(card, event)
  }

  function play(): void {
    if (!activeCard) return
    onPlay?.(activeCard)
    openCentered()
  }

  let currentSignature = ''
  let handledReturnRid = ''
  let lastEnterFrom: HandEnterMap | null = null
  $effect(() => {
    const signature = cards.map(card => card.id).join('\u0001')
    const rid = returnId
    const morph = enterFrom
    if (!rid) handledReturnRid = ''
    if (morph && morph !== lastEnterFrom) {
      lastEnterFrom = morph
      currentSignature = signature
      entering = false
      if (rid) handledReturnRid = rid
      deck.enterFrom(morph, signature)
      return
    }
    const canReturn = !!rid && cards.some(card => card.id === rid)
    if (canReturn && handledReturnRid !== rid) {
      handledReturnRid = rid
      currentSignature = signature
      entering = false
      deck.returnTo(rid, signature)
      return
    }
    if (signature !== currentSignature) {
      currentSignature = signature
      deck.sync(signature)
    }
  })

  function frame(now: number): void {
    raf = 0
    if (isWindowHidden()) { lastFrame = 0; return }
    // offsetParent 是强制布局读，降到 4Hz 探测；其余帧复用上一次结果
    if (now - lastProbe >= PROBE_INTERVAL) {
      lastProbe = now
      onStage = !!stage && stage.offsetParent !== null
    }
    if (!onStage) {
      lastFrame = 0
      clearTimeout(probeTimer)
      probeTimer = setTimeout(() => { probeTimer = undefined; wake() }, PROBE_INTERVAL)
      return
    }
    const dt = Math.min(0.032, Math.max(0.001, (now - (lastFrame || now)) / 1000))
    lastFrame = now
    // 静止时停表，避免资料库页常驻 rAF 持续重写卡片样式。
    if (deck.tick(now, dt)) raf = requestAnimationFrame(frame)
    else lastFrame = 0
  }

  let wakeGate: (() => void) | null = null
  function onVisibilityChange(): void { if (!isWindowHidden()) wake() }
  onMount(() => {
    wake()
    document.addEventListener('visibilitychange', onVisibilityChange)
    wakeGate = onHibernationChange(() => wake())
  })

  onDestroy(() => {
    destroyed = true
    cancelAnimationFrame(raf)
    raf = 0
    clearTimeout(probeTimer)
    probeTimer = undefined
    document.removeEventListener('visibilitychange', onVisibilityChange)
    wakeGate?.()
    wakeGate = null
    clearTimeout(enterTimer)
    deck.destroy()
  })

  $effect(() => {
    void safeFocus
    wake()
  })

  $effect(() => {
    const onKey = (event: KeyboardEvent) => {
      if (localKeys) {
        const node = stage
        const active = document.activeElement
        const inside = !!node && ((event.target instanceof Node && node.contains(event.target)) || (active instanceof Node && node.contains(active)))
        if (!inside) return
      }
      deck.keydown(event)
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  })

  $effect(() => {
    if (!returnId) return
    clearTimeout(enterTimer)
    entering = false
  })
</script>

{#if total > 0}
  <div class="hand-shell" class:is-tucked={entering}>
    <div class="hand-ambient" aria-hidden="true">
      <span class="hand-orb hand-orb--a" bind:this={orbPrimary}></span>
      <span class="hand-orb hand-orb--b" bind:this={orbSecondary}></span>
    </div>
    <div class="hand-stage-wrap">
      <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
      <!-- svelte-ignore a11y_no_static_element_interactions -->
      <!-- svelte-ignore a11y_no_noninteractive_tabindex -->
      <div class="hand-stage" bind:this={stage} role="group" aria-label="歌单手牌，左右键翻阅" tabindex="0"
        onpointerdown={(event) => deck.pointerDown(event)}
        onpointermove={(event) => deck.pointerMove(event)}
        onpointerup={(event) => deck.pointerUp(event)}
        onpointercancel={(event) => deck.pointerUp(event, true)}
        onpointerleave={() => deck.pointerLeave()}>
        {#each cards as card, index (card.id)}
          <div class="hand-card" data-index={index}>
            <button type="button" class="hand-open" data-motion="card" data-card-id={card.id}
              tabindex={index === safeFocus ? 0 : -1}
              aria-label={`打开${card.kind === 'bili' ? '收藏夹' : '歌单'} ${card.name}`}
              onclick={(event) => cardClick(index, event)}>
              <span class="hand-cover">
                {#if card.cover}
                  <CoverImage src={card.cover} size={isMobile ? 400 : 512} slot={card.id} returnTarget={!!returnId && returnId === card.id} />
                {:else}
                  <Icon name="music" size={26} />
                {/if}
                <span class="hand-sheen" aria-hidden="true"></span>
                <span class="hand-dim" aria-hidden="true"></span>
                <em class="hand-source" class:hand-source--bili={card.kind === 'bili'} title={card.kind === 'bili' ? 'B站' : '网易云音乐'}>
                  <img src={card.kind === 'bili' ? bilibiliIcon : neteaseIcon} alt="" loading="lazy" decoding="async" />
                </em>
                <span class="hand-enter-hint">点击进入歌单</span>
              </span>
            </button>
            {#if onManage}<button type="button" class="hand-more" title="歌单操作" aria-label={`更多操作 ${card.name}`} onclick={(event) => manage(event, card)}><Icon name="more" size={16} /></button>{/if}
          </div>
        {/each}
      </div>
    </div>
    <footer class="hand-info">
      {#key safeFocus}
        <div class="hand-info__main" aria-live="polite">
          <h3 class="hand-info__title">{activeCard?.name ?? ''}</h3>
          <div class="hand-info__meta">
            <span class="hand-pill">
              <span class="hand-dot" class:hand-dot--bili={activeCard?.kind === 'bili'}></span>
              {activeCard?.kind === 'bili' ? 'B站' : '网易云音乐'}
            </span>
            <span>{activeCard?.meta || `${activeCard?.count ?? 0} 首 · ${formatUpdated(activeCard?.updated)}`}</span>
          </div>
        </div>
      {/key}
      <div class="hand-actions">
        <button type="button" class="hand-cta hand-cta--play" disabled={!activeCard} onclick={play}>
          <Icon name="play" size={14} fill="currentColor" /><span>播放歌单</span>
        </button>
        <button type="button" class="hand-cta hand-cta--open" onclick={openCentered}>打开歌单</button>
      </div>
      <div class="hand-dots" role="group" aria-label="歌单分页">
        {#each cards as card, index (card.id)}
          <button type="button" class="hand-dot-btn" class:active={index === safeFocus}
            aria-label={`切换到 ${card.name}`} aria-current={index === safeFocus ? 'true' : undefined}
            onclick={() => goTo(index)}></button>
        {/each}
      </div>
    </footer>
  </div>
{/if}

<style>
  .hand-shell { position: relative; display: grid; gap: 6px; min-width: 0; isolation: isolate; }
  .hand-ambient { position: absolute; inset: -20px -10px auto; height: 300px; z-index: 0; overflow: hidden; pointer-events: none; opacity: .55; filter: blur(64px); }
  :global(html.mobile-runtime) .hand-ambient { display: none; }
  :global(html.mobile-runtime) .hand-enter-hint { background: var(--md-container-high, var(--bg-elevated)); backdrop-filter: none; -webkit-backdrop-filter: none; }
  :global(html.mobile-runtime) .hand-cta--open { background: var(--md-container-high, var(--bg-elevated)); backdrop-filter: none; -webkit-backdrop-filter: none; }
  .hand-orb { position: absolute; width: 240px; height: 240px; border-radius: 50%; opacity: .4; }
  .hand-orb--a { left: 18%; top: 8%; }
  .hand-orb--b { right: 16%; top: 22%; }
  .hand-stage-wrap { position: relative; z-index: 1; display: flex; align-items: center; justify-content: center; min-height: 340px; }
  .hand-stage { position: relative; width: 100%; height: 340px; overflow: hidden; touch-action: pan-y; user-select: none; -webkit-user-drag: none; cursor: default; outline: none; border-radius: var(--radius-xl); isolation: isolate; background: radial-gradient(64% 76% at 26% 30%, var(--hand-glow-a, transparent), transparent 72%), radial-gradient(62% 78% at 74% 46%, var(--hand-glow-b, transparent), transparent 74%), radial-gradient(ellipse at 50% 34%, var(--accent-bg), transparent 60%), repeating-radial-gradient(circle at 92% 105%, transparent 0 18px, var(--bg-hover) 19px 20px), linear-gradient(155deg, var(--bg-elevated), var(--bg-layer)); box-shadow: inset 0 0 0 1px var(--border), inset 0 1px 0 rgb(255 255 255 / .06), 0 16px 36px rgb(0 0 0 / .10); }
  .hand-stage :global(img) { -webkit-user-drag: none; }
  :global(.hand-stage.is-dragging) { cursor: grabbing; }
  .hand-stage:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; border-radius: var(--radius-xl); }
  .hand-card { position: absolute; left: 50%; top: 50%; width: 224px; height: 224px; margin: -112px 0 0 -112px; border-radius: var(--radius-lg); transform-origin: center 115%; }
  .hand-stage.is-dragging .hand-card { will-change: transform, opacity; }
  .hand-open { position: relative; display: block; width: 100%; height: 100%; padding: 0; border: 0; border-radius: inherit; background: transparent; color: #fff; text-align: left; cursor: pointer; }
  .hand-open:focus-visible { outline: 2px solid var(--accent); outline-offset: 3px; }
  .hand-cover { position: relative; display: grid; place-items: center; width: 100%; height: 100%; overflow: hidden; border-radius: inherit; background: var(--bg-elevated); color: var(--text-tertiary); box-shadow: 0 24px 48px rgb(0 0 0 / .48), 0 6px 16px rgb(0 0 0 / .28), inset 0 1px 0 rgb(255 255 255 / .24), inset 0 0 0 1px rgb(255 255 255 / .12); transition: box-shadow .18s ease, transform .14s cubic-bezier(.22,1,.36,1); }
  .hand-open:active .hand-cover { transform: scale(.982); }
  :global(.hand-card.is-hovered) .hand-cover { box-shadow: 0 26px 52px rgb(0 0 0 / .52), 0 0 0 1px rgb(255 255 255 / .4), 0 0 22px rgb(255 255 255 / .1), inset 0 1px 0 rgb(255 255 255 / .38); }
  .hand-cover :global(.cover-img), .hand-cover :global(.cover-base) { width: 100%; height: 100%; object-fit: cover; display: block; }
  .hand-sheen { position: absolute; inset: 0; z-index: 1; pointer-events: none; border-radius: inherit; background: linear-gradient(125deg, rgb(255 255 255 / .22) 0%, rgb(255 255 255 / .04) 35%, transparent 54%, rgb(0 0 0 / .2) 100%); opacity: .82; transition: opacity .22s ease; }
  .hand-dim { position: absolute; inset: 0; z-index: 1; pointer-events: none; border-radius: inherit; background: #000; opacity: 0; }
  :global(.hand-card.is-hovered) .hand-sheen { opacity: 1; }
  .hand-source { position: absolute; right: 8px; bottom: 8px; z-index: 2; display: grid; place-items: center; width: 34px; height: 34px; border-radius: var(--radius-sm); overflow: hidden; pointer-events: none; background: rgb(18 18 22 / .55); box-shadow: 0 1px 4px rgb(0 0 0 / .3); font-style: normal; line-height: 0; }
  .hand-source--bili { background: linear-gradient(160deg, #ff6f9f, #f84f85); }
  .hand-source img { width: 80%; height: 80%; display: block; object-fit: contain; }
  .hand-source--bili img { width: 68%; height: 68%; filter: brightness(0) invert(1); }
  .hand-enter-hint { position: absolute; left: 50%; bottom: 14px; z-index: 3; transform: translateX(-50%) translateY(8px); padding: 6px 13px; border-radius: 999px; background: color-mix(in srgb, var(--bg-elevated) 68%, transparent); backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px); border: 1px solid rgb(255 255 255 / .22); color: #fff; font-size: 12px; font-weight: 500; white-space: nowrap; opacity: 0; pointer-events: none; box-shadow: 0 8px 20px rgb(0 0 0 / .38); transition: opacity .22s ease, transform .26s cubic-bezier(.22,1,.36,1); }
  :global(html.mobile-runtime) .hand-enter-hint { backdrop-filter: none; -webkit-backdrop-filter: none; background: color-mix(in srgb, var(--bg-elevated) 88%, transparent); }
  :global(.hand-card.is-center-hovered) .hand-enter-hint { opacity: 1; transform: translateX(-50%) translateY(0); }
  .hand-more { position: absolute; top: 6px; right: 6px; z-index: 4; display: none; place-items: center; width: 30px; height: 30px; border: 0; border-radius: 50%; background: rgb(18 18 22 / .6); color: #fff; cursor: pointer; }
  .hand-card:hover .hand-more, .hand-card:focus-within .hand-more { display: grid; }
  .hand-shell.is-tucked .hand-info { opacity: 0; pointer-events: none; transform: translateY(12px); }
  .hand-info { position: relative; z-index: 2; display: flex; flex-direction: column; align-items: center; gap: 10px; padding: 0 24px 10px; text-align: center; transition: opacity .24s ease, transform .28s cubic-bezier(.22,1,.36,1); }
  .hand-info__main { display: grid; justify-items: center; gap: 6px; max-width: 560px; animation: hand-info-in .28s cubic-bezier(.22,1,.36,1) both; }
  @keyframes hand-info-in { from { opacity: 0; transform: translateY(6px); } to { opacity: 1; transform: translateY(0); } }
  .hand-info__title { margin: 0; color: var(--text); font-size: 20px; font-weight: 700; line-height: 1.3; text-wrap: balance; display: -webkit-box; line-clamp: 2; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
  .hand-info__meta { display: flex; align-items: center; justify-content: center; flex-wrap: wrap; gap: 8px 10px; color: var(--text-secondary); font-size: 13px; font-variant-numeric: tabular-nums; }
  .hand-pill { display: inline-flex; align-items: center; gap: 6px; padding: 3px 10px; border-radius: 999px; background: color-mix(in srgb, var(--text) 7%, transparent); border: 1px solid color-mix(in srgb, var(--text) 12%, transparent); color: var(--text); font-size: 12px; font-weight: 500; }
  .hand-dot { width: 6px; height: 6px; border-radius: 999px; background: #ec4141; box-shadow: 0 0 6px rgb(236 65 65 / .7); }
  .hand-dot--bili { background: #fb7299; box-shadow: 0 0 6px rgb(251 114 153 / .7); }
  .hand-actions { display: flex; align-items: center; justify-content: center; gap: 10px; margin-top: 2px; }
  .hand-cta { height: 40px; padding: 0 22px; border-radius: 999px; display: inline-flex; align-items: center; justify-content: center; gap: 7px; font-size: 13px; font-weight: 500; cursor: pointer; transition: transform .14s cubic-bezier(.22,1,.36,1), background-color .16s ease, filter .16s ease; }
  .hand-cta:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .hand-cta:hover { transform: scale(1.03); }
  .hand-cta:active { transform: scale(.96); }
  .hand-cta--play { border: 0; background: var(--accent); color: #fff; box-shadow: 0 10px 26px color-mix(in srgb, var(--accent) 36%, transparent); }
  .hand-cta--play:hover { filter: brightness(1.08); }
  .hand-cta--open { border: 1px solid color-mix(in srgb, var(--text) 14%, transparent); background: color-mix(in srgb, var(--bg-elevated) 60%, transparent); backdrop-filter: blur(14px); -webkit-backdrop-filter: blur(14px); color: var(--text); }
  .hand-cta--open:hover { background: color-mix(in srgb, var(--bg-elevated) 80%, transparent); }
  .hand-dots { display: flex; flex-wrap: wrap; align-items: center; justify-content: center; gap: 6px; max-width: 560px; margin-top: 2px; }
  .hand-dot-btn { width: 6px; height: 6px; padding: 0; border: 0; border-radius: 999px; background: color-mix(in srgb, var(--text) 24%, transparent); cursor: pointer; transition: width .28s cubic-bezier(.22,1,.36,1), background-color .22s ease; }
  .hand-dot-btn:hover { background: color-mix(in srgb, var(--text) 50%, transparent); }
  .hand-dot-btn.active { width: 22px; background: var(--text); }
  :global(html.mobile-runtime) .hand-stage-wrap { min-height: 280px; }
  :global(html.mobile-runtime) .hand-stage { height: 280px; }
  :global(html.mobile-runtime) .hand-card { width: 184px; height: 184px; margin: -92px 0 0 -92px; }
  :global(html.mobile-runtime) .hand-info { padding: 0 16px 8px; }
  :global(html.mobile-runtime) .hand-info__title { font-size: 17px; }
  :global(html.mobile-runtime) .hand-actions { width: 100%; }
  :global(html.mobile-runtime) .hand-cta { flex: 1; max-width: 220px; padding: 0 16px; }
  @media (prefers-reduced-motion: reduce) { .hand-enter-hint, .hand-info, .hand-cta, .hand-dot-btn { transition: none; } .hand-info__main { animation: none; } }
</style>
