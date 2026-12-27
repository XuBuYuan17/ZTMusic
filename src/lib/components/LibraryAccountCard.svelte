<script lang="ts">
  import { onDestroy } from 'svelte'
  import { containerClasses } from '../app/container-classes.ts'
  import ProfileAvatar from './ui/ProfileAvatar.svelte'
  import IdentityBadge from './ui/IdentityBadge.svelte'
  import StatGrid from './ui/StatGrid.svelte'

  type StatItem = { label: string; value: string }
  type BiliCard = {
    state: 'loading' | 'ready' | 'loggedOut' | 'error'
    name?: string
    avatarUrl?: string
    level?: number | null
    signature?: string
    following?: string
    fans?: string
    folders?: string
    onOpen?: () => void
  }

  let { profile, follow, fans, stats, connections = [], bili, onOpenIdentity }: {
    profile: { nickname: string; avatarUrl: string; identityLabel: string; signature: string; level: number | null }
    follow: string
    fans: string
    stats: StatItem[]
    /** 已连接的音乐服务：切换资料卡，未接入的平台跳到音源设置 */
    connections?: { id: string; label: string; connected: boolean; detail?: string; onOpen?: () => void }[]
    /** B 站资料卡，左右滑动切换 */
    bili?: BiliCard
    onOpenIdentity?: () => void
  } = $props()

  const platforms = [
    { id: 'netease', label: '网易云', slide: 0 },
    { id: 'bilibili', label: 'B站', slide: 1 },
  ] as const
  const prefersReducedMotion = typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches

  let slide = $state(0)
  let avatarPlatform = $state<'netease' | 'bilibili'>('netease')
  let avatarFlipping = $state(false)
  let statsShown = $state<StatItem[]>([])
  let dragX = 0
  let drag: { id: number; x: number; y: number; width: number; axis: '' | 'x' } | null = null
  let suppressClick = false
  let avatarTimer: ReturnType<typeof setTimeout> | undefined
  let statsFrame = 0
  let statsKey = ''

  const biliReady = $derived(Boolean(bili && (bili.state === 'ready' || bili.name)))
  const neteaseStats = $derived(stats.map(({ label, value }) => ({ label, value })))
  const biliStats = $derived([
    { label: '关注', value: (biliReady && bili?.following) || '—' },
    { label: '粉丝', value: (biliReady && bili?.fans) || '—' },
    { label: '收藏夹', value: (biliReady && bili?.folders) || '—' },
  ])
  const activeStats = $derived(slide === 0 ? neteaseStats : biliStats)
  const visibleStats = $derived(statsShown.length ? statsShown : activeStats)

  function setSlide(next: number): void {
    const target = Math.max(0, Math.min(1, next))
    if (target === slide) return
    slide = target
    flipAvatar(target === 0 ? 'netease' : 'bilibili')
  }

  function flipAvatar(target: 'netease' | 'bilibili'): void {
    clearTimeout(avatarTimer)
    if (prefersReducedMotion) { avatarPlatform = target; avatarFlipping = false; return }
    avatarFlipping = true
    avatarTimer = setTimeout(() => { avatarPlatform = target; avatarFlipping = false }, 150)
  }

  function statParts(value: string) {
    const found = /^(\d+(?:\.\d+)?)(.*)$/.exec(value)
    if (!found) return null
    const number = found[1] ?? ''
    const suffix = found[2] ?? ''
    return { target: Number(number), suffix, decimals: number.includes('.') ? (number.split('.')[1]?.length ?? 0) : 0 }
  }

  $effect(() => {
    const target = activeStats
    const key = `${slide}:${target.map((item) => `${item.label}=${item.value}`).join('|')}`
    if (key === statsKey) return
    const animate = statsKey !== '' && !prefersReducedMotion
    statsKey = key
    cancelAnimationFrame(statsFrame)
    if (!animate) { statsShown = target; return }
    const parsed = target.map((item) => statParts(item.value))
    const write = (eased: number): void => {
      statsShown = target.map((item, index) => {
        const part = parsed[index]
        if (!part) return item
        const value = part.target * eased
        return { label: item.label, value: `${part.decimals ? value.toFixed(part.decimals) : Math.round(value)}${part.suffix}` }
      })
    }
    write(0)
    const started = performance.now()
    const frame = (now: number): void => {
      const progress = Math.min(1, (now - started) / 560)
      write(1 - Math.pow(1 - progress, 3))
      if (progress < 1) statsFrame = requestAnimationFrame(frame)
    }
    statsFrame = requestAnimationFrame(frame)
  })

  onDestroy(() => { clearTimeout(avatarTimer); cancelAnimationFrame(statsFrame) })

  function sliderPill(node: HTMLElement, active: 'netease' | 'bilibili') {
    let platform = active
    let frame = 0
    const sync = (): void => {
      const button = node.querySelector<HTMLElement>(`[data-platform="${platform}"]`)
      const thumb = node.querySelector<HTMLElement>('.account-card__pill-thumb')
      if (!button || !thumb || !button.offsetWidth) return
      thumb.style.width = `${button.offsetWidth}px`
      thumb.style.transform = `translateX(${button.offsetLeft - 4}px)`
    }
    const schedule = (): void => { cancelAnimationFrame(frame); frame = requestAnimationFrame(sync) }
    const observer = typeof ResizeObserver !== 'undefined' ? new ResizeObserver(schedule) : null
    if (observer) {
      observer.observe(node)
      node.querySelectorAll<HTMLElement>('.account-card__plat-btn').forEach((button) => observer.observe(button))
    }
    schedule()
    return {
      update(next: 'netease' | 'bilibili') { platform = next; schedule() },
      destroy() { cancelAnimationFrame(frame); observer?.disconnect() },
    }
  }

  function pointerDown(event: PointerEvent): void {
    if (event.pointerType === 'mouse' && event.button !== 0) return
    drag = { id: event.pointerId, x: event.clientX, y: event.clientY, width: (event.currentTarget as HTMLElement).clientWidth || 1, axis: '' }
  }

  function pointerMove(event: PointerEvent): void {
    if (!drag || event.pointerId !== drag.id) return
    const dx = event.clientX - drag.x
    const dy = event.clientY - drag.y
    if (!drag.axis) {
      if (Math.abs(dx) < 8 && Math.abs(dy) < 8) return
      if (Math.abs(dy) > Math.abs(dx)) { drag = null; return }
      drag.axis = 'x'
      try { (event.currentTarget as HTMLElement).setPointerCapture(event.pointerId) } catch {}
    }
    event.preventDefault()
    dragX = Math.max(-drag.width, Math.min(drag.width, dx))
  }

  function finishDrag(commit: boolean): void {
    if (!drag) return
    const moved = drag.axis === 'x'
    const dx = dragX
    const width = drag.width
    drag = null
    dragX = 0
    if (!moved) return
    suppressClick = true
    setTimeout(() => { suppressClick = false }, 80)
    if (commit && Math.abs(dx) > Math.max(44, width * 0.14)) setSlide(dx < 0 ? slide + 1 : slide - 1)
  }

  function pointerUp(event: PointerEvent): void { if (drag && event.pointerId === drag.id) finishDrag(true) }
  function pointerCancel(event: PointerEvent): void { if (drag && event.pointerId === drag.id) finishDrag(false) }

  function blockDragClick(event: MouseEvent): void {
    if (!suppressClick) return
    suppressClick = false
    event.preventDefault()
    event.stopPropagation()
  }

  function keydown(event: KeyboardEvent): void {
    if (event.key !== 'ArrowLeft' && event.key !== 'ArrowRight') return
    event.preventDefault()
    setSlide(event.key === 'ArrowLeft' ? slide - 1 : slide + 1)
  }
</script>

{#snippet switcher()}
  <div class="account-card__pill" role="group" aria-label="切换账号资料卡" use:sliderPill={slide === 0 ? 'netease' : 'bilibili'}>
    <span class="account-card__pill-thumb" aria-hidden="true"></span>
    {#each platforms as platform (platform.id)}
      {@const connection = connections.find((item) => item.id === platform.id)}
      <button type="button" class="account-card__plat-btn" class:active={slide === platform.slide}
        data-platform={platform.id} aria-pressed={slide === platform.slide} onclick={() => setSlide(platform.slide)}>
        <span class={`account-card__status-dot account-card__status-dot--${platform.id}`} class:offline={Boolean(connection && !connection.connected)} aria-hidden="true"></span>
        <span class="account-card__plat-name">{platform.label}</span>
        {#if connection}<span class="account-card__plat-state">{connection.connected ? '· 已连接' : '· 未连接'}</span>{/if}
      </button>
    {/each}
  </div>
{/snippet}

<!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
<header class="account-card" class:account-card--bili={slide === 1} use:containerClasses={{ 'is-wide': 560, 'is-wider': 820 }}
  role="region" aria-label="账号资料卡，可左右滑动或点击音源切换"
  onpointerdown={pointerDown} onpointermove={pointerMove} onpointerup={pointerUp} onpointercancel={pointerCancel}
  onclickcapture={blockDragClick} onkeydown={keydown}>
  <span class="account-card__aura account-card__aura--left" aria-hidden="true"></span>
  <span class="account-card__aura account-card__aura--right" aria-hidden="true"></span>
  <div class="account-card__content">
    <div class="account-card__identity-col">
      <div class="account-card__identity-top">
        <div class="account-card__avatar-stage" class:flipping={avatarFlipping}>
          <span class="account-card__avatar-glow" aria-hidden="true"></span>
          <ProfileAvatar class="account-card__avatar" source={avatarPlatform === 'netease' ? profile.avatarUrl : (biliReady ? bili?.avatarUrl || '' : '')} iconSize={40} />
        </div>
        <div class="account-card__identity-text">
          {#if slide === 0}
            <div class="account-card__name-line">
              {#if onOpenIdentity}
                <button type="button" class="account-card__name" onclick={onOpenIdentity} aria-label={`账号设置：${profile.nickname}`}>{profile.nickname}</button>
              {:else}
                <h1>{profile.nickname}</h1>
              {/if}
              {#if profile.level && profile.level > 0}<IdentityBadge class="account-card__level" kind="level" text={`Lv.${profile.level}`} />{/if}
              <IdentityBadge class="account-card__role" text={profile.identityLabel} />
            </div>
            <span class="account-card__social">关注 <strong>{follow}</strong> · 粉丝 <strong>{fans}</strong></span>
            {#if profile.signature}<p class="account-card__bio">{profile.signature}</p>{/if}
          {:else if biliReady}
            <div class="account-card__name-line">
              <h1>{bili?.name}</h1>
              {#if bili?.level && bili.level > 0}<IdentityBadge class="account-card__level" kind="level" text={`Lv.${bili.level}`} />{/if}
              <IdentityBadge class="account-card__role" text="B站" />
            </div>
            <span class="account-card__social">关注 <strong>{bili?.following || '—'}</strong> · 粉丝 <strong>{bili?.fans || '—'}</strong></span>
            {#if bili?.signature}<p class="account-card__bio">{bili.signature}</p>{/if}
          {:else}
            <div class="account-card__name-line">
              <h1>{bili?.state === 'loading' ? '正在读取 B 站资料…' : bili?.state === 'error' ? 'B 站资料读取失败' : '尚未连接 B 站'}</h1>
              <IdentityBadge class="account-card__role" text="B站" />
            </div>
            <p class="account-card__bio">连接后可查看 B 站资料、粉丝数据与收藏夹</p>
            {#if bili?.onOpen && bili.state !== 'loading'}<button type="button" class="account-card__connect" onclick={bili.onOpen}>去连接</button>{/if}
          {/if}
        </div>
      </div>
      <div class="account-card__switcher account-card__switcher--desktop">{@render switcher()}</div>
    </div>
    <div class="account-card__divider" aria-hidden="true"></div>
    {#if slide === 0}
      <StatGrid class="account-card__stats" label="账号数据" stats={visibleStats} />
    {:else}
      <StatGrid class="account-card__stats" label="B 站账号数据" stats={visibleStats} />
    {/if}
    <div class="account-card__switcher account-card__switcher--mobile">{@render switcher()}</div>
  </div>
</header>

<style>
  .account-card {
    --account-accent: #4fb3b3;
    --account-accent-soft: rgba(79, 179, 179, .16);
    --account-accent-border: rgba(79, 179, 179, .36);
    --aura-1: rgba(46, 139, 139, .34);
    --aura-2: rgba(79, 179, 179, .22);
    --account-pill: rgba(255, 255, 255, .055);
    --account-thumb: rgba(255, 255, 255, .13);
    --account-divider: rgba(255, 255, 255, .08);
    --account-stat-hover: rgba(255, 255, 255, .055);
    position: relative;
    isolation: isolate;
    min-width: 0;
    width: 100%;
    border: 1px solid rgba(255, 255, 255, .10);
    border-radius: var(--radius-xl);
    overflow: hidden;
    background: rgba(22, 22, 27, .78);
    -webkit-backdrop-filter: blur(24px) saturate(165%);
    backdrop-filter: blur(24px) saturate(165%);
    box-shadow: inset 0 1px 0 rgba(255, 255, 255, .08), 0 18px 44px rgba(0, 0, 0, .22);
    touch-action: pan-y;
  }
  .account-card--bili {
    --account-accent: #fb7299;
    --account-accent-soft: rgba(251, 114, 153, .16);
    --account-accent-border: rgba(251, 114, 153, .36);
    --aura-1: rgba(251, 114, 153, .34);
    --aura-2: rgba(108, 180, 238, .24);
  }
  :global([data-theme="light"]) .account-card {
    --account-pill: rgba(15, 18, 25, .045);
    --account-thumb: rgba(255, 255, 255, .92);
    --account-divider: rgba(15, 18, 25, .075);
    --account-stat-hover: rgba(15, 18, 25, .04);
    --aura-1: rgba(46, 139, 139, .20);
    --aura-2: rgba(79, 179, 179, .14);
    border-color: rgba(15, 18, 25, .09);
    background: rgba(246, 248, 252, .76);
    box-shadow: inset 0 1px 0 rgba(255, 255, 255, .62), 0 18px 40px rgba(15, 18, 28, .09);
  }
  :global([data-theme="light"]) .account-card--bili {
    --aura-1: rgba(251, 114, 153, .20);
    --aura-2: rgba(108, 180, 238, .16);
  }
  :global(html.mobile-runtime) .account-card { background: var(--md-container, #1c1c1e); -webkit-backdrop-filter: none; backdrop-filter: none; }
  :global(html.mobile-runtime) .account-card__aura,
  :global(html.mobile-runtime) .account-card__avatar-glow { display: none; }
  .account-card__aura { position: absolute; z-index: 0; border-radius: 50%; filter: blur(52px); pointer-events: none; transition: background-color .55s ease; animation: account-aura 9s ease-in-out infinite alternate; }
  .account-card__aura--left { top: -92px; left: -60px; width: 320px; height: 230px; background-color: var(--aura-1); }
  .account-card__aura--right { right: 8%; bottom: -98px; width: 280px; height: 210px; background-color: var(--aura-2); animation-delay: -4.5s; }
  @keyframes account-aura {
    from { transform: translate3d(0, 0, 0) scale(1); opacity: .82; }
    to { transform: translate3d(14px, -10px, 0) scale(1.08); opacity: 1; }
  }
  .account-card__content { position: relative; z-index: 1; min-width: 0; display: flex; flex-direction: column; align-items: stretch; gap: 10px; padding: 14px 14px 12px; }
  .account-card__identity-col { min-width: 0; display: flex; flex-direction: column; gap: 12px; }
  .account-card__identity-top { min-width: 0; display: flex; align-items: center; gap: 12px; }
  .account-card__avatar-stage { --profile-avatar-size: 64px; position: relative; flex: none; width: var(--profile-avatar-size); height: var(--profile-avatar-size); perspective: 600px; }
  .account-card__avatar-glow { position: absolute; z-index: 0; inset: -3px; border-radius: var(--radius-lg); background: var(--aura-1); filter: blur(10px); opacity: .75; pointer-events: none; transition: background-color .55s ease; }
  .account-card__avatar-stage :global(.account-card__avatar) { position: relative; z-index: 1; width: var(--profile-avatar-size); height: var(--profile-avatar-size); border: 1px solid var(--border); border-radius: var(--radius-lg); box-shadow: 0 10px 24px rgba(0, 0, 0, .28); overflow: hidden; transform-style: preserve-3d; transition: transform 420ms cubic-bezier(.22, 1, .36, 1), opacity 220ms ease; }
  .account-card__avatar-stage.flipping :global(.account-card__avatar) { transform: rotateY(22deg) scale(.88); opacity: .35; }
  .account-card__identity-text { flex: 1; min-width: 0; display: flex; flex-direction: column; gap: 3px; }
  .account-card__name-line { min-width: 0; display: flex; flex-wrap: wrap; align-items: center; gap: 4px 6px; }
  .account-card h1, .account-card__name { max-width: 100%; min-width: 0; margin: 0; color: var(--text); font-size: 18px; font-weight: 700; line-height: 1.2; overflow-wrap: anywhere; }
  .account-card__name { padding: 0; border: 0; background: transparent; text-align: start; cursor: pointer; }
  .account-card__name:focus-visible, .account-card__plat-btn:focus-visible, .account-card__connect:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
  .account-card__name-line :global(.identity-badge) { display: inline-flex; align-items: center; padding: 1px 7px; border: 1px solid var(--account-divider); border-radius: 999px; background: var(--account-pill); color: var(--text-secondary); font-size: 10px; font-weight: 500; line-height: 1.35; white-space: nowrap; }
  .account-card__name-line :global(.identity-badge.account-card__level) { background: var(--account-accent-soft); border-color: var(--account-accent-border); color: var(--account-accent); font-weight: 700; transition: background-color .4s ease, border-color .4s ease, color .4s ease; }
  .account-card__social { display: block; overflow: hidden; color: var(--text-secondary); font-size: 11px; line-height: 1.4; font-variant-numeric: tabular-nums; text-overflow: ellipsis; white-space: nowrap; }
  .account-card__social strong { color: var(--text); font-weight: 500; }
  .account-card__bio { margin: 0; color: var(--text-secondary); font-size: 12px; line-height: 1.45; display: block; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .account-card__connect { align-self: flex-start; margin-top: 2px; padding: 4px 10px; border: 1px solid var(--account-accent-border); border-radius: 999px; background: var(--account-accent-soft); color: var(--account-accent); font: inherit; font-size: 11px; font-weight: 500; cursor: pointer; transition: background-color .18s ease; }
  .account-card__connect:hover { background: var(--account-accent-border); }
  .account-card__switcher { min-width: 0; }
  .account-card__switcher--desktop { display: none; }
  .account-card__switcher--mobile { display: block; width: 100%; }
  .account-card__pill { position: relative; display: inline-grid; grid-template-columns: auto auto; align-items: center; padding: 4px; border: 1px solid var(--account-divider); border-radius: 999px; background: var(--account-pill); }
  .account-card__switcher--mobile .account-card__pill { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); width: 100%; }
  .account-card__pill-thumb { position: absolute; top: 4px; bottom: 4px; left: 4px; width: 0; border-radius: 999px; background: var(--account-thumb); box-shadow: 0 3px 12px rgba(0, 0, 0, .16), inset 0 1px 0 rgba(255, 255, 255, .14); pointer-events: none; transition: transform 360ms cubic-bezier(.22, 1, .36, 1), width 360ms cubic-bezier(.22, 1, .36, 1); }
  .account-card__plat-btn { position: relative; z-index: 1; min-width: 0; display: inline-flex; align-items: center; justify-content: center; gap: 7px; padding: 6px 8px; border: 0; border-radius: 999px; background: transparent; color: var(--text-secondary); font: inherit; font-size: 12px; font-weight: 500; line-height: 1.2; white-space: nowrap; cursor: pointer; transition: color .2s ease; }
  .account-card__plat-btn.active { color: var(--text); font-weight: 700; }
  .account-card__plat-btn.active[data-platform="netease"] { color: var(--accent); }
  .account-card__plat-btn:not(.active):hover { color: var(--text); }
  .account-card__plat-name { overflow: hidden; text-overflow: ellipsis; }
  .account-card__plat-state { display: none; color: var(--text-tertiary); font-weight: 500; }
  .account-card__status-dot { position: relative; flex: none; width: 7px; height: 7px; border-radius: 999px; background: var(--dot-color); box-shadow: 0 0 8px var(--dot-color); }
  .account-card__status-dot::after { content: ''; position: absolute; inset: 0; border-radius: 999px; background: var(--dot-color); opacity: 0; pointer-events: none; animation: account-dot 2.4s ease-out infinite; }
  .account-card__status-dot--netease { --dot-color: var(--accent); }
  .account-card__status-dot--bilibili { --dot-color: #fb7299; }
  .account-card__status-dot.offline { --dot-color: var(--text-tertiary); box-shadow: none; }
  .account-card__status-dot.offline::after { display: none; }
  @keyframes account-dot {
    0% { transform: scale(1); opacity: .45; }
    70%, 100% { transform: scale(2.6); opacity: 0; }
  }
  .account-card__divider { display: none; }
  .account-card__content :global(.account-card__stats) { min-width: 0; display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 0; margin: 0; padding: 8px 0; border-top: 1px solid var(--account-divider); border-bottom: 1px solid var(--account-divider); list-style: none; }
  .account-card__content :global(.account-card__stats > div) { position: relative; min-width: 0; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; padding: 2px 4px; border: 0; border-radius: var(--radius-sm); background: transparent; }
  .account-card__content :global(.account-card__stats > div:not(:last-child)::after) { content: ''; position: absolute; top: 18%; bottom: 18%; right: 0; width: 1px; background: var(--account-divider); }
  .account-card__content :global(.account-card__stats dd) { order: 0; margin: 0; color: var(--text); font-size: 20px; font-weight: 700; line-height: 1.15; font-variant-numeric: tabular-nums; white-space: nowrap; }
  .account-card__content :global(.account-card__stats dt) { order: 1; color: var(--text-secondary); font-size: 11px; line-height: 1.25; white-space: nowrap; }
  .account-card.is-wide .account-card__content { display: grid; grid-template-columns: minmax(0, 1.35fr) auto minmax(0, .95fr); align-items: center; gap: 18px; padding: 18px 22px; }
  .account-card.is-wide .account-card__identity-col { gap: 12px; }
  .account-card.is-wide .account-card__identity-top { gap: 14px; }
  .account-card.is-wide .account-card__identity-text { gap: 4px; }
  .account-card.is-wide .account-card__avatar-stage { --profile-avatar-size: 72px; }
  .account-card.is-wide h1, .account-card.is-wide .account-card__name { font-size: 20px; }
  .account-card.is-wide .account-card__name-line { gap: 6px 8px; }
  .account-card.is-wide .account-card__name-line :global(.identity-badge) { padding: 2px 8px; font-size: 11px; line-height: 1.4; }
  .account-card.is-wide .account-card__social { font-size: 12px; line-height: 1.5; }
  .account-card.is-wide .account-card__bio { font-size: 13px; line-height: 1.5; }
  .account-card.is-wide .account-card__connect { padding: 5px 12px; font-size: 12px; }
  .account-card.is-wide .account-card__switcher--desktop { display: block; }
  .account-card.is-wide .account-card__switcher--mobile { display: none; }
  .account-card.is-wide .account-card__divider { display: block; width: 1px; height: 64px; background: linear-gradient(to bottom, transparent, var(--account-divider) 18%, var(--account-divider) 82%, transparent); }
  .account-card.is-wide .account-card__plat-btn { padding: 7px 10px; }
  .account-card.is-wide .account-card__content :global(.account-card__stats) { gap: 4px; padding: 0; border: 0; }
  .account-card.is-wide .account-card__content :global(.account-card__stats > div) { gap: 3px; padding: 8px 4px; border-radius: var(--radius-md); transition: background-color .18s ease, transform .18s var(--spring); }
  .account-card.is-wide .account-card__content :global(.account-card__stats > div:hover) { background: var(--account-stat-hover); transform: translateY(-2px); }
  .account-card.is-wide .account-card__content :global(.account-card__stats > div:not(:last-child)::after) { display: none; }
  .account-card.is-wide .account-card__content :global(.account-card__stats dd) { font-size: 22px; }
  .account-card.is-wide .account-card__content :global(.account-card__stats dt) { font-size: 12px; }
  .account-card.is-wider .account-card__content { gap: 26px; padding: 26px 30px; }
  .account-card.is-wider .account-card__identity-col { gap: 18px; }
  .account-card.is-wider .account-card__identity-top { gap: 18px; }
  .account-card.is-wider .account-card__avatar-stage { --profile-avatar-size: 82px; }
  .account-card.is-wider h1, .account-card.is-wider .account-card__name { font-size: 22px; }
  .account-card.is-wider .account-card__divider { height: 84px; }
  .account-card.is-wider .account-card__plat-btn { padding: 7px 14px; font-size: 12.5px; }
  .account-card.is-wider .account-card__plat-state { display: inline; }
  .account-card.is-wider .account-card__content :global(.account-card__stats) { gap: 6px; }
  .account-card.is-wider .account-card__content :global(.account-card__stats > div) { gap: 4px; padding: 12px 8px; }
  .account-card.is-wider .account-card__content :global(.account-card__stats dd) { font-size: 26px; }
  @media (prefers-reduced-motion: reduce) {
    .account-card__aura, .account-card__status-dot::after { animation: none; }
    .account-card__pill-thumb, .account-card__avatar-stage :global(.account-card__avatar), .account-card__content :global(.account-card__stats > div), .account-card__aura, .account-card__avatar-glow { transition: none; }
  }
</style>
