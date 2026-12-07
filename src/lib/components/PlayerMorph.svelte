<script lang="ts">
  import { playerMorph, elementRect } from '../stores/player-morph.svelte.ts'
  import { dialogFocus } from '../app/desktop-motion.ts'
  import { lerp } from '../app/morph-geometry.ts'
  import { coverFrame } from '../player-motion/geometry.ts'
  import { cachedCover, coverUrl, preloadCover } from '../utils/image.ts'
  import { player } from '../stores/player.svelte.ts'
  import { playerPresentation } from '../stores/player-presentation.svelte.ts'
  import PCPlayer from './PCPlayer.svelte'
  import PlayerBackground from '../player-background/PlayerBackground.svelte'
  import { closeDrag } from '../app/close-drag.ts'
  import { getSetting } from '../utils/settings.ts'

  let { onOpenArtist, onOpenAlbum, onOpenPlaylist, showLocalQueue = false, toggleLocalQueue }: {
    onOpenArtist?: (id: number | null) => void
    onOpenAlbum?: (id: number | null) => void
    onOpenPlaylist?: (id: number | null) => void
    showLocalQueue?: boolean
    toggleLocalQueue?: () => void
  } = $props()

  let textBlur = $state(true)
  $effect(() => {
    if (playerMorph.active) textBlur = getSetting('lyrics_text_blur_effect') !== 'false'
  })

  function barSnapshot(node: HTMLElement) {
    const bar = document.querySelector('.player-bar')
    if (!bar) return {}
    const clone = bar.cloneNode(true) as HTMLElement
    clone.classList.remove('morph-hidden', 'pressing')
    clone.inert = true
    clone.setAttribute('aria-hidden', 'true')
    clone.removeAttribute('id')
    clone.querySelectorAll('[id]').forEach(el => el.removeAttribute('id'))
    node.append(clone)
    return { destroy() { clone.remove() } }
  }

  // 目标槽位：PCPlayer 与本层同批挂载，effect 在 DOM commit 后测得到
  function measureTargets(): void {
    const cover = document.querySelector('.player-morph .ly-cover-wrap')
    if (cover) {
      const img = cover.querySelector('.ly-cover')
      const radius = playerPresentation.theme === 'vinyl' ? cover.getBoundingClientRect().width / 2
        : img ? parseFloat(getComputedStyle(img).borderRadius) || 0 : 0
      playerMorph.targetCover = elementRect(cover, radius)
    }
    const title = document.querySelector('.player-morph .ly-track-title')
    if (title) {
      playerMorph.targetTitle = elementRect(title, 0)
      const style = getComputedStyle(title)
      playerMorph.targetFont = parseFloat(style.fontSize)
      playerMorph.targetLineHeight = parseFloat(style.lineHeight) || playerMorph.targetFont * 1.2
      playerMorph.targetWeight = parseFloat(style.fontWeight) || 700
    }
  }

  $effect(() => {
    if (!playerMorph.active) return
    measureTargets()
    const observer = new ResizeObserver(measureTargets)
    document.querySelectorAll('.player-morph .ly-cover-wrap, .player-morph .ly-track-title').forEach(el => observer.observe(el))
    window.addEventListener('resize', measureTargets)
    return () => { observer.disconnect(); window.removeEventListener('resize', measureTargets) }
  })

  // 源标题颜色（条上，随主题）：插值到白
  function parseRgb(css: string): [number, number, number] {
    const m = css.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)/)
    return m ? [Number(m[1]), Number(m[2]), Number(m[3])] : [15, 15, 17]
  }
  let sourceColor = $state<[number, number, number]>([15, 15, 17])
  $effect(() => {
    if (!playerMorph.active) return
    const el = document.querySelector('.mini-player-title')
    if (el) sourceColor = parseRgb(getComputedStyle(el).color)
  })

  let titleFont = $derived(lerp(playerMorph.sourceFont, playerMorph.targetFont, playerMorph.p))
  let titleLineHeight = $derived(lerp(playerMorph.sourceLineHeight, playerMorph.targetLineHeight, playerMorph.p))
  let titleWeight = $derived(lerp(playerMorph.sourceWeight, playerMorph.targetWeight, playerMorph.p))
  let titleTarget = $derived(playerPresentation.background === 'paper' ? 42 : 255)
  let titleColor = $derived([
    Math.round(lerp(sourceColor[0]!, titleTarget, playerMorph.p)),
    Math.round(lerp(sourceColor[1]!, titleTarget, playerMorph.p)),
    Math.round(lerp(sourceColor[2]!, titleTarget, playerMorph.p)),
  ])

  // 浮层封面：先沿用条上 88px（已显示），600px 预载完成再换，免白闪
  let fcoverSrc = $state('')
  $effect(() => {
    const c = player.cover
    if (!c || !playerMorph.active) { fcoverSrc = ''; return }
    const cached = cachedCover(c)
    fcoverSrc = cached?.url ?? coverUrl(c, 88)
    if (cached && cached.size >= 600) return
    let current = true
    void preloadCover(c, 600).then(url => { if (current && url) fcoverSrc = url })
    return () => { current = false }
  })
</script>

<!-- 桌面常驻外壳；--p 是所有 CSS 材质 / 入场映射的唯一进度输入 -->
<div class="player-morph" class:active={playerMorph.active} class:is-open={playerMorph.isOpen} class:has-shared-title={!!playerMorph.sourceTitle} class:ly-no-text-blur={!textBlur} style="--p:{playerMorph.p}">
  {#if playerMorph.active}
    {@const r = playerMorph.surfaceRect}
    {@const insets = [r.top, r.right, r.bottom, r.left].map(value => value + 'px').join(' ')}
    {@const sourceCover = playerMorph.sourceCover}
    {@const targetCover = playerMorph.targetCover ?? sourceCover}
    {@const c = sourceCover && targetCover ? coverFrame(playerMorph.p, sourceCover, targetCover, sourceCover.radius, targetCover.radius, playerMorph.horizontalProgress) : null}
    {@const t = playerMorph.titleRect}
    <div class="pm-focus" role="dialog" aria-modal="true" aria-label="正在播放" tabindex="-1" use:dialogFocus={() => playerMorph.close()}>
      <button class="pm-close" type="button" use:closeDrag={true} onclick={() => playerMorph.close()} aria-label="收起歌词页" title="点击或向下拖动收起">
      </button>
      <div class="pm-scrim"></div>
      <div class="pm-outline" aria-hidden="true" style:inset={insets} style:border-radius={r.radius + 'px'}></div>
      <div class="pm-surface" data-player-background={playerPresentation.background} style="clip-path: inset({insets} round {r.radius}px)">
        <div class="pm-glass"></div>
        <div class="pm-solid"></div>
        <div class="pm-ambient"><PlayerBackground cover={player.cover || ''} paused={!playerMorph.isOpen} /></div>
        {#if playerMorph.sourceBar}
          {@const bar = playerMorph.sourceBar}
          {#key bar}<div class="pm-bar-snapshot" aria-hidden="true" inert class:has-title={!!t} style="left:{bar.left}px;top:{bar.top}px;width:{bar.width}px;height:{bar.height}px" use:barSnapshot></div>{/key}
        {/if}
        <div class="pm-container">
          <PCPlayer
            onClose={() => playerMorph.close()}
            {onOpenArtist} {onOpenAlbum} {onOpenPlaylist}
            {showLocalQueue} {toggleLocalQueue}
          />
        </div>
        {#if c && sourceCover && targetCover}
          <div class="pm-fcover" class:vinyl-theme={playerPresentation.theme === 'vinyl'} style="left:0;top:0;width:{c.baseSide}px;height:{c.baseSide}px;transform:translate({c.left}px, {c.top}px) scale({c.scale});border-radius:{c.radius}px">
            {#if fcoverSrc}<img src={fcoverSrc} alt="" referrerpolicy="no-referrer">{/if}
          </div>
        {/if}
        {#if t}
          <div class="pm-ftitle" style="left:{t.left}px;top:{t.top}px;width:{t.width}px;height:{t.height}px;font-size:{titleFont}px;line-height:{titleLineHeight}px;font-weight:{titleWeight};color:rgb({titleColor[0]},{titleColor[1]},{titleColor[2]})">
            {player.title || '未在播放'}
          </div>
        {/if}
      </div>
    </div>
  {/if}
</div>
