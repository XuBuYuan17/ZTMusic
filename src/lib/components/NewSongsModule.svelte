<script lang="ts">
  import DiscoveryPager from './DiscoveryPager.svelte'
  import SongList from './SongList.svelte'
  import { toSongRows } from './song-row.ts'
  import { player } from '../stores/player.svelte.ts'

  // 新歌预览：数据与动作都由页面给，列表按组横向排列。
  interface SongItem {
    id?: unknown
    name?: unknown
    picUrl?: unknown
    ar?: unknown
    artists?: unknown
  }

  let {
    songs = [],
    loading = false,
    mobile = false,
    title = '新歌速递',
    onPlaySong,
    onOpenArtist,
    bindSongRow,
  }: {
    songs?: SongItem[]
    loading?: boolean
    mobile?: boolean
    title?: string
    onPlaySong?: (song: SongItem) => void
    bindSongRow?: (song: SongItem) => { oncontextmenu: (event: MouseEvent) => void }
    onOpenArtist?: (id: unknown) => void
  } = $props()

  // 一页 6 首：和资料库「最近播放」同一套行样式（58px 行高），6 行正好和右侧封面栏等高。
  // 手机上不要横滑翻页——列表就该顺着页面竖着滚，所以只取 6 首、塞进同一页。
  const pageSize = 6
  const items = $derived(mobile ? songs.slice(0, 6) : songs)
  const rowActions = $derived(bindSongRow ? (track: unknown) => bindSongRow(track as SongItem) : null)
</script>

{#if loading || songs.length}
  <DiscoveryPager {items} {pageSize} {title} label="新歌精选">
    {#snippet children(page)}
      <!-- 队列行样式全局统一：直接用共享的 SongList（rows 形态 = 资料库「最近播放」那套） -->
      <div class="playlist-track-surface">
        <SongList variant="rows" rows={toSongRows(page)} skeleton={loading && !songs.length} currentId={player.id}
          {rowActions} emptyText="暂时没有新歌" {onOpenArtist}
          onPlay={(row) => onPlaySong?.(row.source as SongItem)} />
      </div>
    {/snippet}
  </DiscoveryPager>
{/if}
