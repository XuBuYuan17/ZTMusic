<script lang="ts">
  import PlaylistMaterial from './library/PlaylistMaterial.svelte'
  import { progressiveCover } from '../utils/image.ts'

  // 封面预览卡：数据与动作都由页面给；手机端只换排布，不换卡片本身
  let {
    title = '',
    meta = '',
    cover = '',
    onSelect,
  }: {
    title?: string
    meta?: string
    cover?: string
    onSelect?: () => void
  } = $props()

  // 图片失败只隐藏图片，占位框还在，网格高度不会跳
  function hideBrokenImage(event: Event): void {
    const image = event.currentTarget
    if (image instanceof HTMLElement) image.style.visibility = 'hidden'
  }
</script>

<button class="music-cover-card" type="button" data-motion="card" onclick={() => onSelect?.()}>
  <PlaylistMaterial>
    {#if cover}<img use:progressiveCover={{ source: cover, size: 360 }} alt="" onerror={hideBrokenImage} loading="lazy" referrerpolicy="no-referrer" />{:else}<span class="music-cover-placeholder">♪</span>{/if}
  </PlaylistMaterial>
  <strong>{title}</strong>
  {#if meta}<em>{meta}</em>{/if}
</button>
