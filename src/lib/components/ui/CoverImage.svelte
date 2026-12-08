<script lang="ts">
  import { cachedCover, coverUrl, rememberLoadedCover } from '../../utils/image.ts'
  import { coverOnLoaded, coverOnSettled, coverOnSlot, coverOnSource, initialCoverSwap, type CoverSwap } from './cover-swap.ts'

  let { src = '', size = 400, alt = '', slot = '', eager = false, returnTarget = false }: {
    src?: string | null
    size?: number
    alt?: string
    /** 卡片身份（歌单 id 等）：同一张卡换地址时共用同一个底图槽位 */
    slot?: unknown
    eager?: boolean
    /** 歌单页返回时「飞回封面」的标记，挂在真实 img 上供 flyReturnCover 查找 */
    returnTarget?: boolean
  } = $props()

  const url = $derived(src ? coverUrl(String(src), size) : '')
  const slotKey = $derived(String(slot || url))

  let swap = $state<CoverSwap>(initialCoverSwap)
  let seenSlot = ''

  // 这张封面之前已经下载过（可能更低清）：先铺上它，高清版到了再溶解替换
  $effect(() => {
    if (slotKey !== seenSlot) {
      seenSlot = slotKey
      swap = coverOnSlot(swap, cachedCover(src)?.url ?? '')
    }
    const next = coverOnSource(swap, url)
    if (next !== swap) swap = next
  })

  function handleLoad(): void {
    if (url) rememberLoadedCover(src, url, size)
    const loaded = coverOnLoaded(swap, url)
    swap = window.matchMedia('(prefers-reduced-motion: reduce)').matches ? coverOnSettled(loaded) : loaded
  }

  function settle(): void {
    swap = coverOnSettled(swap)
  }
</script>

{#if swap.base}
  <img class="cover-base" src={swap.base} alt="" aria-hidden="true" decoding="async" referrerpolicy="no-referrer" />
{/if}
<img
  class="cover-img"
  class:dissolve={swap.dissolving}
  src={url}
  {alt}
  loading={eager ? 'eager' : 'lazy'}
  decoding="async"
  referrerpolicy="no-referrer"
  data-shared-cover-return={returnTarget ? 'true' : undefined}
  onload={handleLoad}
  onanimationend={settle}
/>

<style>
  /* 主图跟着父容器尺寸走（父组件负责 1:1 盒子）；底图绝对铺满，只在溶解期间存在 */
  .cover-img { display: block; width: 100%; height: 100%; object-fit: cover; }
  .cover-base { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover; }
  /* 新封面「被写上去」：轻微模糊 + 一点点放大收拢，读起来像溶解而不是硬切。
     ponytail: 用的是 CSS 滤镜合成，不是真粒子；真要逐像素散点得 canvas 逐帧算，
     一张卡片一个 canvas 在移动端不划算。要升级就换成一次性 canvas 遮罩动画。 */
  .cover-img.dissolve { animation: coverDissolve 460ms cubic-bezier(0.22, 0.61, 0.36, 1) both; }
  @keyframes coverDissolve {
    from { opacity: 0; filter: blur(7px) saturate(0.85); transform: scale(1.045); }
    60% { opacity: 1; }
    to { opacity: 1; filter: none; transform: scale(1); }
  }
  @media (prefers-reduced-motion: reduce) {
    .cover-img.dissolve { animation: none; }
  }
</style>
