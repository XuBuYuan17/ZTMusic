<script lang="ts">
  import CoverImage from './ui/CoverImage.svelte'
  import PlaylistMaterial from './library/PlaylistMaterial.svelte'

  // 普通展示卡片：封面 + 名称 + 一行说明。
  // 管理动作（编辑/删除/取消收藏/加入队列）不在这里，由业务层用别的卡片或菜单提供。
  let {
    title,
    meta = '',
    cover = '',
    slot = '',
    onSelect,
  }: {
    title: string
    meta?: string
    cover?: string
    /** 歌单 id：数据刷新换了封面地址时，同一张卡复用上一次的底图 */
    slot?: unknown
    onSelect?: () => void
  } = $props()
</script>

<button class="playlist-card" type="button" data-motion="card" onclick={() => onSelect?.()}>
  <PlaylistMaterial>
    {#if cover}
      <CoverImage src={cover} size={320} {slot} />
    {:else}
      <span class="playlist-card__fallback" aria-hidden="true">♫</span>
    {/if}
  </PlaylistMaterial>
  <strong class="playlist-card__title">{title}</strong>
  {#if meta}<em class="playlist-card__meta">{meta}</em>{/if}
</button>

<style>
  /* 封面固定 1:1，缺图时用同尺寸占位块，避免不同歌单高度参差 */
  .playlist-card { min-width: 0; display: grid; gap: 8px; color: var(--text); text-align: left; background: transparent; border: 0; padding: 0; }
  .playlist-card__fallback { font-size: 22px; opacity: .6; }
  .playlist-card__title,
  .playlist-card__meta { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .playlist-card__title { font-size: 13px; }
  .playlist-card__meta { margin-top: -4px; color: var(--text-tertiary); font-size: 11px; font-style: normal; }

  :global(html.mobile-runtime) .playlist-card { min-height: 48px; gap: 6px; align-content: start; }
  :global(html.mobile-runtime) .playlist-card__title { display: -webkit-box; -webkit-box-orient: vertical; line-clamp: 2; -webkit-line-clamp: 2; min-height: 40px; font-size: 15px; line-height: 20px; white-space: normal; }
  :global(html.mobile-runtime) .playlist-card__meta { margin-top: 0; font-size: 13px; line-height: 18px; }
</style>
